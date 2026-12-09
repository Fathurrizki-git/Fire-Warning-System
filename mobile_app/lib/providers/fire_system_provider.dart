import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_env.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';
import '../models/fire_event.dart';
import '../models/fire_reading.dart';
import '../services/push_notification_service.dart';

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

  /// Apakah aplikasi sedang berada dalam Mode Simulasi (ON) atau Mode Live Supabase (OFF).
  final bool isSimulationMode;
  final bool isLoading;
  final bool hasNoInternet;
  final bool isEmptyState;
  final bool isAutoTickRunning;

  final FireReading? latestReading;
  final List<FireReading> readingsHistory;
  final List<FireReading> readings1Day;
  final List<FireReading> readings1Month;
  final List<FireEvent> events;

  const FireSystemState({
    required this.devices,
    required this.selectedDeviceId,
    this.isSimulationMode = false,
    this.isLoading = false,
    this.hasNoInternet = false,
    this.isEmptyState = false,
    this.isAutoTickRunning = false,
    required this.latestReading,
    required this.readingsHistory,
    this.readings1Day = const [],
    this.readings1Month = const [],
    required this.events,
  });

  /// Mengambil daftar pembacaan bersih sesuai rentang grafik agar hasil agregasi
  /// `1 Day` (10 mnt) dan `1 Month` (4 jam) tidak tercampur ke `1 Hour` (5 dtk).
  List<FireReading> readingsForPreset(TrendRangePreset preset) {
    switch (preset) {
      case TrendRangePreset.oneHour:
        return readingsHistory;
      case TrendRangePreset.oneDay:
        return readings1Day.isNotEmpty || !isUsingDummyMode
            ? readings1Day
            : readingsHistory;
      case TrendRangePreset.oneMonth:
        return readings1Month.isNotEmpty || !isUsingDummyMode
            ? readings1Month
            : readingsHistory;
    }
  }

  /// Memilih sumber data yang paling tepat untuk filter rentang kustom.
  List<FireReading> readingsForCustomWindow(DateTime start, DateTime end) {
    final now = DateTime.now();
    if (end.difference(start) <= const Duration(hours: 2) &&
        start.isAfter(now.subtract(const Duration(minutes: 65)))) {
      return readingsHistory;
    }
    if (start.isAfter(now.subtract(const Duration(hours: 25)))) {
      return readings1Day.isNotEmpty || !isUsingDummyMode
          ? readings1Day
          : readingsHistory;
    }
    return readings1Month.isNotEmpty || !isUsingDummyMode
        ? readings1Month
        : readingsHistory;
  }

  /// Bernilai `true` bila Mode Simulasi diaktifkan manual ATAU kredensial Supabase belum diisi.
  bool get isUsingDummyMode => isSimulationMode || !AppEnv.isSupabaseConfigured;

  /// Bernilai `true` apabila perangkat ESP32 sedang aktif (online).
  /// Selama ESP32 aktif, Simulation Mode tidak dapat diaktifkan.
  bool get isEspDeviceActive {
    if (isSimulationMode || isLoading || hasNoInternet) return false;
    if (activeDevice.status == SystemStatus.offline) return false;
    if (activeDevice.lastSeenAt != null &&
        DateTime.now().difference(activeDevice.lastSeenAt!) >
            const Duration(seconds: 65)) {
      return false;
    }
    return true;
  }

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

  bool get hasUnacknowledgedFaultAlarm {
    for (final evt in events) {
      if (evt.deviceId == selectedDeviceId &&
          evt.newStatus == SystemStatus.fault &&
          !evt.isAcknowledged) {
        return true;
      }
    }
    return false;
  }

  bool get hasUnacknowledgedUrgentAlarm =>
      hasUnacknowledgedFireAlarm || hasUnacknowledgedFaultAlarm;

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

  FireEvent? get activeUnacknowledgedCriticalFireEvent {
    for (final evt in events) {
      if (evt.deviceId == selectedDeviceId &&
          evt.newStatus == SystemStatus.kebakaran &&
          !evt.isAcknowledged) {
        return evt;
      }
    }
    return null;
  }

  FireSystemState copyWith({
    List<FireDevice>? devices,
    String? selectedDeviceId,
    bool? isSimulationMode,
    bool? isLoading,
    bool? hasNoInternet,
    bool? isEmptyState,
    bool? isAutoTickRunning,
    FireReading? latestReading,
    bool clearLatestReading = false,
    List<FireReading>? readingsHistory,
    List<FireReading>? readings1Day,
    List<FireReading>? readings1Month,
    List<FireEvent>? events,
  }) {
    return FireSystemState(
      devices: devices ?? this.devices,
      selectedDeviceId: selectedDeviceId ?? this.selectedDeviceId,
      isSimulationMode: isSimulationMode ?? this.isSimulationMode,
      isLoading: isLoading ?? this.isLoading,
      hasNoInternet: hasNoInternet ?? this.hasNoInternet,
      isEmptyState: isEmptyState ?? this.isEmptyState,
      isAutoTickRunning: isAutoTickRunning ?? this.isAutoTickRunning,
      latestReading: clearLatestReading
          ? null
          : (latestReading ?? this.latestReading),
      readingsHistory: readingsHistory ?? this.readingsHistory,
      readings1Day: readings1Day ?? this.readings1Day,
      readings1Month: readings1Month ?? this.readings1Month,
      events: events ?? this.events,
    );
  }
}

