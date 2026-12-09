import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_reading.dart';
import '../providers/fire_system_provider.dart';
import '../widgets/state_banners.dart';
import '../widgets/trendline_chart_card.dart';

class TrendlineScreen extends ConsumerStatefulWidget {
  const TrendlineScreen({super.key});

  @override
  ConsumerState<TrendlineScreen> createState() => _TrendlineScreenState();
}

class _TrendlineScreenState extends ConsumerState<TrendlineScreen> {
  SensorMetric _selectedMetric = SensorMetric.temperature;
  TrendRangePreset _selectedRange = TrendRangePreset.oneHour;

  // Fitur Pemilihan Rentang Waktu spesifik (Tanggal & Jam Mulai - Selesai)
  bool _useTimeFilter = false;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _startTime = const TimeOfDay(hour: 0, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 23, minute: 59);

  // Fitur Pemilihan Batas Atas Sumbu Y & Auto berdasarkan data
  bool _autoScaleY = true;
  double _manualMaxY = 100.0;
  late final TextEditingController _maxYCtrl;

  @override
  void initState() {
    super.initState();
    _maxYCtrl = TextEditingController(text: '100');
  }

  @override
  void dispose() {
    _maxYCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2025),
      lastDate: DateTime(2028),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _useTimeFilter = true;
      });
    }
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked != null) {
      setState(() {
        _startTime = picked;
        _useTimeFilter = true;
      });
    }
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _endTime,
    );
    if (picked != null) {
      setState(() {
        _endTime = picked;
        _useTimeFilter = true;
      });
    }
  }

  String _formatTod(TimeOfDay tod) {
    return '${tod.hour.toString().padLeft(2, '0')}:${tod.minute.toString().padLeft(2, '0')}';
  }

  void _applyManualMaxY(String raw) {
    final parsed = double.tryParse(raw.trim().replaceAll(',', '.'));
    if (parsed != null && parsed >= 10) {
      setState(() {
        _manualMaxY = parsed.clamp(10.0, 500.0);
        _autoScaleY = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final notifier = ref.read(fireSystemProvider.notifier);
    final device = state.activeDevice;
    final thresholds = device.thresholds;

    final DateTime? customStart = _useTimeFilter
        ? DateTime(
            _selectedDate.year,
            _selectedDate.month,
            _selectedDate.day,
            _startTime.hour,
            _startTime.minute,
          )
        : null;
    final DateTime? customEnd = _useTimeFilter
        ? DateTime(
            _selectedDate.year,
            _selectedDate.month,
            _selectedDate.day,
            _endTime.hour,
            _endTime.minute,
          )
        : null;

    final activeReadings = _useTimeFilter
        ? state.readingsForCustomWindow(customStart!, customEnd!)
        : state.readingsForPreset(_selectedRange);

    final (winStart, winEnd, _) = TrendlinePlotArea.resolveWindow(
      readings: activeReadings,
      preset: _selectedRange,
      customStart: customStart,
      customEnd: customEnd,
    );
    final resampled = TrendlinePlotArea.buildResampledSeries(
      readings: activeReadings,
      metric: _selectedMetric,
      thresholds: thresholds,
      windowStart: winStart,
      windowEnd: winEnd,
    );
    final activeValues = resampled
        .where((p) => p.hasData)
        .map((p) => p.value)
        .toList();

    final double minVal = activeValues.isEmpty ? 0 : activeValues.reduce(min);
    final double maxVal = activeValues.isEmpty ? 0 : activeValues.reduce(max);
    final double avgVal = activeValues.isEmpty
        ? 0
        : activeValues.reduce((a, b) => a + b) / activeValues.length;
    final double computedAutoMax = TrendlinePlotArea.computeAutoMaxY(
      activeValues,
      _selectedMetric,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.hasNoInternet || device.status == SystemStatus.offline) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SystemConditionBanners(
                hasNoInternet: state.hasNoInternet,
                deviceStatus: device.status,
                lastSeenAt: device.lastSeenAt,
                activeAlarmEvent: null,
                onRefreshInternet: notifier.refreshConnection,
              ),
            ),
            const SizedBox(height: 10),
          ],

          if (state.hasNoInternet)
            const OfflineOnlyIndicatorCard()
          else if (state.isLoading)
            Container(
              height: 300,
              decoration: AppTheme.panelBoxDecoration(radius: 16),
              child: const Center(child: CircularProgressIndicator()),
            )
          else if (state.isEmptyState)
            Container(
              decoration: AppTheme.panelBoxDecoration(radius: 16),
              child: ScreenStatePlaceholder(
                icon: Icons.timeline_rounded,
                title: 'Data Trendline Kosong',
                message: 'Belum ada riwayat pembacaan berkala dari perangkat.',
                actionLabel: 'Muat Data Simulasi',
                onAction: () => notifier.setEmptyState(false),
              ),
            )
          else ...[
            // 1. Kotak Pilihan Parameter 2 Atas & 2 Bawah (Berdampingan dalam 1 Kotak)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: AppTheme.panelBoxDecoration(radius: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Pilih Parameter Trendline',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.navyDark,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _MetricGridTile(
                          metric: SensorMetric.temperature,
                          icon: Icons.thermostat_rounded,
                          accentColor: const Color(0xFF191266),
                          selected: _selectedMetric == SensorMetric.temperature,
                          onTap: () => setState(
                            () => _selectedMetric = SensorMetric.temperature,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MetricGridTile(
                          metric: SensorMetric.flame,
                          icon: Icons.local_fire_department_rounded,
                          accentColor: const Color(0xFF7F1D1D),
                          selected: _selectedMetric == SensorMetric.flame,
                          onTap: () => setState(
                            () => _selectedMetric = SensorMetric.flame,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _MetricGridTile(
                          metric: SensorMetric.smoke,
                          icon: Icons.cloud_rounded,
                          accentColor: const Color(0xFF786A12),
                          selected: _selectedMetric == SensorMetric.smoke,
                          onTap: () => setState(
                            () => _selectedMetric = SensorMetric.smoke,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MetricGridTile(
                          metric: SensorMetric.humidity,
                          icon: Icons.water_drop_rounded,
                          accentColor: const Color(0xFF0F766E),
                          selected: _selectedMetric == SensorMetric.humidity,
                          onTap: () => setState(
                            () => _selectedMetric = SensorMetric.humidity,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 2. Kotak Pemilihan Rentang Waktu & Pemilihan Batas Atas / Auto
            Container(
              padding: const EdgeInsets.all(12),
              decoration: AppTheme.panelBoxDecoration(radius: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // A. Pemilihan Rentang Waktu Spesifik
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Pemilihan Rentang Waktu',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.navyDark,
                        ),
                      ),
                      if (_useTimeFilter)
                        GestureDetector(
                          onTap: () => setState(() => _useTimeFilter = false),
                          child: const Text(
                            'Reset ke Preset',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 5,
                        child: _PickerTileButton(
                          icon: Icons.calendar_today_rounded,
                          label: AppFormatters.dateShortId(_selectedDate),
                          active: _useTimeFilter,
                          onTap: _pickDate,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
                        child: _PickerTileButton(
                          icon: Icons.schedule_rounded,
                          label: _formatTod(_startTime),
                          active: _useTimeFilter,
                          onTap: _pickStartTime,
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '–',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: _PickerTileButton(
                          icon: Icons.schedule_rounded,
                          label: _formatTod(_endTime),
                          active: _useTimeFilter,
                          onTap: _pickEndTime,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 10),

                  // B. Pemilihan Batas Atas Sumbu Y & Mode Auto Berdasarkan Data
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Batas Atas Sumbu Y',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.navyDark,
                          ),
                        ),
                      ),
                      _ScaleModePill(
                        label:
                            'Auto (${computedAutoMax.toInt()} ${_selectedMetric.unit})',
                        selected: _autoScaleY,
                        onTap: () => setState(() => _autoScaleY = true),
                      ),
                      const SizedBox(width: 6),
                      _ScaleModePill(
                        label: 'Manual',
                        selected: !_autoScaleY,
                        onTap: () => setState(() => _autoScaleY = false),
                      ),
                    ],
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: _autoScaleY
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 115,
                                  child: TextField(
                                    controller: _maxYCtrl,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    onSubmitted: _applyManualMaxY,
                                    onChanged: _applyManualMaxY,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.navyDark,
                                    ),
                                    decoration: InputDecoration(
                                      labelText: 'Batas Atas',
                                      suffixText: _selectedMetric.unit,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [50, 80, 100, 150].map((val) {
                                        final active =
                                            !_autoScaleY &&
                                            _manualMaxY.round() == val;
                                        return Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: GestureDetector(
                                            onTap: () {
                                              _maxYCtrl.text = val.toString();
                                              _applyManualMaxY(val.toString());
                                            },
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                milliseconds: 200,
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 7,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: active
                                                    ? AppTheme.navyDark
                                                    : Colors.white.withValues(
                                                        alpha: 0.75,
                                                      ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: AppTheme.borderSlate,
                                                ),
                                              ),
                                              child: Text(
                                                '$val',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: active
                                                      ? Colors.white
                                                      : AppTheme.navyDark,
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 3. Kartu Grafik Trendline Utama (hanya 1 Hour | 1 Day | 1 Month di header)
            TrendlineChartCard(
              metric: _selectedMetric,
              selectedRange: _useTimeFilter ? null : _selectedRange,
              onRangeChanged: (preset) {
                setState(() {
                  _selectedRange = preset;
                  _useTimeFilter = false;
                });
              },
              readings: activeReadings,
              thresholds: thresholds,
              autoScaleY: _autoScaleY,
              customMaxY: _manualMaxY,
              customWindowStart: customStart,
              customWindowEnd: customEnd,
              chartHeight: 225,
            ),
            const SizedBox(height: 10),

            // 4. Ringkasan Statistik Singkat (Min / Rata-rata / Maks)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: AppTheme.panelBoxDecoration(radius: 14),
              child: Row(
                children: [
                  Expanded(
                    child: _StatSummaryItem(
                      title: 'Minimum',
                      value:
                          '${AppFormatters.decimalComma(minVal)} ${_selectedMetric.unit}',
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 30,
                    color: const Color(0xFF94A3B8),
                  ),
                  Expanded(
                    child: _StatSummaryItem(
                      title: 'Rata-rata',
                      value:
                          '${AppFormatters.decimalComma(avgVal)} ${_selectedMetric.unit}',
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 30,
                    color: const Color(0xFF94A3B8),
                  ),
                  Expanded(
                    child: _StatSummaryItem(
                      title: 'Maksimum',
                      value:
                          '${AppFormatters.decimalComma(maxVal)} ${_selectedMetric.unit}',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PickerTileButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _PickerTileButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? AppTheme.navyDark
              : Colors.white.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: AppTheme.borderSlate, width: 1.0),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 13.5,
              color: active ? Colors.white : AppTheme.navyDark,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: active ? Colors.white : AppTheme.navyDark,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScaleModePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScaleModePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.navyDark
              : Colors.white.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppTheme.borderSlate, width: 1.0),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : AppTheme.navyDark,
          ),
        ),
      ),
    );
  }
}

class _MetricGridTile extends StatelessWidget {
  final SensorMetric metric;
  final IconData icon;
  final Color accentColor;
  final bool selected;
  final VoidCallback onTap;

  const _MetricGridTile({
    required this.metric,
    required this.icon,
    required this.accentColor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.navyDark
              : Colors.white.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? AppTheme.navyDark : AppTheme.borderSlate,
            width: selected ? 1.4 : 1.0,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: AppTheme.navyDark.withValues(alpha: 0.18),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withValues(alpha: 0.18)
                    : accentColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Icon(
                icon,
                size: 16,
                color: selected ? Colors.white : accentColor,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 200),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : AppTheme.navyDark,
                ),
                child: Text(metric.labelId, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatSummaryItem extends StatelessWidget {
  final String title;
  final String value;

  const _StatSummaryItem({required this.title, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 3),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          child: Text(
            value,
            key: ValueKey(value),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w900,
              color: AppTheme.navyDark,
            ),
          ),
        ),
      ],
    );
  }
}
