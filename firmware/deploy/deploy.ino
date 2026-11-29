// ============================================================================
// Firmware Produksi (Deploy) Early Fire Warning System - ESP32-WROOM-32U
// Fitur Utama:
// - Bus I2C 1 (Wire  GPIO21/22): ADS1115 (SEN-0004 A0 & MQ-2 A1), LCD 16x2, AHT20 #1
// - Bus I2C 2 (Wire1 GPIO19/18): AHT20 #2 (deteksi hotspot max(T1,T2) & avg(RH1,RH2))
// - Perhitungan Rate-of-Rise (°C/menit), voting multi-sensor, konfirmasi >= 2 dtk
// - Proteksi lokal fail-safe (Relay GPIO26 Active-HIGH & LCD 16x2 aktif meski tanpa Wi-Fi)
// - Pengiriman berkala tiap 5 dtk ke Supabase (`ingest_fire_reading`) + kirim instan saat alarm
// - Sinkronisasi ambang batas dinamis (disimpan ke NVS) & status Latch/Acknowledge aplikasi
// - Hardware Task Watchdog Timer (auto-recovery dari gangguan EMI panel listrik)
// ============================================================================
#include <Arduino.h>
#include <Wire.h>
#include <esp_task_wdt.h>

#include "config.h"
#include "sensors.h"
#include "evaluator.h"
#include "relay_ctrl.h"
#include "lcd_ui.h"
#include "supabase_client.h"

SensorManager   sensors;
AlarmEvaluator  evaluator;
RelayController relay;
LcdUi           lcdUi;
SupabaseClient  cloud;

uint32_t lastSendMs     = 0;
uint32_t lastLogMs      = 0;
bool     serverRelayCmd = false;

static void initWatchdog() {
#if defined(ESP_ARDUINO_VERSION_MAJOR) && ESP_ARDUINO_VERSION_MAJOR >= 3
  esp_task_wdt_config_t wdtCfg = {
      .timeout_ms     = WDT_TIMEOUT_SEC * 1000,
      .idle_core_mask = 0,
      .trigger_panic  = true,
  };
  if (esp_task_wdt_init(&wdtCfg) == ESP_ERR_INVALID_STATE) {
    esp_task_wdt_reconfigure(&wdtCfg);
  }
  esp_task_wdt_add(NULL);
#else
  esp_task_wdt_init(WDT_TIMEOUT_SEC, true);
  esp_task_wdt_add(NULL);
#endif
}

void setup() {
  Serial.begin(115200);
  relay.begin();

  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL, 100000);
  Wire1.begin(PIN_I2C2_SDA, PIN_I2C2_SCL, 100000);

  lcdUi.begin();
  lcdUi.showMessage("EFW PANEL TRAFO", "BOOTING ESP32U..");

  evaluator.begin();
  sensors.begin();
  cloud.begin();
  initWatchdog();

  Serial.println("\n=== EFW DEPLOY FIRMWARE (ESP32-WROOM-32U | DUAL AHT20) AKTIF ===");
}

void loop() {
  esp_task_wdt_reset();
  const uint32_t nowMs = millis();

  cloud.maintainWifi(nowMs);
  sensors.tick(nowMs);

  // Tombol BOOT ditahan 2 detik untuk reset latch lokal saat pemeliharaan/offline
  if (relay.checkLocalResetButton(nowMs)) {
    evaluator.resetLocalLatch();
    serverRelayCmd = false;
    Serial.println("[LOCAL] Reset latch manual melalui tombol panel.");
  }

  bool urgentSend = false;
  if (sensors.consumeNewSampleFlag()) {
    const EvalResult &ev = evaluator.evaluate(sensors.latest(), nowMs);

    // Proteksi fail-safe instan: Relay langsung ON saat KEBAKARAN terkonfirmasi lokal
    const bool localFireActive = (ev.confirmed == SystemStatus::KEBAKARAN) || ev.isLatched;
    relay.setRelay(localFireActive || (cloud.isCloudHealthy() && serverRelayCmd));

    if (ev.statusChanged && (nowMs - lastSendMs >= MIN_URGENT_GAP_MS)) {
      urgentSend = true;
    }

    if (ev.statusChanged || (nowMs - lastLogMs >= SEND_INTERVAL_MS)) {
      lastLogMs = nowMs;
      const SensorSample &s = sensors.latest();
      Serial.printf(
          "[%s%s] Flm:%3.0f%%(%.2fV) Smk:%3.0f%%(%.2fV)%s "
          "T:%.1fC[1:%s 2:%s](%+.1fC/m) RH:%.0f%% RL:%d NET:%s\n",
          statusToStr(ev.confirmed), ev.isLatched ? "*" : "",
          ev.flamePct, s.flameVolt, ev.smokePct, s.smokeVolt,
          s.mq2WarmingUp ? "[W]" : "",
          s.temperatureC,
          s.aht1Ok ? String(s.temp1C, 1).c_str() : "NA",
          s.aht2Ok ? String(s.temp2C, 1).c_str() : "NA",
          s.tempRorCMin, s.humidityRh,
          relay.isRelayOn() ? 1 : 0,
          cloud.isCloudHealthy() ? "CLOUD" : (cloud.isWifiConnected() ? "WIFI" : "OFFLINE"));
    }
  }

  // Kirim pembacaan ke Supabase tiap 5 detik ATAU seketika saat status alarm berubah
  if (urgentSend || (nowMs - lastSendMs >= SEND_INTERVAL_MS)) {
    lastSendMs = nowMs;
    CloudSyncResponse sync = cloud.sendReading(sensors.latest());
    if (sync.ok) {
      evaluator.applyServerSync(sync);
      serverRelayCmd = sync.serverRelayOn;

      const EvalResult &evAfter = evaluator.result();
      const bool shouldRelayOn = (evAfter.confirmed == SystemStatus::KEBAKARAN) ||
                                 evAfter.isLatched || serverRelayCmd;
      relay.setRelay(shouldRelayOn);
    }
  }

  lcdUi.render(sensors.latest(), evaluator.result(), relay.isRelayOn(),
               cloud.isWifiConnected(), cloud.isCloudHealthy(), nowMs);
  relay.updateIndicators(evaluator.result().confirmed, nowMs);
}
