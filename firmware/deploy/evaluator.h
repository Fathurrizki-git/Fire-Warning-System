#pragma once
#include "config.h"

class AlarmEvaluator {
public:
  void begin();
  const EvalResult &evaluate(const SensorSample &s, uint32_t nowMs);
  void applyServerSync(const CloudSyncResponse &sync);
  void resetLocalLatch();

  const SensorThresholds &thresholds() const { return _thr; }
  const EvalResult &result() const { return _res; }

private:
  void loadThresholdsFromNvs();
  void saveThresholdsToNvsIfChanged(const SensorThresholds &next);

  SensorThresholds _thr;
  EvalResult       _res;
  SystemStatus     _pendingStatus = SystemStatus::NORMAL;
  uint32_t         _pendingSince  = 0;
};
