import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_env.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';
import '../models/fire_event.dart';
import '../models/fire_reading.dart';

/// Rentang waktu grafik Trendline (menyisakan 1 Hour, 1 Day, 1 Month)
enum TrendRangePreset {
  oneHour('1 Hour'),
  oneDay('1 Day'),
  oneMonth('1 Month');

  final String label;
  const TrendRangePreset(this.label);
}

class FireSystemState {
  final List<FireDevice> devices;
  final String selectedDeviceId;

  final bool isLoading;
  final bool hasNoInternet;
  final bool isEmptyState;
  final bool isAutoTickRunning;

  final FireReading? latestReading;
  final List<FireReading> readingsHistory;
  final List<FireEvent> events;

  const FireSystemState({
    required this.devices,
    required this.selectedDeviceId,
    this.isLoading = false,
    this.hasNoInternet = false,
    this.isEmptyState = false,
    this.isAutoTickRunning = false,
    required this.latestReading,
    required this.readingsHistory,
    required this.events,
  });

  bool get isUsingDummyMode => !AppEnv.isSupabaseConfigured;

  FireDevice get activeDevice {
    for (final d in devices) {
      if (d.id == selectedDeviceId) return d;
    }
    return devices.first;
  }

  bool get hasUnacknowledgedFireAlarm {
    for (final evt in events) {
      if (evt.deviceId == selectedDeviceId &&
          evt.newStatus == SystemStatus.kebakaran &&
          !evt.isAcknowledged) {
        return true;
      }
    }
    return false;
  }

  int get unacknowledgedCount {
    return events
        .where((e) => e.deviceId == selectedDeviceId && e.needsAttention)
        .length;
  }

  FireEvent? get activeUnacknowledgedEvent {
    for (final evt in events) {
      if (evt.deviceId == selectedDeviceId && evt.needsAttention) {
        return evt;
      }
    }
    return null;
  }

  FireSystemState copyWith({
    List<FireDevice>? devices,
    String? selectedDeviceId,
    bool? isLoading,
    bool? hasNoInternet,
    bool? isEmptyState,
    bool? isAutoTickRunning,
    FireReading? latestReading,
    bool clearLatestReading = false,
    List<FireReading>? readingsHistory,
    List<FireEvent>? events,
  }) {
    return FireSystemState(
      devices: devices ?? this.devices,
      selectedDeviceId: selectedDeviceId ?? this.selectedDeviceId,
      isLoading: isLoading ?? this.isLoading,
      hasNoInternet: hasNoInternet ?? this.hasNoInternet,
      isEmptyState: isEmptyState ?? this.isEmptyState,
      isAutoTickRunning: isAutoTickRunning ?? this.isAutoTickRunning,
      latestReading: clearLatestReading
          ? null
          : (latestReading ?? this.latestReading),
      readingsHistory: readingsHistory ?? this.readingsHistory,
      events: events ?? this.events,
    );
  }
}

class FireSystemNotifier extends Notifier<FireSystemState> {
  Timer? _tickTimer;
  RealtimeChannel? _realtimeChannel;
  final Random _rng = Random(42);
  int _idCounter = 200;

  @override
  FireSystemState build() {
    ref.onDispose(() {
      _tickTimer?.cancel();
      if (_realtimeChannel != null) {
        Supabase.instance.client.removeChannel(_realtimeChannel!);
      }
    });

    if (AppEnv.isSupabaseConfigured) {
      Future<void>.microtask(_initializeSupabaseLive);
      return FireSystemState(
        devices: const [
          FireDevice(
            id: 'loading-device',
            deviceCode: 'ESP32-32U-01',
            name: 'Panel Trafo 1',
            location: 'PT Krakatau Tirta Industri',
            status: SystemStatus.offline,
          ),
        ],
        selectedDeviceId: 'loading-device',
        isLoading: true,
        latestReading: null,
        readingsHistory: const [],
        events: const [],
      );
    }

    return _createInitialDummyState();
  }

