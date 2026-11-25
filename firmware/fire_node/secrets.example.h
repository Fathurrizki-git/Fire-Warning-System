#pragma once

// Salin file ini menjadi `secrets.h` (sudah di-ignore oleh Git) lalu isi Wi-Fi Anda.
#define WIFI_SSID        "NAMA_WIFI_PANEL"
#define WIFI_PASSWORD    "PASSWORD_WIFI_PANEL"

// Endpoint & Publishable Key Supabase (Early Fire Warning System)
#define SUPABASE_URL          "https://wajmapgkcxnqqcqbdbnp.supabase.co"
#define SUPABASE_PUBLISHABLE  "sb_publishable_RhpZTd4PdAr_i9LYhNAd3A_X2wimo-V"

// Identitas & Kunci Perangkat ESP32 (diverifikasi dengan bcrypt di RPC `ingest_fire_reading`)
#define EFW_DEVICE_CODE       "ESP32-32U-01"
#define EFW_DEVICE_SECRET     "efw-kti-esp32-01-secret-2026"
