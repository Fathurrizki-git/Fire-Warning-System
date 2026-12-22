# Early Fire Warning App (`mobile_app`)

Aplikasi pemantauan dini kebakaran panel listrik berbasis **Flutter (Android)** untuk ekosistem **Early Fire Warning System (ESP32-WROOM-32U + Supabase + FCM)**.

---

## Struktur Modul `lib/`

```text
lib/
├── main.dart                                   # Entry point aplikasi, init Supabase & PushNotificationService
├── core/
│   ├── app_env.dart                            # Pembacaan SUPABASE_URL & SUPABASE_ANON_KEY via --dart-define
│   ├── app_theme.dart                          # Palet warna & dekorasi kartu panel
│   ├── formatters.dart                         # Pemformat angka desimal koma, tanggal Indonesia, & parsing waktu WIB
│   └── system_status.dart                      # Enum `SystemStatus` (NORMAL, WASPADA, KEBAKARAN, FAULT, OFFLINE)
├── models/
│   ├── fire_device.dart                        # Model `FireDevice` & `SensorThresholds` (7 parameter ambang)
│   ├── fire_reading.dart                       # Model `FireReading` + evaluasi status individual tiap sensor
│   └── fire_event.dart                         # Model `FireEvent` (riwayat transisi status & status Acknowledge)
├── providers/
│   └── fire_system_provider.dart               # `FireSystemNotifier` (Riverpod): Live Realtime, polling 5 dtk, RPC, & Simulasi
├── screens/
│   ├── main_shell_screen.dart                  # Kerangka utama: latar gambar, header KTI, PageView 3 tab, & listener tap FCM
│   ├── dashboard_screen.dart                   # Jam real-time, bar status, 3 kartu sensor + Relay lebar penuh, & grafik geser otomatis 1 jam
│   ├── trendline_screen.dart                   # Grafik interaktif 3 parameter sejajar 1 baris (1 Hour / 1 Day / 1 Month), filter tanggal-jam, & skala Y
│   └── setting_screen.dart                     # Kartu informasi perangkat, Export CSV, & formulir pengaturan 7 ambang batas sensor
├── services/
│   └── push_notification_service.dart          # Integrasi FCM + flutter_local_notifications (`early_fire_alarm_v2`)
└── widgets/
    ├── kti_header_and_panel_bar.dart           # Logo KTI, dropdown Daftar Equipment, kotak Simulation Mode, & lonceng berkedip
    ├── floating_bottom_nav.dart                # Navigasi bawah mengambang (Dashboard, Trendline, Setting)
    ├── trendline_chart_card.dart               # Komponen plot `fl_chart`, resampling jendela waktu, & tooltip bacaan
    ├── notification_popup_dialog.dart          # Dialog riwayat event dengan filter (Semua, Belum Ack, Kebakaran, Waspada)
    ├── acknowledge_popup_dialog.dart           # Dialog input Nama Pemeriksa & Catatan Pemeriksaan (pembuka latch & relay)
    ├── simulation_control_sheet.dart           # Dialog kontrol skenario Simulation Mode & demo multi-panel
    ├── state_banners.dart                      # Banner peringatan putus internet, perangkat offline, & alarm aktif
    └── status_badge.dart                       # Komponen chip/badge status berwarna
```

---

## Dependensi Utama (`pubspec.yaml`)

- **State Management:** `flutter_riverpod`
- **Backend & Realtime:** `supabase_flutter`
- **Push Notification:** `firebase_core`, `firebase_messaging`, `flutter_local_notifications`
- **Visualisasi Grafik:** `fl_chart`
- **Utilitas & Penyimpanan Lokal:** `intl`, `shared_preferences`

---

## Cara Menjalankan Aplikasi

### 1. Persiapan Paket
```powershell
flutter pub get
```

### 2. Mode Simulasi / Dummy UI (Tanpa Koneksi Backend)
Cocok untuk pengujian antarmuka, demonstrasi kelima status sistem (`NORMAL`, `WASPADA`, `KEBAKARAN`, `FAULT`, `OFFLINE`), pengujian multi-panel, dan uji alur *Acknowledge*:
```powershell
flutter run
```

### 3. Mode Live (Terhubung ke Supabase & FCM)
1. Salin `env.example.json` menjadi `env.json`, kemudian isi dengan URL dan Publishable/Anon Key proyek Supabase Anda:
   ```json
   {
     "SUPABASE_URL": "https://PROJECT_REF_ANDA.supabase.co",
     "SUPABASE_ANON_KEY": "sb_publishable_ATAU_ANON_KEY_ANDA"
   }
   ```
2. Tempatkan berkas `google-services.json` dari Firebase Console pada `android/app/google-services.json` agar pendaftaran token FCM ke RPC `register_push_token` dan notifikasi darurat channel `early_fire_alarm_v2` berjalan.
3. Jalankan aplikasi:
   ```powershell
   flutter run --dart-define-from-file=env.json
   ```
   > **Catatan:** Selama perangkat ESP32 sedang aktif mengirim data (*online*), tombol **Simulation Mode** di aplikasi secara otomatis dikunci agar tidak mengganggu pemantauan langsung.

---

## Pengujian & Build APK Rilis

- **Menjalankan Widget Test:**
  ```powershell
  flutter test
  ```
- **Membangun APK Android Rilis:**
  ```powershell
  flutter build apk --release --dart-define-from-file=env.json
  ```