class FireSystemNotifier extends Notifier<FireSystemState> {
  static const int _maxHistoryPoints = 1000; // Mencakup > 1 jam penuh @ 5 detik (720 titik) + ringkasan
  static const Duration _liveQueryTimeout = Duration(seconds: 4);
  static const Duration _initQueryTimeout = Duration(seconds: 7);

  Timer? _tickTimer;
  Timer? _livePollTimer;
  Timer? _connectivityTimer;
  bool _isPollingLive = false;
  bool _isCheckingConnectivity = false;
  int _consecutiveNetworkFailures = 0;
  RealtimeChannel? _realtimeChannel;
  final Random _rng = Random(42);
  int _idCounter = 1200;

  @override
  FireSystemState build() {
    ref.onDispose(() {
      _tickTimer?.cancel();
      _livePollTimer?.cancel();
      _connectivityTimer?.cancel();
      if (_realtimeChannel != null && AppEnv.isSupabaseConfigured) {
        Supabase.instance.client.removeChannel(_realtimeChannel!);
      }
    });

    if (AppEnv.isSupabaseConfigured) {
      Future<void>.microtask(_initializeSupabaseLive);
      return const FireSystemState(
        devices: [
          FireDevice(
            id: 'loading-device',
            deviceCode: 'ESP32-32U-01',
            name: 'Panel Trafo 1',
            location: 'PT Krakatau Tirta Industri',
            status: SystemStatus.offline,
          ),
        ],
        selectedDeviceId: 'loading-device',
        isSimulationMode: false,
        isLoading: true,
        latestReading: null,
        readingsHistory: [],
        events: [],
      );
    }

    final initialDummy = _createInitialDummyState(enableSimFlag: true);
    Future<void>.microtask(() => toggleAutoTick(true));
    return initialDummy;
  }

  /// Sakelar utama Mode Simulasi ON / OFF.
  /// - Saat `enable == true`: memutus sementara koneksi Live Supabase, memuat data simulasi
  ///   resolusi 5 detik, dan menyalakan pengiriman sampel simulasi tiap 5 detik.
  /// - Saat `enable == false`: mematikan simulasi dan menyambungkan kembali ke Live Supabase.
  Future<String?> toggleSimulationMode(bool enable) async {
    if (enable == state.isSimulationMode) return null;

    if (enable) {
      if (state.isEspDeviceActive) {
        return 'Perangkat ESP32 sedang aktif. Simulation Mode tidak dapat diaktifkan.';
      }
      _stopLivePolling();
      await _unsubscribeRealtime();
      final simState = _createInitialDummyState(enableSimFlag: true);
      state = simState;
      toggleAutoTick(true);
      return null;
    }

    if (!AppEnv.isSupabaseConfigured) {
      return 'File env.json belum dikonfigurasi. Mode Live memerlukan SUPABASE_URL & SUPABASE_ANON_KEY.';
    }

    _stopAutoTick();
    state = state.copyWith(
      isSimulationMode: false,
      isLoading: true,
      hasNoInternet: false,
    );
    await _initializeSupabaseLive();
    return null;
  }

