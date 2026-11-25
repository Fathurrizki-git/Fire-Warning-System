-- Jalankan skrip ini di Supabase SQL Editor untuk menghapus 9 kolom threshold lama
-- dari tabel `public.fire_devices` setelah tabel `public.device_thresholds` aktif.

alter table public.fire_devices
  drop constraint if exists humidity_min_lt_max,
  drop column if exists flame_idle_v,
  drop column if exists flame_alert_pct,
  drop column if exists mq2_baseline_v,
  drop column if exists smoke_alert_pct,
  drop column if exists temp_baseline_c,
  drop column if exists temp_max_threshold_c,
  drop column if exists temp_ror_limit_c_per_min,
  drop column if exists humidity_min_pct,
  drop column if exists humidity_max_pct;
