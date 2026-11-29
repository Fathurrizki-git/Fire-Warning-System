#pragma once
#include "config.h"

class RelayController {
public:
  void begin();
  void setRelay(bool on);
  bool isRelayOn() const { return _isOn; }
  void updateIndicators(SystemStatus st, uint32_t nowMs);
  bool checkLocalResetButton(uint32_t nowMs);

private:
  bool     _isOn       = false;
  bool     _ledState   = false;
  uint32_t _lastLedMs  = 0;
  uint32_t _btnPressMs = 0;
  bool     _btnHandled = false;
};
