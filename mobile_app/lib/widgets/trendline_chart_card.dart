import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../models/fire_device.dart';
import '../models/fire_reading.dart';
import '../providers/fire_system_provider.dart';

/// Satu titik kurva pada koordinat X ternormalisasi (`0.0 .. 12.0`).
/// - Untuk rentang `1 Hour` (dan filter pendek ≤ 2 jam): mem-plot langsung
///   setiap pembacaan aktual per 5 detik tanpa dirata-ratakan ke 13 titik kasar.
/// - Untuk rentang panjang (`1 Day` / `1 Month`): memakai bucket agregasi agar ringan.
class ResampledTrendPoint {
  final double x;
  final DateTime timestamp;
  final double value;
  final double flameVolt;
  final double smokeVolt;
  final bool hasData;

  const ResampledTrendPoint({
    required this.x,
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
                  child: FittedBox(
                    key: ValueKey<String>(metric.name),
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      metric.titleUpper,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: Color(0xFF334155),
                      ),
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

class TrendlinePlotArea extends StatelessWidget {
  static const double kMaxAxisX = 12.0;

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

  static (DateTime start, DateTime end, bool showDatesOnX) resolveWindow({
    required List<FireReading> readings,
    required TrendRangePreset preset,
    DateTime? customStart,
    DateTime? customEnd,
  }) {
    if (customStart != null && customEnd != null) {
      final safeEnd =
          customEnd.isAfter(customStart.add(const Duration(minutes: 5)))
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

  /// Membangun deret titik grafik pada rentang `[windowStart..windowEnd]`:
  /// - Jika durasi ≤ 2 jam (`1 Hour`): menampilkan langsung seluruh sampel aktual
  ///   resolusi **5 detik** (hingga ~720 titik/jam) pada posisi waktu presisinya.
  /// - Jika durasi > 2 jam (`1 Day` / `1 Month`): meresample ke grid teragregasi
  ///   supaya ribuan data harian/bulanan tetap ringan digambar.
  static List<ResampledTrendPoint> buildResampledSeries({
    required List<FireReading> readings,
    required SensorMetric metric,
    required SensorThresholds thresholds,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) {
    final int startMs = windowStart.millisecondsSinceEpoch;
    final int endMs = windowEnd.millisecondsSinceEpoch;
    final int totalMs = max(1, endMs - startMs);
    final bool isHighRes5SecWindow =
        windowEnd.difference(windowStart) <= const Duration(hours: 2);

    if (isHighRes5SecWindow) {
      return _buildHighRes5SecSeries(
        readings: readings,
        metric: metric,
        thresholds: thresholds,
        windowStart: windowStart,
        windowEnd: windowEnd,
        startMs: startMs,
        endMs: endMs,
        totalMs: totalMs,
      );
    }

    final int bucketCount =
        windowEnd.difference(windowStart) <= const Duration(hours: 36)
        ? 49 // Tiap 30 menit pada 24 jam
        : 31; // Tiap 1 hari pada 30 hari
    final double stepMs = totalMs / (bucketCount - 1);
    final int halfSlotMs = max(60000, (stepMs * 0.62).round());

    final sorted = readings
        .where((r) {
          final ms = r.recordedAt.millisecondsSinceEpoch;
          return ms >= startMs - halfSlotMs && ms <= endMs + halfSlotMs;
        })
        .toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    final result = <ResampledTrendPoint>[];
    for (int i = 0; i < bucketCount; i++) {
      final targetMs = startMs + (stepMs * i).round();
      final targetTime = DateTime.fromMillisecondsSinceEpoch(targetMs);
      final double normX = (i / (bucketCount - 1)) * kMaxAxisX;

      final inBucket = sorted.where((r) {
        return (r.recordedAt.millisecondsSinceEpoch - targetMs).abs() <=
            halfSlotMs;
      }).toList();

      if (inBucket.isEmpty) {
        result.add(
          ResampledTrendPoint(
            x: normX,
            timestamp: targetTime,
            value: 0.0,
            flameVolt: 0.0,
            smokeVolt: 0.0,
            hasData: false,
          ),
        );
      } else {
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
            x: normX,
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

  static List<ResampledTrendPoint> _buildHighRes5SecSeries({
    required List<FireReading> readings,
    required SensorMetric metric,
    required SensorThresholds thresholds,
    required DateTime windowStart,
    required DateTime windowEnd,
    required int startMs,
    required int endMs,
    required int totalMs,
  }) {
    const int offlineGapThresholdMs = 65000; // > 65 dtk dianggap jeda offline

    final inRange = readings
        .where((r) {
          final ms = r.recordedAt.millisecondsSinceEpoch;
          return ms >= startMs && ms <= endMs;
        })
        .toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    if (inRange.isEmpty) {
      return [
        ResampledTrendPoint(
          x: 0.0,
          timestamp: windowStart,
          value: 0.0,
          flameVolt: 0.0,
          smokeVolt: 0.0,
          hasData: false,
        ),
        ResampledTrendPoint(
          x: kMaxAxisX,
          timestamp: windowEnd,
          value: 0.0,
          flameVolt: 0.0,
          smokeVolt: 0.0,
          hasData: false,
        ),
      ];
    }

    double toX(int ms) =>
        (((ms - startMs) / totalMs) * kMaxAxisX).clamp(0.0, kMaxAxisX);

    final points = <ResampledTrendPoint>[];

    final firstMs = inRange.first.recordedAt.millisecondsSinceEpoch;
    if (firstMs - startMs > offlineGapThresholdMs) {
      points.add(
        ResampledTrendPoint(
          x: 0.0,
          timestamp: windowStart,
          value: 0.0,
          flameVolt: 0.0,
          smokeVolt: 0.0,
          hasData: false,
        ),
      );
      final preMs = max(startMs, firstMs - 1000);
      points.add(
        ResampledTrendPoint(
          x: toX(preMs),
          timestamp: DateTime.fromMillisecondsSinceEpoch(preMs),
          value: 0.0,
          flameVolt: 0.0,
          smokeVolt: 0.0,
          hasData: false,
        ),
      );
    }

    for (int i = 0; i < inRange.length; i++) {
      final r = inRange[i];
      final ms = r.recordedAt.millisecondsSinceEpoch;

      if (i > 0) {
        final prevMs = inRange[i - 1].recordedAt.millisecondsSinceEpoch;
        if (ms - prevMs > offlineGapThresholdMs) {
          final dropAfterPrev = prevMs + 1000;
          final dropBeforeCurr = ms - 1000;
          points.add(
            ResampledTrendPoint(
              x: toX(dropAfterPrev),
              timestamp: DateTime.fromMillisecondsSinceEpoch(dropAfterPrev),
              value: 0.0,
              flameVolt: 0.0,
              smokeVolt: 0.0,
              hasData: false,
            ),
          );
          points.add(
            ResampledTrendPoint(
              x: toX(dropBeforeCurr),
              timestamp: DateTime.fromMillisecondsSinceEpoch(dropBeforeCurr),
              value: 0.0,
              flameVolt: 0.0,
              smokeVolt: 0.0,
              hasData: false,
            ),
          );
        }
      }

      points.add(
        ResampledTrendPoint(
          x: toX(ms),
          timestamp: r.recordedAt.toLocal(),
          value: r.valueForMetric(metric, thresholds),
          flameVolt: r.flameVoltage,
          smokeVolt: r.smokeVoltage,
          hasData: true,
        ),
      );
    }

    final lastMs = inRange.last.recordedAt.millisecondsSinceEpoch;
    if (endMs - lastMs > offlineGapThresholdMs) {
      final postMs = min(endMs, lastMs + 1000);
      points.add(
        ResampledTrendPoint(
          x: toX(postMs),
          timestamp: DateTime.fromMillisecondsSinceEpoch(postMs),
          value: 0.0,
          flameVolt: 0.0,
          smokeVolt: 0.0,
          hasData: false,
        ),
      );
      points.add(
        ResampledTrendPoint(
          x: kMaxAxisX,
          timestamp: windowEnd,
          value: 0.0,
          flameVolt: 0.0,
          smokeVolt: 0.0,
          hasData: false,
        ),
      );
    }

    return points;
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

    final activeValues = series
        .where((p) => p.hasData)
        .map((p) => p.value)
        .toList();

    const double minY = 0;
    final double resolvedMaxY =
        (!autoScaleY && customMaxY != null && customMaxY! >= 10)
        ? customMaxY!
        : computeAutoMaxY(activeValues, metric);

    final double intervalY = (resolvedMaxY - minY) / 4.0;
    final bool isDense5Sec = series.length > 60;

    final spots = <FlSpot>[
      for (int i = 0; i < series.length; i++)
        FlSpot(series[i].x, series[i].value.clamp(minY, resolvedMaxY)),
    ];

    final int winStartMs = winStart.millisecondsSinceEpoch;
    final int winTotalMs = max(
      1,
      winEnd.millisecondsSinceEpoch - winStartMs,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 6, 2, 0),
      child: LineChart(
        duration: Duration(milliseconds: isDense5Sec ? 220 : 420),
        curve: Curves.easeOutCubic,
        LineChartData(
          minX: 0,
          maxX: kMaxAxisX,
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
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 20,
                interval: 3,
                getTitlesWidget: (value, _) {
                  final idx = value.round();
                  if ((value - idx).abs() > 0.05 ||
                      idx < 0 ||
                      idx > 12 ||
                      idx % 3 != 0) {
                    return const SizedBox.shrink();
                  }

                  final tickMs =
                      winStartMs + ((idx / kMaxAxisX) * winTotalMs).round();
                  final dt = DateTime.fromMillisecondsSinceEpoch(tickMs);
                  final label = showDateAxis
                      ? AppFormatters.dayMonthShortId(dt)
                      : AppFormatters.timeHm(dt);

                  double dx = 0.0;
                  if (idx == 0) {
                    dx = 0.5;
                  } else if (idx == 12) {
                    dx = -0.5;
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
                  final i = spot.spotIndex.clamp(0, series.length - 1);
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
              isCurved: !isDense5Sec,
              curveSmoothness: 0.28,
              preventCurveOverShooting: true,
              color: const Color(0xFF111827),
              barWidth: isDense5Sec ? 1.65 : 2.0,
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
