#include "evaluator.h"
#include <math.h>

const EvalResult &AlarmEvaluator::evaluate(const SensorSample &s, const SensorThresholds &t, uint32_t nowMs) {
  const SystemStatus prevConfirmed = _res.confirmed;

  _res.flamePct = (t.flameIdleV > 0.1f)
      ? constrain(((t.flameIdleV - s.flameVolt) / t.flameIdleV) * 100.0f, 0.0f, 100.0f)
      : 0.0f;
  _res.smokePct = constrain((s.smokeVolt / 5.0f) * 100.0f, 0.0f, 100.0f);

  // 1. Evaluasi Sensor Flame (SEN-0004)
  if (!s.adsOk || s.flameVolt <= 0.02f || s.flameVolt >= 4.98f) _res.flameSt = SystemStatus::FAULT;
  else if (_res.flamePct >= t.flameAlertPct)                    _res.flameSt = SystemStatus::KEBAKARAN;
  else if (_res.flamePct >= t.flameAlertPct * 0.7f)             _res.flameSt = SystemStatus::WASPADA;
  else                                                          _res.flameSt = SystemStatus::NORMAL;

  // 2. Evaluasi Sensor Smoke (MQ-2)
  if (!s.adsOk || s.smokeVolt <= 0.02f || s.smokeVolt >= 4.98f) _res.smokeSt = SystemStatus::FAULT;
  else if (s.mq2WarmingUp)                                      _res.smokeSt = SystemStatus::NORMAL;
  else if (_res.smokePct >= t.smokeAlertPct * 1.35f)            _res.smokeSt = SystemStatus::KEBAKARAN;
  else if (_res.smokePct >= t.smokeAlertPct)                    _res.smokeSt = SystemStatus::WASPADA;
  else                                                          _res.smokeSt = SystemStatus::NORMAL;

  // 3. Evaluasi Sensor Suhu (AHT20 + Rate-of-Rise)
  if (!s.ahtOk || isnan(s.temperatureC) || s.temperatureC <= -10.0f || s.temperatureC >= 85.0f) {
    _res.tempSt = SystemStatus::FAULT;
  } else if (s.temperatureC >= t.tempMaxC || s.tempRorCMin >= t.tempRorLimitCMin * 1.25f) {
    _res.tempSt = SystemStatus::KEBAKARAN;
  } else if (s.temperatureC >= (t.tempMaxC - 5.0f) || s.tempRorCMin >= t.tempRorLimitCMin) {
    _res.tempSt = SystemStatus::WASPADA;
  } else {
    _res.tempSt = SystemStatus::NORMAL;
  }

  // 4. Evaluasi Sensor Kelembapan (AHT20)
  if (!s.ahtOk || isnan(s.humidityRh) || s.humidityRh <= 1.0f || s.humidityRh >= 99.5f) {
    _res.humSt = SystemStatus::FAULT;
  } else if (s.humidityRh < (t.humidityMinPct - 8.0f) || s.humidityRh > (t.humidityMaxPct + 8.0f)) {
    _res.humSt = SystemStatus::KEBAKARAN;
  } else if (s.humidityRh < t.humidityMinPct || s.humidityRh > t.humidityMaxPct) {
    _res.humSt = SystemStatus::WASPADA;
  } else {
    _res.humSt = SystemStatus::NORMAL;
  }

  // 5. Kombinasi Multi-Sensor (selaras 100% dengan RPC `ingest_fire_reading`)
  if (_res.flameSt == SystemStatus::FAULT || _res.smokeSt == SystemStatus::FAULT ||
      _res.tempSt == SystemStatus::FAULT  || _res.humSt == SystemStatus::FAULT) {
    _res.rawStatus = SystemStatus::FAULT;
  } else {
    uint8_t trigCount = 0;
    if (_res.flameSt != SystemStatus::NORMAL) trigCount++;
    if (_res.smokeSt != SystemStatus::NORMAL) trigCount++;
    if (_res.tempSt  != SystemStatus::NORMAL) trigCount++;

    if (trigCount >= 2 || _res.flamePct >= (t.flameAlertPct + 25.0f)) {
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

void AlarmEvaluator::setLatched(bool latched) {
  _res.isLatched = latched;
  if (!latched && _res.rawStatus != SystemStatus::KEBAKARAN) {
    _res.confirmed = _res.rawStatus;
  }
}
