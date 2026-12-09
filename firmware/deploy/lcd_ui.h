#pragma once
#include "config.h"
#include <LiquidCrystal_I2C.h>

class LcdUi {
public:
  bool begin();
  void showMessage(const char *line0, const char *line1);
  void render(const SensorSample &s, const EvalResult &e, bool relayOn,
              bool wifiOk, bool cloudOk, bool portalActive, uint32_t nowMs);

private:
  void printRow(uint8_t row, const char *text);

  LiquidCrystal_I2C *_lcd = nullptr;
  uint8_t  _addr          = 0;
  uint8_t  _page          = 0;
  uint32_t _lastPageMs    = 0;
  uint32_t _lastRenderMs  = 0;
};