  Future<void> _initializeSupabaseLive() async {
    try {
      final supabase = Supabase.instance.client;

      // 1. Ambil perangkat & ambang batas sensor dari Supabase
      final devRows = await supabase
          .from('fire_devices')
          .select()
          .order('created_at', ascending: true);
      final thrRows = await supabase.from('device_thresholds').select();

      final thrByDevice = <String, SensorThresholds>{};
      for (final row in thrRows) {
        final devId = row['device_id']?.toString();
        if (devId != null) {
          thrByDevice[devId] = SensorThresholds.fromJson(row);
        }
      }

      final loadedDevices = <FireDevice>[];
      for (final row in devRows) {
        final d = FireDevice.fromJson(row);
        final matchedThr = thrByDevice[d.id];
        loadedDevices.add(
          matchedThr != null ? d.copyWith(thresholds: matchedThr) : d,
        );
      }

      if (loadedDevices.isEmpty) {
        state = state.copyWith(isLoading: false, isEmptyState: true);
        return;
      }

      final activeId = loadedDevices.first.id;
      await _loadDeviceDataFromSupabase(
        deviceId: activeId,
        devicesList: loadedDevices,
      );

      _subscribeSupabaseRealtime();
    } catch (e) {
      debugPrint('Gagal memuat data awal Supabase: $e');
      state = state.copyWith(isLoading: false, hasNoInternet: true);
    }
  }

  Future<void> _loadDeviceDataFromSupabase({
    required String deviceId,
    List<FireDevice>? devicesList,
  }) async {
    final supabase = Supabase.instance.client;

    // Ambil pembacaan terbaru, riwayat grafik (30 hari + 24 jam + 1 jam), serta riwayat event
    final latestRows = await supabase
        .from('fire_readings')
        .select()
        .eq('device_id', deviceId)
        .order('recorded_at', ascending: false)
        .limit(1);

    final trend1m = await supabase.rpc(
      'get_trend_readings',
      params: {'p_device_id': deviceId, 'p_range': '1m'},
    );
    final trend1d = await supabase.rpc(
      'get_trend_readings',
      params: {'p_device_id': deviceId, 'p_range': '1d'},
    );
    final trend1h = await supabase.rpc(
      'get_trend_readings',
      params: {'p_device_id': deviceId, 'p_range': '1h'},
    );

    final mergedMap = <int, FireReading>{};
    for (final listResp in [trend1m, trend1d, trend1h]) {
      if (listResp is List) {
        for (final item in listResp) {
          if (item is Map<String, dynamic>) {
            final r = FireReading.fromJson(item);
            mergedMap[r.recordedAt.millisecondsSinceEpoch] = r;
          }
        }
      }
    }

    final mergedReadings = mergedMap.values.toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    FireReading? latestReading;
    if (latestRows.isNotEmpty) {
      latestReading = FireReading.fromJson(latestRows.first);
      if (mergedReadings.isEmpty ||
          mergedReadings.last.recordedAt.isBefore(latestReading.recordedAt)) {
        mergedReadings.add(latestReading);
      }
    }

    final eventRows = await supabase
        .from('fire_events')
        .select()
        .eq('device_id', deviceId)
        .order('created_at', ascending: false)
        .limit(50);

    final loadedEvents = eventRows
        .map<FireEvent>((row) => FireEvent.fromJson(row))
        .toList();

    state = state.copyWith(
      devices: devicesList ?? state.devices,
      selectedDeviceId: deviceId,
      isLoading: false,
      hasNoInternet: false,
      isEmptyState: latestReading == null && mergedReadings.isEmpty,
      latestReading: latestReading,
      clearLatestReading: latestReading == null,
      readingsHistory: mergedReadings,
      events: loadedEvents,
    );
  }

