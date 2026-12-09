-- ============================================================================
-- Force Relay Override:
-- Menambahkan kolom `is_relay_forced` pada `public.fire_devices` agar perintah
-- Force Relay dari aplikasi Flutter tetap dipertahankan saat ESP32 mengirim
-- pembacaan rutin tiap 5 detik melalui `ingest_fire_reading`.
-- ============================================================================

alter table public.fire_devices
  add column if not exists is_relay_forced boolean not null default false;

create or replace function public.set_device_relay(
  p_device_id uuid,
  p_is_relay_on boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_dev public.fire_devices%rowtype;
  v_force boolean := coalesce(p_is_relay_on, false);
begin
  update public.fire_devices
  set is_relay_forced = v_force,
      is_relay_on = case
        when v_force then true
        else (current_status = 'KEBAKARAN' or is_latched)
      end,
      updated_at = private.now_wib()
  where id = p_device_id
  returning * into v_dev;

  if not found then
    raise exception 'Perangkat panel tidak ditemukan.';
  end if;

  return jsonb_build_object(
    'ok', true,
    'device_id', v_dev.id,
    'is_relay_on', v_dev.is_relay_on,
    'is_relay_forced', v_dev.is_relay_forced
  );
end;
$$;

create or replace function public.acknowledge_fire_event(
  p_event_id uuid,
  p_inspector_name text,
  p_ack_note text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_evt public.fire_events%rowtype;
  v_clean_name text := btrim(coalesce(p_inspector_name, ''));
  v_clean_note text := btrim(coalesce(p_ack_note, ''));
  v_remaining_fire int;
  v_now timestamp(0) := private.now_wib();
begin
  if v_clean_name = '' then
    raise exception 'Nama pemeriksa wajib diisi.';
  end if;
  if v_clean_note = '' then
    raise exception 'Catatan pemeriksaan wajib diisi.';
  end if;

  update public.fire_events
  set acknowledged_at = coalesce(acknowledged_at, v_now),
      acknowledged_by_name = v_clean_name,
      ack_note = v_clean_note
  where id = p_event_id
  returning * into v_evt;

  if not found then
    raise exception 'Data event alarm tidak ditemukan.';
  end if;

  select count(*)
  into v_remaining_fire
  from public.fire_events e
  where e.device_id = v_evt.device_id
    and e.new_status = 'KEBAKARAN'
    and e.acknowledged_at is null;

  if v_remaining_fire = 0 then
    update public.fire_devices
    set is_latched = false,
        is_relay_on = is_relay_forced,
        updated_at = v_now
    where id = v_evt.device_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'event_id', v_evt.id,
    'acknowledged_at', v_evt.acknowledged_at::text,
    'acknowledged_by_name', v_evt.acknowledged_by_name
  );
end;
$$;

create or replace function public.ingest_fire_reading(
  p_device_code text,
  p_device_key text,
  p_flame_voltage double precision,
  p_smoke_voltage double precision,
  p_temperature_c double precision,
  p_humidity_rh double precision,
  p_temp_ror_c_per_min double precision default null,
  p_is_relay_on boolean default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
  v_hum_st text := 'NORMAL';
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

  if p_humidity_rh <= 1.0 or p_humidity_rh >= 99.5 then
    v_hum_st := 'FAULT';
  elsif p_humidity_rh < v_thr.humidity_min_pct - 8.0 or p_humidity_rh > v_thr.humidity_max_pct + 8.0 then
    v_hum_st := 'KEBAKARAN';
  elsif p_humidity_rh < v_thr.humidity_min_pct or p_humidity_rh > v_thr.humidity_max_pct then
    v_hum_st := 'WASPADA';
  end if;

  if v_flame_st = 'FAULT' or v_smoke_st = 'FAULT' or v_temp_st = 'FAULT' or v_hum_st = 'FAULT' then
    v_computed_status := 'FAULT';
  else
    if v_flame_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;
    if v_smoke_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;
    if v_temp_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;

    if v_trig_count >= 2
       or v_flame_pct >= (v_thr.flame_alert_pct + 25.0)
       or v_dev.is_latched then
      v_computed_status := 'KEBAKARAN';
    elsif v_trig_count = 1 or v_hum_st <> 'NORMAL' then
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
    humidity_rh,
    status,
    recorded_at
  )
  values (
    v_dev.id,
    p_flame_voltage,
    p_smoke_voltage,
    p_temperature_c,
    v_ror,
    p_humidity_rh,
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
          'Peringatan WASPADA di %s: Flame %s%%, Smoke %s%%, Suhu %s °C (%s °C/m), Humidity %s%%.',
          v_dev.name,
          round(v_flame_pct::numeric, 0),
          round(v_smoke_pct::numeric, 0),
          round(p_temperature_c::numeric, 1),
          round(v_ror::numeric, 1),
          round(p_humidity_rh::numeric, 0)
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
      humidity_rh,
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
      p_humidity_rh,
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
      'temp_ror_limit_c_per_min', v_thr.temp_ror_limit_c_per_min,
      'humidity_min_pct', v_thr.humidity_min_pct,
      'humidity_max_pct', v_thr.humidity_max_pct
    )
  );
end;
$$;

notify pgrst, 'reload schema';
