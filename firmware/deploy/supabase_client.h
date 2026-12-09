#pragma once
#include "config.h"

class SupabaseClient {
public:
  bool isCloudHealthy() const { return _cloudHealthy; }
  void markOffline() { _cloudHealthy = false; }

  CloudSyncResponse sendReading(const SensorSample &s);

private:
  static SystemStatus parseStatus(const char *raw);
  bool _cloudHealthy = false;
};
