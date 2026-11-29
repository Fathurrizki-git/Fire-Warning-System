// ============================================================================
// Uji Modul 3: Dual Sensor Suhu & Kelembapan (2x AHT20 pada Wire & Wire1) + RoR
// Board: ESP32-WROOM-32U
// - AHT20 #1 -> Bus I2C 1 (Wire)  : SDA=GPIO21, SCL=GPIO22 (Addr 0x38)
// - AHT20 #2 -> Bus I2C 2 (Wire1) : SDA=GPIO19, SCL=GPIO18 (Addr 0x38)
// ============================================================================
#include <Arduino.h>
#include <Wire.h>

constexpr uint8_t PIN_I2C_SDA   = 21;
constexpr uint8_t PIN_I2C_SCL   = 22;
constexpr uint8_t PIN_I2C2_SDA  = 19;
constexpr uint8_t PIN_I2C2_SCL  = 18;
constexpr uint8_t AHT20_ADDR    = 0x38;

constexpr float   TEMP_MAX_C    = 60.0f;
constexpr float   TEMP_ROR_LIM  = 6.0f;  // °C/menit
constexpr float   HUM_MIN_PCT   = 25.0f;
constexpr float   HUM_MAX_PCT   = 85.0f;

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

bool readTriggeredAht20(TwoWire &bus, float &outTempC, float &outHumRh) {
  if (bus.requestFrom(AHT20_ADDR, (uint8_t)7) != 7) return false;
  uint8_t b[7];
  for (int i = 0; i < 7; i++) b[i] = bus.read();
  if ((b[0] & 0x80) != 0 || crc8Aht(b, 6) != b[6]) return false;

  uint32_t rawH = ((uint32_t)b[1] << 12) | ((uint32_t)b[2] << 4) | (b[3] >> 4);
  uint32_t rawT = (((uint32_t)(b[3] & 0x0F)) << 16) | ((uint32_t)b[4] << 8) | b[5];

  outHumRh = (rawH * 100.0f) / 1048576.0f;
  outTempC = ((rawT * 200.0f) / 1048576.0f) - 50.0f;
  return true;
}

void setup() {
  Serial.begin(115200);
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL, 100000);
  Wire1.begin(PIN_I2C2_SDA, PIN_I2C2_SCL, 100000);
  delay(300);

  Serial.println("\n=== TEST DUAL SENSOR AHT20 (Wire GPIO21/22 & Wire1 GPIO19/18) ===");
  Serial.printf("Init AHT20 #1 (Wire) : %s\n", initAht20(Wire)  ? "OK" : "TIDAK TERDETEKSI");
  Serial.printf("Init AHT20 #2 (Wire1): %s\n", initAht20(Wire1) ? "OK" : "TIDAK TERDETEKSI");
}

void loop() {
  bool trig1 = triggerAht20(Wire);
  bool trig2 = triggerAht20(Wire1);
  delay(85);

  float t1 = 0.0f, h1 = 0.0f, t2 = 0.0f, h2 = 0.0f;
  bool ok1 = trig1 && readTriggeredAht20(Wire,  t1, h1);
  bool ok2 = trig2 && readTriggeredAht20(Wire1, t2, h2);

  if (!ok1) initAht20(Wire);
  if (!ok2) initAht20(Wire1);

  if (!ok1 && !ok2) {
    Serial.println("[FAULT] Kedua AHT20 (#1 & #2) gagal dibaca! Periksa jalur I2C.");
    delay(1000);
    return;
  }

  // Ambil suhu maksimum (hotspot) untuk keamanan proteksi & rata-rata untuk kelembapan
  float tempC = (ok1 && ok2) ? max(t1, t2) : (ok1 ? t1 : t2);
  float humRh = (ok1 && ok2) ? ((h1 + h2) * 0.5f) : (ok1 ? h1 : h2);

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

  const char *hStatus = "NORMAL";
  if (humRh <= 1.0f || humRh >= 99.5f)                               hStatus = "FAULT";
  else if (humRh < HUM_MIN_PCT - 8.0f || humRh > HUM_MAX_PCT + 8.0f) hStatus = "KEBAKARAN";
  else if (humRh < HUM_MIN_PCT || humRh > HUM_MAX_PCT)               hStatus = "WASPADA";

  char s1Buf[28], s2Buf[28];
  if (ok1) snprintf(s1Buf, sizeof(s1Buf), "%.1fC/%.0f%%", t1, h1);
  else     snprintf(s1Buf, sizeof(s1Buf), "N/A");
  if (ok2) snprintf(s2Buf, sizeof(s2Buf), "%.1fC/%.0f%%", t2, h2);
  else     snprintf(s2Buf, sizeof(s2Buf), "N/A");

  Serial.printf("AHT1:%-11s | AHT2:%-11s => Panel T:%.1fC (RoR:%+.2fC/m)[%s] RH:%.1f%%[%s]\n",
                s1Buf, s2Buf, tempC, ror, tStatus, humRh, hStatus);
  delay(915);
}
