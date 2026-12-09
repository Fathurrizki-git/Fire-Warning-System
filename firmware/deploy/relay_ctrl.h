#pragma once
#include "config.h"

enum class BootButtonAction : uint8_t {
  NONE = 0,
  RESET_LATCH,
  OPEN_WIFI_PORTAL
};

class RelayController {
public:
  void begin();
  void setRelay(bool on);
  bool isRelayOn() const { return _isOn; }
  void updateIndicators(SystemStatus st, bool portalActive, uint32_t nowMs);
  BootButtonAction checkBootButton(uint32_t nowMs);

private:
  bool     _isOn          = false;
  bool     _ledState      = false;
  uint32_t _lastLedMs     = 0;
  uint32_t _btnPressMs    = 0;
  bool     _resetFired    = false;
  bool     _portalFired   = false;
};
