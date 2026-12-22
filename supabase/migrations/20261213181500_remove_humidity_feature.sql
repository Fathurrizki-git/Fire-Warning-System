-- ============================================================================
-- Hapus fitur Humidity (Kelembapan) secara menyeluruh dari skema & RPC:
-- - Hapus kolom `humidity_rh` pada `public.fire_readings` & `public.fire_events`
-- - Hapus kolom `humidity_min_pct` & `humidity_max_pct` pada `public.device_thresholds`
-- - Perbarui fungsi `ingest_fire_reading`, `get_trend_readings`,
--   `update_device_thresholds`, `verify_push_dispatch`, & `private.mark_stale_devices_offline`
-- ============================================================================

drop function if exists public.ingest_fire_reading(
  text, text, double precision, double precision, double precision,
  double precision, double precision, boolean
);

drop function if exists public.update_device_thresholds(
  uuid, double precision, double precision, double precision, double precision,
  double precision, double precision, double precision, double precision, double precision
);

drop function if exists public.get_trend_readings(uuid, text);

alter table public.device_thresholds
  drop constraint if exists chk_device_thresholds_humidity_lt,
  drop constraint if exists device_thresholds_new_humidity_min_pct_check,
  drop constraint if exists device_thresholds_new_humidity_max_pct_check,
  drop column if exists humidity_min_pct,
  drop column if exists humidity_max_pct;

alter table public.fire_readings
  drop column if exists humidity_rh;

alter table public.fire_events
  drop column if exists humidity_rh;

-- 1. Watchdog perangkat offline
create or replace function private.mark_stale_devices_offline()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  rec record;
  v_last record;
  v_count int := 0;
  v_now timestamp(0) := private.now_wib();
begin
  for rec in
    select id, name, current_status
    from public.fire_devices
    where current_status <> 'OFFLINE'
      and last_seen_at is not null
      and last_seen_at < v_now - interval '60 seconds'
    for update skip locked
  loop
    select flame_voltage, smoke_voltage, temperature_c
    into v_last
    from public.fire_readings
    where device_id = rec.id
    order by recorded_at desc
    limit 1;

    update public.fire_devices
    set current_status = 'OFFLINE',
        updated_at = v_now
    where id = rec.id;

    insert into public.fire_events (
      device_id,
      previous_status,
      new_status,
      trigger_reason,
      flame_voltage,
      smoke_voltage,
      temperature_c,
      created_at
    )
    values (
      rec.id,
      rec.current_status,
      'OFFLINE',
      format('Perangkat %s tidak mengirim data > 60 detik (terdeteksi OFFLINE).', rec.name),
      coalesce(v_last.flame_voltage, 0.0),
      coalesce(v_last.smoke_voltage, 0.0),
      coalesce(v_last.temperature_c, 0.0),
      v_now
    );

    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$function$;

revoke all on function private.mark_stale_devices_offline() from public;

-- 2. RPC Trendline (1h, 1d, 1m) tanpa kolom humidity_rh
create or replace function public.get_trend_readings(
  p_device_id uuid,
  p_range text default '1h'::text
)
returns table(
  id bigint,
  device_id uuid,
  flame_voltage double precision,
  smoke_voltage double precision,
  temperature_c double precision,
  temp_ror_c_per_min double precision,
  status text,
  recorded_at timestamp with time zone
)
language plpgsql
stable
security invoker
set search_path = ''
as $function$
declare
  v_now timestamp(0) := timezone('Asia/Jakarta', now())::timestamp(0);
begin
  if lower(coalesce(p_range, '1h')) = '1h' then
    return query
    select r.id, r.device_id, r.flame_voltage, r.smoke_voltage,
           r.temperature_c, r.temp_ror_c_per_min,
           r.status, (r.recorded_at at time zone 'Asia/Jakarta') as recorded_at
    from public.fire_readings r
    where r.device_id = p_device_id
      and r.recorded_at >= v_now - interval '1 hour'
    order by r.recorded_at asc;

  elsif lower(p_range) = '1d' then
    return query
    select
      max(r.id) as id,
      r.device_id,
      min(r.flame_voltage) as flame_voltage,
      max(r.smoke_voltage) as smoke_voltage,
      max(r.temperature_c) as temperature_c,
      max(r.temp_ror_c_per_min) as temp_ror_c_per_min,
      (array_agg(r.status order by r.recorded_at desc))[1] as status,
      (date_bin('10 minutes', r.recorded_at, timestamp '2026-01-01 00:00:00') at time zone 'Asia/Jakarta') as recorded_at
    from public.fire_readings r
    where r.device_id = p_device_id
      and r.recorded_at >= v_now - interval '24 hours'
    group by r.device_id, date_bin('10 minutes', r.recorded_at, timestamp '2026-01-01 00:00:00')
    order by recorded_at asc;

  else
    return query
    select
      max(r.id) as id,
      r.device_id,
      min(r.flame_voltage) as flame_voltage,
      max(r.smoke_voltage) as smoke_voltage,
      max(r.temperature_c) as temperature_c,
      max(r.temp_ror_c_per_min) as temp_ror_c_per_min,
      (array_agg(r.status order by r.recorded_at desc))[1] as status,
      (date_bin('4 hours', r.recorded_at, timestamp '2026-01-01 00:00:00') at time zone 'Asia/Jakarta') as recorded_at
    from public.fire_readings r
    where r.device_id = p_device_id
      and r.recorded_at >= v_now - interval '30 days'
    group by r.device_id, date_bin('4 hours', r.recorded_at, timestamp '2026-01-01 00:00:00')
    order by recorded_at asc;
  end if;
