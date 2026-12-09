import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../providers/fire_system_provider.dart';
import '../services/report_export_service.dart';

/// Kartu Export Report (CSV) pada halaman Setting:
/// - Memilih jenis data (`Data Sensor` atau `Riwayat Kejadian`)
/// - Memilih rentang waktu (preset 1 Jam / 24 Jam / 7 Hari / 30 Hari atau Kustom)
/// - Memilih kolom data apa saja yang diambil
/// - Mengambil data dari Supabase (atau data lokal saat Simulation Mode) dan mengunduh CSV
class ReportExportCard extends ConsumerStatefulWidget {
  const ReportExportCard({super.key});

  @override
  ConsumerState<ReportExportCard> createState() => _ReportExportCardState();
}

class _ReportExportCardState extends ConsumerState<ReportExportCard> {
  ReportDataType _dataType = ReportDataType.sensorReadings;
  ReportRangePreset _rangePreset = ReportRangePreset.oneDay;

  DateTime _startDate = DateTime.now().subtract(const Duration(days: 1));
  TimeOfDay _startTime = const TimeOfDay(hour: 0, minute: 0);
  DateTime _endDate = DateTime.now();
  TimeOfDay _endTime = const TimeOfDay(hour: 23, minute: 59);

  final Set<ReportSensorField> _selectedSensorFields = Set<ReportSensorField>.of(
    ReportSensorField.values,
  );
  final Set<ReportEventField> _selectedEventFields = Set<ReportEventField>.of(
    ReportEventField.values,
  );

  bool _isExporting = false;
  String? _progressText;

  DateTime _combine(DateTime date, TimeOfDay time) {
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  String _formatTod(TimeOfDay tod) {
    return '${tod.hour.toString().padLeft(2, '0')}:${tod.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _pickStartDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startDate,
      firstDate: DateTime(2025),
      lastDate: DateTime(2028),
    );
    if (picked != null) {
      setState(() {
        _startDate = picked;
        _rangePreset = ReportRangePreset.custom;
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
        _rangePreset = ReportRangePreset.custom;
      });
    }
  }

