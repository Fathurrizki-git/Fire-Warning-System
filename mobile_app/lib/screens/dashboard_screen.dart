import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';
import '../models/fire_reading.dart';
import '../providers/fire_system_provider.dart';
import '../widgets/acknowledge_popup_dialog.dart';
import '../widgets/force_relay_popup_dialog.dart';
import '../widgets/state_banners.dart';
import '../widgets/trendline_chart_card.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  Timer? _clockTimer;
  Timer? _autoSlideTimer;
  late final PageController _metricPageController;

  DateTime _now = DateTime.now();
  int _activeMetricIndex = 0;

  @override
  void initState() {
    super.initState();
    _metricPageController = PageController();

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });

    // Geser otomatis grafik Trendline ke sensor berikutnya setiap 5 detik
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_metricPageController.hasClients) return;
      final nextIndex = (_activeMetricIndex + 1) % SensorMetric.values.length;
      setState(() => _activeMetricIndex = nextIndex);
      _metricPageController.animateToPage(
        nextIndex,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _autoSlideTimer?.cancel();
    _metricPageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final notifier = ref.read(fireSystemProvider.notifier);
    final device = state.activeDevice;
    final reading = state.latestReading;
    final activeAlarm = state.activeUnacknowledgedEvent;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.hasNoInternet ||
              device.status == SystemStatus.offline ||
              activeAlarm != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SystemConditionBanners(
                hasNoInternet: state.hasNoInternet,
                deviceStatus: device.status,
                lastSeenAt: device.lastSeenAt,
                now: _now,
                activeAlarmEvent: activeAlarm,
                onOpenActiveAlarm:
                    activeAlarm != null &&
                        (activeAlarm.newStatus == SystemStatus.kebakaran ||
                            activeAlarm.newStatus == SystemStatus.fault)
                    ? () => showAcknowledgePopup(
                        context,
                        event: activeAlarm,
                        deviceName: device.name,
                        thresholds: device.thresholds,
                      )
                    : null,
                onRefreshInternet: notifier.refreshConnection,
              ),
            ),
            const SizedBox(height: 10),
          ],

          if (state.hasNoInternet)
            const OfflineOnlyIndicatorCard()
          else if (state.isLoading)
            Container(
              height: 320,
              decoration: AppTheme.panelBoxDecoration(radius: 16),
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 12),
                    Text(
                      'Memuat data sensor panel...',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppTheme.navyDark,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (state.isEmptyState || reading == null)
            Container(
              decoration: AppTheme.panelBoxDecoration(radius: 16),
              child: ScreenStatePlaceholder(
                icon: Icons.sensors_off_rounded,
                title: 'Belum Ada Data Sensor',
                message:
                    'Menunggu kiriman pembacaan pertama dari ${device.name}.',
                actionLabel: 'Muat Data Simulasi',
                onAction: () => notifier.setEmptyState(false),
              ),
            )
          else ...[
            // 1. Kartu Jam, Tanggal, & Bar Status Utama
            _StatusHeaderCard(
              now: _now,
              status: device.status,
            ),
            const SizedBox(height: 12),

            // 2. Kartu 4 Sensor (FLAME, SMOKE, TEMP + HUMIDITY lebar penuh + Last Update)
            _SensorsOverviewCard(
              device: device,
              reading: reading,
              now: _now,
            ),
            const SizedBox(height: 12),

            // 3. Kartu Auto-Sliding Trendline (khusus rentang 1 Hour di Dashboard)
            _AutoSlidingTrendlineCard(
              pageController: _metricPageController,
              activeMetricIndex: _activeMetricIndex,
              onPageChanged: (idx) {
                if (_activeMetricIndex != idx) {
                  setState(() => _activeMetricIndex = idx);
                }
              },
              readings: state.readingsForPreset(TrendRangePreset.oneHour),
              thresholds: device.thresholds,
            ),
          ],
        ],
      ),
    );
  }
}

class _AutoSlidingTrendlineCard extends StatelessWidget {
  final PageController pageController;
  final int activeMetricIndex;
  final ValueChanged<int> onPageChanged;
  final List<FireReading> readings;
  final SensorThresholds thresholds;

