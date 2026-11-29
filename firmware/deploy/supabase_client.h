#pragma once
#include "config.h"

class SupabaseClient {
public:
  void begin();
  void maintainWifi(uint32_t nowMs);
  bool isWifiConnected() const;
  bool isCloudHealthy() const { return _cloudHealthy; }

  CloudSyncResponse sendReading(const SensorSample &s);

private:
  static SystemStatus parseStatus(const char *raw);

  uint32_t _lastWifiTryMs = 0;
  bool     _cloudHealthy  = false;
  bool     _wasConnected  = false;
};
