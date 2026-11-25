import '../core/system_status.dart';

/// Data perubahan status & histori acknowledge -> tabel `fire_events`.
class FireEvent {
  final String id;
  final String deviceId;
  final SystemStatus? previousStatus;
  final SystemStatus newStatus;
  final String triggerReason;
  final double flameVoltage;
  final double smokeVoltage;
  final double temperature;
  final double humidity;
  final DateTime createdAt;
  final DateTime? acknowledgedAt;
  final String? acknowledgedBy;
  final String? ackNote;

  const FireEvent({
    required this.id,
    required this.deviceId,
    this.previousStatus,
    required this.newStatus,
    required this.triggerReason,
    required this.flameVoltage,
    required this.smokeVoltage,
    required this.temperature,
    required this.humidity,
    required this.createdAt,
    this.acknowledgedAt,
    this.acknowledgedBy,
    this.ackNote,
  });

  bool get isAcknowledged => acknowledgedAt != null;

  bool get needsAttention =>
      (newStatus == SystemStatus.kebakaran ||
          newStatus == SystemStatus.waspada ||
          newStatus == SystemStatus.fault) &&
      !isAcknowledged;

  FireEvent copyWith({
    DateTime? acknowledgedAt,
    String? acknowledgedBy,
    String? ackNote,
  }) {
    return FireEvent(
      id: id,
      deviceId: deviceId,
      previousStatus: previousStatus,
      newStatus: newStatus,
      triggerReason: triggerReason,
      flameVoltage: flameVoltage,
      smokeVoltage: smokeVoltage,
      temperature: temperature,
      humidity: humidity,
      createdAt: createdAt,
      acknowledgedAt: acknowledgedAt ?? this.acknowledgedAt,
      acknowledgedBy: acknowledgedBy ?? this.acknowledgedBy,
      ackNote: ackNote ?? this.ackNote,
    );
  }

  factory FireEvent.fromJson(Map<String, dynamic> json) {
    return FireEvent(
      id: json['id'].toString(),
      deviceId: json['device_id'].toString(),
      previousStatus: json['previous_status'] != null
          ? SystemStatus.fromString(json['previous_status'].toString())
          : null,
      newStatus: SystemStatus.fromString(json['new_status']?.toString()),
      triggerReason: (json['trigger_reason'] ?? '-').toString(),
      flameVoltage: (json['flame_voltage'] as num?)?.toDouble() ?? 0.0,
      smokeVoltage: (json['smoke_voltage'] as num?)?.toDouble() ?? 0.0,
      temperature: (json['temperature_c'] as num?)?.toDouble() ?? 0.0,
      humidity: (json['humidity_rh'] as num?)?.toDouble() ?? 0.0,
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.now(),
      acknowledgedAt: json['acknowledged_at'] != null
          ? DateTime.tryParse(json['acknowledged_at'].toString())
          : null,
      acknowledgedBy: json['acknowledged_by_name']?.toString(),
      ackNote: json['ack_note']?.toString(),
    );
  }
}
