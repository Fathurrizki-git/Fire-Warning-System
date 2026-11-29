// ============================================================================
// Uji Modul 2: Sensor Asap/Gas (MQ-2) via ADC Eksternal ADS1115 Kanal A1
// Board: ESP32-WROOM-32U | I2C: SDA=GPIO21, SCL=GPIO22 | ADS1115 Addr: 0x48
// ============================================================================
#include <Arduino.h>
#include <Wire.h>

constexpr uint8_t  PIN_I2C_SDA     = 21;
constexpr uint8_t  PIN_I2C_SCL     = 22;
constexpr uint8_t  ADS1115_ADDR    = 0x48;
constexpr float    MQ2_BASELINE_V  = 0.65f; // Baseline udara bersih
constexpr float    SMOKE_ALERT_PCT = 30.0f; // Ambang waspada (%)
constexpr uint32_t WARMUP_MS       = 15000; // Pemanasan awal elemen MQ-2

uint32_t bootMs = 0;

bool readAdsChannelVolt(uint8_t ch, float &outVolt, int16_t &outRaw) {
  const uint16_t cfg = 0x8183U | (uint16_t)((0x04U + (ch & 0x03U)) << 12);
  Wire.beginTransmission(ADS1115_ADDR);
  Wire.write(0x01);
  Wire.write((uint8_t)(cfg >> 8));
  Wire.write((uint8_t)(cfg & 0xFF));
  if (Wire.endTransmission() != 0) return false;

  delay(9);
  Wire.beginTransmission(ADS1115_ADDR);
  Wire.write(0x00);
  if (Wire.endTransmission() != 0) return false;
  if (Wire.requestFrom(ADS1115_ADDR, (uint8_t)2) != 2) return false;

  outRaw = (int16_t)((Wire.read() << 8) | Wire.read());
  if (outRaw < 0) outRaw = 0;
  outVolt = outRaw * 0.0001875f;
  return true;
}

void setup() {
  Serial.begin(115200);
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  bootMs = millis();
  delay(300);
  Serial.println("\n=== TEST SENSOR ASAP MQ-2 (ADS1115 A1) ===");
}

void loop() {
  float volt = 0.0f;
  int16_t raw = 0;

  if (!readAdsChannelVolt(1, volt, raw)) {
    Serial.println("[FAULT] ADS1115 (0x48) tidak terdeteksi di bus I2C!");
    delay(1000);
    return;
  }

  float pct = constrain((volt / 5.0f) * 100.0f, 0.0f, 100.0f);
  uint32_t elapsed = millis() - bootMs;
  const char *status = "NORMAL";

  if (volt <= 0.02f || volt >= 4.98f)          status = "FAULT";
  else if (elapsed < WARMUP_MS)                status = "WARM-UP";
  else if (pct >= SMOKE_ALERT_PCT * 1.35f)     status = "KEBAKARAN";
  else if (pct >= SMOKE_ALERT_PCT)             status = "WASPADA";

  Serial.printf("RAW: %5d | AO: %.3f V (Base %.2fV) | Asap: %5.1f %% | Status: %s\n",
                raw, volt, MQ2_BASELINE_V, pct, status);
  delay(500);
}
