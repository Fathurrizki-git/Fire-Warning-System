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

void RelayController::updateIndicators(SystemStatus st, uint32_t nowMs) {
  uint32_t period = 1200;
  if (st == SystemStatus::KEBAKARAN)    period = 150;
  else if (st == SystemStatus::WASPADA) period = 400;
  else if (st == SystemStatus::FAULT)   period = 700;

  if (nowMs - _lastLedMs >= period) {
    _lastLedMs = nowMs;
    _ledState  = !_ledState;
    digitalWrite(PIN_STATUS_LED, _ledState ? HIGH : LOW);
  }
}

bool RelayController::checkLocalResetButton(uint32_t nowMs) {
  if (digitalRead(PIN_RESET_BTN) == LOW) {
    if (_btnPressMs == 0) _btnPressMs = nowMs;
    if (!_btnHandled && (nowMs - _btnPressMs >= 2000)) {
      _btnHandled = true;
      return true;
    }
  } else {
    _btnPressMs = 0;
    _btnHandled = false;
  }
  return false;
}