  /// Menu Refresh pada kotak informasi "Koneksi internet tidak tersedia"
  Future<void> refreshConnection() async {
    if (state.isSimulationMode || !AppEnv.isSupabaseConfigured) {
      state = state.copyWith(hasNoInternet: false);
      return;
    }

    state = state.copyWith(isLoading: true, hasNoInternet: false);
    await _initializeSupabaseLive(showMinimumLoading: true);
  }

  /// Mengecek konektivitas ke host Supabase segera (dipicu saat aplikasi resume,
  /// WebSocket Realtime putus, atau watchdog berkala tiap 2 detik).
  Future<void> checkConnectivityNow() async {
    if (state.isSimulationMode ||
        !AppEnv.isSupabaseConfigured ||
        state.isLoading ||
        _isCheckingConnectivity) {
      return;
    }

    _isCheckingConnectivity = true;
    try {
      final reachable = await _hasHostConnectivity();
      if (state.isSimulationMode) return;

      if (!reachable) {
        if (!state.hasNoInternet) {
          state = state.copyWith(hasNoInternet: true);
        }
        return;
      }

      // Jika sebelumnya offline dan kini koneksi kembali tersedia -> sinkron ulang otomatis
      if (state.hasNoInternet) {
        _consecutiveNetworkFailures = 0;
        await _initializeSupabaseLive();
      }
    } finally {
      _isCheckingConnectivity = false;
    }
  }

  Future<bool> _hasHostConnectivity() async {
    if (kIsWeb) return true;
    final host = Uri.tryParse(AppEnv.supabaseUrl)?.host;
    if (host == null || host.isEmpty) return true;
    try {
      final result = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 2));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static bool isImmediateNetworkError(Object error) {
    if (error is SocketException) return true;
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable') ||
        msg.contains('no address associated with hostname') ||
        msg.contains('connection refused') ||
        msg.contains('connection reset') ||
        msg.contains('connection closed') ||
        msg.contains('software caused connection abort') ||
        msg.contains('clientexception');
  }

  /// Memproses error jaringan pada sinkronisasi Live:
  /// - Error jaringan langsung (`SocketException`/`ClientException`): segera tampilkan `hasNoInternet = true`.
  /// - `TimeoutException`: setelah 2 kali berturut-turut gagal, tampilkan `hasNoInternet = true`.
  @visibleForTesting
  void handleLiveNetworkError(Object error) {
    if (state.isSimulationMode) return;

    if (isImmediateNetworkError(error)) {
      _consecutiveNetworkFailures++;
      if (!state.hasNoInternet) {
        state = state.copyWith(hasNoInternet: true);
      }
      return;
    }

    if (error is TimeoutException) {
      _consecutiveNetworkFailures++;
      if (_consecutiveNetworkFailures >= 2 && !state.hasNoInternet) {
        state = state.copyWith(hasNoInternet: true);
      }
    }
  }

  Future<void> _unsubscribeRealtime() async {
    if (_realtimeChannel != null && AppEnv.isSupabaseConfigured) {
      try {
        await _realtimeChannel!.unsubscribe();
        await Supabase.instance.client.removeChannel(_realtimeChannel!);
      } catch (_) {}
      _realtimeChannel = null;
    }
  }

