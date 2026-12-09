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

  static DateTime _snapUpTo5Sec(DateTime dt) {
    final l = dt.toLocal();
    final rem = l.second % 5;
    final addSec = (rem == 0 && l.millisecond == 0) ? 0 : (5 - rem);
    return DateTime(l.year, l.month, l.day, l.hour, l.minute, l.second)
        .add(Duration(seconds: addSec));
  }

  static DateTime _snapUpTo10Min(DateTime dt) {
    final l = dt.toLocal();
    final rem = l.minute % 10;
    final needAdd = rem != 0 || l.second > 0 || l.millisecond > 0;
    final addMin = needAdd ? (10 - rem) : 0;
    return DateTime(l.year, l.month, l.day, l.hour, l.minute)
        .add(Duration(minutes: addMin));
  }

  static DateTime _snapUpTo4Hours(DateTime dt) {
    final l = dt.toLocal();
    final rem = l.hour % 4;
    final needAdd =
        rem != 0 || l.minute > 0 || l.second > 0 || l.millisecond > 0;
    final addHours = needAdd ? (4 - rem) : 0;
    return DateTime(l.year, l.month, l.day, l.hour)
        .add(Duration(hours: addHours));
  }

  static (DateTime start, DateTime end, bool showDatesOnX) resolveWindow({
    required List<FireReading> readings,
    required TrendRangePreset preset,
    DateTime? customStart,
    DateTime? customEnd,
    DateTime? now,
  }) {
    if (customStart != null && customEnd != null) {
      final safeEnd =
          customEnd.isAfter(customStart.add(const Duration(minutes: 5)))
          ? customEnd
          : customStart.add(const Duration(hours: 1));
      final spanDays = safeEnd.difference(customStart).inHours >= 48;
      return (customStart, safeEnd, spanDays);
    }

    // Batas waktu diselaraskan tepat ke kelipatan interval database (5 detik / 10 menit / 4 jam)
    // agar jendela kurva tidak bergeser tiap 1 detik dan presisi dengan data yang tersimpan.
    final DateTime rawNow = now ?? DateTime.now();

    switch (preset) {
      case TrendRangePreset.oneHour:
        final end = _snapUpTo5Sec(rawNow);
        return (end.subtract(const Duration(hours: 1)), end, false);
      case TrendRangePreset.oneDay:
        final end = _snapUpTo10Min(rawNow);
        return (end.subtract(const Duration(hours: 24)), end, false);
      case TrendRangePreset.oneMonth:
        final end = _snapUpTo4Hours(rawNow);
        return (end.subtract(const Duration(days: 30)), end, true);
    }
  }

  /// Membangun deret titik grafik pada rentang `[windowStart..windowEnd]`
  /// selaras dengan interval penyimpanan data di database:
  /// - Durasi ≤ 2 jam (`1 Hour`): tiap **5 detik** (data aktual DB + titik `0` tiap 5 detik pada area kosong).
  /// - Durasi > 2 jam s.d. 36 jam (`1 Day`): tiap **10 menit** (selaras `get_trend_readings('1d')`).
  /// - Durasi > 36 jam (`1 Month`): tiap **4 jam** (selaras `get_trend_readings('1m')`).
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

    final int stepMs =
        windowEnd.difference(windowStart) <= const Duration(hours: 36)
        ? 10 * 60 * 1000 // Tiap 10 menit pada 24 jam (selaras RPC `1d`)
        : 4 * 60 * 60 * 1000; // Tiap 4 jam pada 30 hari (selaras RPC `1m`)
    final int bucketCount = max(2, (totalMs / stepMs).round() + 1);

    final sorted = readings
        .where((r) {
          final ms = r.recordedAt.millisecondsSinceEpoch;
          return ms >= startMs && ms < endMs + stepMs;
        })
        .toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    final result = <ResampledTrendPoint>[];
    for (int i = 0; i < bucketCount; i++) {
      final targetMs = startMs + (stepMs * i);
      final targetTime = DateTime.fromMillisecondsSinceEpoch(targetMs);
      final double normX =
          (((targetMs - startMs) / totalMs) * kMaxAxisX).clamp(0.0, kMaxAxisX);

      // Penempatan bin [targetMs .. targetMs + stepMs) persis seperti Postgres `date_bin`
      final inBucket = sorted.where((r) {
        final ms = r.recordedAt.millisecondsSinceEpoch;
        return ms >= targetMs && ms < targetMs + stepMs;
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
    const int stepMs = 5000; // Interval penyimpanan data ESP32 = 5 detik
    const int offlineGapThresholdMs = 65000; // > 65 dtk dianggap jeda offline

    final inRange = readings
        .where((r) {
          final ms = r.recordedAt.millisecondsSinceEpoch;
          return ms >= startMs && ms <= endMs;
        })
        .toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    double toX(int ms) =>
        (((ms - startMs) / totalMs) * kMaxAxisX).clamp(0.0, kMaxAxisX);

    final points = <ResampledTrendPoint>[];

    // Isi area kosong dengan titik `0.0` tepat pada kelipatan 5 detik
    // (tanpa titik buatan ±1 detik) agar tetap bisa disentuh untuk melihat detailnya.
    void addEmpty5SecPoints(int fromMs, int toMs) {
      if (toMs < fromMs) return;
      final int firstTick = ((fromMs + stepMs - 1) ~/ stepMs) * stepMs;
      for (int t = firstTick; t <= toMs; t += stepMs) {
        points.add(
          ResampledTrendPoint(
            x: toX(t),
            timestamp: DateTime.fromMillisecondsSinceEpoch(t),
            value: 0.0,
            flameVolt: 0.0,
            smokeVolt: 0.0,
            hasData: false,
          ),
        );
      }
    }

    if (inRange.isEmpty) {
      addEmpty5SecPoints(startMs, endMs);
      return points;
    }

    final firstMs = inRange.first.recordedAt.millisecondsSinceEpoch;
    if (firstMs - startMs > offlineGapThresholdMs) {
      addEmpty5SecPoints(startMs, firstMs - stepMs);
    }

    for (int i = 0; i < inRange.length; i++) {
      final r = inRange[i];
      final ms = r.recordedAt.millisecondsSinceEpoch;

      if (i > 0) {
        final prevMs = inRange[i - 1].recordedAt.millisecondsSinceEpoch;
        if (ms - prevMs > offlineGapThresholdMs) {
          addEmpty5SecPoints(prevMs + stepMs, ms - stepMs);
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
      addEmpty5SecPoints(lastMs + stepMs, endMs);
    }

    return points;
  }

  @override
  Widget build(BuildContext context) {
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
    final bool isDense5Sec =
        winEnd.difference(winStart) <= const Duration(hours: 2);

    // Seluruh titik (termasuk kurva 0 saat belum ada data) tetap berbentuk FlSpot aktif
    // agar kurva 0 tetap bisa disentuh untuk melihat detail waktunya.
    // Titik kecil hanya digambar pada data asli (`hasData == true`).
    final spots = <FlSpot>[];
    final dataSpotsWithDots = <FlSpot>{};
    for (final pt in series) {
      final spot = FlSpot(pt.x, pt.value.clamp(minY, resolvedMaxY));
      spots.add(spot);
      if (pt.hasData) {
        dataSpotsWithDots.add(spot);
      }
    }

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
          lineBarsData: spots.isEmpty
              ? const <LineChartBarData>[]
              : [
                  LineChartBarData(
                    spots: spots,
                    isCurved: false,
                    color: const Color(0xFF111827),
                    barWidth: isDense5Sec ? 1.5 : 1.9,
                    dotData: FlDotData(
                      show: dataSpotsWithDots.isNotEmpty,
                      checkToShowDot: (spot, _) =>
                          dataSpotsWithDots.contains(spot),
                      getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                        radius: isDense5Sec ? 1.5 : 2.1,
                        color: const Color(0xFF111827),
                        strokeWidth: isDense5Sec ? 0.4 : 0.8,
                        strokeColor: Colors.white,
                      ),
                    ),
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
