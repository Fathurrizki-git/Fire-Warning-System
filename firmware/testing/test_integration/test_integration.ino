// ============================================================================
// Uji Integrasi Keseluruhan Perangkat Keras (Modular C++) - Mode Lokal/Bench
// Board: ESP32-WROOM-32U
// - Bus I2C 1 (Wire  GPIO21/22): ADS1115 (A0 SEN-0004, A1 MQ-2), LCD 16x2, AHT20 #1
// - Bus I2C 2 (Wire1 GPIO19/18): AHT20 #2
// - Relay Panel: GPIO26 (Active-HIGH)
// Perintah Serial (115200):
//   [s] Cetak ringkasan detail   [r] Reset Latch Alarm (Acknowledge lokal)
//   [f] Simulasi KEBAKARAN 5 dtk [w] Simulasi WASPADA 5 dtk
//   [t] Toggle Relay Manual      [n] Kembali ke pembacaan sensor murni
// ============================================================================
#include <Arduino.h>
#include <Wire.h>
#include "config.h"
#include "sensors.h"
#include "evaluator.h"
#include "relay_ctrl.h"
#include "lcd_ui.h"

SensorManager    sensors;
AlarmEvaluator   evaluator;
RelayController  relay;
LcdUi            lcdUi;
SensorThresholds thresholds;

uint32_t lastSampleMs  = 0;
uint32_t lastPrintMs   = 0;
uint32_t simUntilMs    = 0;
uint8_t  simMode       = 0; // 0=Live, 1=Waspada, 2=Kebakaran
bool     manualRelayEn = false;
bool     manualRelayOn = false;

void printDiagnostic(const SensorSample &s, const EvalResult &e) {
  Serial.printf(
      "[%s%s] Flm:%4.1f%%(%.2fV) | Smk:%4.1f%%(%.2fV)%s | "
      "T:%.1fC[1:%s 2:%s](%+.1fC/m) | RH:%.0f%% | Relay:%s\n",
      statusToStr(e.confirmed), e.isLatched ? "-LATCH" : "",
      e.flamePct, s.flameVolt, e.smokePct, s.smokeVolt,
      s.mq2WarmingUp ? "[WARM]" : "",
      s.temperatureC,
      s.aht1Ok ? String(s.temp1C, 1).c_str() : "NA",
      s.aht2Ok ? String(s.temp2C, 1).c_str() : "NA",
      s.tempRorCMin, s.humidityRh,
      relay.isRelayOn() ? "ON" : "OFF");
}

void handleSerialCommands(uint32_t nowMs) {
  while (Serial.available()) {
    char c = (char)tolower(Serial.read());
    if (c == 'r') {
      evaluator.setLatched(false);
      manualRelayEn = false;
      relay.setRelay(false);
      Serial.println("[CMD] Latch alarm & Relay berhasil di-reset (Acknowledge lokal).");
    } else if (c == 'f') {
      simMode = 2;
      simUntilMs = nowMs + 5000;
      Serial.println("[SIM] Injeksi skenario KEBAKARAN selama 5 detik...");
    } else if (c == 'w') {
      simMode = 1;
      simUntilMs = nowMs + 5000;
      Serial.println("[SIM] Injeksi skenario WASPADA selama 5 detik...");
    } else if (c == 't') {
      manualRelayEn = true;
      manualRelayOn = !relay.isRelayOn();
      relay.setRelay(manualRelayOn);
      Serial.printf("[CMD] Override Relay Manual -> %s\n", manualRelayOn ? "ON" : "OFF");
    } else if (c == 'n') {
      simMode = 0;
      manualRelayEn = false;
      Serial.println("[CMD] Mode pembacaan sensor fisik aktif.");
    } else if (c == 's') {
      printDiagnostic(sensors.latest(), evaluator.result());
    }
  }
}

void setup() {
  Serial.begin(115200);
  relay.begin();
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL, 100000);
  Wire1.begin(PIN_I2C2_SDA, PIN_I2C2_SCL, 100000);

  lcdUi.begin();
  lcdUi.showBoot("EFW INTEGRASI", "INIT 2xAHT+ADC..");
  sensors.begin();
  delay(800);

  Serial.println("\n=== UJI INTEGRASI KESELURUHAN ESP32-WROOM-32U ===");
  Serial.println("Ketik: [s]=Status [f]=SimApi [w]=SimWaspada [r]=ResetLatch [t]=ToggleRelay [n]=Live");
}

void loop() {
  const uint32_t nowMs = millis();
  handleSerialCommands(nowMs);

  if (relay.checkLocalResetButton(nowMs)) {
    evaluator.setLatched(false);
    manualRelayEn = false;
    relay.setRelay(false);
    Serial.println("[BTN] Tombol BOOT ditahan 2 dtk -> Latch & Relay di-reset.");
  }

  if (nowMs - lastSampleMs >= SAMPLE_INTERVAL_MS) {
    lastSampleMs = nowMs;
    sensors.update(nowMs);

    SensorSample activeSample = sensors.latest();
    if (simMode != 0 && (int32_t)(simUntilMs - nowMs) > 0) {
      activeSample.adsOk  = true;
      activeSample.aht1Ok = true;
      activeSample.aht2Ok = true;
      activeSample.ahtOk  = true;
      activeSample.mq2WarmingUp = false;
      if (simMode == 2) {
        activeSample.flameVolt    = 0.85f;
        activeSample.smokeVolt    = 2.60f;
        activeSample.temp1C       = 66.0f;
        activeSample.temp2C       = 63.5f;
        activeSample.temperatureC = 66.0f;
        activeSample.tempRorCMin  = 8.5f;
        activeSample.humidityRh   = 35.0f;
      } else {
        // Hanya 1 sensor melewati ambang (Smoke 35% >= 30%) agar trigCount == 1 -> WASPADA
        activeSample.flameVolt    = 3.30f;
        activeSample.smokeVolt    = 1.75f;
        activeSample.temp1C       = 46.0f;
        activeSample.temp2C       = 45.2f;
        activeSample.temperatureC = 46.0f;
        activeSample.tempRorCMin  = 0.5f;
        activeSample.humidityRh   = 55.0f;
      }
    } else if (simMode != 0) {
      simMode = 0;
      Serial.println("[SIM] Selesai, kembali ke pembacaan sensor fisik.");
    }

    const EvalResult &ev = evaluator.evaluate(activeSample, thresholds, nowMs);
    if (!manualRelayEn) {
      relay.setRelay(ev.confirmed == SystemStatus::KEBAKARAN || ev.isLatched);
    }
    lcdUi.render(activeSample, ev, relay.isRelayOn(), false, nowMs);

    if (ev.statusChanged || (nowMs - lastPrintMs >= PRINT_INTERVAL_MS)) {
      lastPrintMs = nowMs;
      printDiagnostic(activeSample, ev);
    }
  }

  relay.updateIndicators(evaluator.result().confirmed, nowMs);
}
