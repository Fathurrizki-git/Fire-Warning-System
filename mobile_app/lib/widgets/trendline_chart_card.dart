import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/fire_device.dart';
import '../models/fire_reading.dart';
import '../providers/fire_system_provider.dart';

/// Satu titik kurva yang sudah di-resample ke grid waktu seragam (13 titik: x = 0..12)
/// agar transisi 1 Month <-> 1 Day <-> 1 Hour selalu mulus sempurna & sumbu X akurat.
class ResampledTrendPoint {
  final DateTime timestamp;
  final double value;
  final double flameVolt;
  final double smokeVolt;
  final bool hasData;

  const ResampledTrendPoint({
    required this.timestamp,
    required this.value,
    required this.flameVolt,
    required this.smokeVolt,
    required this.hasData,
  });
}

class TrendlineChartCard extends StatelessWidget {
  final SensorMetric metric;
  final TrendRangePreset? selectedRange;
  final ValueChanged<TrendRangePreset>? onRangeChanged;
  final List<FireReading> readings;
  final SensorThresholds thresholds;
  final bool autoScaleY;
  final double? customMaxY;
  final DateTime? customWindowStart;
  final DateTime? customWindowEnd;
  final double chartHeight;

  const TrendlineChartCard({
    super.key,
    required this.metric,
    required this.selectedRange,
    required this.onRangeChanged,
    required this.readings,
    required this.thresholds,
    this.autoScaleY = true,
    this.customMaxY,
    this.customWindowStart,
    this.customWindowEnd,
    this.chartHeight = 225,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 12, 10, 10),
      decoration: AppTheme.panelBoxDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TrendlineCardHeader(
              metric: metric,
              selectedRange: selectedRange,
              onRangeChanged: onRangeChanged,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: chartHeight,
            child: TrendlinePlotArea(
              metric: metric,
              readings: readings,
              thresholds: thresholds,
              rangePreset: selectedRange ?? TrendRangePreset.oneDay,
              autoScaleY: autoScaleY,
              customMaxY: customMaxY,
              customWindowStart: customWindowStart,
              customWindowEnd: customWindowEnd,
            ),
          ),
        ],
      ),
    );
  }
}

class TrendlineCardHeader extends StatelessWidget {
  final SensorMetric metric;
  final TrendRangePreset? selectedRange;
  final ValueChanged<TrendRangePreset>? onRangeChanged;
  final bool showStaticRangeBadge;

  const TrendlineCardHeader({
    super.key,
    required this.metric,
    required this.selectedRange,
    required this.onRangeChanged,
    this.showStaticRangeBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Trendline',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 3),
              ClipRect(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 340),
                  switchInCurve: Curves.easeOutQuart,
                  switchOutCurve: Curves.easeInQuart,
                  layoutBuilder: (currentChild, previousChildren) {
                    return Stack(
                      alignment: Alignment.centerLeft,
                      children: [
                        ...previousChildren,
                        ?currentChild,
                      ],
                    );
                  },
                  transitionBuilder: (child, animation) {
                    final slide = Tween<Offset>(
                      begin: const Offset(0.0, 0.45),
                      end: Offset.zero,
                    ).animate(animation);
                    return FadeTransition(
                      opacity: animation,
                      child: SlideTransition(position: slide, child: child),
                    );
                  },
                  child: Text(
                    metric.titleUpper,
                    key: ValueKey<SensorMetric>(metric),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: Color(0xFF334155),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (onRangeChanged != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: TrendRangePreset.values.map((preset) {
              final active = preset == selectedRange;
              return Padding(
                padding: const EdgeInsets.only(left: 4),
                child: GestureDetector(
                  onTap: () => onRangeChanged!(preset),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active
                          ? AppTheme.navyDark
                          : Colors.white.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                        color: active ? Colors.white : AppTheme.navyDark,
                      ),
                      child: Text(preset.label),
                    ),
                  ),
                ),
              );
            }).toList(),
          )
        else if (showStaticRangeBadge && selectedRange != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: AppTheme.navyDark,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              selectedRange!.label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
      ],
    );
  }
}

/// Area plot kurva dengan:
/// - Resampling tetap 13 titik (`x = 0..12`) sehingga perpindahan 1 Month <-> 1 Day <-> 1 Hour
///   bertransformasi mulus tanpa patahan jumlah titik.
/// - Sumbu X aktual di 5 posisi (`0, 3, 6, 9, 12`) sesuai jam/tanggal sebenarnya.
class TrendlinePlotArea extends StatelessWidget {
  static const int kFixedSpotCount = 13; // Indeks 0..12 (kelipatan 3 -> 5 label sumbu X)

