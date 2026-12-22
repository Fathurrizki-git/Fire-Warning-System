// ============================================================================
// Uji Modul 3: Sensor Suhu (AHT20 pada Wire GPIO21/22) + Rate-of-Rise (RoR)
// Board: ESP32-WROOM-32U
// - AHT20 -> Bus I2C (Wire) : SDA=GPIO21, SCL=GPIO22 (Addr 0x38)
// - Pin cadangan GPIO19/18 (PIN_I2C2_SDA/SCL) dipertahankan untuk komponen lain
// ============================================================================
#include <Arduino.h>
#include <Wire.h>

constexpr uint8_t PIN_I2C_SDA   = 21;
constexpr uint8_t PIN_I2C_SCL   = 22;
constexpr uint8_t PIN_I2C2_SDA  = 19; // Pin cadangan (masih tersambung ESP32, siap untuk komponen lain)
constexpr uint8_t PIN_I2C2_SCL  = 18; // Pin cadangan (masih tersambung ESP32, siap untuk komponen lain)
constexpr uint8_t AHT20_ADDR    = 0x38;

constexpr float   TEMP_MAX_C    = 60.0f;
constexpr float   TEMP_ROR_LIM  = 6.0f;  // °C/menit

float    refTempC = NAN;
uint32_t refMs    = 0;

uint8_t crc8Aht(const uint8_t *data, uint8_t len) {
  uint8_t crc = 0xFF;
  for (uint8_t i = 0; i < len; i++) {
    crc ^= data[i];
    for (uint8_t b = 0; b < 8; b++) {
      crc = (crc & 0x80) ? (uint8_t)((crc << 1) ^ 0x31) : (uint8_t)(crc << 1);
    }
  }
  return crc;
}

bool initAht20(TwoWire &bus) {
  bus.beginTransmission(AHT20_ADDR);
  if (bus.endTransmission() != 0) return false;

  if (bus.requestFrom(AHT20_ADDR, (uint8_t)1) == 1) {
    uint8_t st = bus.read();
    if ((st & 0x08) == 0) {
      bus.beginTransmission(AHT20_ADDR);
      bus.write(0xBE);
      bus.write(0x08);
      bus.write(0x00);
      if (bus.endTransmission() != 0) return false;
      delay(10);
    }
  }
  return true;
}

bool triggerAht20(TwoWire &bus) {
  bus.beginTransmission(AHT20_ADDR);
  bus.write(0xAC);
  bus.write(0x33);
  bus.write(0x00);
  return (bus.endTransmission() == 0);
}

bool readTriggeredAhtTemp(TwoWire &bus, float &outTempC) {
  if (bus.requestFrom(AHT20_ADDR, (uint8_t)7) != 7) return false;
  uint8_t b[7];
  for (int i = 0; i < 7; i++) b[i] = bus.read();
  if ((b[0] & 0x80) != 0 || crc8Aht(b, 6) != b[6]) return false;

  uint32_t rawT = (((uint32_t)(b[3] & 0x0F)) << 16) | ((uint32_t)b[4] << 8) | b[5];
  outTempC = ((rawT * 200.0f) / 1048576.0f) - 50.0f;
  return true;
}

void setup() {
  Serial.begin(115200);
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL, 100000);
  delay(300);

  Serial.println("\n=== TEST SENSOR SUHU AHT20 (Wire GPIO21/22) ===");
  Serial.printf("Init AHT20 (0x38): %s\n", initAht20(Wire) ? "OK" : "TIDAK TERDETEKSI");
}

void loop() {
  bool trig = triggerAht20(Wire);
  delay(85);

  float tempC = 0.0f;
  bool ok = trig && readTriggeredAhtTemp(Wire, tempC);
  if (!ok) {
    initAht20(Wire);
    Serial.println("[FAULT] AHT20 (0x38) gagal dibaca! Periksa jalur I2C GPIO21/22.");
    delay(1000);
    return;
  }

  uint32_t now = millis();
  float ror = 0.0f;
  if (isnan(refTempC)) {
    refTempC = tempC;
    refMs = now;
  } else if (now - refMs >= 10000) {
    ror = (tempC - refTempC) / ((now - refMs) / 60000.0f);
    if (now - refMs >= 30000) {
      refTempC = tempC;
      refMs = now;
    }
  }

  const char *tStatus = "NORMAL";
  if (tempC <= -10.0f || tempC >= 85.0f)                       tStatus = "FAULT";
  else if (tempC >= TEMP_MAX_C || ror >= TEMP_ROR_LIM * 1.25f) tStatus = "KEBAKARAN";
  else if (tempC >= TEMP_MAX_C - 5.0f || ror >= TEMP_ROR_LIM)  tStatus = "WASPADA";

  Serial.printf("Suhu Panel: %.2f C (RoR: %+.2f C/menit) | Status: %s\n",
                tempC, ror, tStatus);
  delay(915);
}
