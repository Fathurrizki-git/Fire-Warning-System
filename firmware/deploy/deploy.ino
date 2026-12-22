// ============================================================================
// Firmware Produksi (Deploy) Early Fire Warning System - ESP32-WROOM-32U
// Fitur Utama:
// - Bus I2C (Wire GPIO21/22): ADS1115 (SEN-0004 A0 & MQ-2 A1), LCD 16x2, AHT20 (Suhu)
// - Pin cadangan GPIO19/18 (PIN_I2C2_SDA/SCL) dipertahankan untuk ekspansi komponen lain
// - Wi-Fi Manager Captive Portal Native Non-Blocking (EFWS-DEVICE / 192.168.4.1)
//   dengan branding PT KTI (/logo.png & /bg.jpg di PROGMEM)
// - Proteksi lokal fail-safe (Relay GPIO26 Active-HIGH & LCD 16x2 aktif meski tanpa Wi-Fi)
// - Pengiriman berkala tiap 5 dtk ke Supabase (`ingest_fire_reading`) + kirim instan saat alarm
// - Sinkronisasi ambang batas dinamis (NVS) & status Latch/Acknowledge aplikasi
// - Tombol BOOT (GPIO0): tahan 2 dtk = Reset Latch lokal | tahan 6 dtk = Buka Portal Wi-Fi
// - Hardware Task Watchdog Timer (30 dtk)
// ============================================================================
#include <Arduino.h>
#include <Wire.h>
#include <esp_system.h>
#include <esp_task_wdt.h>

#include "config.h"
#include "sensors.h"
#include "evaluator.h"
#include "relay_ctrl.h"
#include "lcd_ui.h"
#include "wifi_portal.h"
#include "supabase_client.h"

SensorManager   sensors;
AlarmEvaluator  evaluator;
RelayController relay;
LcdUi           lcdUi;
WiFiPortal      wifiPortal;
SupabaseClient  cloud;

uint32_t lastSendMs         = 0;
uint32_t nextSendIntervalMs = SEND_INTERVAL_MS;
uint32_t lastLogMs          = 0;
bool     serverRelayCmd     = false;

static const char *resetReasonToStr(esp_reset_reason_t reason) {
  switch (reason) {
    case ESP_RST_POWERON:   return "POWERON";
    case ESP_RST_EXT:       return "EXT_PIN";
    case ESP_RST_SW:        return "SW_RESET";
    case ESP_RST_PANIC:     return "PANIC";
    case ESP_RST_INT_WDT:   return "INT_WDT";
    case ESP_RST_TASK_WDT:  return "TASK_WDT";
    case ESP_RST_WDT:       return "OTHER_WDT";
    case ESP_RST_DEEPSLEEP: return "DEEPSLEEP";
    case ESP_RST_BROWNOUT:  return "BROWNOUT";
    case ESP_RST_SDIO:      return "SDIO";
    default:                return "UNKNOWN";
  }
}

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

  lcdUi.begin();
  lcdUi.showMessage("EFW PANEL TRAFO", "BOOTING ESP32U..");

  evaluator.begin();
  sensors.begin();
  wifiPortal.begin();
  initWatchdog();

  const esp_reset_reason_t rstReason = esp_reset_reason();
  Serial.println("\n=== EFW DEPLOY FIRMWARE (ESP32-WROOM-32U | WI-FI PORTAL) AKTIF ===");
  Serial.printf("[BOOT] Alasan reset terakhir: %s (%d)\n",
                resetReasonToStr(rstReason), static_cast<int>(rstReason));
  Serial.println("[INFO] Tahan BOOT 2 dtk = Reset Latch | Tahan BOOT 6 dtk = Buka Portal Wi-Fi");
}

void loop() {
  esp_task_wdt_reset();
  const uint32_t nowMs = millis();

  sensors.tick(nowMs);
  wifiPortal.tick(nowMs, sensors.latest(), evaluator.result(), relay.isRelayOn());
  if (!wifiPortal.isWifiConnected()) {
    cloud.markOffline();
    nextSendIntervalMs = SEND_INTERVAL_MS;
  }

  // Tombol BOOT (GPIO0): tahan 2 dtk -> reset latch lokal; tahan 6 dtk -> buka Portal Wi-Fi
  const BootButtonAction btnAct = relay.checkBootButton(nowMs);
  if (btnAct == BootButtonAction::RESET_LATCH) {
    evaluator.resetLocalLatch();
    serverRelayCmd = false;
    Serial.println("[LOCAL] Reset latch manual melalui tombol BOOT (2 dtk).");
  } else if (btnAct == BootButtonAction::OPEN_WIFI_PORTAL) {
    wifiPortal.startPortal(nowMs);
    lcdUi.showMessage("WIFI SETUP MODE", "AP:192.168.4.1");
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
      const char *netStr = wifiPortal.isPortalActive()
          ? "AP-SETUP"
          : (cloud.isCloudHealthy() ? "CLOUD" : (wifiPortal.isWifiConnected() ? "WIFI" : "OFFLINE"));
      Serial.printf(
          "[%s%s] Flm:%3.0f%%(%.2fV) Smk:%3.0f%%(%.2fV)%s "
          "T:%s(%+.1fC/m) RL:%d NET:%s\n",
          statusToStr(ev.confirmed), ev.isLatched ? "*" : "",
          ev.flamePct, s.flameVolt, ev.smokePct, s.smokeVolt,
          s.mq2WarmingUp ? "[W]" : "",
          s.ahtOk ? (String(s.temperatureC, 1) + "C").c_str() : "NA",
          s.tempRorCMin,
          relay.isRelayOn() ? 1 : 0, netStr);
    }
  }

  // Kirim pembacaan ke Supabase tiap 5 detik (backoff 10 dtk jika gagal) ATAU instan saat alarm berubah
  if (wifiPortal.isWifiConnected() && (urgentSend || (nowMs - lastSendMs >= nextSendIntervalMs))) {
    esp_task_wdt_reset();
    CloudSyncResponse sync = cloud.sendReading(sensors.latest());
    esp_task_wdt_reset();
    lastSendMs = millis();

    if (sync.ok) {
      nextSendIntervalMs = SEND_INTERVAL_MS;
      evaluator.applyServerSync(sync);
      serverRelayCmd = sync.serverRelayOn;

      const EvalResult &evAfter = evaluator.result();
      const bool shouldRelayOn = (evAfter.confirmed == SystemStatus::KEBAKARAN) ||
                                 evAfter.isLatched || serverRelayCmd;
      relay.setRelay(shouldRelayOn);
    } else {
      nextSendIntervalMs = CLOUD_FAIL_BACKOFF_MS;
    }
  }

  lcdUi.render(sensors.latest(), evaluator.result(), relay.isRelayOn(),
               wifiPortal.isWifiConnected(), cloud.isCloudHealthy(),
               wifiPortal.isPortalActive(), nowMs);
  relay.updateIndicators(evaluator.result().confirmed, wifiPortal.isPortalActive(), nowMs);
}
