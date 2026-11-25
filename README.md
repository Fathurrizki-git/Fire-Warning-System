# Sistem Deteksi Dini Kebakaran Berbasis IoT (ESP32 + Supabase + Flutter)

Prototipe sistem peringatan dini (*early warning*) kebakaran untuk panel listrik berbasis **ESP32-WROOM-32U**, **Supabase**, dan aplikasi mobile **Flutter** (Android).

> **Catatan Batasan:** Sistem ini merupakan prototipe peringatan dini dan **bukan pengganti** sistem alarm kebakaran tersertifikasi standar SNI 03-3985-2000 / NFPA 72.

## Struktur Repository

- `firmware/` — Sketch Arduino IDE untuk ESP32 (`fire_node/`) serta program uji modul satu per satu (`hardware_tests/`).
- `supabase/` — Skrip migrasi SQL (`migrations/`) untuk tabel, RLS, RPC, webhook, `pg_cron`, serta Edge Function (`functions/send-fire-push/`).
- `mobile_app/` — Aplikasi Android berbasis Flutter (Riverpod, Supabase Realtime, FCM, `fl_chart`).
- `docs/` — Dokumentasi pengkabelan dan catatan hasil pengujian/kalibrasi untuk laporan.

## Menjalankan Aplikasi Mobile (`mobile_app`)

### 1. Mode Dummy / UI (Tanpa Backend)
Langsung jalankan dari VS Code (**Run and Debug → Mobile App (Mode Dummy)**) atau lewat terminal:

```powershell
cd mobile_app
flutter run
```

### 2. Mode Live Supabase
Salin `mobile_app/env.example.json` menjadi `mobile_app/env.json`, isi `SUPABASE_URL` dan `SUPABASE_ANON_KEY`, lalu jalankan:

```powershell
cd mobile_app
flutter run --dart-define-from-file=env.json
```
