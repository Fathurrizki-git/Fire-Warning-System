-- ============================================================================
-- Early Fire Warning System - Core Schema, RLS, Realtime, & RPC Functions
-- ============================================================================

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create extension if not exists pgcrypto with schema extensions;

-- ----------------------------------------------------------------------------
-- 1. Table: public.fire_devices
-- ----------------------------------------------------------------------------
create table if not exists public.fire_devices (
  id uuid primary key default gen_random_uuid(),
  device_code text not null unique,
  name text not null,
  device_key_hash text not null,
  current_status text not null default 'OFFLINE'
    check (current_status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  is_latched boolean not null default false,
  is_relay_on boolean not null default false,
  last_seen_at timestamptz,
  flame_idle_v double precision not null default 3.40
    check (flame_idle_v between 1.0 and 5.0),
  flame_alert_pct double precision not null default 45.0
    check (flame_alert_pct between 5.0 and 95.0),
  mq2_baseline_v double precision not null default 0.65
    check (mq2_baseline_v between 0.05 and 4.8),
  smoke_alert_pct double precision not null default 30.0
    check (smoke_alert_pct between 5.0 and 95.0),
  temp_baseline_c double precision not null default 42.0
    check (temp_baseline_c between 10.0 and 80.0),
  temp_max_threshold_c double precision not null default 60.0
    check (temp_max_threshold_c between 25.0 and 90.0),
  temp_ror_limit_c_per_min double precision not null default 6.0
    check (temp_ror_limit_c_per_min between 0.5 and 40.0),
  humidity_min_pct double precision not null default 25.0
    check (humidity_min_pct between 1.0 and 85.0),
  humidity_max_pct double precision not null default 85.0
    check (humidity_max_pct between 20.0 and 99.5),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint humidity_min_lt_max check (humidity_min_pct < humidity_max_pct)
);

-- ----------------------------------------------------------------------------
-- 2. Table: public.fire_readings
-- ----------------------------------------------------------------------------
create table if not exists public.fire_readings (
  id bigint generated always as identity primary key,
  device_id uuid not null references public.fire_devices(id) on delete cascade,
  flame_voltage double precision not null,
  smoke_voltage double precision not null,
  temperature_c double precision not null,
  temp_ror_c_per_min double precision not null default 0.0,
  humidity_rh double precision not null,
  status text not null
    check (status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  recorded_at timestamptz not null default now()
);

create index if not exists fire_readings_device_recorded_idx
  on public.fire_readings (device_id, recorded_at desc);

-- ----------------------------------------------------------------------------
-- 3. Table: public.fire_events
-- ----------------------------------------------------------------------------
create table if not exists public.fire_events (
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null references public.fire_devices(id) on delete cascade,
  previous_status text
    check (previous_status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  new_status text not null
    check (new_status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  trigger_reason text not null,
  flame_voltage double precision not null default 0.0,
  smoke_voltage double precision not null default 0.0,
  temperature_c double precision not null default 0.0,
  humidity_rh double precision not null default 0.0,
  created_at timestamptz not null default now(),
  acknowledged_at timestamptz,
  acknowledged_by_name text,
  ack_note text
);

create index if not exists fire_events_device_created_idx
  on public.fire_events (device_id, created_at desc);

create index if not exists fire_events_unack_idx
  on public.fire_events (device_id, created_at desc)
  where acknowledged_at is null and new_status in ('WASPADA', 'KEBAKARAN', 'FAULT');

-- ----------------------------------------------------------------------------
-- 4. Table: public.push_tokens
-- ----------------------------------------------------------------------------
create table if not exists public.push_tokens (
  id uuid primary key default gen_random_uuid(),
  fcm_token text not null unique,
  device_label text,
  is_active boolean not null default true,
  updated_at timestamptz not null default now()
);

create index if not exists push_tokens_active_idx
  on public.push_tokens (updated_at desc)
  where is_active = true;

-- ----------------------------------------------------------------------------
-- 5. Row Level Security (RLS) & Privileges
-- ----------------------------------------------------------------------------
alter table public.fire_devices enable row level security;
alter table public.fire_readings enable row level security;
alter table public.fire_events enable row level security;
alter table public.push_tokens enable row level security;

revoke insert, update, delete, truncate
  on public.fire_devices, public.fire_readings, public.fire_events
  from anon, authenticated;

revoke all on public.push_tokens from anon, authenticated;

grant select
  on public.fire_devices, public.fire_readings, public.fire_events
  to anon, authenticated;

create policy "fire_devices_select_public"
  on public.fire_devices for select
  to anon, authenticated
  using (true);

create policy "fire_readings_select_public"
  on public.fire_readings for select
  to anon, authenticated
  using (true);

create policy "fire_events_select_public"
  on public.fire_events for select
  to anon, authenticated
  using (true);

create policy "push_tokens_service_role_all"
  on public.push_tokens for all
  to service_role
  using (true)
  with check (true);

-- ----------------------------------------------------------------------------
-- 6. Supabase Realtime Publication
-- ----------------------------------------------------------------------------
alter publication supabase_realtime add table public.fire_devices;
alter publication supabase_realtime add table public.fire_readings;
alter publication supabase_realtime add table public.fire_events;

-- ----------------------------------------------------------------------------
-- 7. Helper & RPC Functions
-- ----------------------------------------------------------------------------
create or replace function private.set_device_api_key(
  p_device_code text,
  p_plain_key text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if length(btrim(coalesce(p_plain_key, ''))) < 12 then
    raise exception 'Device API key minimal 12 karakter.';
  end if;

  update public.fire_devices
  set device_key_hash = extensions.crypt(p_plain_key, extensions.gen_salt('bf', 10)),
      updated_at = now()
  where device_code = p_device_code;

  if not found then
    raise exception 'Device code % tidak ditemukan.', p_device_code;
  end if;
end;
$$;

revoke all on function private.set_device_api_key(text, text) from public, anon, authenticated;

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
  v_prev_temp double precision;
  v_prev_time timestamptz;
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
  v_now timestamptz := now();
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

  if v_dev.flame_idle_v > 0.1 then
    v_flame_pct := least(100.0, greatest(0.0, ((v_dev.flame_idle_v - p_flame_voltage) / v_dev.flame_idle_v) * 100.0));
  else
    v_flame_pct := 0.0;
  end if;
  v_smoke_pct := least(100.0, greatest(0.0, (p_smoke_voltage / 5.0) * 100.0));

  if p_flame_voltage <= 0.02 or p_flame_voltage >= 4.98 then
    v_flame_st := 'FAULT';
  elsif v_flame_pct >= v_dev.flame_alert_pct then
    v_flame_st := 'KEBAKARAN';
  elsif v_flame_pct >= v_dev.flame_alert_pct * 0.7 then
    v_flame_st := 'WASPADA';
  end if;

  if p_smoke_voltage <= 0.02 or p_smoke_voltage >= 4.98 then
    v_smoke_st := 'FAULT';
  elsif v_smoke_pct >= v_dev.smoke_alert_pct * 1.35 then
    v_smoke_st := 'KEBAKARAN';
  elsif v_smoke_pct >= v_dev.smoke_alert_pct then
    v_smoke_st := 'WASPADA';
  end if;

  if p_temperature_c <= -10.0 or p_temperature_c >= 85.0 then
    v_temp_st := 'FAULT';
  elsif p_temperature_c >= v_dev.temp_max_threshold_c or v_ror >= v_dev.temp_ror_limit_c_per_min * 1.25 then
    v_temp_st := 'KEBAKARAN';
  elsif p_temperature_c >= v_dev.temp_max_threshold_c - 5.0 or v_ror >= v_dev.temp_ror_limit_c_per_min then
    v_temp_st := 'WASPADA';
  end if;

  if p_humidity_rh <= 1.0 or p_humidity_rh >= 99.5 then
    v_hum_st := 'FAULT';
  elsif p_humidity_rh < v_dev.humidity_min_pct - 8.0 or p_humidity_rh > v_dev.humidity_max_pct + 8.0 then
    v_hum_st := 'KEBAKARAN';
  elsif p_humidity_rh < v_dev.humidity_min_pct or p_humidity_rh > v_dev.humidity_max_pct then
    v_hum_st := 'WASPADA';
  end if;

  if v_flame_st = 'FAULT' or v_smoke_st = 'FAULT' or v_temp_st = 'FAULT' or v_hum_st = 'FAULT' then
    v_computed_status := 'FAULT';
  else
    if v_flame_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;
    if v_smoke_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;
    if v_temp_st <> 'NORMAL' then v_trig_count := v_trig_count + 1; end if;

    if v_trig_count >= 2
       or v_flame_pct >= (v_dev.flame_alert_pct + 25.0)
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

  v_new_relay := coalesce(p_is_relay_on, (v_computed_status = 'KEBAKARAN') or v_new_latched);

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
    'thresholds', jsonb_build_object(
      'flame_idle_v', v_dev.flame_idle_v,
      'flame_alert_pct', v_dev.flame_alert_pct,
      'mq2_baseline_v', v_dev.mq2_baseline_v,
      'smoke_alert_pct', v_dev.smoke_alert_pct,
      'temp_baseline_c', v_dev.temp_baseline_c,
      'temp_max_threshold_c', v_dev.temp_max_threshold_c,
      'temp_ror_limit_c_per_min', v_dev.temp_ror_limit_c_per_min,
      'humidity_min_pct', v_dev.humidity_min_pct,
      'humidity_max_pct', v_dev.humidity_max_pct
    )
  );
end;
$$;

revoke all on function public.ingest_fire_reading(
  text, text, double precision, double precision, double precision, double precision, double precision, boolean
) from public;
grant execute on function public.ingest_fire_reading(
  text, text, double precision, double precision, double precision, double precision, double precision, boolean
) to anon, authenticated, service_role;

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
  v_now timestamptz := now();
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
        is_relay_on = false,
        updated_at = v_now
    where id = v_evt.device_id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'event_id', v_evt.id,
    'acknowledged_at', v_evt.acknowledged_at,
    'acknowledged_by_name', v_evt.acknowledged_by_name
  );
end;
$$;

revoke all on function public.acknowledge_fire_event(uuid, text, text) from public;
grant execute on function public.acknowledge_fire_event(uuid, text, text) to anon, authenticated, service_role;

create or replace function public.update_device_thresholds(
  p_device_id uuid,
  p_flame_idle_v double precision,
  p_flame_alert_pct double precision,
  p_mq2_baseline_v double precision,
  p_smoke_alert_pct double precision,
  p_temp_baseline_c double precision,
  p_temp_max_threshold_c double precision,
  p_temp_ror_limit_c_per_min double precision,
  p_humidity_min_pct double precision,
  p_humidity_max_pct double precision
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_min_hum double precision := least(80.0, greatest(5.0, p_humidity_min_pct));
  v_max_hum double precision := least(99.0, greatest(30.0, p_humidity_max_pct));
  v_dev public.fire_devices%rowtype;
begin
  if v_min_hum >= v_max_hum then
    raise exception 'Batas minimum kelembapan harus lebih kecil dari batas maksimum.';
  end if;

  update public.fire_devices
  set flame_idle_v = least(5.0, greatest(1.0, p_flame_idle_v)),
      flame_alert_pct = least(95.0, greatest(5.0, p_flame_alert_pct)),
      mq2_baseline_v = least(4.5, greatest(0.1, p_mq2_baseline_v)),
      smoke_alert_pct = least(95.0, greatest(5.0, p_smoke_alert_pct)),
      temp_baseline_c = least(75.0, greatest(15.0, p_temp_baseline_c)),
      temp_max_threshold_c = least(85.0, greatest(25.0, p_temp_max_threshold_c)),
      temp_ror_limit_c_per_min = least(30.0, greatest(1.0, p_temp_ror_limit_c_per_min)),
      humidity_min_pct = v_min_hum,
      humidity_max_pct = v_max_hum,
      updated_at = now()
  where id = p_device_id
  returning * into v_dev;

  if not found then
    raise exception 'Perangkat panel tidak ditemukan.';
  end if;

  return jsonb_build_object(
    'ok', true,
    'device_id', v_dev.id,
    'updated_at', v_dev.updated_at
  );
end;
$$;

revoke all on function public.update_device_thresholds(
  uuid, double precision, double precision, double precision, double precision,
  double precision, double precision, double precision, double precision, double precision
) from public;
grant execute on function public.update_device_thresholds(
  uuid, double precision, double precision, double precision, double precision,
  double precision, double precision, double precision, double precision, double precision
) to anon, authenticated, service_role;

create or replace function public.register_push_token(
  p_fcm_token text,
  p_device_label text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_token text := btrim(coalesce(p_fcm_token, ''));
  v_id uuid;
begin
  if length(v_token) < 20 then
    raise exception 'Format FCM token tidak valid.';
  end if;

  insert into public.push_tokens (fcm_token, device_label, is_active, updated_at)
  values (v_token, nullif(btrim(coalesce(p_device_label, '')), ''), true, now())
  on conflict (fcm_token) do update
    set device_label = coalesce(excluded.device_label, public.push_tokens.device_label),
        is_active = true,
        updated_at = now()
  returning id into v_id;

  return jsonb_build_object('ok', true, 'id', v_id);
end;
$$;

revoke all on function public.register_push_token(text, text) from public;
grant execute on function public.register_push_token(text, text) to anon, authenticated, service_role;

create or replace function public.get_trend_readings(
  p_device_id uuid,
  p_range text default '1h'
)
returns table (
  id bigint,
  device_id uuid,
  flame_voltage double precision,
  smoke_voltage double precision,
  temperature_c double precision,
  temp_ror_c_per_min double precision,
  humidity_rh double precision,
  status text,
  recorded_at timestamptz
)
language plpgsql
stable
security invoker
set search_path = ''
as $$
begin
  if lower(coalesce(p_range, '1h')) = '1h' then
    return query
    select r.id, r.device_id, r.flame_voltage, r.smoke_voltage,
           r.temperature_c, r.temp_ror_c_per_min, r.humidity_rh,
           r.status, r.recorded_at
    from public.fire_readings r
    where r.device_id = p_device_id
      and r.recorded_at >= now() - interval '1 hour'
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
      avg(r.humidity_rh)::double precision as humidity_rh,
      (array_agg(r.status order by r.recorded_at desc))[1] as status,
      date_bin('10 minutes', r.recorded_at, timestamptz '2026-01-01 00:00:00+00') as recorded_at
    from public.fire_readings r
    where r.device_id = p_device_id
      and r.recorded_at >= now() - interval '24 hours'
    group by r.device_id, date_bin('10 minutes', r.recorded_at, timestamptz '2026-01-01 00:00:00+00')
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
      avg(r.humidity_rh)::double precision as humidity_rh,
      (array_agg(r.status order by r.recorded_at desc))[1] as status,
      date_bin('4 hours', r.recorded_at, timestamptz '2026-01-01 00:00:00+00') as recorded_at
    from public.fire_readings r
    where r.device_id = p_device_id
      and r.recorded_at >= now() - interval '30 days'
    group by r.device_id, date_bin('4 hours', r.recorded_at, timestamptz '2026-01-01 00:00:00+00')
    order by recorded_at asc;
  end if;
end;
$$;

grant execute on function public.get_trend_readings(uuid, text) to anon, authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 8. Seed Default Device: Panel Trafo 1 (ESP32-32U-01)
-- ----------------------------------------------------------------------------
insert into public.fire_devices (
  device_code,
  name,
  device_key_hash,
  current_status,
  is_latched,
  is_relay_on
)
values (
  'ESP32-32U-01',
  'Panel Trafo 1',
  extensions.crypt('efw-kti-esp32-01-secret-2026', extensions.gen_salt('bf', 10)),
  'OFFLINE',
  false,
  false
)
on conflict (device_code) do nothing;
