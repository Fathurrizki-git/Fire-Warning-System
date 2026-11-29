#include "sensors.h"
#include <math.h>

void SensorManager::begin() {
  _bootMs = millis();
  _sample.mq2WarmingUp = true;
  initAhtBus(Wire);
  initAhtBus(Wire1);

  // Pembacaan perdana sinkron agar sampel pertama langsung valid saat sistem menyala
  triggerBothAht();
  if (_ahtWaiting) {
    delay(85);
    collectBothAht(millis());
  }

  float fV = 0.0f, sV = 0.0f;
  bool ok0 = readAdsVoltAvg(0, fV);
  bool ok1 = readAdsVoltAvg(1, sV);
  _sample.adsOk     = ok0 && ok1;
  _sample.flameVolt = ok0 ? fV : 0.0f;
  _sample.smokeVolt = ok1 ? sV : 0.0f;
  _lastAdsMs        = millis();
  _hasNewSample     = true;
}

bool SensorManager::readAdsVoltAvg(uint8_t ch, float &outVolt) {
  // Single-shot, MUX AINx-GND, PGA +/-6.144V (0.1875 mV/bit), 128 SPS
  const uint16_t cfg = 0x8183U | (uint16_t)((0x04U + (ch & 0x03U)) << 12);
  float sum = 0.0f;
  constexpr uint8_t SAMPLES = 3;

  for (uint8_t i = 0; i < SAMPLES; i++) {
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

    int16_t raw = (int16_t)((Wire.read() << 8) | Wire.read());
    if (raw < 0) raw = 0;
    sum += raw * 0.0001875f;
  }
  outVolt = sum / SAMPLES;
  return true;
}

bool SensorManager::initAhtBus(TwoWire &bus) {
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

uint8_t SensorManager::crc8Aht(const uint8_t *data, uint8_t len) {
  uint8_t crc = 0xFF;
  for (uint8_t i = 0; i < len; i++) {
    crc ^= data[i];
    for (uint8_t b = 0; b < 8; b++) {
      crc = (crc & 0x80) ? (uint8_t)((crc << 1) ^ 0x31) : (uint8_t)(crc << 1);
    }
  }
  return crc;
}

bool SensorManager::triggerAhtBus(TwoWire &bus) {
  bus.beginTransmission(AHT20_ADDR);
  bus.write(0xAC);
  bus.write(0x33);
  bus.write(0x00);
  return (bus.endTransmission() == 0);
}

bool SensorManager::collectAhtBus(TwoWire &bus, float &outTempC, float &outHumRh) {
  if (bus.requestFrom(AHT20_ADDR, (uint8_t)7) != 7) return false;
  uint8_t b[7];
  for (uint8_t i = 0; i < 7; i++) b[i] = bus.read();
  if ((b[0] & 0x80) != 0 || crc8Aht(b, 6) != b[6]) return false;

  uint32_t rawH = ((uint32_t)b[1] << 12) | ((uint32_t)b[2] << 4) | (b[3] >> 4);
  uint32_t rawT = (((uint32_t)(b[3] & 0x0F)) << 16) | ((uint32_t)b[4] << 8) | b[5];

  outHumRh = (rawH * 100.0f) / 1048576.0f;
  outTempC = ((rawT * 200.0f) / 1048576.0f) - 50.0f;
  return true;
}

void SensorManager::triggerBothAht() {
  _trig1Ok = triggerAhtBus(Wire);
  _trig2Ok = triggerAhtBus(Wire1);
  if (!_trig1Ok) initAhtBus(Wire);
  if (!_trig2Ok) initAhtBus(Wire1);

  if (_trig1Ok || _trig2Ok) {
    _ahtWaiting = true;
    _ahtTrigMs  = millis();
  } else {
    _sample.aht1Ok = false;
    _sample.aht2Ok = false;
    _sample.ahtOk  = false;
  }
}

void SensorManager::collectBothAht(uint32_t nowMs) {
  _ahtWaiting = false;
  _sample.aht1Ok = _trig1Ok && collectAhtBus(Wire,  _sample.temp1C, _sample.hum1Rh);
  _sample.aht2Ok = _trig2Ok && collectAhtBus(Wire1, _sample.temp2C, _sample.hum2Rh);

  if (!_sample.aht1Ok) initAhtBus(Wire);
  if (!_sample.aht2Ok) initAhtBus(Wire1);

  _sample.ahtOk = REQUIRE_BOTH_AHT20 ? (_sample.aht1Ok && _sample.aht2Ok)
                                     : (_sample.aht1Ok || _sample.aht2Ok);

  if (_sample.aht1Ok && _sample.aht2Ok) {
    // Suhu memakai nilai tertinggi (hotspot) & kelembapan memakai rata-rata kedua sensor
    _sample.temperatureC = max(_sample.temp1C, _sample.temp2C);
    _sample.humidityRh   = (_sample.hum1Rh + _sample.hum2Rh) * 0.5f;
  } else if (_sample.aht1Ok) {
    _sample.temperatureC = _sample.temp1C;
    _sample.humidityRh   = _sample.hum1Rh;
  } else if (_sample.aht2Ok) {
    _sample.temperatureC = _sample.temp2C;
    _sample.humidityRh   = _sample.hum2Rh;
  }

  if (_sample.ahtOk) {
    updateRateOfRise(nowMs, _sample.temperatureC);
  }
}

void SensorManager::updateRateOfRise(uint32_t nowMs, float tempC) {
  if (_histCount == 0 || (nowMs - _lastHistMs >= 5000)) {
    _histTemp[_histHead] = tempC;
    _histMs[_histHead]   = nowMs;
    _histHead = (_histHead + 1) % ROR_SLOTS;
    if (_histCount < ROR_SLOTS) _histCount++;
    _lastHistMs = nowMs;
  }

  float bestRor = 0.0f;
  for (uint8_t i = 0; i < _histCount; i++) {
    uint8_t idx = (_histHead + ROR_SLOTS - 1 - i) % ROR_SLOTS;
    uint32_t dtMs = nowMs - _histMs[idx];
    if (dtMs >= 20000) {
      bestRor = (tempC - _histTemp[idx]) / (dtMs / 60000.0f);
    }
  }
  _sample.tempRorCMin = roundf(bestRor * 100.0f) / 100.0f;
}

void SensorManager::tick(uint32_t nowMs) {
  _sample.mq2WarmingUp = (nowMs - _bootMs) < MQ2_WARMUP_MS;

  if (_ahtWaiting && (nowMs - _ahtTrigMs >= 85)) {
    collectBothAht(nowMs);
  }

  if (nowMs - _lastAdsMs >= SAMPLE_INTERVAL_MS) {
    _lastAdsMs = nowMs;
    float fV = 0.0f, sV = 0.0f;
    bool ok0 = readAdsVoltAvg(0, fV);
    bool ok1 = readAdsVoltAvg(1, sV);
    _sample.adsOk     = ok0 && ok1;
    _sample.flameVolt = ok0 ? fV : 0.0f;
    _sample.smokeVolt = ok1 ? sV : 0.0f;

    if (!_ahtWaiting) {
      triggerBothAht();
    }
    _hasNewSample = true;
  }
}

bool SensorManager::consumeNewSampleFlag() {
  if (!_hasNewSample) return false;
  _hasNewSample = false;
  return true;
}