end;
$function$;

grant execute on function public.get_trend_readings(uuid, text) to anon, authenticated, service_role;

-- 3. RPC Ingest Pembacaan ESP32 (3 Parameter: Flame, Smoke, Suhu + RoR)
create or replace function public.ingest_fire_reading(
  p_device_code text,
  p_device_key text,
  p_flame_voltage double precision,
  p_smoke_voltage double precision,
  p_temperature_c double precision,
  p_temp_ror_c_per_min double precision default null,
  p_is_relay_on boolean default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_dev public.fire_devices%rowtype;
  v_thr public.device_thresholds%rowtype;
  v_prev_temp double precision;
  v_prev_time timestamp(0);
  v_ror double precision;
  v_flame_pct double precision;
  v_smoke_pct double precision;
  v_flame_st text := 'NORMAL';
  v_smoke_st text := 'NORMAL';
  v_temp_st text := 'NORMAL';
  v_trig_count int := 0;
  v_computed_status text;
  v_new_latched boolean;
  v_new_relay boolean;
  v_reason text;
  v_reading_id bigint;
  v_now timestamp(0) := private.now_wib();
begin
  select *
  into v_dev
  from public.fire_devices
  where device_code = btrim(p_device_code)
  for update;

  if not found or v_dev.device_key_hash <> extensions.crypt(coalesce(p_device_key, ''), v_dev.device_key_hash) then
    raise exception 'Kredensial perangkat ESP32 tidak valid.'
      using errcode = '42501';
  end if;

  insert into public.device_thresholds (device_id)
  values (v_dev.id)
  on conflict (device_id) do nothing;

  select *
  into v_thr
  from public.device_thresholds
  where device_id = v_dev.id;

  if p_temp_ror_c_per_min is not null then
    v_ror := p_temp_ror_c_per_min;
  else
    select r.temperature_c, r.recorded_at
    into v_prev_temp, v_prev_time
    from public.fire_readings r
    where r.device_id = v_dev.id
      and r.recorded_at <= v_now - interval '20 seconds'
      and r.recorded_at >= v_now - interval '180 seconds'
    order by r.recorded_at desc
    limit 1;

    if v_prev_temp is not null and extract(epoch from (v_now - v_prev_time)) > 0 then
      v_ror := round(
        ((p_temperature_c - v_prev_temp) / (extract(epoch from (v_now - v_prev_time)) / 60.0))::numeric,
        2
      )::double precision;
    else
      v_ror := 0.0;
    end if;
  end if;

  if v_thr.flame_idle_v > 0.1 then
    v_flame_pct := least(100.0, greatest(0.0, ((v_thr.flame_idle_v - p_flame_voltage) / v_thr.flame_idle_v) * 100.0));
  else
    v_flame_pct := 0.0;
  end if;
  v_smoke_pct := least(100.0, greatest(0.0, (p_smoke_voltage / 5.0) * 100.0));

  if p_flame_voltage <= 0.02 or p_flame_voltage >= 4.98 then
    v_flame_st := 'FAULT';
  elsif v_flame_pct >= v_thr.flame_alert_pct then
    v_flame_st := 'KEBAKARAN';
  elsif v_flame_pct >= v_thr.flame_alert_pct * 0.7 then
    v_flame_st := 'WASPADA';
  end if;

  if p_smoke_voltage <= 0.02 or p_smoke_voltage >= 4.98 then
    v_smoke_st := 'FAULT';
  elsif v_smoke_pct >= v_thr.smoke_alert_pct * 1.35 then
    v_smoke_st := 'KEBAKARAN';
  elsif v_smoke_pct >= v_thr.smoke_alert_pct then
    v_smoke_st := 'WASPADA';
  end if;

  if p_temperature_c <= -10.0 or p_temperature_c >= 85.0 then
    v_temp_st := 'FAULT';
  elsif p_temperature_c >= v_thr.temp_max_threshold_c or v_ror >= v_thr.temp_ror_limit_c_per_min * 1.25 then
    v_temp_st := 'KEBAKARAN';
  elsif p_temperature_c >= v_thr.temp_max_threshold_c - 5.0 or v_ror >= v_thr.temp_ror_limit_c_per_min then
    v_temp_st := 'WASPADA';
  end if;

  if v_flame_st = 'FAULT' or v_smoke_st = 'FAULT' or v_temp_st = 'FAULT' then
    v_computed_status := 'FAULT';
  else
    if v_flame_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;
    if v_smoke_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;
    if v_temp_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;

    if v_trig_count >= 2
       or v_flame_pct >= (v_thr.flame_alert_pct + 25.0)
       or v_dev.is_latched then
      v_computed_status := 'KEBAKARAN';
    elsif v_trig_count = 1 then
      v_computed_status := 'WASPADA';
    else
      v_computed_status := 'NORMAL';
    end if;
  end if;

  v_new_latched := v_dev.is_latched or (v_computed_status = 'KEBAKARAN');
  if v_new_latched and v_computed_status <> 'FAULT' then
    v_computed_status := 'KEBAKARAN';
  end if;

  v_new_relay := coalesce(
    p_is_relay_on,
    (v_computed_status = 'KEBAKARAN') or v_new_latched or v_dev.is_relay_forced
  );

  insert into public.fire_readings (
    device_id,
    flame_voltage,
    smoke_voltage,
    temperature_c,
    temp_ror_c_per_min,
    status,
    recorded_at
  )
  values (
    v_dev.id,
    p_flame_voltage,
    p_smoke_voltage,
    p_temperature_c,
    v_ror,
    v_computed_status,
    v_now
  )
  returning id into v_reading_id;

  update public.fire_devices
  set current_status = v_computed_status,
      is_latched = v_new_latched,
      is_relay_on = v_new_relay,
      last_seen_at = v_now,
      updated_at = v_now
  where id = v_dev.id;

  if v_dev.current_status is distinct from v_computed_status then
    case v_computed_status
      when 'KEBAKARAN' then
        v_reason := format(
          'KEBAKARAN terdeteksi di %s! Flame %s%% (%s V), Smoke %s%% (%s V), Suhu %s °C.',
          v_dev.name,
          round(v_flame_pct::numeric, 0),
          round(p_flame_voltage::numeric, 2),
          round(v_smoke_pct::numeric, 0),
          round(p_smoke_voltage::numeric, 2),
          round(p_temperature_c::numeric, 1)
        );
      when 'WASPADA' then
        v_reason := format(
          'Peringatan WASPADA di %s: Flame %s%%, Smoke %s%%, Suhu %s °C (%s °C/m).',
          v_dev.name,
          round(v_flame_pct::numeric, 0),
          round(v_smoke_pct::numeric, 0),
          round(p_temperature_c::numeric, 1),
          round(v_ror::numeric, 1)
        );
      when 'FAULT' then
        v_reason := format(
          'Gangguan pembacaan sensor/ADC pada %s (Flame %s V, Smoke %s V, Suhu %s °C).',
          v_dev.name,
          round(p_flame_voltage::numeric, 2),
          round(p_smoke_voltage::numeric, 2),
          round(p_temperature_c::numeric, 1)
        );
      else
        v_reason := format(
          'Seluruh parameter sensor di %s kembali ke rentang normal.',
          v_dev.name
        );
    end case;

    insert into public.fire_events (
      device_id,
      previous_status,
      new_status,
      trigger_reason,
      flame_voltage,
      smoke_voltage,
      temperature_c,
      created_at
    )
    values (
      v_dev.id,
      v_dev.current_status,
      v_computed_status,
      v_reason,
      p_flame_voltage,
      p_smoke_voltage,
      p_temperature_c,
      v_now
    );
  end if;

  return jsonb_build_object(
    'reading_id', v_reading_id,
    'device_id', v_dev.id,
    'current_status', v_computed_status,
    'is_latched', v_new_latched,
    'is_relay_on', v_new_relay,
    'is_relay_forced', v_dev.is_relay_forced,
    'recorded_at_wib', v_now::text,
    'thresholds', jsonb_build_object(
      'flame_idle_v', v_thr.flame_idle_v,
      'flame_alert_pct', v_thr.flame_alert_pct,
      'mq2_baseline_v', v_thr.mq2_baseline_v,
      'smoke_alert_pct', v_thr.smoke_alert_pct,
      'temp_baseline_c', v_thr.temp_baseline_c,
      'temp_max_threshold_c', v_thr.temp_max_threshold_c,
      'temp_ror_limit_c_per_min', v_thr.temp_ror_limit_c_per_min
    )
  );
end;
$function$;

revoke all on function public.ingest_fire_reading(
  text, text, double precision, double precision, double precision,
  double precision, boolean
) from public;
grant execute on function public.ingest_fire_reading(
  text, text, double precision, double precision, double precision,
  double precision, boolean
) to anon, authenticated, service_role;

-- 4. RPC Pembaruan Ambang Batas 3 Sensor
create or replace function public.update_device_thresholds(
  p_device_id uuid,
  p_flame_idle_v double precision,
  p_flame_alert_pct double precision,
  p_mq2_baseline_v double precision,
  p_smoke_alert_pct double precision,
  p_temp_baseline_c double precision,
  p_temp_max_threshold_c double precision,
  p_temp_ror_limit_c_per_min double precision
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_thr public.device_thresholds%rowtype;
  v_now timestamp(0) := private.now_wib();
begin
  if not exists (select 1 from public.fire_devices where id = p_device_id) then
    raise exception 'Perangkat panel tidak ditemukan.';
  end if;

  insert into public.device_thresholds (
    device_id,
    flame_idle_v,
    flame_alert_pct,
    mq2_baseline_v,
    smoke_alert_pct,
    temp_baseline_c,
    temp_max_threshold_c,
    temp_ror_limit_c_per_min,
    updated_at
  )
  values (
    p_device_id,
    least(5.0, greatest(1.0, p_flame_idle_v)),
    least(95.0, greatest(5.0, p_flame_alert_pct)),
    least(4.5, greatest(0.1, p_mq2_baseline_v)),
    least(95.0, greatest(5.0, p_smoke_alert_pct)),
    least(75.0, greatest(15.0, p_temp_baseline_c)),
    least(85.0, greatest(25.0, p_temp_max_threshold_c)),
    least(30.0, greatest(1.0, p_temp_ror_limit_c_per_min)),
    v_now
  )
  on conflict (device_id) do update
    set flame_idle_v = excluded.flame_idle_v,
        flame_alert_pct = excluded.flame_alert_pct,
        mq2_baseline_v = excluded.mq2_baseline_v,
        smoke_alert_pct = excluded.smoke_alert_pct,
        temp_baseline_c = excluded.temp_baseline_c,
        temp_max_threshold_c = excluded.temp_max_threshold_c,
        temp_ror_limit_c_per_min = excluded.temp_ror_limit_c_per_min,
        updated_at = v_now
  returning * into v_thr;

  return jsonb_build_object(
    'ok', true,
    'id', v_thr.id,
    'device_id', v_thr.device_id,
    'updated_at', v_thr.updated_at::text
  );
end;
$function$;

revoke all on function public.update_device_thresholds(
  uuid, double precision, double precision, double precision, double precision,
  double precision, double precision, double precision
) from public;
grant execute on function public.update_device_thresholds(
  uuid, double precision, double precision, double precision, double precision,
  double precision, double precision, double precision
) to anon, authenticated, service_role;

-- 5. RPC Verifikasi Push Dispatch (tanpa humidity_rh)
create or replace function public.verify_push_dispatch(
  p_event_id uuid,
  p_secret text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_cfg private.system_config%rowtype;
  v_evt public.fire_events%rowtype;
  v_dev_name text;
  v_dev_code text;
  v_tokens text[];
begin
  select * into v_cfg from private.system_config where id = 1;
  if not found or coalesce(p_secret, '') = '' or v_cfg.webhook_secret <> p_secret then
    raise exception 'Unauthorized webhook request.'
      using errcode = '42501';
  end if;

  select * into v_evt
  from public.fire_events
  where id = p_event_id;

  if not found then
    raise exception 'Fire event tidak ditemukan.'
      using errcode = 'P0002';
  end if;

  select d.name, d.device_code
  into v_dev_name, v_dev_code
  from public.fire_devices d
  where d.id = v_evt.device_id;

  select coalesce(array_agg(t.fcm_token), array[]::text[])
  into v_tokens
  from public.push_tokens t
  where t.is_active = true;

  return jsonb_build_object(
    'event_id', v_evt.id,
    'device_id', v_evt.device_id,
    'device_name', coalesce(v_dev_name, 'Panel Listrik'),
    'device_code', coalesce(v_dev_code, '-'),
    'previous_status', v_evt.previous_status,
    'new_status', v_evt.new_status,
    'trigger_reason', v_evt.trigger_reason,
    'temperature_c', v_evt.temperature_c,
    'flame_voltage', v_evt.flame_voltage,
    'smoke_voltage', v_evt.smoke_voltage,
    'created_at', v_evt.created_at,
    'tokens', to_jsonb(v_tokens)
  );
end;
$function$;

revoke all on function public.verify_push_dispatch(uuid, text) from public;
grant execute on function public.verify_push_dispatch(uuid, text) to service_role;

notify pgrst, 'reload schema';
