#pragma once
#include "config.h"

class AlarmEvaluator {
public:
  const EvalResult &evaluate(const SensorSample &s, const SensorThresholds &t, uint32_t nowMs);
  void setLatched(bool latched);
  bool isLatched() const { return _res.isLatched; }
  const EvalResult &result() const { return _res; }

private:
  EvalResult   _res;
  SystemStatus _pendingStatus = SystemStatus::NORMAL;
  uint32_t     _pendingSince  = 0;
};
