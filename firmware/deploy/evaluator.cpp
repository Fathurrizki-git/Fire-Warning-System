#include "evaluator.h"
#include <Preferences.h>
#include <math.h>

void AlarmEvaluator::begin() {
  loadThresholdsFromNvs();
}

void AlarmEvaluator::loadThresholdsFromNvs() {
  Preferences prefs;
  if (!prefs.begin("efw_cfg", true)) return;
  _thr.flameIdleV       = prefs.getFloat("f_idle", 3.40f);
  _thr.flameAlertPct    = prefs.getFloat("f_pct",  45.0f);
  _thr.mq2BaselineV     = prefs.getFloat("s_base", 0.65f);
  _thr.smokeAlertPct    = prefs.getFloat("s_pct",  30.0f);
  _thr.tempBaselineC    = prefs.getFloat("t_base", 42.0f);
  _thr.tempMaxC         = prefs.getFloat("t_max",  60.0f);
  _thr.tempRorLimitCMin = prefs.getFloat("t_ror",  6.0f);
  _thr.humidityMinPct   = prefs.getFloat("h_min",  25.0f);
  _thr.humidityMaxPct   = prefs.getFloat("h_max",  85.0f);
  prefs.end();
}

void AlarmEvaluator::saveThresholdsToNvsIfChanged(const SensorThresholds &next) {
  const bool diff =
      fabsf(_thr.flameIdleV       - next.flameIdleV)       > 0.005f ||
      fabsf(_thr.flameAlertPct    - next.flameAlertPct)    > 0.05f  ||
      fabsf(_thr.mq2BaselineV     - next.mq2BaselineV)     > 0.005f ||
      fabsf(_thr.smokeAlertPct    - next.smokeAlertPct)    > 0.05f  ||
      fabsf(_thr.tempBaselineC    - next.tempBaselineC)    > 0.05f  ||
      fabsf(_thr.tempMaxC         - next.tempMaxC)         > 0.05f  ||
      fabsf(_thr.tempRorLimitCMin - next.tempRorLimitCMin) > 0.05f  ||
      fabsf(_thr.humidityMinPct   - next.humidityMinPct)   > 0.05f  ||
      fabsf(_thr.humidityMaxPct   - next.humidityMaxPct)   > 0.05f;

  _thr = next;
  if (!diff) return;

  Preferences prefs;
  if (!prefs.begin("efw_cfg", false)) return;
  prefs.putFloat("f_idle", _thr.flameIdleV);
  prefs.putFloat("f_pct",  _thr.flameAlertPct);
  prefs.putFloat("s_base", _thr.mq2BaselineV);
  prefs.putFloat("s_pct",  _thr.smokeAlertPct);
  prefs.putFloat("t_base", _thr.tempBaselineC);
  prefs.putFloat("t_max",  _thr.tempMaxC);
  prefs.putFloat("t_ror",  _thr.tempRorLimitCMin);
  prefs.putFloat("h_min",  _thr.humidityMinPct);
  prefs.putFloat("h_max",  _thr.humidityMaxPct);
  prefs.end();
  Serial.println("[NVS] Ambang batas baru dari Supabase disimpan ke memori Flash.");
}