  final SensorMetric metric;
  final List<FireReading> readings;
  final SensorThresholds thresholds;
  final TrendRangePreset rangePreset;
  final bool autoScaleY;
  final double? customMaxY;
  final DateTime? customWindowStart;
  final DateTime? customWindowEnd;

  const TrendlinePlotArea({
    super.key,
    required this.metric,
    required this.readings,
    required this.thresholds,
    this.rangePreset = TrendRangePreset.oneDay,
    this.autoScaleY = true,
    this.customMaxY,
    this.customWindowStart,
    this.customWindowEnd,
  });

  static double computeAutoMaxY(List<double> values, SensorMetric metric) {
    if (values.isEmpty) {
      return metric == SensorMetric.temperature ? 60.0 : 100.0;
    }
    final peak = values.reduce(max);
    final rawTarget = max(20.0, peak * 1.22);
    return ((rawTarget / 10.0).ceil() * 10.0).toDouble();
  }

  /// Menentukan jendela waktu aktual [start, end] berdasarkan preset atau input waktu manual
  static (DateTime start, DateTime end, bool showDatesOnX) resolveWindow({
    required List<FireReading> readings,
    required TrendRangePreset preset,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    if (customStart != null && customEnd != null) {
      final safeEnd = customEnd.isAfter(customStart.add(const Duration(minutes: 5)))
          ? customEnd
          : customStart.add(const Duration(hours: 1));
      final spanDays = safeEnd.difference(customStart).inHours >= 48;
      return (customStart, safeEnd, spanDays);
    }

    final DateTime anchorEnd = readings.isNotEmpty
        ? readings.last.recordedAt.toLocal()
        : DateTime.now();

    switch (preset) {
      case TrendRangePreset.oneHour:
        return (
          anchorEnd.subtract(const Duration(hours: 1)),
          anchorEnd,
          false,
        );
      case TrendRangePreset.oneDay:
        return (
          anchorEnd.subtract(const Duration(hours: 24)),
          anchorEnd,
          false,
        );
      case TrendRangePreset.oneMonth:
        return (
          anchorEnd.subtract(const Duration(days: 30)),
          anchorEnd,
          true,
        );
    }
  }

  /// Mengisi 13 titik waktu aktual pada [windowStart..windowEnd].
  /// Slot waktu yang belum memiliki data rekaman di sekitarnya otomatis bernilai `0` (`hasData: false`).
  static List<ResampledTrendPoint> buildResampledSeries({
    required List<FireReading> readings,
    required SensorMetric metric,
    required SensorThresholds thresholds,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) {
    final totalMs = max(1, windowEnd.difference(windowStart).inMilliseconds);
    final double stepMs = totalMs / (kFixedSpotCount - 1);
    // Toleransi setengah lebar slot (+ sedikit margin agar sampling rutin tidak bolong)
    final int halfSlotMs = max(60000, (stepMs * 0.62).round());

    final sorted = [...readings]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    final result = <ResampledTrendPoint>[];

    for (int i = 0; i < kFixedSpotCount; i++) {
      final targetMs =
          windowStart.millisecondsSinceEpoch + (stepMs * i).round();
      final targetTime = DateTime.fromMillisecondsSinceEpoch(targetMs);

      if (sorted.isEmpty) {
        result.add(
          ResampledTrendPoint(
            timestamp: targetTime,
            value: 0.0,
            flameVolt: 0.0,
            smokeVolt: 0.0,
            hasData: false,
          ),
        );
        continue;
      }

      // Kumpulkan pembacaan yang benar-benar jatuh di dalam jendela slot waktu ini
      final inBucket = sorted.where((r) {
        final diff = (r.recordedAt.millisecondsSinceEpoch - targetMs).abs();
        return diff <= halfSlotMs;
      }).toList();

      if (inBucket.isEmpty) {
        // Tidak ada rekaman sensor pada rentang jam/tanggal ini -> tampilkan 0
        result.add(
          ResampledTrendPoint(
            timestamp: targetTime,
            value: 0.0,
            flameVolt: 0.0,
            smokeVolt: 0.0,
            hasData: false,
          ),
        );
      } else {
        // Ambil pembacaan yang paling dekat (atau rata-rata representatif di slot tersebut)
        final avgVal =
            inBucket
                .map((r) => r.valueForMetric(metric, thresholds))
                .reduce((a, b) => a + b) /
            inBucket.length;
        final avgFlameV =
            inBucket.map((r) => r.flameVoltage).reduce((a, b) => a + b) /
            inBucket.length;
        final avgSmokeV =
            inBucket.map((r) => r.smokeVoltage).reduce((a, b) => a + b) /
            inBucket.length;

        result.add(
          ResampledTrendPoint(
            timestamp: targetTime,
            value: avgVal,
            flameVolt: avgFlameV,
            smokeVolt: avgSmokeV,
            hasData: true,
          ),
        );
      }
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    if (readings.isEmpty) {
      return const Center(
        child: Text(
          'Belum ada data rekaman sensor.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
      );
    }

    final (winStart, winEnd, showDateAxis) = resolveWindow(
      readings: readings,
      preset: rangePreset,
      customStart: customWindowStart,
      customEnd: customWindowEnd,
    );

    final series = buildResampledSeries(
      readings: readings,
      metric: metric,
      thresholds: thresholds,
      windowStart: winStart,
      windowEnd: winEnd,
    );

    final values = series.map((p) => p.value).toList();

    const double minY = 0;
    final double resolvedMaxY =
        (!autoScaleY && customMaxY != null && customMaxY! >= 10)
            ? customMaxY!
            : computeAutoMaxY(values, metric);

    final double intervalY = (resolvedMaxY - minY) / 4.0;

    final spots = <FlSpot>[
      for (int i = 0; i < series.length; i++)
        FlSpot(i.toDouble(), series[i].value.clamp(minY, resolvedMaxY)),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 2, 0),
      child: LineChart(
        duration: const Duration(milliseconds: 460),
        curve: Curves.easeInOutCubic,
        LineChartData(
          minX: 0,
          maxX: (kFixedSpotCount - 1).toDouble(),
          minY: minY,
          maxY: resolvedMaxY,
          clipData: const FlClipData.all(),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: intervalY,
            getDrawingHorizontalLine: (_) => const FlLine(
              color: Color(0xFF64748B),
              strokeWidth: 0.8,
              dashArray: [4, 4],
            ),
          ),
          // Garis tegas untuk sumbu Y (kiri) dan sumbu X (bawah)
          borderData: FlBorderData(
            show: true,
            border: const Border(
              left: BorderSide(color: Color(0xFF334155), width: 1.25),
              bottom: BorderSide(color: Color(0xFF334155), width: 1.25),
              top: BorderSide.none,
              right: BorderSide.none,
            ),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 25,
                interval: intervalY,
                getTitlesWidget: (value, _) {
                  final text = (intervalY < 5 && value % 1 != 0)
                      ? value.toStringAsFixed(1)
                      : value.round().toString();

                  double dy = 0.0;
                  if ((value - minY).abs() < 0.01) {
                    dy = -0.25;
                  } else if ((value - resolvedMaxY).abs() < 0.01) {
                    dy = 0.25;
                  }

                  return FractionalTranslation(
                    translation: Offset(0, dy),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          text,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 9.5,
                            color: Color(0xFF334155),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            // Sumbu X menampilkan 5 titik waktu/tanggal aktual rata penuh dari ujung kiri ke kanan
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 20,
                interval: 3,
                getTitlesWidget: (value, _) {
                  final idx = value.round();
                  if ((value - idx).abs() > 0.05 ||
                      idx < 0 ||
                      idx >= series.length ||
                      idx % 3 != 0) {
                    return const SizedBox.shrink();
                  }

                  final dt = series[idx].timestamp;
                  final label = showDateAxis
                      ? AppFormatters.dayMonthShortId(dt)
                      : AppFormatters.timeHm(dt);

                  double dx = 0.0;
                  if (idx == 0) {
                    dx = 0.5; // Rata lurus dengan garis sumbu Y di kiri
                  } else if (idx == kFixedSpotCount - 1) {
                    dx = -0.5; // Rata lurus dengan ujung kanan sumbu X
                  }

                  return Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: FractionalTranslation(
                      translation: Offset(dx, 0),
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => AppTheme.navyDark,
              getTooltipItems: (touchedSpots) {
                return touchedSpots.map((spot) {
                  final i = spot.x.round().clamp(0, series.length - 1);
                  final pt = series[i];
                  final timeText = showDateAxis
                      ? AppFormatters.dateTimeShortId(pt.timestamp)
                      : AppFormatters.timeHms(pt.timestamp);
                  if (!pt.hasData) {
                    return LineTooltipItem(
                      '0.0 ${metric.unit} (Belum ada data)\n$timeText',
                      const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    );
                  }
                  String extra = '';
                  if (metric == SensorMetric.flame) {
                    extra = '\n(${pt.flameVolt.toStringAsFixed(2)} V)';
                  } else if (metric == SensorMetric.smoke) {
                    extra = '\n(${pt.smokeVolt.toStringAsFixed(2)} V)';
                  }
                  return LineTooltipItem(
                    '${pt.value.toStringAsFixed(1)} ${metric.unit}$extra\n$timeText',
                    const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  );
                }).toList();
              },
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.35,
              preventCurveOverShooting: true,
              color: const Color(0xFF111827),
              barWidth: 2.0,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xE60F172A),
                    Color(0x80334155),
                    Color(0x0594A3B8),
                  ],
                  stops: [0.0, 0.58, 1.0],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
