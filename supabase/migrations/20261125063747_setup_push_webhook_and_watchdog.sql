-- ============================================================================
-- Early Fire Warning System - Push Webhook & pg_cron Offline Watchdog
-- ============================================================================

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- 1. Internal Config Table (non-exposed `private` schema)
create table if not exists private.system_config (
  id int primary key default 1 check (id = 1),
  project_url text not null,
  webhook_secret text not null,
  updated_at timestamptz not null default now()
);

revoke all on table private.system_config from public, anon, authenticated;

insert into private.system_config (id, project_url, webhook_secret)
values (
  1,
  'https://wajmapgkcxnqqcqbdbnp.supabase.co',
  encode(extensions.gen_random_bytes(24), 'hex')
)
on conflict (id) do nothing;

-- 2. Service-Role Verification RPC for Edge Function `send-fire-push`
create or replace function public.verify_push_dispatch(
  p_event_id uuid,
  p_secret text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
    'humidity_rh', v_evt.humidity_rh,
    'created_at', v_evt.created_at,
    'tokens', to_jsonb(v_tokens)
  );
end;
$$;

revoke all on function public.verify_push_dispatch(uuid, text) from public, anon, authenticated;
grant execute on function public.verify_push_dispatch(uuid, text) to service_role;

-- 3. Manual Relay Control RPC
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
begin
  update public.fire_devices
  set is_relay_on = coalesce(p_is_relay_on, false),
      updated_at = now()
  where id = p_device_id
  returning * into v_dev;

  if not found then
    raise exception 'Perangkat panel tidak ditemukan.';
  end if;

  return jsonb_build_object(
    'ok', true,
    'device_id', v_dev.id,
    'is_relay_on', v_dev.is_relay_on
  );
end;
$$;

revoke all on function public.set_device_relay(uuid, boolean) from public;
grant execute on function public.set_device_relay(uuid, boolean) to anon, authenticated, service_role;

-- 4. Trigger: Dispatch Urgent Fire Events to Edge Function `send-fire-push`
create or replace function private.dispatch_fire_event_push()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_cfg private.system_config%rowtype;
begin
  if new.new_status in ('KEBAKARAN', 'WASPADA', 'FAULT', 'OFFLINE') then
    select * into v_cfg from private.system_config where id = 1;
    if found and v_cfg.project_url <> '' then
      perform net.http_post(
        url := v_cfg.project_url || '/functions/v1/send-fire-push',
        headers := jsonb_build_object(
          'Content-Type', 'application/json',
          'x-efw-webhook-secret', v_cfg.webhook_secret
        ),
        body := jsonb_build_object(
          'event_id', new.id
        )
      );
    end if;
  end if;
  return new;
end;
$$;

revoke all on function private.dispatch_fire_event_push() from public, anon, authenticated;

create or replace trigger trg_fire_events_push
  after insert on public.fire_events
  for each row
  execute function private.dispatch_fire_event_push();

-- 5. Cron Job: 60-Second OFFLINE Watchdog
create or replace function private.mark_stale_devices_offline()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  rec record;
  v_last record;
  v_count int := 0;
  v_now timestamptz := now();
begin
  for rec in
    select id, name, current_status
    from public.fire_devices
    where current_status <> 'OFFLINE'
      and last_seen_at is not null
      and last_seen_at < v_now - interval '60 seconds'
    for update skip locked
  loop
    select flame_voltage, smoke_voltage, temperature_c, humidity_rh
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
      humidity_rh,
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
      coalesce(v_last.humidity_rh, 0.0),
      v_now
    );

    v_count := v_count + 1;
  end loop;

  return v_count;
end;
$$;

revoke all on function private.mark_stale_devices_offline() from public, anon, authenticated;

do $$
begin
  if not exists (select 1 from cron.job where jobname = 'efw-mark-offline-every-minute') then
    perform cron.schedule(
      'efw-mark-offline-every-minute',
      '* * * * *',
      'select private.mark_stale_devices_offline();'
    );
  end if;
end;
$$;