  Future<void> _initializeSupabaseLive({
    bool showMinimumLoading = false,
  }) async {
    if (state.isSimulationMode) return;
    final startedAt = DateTime.now();
    try {
      final supabase = Supabase.instance.client;

      final devRows = await supabase
          .from('fire_devices')
          .select()
          .order('created_at', ascending: true)
          .timeout(_initQueryTimeout);
      final thrRows = await supabase
          .from('device_thresholds')
          .select()
          .timeout(_initQueryTimeout);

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

      _consecutiveNetworkFailures = 0;
      _subscribeSupabaseRealtime();
      _startLive5sPolling();
    } catch (e) {
      debugPrint('Gagal memuat data awal Supabase: $e');
      if (showMinimumLoading) {
        final elapsed = DateTime.now().difference(startedAt);
        if (elapsed < const Duration(milliseconds: 350)) {
          await Future<void>.delayed(
            const Duration(milliseconds: 350) - elapsed,
          );
        }
      }
      if (state.isSimulationMode) return;
      state = state.copyWith(isLoading: false, hasNoInternet: true);
      _startLive5sPolling();
    }
  }

  Future<void> _loadDeviceDataFromSupabase({
    required String deviceId,
    List<FireDevice>? devicesList,
  }) async {
    final supabase = Supabase.instance.client;

    // Ambil pembacaan terbaru, riwayat grafik (30 hari + 24 jam + 1 jam penuh @ 5 detik), & event
    final latestRows = await supabase
        .from('fire_readings')
        .select()
        .eq('device_id', deviceId)
        .order('recorded_at', ascending: false)
        .limit(1)
        .timeout(_initQueryTimeout);

    final trend1m = await supabase
        .rpc(
          'get_trend_readings',
          params: {'p_device_id': deviceId, 'p_range': '1m'},
        )
        .timeout(_initQueryTimeout);
    final trend1d = await supabase
        .rpc(
          'get_trend_readings',
          params: {'p_device_id': deviceId, 'p_range': '1d'},
        )
        .timeout(_initQueryTimeout);
    final trend1h = await supabase
        .rpc(
          'get_trend_readings',
          params: {'p_device_id': deviceId, 'p_range': '1h'},
        )
        .timeout(_initQueryTimeout);

    List<FireReading> parseRpcList(dynamic listResp) {
      final out = <FireReading>[];
      if (listResp is List) {
        for (final item in listResp) {
          if (item is Map<String, dynamic>) {
            out.add(FireReading.fromJson(item));
          }
        }
      }
      out.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      return out;
    }

    final readings1h = parseRpcList(trend1h);
    final readings1d = parseRpcList(trend1d);
    final readings1m = parseRpcList(trend1m);

    FireReading? latestReading;
    if (latestRows.isNotEmpty) {
      latestReading = FireReading.fromJson(latestRows.first);
      final cutoff1h = DateTime.now().subtract(const Duration(minutes: 62));
      if (latestReading.recordedAt.isAfter(cutoff1h) &&
          !readings1h.any((r) => r.id == latestReading!.id)) {
        readings1h.add(latestReading);
        readings1h.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      }
    }

    if (readings1h.length > _maxHistoryPoints) {
      readings1h.removeRange(0, readings1h.length - _maxHistoryPoints);
    }

    final eventRows = await supabase
        .from('fire_events')
        .select()
        .eq('device_id', deviceId)
        .order('created_at', ascending: false)
        .limit(50)
        .timeout(_initQueryTimeout);

    final loadedEvents = eventRows
        .map<FireEvent>((row) => FireEvent.fromJson(row))
        .toList();

    state = state.copyWith(
      devices: devicesList ?? state.devices,
      selectedDeviceId: deviceId,
      isLoading: false,
      hasNoInternet: false,
      isEmptyState:
          latestReading == null &&
          readings1h.isEmpty &&
          readings1d.isEmpty &&
          readings1m.isEmpty,
      latestReading: latestReading,
      clearLatestReading: latestReading == null,
      readingsHistory: readings1h,
      readings1Day: readings1d,
      readings1Month: readings1m,
      events: loadedEvents,
    );
  }

