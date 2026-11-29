#pragma once
#include "config.h"
#include <Wire.h>

class SensorManager {
public:
  void begin();
  void update(uint32_t nowMs);
  const SensorSample &latest() const { return _sample; }

private:
  bool readAdsVoltAvg(uint8_t ch, float &outVolt);
  static bool initAhtBus(TwoWire &bus);
  static bool triggerAhtBus(TwoWire &bus);
  static bool collectAhtBus(TwoWire &bus, float &outTempC, float &outHumRh);
  void updateRateOfRise(uint32_t nowMs, float tempC);
  static uint8_t crc8Aht(const uint8_t *data, uint8_t len);

  SensorSample _sample;
  uint32_t _bootMs = 0;

  // Ring buffer 60 detik (12 slot @ 5 detik) untuk laju kenaikan suhu (°C/menit)
  static constexpr uint8_t ROR_SLOTS = 12;
  float    _histTemp[ROR_SLOTS] = {};
  uint32_t _histMs[ROR_SLOTS]   = {};
  uint8_t  _histHead   = 0;
  uint8_t  _histCount  = 0;
  uint32_t _lastHistMs = 0;
};
