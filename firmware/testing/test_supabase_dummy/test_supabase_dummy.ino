// ============================================================================
// Uji Pengiriman Data Dummy: ESP32 NodeMCU (atau ESP8266 NodeMCU v3) -> Supabase
// Tanpa sensor fisik: cukup hubungkan board ke laptop (USB) + Wi-Fi 2.4 GHz.
//
// Perintah Serial Monitor (115200 baud):
//   [1] Mode NORMAL     [2] Mode WASPADA     [3] Mode KEBAKARAN (Latch + FCM)
//   [4] Mode FAULT      [p] Jeda/Lanjut kirim (uji Watchdog OFFLINE > 60 dtk)
//   [s] Kirim data sekarang juga (tanpa menunggu 5 detik)
// ============================================================================
#include <Arduino.h>
#include <ArduinoJson.h>
#include <math.h>
#include <string.h>

#if defined(ESP8266)
  #include <ESP8266WiFi.h>
  #include <ESP8266HTTPClient.h>
  #include <WiFiClientSecureBearSSL.h>
#else
  #include <WiFi.h>
  #include <WiFiClientSecure.h>
  #include <HTTPClient.h>
#endif

// ---------------- 1. ISI KREDENSIAL WI-FI 2.4 GHz ANDA ----------------------
#define WIFI_SSID             "S22"
#define WIFI_PASSWORD         "asdfghjkl"

// ---------------- 2. KONFIGURASI SUPABASE & PERANGKAT -----------------------
#define SUPABASE_URL          "https://wajmapgkcxnqqcqbdbnp.supabase.co"
#define SUPABASE_PUBLISHABLE  "sb_publishable_RhpZTd4PdAr_i9LYhNAd3A_X2wimo-V"
#define EFW_DEVICE_CODE       "ESP32-32U-01"
#define EFW_DEVICE_SECRET     "efw-kti-esp32-01-secret-2026"

constexpr uint32_t SEND_INTERVAL_MS = 5000; // Interval kirim 5 detik sesuai sistem
constexpr uint32_t WIFI_RETRY_MS    = 8000;

#ifndef LED_BUILTIN
  #define LED_BUILTIN 2
#endif

enum class DummyMode : uint8_t { NORMAL = 1, WASPADA = 2, KEBAKARAN = 3, FAULT = 4 };

DummyMode currentMode    = DummyMode::NORMAL;
bool      sendingPaused  = false;
bool      forceSendNow   = false;
uint32_t  lastSendMs     = 0;
uint32_t  lastWifiTryMs  = 0;
uint32_t  sampleTick     = 0;

struct DummySample {
  float flameV;
  float smokeV;
  float tempC;
  float humRh;
  float rorCMin;
};

DummySample buildDummySample(DummyMode mode, uint32_t tick) {
  const float wave = sinf(tick * 0.35f);
  switch (mode) {
    case DummyMode::WASPADA:
      // Hanya 1 sensor melewati ambang (Smoke 35% >= 30%) -> Server status WASPADA
      return {3.30f, 1.75f + (wave * 0.05f), 46.0f + (wave * 0.4f), 55.0f, 0.40f};
    case DummyMode::KEBAKARAN:
      // Multi-sensor melewati ambang -> Server status KEBAKARAN + Latch + Relay ON + Push FCM
      return {0.75f, 2.65f + (wave * 0.08f), 65.5f + (wave * 0.5f), 35.0f, 8.50f};
    case DummyMode::FAULT:
      // Nilai sentinel gangguan sensor -> Server status FAULT + Push FCM
      return {0.00f, 0.00f, -99.0f, 0.0f, 0.00f};
    case DummyMode::NORMAL:
    default:
      // Rentang operasi aman Panel Trafo 1 dengan variasi halus untuk grafik Trendline
      return {
        3.28f - (fabsf(wave) * 0.04f),
        0.68f + (fabsf(wave) * 0.06f),
        43.5f + (wave * 1.2f),
        62.0f - (wave * 1.5f),
        0.20f + (wave * 0.15f)
      };
  }
}

const char *modeName(DummyMode m) {
  switch (m) {
    case DummyMode::WASPADA:   return "WASPADA";
    case DummyMode::KEBAKARAN: return "KEBAKARAN";
    case DummyMode::FAULT:     return "FAULT";
    default:                   return "NORMAL";
  }
}

void setStatusLed(bool on) {
#if defined(ESP8266)
  digitalWrite(LED_BUILTIN, on ? LOW : HIGH); // LED onboard ESP8266 umumnya Active-LOW
#else
  digitalWrite(LED_BUILTIN, on ? HIGH : LOW);
#endif
}

void connectWifiBlockingBrief() {
  WiFi.mode(WIFI_STA);
#if !defined(ESP8266)
  WiFi.setSleep(false);
#endif
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

  Serial.printf("[WIFI] Menghubungkan ke '%s'", WIFI_SSID);
  uint32_t start = millis();
  while (WiFi.status() != WL_CONNECTED && (millis() - start) < 12000) {
    delay(400);
    Serial.print(".");
  }
  Serial.println();

  if (WiFi.status() == WL_CONNECTED) {
    Serial.printf("[WIFI] Terhubung! IP: %s | RSSI: %d dBm\n",
                  WiFi.localIP().toString().c_str(), WiFi.RSSI());
  } else {
    Serial.println("[WIFI] Belum tersambung, akan mencoba ulang otomatis...");
  }
}

void sendDummyToSupabase() {
  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("[SKIP] Wi-Fi belum terhubung.");
    return;
  }

  const DummySample s = buildDummySample(currentMode, sampleTick++);

#if defined(ESP8266)
  BearSSL::WiFiClientSecure client;
  client.setInsecure();
