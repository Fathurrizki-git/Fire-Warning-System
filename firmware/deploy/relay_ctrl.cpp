#include "relay_ctrl.h"

void RelayController::begin() {
  digitalWrite(PIN_RELAY, RELAY_ACTIVE_HIGH ? LOW : HIGH);
  pinMode(PIN_RELAY, OUTPUT);
  pinMode(PIN_STATUS_LED, OUTPUT);
  pinMode(PIN_RESET_BTN, INPUT_PULLUP);
  setRelay(false);
}

void RelayController::setRelay(bool on) {
  if (_isOn == on) return;
  _isOn = on;
  const uint8_t level = RELAY_ACTIVE_HIGH ? (on ? HIGH : LOW) : (on ? LOW : HIGH);
  digitalWrite(PIN_RELAY, level);
  Serial.printf("[RELAY] GPIO%d -> %s (Pin=%s)\n",
                PIN_RELAY, on ? "ON" : "OFF", level == HIGH ? "HIGH" : "LOW");
}

void RelayController::updateIndicators(SystemStatus st, bool portalActive, uint32_t nowMs) {
  uint32_t period = 1200;
  if (st == SystemStatus::KEBAKARAN)    period = 150;
  else if (st == SystemStatus::WASPADA) period = 400;
  else if (st == SystemStatus::FAULT)   period = 700;
  else if (portalActive)                period = 250; // Kedip cepat halus penanda mode setup AP

  if (nowMs - _lastLedMs >= period) {
    _lastLedMs = nowMs;
    _ledState  = !_ledState;
    digitalWrite(PIN_STATUS_LED, _ledState ? HIGH : LOW);
  }
}

BootButtonAction RelayController::checkBootButton(uint32_t nowMs) {
  if (digitalRead(PIN_RESET_BTN) == LOW) {
    if (_btnPressMs == 0) _btnPressMs = nowMs;
    const uint32_t heldMs = nowMs - _btnPressMs;

    if (!_resetFired && heldMs >= BTN_RESET_LATCH_MS) {
      _resetFired = true;
      return BootButtonAction::RESET_LATCH;
    }
    if (!_portalFired && heldMs >= BTN_OPEN_PORTAL_MS) {
      _portalFired = true;
      return BootButtonAction::OPEN_WIFI_PORTAL;
    }
  } else {
    _btnPressMs  = 0;
    _resetFired  = false;
    _portalFired = false;
  }
  return BootButtonAction::NONE;
}
