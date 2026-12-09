#pragma once
#include <Arduino.h>

// ---------------- Pinout ESP32-WROOM-32U ----------------
constexpr uint8_t PIN_I2C_SDA        = 21;   // Bus I2C 1 (Wire)  SDA -> ADS1115, LCD 16x2, AHT20 #1
constexpr uint8_t PIN_I2C_SCL        = 22;   // Bus I2C 1 (Wire)  SCL
constexpr uint8_t PIN_I2C2_SDA       = 19;   // Bus I2C 2 (Wire1) SDA -> AHT20 #2
constexpr uint8_t PIN_I2C2_SCL       = 18;   // Bus I2C 2 (Wire1) SCL
constexpr uint8_t PIN_RELAY          = 26;   // Aktuator Relay 5VDC
constexpr uint8_t PIN_STATUS_LED     = 2;    // Indikator LED onboard
constexpr uint8_t PIN_RESET_BTN      = 0;    // Tombol BOOT: tahan 2 dtk untuk reset lokal saat offline
constexpr bool    RELAY_ACTIVE_HIGH  = true; // true = Relay menyala saat GPIO26 bernilai HIGH
constexpr bool    REQUIRE_BOTH_AHT20 = false;// false = redundan (tetap jalan bila salah 1 AHT20 aktif)

// ---------------- Alamat Perangkat I2C ------------------
constexpr uint8_t ADS1115_ADDR     = 0x48;   // Kanal A0 = Flame SEN-0004, Kanal A1 = Smoke MQ-2
constexpr uint8_t AHT20_ADDR       = 0x38;   // Suhu (°C) & Kelembapan (%RH) pada Wire & Wire1
constexpr uint8_t LCD_COLS         = 16;     // LCD I2C 16x2
constexpr uint8_t LCD_ROWS         = 2;

// ---------------- Konstanta Interval Sistem -------------
constexpr uint32_t SAMPLE_INTERVAL_MS   = 500;   // Pembacaan cepat sensor lokal (2 Hz)
constexpr uint32_t SEND_INTERVAL_MS     = 5000;  // Pengiriman berkala ke Supabase (tiap 5 detik)
constexpr uint32_t MIN_URGENT_GAP_MS    = 1200;  // Jeda minimum antar kirim instan saat transisi alarm
constexpr uint32_t WIFI_RETRY_MS        = 10000; // Interval rekoneksi Wi-Fi non-blocking
constexpr uint32_t LCD_PAGE_MS          = 2500;  // Rotasi halaman LCD 16x2
constexpr uint32_t ALARM_CONFIRM_MS     = 2000;  // Persistensi >= 2 detik pencegah alarm palsu
constexpr uint32_t MQ2_WARMUP_MS        = 15000; // Waktu pemanasan awal elemen pemanas MQ-2
constexpr uint32_t HTTP_TIMEOUT_MS      = 4000;  // Batas waktu request HTTPS Supabase
constexpr uint32_t WDT_TIMEOUT_SEC      = 15;    // Hardware Watchdog Timer (detik)

// ---------------- Konfigurasi Wi-Fi Manager Portal ------
constexpr const char *WIFI_AP_SSID      = "EFWS-DEVICE"; // Nama hotspot konfigurasi
constexpr const char *WIFI_AP_PASS      = "12345678";                // Kosong = terbuka (atau >= 8 karakter)
constexpr bool     WIFI_SAVE_CREDENTIALS  = false;  // false = tidak simpan Wi-Fi (restart langsung buka AP)
constexpr uint32_t WIFI_PORTAL_AUTO_MS    = 25000;  // Buka AP otomatis jika gagal konek > 25 dtk
constexpr uint32_t WIFI_PORTAL_TIMEOUT_MS = 180000; // Tutup AP otomatis setelah 3 mnt idle
constexpr uint32_t BTN_RESET_LATCH_MS     = 2000;   // Tahan BOOT 2 dtk -> Reset Latch lokal
constexpr uint32_t BTN_OPEN_PORTAL_MS     = 6000;   // Tahan BOOT 6 dtk -> Buka Portal Wi-Fi

enum class SystemStatus : uint8_t {
  NORMAL = 0,
  WASPADA,
  KEBAKARAN,
  FAULT
};

inline const char *statusToStr(SystemStatus st) {
  switch (st) {
    case SystemStatus::NORMAL:    return "NORMAL";
    case SystemStatus::WASPADA:   return "WASPADA";
    case SystemStatus::KEBAKARAN: return "KEBAKARAN";
    case SystemStatus::FAULT:     return "FAULT";
  }
  return "NORMAL";
}

struct SensorThresholds {
  float flameIdleV       = 3.40f;
  float flameAlertPct    = 45.0f;
  float mq2BaselineV     = 0.65f;
  float smokeAlertPct    = 30.0f;
  float tempBaselineC    = 42.0f;
  float tempMaxC         = 60.0f;
  float tempRorLimitCMin = 6.0f;
  float humidityMinPct   = 25.0f;
  float humidityMaxPct   = 85.0f;
};

struct SensorSample {
  float flameVolt    = 0.0f;
  float smokeVolt    = 0.0f;
  float temp1C       = 0.0f;
  float hum1Rh       = 0.0f;
  float temp2C       = 0.0f;
  float hum2Rh       = 0.0f;
  float temperatureC = 0.0f; // Suhu efektif panel: max(T1, T2) untuk deteksi hotspot
  float humidityRh   = 0.0f; // Kelembapan efektif panel: rata-rata(RH1, RH2)
  float tempRorCMin  = 0.0f;
  bool  adsOk        = false;
  bool  aht1Ok       = false;
  bool  aht2Ok       = false;
  bool  ahtOk        = false;
  bool  mq2WarmingUp = true;
};

struct EvalResult {
  float        flamePct      = 0.0f;
  float        smokePct      = 0.0f;
  SystemStatus flameSt       = SystemStatus::NORMAL;
  SystemStatus smokeSt       = SystemStatus::NORMAL;
  SystemStatus tempSt        = SystemStatus::NORMAL;
  SystemStatus humSt         = SystemStatus::NORMAL;
  SystemStatus rawStatus     = SystemStatus::NORMAL;
  SystemStatus confirmed     = SystemStatus::NORMAL;
  bool         isLatched     = false;
  bool         statusChanged = false;
};

struct CloudSyncResponse {
  bool             ok            = false;
  SystemStatus     serverStatus  = SystemStatus::NORMAL;
  bool             serverLatched = false;
  bool             serverRelayOn = false;
  bool             hasThresholds = false;
  SensorThresholds thresholds;
};