const EvalResult &AlarmEvaluator::evaluate(const SensorSample &s, uint32_t nowMs) {
  const SystemStatus prevConfirmed = _res.confirmed;

  _res.flamePct = (_thr.flameIdleV > 0.1f)
      ? constrain(((_thr.flameIdleV - s.flameVolt) / _thr.flameIdleV) * 100.0f, 0.0f, 100.0f)
      : 0.0f;
  _res.smokePct = constrain((s.smokeVolt / 5.0f) * 100.0f, 0.0f, 100.0f);

  // 1. Sensor Flame (SEN-0004)
  if (!s.adsOk || s.flameVolt <= 0.02f || s.flameVolt >= 4.98f) _res.flameSt = SystemStatus::FAULT;
  else if (_res.flamePct >= _thr.flameAlertPct)                 _res.flameSt = SystemStatus::KEBAKARAN;
  else if (_res.flamePct >= _thr.flameAlertPct * 0.7f)          _res.flameSt = SystemStatus::WASPADA;
  else                                                          _res.flameSt = SystemStatus::NORMAL;

  // 2. Sensor Smoke (MQ-2)
  if (!s.adsOk || s.smokeVolt <= 0.02f || s.smokeVolt >= 4.98f) _res.smokeSt = SystemStatus::FAULT;
  else if (s.mq2WarmingUp)                                      _res.smokeSt = SystemStatus::NORMAL;
  else if (_res.smokePct >= _thr.smokeAlertPct * 1.35f)         _res.smokeSt = SystemStatus::KEBAKARAN;
  else if (_res.smokePct >= _thr.smokeAlertPct)                 _res.smokeSt = SystemStatus::WASPADA;
  else                                                          _res.smokeSt = SystemStatus::NORMAL;

  // 3. Sensor Suhu (AHT20 + Rate-of-Rise)
  if (!s.ahtOk || isnan(s.temperatureC) || s.temperatureC <= -10.0f || s.temperatureC >= 85.0f) {
    _res.tempSt = SystemStatus::FAULT;
  } else if (s.temperatureC >= _thr.tempMaxC || s.tempRorCMin >= _thr.tempRorLimitCMin * 1.25f) {
    _res.tempSt = SystemStatus::KEBAKARAN;
  } else if (s.temperatureC >= (_thr.tempMaxC - 5.0f) || s.tempRorCMin >= _thr.tempRorLimitCMin) {
    _res.tempSt = SystemStatus::WASPADA;
  } else {
    _res.tempSt = SystemStatus::NORMAL;
  }

  // 4. Sensor Kelembapan (AHT20)
  if (!s.ahtOk || isnan(s.humidityRh) || s.humidityRh <= 1.0f || s.humidityRh >= 99.5f) {
    _res.humSt = SystemStatus::FAULT;
  } else if (s.humidityRh < (_thr.humidityMinPct - 8.0f) || s.humidityRh > (_thr.humidityMaxPct + 8.0f)) {
    _res.humSt = SystemStatus::KEBAKARAN;
  } else if (s.humidityRh < _thr.humidityMinPct || s.humidityRh > _thr.humidityMaxPct) {
    _res.humSt = SystemStatus::WASPADA;
  } else {
    _res.humSt = SystemStatus::NORMAL;
  }

  // 5. Kombinasi Multi-Sensor (selaras dengan RPC `ingest_fire_reading`)
  if (_res.flameSt == SystemStatus::FAULT || _res.smokeSt == SystemStatus::FAULT ||
      _res.tempSt  == SystemStatus::FAULT || _res.humSt   == SystemStatus::FAULT) {
    _res.rawStatus = SystemStatus::FAULT;
  } else {
    uint8_t trigCount = 0;
    if (_res.flameSt != SystemStatus::NORMAL) trigCount++;
    if (_res.smokeSt != SystemStatus::NORMAL) trigCount++;
    if (_res.tempSt  != SystemStatus::NORMAL) trigCount++;

    if (trigCount >= 2 || _res.flamePct >= (_thr.flameAlertPct + 25.0f)) {
      _res.rawStatus = SystemStatus::KEBAKARAN;
    } else if (trigCount == 1 || _res.humSt != SystemStatus::NORMAL) {
      _res.rawStatus = SystemStatus::WASPADA;
    } else {
      _res.rawStatus = SystemStatus::NORMAL;
    }
  }

  // 6. Filter Persistensi >= 2 Detik & Penguncian Alarm (Latch)
  if (_res.rawStatus != _pendingStatus) {
    _pendingStatus = _res.rawStatus;
    _pendingSince  = nowMs;
  }

  if (_pendingStatus == SystemStatus::NORMAL) {
    _res.confirmed = _res.isLatched ? SystemStatus::KEBAKARAN : SystemStatus::NORMAL;
  } else if (nowMs - _pendingSince >= ALARM_CONFIRM_MS) {
    _res.confirmed = _pendingStatus;
    if (_res.confirmed == SystemStatus::KEBAKARAN) {
      _res.isLatched = true;
    }
  }

  if (_res.isLatched && _res.confirmed != SystemStatus::FAULT) {
    _res.confirmed = SystemStatus::KEBAKARAN;
  }

  _res.statusChanged = (_res.confirmed != prevConfirmed);
  return _res;
}

void AlarmEvaluator::applyServerSync(const CloudSyncResponse &sync) {
  if (!sync.ok) return;
  if (sync.hasThresholds) {
    saveThresholdsToNvsIfChanged(sync.thresholds);
  }

  // Sinkronkan status latch dari server (mis. setelah teknisi menekan Acknowledge di aplikasi)
  if (sync.serverLatched) {
    _res.isLatched = true;
    if (_res.confirmed != SystemStatus::FAULT) {
      _res.confirmed = SystemStatus::KEBAKARAN;
    }
  } else if (_res.isLatched && _res.rawStatus != SystemStatus::KEBAKARAN) {
    _res.isLatched = false;
    _res.confirmed = _res.rawStatus;
    Serial.println("[SYNC] Alarm di-acknowledge dari aplikasi -> Latch dibuka.");
  }
}

void AlarmEvaluator::resetLocalLatch() {
  if (_res.rawStatus != SystemStatus::KEBAKARAN) {
    _res.isLatched = false;
    _res.confirmed = _res.rawStatus;
  }
}