#else
  WiFiClientSecure client;
  client.setInsecure();
#endif

  HTTPClient http;
  http.setTimeout(8000);
  String url = String(SUPABASE_URL) + "/rest/v1/rpc/ingest_fire_reading";

  if (!http.begin(client, url)) {
    Serial.println("[ERR] Gagal menginisialisasi koneksi HTTPS.");
    return;
  }

  http.addHeader("Content-Type", "application/json");
  http.addHeader("apikey", SUPABASE_PUBLISHABLE);
  if (strncmp(SUPABASE_PUBLISHABLE, "eyJ", 3) == 0) {
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_PUBLISHABLE);
  }

#if ARDUINOJSON_VERSION_MAJOR >= 7
  JsonDocument reqDoc;
#else
  StaticJsonDocument<384> reqDoc;
#endif
  reqDoc["p_device_code"]        = EFW_DEVICE_CODE;
  reqDoc["p_device_key"]         = EFW_DEVICE_SECRET;
  reqDoc["p_flame_voltage"]      = serialized(String(s.flameV, 3));
  reqDoc["p_smoke_voltage"]      = serialized(String(s.smokeV, 3));
  reqDoc["p_temperature_c"]      = serialized(String(s.tempC, 2));
  reqDoc["p_humidity_rh"]        = serialized(String(s.humRh, 2));
  reqDoc["p_temp_ror_c_per_min"] = serialized(String(s.rorCMin, 2));

  String payload;
  serializeJson(reqDoc, payload);

  Serial.printf("\n[SEND #%lu | Mode:%s] Flm:%.2fV Smk:%.2fV T:%.1fC(%+.1fC/m) RH:%.0f%%\n",
                (unsigned long)sampleTick, modeName(currentMode),
                s.flameV, s.smokeV, s.tempC, s.rorCMin, s.humRh);

  const int httpCode = http.POST(payload);
  String body = http.getString();
  http.end();

  if (httpCode >= 200 && httpCode < 300) {
#if ARDUINOJSON_VERSION_MAJOR >= 7
    JsonDocument resDoc;
#else
    StaticJsonDocument<768> resDoc;
#endif
    if (deserializeJson(resDoc, body) == DeserializationError::Ok) {
      long        readingId = resDoc["reading_id"] | 0L;
      const char *srvStatus = resDoc["current_status"] | "-";
      bool        srvLatch  = resDoc["is_latched"] | false;
      bool        srvRelay  = resDoc["is_relay_on"] | false;
      float       tMax      = resDoc["thresholds"]["temp_max_threshold_c"] | 60.0f;
      float       sPct      = resDoc["thresholds"]["smoke_alert_pct"] | 30.0f;

      setStatusLed(srvRelay);
      Serial.printf("[OK HTTP %d] ID:%ld | Server:%s | Latch:%s | Relay:%s | SyncThr(Tmax:%.1fC Smk:%.0f%%)\n",
                    httpCode, readingId, srvStatus,
                    srvLatch ? "YA" : "TIDAK",
                    srvRelay ? "ON" : "OFF",
                    tMax, sPct);
    } else {
      Serial.printf("[OK HTTP %d] Raw: %s\n", httpCode, body.c_str());
    }
  } else {
    Serial.printf("[GAGAL HTTP %d] %s\n", httpCode, body.c_str());
  }
}

void handleSerialMenu() {
  while (Serial.available()) {
    char c = (char)tolower(Serial.read());
    if (c == '1') {
      currentMode = DummyMode::NORMAL;
      forceSendNow = true;
      Serial.println(">> Mode diubah ke: [1] NORMAL");
    } else if (c == '2') {
      currentMode = DummyMode::WASPADA;
      forceSendNow = true;
      Serial.println(">> Mode diubah ke: [2] WASPADA");
    } else if (c == '3') {
      currentMode = DummyMode::KEBAKARAN;
      forceSendNow = true;
      Serial.println(">> Mode diubah ke: [3] KEBAKARAN (memicu Latch, Relay ON, & Push FCM)");
    } else if (c == '4') {
      currentMode = DummyMode::FAULT;
      forceSendNow = true;
      Serial.println(">> Mode diubah ke: [4] FAULT");
    } else if (c == 'p') {
      sendingPaused = !sendingPaused;
      Serial.printf(">> Pengiriman %s\n", sendingPaused ? "DIJEDA (uji OFFLINE > 60 dtk)" : "DILANJUTKAN");
    } else if (c == 's') {
      forceSendNow = true;
    }
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  setStatusLed(false);
  delay(300);

  Serial.println("\n=============================================================");
  Serial.println("  TEST DUMMY TELEMETRI -> SUPABASE & FLUTTER (NODEMCU ESP)");
  Serial.println("  [1] Normal | [2] Waspada | [3] Kebakaran | [4] Fault");
  Serial.println("  [p] Jeda/Lanjut kirim    | [s] Kirim instan");
  Serial.println("=============================================================");

  connectWifiBlockingBrief();
  forceSendNow = true; // Langsung kirim sampel perdana saat boot
}

void loop() {
  const uint32_t now = millis();
  handleSerialMenu();

  if (WiFi.status() != WL_CONNECTED && (now - lastWifiTryMs >= WIFI_RETRY_MS)) {
    lastWifiTryMs = now;
    Serial.println("[WIFI] Mencoba menyambung ulang...");
    WiFi.disconnect();
    WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  }

  if (!sendingPaused && (forceSendNow || (now - lastSendMs >= SEND_INTERVAL_MS))) {
    forceSendNow = false;
    lastSendMs   = now;
    sendDummyToSupabase();
  }
}
