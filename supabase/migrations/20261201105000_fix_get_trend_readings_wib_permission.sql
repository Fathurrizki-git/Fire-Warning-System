-- ============================================================================
-- Fix: Hapus pemanggilan `private.now_wib()` di `public.get_trend_readings`
-- `get_trend_readings` bersifat SECURITY INVOKER (berjalan sebagai role `anon`),
-- sementara skema `private` dikunci dari `anon`/`authenticated` sehingga memicu
-- error 42501 (`permission denied for schema private`) saat Flutter memuat data.
-- ============================================================================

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
  humidity_rh double precision,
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
           r.temperature_c, r.temp_ror_c_per_min, r.humidity_rh,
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
      avg(r.humidity_rh)::double precision as humidity_rh,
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
      avg(r.humidity_rh)::double precision as humidity_rh,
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