  void _subscribeSupabaseRealtime() {
    final supabase = Supabase.instance.client;
    _realtimeChannel?.unsubscribe();

    _realtimeChannel = supabase
        .channel('efw-live-sync')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'fire_devices',
          callback: (payload) {
            final row = payload.newRecord;
            if (row.isEmpty) return;
            final incoming = FireDevice.fromJson(row);
            final exists = state.devices.any((d) => d.id == incoming.id);
            final updatedDevices = exists
                ? state.devices.map((d) {
                    if (d.id == incoming.id) {
                      return incoming.copyWith(thresholds: d.thresholds);
                    }
                    return d;
                  }).toList()
                : [...state.devices, incoming];
            state = state.copyWith(
              devices: updatedDevices,
              hasNoInternet: false,
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'device_thresholds',
          callback: (payload) {
            final row = payload.newRecord;
            final devId = row['device_id']?.toString();
            if (devId == null) return;
            final newThr = SensorThresholds.fromJson(row);
            final updatedDevices = state.devices.map((d) {
              if (d.id == devId) return d.copyWith(thresholds: newThr);
              return d;
            }).toList();
            state = state.copyWith(devices: updatedDevices);
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'fire_readings',
          callback: (payload) {
            final row = payload.newRecord;
            if (row.isEmpty) return;
            final reading = FireReading.fromJson(row);
            if (reading.deviceId != state.selectedDeviceId) return;

            final updatedHistory = [...state.readingsHistory, reading];
            if (updatedHistory.length > 250) {
              updatedHistory.removeRange(0, updatedHistory.length - 250);
            }

            final updatedDevices = state.devices.map((d) {
              if (d.id == reading.deviceId) {
                return d.copyWith(
                  status: reading.status,
                  lastSeenAt: reading.recordedAt,
                );
              }
              return d;
            }).toList();

            state = state.copyWith(
              isEmptyState: false,
              hasNoInternet: false,
              devices: updatedDevices,
              latestReading: reading,
              readingsHistory: updatedHistory,
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'fire_events',
          callback: (payload) {
            final row = payload.newRecord;
            if (row.isEmpty) return;
            final evt = FireEvent.fromJson(row);
            if (evt.deviceId != state.selectedDeviceId) return;

            final existingIdx = state.events.indexWhere((e) => e.id == evt.id);
            final updatedEvents = [...state.events];
            if (existingIdx >= 0) {
              updatedEvents[existingIdx] = evt;
            } else {
              updatedEvents.insert(0, evt);
            }
            state = state.copyWith(events: updatedEvents);
          },
        )
        .subscribe();
  }

  FireSystemState _createInitialDummyState() {
    final now = DateTime.now();
    const deviceId = 'panel-trafo-1';

    final device = FireDevice(
      id: deviceId,
      deviceCode: 'ESP32-32U-01',
      name: 'Panel Trafo 1',
      location: 'PT Krakatau Tirta Industri',
      status: SystemStatus.normal,
      isLatched: false,
      lastSeenAt: now.subtract(const Duration(seconds: 2)),
    );

    final List<FireReading> readings = [];
    int seq = 0;

    for (int d = 30; d >= 2; d -= 2) {
      final tSample = now.subtract(Duration(days: d));
      final w = sin(d * 0.45) + cos(d * 0.2) * 0.5;
      readings.add(
        FireReading(
          id: 'rd-m-${seq++}',
          deviceId: deviceId,
          flameVoltage: (3.30 - (w.abs() * 0.08)).clamp(0.1, 4.9),
          smokeVoltage: (0.64 + (w.abs() * 0.12)).clamp(0.1, 4.9),
          temperature: 43.0 + (w * 4.2),
          tempRateOfRise: 0.3 + (w * 0.2),
          humidity: (63.0 - (w * 3.5)).clamp(20.0, 95.0),
          status: SystemStatus.normal,
          recordedAt: tSample,
        ),
      );
    }

    for (int h = 24; h >= 2; h -= 2) {
      final tSample = now.subtract(Duration(hours: h));
      final w = cos(h * 0.38) + sin(h * 0.65) * 0.45;
      readings.add(
        FireReading(
          id: 'rd-d-${seq++}',
          deviceId: deviceId,
          flameVoltage: (3.27 - (w.abs() * 0.06)).clamp(0.1, 4.9),
          smokeVoltage: (0.67 + (w.abs() * 0.09)).clamp(0.1, 4.9),
          temperature: 45.2 + (w * 3.4),
          tempRateOfRise: 0.4 + (w * 0.25),
          humidity: (61.5 - (w * 2.8)).clamp(20.0, 95.0),
          status: SystemStatus.normal,
          recordedAt: tSample,
        ),
      );
    }

    for (int m = 60; m >= 0; m -= 5) {
      final tSample = now.subtract(Duration(minutes: m));
      final w = sin(m * 0.18) + cos(m * 0.09) * 0.35;
      readings.add(
        FireReading(
          id: 'rd-h-${seq++}',
          deviceId: deviceId,
          flameVoltage: (3.26 - (w.abs() * 0.05)).clamp(0.1, 4.9),
          smokeVoltage: (0.68 + (w.abs() * 0.07)).clamp(0.1, 4.9),
          temperature: 46.8 + (w * 2.1),
          tempRateOfRise: 0.3 + (w * 0.2),
          humidity: (62.0 - (w * 2.0)).clamp(20.0, 95.0),
          status: SystemStatus.normal,
          recordedAt: tSample,
        ),
      );
    }

    final List<FireEvent> initialEvents = [
      FireEvent(
        id: 'evt-3',
        deviceId: deviceId,
        previousStatus: SystemStatus.waspada,
        newStatus: SystemStatus.normal,
        triggerReason:
            'Suhu & konsentrasi gas di Panel Trafo 1 kembali ke rentang normal.',
        flameVoltage: 3.26,
        smokeVoltage: 0.70,
        temperature: 46.2,
        humidity: 61.5,
        createdAt: now.subtract(const Duration(hours: 2, minutes: 10)),
      ),
      FireEvent(
        id: 'evt-2',
        deviceId: deviceId,
        previousStatus: SystemStatus.normal,
        newStatus: SystemStatus.waspada,
        triggerReason:
            'Suhu Panel Trafo 1 naik cepat (+6,4 °C/menit) saat beban puncak.',
        flameVoltage: 3.22,
        smokeVoltage: 0.94,
        temperature: 56.4,
        humidity: 51.0,
        createdAt: now.subtract(const Duration(hours: 2, minutes: 28)),
        acknowledgedAt: now.subtract(const Duration(hours: 2, minutes: 22)),
        acknowledgedBy: 'Rizki (Teknisi Shift)',
        ackNote:
            'Sudah dicek koneksi terminasi busbar Panel Trafo 1 dengan thermogun, kondisi terkendali.',
      ),
      FireEvent(
        id: 'evt-1',
        deviceId: deviceId,
        previousStatus: null,
        newStatus: SystemStatus.normal,
        triggerReason:
            'Inisialisasi perangkat selesai (UNKNOWN -> NORMAL) pasca pemanasan MQ-2.',
        flameVoltage: 3.30,
        smokeVoltage: 0.65,
        temperature: 42.1,
        humidity: 63.0,
        createdAt: now.subtract(const Duration(hours: 7)),
      ),
    ];

    return FireSystemState(
      devices: [device],
      selectedDeviceId: deviceId,
      latestReading: readings.last,
      readingsHistory: readings,
      events: initialEvents,
    );
  }

  void selectDevice(String deviceId) {
    if (deviceId == state.selectedDeviceId) return;
    if (AppEnv.isSupabaseConfigured) {
      state = state.copyWith(selectedDeviceId: deviceId, isLoading: true);
      _loadDeviceDataFromSupabase(deviceId: deviceId);
    } else {
      state = state.copyWith(selectedDeviceId: deviceId);
    }
  }

  Future<String?> updateThresholds(SensorThresholds newThresholds) async {
    if (state.hasNoInternet) {
      return 'HP sedang tidak terhubung ke jaringan internet.';
    }
    if (newThresholds.humidityMinPercent >= newThresholds.humidityMaxPercent) {
      return 'Batas minimum kelembapan harus lebih kecil dari batas maksimum.';
    }

    if (AppEnv.isSupabaseConfigured) {
      try {
        await Supabase.instance.client.rpc(
          'update_device_thresholds',
          params: {
            'p_device_id': state.selectedDeviceId,
            'p_flame_idle_v': newThresholds.flameIdleVolt,
            'p_flame_alert_pct': newThresholds.flameAlertPercent,
            'p_mq2_baseline_v': newThresholds.smokeBaselineVolt,
            'p_smoke_alert_pct': newThresholds.smokeAlertPercent,
            'p_temp_baseline_c': newThresholds.tempBaselineC,
            'p_temp_max_threshold_c': newThresholds.tempAlertC,
            'p_temp_ror_limit_c_per_min': newThresholds.tempRateOfRiseLimit,
            'p_humidity_min_pct': newThresholds.humidityMinPercent,
            'p_humidity_max_pct': newThresholds.humidityMaxPercent,
          },
        );
      } catch (e) {
        return 'Gagal menyimpan konfigurasi ke Supabase: $e';
      }
    }

    final updatedDevices = state.devices.map((d) {
      if (d.id == state.selectedDeviceId) {
        return d.copyWith(thresholds: newThresholds);
      }
      return d;
    }).toList();

    final currentDevice = updatedDevices.firstWhere(
      (d) => d.id == state.selectedDeviceId,
    );
    final reading = state.latestReading;
    SystemStatus updatedStatus = currentDevice.status;

    if (!AppEnv.isSupabaseConfigured &&
        reading != null &&
        currentDevice.status != SystemStatus.offline) {
      updatedStatus = _computeOverallStatus(
        reading,
        newThresholds,
        isLatched: currentDevice.isLatched,
      );
    }

    final finalDevices = updatedDevices.map((d) {
      if (d.id == state.selectedDeviceId) {
        return d.copyWith(
          status: updatedStatus,
          isRelayOn: AppEnv.isSupabaseConfigured
              ? d.isRelayOn
              : (updatedStatus == SystemStatus.kebakaran),
        );
      }
      return d;
    }).toList();

    state = state.copyWith(devices: finalDevices);
    return null;
  }

  Future<String?> resetThresholdsToDefault() {
    return updateThresholds(const SensorThresholds());
  }

  SystemStatus _computeOverallStatus(
    FireReading r,
    SensorThresholds t, {
    required bool isLatched,
  }) {
    final fSt = r.evaluateFlameStatus(t, SystemStatus.normal);
    final sSt = r.evaluateSmokeStatus(t, SystemStatus.normal);
    final tSt = r.evaluateTempStatus(t, SystemStatus.normal);

    if (fSt == SystemStatus.fault ||
        sSt == SystemStatus.fault ||
        tSt == SystemStatus.fault) {
      return SystemStatus.fault;
    }

    int triggeredCount = 0;
    if (fSt != SystemStatus.normal) triggeredCount++;
    if (sSt != SystemStatus.normal) triggeredCount++;
    if (tSt != SystemStatus.normal) triggeredCount++;

    if (triggeredCount >= 2 ||
        r.flamePercent(t) >= (t.flameAlertPercent + 25.0) ||
        isLatched) {
      return SystemStatus.kebakaran;
    }
    if (triggeredCount == 1) {
      return SystemStatus.waspada;
    }
    return SystemStatus.normal;
  }

  Future<String?> acknowledgeEvent({
    required String eventId,
    required String inspectorName,
    required String note,
  }) async {
    if (state.hasNoInternet) {
      return 'Gagal mengirim Acknowledge: HP tidak terhubung ke internet.';
    }

    final cleanName = inspectorName.trim();
    final cleanNote = note.trim();
    if (cleanName.isEmpty) {
      return 'Nama pemeriksa wajib diisi.';
    }
    if (cleanNote.isEmpty) {
      return 'Catatan pemeriksaan wajib diisi.';
    }

    if (AppEnv.isSupabaseConfigured) {
      try {
        await Supabase.instance.client.rpc(
          'acknowledge_fire_event',
          params: {
            'p_event_id': eventId,
            'p_inspector_name': cleanName,
            'p_ack_note': cleanNote,
          },
        );
      } catch (e) {
        return 'Gagal mengirim Acknowledge ke server: $e';
      }
    }

    final now = DateTime.now();
    final updatedEvents = state.events.map((evt) {
      if (evt.id == eventId) {
        return evt.copyWith(
          acknowledgedAt: now,
          acknowledgedBy: cleanName,
          ackNote: cleanNote,
        );
      }
      return evt;
    }).toList();

    final updatedDevices = state.devices.map((d) {
      if (d.id == state.selectedDeviceId) {
        return d.copyWith(isLatched: false, isRelayOn: false);
      }
      return d;
    }).toList();

    state = state.copyWith(
      events: updatedEvents,
      devices: updatedDevices,
    );
    return null;
  }

  void simulateStatus(SystemStatus nextStatus) {
    final now = DateTime.now();
    final currentDevice = state.activeDevice;
    final prevStatus = currentDevice.status;
    final t = currentDevice.thresholds;
    _idCounter++;

    late final FireReading newReading;
    late final String reason;
    bool latched = false;
    DateTime lastSeen = now;

    switch (nextStatus) {
      case SystemStatus.normal:
        newReading = FireReading(
          id: 'rd-$_idCounter',
          deviceId: currentDevice.id,
          flameVoltage: 3.26,
          smokeVoltage: 0.68,
          temperature: 48.2,
          tempRateOfRise: 0.3,
          humidity: 62.0,
          status: SystemStatus.normal,
          recordedAt: now,
        );
        reason = 'Seluruh parameter sensor kembali ke rentang normal.';
        break;

      case SystemStatus.waspada:
        final warnSmokeVolt = (t.smokeTriggerVolt + 0.25).clamp(0.5, 4.7);
        newReading = FireReading(
          id: 'rd-$_idCounter',
          deviceId: currentDevice.id,
          flameVoltage: 3.15,
          smokeVoltage: warnSmokeVolt,
          temperature: t.tempAlertC - 3.5,
          tempRateOfRise: t.tempRateOfRiseLimit + 0.4,
          humidity: 52.0,
          status: SystemStatus.waspada,
          recordedAt: now,
        );
        reason =
            '1 sensor melewati ambang ≥ 2 dtk: Asap MQ-2 naik ke ${newReading.smokePercent(t).toStringAsFixed(0)}% (${warnSmokeVolt.toStringAsFixed(2)} V).';
        break;

      case SystemStatus.kebakaran:
        latched = true;
        final fireFlameVolt = (t.flameTriggerVolt * 0.42).clamp(0.25, 2.5);
        final fireSmokeVolt = (t.smokeTriggerVolt + 0.95).clamp(1.2, 4.8);
        newReading = FireReading(
          id: 'rd-$_idCounter',
          deviceId: currentDevice.id,
          flameVoltage: fireFlameVolt,
          smokeVoltage: fireSmokeVolt,
          temperature: t.tempAlertC + 5.4,
          tempRateOfRise: t.tempRateOfRiseLimit + 2.8,
          humidity: 35.0,
          status: SystemStatus.kebakaran,
          recordedAt: now,
        );
        reason =
            'KEBAKARAN terdeteksi! Flame ${newReading.flamePercent(t).toStringAsFixed(0)}% (${fireFlameVolt.toStringAsFixed(2)} V), Smoke ${newReading.smokePercent(t).toStringAsFixed(0)}% (${fireSmokeVolt.toStringAsFixed(2)} V), Suhu ${newReading.temperature.toStringAsFixed(1)} °C.';
        break;

      case SystemStatus.fault:
        newReading = FireReading(
          id: 'rd-$_idCounter',
          deviceId: currentDevice.id,
          flameVoltage: 0.00,
          smokeVoltage: 0.00,
          temperature: 46.0,
          tempRateOfRise: 0.0,
          humidity: 60.0,
          status: SystemStatus.fault,
          recordedAt: now,
        );
        reason =
            'Gangguan sensor/ADC ADS1115 (0x48): pembacaan analog macet di 0,00 V.';
        break;

      case SystemStatus.offline:
        lastSeen = now.subtract(const Duration(minutes: 2, seconds: 10));
        newReading = state.latestReading ??
            FireReading(
              id: 'rd-$_idCounter',
              deviceId: currentDevice.id,
              flameVoltage: 3.26,
              smokeVoltage: 0.68,
              temperature: 48.2,
              tempRateOfRise: 0.2,
              humidity: 62.0,
              status: SystemStatus.offline,
              recordedAt: lastSeen,
            );
        reason =
            'Perangkat tidak mengirim data berkala > 60 detik (terdeteksi offline).';
        break;
    }

    final updatedReadings = [
      ...state.readingsHistory,
      if (nextStatus != SystemStatus.offline) newReading,
    ];
    if (updatedReadings.length > 80) {
      updatedReadings.removeRange(0, updatedReadings.length - 80);
    }

    final updatedEvents = [...state.events];
    if (prevStatus != nextStatus || nextStatus == SystemStatus.kebakaran) {
      updatedEvents.insert(
        0,
        FireEvent(
          id: 'evt-$_idCounter',
          deviceId: currentDevice.id,
          previousStatus: prevStatus,
          newStatus: nextStatus,
          triggerReason: reason,
          flameVoltage: newReading.flameVoltage,
          smokeVoltage: newReading.smokeVoltage,
          temperature: newReading.temperature,
          humidity: newReading.humidity,
          createdAt: now,
        ),
      );
    }

    final bool relayActive = nextStatus == SystemStatus.kebakaran;
    final updatedDevices = state.devices.map((d) {
      if (d.id == currentDevice.id) {
        return d.copyWith(
          status: nextStatus,
          isLatched: latched,
          isRelayOn: nextStatus == SystemStatus.offline
              ? d.isRelayOn
              : relayActive,
          lastSeenAt: lastSeen,
        );
      }
      return d;
    }).toList();

    state = state.copyWith(
      isEmptyState: false,
      isLoading: false,
      devices: updatedDevices,
      latestReading: newReading,
      readingsHistory: updatedReadings,
      events: updatedEvents,
    );
  }

  void toggleMultiPanelDemo(bool enableSecondPanel) {
    if (enableSecondPanel && state.devices.length < 2) {
      final second = FireDevice(
        id: 'panel-pompa-2',
        deviceCode: 'ESP32-32U-02',
        name: 'Panel Pompa Distribusi 2',
        location: 'PT Krakatau Tirta Industri',
        status: SystemStatus.normal,
        lastSeenAt: DateTime.now().subtract(const Duration(seconds: 4)),
      );
      state = state.copyWith(devices: [...state.devices, second]);
    } else if (!enableSecondPanel && state.devices.length > 1) {
      final first = state.devices.first;
      state = state.copyWith(
        devices: [first],
        selectedDeviceId: first.id,
      );
    }
  }

  void setLoading(bool value) => state = state.copyWith(isLoading: value);

  void toggleRelayManual(bool relayOn) {
    final updatedDevices = state.devices.map((d) {
      if (d.id == state.selectedDeviceId) {
        return d.copyWith(isRelayOn: relayOn);
      }
      return d;
    }).toList();
    state = state.copyWith(devices: updatedDevices);
  }

  void setNoInternet(bool value) =>
      state = state.copyWith(hasNoInternet: value);

  void setEmptyState(bool value) {
    if (value) {
      _stopAutoTick();
      state = state.copyWith(
        isEmptyState: true,
        clearLatestReading: true,
        readingsHistory: const [],
        events: const [],
      );
    } else if (AppEnv.isSupabaseConfigured) {
      state = state.copyWith(isLoading: true);
      _initializeSupabaseLive();
    } else {
      final restored = _createInitialDummyState();
      state = restored.copyWith(hasNoInternet: state.hasNoInternet);
    }
  }

  void toggleAutoTick(bool enabled) {
    if (enabled) {
      _tickTimer?.cancel();
      _tickTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        _emitPeriodicDummySample();
      });
      state = state.copyWith(isAutoTickRunning: true);
    } else {
      _stopAutoTick();
    }
  }

  void _stopAutoTick() {
    _tickTimer?.cancel();
    _tickTimer = null;
    if (state.isAutoTickRunning) {
      state = state.copyWith(isAutoTickRunning: false);
    }
  }

  void _emitPeriodicDummySample() {
    if (state.isEmptyState ||
        state.hasNoInternet ||
        state.activeDevice.status == SystemStatus.offline) {
      return;
    }

    final base = state.latestReading;
    if (base == null) return;

    _idCounter++;
    final now = DateTime.now();
    final jitter = (_rng.nextDouble() - 0.5) * 0.04;

    final nextSample = FireReading(
      id: 'rd-$_idCounter',
      deviceId: state.activeDevice.id,
      flameVoltage: (base.flameVoltage + jitter).clamp(0.1, 4.9),
      smokeVoltage: (base.smokeVoltage + jitter).clamp(0.1, 4.9),
      temperature: (base.temperature + (jitter * 6)).clamp(20.0, 84.0),
      tempRateOfRise: base.tempRateOfRise,
      humidity: (base.humidity - (jitter * 8)).clamp(20.0, 95.0),
      status: state.activeDevice.status,
      recordedAt: now,
    );

    final updatedReadings = [...state.readingsHistory, nextSample];
    if (updatedReadings.length > 80) {
      updatedReadings.removeRange(0, updatedReadings.length - 80);
    }

    final updatedDevices = state.devices.map((d) {
      if (d.id == state.activeDevice.id) {
        return d.copyWith(lastSeenAt: now);
      }
      return d;
    }).toList();

    state = state.copyWith(
      devices: updatedDevices,
      latestReading: nextSample,
      readingsHistory: updatedReadings,
    );
  }
}

final fireSystemProvider =
    NotifierProvider<FireSystemNotifier, FireSystemState>(
      FireSystemNotifier.new,
    );
