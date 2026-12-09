import '../core/formatters.dart';
import '../core/system_status.dart';

/// Konfigurasi ambang batas keempat sensor yang bisa diatur di halaman Setting.
class SensorThresholds {
  final double flameIdleVolt;
  final double flameAlertPercent;
  final double smokeBaselineVolt;
  final double smokeAlertPercent;
  final double tempBaselineC;
  final double tempAlertC;
  final double tempRateOfRiseLimit;
  final double humidityMinPercent;
  final double humidityMaxPercent;

  const SensorThresholds({
    this.flameIdleVolt = 3.40,
    this.flameAlertPercent = 45.0,
    this.smokeBaselineVolt = 0.65,
    this.smokeAlertPercent = 30.0,
    this.tempBaselineC = 42.0,
    this.tempAlertC = 60.0,
    this.tempRateOfRiseLimit = 6.0,
    this.humidityMinPercent = 25.0,
    this.humidityMaxPercent = 85.0,
  });

  double get flameTriggerVolt =>
      (flameIdleVolt * (1.0 - (flameAlertPercent / 100.0))).clamp(0.1, 4.9);

  double get smokeTriggerVolt =>
      ((smokeAlertPercent / 100.0) * 5.0).clamp(0.2, 4.9);

  double flameVoltToPercent(double aoVolt) {
    if (flameIdleVolt <= 0.1) return 0.0;
    final ratio = (flameIdleVolt - aoVolt) / flameIdleVolt;
    return (ratio * 100.0).clamp(0.0, 100.0);
  }

  double smokeVoltToPercent(double aoVolt) {
    return ((aoVolt / 5.0) * 100.0).clamp(0.0, 100.0);
  }

  SensorThresholds copyWith({
    double? flameIdleVolt,
    double? flameAlertPercent,
    double? smokeBaselineVolt,
    double? smokeAlertPercent,
    double? tempBaselineC,
    double? tempAlertC,
    double? tempRateOfRiseLimit,
    double? humidityMinPercent,
    double? humidityMaxPercent,
  }) {
    return SensorThresholds(
      flameIdleVolt: flameIdleVolt ?? this.flameIdleVolt,
      flameAlertPercent: flameAlertPercent ?? this.flameAlertPercent,
      smokeBaselineVolt: smokeBaselineVolt ?? this.smokeBaselineVolt,
      smokeAlertPercent: smokeAlertPercent ?? this.smokeAlertPercent,
      tempBaselineC: tempBaselineC ?? this.tempBaselineC,
      tempAlertC: tempAlertC ?? this.tempAlertC,
      tempRateOfRiseLimit: tempRateOfRiseLimit ?? this.tempRateOfRiseLimit,
      humidityMinPercent: humidityMinPercent ?? this.humidityMinPercent,
      humidityMaxPercent: humidityMaxPercent ?? this.humidityMaxPercent,
    );
  }

  factory SensorThresholds.fromJson(Map<String, dynamic> json) {
    return SensorThresholds(
      flameIdleVolt: (json['flame_idle_v'] as num?)?.toDouble() ?? 3.40,
      flameAlertPercent: (json['flame_alert_pct'] as num?)?.toDouble() ?? 45.0,
      smokeBaselineVolt: (json['mq2_baseline_v'] as num?)?.toDouble() ?? 0.65,
      smokeAlertPercent: (json['smoke_alert_pct'] as num?)?.toDouble() ?? 30.0,
      tempBaselineC: (json['temp_baseline_c'] as num?)?.toDouble() ?? 42.0,
      tempAlertC: (json['temp_max_threshold_c'] as num?)?.toDouble() ?? 60.0,
      tempRateOfRiseLimit:
          (json['temp_ror_limit_c_per_min'] as num?)?.toDouble() ?? 6.0,
      humidityMinPercent:
          (json['humidity_min_pct'] as num?)?.toDouble() ?? 25.0,
      humidityMaxPercent:
          (json['humidity_max_pct'] as num?)?.toDouble() ?? 85.0,
    );
  }
}

class FireDevice {
  final String id;
  final String deviceCode;
  final String name;
  final String location;
  final SystemStatus status;
  final bool isLatched;
  final bool isRelayOn;
  final bool isRelayForced;
  final DateTime? lastSeenAt;
  final SensorThresholds thresholds;

  const FireDevice({
    required this.id,
    required this.deviceCode,
    required this.name,
    required this.location,
    required this.status,
    this.isLatched = false,
    this.isRelayOn = false,
    this.isRelayForced = false,
    this.lastSeenAt,
    this.thresholds = const SensorThresholds(),
  });

  FireDevice copyWith({
    String? name,
    String? location,
    SystemStatus? status,
    bool? isLatched,
    bool? isRelayOn,
    bool? isRelayForced,
    DateTime? lastSeenAt,
    SensorThresholds? thresholds,
  }) {
    return FireDevice(
      id: id,
      deviceCode: deviceCode,
      name: name ?? this.name,
      location: location ?? this.location,
      status: status ?? this.status,
      isLatched: isLatched ?? this.isLatched,
      isRelayOn: isRelayOn ?? this.isRelayOn,
      isRelayForced: isRelayForced ?? this.isRelayForced,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      thresholds: thresholds ?? this.thresholds,
    );
  }

  factory FireDevice.fromJson(Map<String, dynamic> json) {
    return FireDevice(
      id: json['id'].toString(),
      deviceCode: (json['device_code'] ?? 'ESP32-32U-01').toString(),
      name: (json['name'] ?? 'Panel Trafo 1').toString(),
      location: (json['location'] ?? 'PT Krakatau Tirta Industri').toString(),
      status: SystemStatus.fromString(json['current_status']?.toString()),
      isLatched: json['is_latched'] == true,
      isRelayOn: json['is_relay_on'] == true,
      isRelayForced: json['is_relay_forced'] == true,
      lastSeenAt: AppFormatters.parseServerTimestamp(json['last_seen_at']),
      thresholds: SensorThresholds.fromJson(json),
    );
  }
}