  /// Sinkronisasi ringan setiap 5 detik + watchdog konektivitas tiap 2 detik
  /// pada Mode Live Supabase agar internet mati di tengah sesi langsung terdeteksi.
  void _startLive5sPolling() {
    _livePollTimer?.cancel();
    _livePollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _pollLatestSupabase5s();
    });

    _connectivityTimer?.cancel();
    _connectivityTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      checkConnectivityNow();
    });
  }

  void _stopLivePolling() {
    _livePollTimer?.cancel();
    _livePollTimer = null;
    _connectivityTimer?.cancel();
    _connectivityTimer = null;
    _consecutiveNetworkFailures = 0;
  }

  Future<void> _pollLatestSupabase5s() async {
    if (state.isSimulationMode ||
        !AppEnv.isSupabaseConfigured ||
        state.isLoading ||
        _isPollingLive) {
      return;
    }

    if (state.selectedDeviceId == 'loading-device') {
      if (state.hasNoInternet) {
        await checkConnectivityNow();
      }
      return;
    }

    _isPollingLive = true;
    final bool wasOffline = state.hasNoInternet;
    try {
      final supabase = Supabase.instance.client;
      final deviceId = state.selectedDeviceId;

      final devRows = await supabase
          .from('fire_devices')
          .select()
          .eq('id', deviceId)
          .limit(1)
          .timeout(_liveQueryTimeout);

      final recentRows = await supabase
          .from('fire_readings')
          .select()
          .eq('device_id', deviceId)
          .order('recorded_at', ascending: false)
          .limit(6)
          .timeout(_liveQueryTimeout);

      if (state.isSimulationMode) return;
      _consecutiveNetworkFailures = 0;

      if (wasOffline) {
        // Pulih dari putus koneksi: muat ulang penuh + sambung ulang Realtime
        await _initializeSupabaseLive();
        return;
      }

      List<FireDevice> nextDevices = state.devices;
      if (devRows.isNotEmpty) {
        final incomingDev = FireDevice.fromJson(devRows.first);
        nextDevices = state.devices.map((d) {
          if (d.id == incomingDev.id) {
            return incomingDev.copyWith(thresholds: d.thresholds);
          }
          return d;
        }).toList();
      }

      if (recentRows.isNotEmpty) {
        final incomingReadings = recentRows
            .map<FireReading>((r) => FireReading.fromJson(r))
            .toList()
          ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

        final existingIds = state.readingsHistory.map((e) => e.id).toSet();
        final cutoff1h = DateTime.now().subtract(const Duration(minutes: 62));
        final newOnes = incomingReadings
            .where((r) => !existingIds.contains(r.id))
            .toList();

        if (newOnes.isNotEmpty) {
          final latestIncoming = newOnes.last;
          final combined1h = [
            ...state.readingsHistory.where((r) => r.recordedAt.isAfter(cutoff1h)),
            ...newOnes.where((r) => r.recordedAt.isAfter(cutoff1h)),
          ]..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
          if (combined1h.length > _maxHistoryPoints) {
            combined1h.removeRange(0, combined1h.length - _maxHistoryPoints);
          }

          final next1d = _appendNewerToSeries(state.readings1Day, latestIncoming);
          final next1m = _appendNewerToSeries(
            state.readings1Month,
            latestIncoming,
          );

          state = state.copyWith(
            devices: nextDevices,
            latestReading:
                (state.latestReading == null ||
                    latestIncoming.recordedAt.isAfter(
                      state.latestReading!.recordedAt,
                    ))
                ? latestIncoming
                : state.latestReading,
            readingsHistory: combined1h,
            readings1Day: next1d,
            readings1Month: next1m,
            isEmptyState: false,
            hasNoInternet: false,
          );
          return;
        }
      }

      state = state.copyWith(devices: nextDevices, hasNoInternet: false);
    } catch (e) {
      debugPrint('Polling Supabase gagal: $e');
      handleLiveNetworkError(e);
    } finally {
      _isPollingLive = false;
    }
  }

  List<FireReading> _appendNewerToSeries(
    List<FireReading> current,
    FireReading reading,
  ) {
    if (current.isEmpty) return [reading];
    if (current.any((r) => r.id == reading.id)) return current;
    if (!reading.recordedAt.isAfter(current.last.recordedAt)) return current;
    final next = [...current, reading];
    if (next.length > _maxHistoryPoints) {
      next.removeRange(0, next.length - _maxHistoryPoints);
    }
    return next;
  }

  void _subscribeSupabaseRealtime() {
    if (state.isSimulationMode) return;
    final supabase = Supabase.instance.client;
    _realtimeChannel?.unsubscribe();

    _realtimeChannel = supabase
        .channel('efw-live-sync')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'fire_devices',
          callback: (payload) {
            if (state.isSimulationMode) return;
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
            if (state.isSimulationMode) return;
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
            if (state.isSimulationMode) return;
            final row = payload.newRecord;
            if (row.isEmpty) return;
            final reading = FireReading.fromJson(row);
            if (reading.deviceId != state.selectedDeviceId) return;

            final alreadyExists = state.readingsHistory.any(
              (r) => r.id == reading.id,
            );
            if (alreadyExists) return;

            final cutoff1h = DateTime.now().subtract(
              const Duration(minutes: 62),
            );
            final updatedHistory = [
              ...state.readingsHistory.where(
                (r) => r.recordedAt.isAfter(cutoff1h),
              ),
              reading,
            ]..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
            if (updatedHistory.length > _maxHistoryPoints) {
              updatedHistory.removeRange(
                0,
                updatedHistory.length - _maxHistoryPoints,
              );
            }

            final next1d = _appendNewerToSeries(state.readings1Day, reading);
            final next1m = _appendNewerToSeries(state.readings1Month, reading);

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
              readings1Day: next1d,
              readings1Month: next1m,
            );
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'fire_events',
          callback: (payload) {
            if (state.isSimulationMode) return;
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
        .subscribe((status, [error]) {
          if (state.isSimulationMode) return;
          if (status == RealtimeSubscribeStatus.channelError ||
              status == RealtimeSubscribeStatus.timedOut ||
              status == RealtimeSubscribeStatus.closed) {
            checkConnectivityNow();
          }
        });
  }

  FireSystemState _createInitialDummyState({bool enableSimFlag = true}) {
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

    final List<FireReading> readings1m = [];
    final List<FireReading> readings1d = [];
    final List<FireReading> readings1h = [];
    int seq = 0;

    // 1. Sampel historis 30 hari (tiap 4 jam — selaras dengan `get_trend_readings('1m')`)
    final DateTime anchor4h = DateTime(
      now.year,
      now.month,
      now.day,
      (now.hour ~/ 4) * 4,
    );
    for (int h = 30 * 24; h >= 0; h -= 4) {
      final tSample = anchor4h.subtract(Duration(hours: h));
      final w = sin(h * 0.03) + cos(h * 0.015) * 0.5;
      readings1m.add(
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

    // 2. Sampel historis 24 jam (tiap 10 menit — selaras dengan `get_trend_readings('1d')`)
    final DateTime anchor10m = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      (now.minute ~/ 10) * 10,
    );
    for (int m = 24 * 60; m >= 0; m -= 10) {
      final tSample = anchor10m.subtract(Duration(minutes: m));
      final w = cos(m * 0.02) + sin(m * 0.035) * 0.45;
      readings1d.add(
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

    // 3. Sampel padat tiap 5 DETIK sepanjang 1 jam terakhir (721 titik @ 5 detik)
    final DateTime anchor5s = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      (now.second ~/ 5) * 5,
    );
    for (int s = 3600; s >= 0; s -= 5) {
      final tSample = anchor5s.subtract(Duration(seconds: s));
      final w = sin(s * 0.0045) + cos(s * 0.0018) * 0.4;
      final micro = sin(s * 0.05) * 0.18;
      readings1h.add(
        FireReading(
          id: 'rd-5s-${seq++}',
          deviceId: deviceId,
          flameVoltage: (3.26 - (w.abs() * 0.05) + (micro * 0.02)).clamp(
            0.1,
            4.9,
          ),
          smokeVoltage: (0.68 + (w.abs() * 0.07) + (micro * 0.02)).clamp(
            0.1,
            4.9,
          ),
          temperature: 46.5 + (w * 2.1) + micro,
          tempRateOfRise: 0.3 + (w * 0.2),
          humidity: (62.0 - (w * 2.0) - (micro * 0.5)).clamp(20.0, 95.0),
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
      isSimulationMode: enableSimFlag,
      latestReading: readings1h.last,
      readingsHistory: readings1h,
      readings1Day: readings1d,
      readings1Month: readings1m,
      events: initialEvents,
    );
  }

  void selectDevice(String deviceId) {
    if (deviceId == state.selectedDeviceId) return;
    if (!state.isUsingDummyMode) {
      state = state.copyWith(selectedDeviceId: deviceId, isLoading: true);
      _loadDeviceDataFromSupabase(deviceId: deviceId).catchError((Object e) {
        debugPrint('Gagal memuat data perangkat terpilih: $e');
        state = state.copyWith(isLoading: false, hasNoInternet: true);
      });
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

    if (!state.isUsingDummyMode) {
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
        handleLiveNetworkError(e);
        if (isImmediateNetworkError(e) || e is TimeoutException) {
          return 'Koneksi internet tidak tersedia.';
        }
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

    if (state.isUsingDummyMode &&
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
          isRelayOn: !state.isUsingDummyMode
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
    final hSt = r.evaluateHumidityStatus(t, SystemStatus.normal);

    if (fSt == SystemStatus.fault ||
        sSt == SystemStatus.fault ||
        tSt == SystemStatus.fault ||
        hSt == SystemStatus.fault) {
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

    if (!state.isUsingDummyMode) {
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
        handleLiveNetworkError(e);
        if (isImmediateNetworkError(e) || e is TimeoutException) {
          return 'Koneksi internet tidak tersedia.';
        }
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

    final hasRemainingCritical = updatedEvents.any(
      (e) =>
          e.deviceId == state.selectedDeviceId &&
          e.newStatus == SystemStatus.kebakaran &&
          !e.isAcknowledged,
    );
    final hasRemainingFault = updatedEvents.any(
      (e) =>
          e.deviceId == state.selectedDeviceId &&
          e.newStatus == SystemStatus.fault &&
          !e.isAcknowledged,
    );

    final updatedDevices = state.devices.map((d) {
      if (d.id != state.selectedDeviceId) return d;

      SystemStatus nextStatus = d.status;
      bool nextLatched = d.isLatched;
      bool nextRelay = d.isRelayOn;

      if (!hasRemainingCritical) {
        nextLatched = false;
        nextRelay = d.isRelayForced;
        if (state.isUsingDummyMode && nextStatus == SystemStatus.kebakaran) {
          nextStatus = SystemStatus.normal;
        }
      }
      if (!hasRemainingFault &&
          state.isUsingDummyMode &&
          nextStatus == SystemStatus.fault) {
        nextStatus = SystemStatus.normal;
      }

      return d.copyWith(
        isLatched: nextLatched,
        isRelayOn: nextRelay,
        status: nextStatus,
      );
    }).toList();

    state = state.copyWith(
      events: updatedEvents,
      devices: updatedDevices,
    );
    return null;
  }

  void simulateStatus(SystemStatus nextStatus) {
    if (!state.isSimulationMode && state.isEspDeviceActive) {
      return;
    }
    if (!state.isSimulationMode) {
      _stopLivePolling();
      _unsubscribeRealtime();
    }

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
        reason = 'Kebakaran terdeteksi';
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
        reason = 'Gangguan sensor terdeteksi';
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
    if (updatedReadings.length > _maxHistoryPoints) {
      updatedReadings.removeRange(
        0,
        updatedReadings.length - _maxHistoryPoints,
      );
    }

    String? createdEventId;
    final updatedEvents = [...state.events];
    if (prevStatus != nextStatus ||
        nextStatus == SystemStatus.kebakaran ||
        nextStatus == SystemStatus.fault) {
      createdEventId = 'evt-$_idCounter';
      updatedEvents.insert(
        0,
        FireEvent(
          id: createdEventId,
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

    if (createdEventId != null && nextStatus == SystemStatus.kebakaran) {
      PushNotificationService.instance.showForegroundAlarmNotification(
        title: 'Alarm Kebakaran - ${currentDevice.name}',
        body: 'Kebakaran terdeteksi',
        payload: createdEventId,
      );
    } else if (createdEventId != null && nextStatus == SystemStatus.fault) {
      PushNotificationService.instance.showForegroundAlarmNotification(
        title: 'Gangguan Sensor - ${currentDevice.name}',
        body: 'Gangguan sensor terdeteksi',
        payload: createdEventId,
      );
    }

    final bool relayActive =
        nextStatus == SystemStatus.kebakaran || currentDevice.isRelayForced;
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
      isSimulationMode: true,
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
        final effectiveOn =
            relayOn || d.status == SystemStatus.kebakaran || d.isLatched;
        return d.copyWith(isRelayForced: relayOn, isRelayOn: effectiveOn);
      }
      return d;
    }).toList();
    state = state.copyWith(devices: updatedDevices);
  }

  /// Mengirim perintah Force Relay ON / OFF ke server Supabase (`set_device_relay`)
  /// atau menerapkannya langsung saat Simulation Mode aktif.
  Future<String?> setForceRelay(bool enable) async {
    if (state.hasNoInternet) {
      return 'Koneksi internet tidak tersedia.';
    }

    final device = state.activeDevice;
    if (device.status == SystemStatus.offline) {
      return 'Perangkat ESP32 sedang offline.';
    }
    if (!enable &&
        (device.status == SystemStatus.kebakaran || device.isLatched)) {
      return 'Alarm kebakaran masih aktif. Lakukan Acknowledge terlebih dahulu untuk mematikan Relay.';
    }

    bool resolvedRelayOn = enable;
    bool resolvedForced = enable;

    if (!state.isUsingDummyMode) {
      try {
        final resp = await Supabase.instance.client
            .rpc(
              'set_device_relay',
              params: {
                'p_device_id': state.selectedDeviceId,
                'p_is_relay_on': enable,
              },
            )
            .timeout(_initQueryTimeout);
        if (resp is Map) {
          resolvedRelayOn = resp['is_relay_on'] == true;
          resolvedForced = resp['is_relay_forced'] == true;
        }
      } catch (e) {
        handleLiveNetworkError(e);
        if (isImmediateNetworkError(e) || e is TimeoutException) {
          return 'Koneksi internet tidak tersedia.';
        }
        return 'Gagal mengirim perintah Force Relay: $e';
      }
    }

    final updatedDevices = state.devices.map((d) {
      if (d.id == state.selectedDeviceId) {
        return d.copyWith(
          isRelayOn: resolvedRelayOn,
          isRelayForced: resolvedForced,
        );
      }
      return d;
    }).toList();

    state = state.copyWith(devices: updatedDevices);
    return null;
  }

  void setNoInternet(bool value) =>
      state = state.copyWith(hasNoInternet: value);

  @visibleForTesting
  void debugSetStateForTest(FireSystemState nextState) {
    _stopAutoTick();
    _stopLivePolling();
    state = nextState;
  }

  void setEmptyState(bool value) {
    if (value) {
      _stopAutoTick();
      state = state.copyWith(
        isEmptyState: true,
        clearLatestReading: true,
        readingsHistory: const [],
        events: const [],
      );
    } else if (!state.isUsingDummyMode) {
      state = state.copyWith(isLoading: true);
      _initializeSupabaseLive();
    } else {
      final restored = _createInitialDummyState(
        enableSimFlag: state.isSimulationMode,
      );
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
    if (!state.isUsingDummyMode ||
        state.isEmptyState ||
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
    if (updatedReadings.length > _maxHistoryPoints) {
      updatedReadings.removeRange(
        0,
        updatedReadings.length - _maxHistoryPoints,
      );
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
