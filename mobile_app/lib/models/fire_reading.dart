import '../core/formatters.dart';
import '../core/system_status.dart';
import 'fire_device.dart';

/// Jenis parameter sensor untuk pemilihan grafik di halaman Trendline.
enum SensorMetric {
  temperature,
  flame,
  smoke,
  humidity;

  String get titleUpper {
    switch (this) {
      case SensorMetric.temperature:
        return 'TEMPERATURE';
      case SensorMetric.flame:
        return 'FLAME';
      case SensorMetric.smoke:
        return 'SMOKE';
      case SensorMetric.humidity:
        return 'HUMIDITY';
    }
  }

  String get labelId {
    switch (this) {
      case SensorMetric.temperature:
        return 'Suhu (°C)';
      case SensorMetric.flame:
        return 'Flame (%)';
      case SensorMetric.smoke:
        return 'Smoke (%)';
      case SensorMetric.humidity:
        return 'Humidity (%)';
    }
  }

  String get unit {
    switch (this) {
      case SensorMetric.temperature:
        return '°C';
      case SensorMetric.flame:
      case SensorMetric.smoke:
      case SensorMetric.humidity:
        return '%';
    }
  }
}

/// Data pembacaan berkala (tiap 5 detik) dari ESP32 -> tabel `fire_readings`.
class FireReading {
  final String id;
  final String deviceId;
  final double flameVoltage; // ADS1115 A0 (Volt)
  final double smokeVoltage; // ADS1115 A1 (Volt)
  final double temperature; // AHT20 (°C)
  final double tempRateOfRise; // Laju kenaikan suhu (°C/menit)
  final double humidity; // AHT20 (%RH)
  final SystemStatus status;
  final DateTime recordedAt;

  const FireReading({
    required this.id,
    required this.deviceId,
    required this.flameVoltage,
    required this.smokeVoltage,
    required this.temperature,
    required this.tempRateOfRise,
    required this.humidity,
    required this.status,
    required this.recordedAt,
  });

  double flamePercent(SensorThresholds t) => t.flameVoltToPercent(flameVoltage);

  double smokePercent(SensorThresholds t) => t.smokeVoltToPercent(smokeVoltage);

  double valueForMetric(SensorMetric metric, SensorThresholds t) {
    switch (metric) {
      case SensorMetric.temperature:
        return temperature;
      case SensorMetric.flame:
        return flamePercent(t);
      case SensorMetric.smoke:
        return smokePercent(t);
      case SensorMetric.humidity:
        return humidity;
    }
  }

  /// Evaluasi status individual sensor Flame untuk kartu indikator
  SystemStatus evaluateFlameStatus(
    SensorThresholds t,
    SystemStatus globalStatus,
  ) {
    if (globalStatus == SystemStatus.offline) return SystemStatus.offline;
    if (flameVoltage <= 0.02 || flameVoltage >= 4.98) return SystemStatus.fault;
    final pct = flamePercent(t);
    if (pct >= t.flameAlertPercent) return SystemStatus.kebakaran;
    if (pct >= t.flameAlertPercent * 0.7) return SystemStatus.waspada;
    return SystemStatus.normal;
  }

  /// Evaluasi status individual sensor Smoke (MQ-2) untuk kartu indikator
  SystemStatus evaluateSmokeStatus(
    SensorThresholds t,
    SystemStatus globalStatus,
  ) {
    if (globalStatus == SystemStatus.offline) return SystemStatus.offline;
    if (smokeVoltage <= 0.02 || smokeVoltage >= 4.98) return SystemStatus.fault;
    final pct = smokePercent(t);
    if (pct >= t.smokeAlertPercent * 1.35) return SystemStatus.kebakaran;
    if (pct >= t.smokeAlertPercent) return SystemStatus.waspada;
    return SystemStatus.normal;
  }

  /// Evaluasi status individual sensor Suhu (AHT20) untuk kartu indikator
  SystemStatus evaluateTempStatus(
    SensorThresholds t,
    SystemStatus globalStatus,
  ) {
    if (globalStatus == SystemStatus.offline) return SystemStatus.offline;
    if (temperature <= -10.0 || temperature >= 85.0) return SystemStatus.fault;
    if (temperature >= t.tempAlertC ||
        tempRateOfRise >= t.tempRateOfRiseLimit * 1.25) {
      return SystemStatus.kebakaran;
    }
    if (temperature >= t.tempAlertC - 5.0 ||
        tempRateOfRise >= t.tempRateOfRiseLimit) {
      return SystemStatus.waspada;
    }
    return SystemStatus.normal;
  }

  /// Evaluasi status individual sensor Kelembapan (AHT20) untuk kotak indikator Humidity
  SystemStatus evaluateHumidityStatus(
    SensorThresholds t,
    SystemStatus globalStatus,
  ) {
    if (globalStatus == SystemStatus.offline) return SystemStatus.offline;
    if (humidity <= 1.0 || humidity >= 99.5) return SystemStatus.fault;
    if (humidity < (t.humidityMinPercent - 8.0) ||
        humidity > (t.humidityMaxPercent + 8.0)) {
      return SystemStatus.kebakaran;
    }
    if (humidity < t.humidityMinPercent || humidity > t.humidityMaxPercent) {
      return SystemStatus.waspada;
    }
    return SystemStatus.normal;
  }

  factory FireReading.fromJson(Map<String, dynamic> json) {
    return FireReading(
      id: json['id'].toString(),
      deviceId: json['device_id'].toString(),
      flameVoltage: (json['flame_voltage'] as num?)?.toDouble() ?? 0.0,
      smokeVoltage: (json['smoke_voltage'] as num?)?.toDouble() ?? 0.0,
      temperature: (json['temperature_c'] as num?)?.toDouble() ?? 0.0,
      tempRateOfRise: (json['temp_ror_c_per_min'] as num?)?.toDouble() ?? 0.0,
      humidity: (json['humidity_rh'] as num?)?.toDouble() ?? 0.0,
      status: SystemStatus.fromString(json['status']?.toString()),
      recordedAt: AppFormatters.parseServerTimestamp(json['recorded_at']) ??
          DateTime.now(),
    );
  }
}