  const _AutoSlidingTrendlineCard({
    required this.pageController,
    required this.activeMetricIndex,
    required this.onPageChanged,
    required this.readings,
    required this.thresholds,
  });

  @override
  Widget build(BuildContext context) {
    final currentMetric = SensorMetric.values[activeMetricIndex];

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 12, 10, 10),
      decoration: AppTheme.panelBoxDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TrendlineCardHeader(
              metric: currentMetric,
              selectedRange: TrendRangePreset.oneHour,
              onRangeChanged: null,
              showStaticRangeBadge: true,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 185,
            child: PageView.builder(
              controller: pageController,
              itemCount: SensorMetric.values.length,
              onPageChanged: onPageChanged,
              itemBuilder: (context, index) {
                final m = SensorMetric.values[index];
                return TrendlinePlotArea(
                  metric: m,
                  readings: readings,
                  thresholds: thresholds,
                  rangePreset: TrendRangePreset.oneHour,
                  autoScaleY: true,
                );
              },
            ),
          ),
          const SizedBox(height: 8),

          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(SensorMetric.values.length, (i) {
              final active = i == activeMetricIndex;
              return GestureDetector(
                onTap: () {
                  onPageChanged(i);
                  pageController.animateToPage(
                    i,
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeInOutCubic,
                  );
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 6,
                  width: active ? 20 : 6,
                  decoration: BoxDecoration(
                    color: active ? AppTheme.navyDark : const Color(0xFF94A3B8),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _StatusHeaderCard extends StatelessWidget {
  final DateTime now;
  final SystemStatus status;

  const _StatusHeaderCard({
    required this.now,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: AppTheme.panelBoxDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppFormatters.timeHms(now),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
              height: 1.15,
            ),
          ),
          Text(
            AppFormatters.dayAndDateFullId(now),
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 10),
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
            decoration: BoxDecoration(
              gradient: status.statusBoxGradient,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.borderSlate, width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.12),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(status.icon, size: 20, color: Colors.white),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    status.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorsOverviewCard extends StatelessWidget {
  final FireDevice device;
  final FireReading reading;
  final DateTime now;

  const _SensorsOverviewCard({
    required this.device,
    required this.reading,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final t = device.thresholds;
    final flamePct = reading.flamePercent(t);
    final smokePct = reading.smokePercent(t);

    final flameStatus = reading.evaluateFlameStatus(t, device.status);
    final smokeStatus = reading.evaluateSmokeStatus(t, device.status);
    final tempStatus = reading.evaluateTempStatus(t, device.status);
    final humidityStatus = reading.evaluateHumidityStatus(t, device.status);

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
      decoration: AppTheme.panelBoxDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _SensorMetricColumn(
                  pillTitle: 'FLAME',
                  pillColor: const Color(0xFF7F1D1D),
                  mainValue: '${flamePct.toStringAsFixed(0)}%',
                  subValue:
                      '${AppFormatters.decimalComma(reading.flameVoltage, digits: 2)} V',
                  sensorStatus: flameStatus,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _SensorMetricColumn(
                  pillTitle: 'SMOKE',
                  pillColor: const Color(0xFF786A12),
                  mainValue: '${smokePct.toStringAsFixed(0)}%',
                  subValue:
                      '${AppFormatters.decimalComma(reading.smokeVoltage, digits: 2)} V',
                  sensorStatus: smokeStatus,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _SensorMetricColumn(
                  pillTitle: 'TEMP',
                  pillColor: const Color(0xFF191266),
                  mainValue:
                      '${AppFormatters.decimalComma(reading.temperature, digits: 1)} °C',
                  subValue:
                      '${reading.tempRateOfRise >= 0 ? '+' : ''}${AppFormatters.decimalComma(reading.tempRateOfRise, digits: 1)} °C/m',
                  sensorStatus: tempStatus,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Baris Bawah berdampingan: Kotak HUMIDITY (kiri) & Kotak RELAY (kanan) dengan tinggi sejajar
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Kiri: Kotak HUMIDITY + kotak status NORMAL
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 9, 8, 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.58),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.borderSlate,
                        width: 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F766E),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'HUMIDITY',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.3,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${reading.humidity.toStringAsFixed(0)}%',
                                  style: const TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        _SensorStatusBox(
                          sensorStatus: humidityStatus,
                          verticalPadding: 9,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 7),

                // Kanan: Kotak RELAY (klik untuk membuka pop-up Force Relay)
                Expanded(
                  child: _RelayIndicatorCard(
                    isRelayOn: device.isRelayOn,
                    isRelayForced: device.isRelayForced,
                    isDeviceOffline: device.status == SystemStatus.offline,
                    onTap: () {
                      if (device.status == SystemStatus.offline) {
                        ScaffoldMessenger.of(context).hideCurrentSnackBar();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Perangkat ESP32 sedang offline. Force Relay tidak dapat dijalankan.',
                            ),
                          ),
                        );
                        return;
                      }
                      showForceRelayPopup(
                        context,
                        device: device,
                        reading: reading,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.navyDark,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              AppFormatters.lastUpdateLabel(device.lastSeenAt, now: now),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorMetricColumn extends StatelessWidget {
  final String pillTitle;
  final Color pillColor;
  final String mainValue;
  final String subValue;
  final SystemStatus sensorStatus;

  const _SensorMetricColumn({
    required this.pillTitle,
    required this.pillColor,
    required this.mainValue,
    required this.subValue,
    required this.sensorStatus,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderSlate, width: 1.0),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: pillColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              pillTitle,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
              ),
            ),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              mainValue,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w900,
                color: Color(0xFF0F172A),
                height: 1.05,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subValue,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 9),
          _SensorStatusBox(sensorStatus: sensorStatus),
        ],
      ),
    );
  }
}

/// Kotak indikator status sensor seragam untuk FLAME, SMOKE, TEMP, dan HUMIDITY.
class _SensorStatusBox extends StatelessWidget {
  final SystemStatus sensorStatus;
  final double verticalPadding;

  const _SensorStatusBox({
    required this.sensorStatus,
    this.verticalPadding = 11,
  });

  @override
  Widget build(BuildContext context) {
    final statusShortText = _shortTextForSensor(sensorStatus);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: EdgeInsets.symmetric(vertical: verticalPadding, horizontal: 6),
      decoration: BoxDecoration(
        gradient: sensorStatus.statusBoxGradient,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(sensorStatus.icon, size: 13, color: Colors.white),
          const SizedBox(width: 4),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                statusShortText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _shortTextForSensor(SystemStatus st) {
    switch (st) {
      case SystemStatus.normal:
        return 'NORMAL';
      case SystemStatus.waspada:
        return 'WASPADA';
      case SystemStatus.kebakaran:
        return 'BAHAYA';
      case SystemStatus.fault:
        return 'FAULT';
      case SystemStatus.offline:
        return 'OFFLINE';
    }
  }
}

/// Kotak indikator & kontrol Force Relay (GPIO26) di sebelah kanan Humidity.
class _RelayIndicatorCard extends StatelessWidget {
  final bool isRelayOn;
  final bool isRelayForced;
  final bool isDeviceOffline;
  final VoidCallback onTap;

  const _RelayIndicatorCard({
    required this.isRelayOn,
    required this.isRelayForced,
    required this.isDeviceOffline,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final String boxLabel = isDeviceOffline
        ? 'OFFLINE'
        : (isRelayOn ? 'RELAY ON' : 'RELAY OFF');
    final IconData boxIcon = isDeviceOffline
        ? Icons.cloud_off_rounded
        : (isRelayOn
              ? Icons.bolt_rounded
              : Icons.power_settings_new_rounded);
    final LinearGradient boxGradient = isDeviceOffline
        ? SystemStatus.offline.statusBoxGradient
        : (isRelayOn
              ? SystemStatus.kebakaran.statusBoxGradient
              : const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF334155), Color(0xFF1B2338)],
                ));
    final radius = BorderRadius.circular(12);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.58),
        borderRadius: radius,
        border: Border.all(
          color: (!isDeviceOffline && isRelayForced)
              ? SystemStatus.kebakaran.primaryColor
              : AppTheme.borderSlate,
          width: (!isDeviceOffline && isRelayForced) ? 1.4 : 1.0,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 9, 8, 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF334155),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'RELAY',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      gradient: boxGradient,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(boxIcon, size: 13.5, color: Colors.white),
                        const SizedBox(width: 4),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              boxLabel,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
