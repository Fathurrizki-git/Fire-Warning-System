# Sistem Deteksi Dini Kebakaran Panel Listrik Berbasis IoT (ESP32-WROOM-32U + Supabase + Flutter)

Repositori ini berisi kode sumber lengkap prototipe **Sistem Peringatan Dini (*Early Fire Warning System*) Kebakaran Panel Listrik** (studi implementasi: **Panel Trafo 1 — PT Krakatau Tirta Industri**) yang mengintegrasikan node sensor mikrokontroler **ESP32-WROOM-32U**, backend cloud **Supabase** (PostgreSQL, Row Level Security, Realtime, `pg_cron`, `pg_net`, & Edge Functions), serta aplikasi pemantauan mobile **Flutter** (Android) dengan dukungan notifikasi darurat **Firebase Cloud Messaging (FCM)**.

> **Catatan Batasan Keselamatan:** Sistem ini dirancang sebagai prototipe pemantauan dan peringatan dini (*early warning*) gejala termal/asap/api pada ruang atau panel listrik, dan **bukan pengganti** instalasi sistem deteksi serta proteksi kebakaran tersertifikasi standar **SNI 03-3985-2000** maupun **NFPA 72**.

---

## Daftar Isi

1. [Arsitektur Sistem End-to-End](#1-arsitektur-sistem-end-to-end)
2. [Struktur Direktori Repository](#2-struktur-direktori-repository)
3. [Spesifikasi Perangkat Keras & Pemetaan Pin ESP32-WROOM-32U](#3-spesifikasi-perangkat-keras--pemetaan-pin-esp32-wroom-32u)
4. [Formula Sensor, Ambang Batas, & Logika Evaluasi Status](#4-formula-sensor-ambang-batas--logika-evaluasi-status)
5. [Dokumentasi Firmware ESP32-WROOM-32U (`firmware/`)](#5-dokumentasi-firmware-esp32-wroom-32u-firmware)
6. [Dokumentasi Backend Supabase (`supabase/`)](#6-dokumentasi-backend-supabase-supabase)
7. [Dokumentasi Aplikasi Mobile Flutter (`mobile_app/`)](#7-dokumentasi-aplikasi-mobile-flutter-mobile_app)
8. [Panduan Instalasi & Menjalankan Sistem](#8-panduan-instalasi--menjalankan-sistem)
9. [Keamanan Kredensial & Berkas Rahasia](#9-keamanan-kredensial--berkas-rahasia)

---

## 1. Arsitektur Sistem End-to-End

Sistem bekerja secara hibrida (**proteksi lokal *fail-safe*** di sisi panel + **sinkronisasi *cloud real-time*** dua arah):

```mermaid
flowchart TD
    subgraph EDGE["Node Panel Listrik (ESP32-WROOM-32U)"]
        S1["Flame Sensor SEN-0004 (AO)"] --> ADS["ADC Eksternal ADS1115 (I2C 0x48)"]
        S1["Flame Sensor SEN-0004 (AO)"] --> ADS["ADC Eksternal ADS1115 (Wire 0x48)"]
        S2["Smoke Sensor MQ-2 (AO)"] --> ADS
        S3["Temp & Humidity AHT20 (I2C 0x38)"] --> MCU["ESP32-WROOM-32U (Loop Non-Blocking + WDT 15s)"]
        S3A["AHT20 #1 (Wire 0x38 - GPIO21/22)"] --> MCU["ESP32-WROOM-32U (Loop Non-Blocking + WDT 15s)"]
        S3B["AHT20 #2 (Wire1 0x38 - GPIO19/18)"] --> MCU
        ADS --> MCU
        MCU --> EVAL["Evaluator Lokal 2 Hz (Voting + RoR + Debounce 2s + NVS)"]
        EVAL --> RELAY["Relay Panel GPIO26 (Fail-Safe Lokal + Latch)"]
        EVAL --> LCD["LCD I2C 16x2 (0x27 / 0x3F)"]
        MCU --> EVAL["Evaluator Lokal 2 Hz (max T1,T2 + RoR + Debounce 2s + NVS)"]
        EVAL --> RELAY["Relay Panel GPIO26 (Active-HIGH Fail-Safe + Latch)"]
        EVAL --> LCD["LCD I2C 16x2 (Wire 0x27 / 0x3F)"]
        BTN["Tombol BOOT (GPIO0, tahan 2 dtk)"] --> EVAL
    end

    subgraph CLOUD["Backend Cloud (Supabase)"]
        RPC["RPC: ingest_fire_reading (Verifikasi bcrypt + Evaluasi Server)"]
        DB[("PostgreSQL + RLS (fire_devices, device_thresholds, fire_readings, fire_events, push_tokens)")]
        CRON["pg_cron Watchdog (tiap 1 mnt, OFFLINE > 60 dtk)"]
        WEBHOOK["Trigger pg_net -> Edge Function send-fire-push"]
        FCM["Firebase Cloud Messaging HTTP v1 (early_fire_alarm_v2)"]
        RT["Supabase Realtime (WebSocket)"]
    end

    subgraph APP["Aplikasi Mobile (Flutter Android)"]
        UI["Dashboard | Trendline | Setting (Riverpod + Polling 5 dtk)"]
        NOTIF["Pop-up Riwayat Event & Dialog Acknowledge"]
    end

    MCU -- "HTTPS POST tiap 5 dtk / instan saat alarm" --> RPC
    RPC -- "JSON: status, is_latched, is_relay_on, thresholds" --> MCU
    RPC --> DB
    CRON --> DB
    DB --> RT
    DB --> WEBHOOK
    WEBHOOK --> FCM
    FCM -- "Push Notification Prioritas Maksimum" --> APP
    RT -- "Stream Perubahan Tabel Live" --> UI
    UI -- "RPC: update_device_thresholds" --> DB
    NOTIF -- "RPC: acknowledge_fire_event (Buka Latch & Relay)" --> DB
```

### Keunggulan Rancangan Utama
- **Proteksi Lokal *Fail-Safe* Tanpa Ketergantungan Internet:** Pembacaan sensor (`500 ms`), perhitungan laju kenaikan suhu (*Rate-of-Rise*), konfirmasi alarm `>= 2 detik`, penguncian alarm (*latch*), tampilan LCD, dan pengaktifan Relay `GPIO26` tetap bekerja penuh meskipun jaringan Wi-Fi/internet di area panel terputus.
- **Sinkronisasi Dua Arah lewat Satu Siklus RPC:** Setiap pengiriman data `ingest_fire_reading` (tiap `5 detik`) sekaligus mengembalikan status *latch*, perintah relay, dan kesembilan nilai ambang batas terbaru dari tabel `device_thresholds` untuk disimpan ke memori **NVS (*Non-Volatile Storage*)** ESP32.
- **Mekanisme *Acknowledge* Terkendali:** Saat berstatus `KEBAKARAN`, sistem mengunci status alarm dan relay (`is_latched = true`) meskipun asap/api telah mereda, hingga petugas melakukan pemeriksaan fisik dan mengirimkan formulir **Acknowledge** melalui aplikasi Android (atau menahan tombol fisik `BOOT` selama 2 detik saat mode pemeliharaan offline).

---

## 2. Struktur Direktori Repository

```text
main/
├── .vscode/
│   ├── launch.json                                       # Profil Run/Debug VS Code (Mode Live & Mode Dummy)
│   └── settings.json                                     # Pengaturan workspace editor
├── docs/
│   └── test_logs/                                        # Ruang penyimpanan catatan kalibrasi & log pengujian
├── firmware/                                             # Firmware Arduino/C++ untuk ESP32-WROOM-32U
│   ├── testing/                                          # Folder pengujian perangkat keras bertahap
│   │   ├── test_flame_sen0004/
│   │   │   └── test_flame_sen0004.ino                    # Uji mandiri sensor api SEN-0004 (ADS1115 A0)
│   │   ├── test_smoke_mq2/
│   │   │   └── test_smoke_mq2.ino                        # Uji mandiri sensor asap MQ-2 (ADS1115 A1 + warm-up)
│   │   ├── test_temp_hum_aht20/
│   │   │   └── test_temp_hum_aht20.ino                   # Uji mandiri sensor AHT20 (0x38) + Rate-of-Rise
│   │   ├── test_lcd/
│   │   │   └── test_lcd.ino                              # Uji mandiri LCD I2C (auto-scan 0x27/0x3F)
│   │   ├── test_relay/
│   │   │   └── test_relay.ino                            # Uji mandiri aktuator Relay GPIO26 via Serial
│   │   ├── test_supabase_dummy/
│   │   │   └── test_supabase_dummy.ino                   # Uji kirim data dummy ESP32/NodeMCU -> Supabase & Aplikasi
│   │   └── test_integration/                             # Uji integrasi keseluruhan lokal (modular C++)
│   │       ├── test_integration.ino                      # Entry point integrasi + perintah simulasi Serial
│   │       ├── config.h                                  # Pinout, alamat I2C, struktur data, & konstanta uji
│   │       ├── sensors.h / sensors.cpp                   # Akuisisi ADS1115 + AHT20 ber-CRC8 + ring buffer RoR
│   │       ├── evaluator.h / evaluator.cpp               # Evaluasi 4 sensor, voting, debounce 2 dtk, & latch
│   │       ├── relay_ctrl.h / relay_ctrl.cpp             # Kontrol Relay GPIO26, LED GPIO2, & tombol reset GPIO0
│   │       └── lcd_ui.h / lcd_ui.cpp                     # Antarmuka LCD 16x2 / 20x4 bebas kedip (flicker-free)
│   └── deploy/                                           # Folder firmware produksi terhubung Supabase
│       ├── deploy.ino                                    # Entry point produksi, WDT 15 dtk, & orkestrasi cloud
│       ├── config.h                                      # Konfigurasi pin, konstanta interval, portal AP, & tipe data
│       ├── secrets.h                                     # Kredensial fallback Wi-Fi, Supabase, & kunci perangkat ESP32
│       ├── sensors.h / sensors.cpp                       # Akuisisi sensor non-blocking (ADS1115 + 2x AHT20) + RoR
│       ├── evaluator.h / evaluator.cpp                   # Evaluasi alarm + persistensi NVS + sinkronisasi server
│       ├── relay_ctrl.h / relay_ctrl.cpp                 # Driver Relay GPIO26 Active-HIGH, LED, & tombol BOOT (2s/6s)
│       ├── lcd_ui.h / lcd_ui.cpp                         # Tampilan LCD 16x2 real-time (status, relay, jaringan, AP)
│       ├── wifi_portal_assets.h                          # Aset logo PT KTI (/logo.png) & latar (/bg.jpg) di PROGMEM
│       ├── wifi_portal.h / wifi_portal.cpp               # Captive Portal Wi-Fi Manager native non-blocking + NVS
│       └── supabase_client.h / supabase_client.cpp       # Klien HTTPS RPC `ingest_fire_reading` Supabase
├── supabase/                                             # Skema Database, Keamanan RLS, Cron, & Edge Function
│   ├── migrations/
│   │   ├── 20261125063456_init_early_fire_warning_schema.sql      # Tabel inti, RLS, Realtime, RPC, & seed perangkat
│   │   ├── 20261125063747_setup_push_webhook_and_watchdog.sql     # Trigger pg_net ke Edge Function & cron offline 60 dtk
│   │   ├── 20261125070957_create_device_thresholds_table.sql      # Pemisahan tabel 1-ke-1 `device_thresholds`
│   │   ├── 20261125071200_drop_threshold_columns_from_fire_devices.sql # Pembersihan kolom ambang lama di `fire_devices`
│   │   ├── 20261127073119_convert_timestamps_to_wib_plain.sql     # Konversi tampilan waktu ke zona WIB (Asia/Jakarta)
│   │   └── 20261127141500_move_timestamps_to_left.sql             # Penataan posisi kolom timestamp di sebelah kiri tabel
│   └── functions/
│       └── send-fire-push/
│           └── index.ts                                  # Supabase Edge Function pengirim FCM HTTP v1 (OAuth2)
├── mobile_app/                                           # Aplikasi Android berbasis Flutter
│   ├── android/                                          # Konfigurasi Gradle, AndroidManifest, & ikon aplikasi
│   ├── assets/images/                                    # Aset latar belakang (`bg_main.jpg`) & logo (`logo_kti.png`)
│   ├── env.example.json                                  # Template variabel `--dart-define-from-file` Supabase
│   ├── lib/
│   │   ├── main.dart                                     # Inisialisasi Supabase, FCM, tema, & root ProviderScope
│   │   ├── core/                                         # Konfigurasi env, tema warna KTI, formatter WIB, & enum status
│   │   ├── models/                                       # Model data `FireDevice`, `SensorThresholds`, `FireReading`, `FireEvent`
│   │   ├── providers/                                    # `FireSystemNotifier` (Live Realtime, polling 5 dtk, & Simulasi)
│   │   ├── screens/                                      # `MainShellScreen`, `DashboardScreen`, `TrendlineScreen`, `SettingScreen`
│   │   ├── services/                                     # `PushNotificationService` (FCM foreground/background/cold-start)
│   │   └── widgets/                                      # Header KTI, navigasi bawah, grafik fl_chart, dialog notifikasi & Ack
│   ├── test/
│   │   └── widget_test.dart                              # Pengujian widget antarmuka utama
│   └── pubspec.yaml                                      # Daftar dependensi paket Flutter
├── .gitignore                                            # Aturan proteksi file rahasia & artefak kompilasi
└── README.md                                             # Dokumentasi teknis utama proyek ini
```

---

## 3. Spesifikasi Perangkat Keras & Pemetaan Pin ESP32-WROOM-32U

Mikrokontroler utama menggunakan **ESP32-WROOM-32U** yang memiliki konektor U.FL/IPEX untuk **antena eksternal**, sehingga penerimaan sinyal Wi-Fi tetap kuat meskipun modul ditempatkan di dekat bodi panel listrik berbahan logam.

### Tabel Pemetaan Pin & Bus I2C

| Komponen / Modul | Fungsi Utama | Antarmuka / Alamat | Pin ESP32-32U | Keterangan Teknis |
| :--- | :--- | :--- | :--- | :--- |
| **Bus I2C Utama** | Jalur komunikasi bersama modul digital & layar | I2C (`100 kHz`) | `SDA = GPIO21`<br>`SCL = GPIO22` | Kecepatan `100 kHz` dipilih agar tahan terhadap interferensi elektromagnetik (EMI) panel |
| **ADS1115 (16-bit ADC)** | Konversi sinyal analog `0–5 V` berpresisi tinggi | I2C `0x48` (`ADDR -> GND`) | Via I2C (`21`/`22`) | Mode *Single-Shot*, `128 SPS`, PGA `±6.144 V` (`0.1875 mV/bit`), rata-rata 3x *sampling* |
| **Bus I2C 1 (`Wire`)** | Jalur utama ADC, LCD, & Sensor Suhu 1 | I2C (`100 kHz`) via Level Shifter `LV1/LV2` | `SDA = GPIO21`<br>`SCL = GPIO22` | Terhubung ke terminal blok I2C utama (`HV1/HV2` `5 V` <-> `LV1/LV2` `3.3 V`) |
| **Bus I2C 2 (`Wire1`)** | Jalur terpisah khusus Sensor Suhu 2 | I2C (`100 kHz`) via Level Shifter `LV3/LV4` | `SDA2 = GPIO19`<br>`SCL2 = GPIO18` | Mencegah bentrok alamat `0x38` antar dua unit `AHT20` menggunakan kanal bebas `HV3/HV4` |
| **ADS1115 (16-bit ADC)** | Konversi sinyal analog `0–5 V` berpresisi tinggi | `Wire` `0x48` (`ADDR -> GND`) | Via `Wire` (`21`/`22`) | Mode *Single-Shot*, `128 SPS`, PGA `±6.144 V` (`0.1875 mV/bit`), rata-rata 3x *sampling* |
| **Flame Sensor (`SEN-0004`)** | Deteksi radiasi inframerah nyala api | Analog `AO` -> `ADS1115 A0` | Via `ADS1115 A0` | Saat normal tegangan tinggi (`~3.40 V`); saat ada api tegangan **turun** mendekati `0 V` |
| **Smoke Sensor (`MQ-2`)** | Deteksi konsentrasi asap & gas mudah terbakar | Analog `AO` -> `ADS1115 A1` | Via `ADS1115 A1` | Udara bersih `~0.65 V`; saat berasap tegangan **naik** menuju `5.0 V` (*warm-up* awal `15 dtk`) |
| **AHT20** | Sensor suhu (`°C`) & kelembapan relatif (`%RH`) | I2C `0x38` | Via I2C (`21`/`22`) | Pembacaan non-blocking `85 ms` dilengkapi validasi checksum **CRC-8** (`poly 0x31`) |
| **LCD Karakter I2C** | Penampil status panel, jaringan, relay, & 4 sensor | I2C `0x27` / `0x3F` (otomatis) | Via I2C (`21`/`22`) | Default `16x2` (`LCD_COLS=16`, `LCD_ROWS=2`); mendukung `20x4` melalui `config.h` |
| **Modul Relay 1-Channel** | Aktuator proteksi / sirine / trip kontak bantu panel | Digital Output | `GPIO26` | Default `Active-LOW` (`RELAY_ACTIVE_LOW = true`), diinisialisasi bebas-*glitch* saat *boot* |
| **AHT20 #1 & AHT20 #2** | Dual sensor suhu (`°C`) & kelembapan (`%RH`) | `#1`: `Wire` `0x38`<br>`#2`: `Wire1` `0x38` | `#1`: `21`/`22`<br>`#2`: `19`/`18` | Validasi **CRC-8**; suhu panel memakai nilai tertinggi **`max(T1, T2)`** (*hotspot*), RH memakai rata-rata |
| **LCD Karakter I2C 16x2** | Penampil status panel, jaringan, relay, & 4 sensor | `Wire` `0x27` / `0x3F` (otomatis) | Via `Wire` (`21`/`22`) | Ukuran `16x2` (`LCD_COLS=16`, `LCD_ROWS=2`), bebas kedip (*flicker-free*) dengan rotasi 2 halaman |
| **Modul Relay 5VDC** | Aktuator proteksi / sirine / trip kontak bantu panel | Digital Output (`Active-HIGH`) | `GPIO26` | `RELAY_ACTIVE_HIGH = true` (`GPIO26 = HIGH` menyala, `LOW` mati), diinisialisasi aman saat *boot* |
| **LED Indikator Onboard** | Indikator visual detak sistem (*heartbeat*) | Digital Output | `GPIO2` | Kedip lambat (`1200 ms` Normal), sedang (`400 ms` Waspada / `700 ms` Fault), cepat (`150 ms` Api) |
| **Tombol Reset Lokal** | Pembuka *latch* alarm manual di lokasi panel | Digital Input (`INPUT_PULLUP`) | `GPIO0` (`BOOT`) | Tahan selama `>= 2 detik` untuk mereset *latch* dan mematikan relay ketika sedang offline |

> **Catatan Pengkabelan Tegangan Analog:** Karena keluaran analog `SEN-0004` dan `MQ-2` bekerja pada rentang hingga `5 V`, catu daya `VDD` modul `ADS1115` disuplai `5 V` (agar batas aman input `VDD + 0.3 V` terpenuhi) dengan jalur komunikasi `SDA/SCL` tetap aman bagi logika `3.3 V` ESP32 menggunakan *level shifter* I2C atau *pull-up* ke `3.3 V`.
> **Panduan Penyambungan Level Shifter 4-Kanal & Dual `AHT20`:**
> - Karena modul `AHT20` memiliki alamat I2C permanen `0x38`, dua unit `AHT20` tidak boleh digabung paralel pada satu jalur `SDA/SCL` yang sama.
> - Manfaatkan langsung **2 kanal kosong (`LV3/HV3` & `LV4/HV4`)** pada modul **4-Channel Bi-Directional Logic Level Shifter** yang sudah terpasang di panel:
>   - **Bus 1 (`Wire`):** `ESP32 GPIO22 (SCL)` -> `LV1`/`HV1` -> Terminal `SCL` (`ADS1115`, `LCD 16x2`, `AHT20 #1`); `ESP32 GPIO21 (SDA)` -> `LV2`/`HV2` -> Terminal `SDA` (`ADS1115`, `LCD 16x2`, `AHT20 #1`).
>   - **Bus 2 (`Wire1`):** `ESP32 GPIO19 (SDA2)` -> `LV3`/`HV3` -> `SDA` milik **`AHT20 #2`**; `ESP32 GPIO18 (SCL2)` -> `LV4`/`HV4` -> `SCL` milik **`AHT20 #2`**.

---

## 4. Formula Sensor, Ambang Batas, & Logika Evaluasi Status

Seluruh perhitungan di **Firmware ESP32** (`evaluator.cpp`), **Backend Supabase** (`ingest_fire_reading`), dan **Aplikasi Flutter** (`fire_reading.dart`) dibuat **identik 100%** agar tidak pernah terjadi perbedaan interpretasi status.

### 4.1. Rumus Konversi Nilai Sensor

1. **Intensitas Api (`flame_pct`, dalam `%`):**
   $$\text{flame\_pct} = \text{clamp}\left(\frac{\text{flame\_idle\_v} - V_{\text{flame}}}{\text{flame\_idle\_v}} \times 100,\ 0,\ 100\right)$$
2. **Konsentrasi Asap (`smoke_pct`, dalam `%`):**
   $$\text{smoke\_pct} = \text{clamp}\left(\frac{V_{\text{smoke}}}{5.0} \times 100,\ 0,\ 100\right)$$
3. **Laju Kenaikan Suhu / *Rate-of-Rise* (`temp_ror_c_per_min`, dalam `°C/menit`):**
   $$\text{RoR} = \frac{T_{\text{sekarang}} - T_{\text{referensi}}}{\Delta t_{\text{detik}} / 60.0}$$
   Diukur terhadap sampel suhu referensi berusia `>= 20 detik` (dalam *ring buffer* 60 detik di ESP32 atau jendela `20–180 detik` di PostgreSQL).

### 4.2. Parameter Ambang Batas Sensor (`device_thresholds`)

| Nama Kolom Database | Field Firmware | Nilai Default | Rentang Valid | Fungsi Pengaturan |
| :--- | :--- | :---: | :---: | :--- |
| `flame_idle_v` | `flameIdleV` | `3.40 V` | `1.00 – 5.00 V` | Tegangan normal keluaran `AO` sensor api `SEN-0004` saat tidak ada api |
| `flame_alert_pct` | `flameAlertPct` | `45.0 %` | `5.0 – 95.0 %` | Ambang persentase intensitas api untuk memicu status bahaya |
| `mq2_baseline_v` | `mq2BaselineV` | `0.65 V` | `0.05 – 4.80 V` | Referensi tegangan dasar udara bersih sensor `MQ-2` |
| `smoke_alert_pct` | `smokeAlertPct` | `30.0 %` | `5.0 – 95.0 %` | Ambang persentase kepekatan asap untuk memicu peringatan `WASPADA` |
| `temp_baseline_c` | `tempBaselineC` | `42.0 °C` | `10.0 – 80.0 °C` | Referensi suhu kerja normal di dalam ruang panel listrik |
| `temp_max_threshold_c` | `tempMaxC` | `60.0 °C` | `25.0 – 90.0 °C` | Batas suhu maksimum absolut pemicu bahaya panas berlebih |
| `temp_ror_limit_c_per_min` | `tempRorLimitCMin` | `6.0 °C/m` | `0.5 – 40.0 °C/m` | Batas lonjakan kenaikan suhu cepat (*Rate-of-Rise*) per menit |
| `humidity_min_pct` | `humidityMinPct` | `25.0 %` | `1.0 – 85.0 %` | Batas bawah kelembapan udara normal di dalam panel |
| `humidity_max_pct` | `humidityMaxPct` | `85.0 %` | `20.0 – 99.5 %` | Batas atas kelembapan udara normal (`humidity_min_pct < humidity_max_pct`) |

### 4.3. Matriks Evaluasi Tiap Sensor

| Sensor | Kondisi `FAULT` | Kondisi `WASPADA` | Kondisi `KEBAKARAN` (Bahaya) |
| :--- | :--- | :--- | :--- |
| **Flame (`SEN-0004`)** | I2C `ADS1115` gagal, atau `V <= 0.02 V`, atau `V >= 4.98 V` | `flame_pct >= 0.70 * flame_alert_pct` | `flame_pct >= flame_alert_pct` |
| **Smoke (`MQ-2`)** | I2C `ADS1115` gagal, atau `V <= 0.02 V`, atau `V >= 4.98 V` | *(Setelah warm-up)* `smoke_pct >= smoke_alert_pct` | *(Setelah warm-up)* `smoke_pct >= 1.35 * smoke_alert_pct` |
| **Temperature (`AHT20`)** | I2C/CRC `AHT20` gagal, `T <= -10 °C`, atau `T >= 85 °C` | `T >= (temp_max - 5 °C)` **atau** `RoR >= temp_ror_limit` | `T >= temp_max` **atau** `RoR >= 1.25 * temp_ror_limit` |
| **Humidity (`AHT20`)** | I2C/CRC `AHT20` gagal, `RH <= 1.0 %`, atau `RH >= 99.5 %` | `RH < hum_min` **atau** `RH > hum_max` | `RH < (hum_min - 8 %)` **atau** `RH > (hum_max + 8 %)` |

### 4.4. Aturan *Voting* Multi-Sensor, Debounce `>= 2 Detik`, & *Latching*

Misalkan `trigCount` adalah banyaknya sensor utama dari tiga parameter inti (**Flame**, **Smoke**, **Temperature**) yang berstatus tidak `NORMAL`:

1. **`FAULT`:** Jika salah satu dari keempat sensor mengalami `FAULT` (kabel putus, hubung singkat `0 V`/`5 V`, modul lepas dari bus I2C, atau CRC korup).
2. **`KEBAKARAN`:** Jika tidak `FAULT` **dan** terpenuhi minimal salah satu syarat:
   - `trigCount >= 2` (minimal dua sensor inti terpicu bersamaan, misalnya suhu tinggi disertai asap), **atau**
   - `flame_pct >= (flame_alert_pct + 25.0 %)` (nyala api sangat kuat), **atau**
   - Pengunci alarm (`is_latched`) sedang aktif.
3. **`WASPADA`:** Jika `trigCount == 1` (baru 1 sensor inti melampaui ambang) **atau** sensor kelembapan (`Humidity`) keluar dari rentang normal.
4. **`NORMAL`:** Seluruh sensor berada dalam rentang kerja aman dan `is_latched == false`.
5. **`OFFLINE` (Khusus Server & Aplikasi):** Ditandai otomatis oleh `pg_cron` apabila perangkat ESP32 tidak mengirimkan pembacaan selama `> 60 detik`.

> **Filter Persistensi Lokal (`ALARM_CONFIRM_MS = 2000 ms`):** Di sisi ESP32, kondisi abnormal (`WASPADA`, `KEBAKARAN`, atau `FAULT`) harus bertahan terus-menerus minimal **2 detik** sebelum status terkonfirmasi dinaikkan. Hal ini mencegah alarm palsu akibat percikan sesaat (*arcing* kontaktor) atau lonjakan derau induktif sesaat pada panel trafo.

---

## 5. Dokumentasi Firmware ESP32-WROOM-32U (`firmware/`)

Seluruh kode firmware menggunakan driver register I2C langsung (`Wire.h`) untuk `ADS1115` dan `AHT20` tanpa ketergantungan library sensor eksternal tambahan, serta mendukung kedua varian pustaka `LiquidCrystal_I2C` maupun `ArduinoJson` (v6 & v7).

### 5.1. Folder Pengujian Bertahap (`firmware/testing/`)

Gunakan sketsa di dalam `firmware/testing/` saat perakitan awal atau kalibrasi perangkat keras sebelum menghubungkan sistem ke cloud (`Serial Monitor: 115200 baud`):

1. **`test_flame_sen0004/test_flame_sen0004.ino`**
   - Menguji pembacaan kanal `A0` `ADS1115` setiap `500 ms` dan mencetak nilai mentah ADC (`RAW`), tegangan `AO (V)`, persentase intensitas api (`%`), serta status individual sensor api.
2. **`test_smoke_mq2/test_smoke_mq2.ino`**
   - Menguji pembacaan kanal `A1` `ADS1115`, menampilkan masa pemanasan elemen `MQ-2` (`WARM-UP` 15 detik pertama), perbandingan tegangan `AO` terhadap baseline `0.65 V`, persentase asap, dan status sensor.
3. **`test_temp_hum_aht20/test_temp_hum_aht20.ino`**
   - Menguji inisialisasi kalibrasi `AHT20` (`0x38`), pembacaan suhu (`°C`), kelembapan (`%RH`), serta perhitungan laju kenaikan suhu (`RoR °C/m`) setiap `1 detik`.
4. **`test_lcd/test_lcd.ino`**
   - Memindai alamat I2C otomatis (`0x27` lalu `0x3F`), menyalakan *backlight*, dan menguji pergantian halaman tampilan baris bawah setiap `2 detik` tanpa kedipan (*flicker*).
5. **`test_relay/test_relay.ino`**
   - Menguji pemicuan pin `GPIO26` secara aman melalui perintah karakter di Serial Monitor:
     - `1` = Nyalakan Relay (`ON`)
     - `0` = Matikan Relay (`OFF`)
     - `t` = *Toggle* status Relay
     - `a` = Jalankan uji siklus otomatis `ON/OFF` sebanyak 3 kali dengan jeda `1.5 detik`
6. **`test_integration/` (Uji Integrasi Keseluruhan Lokal — Modular C++)**
   - Menggabungkan seluruh modul perangkat keras (`config.h`, `sensors.cpp`, `evaluator.cpp`, `relay_ctrl.cpp`, `lcd_ui.cpp`, dan `test_integration.ino`) secara luring (*offline bench test*).
   - Menyediakan perintah interaktif lewat Serial Monitor (`115200 baud`) untuk menguji seluruh skenario tanpa harus menyalakan api sungguhan:
     - `s` = Cetak diagnostik lengkap seluruh sensor, RoR, *latch*, dan relay
     - `f` = Simulasikan skenario `KEBAKARAN` selama 5 detik (menguji respons LCD, *latch*, & pengaktifan Relay `GPIO26` setelah konfirmasi 2 detik)
     - `w` = Simulasikan skenario `WASPADA` selama 5 detik
     - `r` = Reset pengunci alarm (*Acknowledge* lokal) & matikan relay
     - `t` = *Override* manual status Relay (`ON`/`OFF`)
     - `n` = Kembalikan ke mode pembacaan sensor fisik murni

### 5.2. Folder Produksi (`firmware/deploy/`)

Firmware utama untuk operasional panel listrik yang dipecah ke dalam modul-modul C++ ringkas dan terisolasi:

| Berkas | Tanggung Jawab Modul |
| :--- | :--- |
| `deploy.ino` | Inisialisasi *Hardware Task Watchdog* (`15 dtk`, kompatibel Core ESP32 v2 & v3), *loop* utama non-blocking, pemicu kirim instan saat transisi alarm (`MIN_URGENT_GAP_MS = 1200 ms`), dan pengiriman rutin tiap `5000 ms`. |
| `config.h` | Definisi terpusat pin GPIO, alamat I2C, ukuran LCD (`16x2` default / `20x4` opsional), konstanta interval sistem, serta struktur data `SensorThresholds`, `SensorSample`, `EvalResult`, dan `CloudSyncResponse`. |
| `secrets.h` | Konfigurasi langsung `WIFI_SSID`, `WIFI_PASSWORD`, `SUPABASE_URL`, `SUPABASE_PUBLISHABLE`, `EFW_DEVICE_CODE`, dan `EFW_DEVICE_SECRET`. |
| `sensors.h` / `.cpp` | Pembacaan `ADS1115` 3x *averaging* (`500 ms`), mesin keadaan (*state machine*) non-blocking `AHT20` (`trigger` -> tunggu `85 ms` tanpa memblokir `loop()` -> baca 7 byte + validasi CRC-8), auto-recovery I2C, dan *ring buffer* 12 slot (60 detik) untuk `temp_ror_c_per_min`. |
| `evaluator.h` / `.cpp` | Memuat & menyimpan 9 ambang batas ke flash **NVS** (`Preferences` namespace `"efw_cfg"`, hanya menulis ke flash bila ada perubahan nilai dari server untuk mencegah keausan flash), evaluasi 4 sensor, *debounce* `2000 ms`, dan sinkronisasi pembukaan *latch* saat di-*Acknowledge* dari aplikasi. |
| `relay_ctrl.h` / `.cpp` | Mengendalikan `GPIO26` (`Active-HIGH`, langsung aktif lokal saat `KEBAKARAN` terkonfirmasi maupun mengikuti perintah server `is_relay_on`), pola kedip LED `GPIO2`, dan tombol `BOOT` (`GPIO0` tahan `2 dtk` = Reset Latch lokal, tahan `6 dtk` = Buka Portal Wi-Fi). |
| `lcd_ui.h` / `.cpp` | Baris 0 menampilkan kode status (`NORM`/`WARN`/`FIRE!`/`FIRE*`/`FAULT`), status relay (`R:0`/`R:1`), dan status jaringan (`NO-WIFI`/`SYNC..`/`ONLINE`/`AP:SET`); Baris 1 bergantian tiap `2.5 detik` antara `F:xx% S:xx%`, `T:xx.xC H:xx%`, serta `AP:192.168.4.1` saat mode setup Wi-Fi aktif. |
| `wifi_portal_assets.h` | Aset logo resmi **PT Krakatau Tirta Industri** (`/logo.png`, ~5.8 KB) dan latar mesh (`/bg.jpg`, ~2.2 KB) yang dioptimalkan ke Flash `PROGMEM` tanpa butuh partisi LittleFS terpisah. |
| `wifi_portal.h` / `.cpp` | *Wi-Fi Manager Captive Portal* native **100% non-blocking** (`EFW-PANEL-SETUP` / `192.168.4.1`), tampilan web modern HTML/CSS polos + *dark/light mode*, *scan* Wi-Fi 2.4 GHz asinkron, pratinjau status panel, penyimpanan SSID/Password ke NVS (`efw_wifi`), *auto-open* bila gagal konek `> 25 dtk`, dan *auto-close* setelah `3 menit` atau sukses tersambung. |
| `supabase_client.h` / `.cpp` | Mengirim JSON pembacaan sensor ke `/rest/v1/rpc/ingest_fire_reading` via HTTPS (mendukung otomatis format kunci `sb_publishable_...` maupun JWT `eyJ...`), menyinkronkan status *latch*/relay/ambang batas, serta mengirim nilai *sentinel* aman (`-99.0 °C` / `0.0 %RH` / `0.0 V`) saat sensor gagal terbaca agar tercatat sebagai `FAULT` di Supabase. |

---

## 6. Dokumentasi Backend Supabase (`supabase/`)

### 6.1. Skema Tabel Database

Seluruh tabel publik dilindungi oleh **Row Level Security (RLS)**: role publik (`anon` & `authenticated`) hanya diberi hak `SELECT` pada tabel pemantauan, sedangkan seluruh operasi tulis (`INSERT`/`UPDATE`) diwajibkan melewati fungsi RPC `SECURITY DEFINER` tervalidasi. Seluruh kolom waktu telah dikonfigurasi ke zona waktu **WIB (`Asia/Jakarta`)** dan ditempatkan pada kolom paling kiri agar mudah dibaca di Table Editor.

1. **`public.fire_devices`**
   - Menyimpan daftar panel listrik (`id`, `device_code` unik mis. `'ESP32-32U-01'`, `name` mis. `'Panel Trafo 1'`, `current_status`, `is_latched`, `is_relay_on`, `last_seen_at`, dan hash bcrypt `device_key_hash`).
2. **`public.device_thresholds`**
   - Relasi 1-ke-1 dengan `fire_devices` (otomatis dibuat melalui trigger `trg_ensure_device_thresholds` saat panel baru ditambahkan) yang menyimpan 9 parameter ambang batas sensor per panel.
3. **`public.fire_readings`**
   - Menyimpan deret waktu (*time-series*) pembacaan tiap 5 detik (`recorded_at`, `device_id`, `status`, `flame_voltage`, `smoke_voltage`, `temperature_c`, `temp_ror_c_per_min`, `humidity_rh`).
4. **`public.fire_events`**
   - Menyimpan log transisi status dan riwayat penanganan (`created_at`, `acknowledged_at`, `device_id`, `previous_status`, `new_status`, `trigger_reason`, `acknowledged_by_name`, `ack_note`, serta cuplikan nilai keempat sensor saat kejadian).
5. **`public.push_tokens`**
   - Menyimpan daftar `fcm_token` perangkat Android aktif (tertutup penuh dari akses `SELECT` publik; hanya dapat diakses oleh `service_role` dan didaftarkan lewat RPC `register_push_token`).
6. **`private.system_config`**
   - Tabel internal pada skema non-terekspos `private` yang menyimpan `project_url` dan `webhook_secret` acak untuk otorisasi antara trigger PostgreSQL (`pg_net`) dan Edge Function `send-fire-push`.

> Tabel yang dipublikasikan ke **Supabase Realtime** (`supabase_realtime`): `fire_devices`, `device_thresholds`, `fire_readings`, dan `fire_events`.

### 6.2. Daftar Fungsi RPC & Otomasi Server

| Nama Fungsi | Akses | Deskripsi Tugas |
| :--- | :--- | :--- |
| `public.ingest_fire_reading(...)` | `anon`, `authenticated`, `service_role` | Memverifikasi `p_device_code` & `p_device_key` menggunakan `extensions.crypt()` (`bcrypt`), mengevaluasi status berdasarkan `device_thresholds`, menyimpan baris `fire_readings`, memperbarui `fire_devices`, mencatat `fire_events` bila status berubah, lalu mengembalikan status & ambang batas terbaru ke ESP32. |
| `public.acknowledge_fire_event(...)` | `anon`, `authenticated`, `service_role` | Mencatat nama pemeriksa (`p_inspector_name`), catatan pemeriksaan (`p_ack_note`), dan waktu `acknowledged_at`. Jika seluruh event `KEBAKARAN` pada panel tersebut sudah di-*acknowledge*, otomatis mengubah `is_latched = false` dan `is_relay_on = false`. |
| `public.update_device_thresholds(...)` | `anon`, `authenticated`, `service_role` | Memvalidasi rentang aman dan menyimpan pembaruan ke-9 ambang batas sensor pada tabel `device_thresholds`. |
| `public.set_device_relay(...)` | `anon`, `authenticated`, `service_role` | Mengubah status manual `is_relay_on` untuk perangkat panel tertentu. |
| `public.register_push_token(...)` | `anon`, `authenticated`, `service_role` | Melakukan *upsert* token FCM Android ke tabel `push_tokens` dan menandainya aktif (`is_active = true`). |
| `public.get_trend_readings(p_device_id, p_range)` | `anon`, `authenticated`, `service_role` | Mengambil data grafik: `'1h'` mengembalikan sampel mentah 5 detikan selama 1 jam terakhir; `'1d'` melakukan *downsampling* `date_bin` per **10 menit** (24 jam terakhir); `'1m'` melakukan *downsampling* per **4 jam** (30 hari terakhir) dengan mengambil nilai ekstrem terburuk (`min` tegangan api, `max` tegangan asap/suhu/RoR, `avg` kelembapan). |
| `public.verify_push_dispatch(p_event_id, p_secret)` | Khusus `service_role` | Dipanggil oleh Edge Function untuk memvalidasi `webhook_secret` serta mengambil detail event dan seluruh token FCM aktif dalam satu query aman. |
| `private.set_device_api_key(p_device_code, p_plain_key)` | Khusus SQL Admin | Mengganti kunci rahasia perangkat ESP32 (minimal 12 karakter) dan menyimpannya dalam bentuk hash bcrypt (`bf`, cost 10). |
| `private.mark_stale_devices_offline()` | Jadwal `pg_cron` (`* * * * *`) | Berjalan setiap 1 menit (`efw-mark-offline-every-minute`); menandai panel menjadi `OFFLINE` dan menerbitkan `fire_events` apabila `last_seen_at` lebih lama dari **60 detik**. |

### 6.3. Edge Function `send-fire-push` (`supabase/functions/send-fire-push/index.ts`)
- Dipicu secara asinkron oleh trigger `trg_fire_events_push` (`net.http_post`) setiap kali muncul baris baru di `fire_events` dengan status `KEBAKARAN`, `WASPADA`, `FAULT`, atau `OFFLINE`.
- Menandatangani JWT **Google OAuth2 (`RS256`)** menggunakan secret `FCM_SERVICE_ACCOUNT_JSON` dan mengirim notifikasi ke endpoint **FCM HTTP v1** dengan `priority: "HIGH"`, `notification_priority: "PRIORITY_MAX"`, pola getar darurat, serta `channel_id: "early_fire_alarm_v2"`.
- Jika FCM melaporkan token sudah tidak terdaftar (`UNREGISTERED` / HTTP `404`), fungsi otomatis menonaktifkan token tersebut (`is_active = false`) di tabel `push_tokens`.

---

## 7. Dokumentasi Aplikasi Mobile Flutter (`mobile_app/`)

Aplikasi Android dirancang menggunakan arsitektur reaktif **Riverpod** (`FireSystemNotifier`) yang menggabungkan stream **Supabase Realtime** dengan *polling* ringan setiap `5 detik` agar tidak ada satu pun sampel yang terlewat saat terjadi perpindahan jaringan seluler/Wi-Fi pada ponsel.

### Fitur Utama Antarmuka Pengguna

1. **Header KTI & Bar Kontrol Panel (`KtiHeaderAndPanelBar`)**
   - Menampilkan identitas **PT Krakatau Tirta Industri**, pemilih multi-panel (**Daftar Equipment**), kotak sakelar **Simulation Mode**, serta ikon lonceng notifikasi dengan lencana jumlah event belum ditangani dan efek berkedip merah saat ada alarm `KEBAKARAN` aktif.
   - **Pengaman Mode Simulasi:** Apabila perangkat fisik ESP32 terdeteksi sedang aktif/online (`last_seen_at <= 65 detik` dan bukan `OFFLINE`), aplikasi otomatis menolak pengaktifan *Simulation Mode* agar operator tidak melewatkan pemantauan panel nyata.
2. **Layar Dashboard (`DashboardScreen`)**
   - Kartu penunjuk waktu jam & tanggal bahasa Indonesia (*real-time*) beserta kotak status utama bergradasi warna + ikon (`NORMAL` hijau, `WASPADA` oranye, `KEBAKARAN` merah, `FAULT (SENSOR)` ungu, `OFFLINE` abu-abu).
   - Kartu ringkasan 4 parameter sensor (**FLAME** `% & V`, **SMOKE** `% & V`, **TEMP** `°C & RoR °C/m`, **HUMIDITY** `%`) yang disejajarkan dengan kartu indikator aktuator **RELAY (`RELAY ON` / `RELAY OFF`)** dan label waktu pembaruan terakhir.
   - Kartu **Auto-Sliding Trendline (1 Hour)** yang menggeser tampilan grafik keempat sensor secara otomatis setiap `5 detik`.
3. **Layar Trendline (`TrendlineScreen`)**
   - Pemilihan parameter grafik (**TEMPERATURE**, **FLAME**, **SMOKE**, **HUMIDITY**) dalam tata letak grid 2x2.
   - Pemilihan preset rentang waktu **`1 Hour`**, **`1 Day`**, dan **`1 Month`**, ditambah fitur **Filter Tanggal & Jam Spesifik** (Jam Mulai – Jam Selesai) serta pengaturan **Batas Atas Sumbu Y** (otomatis menyesuaikan data atau nilai manual).
   - Menampilkan kartu ringkasan statistik (`Minimum`, `Rata-rata`, dan `Maksimum`) pada jendela waktu terpilih.
4. **Layar Setting (`SettingScreen`)**
   - Menampilkan kartu **Informasi Status Perangkat** (Nama Panel, Kode Perangkat, Status Sistem, Status Penguncian *Latch*, Waktu Komunikasi Terakhir, Sumber Data, dan Status Registrasi Push Notification FCM).
   - Formulir **Pengaturan Ambang Sensor** untuk mengubah kesembilan parameter batas sensor (`SEN-0004`, `MQ-2`, `AHT20` Suhu & Kelembapan) langsung ke Supabase maupun meresetnya ke nilai bawaan pabrik.
5. **Alur Notifikasi Darurat & Dialog Acknowledge (`NotificationPopupDialog` & `AcknowledgePopupDialog`)**
   - Saat alarm terjadi, aplikasi tidak langsung memunculkan dialog penghalang layar secara tiba-tiba; ketika pengguna men-tap notifikasi sistem Android (dari kondisi *foreground*, *background*, maupun *cold-start* aplikasi tertutup), men-tap banner alarm aktif, atau memilih item belum ditangani pada pop-up lonceng (tersedia filter `Semua`, `Belum Ack`, `Kebakaran`, `Waspada`), aplikasi membuka dialog **Acknowledge**.
   - Petugas wajib mengisi **Nama Pemeriksa** dan **Catatan Pemeriksaan** untuk menyelesaikan *Acknowledge*, yang kemudian memperbarui riwayat audit di Supabase sekaligus melepas pengunci *latch* & mematikan relay pada ESP32.

---

## 8. Panduan Instalasi & Menjalankan Sistem

### Tahap 1 — Menyiapkan Backend Supabase
1. Buat proyek baru di Supabase, lalu jalankan keenam skrip SQL di `supabase/migrations/` secara berurutan pada **SQL Editor** (mulai dari `20261125063456_...` hingga `20261127141500_...`).
2. Pastikan ekstensi `pgcrypto`, `pg_cron`, dan `pg_net` aktif, serta perbarui `project_url` pada tabel `private.system_config` sesuai URL proyek Supabase Anda.
3. Unggah Edge Function `send-fire-push` dan daftarkan kredensial Service Account Firebase untuk pengiriman push notification:
   ```powershell
   supabase functions deploy send-fire-push --no-verify-jwt
   supabase secrets set FCM_SERVICE_ACCOUNT_JSON='{...isi json service account firebase...}'
   ```
4. Jika ingin menambahkan panel baru atau mengganti kunci rahasia ESP32 di database, jalankan di SQL Editor:
   ```sql
   select private.set_device_api_key('ESP32-32U-01', 'kunci-rahasia-minimal-12-karakter');
   ```

### Tahap 2 — Mengunggah Firmware ESP32-WROOM-32U
1. Buka **Arduino IDE 2.x**, pastikan Board Manager **esp32 by Espressif Systems** (teruji pada versi `3.3.x`) telah terpasang.
2. Pastikan pustaka berikut tersedia di Library Manager Arduino IDE:
   - `LiquidCrystal I2C`
   - `ArduinoJson` (kompatibel v6 maupun v7)
   *(Tidak diperlukan library tambahan untuk `ADS1115` maupun `AHT20` karena sudah ditangani langsung melalui `Wire.h`).*
3. **Pengujian Awal (Opsional namun Disarankan):**
   - Buka dan unggah sketsa di dalam `firmware/testing/` satu per satu (`test_flame_sen0004`, `test_smoke_mq2`, `test_temp_hum_aht20`, `test_lcd`, `test_relay`), lalu lanjutkan dengan `firmware/testing/test_integration/test_integration.ino`.
4. **Deployment Produksi:**
   - Buka `firmware/deploy/secrets.h`, lalu sesuaikan `WIFI_SSID` dan `WIFI_PASSWORD` jaringan Wi-Fi 2.4 GHz panel listrik (konfigurasi `SUPABASE_URL`, `SUPABASE_PUBLISHABLE`, `EFW_DEVICE_CODE`, dan `EFW_DEVICE_SECRET` sudah terisi siap pakai).
   - Buka `firmware/deploy/deploy.ino`, pilih Board **ESP32 Dev Module**, pilih port COM yang sesuai, lalu klik **Upload**.

### Tahap 3 — Menjalankan Aplikasi Mobile (`mobile_app`)

#### A. Mode Dummy / Simulasi UI (Tanpa Backend)
Dapat langsung dijalankan dari menu **Run and Debug -> Mobile App (Mode Dummy / UI)** di VS Code, atau lewat terminal:
```powershell
cd mobile_app
flutter pub get
flutter run
```

#### B. Mode Live Supabase + Push Notification FCM
1. Salin `mobile_app/env.example.json` menjadi `mobile_app/env.json`, lalu isi kredensial publik proyek Supabase Anda:
   ```json
   {
     "SUPABASE_URL": "https://PROJECT_REF_ANDA.supabase.co",
     "SUPABASE_ANON_KEY": "sb_publishable_ATAU_ANON_KEY_ANDA"
   }
   ```
2. Untuk mengaktifkan **Firebase Cloud Messaging (FCM)** di Android, letakkan berkas konfigurasi `google-services.json` dari Firebase Console ke dalam `mobile_app/android/app/google-services.json`.
3. Jalankan melalui VS Code (**Run and Debug -> Mobile App (Live Supabase + FCM)**) atau melalui terminal:
   ```powershell
   cd mobile_app
   flutter run --dart-define-from-file=env.json
   ```
4. Untuk membangun berkas instalasi APK Android rilis:
   ```powershell
   cd mobile_app
   flutter build apk --release --dart-define-from-file=env.json
   ```

---

## 9. Keamanan Kredensial & Berkas Rahasia

Sesuai konfigurasi `.gitignore`, berkas-berkas berikut **dilarang keras** di-*commit* ke repositori publik:
- `firmware/**/secrets.h` — menyimpan SSID/password Wi-Fi panel serta `EFW_DEVICE_SECRET` perangkat ESP32.
- `mobile_app/env.json` — konfigurasi endpoint dan kunci API aplikasi mobile.
- `mobile_app/android/app/google-services.json` — konfigurasi proyek Firebase klien Android.
- `*service-account*.json` / `*firebase-adminsdk*.json` — kunci privat Google Cloud/Firebase (hanya boleh disimpan di Supabase Edge Function Secrets).
- Jangan pernah menaruh kunci `service_role` atau `sb_secret_...` di dalam kode `firmware/` maupun `mobile_app/`.