  Future<void> _pickEndDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _endDate,
      firstDate: DateTime(2025),
      lastDate: DateTime(2028),
    );
    if (picked != null) {
      setState(() {
        _endDate = picked;
        _rangePreset = ReportRangePreset.custom;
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
        _rangePreset = ReportRangePreset.custom;
      });
    }
  }

  bool get _allCurrentFieldsSelected {
    if (_dataType == ReportDataType.sensorReadings) {
      return _selectedSensorFields.length == ReportSensorField.values.length;
    }
    return _selectedEventFields.length == ReportEventField.values.length;
  }

  void _toggleSelectAllFields() {
    setState(() {
      if (_dataType == ReportDataType.sensorReadings) {
        if (_allCurrentFieldsSelected) {
          _selectedSensorFields.clear();
        } else {
          _selectedSensorFields.addAll(ReportSensorField.values);
        }
      } else {
        if (_allCurrentFieldsSelected) {
          _selectedEventFields.clear();
        } else {
          _selectedEventFields.addAll(ReportEventField.values);
        }
      }
    });
  }

  Future<void> _handleDownloadCsv() async {
    if (_isExporting) return;

    final state = ref.read(fireSystemProvider);
    final (start, end) = ReportExportService.resolveRange(
      preset: _rangePreset,
      customStart: _combine(_startDate, _startTime),
      customEnd: _combine(_endDate, _endTime),
    );

    setState(() {
      _isExporting = true;
      _progressText = 'Menyiapkan unduhan...';
    });

    try {
      final result = await ReportExportService.instance.exportReport(
        state: state,
        dataType: _dataType,
        start: start,
        end: end,
        sensorFields: Set<ReportSensorField>.of(_selectedSensorFields),
        eventFields: Set<ReportEventField>.of(_selectedEventFields),
        onProgress: (msg) {
          if (mounted) {
            setState(() => _progressText = msg);
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _isExporting = false;
        _progressText = null;
      });
      _showResultPopup(result: result);
    } catch (e) {
      if (!mounted) return;
      final rawMsg = e.toString();
      final cleanMsg = rawMsg.startsWith('Exception: ')
          ? rawMsg.substring('Exception: '.length)
          : rawMsg;
      setState(() {
        _isExporting = false;
        _progressText = null;
      });
      _showErrorPopup(message: cleanMsg);
    }
  }

  void _showResultPopup({required ReportExportResult result}) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Tutup Hasil Export Report',
      barrierColor: Colors.black.withValues(alpha: 0.44),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (dialogContext, _, _) {
        const accent = Color(0xFF16A34A);
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 330,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FBFF),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.borderSlate, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.navyDark.withValues(alpha: 0.24),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: accent.withValues(alpha: 0.45),
                        width: 1.6,
                      ),
                    ),
                    child: const Icon(
                      Icons.download_done_rounded,
                      color: accent,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Report CSV Berhasil Diunduh',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.navyDark,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _popupDetailRow('File', result.fileName),
                        const SizedBox(height: 4),
                        _popupDetailRow('Jumlah Baris', '${result.rowCount} data'),
                        const SizedBox(height: 4),
                        _popupDetailRow('Lokasi', result.savedPath),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (result.canShare) ...[
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.navyDark,
                              side: const BorderSide(
                                color: AppTheme.borderSlate,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: () {
                              ReportExportService.instance.shareSavedReport(
                                result,
                              );
                            },
                            icon: const Icon(Icons.share_rounded, size: 16),
                            label: const Text(
                              'Bagikan',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.navyDark,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: () => Navigator.of(dialogContext).pop(),
                          child: const Text(
                            'Selesai',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  void _showErrorPopup({required String message}) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Tutup Peringatan Report',
      barrierColor: Colors.black.withValues(alpha: 0.44),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (dialogContext, _, _) {
        const accent = Color(0xFFDC2626);
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 315,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FBFF),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.borderSlate, width: 1.2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: accent.withValues(alpha: 0.45),
                        width: 1.5,
                      ),
                    ),
                    child: const Icon(
                      Icons.priority_high_rounded,
                      color: accent,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Gagal Mengunduh Report',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.navyDark,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.navyDark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text(
                        'Mengerti',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _popupDetailRow(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF64748B),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 11.8,
            fontWeight: FontWeight.w800,
            color: AppTheme.navyDark,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final device = state.activeDevice;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.panelBoxDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.file_download_outlined,
                size: 20,
                color: AppTheme.navyDark,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Export Report (CSV)',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.navyDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Unduh rekaman data ${device.name} dari database dalam format CSV.',
            style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 12),

          // 1. Pilihan Jenis Data (Data Sensor vs Riwayat Kejadian)
          const Text(
            'Jenis Laporan',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppTheme.navyDark,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: ReportDataType.values.map((type) {
              final selected = _dataType == type;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: type == ReportDataType.sensorReadings ? 8 : 0,
                  ),
                  child: GestureDetector(
                    onTap: _isExporting
                        ? null
                        : () => setState(() => _dataType = type),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppTheme.navyDark
                            : Colors.white.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? AppTheme.navyDark
                              : const Color(0xFF94A3B8),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            type == ReportDataType.sensorReadings
                                ? Icons.sensors_rounded
                                : Icons.history_rounded,
                            size: 15,
                            color: selected ? Colors.white : AppTheme.navyDark,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              type.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.8,
                                fontWeight: FontWeight.w800,
                                color: selected
                                    ? Colors.white
                                    : AppTheme.navyDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),

          // 2. Pilihan Rentang Data (1 baris penuh, lebar & tinggi seragam)
          const Text(
            'Rentang Data',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppTheme.navyDark,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (int i = 0; i < ReportRangePreset.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 5),
                Expanded(
                  child: _RangePresetBox(
                    label: ReportRangePreset.values[i].label,
                    active: _rangePreset == ReportRangePreset.values[i],
                    onTap: _isExporting
                        ? null
                        : () => setState(
                            () => _rangePreset = ReportRangePreset.values[i],
                          ),
                  ),
                ),
              ],
            ],
          ),

          // Rentang tanggal & jam kustom
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: _rangePreset != ReportRangePreset.custom
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: const Color(0xFF94A3B8)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Waktu Mulai',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF475569),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: _ReportPickerButton(
                                  icon: Icons.calendar_today_rounded,
                                  label: AppFormatters.dateShortId(_startDate),
                                  onTap: _isExporting ? null : _pickStartDate,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 3,
                                child: _ReportPickerButton(
                                  icon: Icons.schedule_rounded,
                                  label: _formatTod(_startTime),
                                  onTap: _isExporting ? null : _pickStartTime,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Waktu Selesai',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF475569),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: _ReportPickerButton(
                                  icon: Icons.calendar_today_rounded,
                                  label: AppFormatters.dateShortId(_endDate),
                                  onTap: _isExporting ? null : _pickEndDate,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                flex: 3,
                                child: _ReportPickerButton(
                                  icon: Icons.schedule_rounded,
                                  label: _formatTod(_endTime),
                                  onTap: _isExporting ? null : _pickEndTime,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 12),

          // 3. Pilihan Kolom Data yang Diambil
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Data yang Diambil',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.navyDark,
                ),
              ),
              GestureDetector(
                onTap: _isExporting ? null : _toggleSelectAllFields,
                child: Text(
                  _allCurrentFieldsSelected ? 'Hapus Semua' : 'Pilih Semua',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF2563EB),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (_dataType == ReportDataType.sensorReadings)
            _buildUniformFieldGrid(
              items: ReportSensorField.values
                  .map(
                    (field) => _SelectableFieldChip(
                      label: field.label,
                      selected: _selectedSensorFields.contains(field),
                      onTap: _isExporting
                          ? null
                          : () {
                              setState(() {
                                if (_selectedSensorFields.contains(field)) {
                                  _selectedSensorFields.remove(field);
                                } else {
                                  _selectedSensorFields.add(field);
                                }
                              });
                            },
                    ),
                  )
                  .toList(),
            )
          else
            _buildUniformFieldGrid(
              items: ReportEventField.values
                  .map(
                    (field) => _SelectableFieldChip(
                      label: field.label,
                      selected: _selectedEventFields.contains(field),
                      onTap: _isExporting
                          ? null
                          : () {
                              setState(() {
                                if (_selectedEventFields.contains(field)) {
                                  _selectedEventFields.remove(field);
                                } else {
                                  _selectedEventFields.add(field);
                                }
                              });
                            },
                    ),
                  )
                  .toList(),
            ),
          const SizedBox(height: 14),

          // 4. Tombol Unduh CSV
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF15803D),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 13,
                ),
                minimumSize: const Size(0, 46),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _isExporting ? null : _handleDownloadCsv,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_isExporting)
                    const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  else
                    const Icon(Icons.download_rounded, size: 19),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _isExporting
                          ? (_progressText ?? 'Mengunduh...')
                          : 'Download Report (CSV)',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _buildUniformFieldGrid({required List<Widget> items}) {
    final rows = <Widget>[];
    for (int i = 0; i < items.length; i += 2) {
      if (i > 0) rows.add(const SizedBox(height: 7));
      final bool hasSecond = i + 1 < items.length;
      rows.add(
        Row(
          children: [
            Expanded(child: items[i]),
            if (hasSecond) ...[
              const SizedBox(width: 7),
              Expanded(child: items[i + 1]),
            ],
          ],
        ),
      );
    }
    return Column(children: rows);
  }
}

class _RangePresetBox extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _RangePresetBox({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: active
              ? AppTheme.navyDark
              : Colors.white.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: active ? AppTheme.navyDark : const Color(0xFF94A3B8),
          ),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 11.2,
                fontWeight: FontWeight.w800,
                color: active ? Colors.white : AppTheme.navyDark,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportPickerButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _ReportPickerButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: AppTheme.borderSlate, width: 1.0),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 13.5, color: AppTheme.navyDark),
            const SizedBox(width: 5),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.navyDark,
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

class _SelectableFieldChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const _SelectableFieldChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFDCFCE7)
              : Colors.white.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: selected
                ? const Color(0xFF15803D)
                : const Color(0xFF94A3B8),
            width: selected ? 1.2 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 16,
              color: selected
                  ? const Color(0xFF15803D)
                  : const Color(0xFF64748B),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: selected
                        ? const Color(0xFF14532D)
                        : const Color(0xFF334155),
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
