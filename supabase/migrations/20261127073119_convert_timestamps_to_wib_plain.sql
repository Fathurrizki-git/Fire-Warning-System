-- ============================================================================
-- Ubah Seluruh Kolom Waktu Menjadi Format WIB Tanpa Offset & Tanpa Mikrodetik
-- Contoh tampilan di Supabase: `2026-11-25 16:06:00`
-- ============================================================================

create or replace function private.now_wib()
returns timestamp(0)
language sql
stable
set search_path = ''
as $$
  select timezone('Asia/Jakarta', now())::timestamp(0);
$$;

revoke all on function private.now_wib() from public;
grant execute on function private.now_wib() to anon, authenticated, service_role;

alter table public.fire_devices
  alter column last_seen_at type timestamp(0)
    using timezone('Asia/Jakarta', last_seen_at)::timestamp(0),
  alter column created_at type timestamp(0)
    using timezone('Asia/Jakarta', created_at)::timestamp(0),
  alter column created_at set default timezone('Asia/Jakarta', now())::timestamp(0),
  alter column updated_at type timestamp(0)
    using timezone('Asia/Jakarta', updated_at)::timestamp(0),
  alter column updated_at set default timezone('Asia/Jakarta', now())::timestamp(0);

alter table public.device_thresholds
  alter column updated_at type timestamp(0)
    using timezone('Asia/Jakarta', updated_at)::timestamp(0),
  alter column updated_at set default timezone('Asia/Jakarta', now())::timestamp(0);

alter table public.fire_readings
  alter column recorded_at type timestamp(0)
    using timezone('Asia/Jakarta', recorded_at)::timestamp(0),
  alter column recorded_at set default timezone('Asia/Jakarta', now())::timestamp(0);

alter table public.fire_events
  alter column created_at type timestamp(0)
    using timezone('Asia/Jakarta', created_at)::timestamp(0),
  alter column created_at set default timezone('Asia/Jakarta', now())::timestamp(0),
  alter column acknowledged_at type timestamp(0)
    using timezone('Asia/Jakarta', acknowledged_at)::timestamp(0);

alter table public.push_tokens
  alter column updated_at type timestamp(0)
    using timezone('Asia/Jakarta', updated_at)::timestamp(0),
  alter column updated_at set default timezone('Asia/Jakarta', now())::timestamp(0);

-- Seluruh fungsi RPC & Cron diselaraskan memakai `private.now_wib()` (timestamp(0) WIB)
