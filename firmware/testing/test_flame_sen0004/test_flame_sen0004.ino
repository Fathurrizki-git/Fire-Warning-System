// ============================================================================
// Uji Modul 1: Sensor Api (Flame SEN-0004) via ADC Eksternal ADS1115 Kanal A0
// Board: ESP32-WROOM-32U | I2C: SDA=GPIO21, SCL=GPIO22 | ADS1115 Addr: 0x48
// ============================================================================
#include <Arduino.h>
#include <Wire.h>

constexpr uint8_t PIN_I2C_SDA    = 21;
constexpr uint8_t PIN_I2C_SCL    = 22;
constexpr uint8_t ADS1115_ADDR   = 0x48;
constexpr float   FLAME_IDLE_V   = 3.40f; // Tegangan AO saat tidak ada api
constexpr float   FLAME_ALERT_PC = 45.0f; // Ambang bahaya (%)

bool readAdsChannelVolt(uint8_t ch, float &outVolt, int16_t &outRaw) {
  // Single-shot, MUX AINx-GND, PGA +/-6.144V (0.1875 mV/bit), 128 SPS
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
  delay(300);
  Serial.println("\n=== TEST SENSOR FLAME (SEN-0004 @ ADS1115 A0) ===");
}

void loop() {
  float volt = 0.0f;
  int16_t raw = 0;

  if (!readAdsChannelVolt(0, volt, raw)) {
    Serial.println("[FAULT] ADS1115 (0x48) tidak terdeteksi di bus I2C!");
    delay(1000);
    return;
  }

  float pct = constrain(((FLAME_IDLE_V - volt) / FLAME_IDLE_V) * 100.0f, 0.0f, 100.0f);
  const char *status = "NORMAL";
  if (volt <= 0.02f || volt >= 4.98f) status = "FAULT";
  else if (pct >= FLAME_ALERT_PC)     status = "KEBAKARAN";
  else if (pct >= FLAME_ALERT_PC * 0.7f) status = "WASPADA";

  Serial.printf("RAW: %5d | AO: %.3f V | Intensitas: %5.1f %% | Status: %s\n",
                raw, volt, pct, status);
  delay(500);
}
