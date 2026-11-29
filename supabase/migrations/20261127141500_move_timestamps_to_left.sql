-- ============================================================================
-- Pindahkan Seluruh Kolom Timestamp (timestamptz) ke Posisi Paling Kiri
-- Aman 100%: Transaksi atomik (BEGIN..COMMIT), seluruh data eksisting disalin,
-- sequence identity disinkronkan, serta RLS, Index, Trigger, & Realtime dipasang ulang.
-- ============================================================================

begin;

lock table
  public.fire_devices,
  public.device_thresholds,
  public.fire_readings,
  public.fire_events,
  public.push_tokens
in access exclusive mode;

-- 1. Buat tabel baru dengan kolom timestamp berada di sebelah kiri
create table public.fire_devices_new (
  last_seen_at timestamptz,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  id uuid primary key default gen_random_uuid(),
  device_code text not null unique,
  name text not null,
  current_status text not null default 'OFFLINE'
    check (current_status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  is_latched boolean not null default false,
  is_relay_on boolean not null default false,
  device_key_hash text not null
);

create table public.device_thresholds_new (
  updated_at timestamptz not null default now(),
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null unique references public.fire_devices_new(id) on delete cascade,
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
  constraint chk_device_thresholds_humidity_lt check (humidity_min_pct < humidity_max_pct)
);

create table public.fire_readings_new (
  recorded_at timestamptz not null default now(),
  id bigint generated always as identity primary key,
  device_id uuid not null references public.fire_devices_new(id) on delete cascade,
  status text not null
    check (status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  flame_voltage double precision not null,
  smoke_voltage double precision not null,
  temperature_c double precision not null,
  temp_ror_c_per_min double precision not null default 0.0,
  humidity_rh double precision not null
);

create table public.fire_events_new (
  created_at timestamptz not null default now(),
  acknowledged_at timestamptz,
  id uuid primary key default gen_random_uuid(),
  device_id uuid not null references public.fire_devices_new(id) on delete cascade,
  previous_status text
    check (previous_status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  new_status text not null
    check (new_status in ('NORMAL', 'WASPADA', 'KEBAKARAN', 'FAULT', 'OFFLINE')),
  trigger_reason text not null,
  acknowledged_by_name text,
  ack_note text,
  flame_voltage double precision not null default 0.0,
  smoke_voltage double precision not null default 0.0,
  temperature_c double precision not null default 0.0,
  humidity_rh double precision not null default 0.0
);

create table public.push_tokens_new (
  updated_at timestamptz not null default now(),
  id uuid primary key default gen_random_uuid(),
  fcm_token text not null unique,
  device_label text,
  is_active boolean not null default true
);

-- 2. Salin seluruh data eksisting tanpa kehilangan 1 baris pun
insert into public.fire_devices_new (
  last_seen_at, updated_at, created_at, id, device_code, name,
  current_status, is_latched, is_relay_on, device_key_hash
)
select
  last_seen_at, updated_at, created_at, id, device_code, name,
  current_status, is_latched, is_relay_on, device_key_hash
from public.fire_devices;

insert into public.device_thresholds_new (
  updated_at, id, device_id,
  flame_idle_v, flame_alert_pct, mq2_baseline_v, smoke_alert_pct,
  temp_baseline_c, temp_max_threshold_c, temp_ror_limit_c_per_min,
  humidity_min_pct, humidity_max_pct
)
select
  updated_at, id, device_id,
  flame_idle_v, flame_alert_pct, mq2_baseline_v, smoke_alert_pct,
  temp_baseline_c, temp_max_threshold_c, temp_ror_limit_c_per_min,
  humidity_min_pct, humidity_max_pct
from public.device_thresholds;

insert into public.fire_readings_new (
  recorded_at, id, device_id, status,
  flame_voltage, smoke_voltage, temperature_c, temp_ror_c_per_min, humidity_rh
)
overriding system value
select
  recorded_at, id, device_id, status,
  flame_voltage, smoke_voltage, temperature_c, temp_ror_c_per_min, humidity_rh
from public.fire_readings
order by id asc;

insert into public.fire_events_new (
  created_at, acknowledged_at, id, device_id,
  previous_status, new_status, trigger_reason,
  acknowledged_by_name, ack_note,
  flame_voltage, smoke_voltage, temperature_c, humidity_rh
)
select
  created_at, acknowledged_at, id, device_id,
  previous_status, new_status, trigger_reason,
  acknowledged_by_name, ack_note,
  flame_voltage, smoke_voltage, temperature_c, humidity_rh
from public.fire_events;

insert into public.push_tokens_new (
  updated_at, id, fcm_token, device_label, is_active
)
select
  updated_at, id, fcm_token, device_label, is_active
from public.push_tokens;

-- 3. Ganti tabel lama dengan tabel baru
drop table public.device_thresholds;
drop table public.fire_readings;
drop table public.fire_events;
drop table public.push_tokens;
drop table public.fire_devices;

alter table public.fire_devices_new rename to fire_devices;
alter table public.device_thresholds_new rename to device_thresholds;
alter table public.fire_readings_new rename to fire_readings;
alter table public.fire_events_new rename to fire_events;
alter table public.push_tokens_new rename to push_tokens;

-- 4. Sinkronkan nomor urut identity `fire_readings.id`
select setval(
  pg_get_serial_sequence('public.fire_readings', 'id'),
  coalesce((select max(id) from public.fire_readings), 1),
  (select count(*) > 0 from public.fire_readings)
);

-- 5. Pasang kembali Index
create index fire_readings_device_recorded_idx
  on public.fire_readings (device_id, recorded_at desc);

create index fire_events_device_created_idx
  on public.fire_events (device_id, created_at desc);

create index fire_events_unack_idx
  on public.fire_events (device_id, created_at desc)
  where acknowledged_at is null and new_status in ('WASPADA', 'KEBAKARAN', 'FAULT');

create index push_tokens_active_idx
  on public.push_tokens (updated_at desc)
  where is_active = true;

-- 6. Pasang kembali RLS, Hak Akses, Policy, Trigger, & Realtime
alter table public.fire_devices enable row level security;
alter table public.device_thresholds enable row level security;
alter table public.fire_readings enable row level security;
alter table public.fire_events enable row level security;
alter table public.push_tokens enable row level security;

revoke insert, update, delete, truncate
  on public.fire_devices, public.device_thresholds, public.fire_readings, public.fire_events
  from anon, authenticated;

revoke all on public.push_tokens from anon, authenticated;

grant select
  on public.fire_devices, public.device_thresholds, public.fire_readings, public.fire_events
  to anon, authenticated;

create policy "fire_devices_select_public"
  on public.fire_devices for select to anon, authenticated using (true);

create policy "device_thresholds_select_public"
  on public.device_thresholds for select to anon, authenticated using (true);

create policy "fire_readings_select_public"
  on public.fire_readings for select to anon, authenticated using (true);

create policy "fire_events_select_public"
  on public.fire_events for select to anon, authenticated using (true);

create policy "push_tokens_service_role_all"
  on public.push_tokens for all to service_role using (true) with check (true);

create trigger trg_ensure_device_thresholds
  after insert on public.fire_devices
  for each row execute function private.ensure_device_thresholds_row();

create trigger trg_fire_events_push
  after insert on public.fire_events
  for each row execute function private.dispatch_fire_event_push();

alter publication supabase_realtime add table public.fire_devices;
alter publication supabase_realtime add table public.device_thresholds;
alter publication supabase_realtime add table public.fire_readings;
alter publication supabase_realtime add table public.fire_events;

-- 7. Segarkan kompilasi fungsi RPC (%rowtype) pada seluruh koneksi pool aktif
do $$
declare
  fn record;
begin
  for fn in
    select p.oid
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'private')
      and p.proname in (
        'ingest_fire_reading',
        'acknowledge_fire_event',
        'update_device_thresholds',
        'set_device_relay',
        'verify_push_dispatch',
        'mark_stale_devices_offline'
      )
  loop
    execute pg_get_functiondef(fn.oid);
  end loop;
end;
$$;

notify pgrst, 'reload schema';

commit;
