#include "supabase_client.h"
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <string.h>

#include "secrets.h"

void SupabaseClient::begin() {
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false); // Jaga stabilitas antena eksternal ESP32-WROOM-32U
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  _lastWifiTryMs = millis();
  Serial.printf("[WIFI] Menghubungkan ke SSID '%s'...\n", WIFI_SSID);
}

bool SupabaseClient::isWifiConnected() const {
  return WiFi.status() == WL_CONNECTED;
}

void SupabaseClient::maintainWifi(uint32_t nowMs) {
  const bool connected = isWifiConnected();
  if (connected && !_wasConnected) {
    _wasConnected = true;
    Serial.printf("[WIFI] Terhubung! IP: %s | RSSI: %d dBm\n",
                  WiFi.localIP().toString().c_str(), WiFi.RSSI());
  } else if (!connected && _wasConnected) {
    _wasConnected = false;
    _cloudHealthy = false;
    Serial.println("[WIFI] Koneksi terputus! Mode proteksi lokal tetap berjalan.");
  }

  if (!connected && (nowMs - _lastWifiTryMs >= WIFI_RETRY_MS)) {
    _lastWifiTryMs = nowMs;
    WiFi.disconnect();
    WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  }
}

SystemStatus SupabaseClient::parseStatus(const char *raw) {
  if (!raw) return SystemStatus::NORMAL;
  if (strcmp(raw, "KEBAKARAN") == 0) return SystemStatus::KEBAKARAN;
  if (strcmp(raw, "WASPADA") == 0)   return SystemStatus::WASPADA;
  if (strcmp(raw, "FAULT") == 0)     return SystemStatus::FAULT;
  return SystemStatus::NORMAL;
}

CloudSyncResponse SupabaseClient::sendReading(const SensorSample &s) {
  CloudSyncResponse out;
  if (!isWifiConnected()) {
    _cloudHealthy = false;
    return out;
  }

  WiFiClientSecure client;
  client.setInsecure();
  client.setTimeout(HTTP_TIMEOUT_MS / 1000 + 1);

  HTTPClient http;
  http.setTimeout(HTTP_TIMEOUT_MS);

  String url = String(SUPABASE_URL) + "/rest/v1/rpc/ingest_fire_reading";
  if (!http.begin(client, url)) {
    _cloudHealthy = false;
    return out;
  }

  http.addHeader("Content-Type", "application/json");
  http.addHeader("apikey", SUPABASE_PUBLISHABLE);
  // Hanya sertakan Authorization Bearer bila memakai legacy JWT key ("eyJ...")
  if (strncmp(SUPABASE_PUBLISHABLE, "eyJ", 3) == 0) {
    http.addHeader("Authorization", String("Bearer ") + SUPABASE_PUBLISHABLE);
  }

  // Kirim nilai sentinel valid apabila modul sensor mengalami gangguan bus I2C (mencegah JSON NaN)
  const float safeFlameV = s.adsOk ? s.flameVolt    : 0.0f;
  const float safeSmokeV = s.adsOk ? s.smokeVolt    : 0.0f;
  const float safeTempC  = (s.ahtOk && !isnan(s.temperatureC)) ? s.temperatureC : -99.0f;
  const float safeHumRh  = (s.ahtOk && !isnan(s.humidityRh))   ? s.humidityRh   : 0.0f;
  const float safeRor    = (s.ahtOk && !isnan(s.tempRorCMin))  ? s.tempRorCMin  : 0.0f;

#if ARDUINOJSON_VERSION_MAJOR >= 7
  JsonDocument reqDoc;
#else
  StaticJsonDocument<384> reqDoc;
#endif
  reqDoc["p_device_code"]          = EFW_DEVICE_CODE;
  reqDoc["p_device_key"]           = EFW_DEVICE_SECRET;
  reqDoc["p_flame_voltage"]        = serialized(String(safeFlameV, 3));
  reqDoc["p_smoke_voltage"]        = serialized(String(safeSmokeV, 3));
  reqDoc["p_temperature_c"]        = serialized(String(safeTempC, 2));
  reqDoc["p_humidity_rh"]          = serialized(String(safeHumRh, 2));
  reqDoc["p_temp_ror_c_per_min"]   = serialized(String(safeRor, 2));

  String payload;
  serializeJson(reqDoc, payload);

  const int httpCode = http.POST(payload);
  if (httpCode >= 200 && httpCode < 300) {
    String body = http.getString();
#if ARDUINOJSON_VERSION_MAJOR >= 7
    JsonDocument resDoc;
#else
    StaticJsonDocument<768> resDoc;
#endif
    if (deserializeJson(resDoc, body) == DeserializationError::Ok) {
      out.ok            = true;
      out.serverStatus  = parseStatus(resDoc["current_status"] | "NORMAL");
      out.serverLatched = resDoc["is_latched"] | false;
      out.serverRelayOn = resDoc["is_relay_on"] | false;

      JsonVariant thr = resDoc["thresholds"];
      if (!thr.isNull()) {
        out.hasThresholds              = true;
        out.thresholds.flameIdleV       = thr["flame_idle_v"]            | 3.40f;
        out.thresholds.flameAlertPct    = thr["flame_alert_pct"]         | 45.0f;
        out.thresholds.mq2BaselineV     = thr["mq2_baseline_v"]          | 0.65f;
        out.thresholds.smokeAlertPct    = thr["smoke_alert_pct"]         | 30.0f;
        out.thresholds.tempBaselineC    = thr["temp_baseline_c"]         | 42.0f;
        out.thresholds.tempMaxC         = thr["temp_max_threshold_c"]    | 60.0f;
        out.thresholds.tempRorLimitCMin = thr["temp_ror_limit_c_per_min"]| 6.0f;
        out.thresholds.humidityMinPct   = thr["humidity_min_pct"]        | 25.0f;
        out.thresholds.humidityMaxPct   = thr["humidity_max_pct"]        | 85.0f;
      }
      _cloudHealthy = true;
    }
  } else {
    _cloudHealthy = false;
    Serial.printf("[CLOUD] Gagal kirim RPC (HTTP %d): %s\n",
                  httpCode, http.getString().c_str());
  }

  http.end();
  return out;
}
