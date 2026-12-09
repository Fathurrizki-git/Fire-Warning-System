#pragma once
#include "config.h"
#include <WebServer.h>
#include <DNSServer.h>

class WiFiPortal {
public:
  void begin();
  void tick(uint32_t nowMs, const SensorSample &sample, const EvalResult &eval, bool relayOn);

  void startPortal(uint32_t nowMs);
  void stopPortal();

  bool isWifiConnected() const;
  bool isPortalActive() const { return _portalActive; }
  String activeSsid() const { return _ssid; }

private:
  void loadCredentials();
  void saveCredentials(const String &ssid, const String &pass);
  void clearCredentials();
  void beginStaConnect(uint32_t nowMs);
  void registerRoutes();

  WebServer _server{80};
  DNSServer _dns;

  String   _ssid;
  String   _pass;
  bool     _hasCreds         = false;
  bool     _wasConnected     = false;
  bool     _portalActive     = false;
  bool     _autoPortalOpened = false;
  bool     _connectRequested = false;
  bool     _scanRunning      = false;
  uint32_t _portalStartMs    = 0;
  uint32_t _disconnectedMs   = 0;
  uint32_t _lastRetryMs      = 0;
  uint32_t _connectedInApMs  = 0;

  // Snapshot ringan untuk tampilan status live di halaman web portal
  SensorSample _lastSample;
  EvalResult   _lastEval;
  bool         _lastRelayOn = false;
};
