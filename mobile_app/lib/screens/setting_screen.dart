import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';
import '../providers/fire_system_provider.dart';
import '../services/push_notification_service.dart';
import '../widgets/report_export_card.dart';
import '../widgets/state_banners.dart';
import '../widgets/status_badge.dart';

/// Halaman Setting: hanya berisi Informasi Status Perangkat & Pengaturan Ambang Tiap Sensor.
class SettingScreen extends ConsumerStatefulWidget {
  const SettingScreen({super.key});

  @override
  ConsumerState<SettingScreen> createState() => _SettingScreenState();
}

class _SettingScreenState extends ConsumerState<SettingScreen> {
  late TextEditingController _flameAlertPctCtrl;
  late TextEditingController _flameIdleVoltCtrl;
  late TextEditingController _smokeAlertPctCtrl;
  late TextEditingController _smokeBaselineVoltCtrl;
  late TextEditingController _tempBaselineCtrl;
  late TextEditingController _tempAlertCtrl;
  late TextEditingController _tempRorCtrl;
  late TextEditingController _humMinCtrl;
  late TextEditingController _humMaxCtrl;

  String? _loadedDeviceId;

  @override
  void initState() {
    super.initState();
    _flameAlertPctCtrl = TextEditingController();
    _flameIdleVoltCtrl = TextEditingController();
    _smokeAlertPctCtrl = TextEditingController();
    _smokeBaselineVoltCtrl = TextEditingController();
    _tempBaselineCtrl = TextEditingController();
    _tempAlertCtrl = TextEditingController();
    _tempRorCtrl = TextEditingController();
    _humMinCtrl = TextEditingController();
    _humMaxCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _flameAlertPctCtrl.dispose();
    _flameIdleVoltCtrl.dispose();
    _smokeAlertPctCtrl.dispose();
    _smokeBaselineVoltCtrl.dispose();
    _tempBaselineCtrl.dispose();
    _tempAlertCtrl.dispose();
    _tempRorCtrl.dispose();
    _humMinCtrl.dispose();
    _humMaxCtrl.dispose();
    super.dispose();
  }

  void _populateFields(FireDevice device) {
    final t = device.thresholds;
    _loadedDeviceId = device.id;
    _flameAlertPctCtrl.text = t.flameAlertPercent.toStringAsFixed(0);
    _flameIdleVoltCtrl.text = t.flameIdleVolt.toStringAsFixed(2);
    _smokeAlertPctCtrl.text = t.smokeAlertPercent.toStringAsFixed(0);
    _smokeBaselineVoltCtrl.text = t.smokeBaselineVolt.toStringAsFixed(2);
    _tempBaselineCtrl.text = t.tempBaselineC.toStringAsFixed(1);
    _tempAlertCtrl.text = t.tempAlertC.toStringAsFixed(1);
    _tempRorCtrl.text = t.tempRateOfRiseLimit.toStringAsFixed(1);
    _humMinCtrl.text = t.humidityMinPercent.toStringAsFixed(0);
    _humMaxCtrl.text = t.humidityMaxPercent.toStringAsFixed(0);
  }

  double? _parseNum(TextEditingController ctrl) {
    return double.tryParse(ctrl.text.trim().replaceAll(',', '.'));
  }

  void _showConfigPopup({
    required bool isSuccess,
    required String title,
    required String message,
  }) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Tutup Pop-up Konfigurasi',
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (dialogContext, _, _) {
        final Color accent = isSuccess
            ? const Color(0xFF16A34A)
            : const Color(0xFFDC2626);
        final IconData iconData = isSuccess
            ? Icons.check_rounded
            : Icons.priority_high_rounded;

        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 320,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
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
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0.4, end: 1.0),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.elasticOut,
                    builder: (context, scale, child) {
                      return Transform.scale(scale: scale, child: child);
                    },
                    child: Container(
                      width: 58,
                      height: 58,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                          width: 1.6,
                        ),
                      ),
                      child: Icon(iconData, color: accent, size: 32),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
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
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.navyDark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      child: const Text(
                        'Mengerti',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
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
            scale: Tween<double>(begin: 0.85, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _saveThresholds() async {
    final flamePct = _parseNum(_flameAlertPctCtrl);
    final flameIdle = _parseNum(_flameIdleVoltCtrl);
    final smokePct = _parseNum(_smokeAlertPctCtrl);
    final smokeBase = _parseNum(_smokeBaselineVoltCtrl);
    final tempBase = _parseNum(_tempBaselineCtrl);
    final tempAlert = _parseNum(_tempAlertCtrl);
    final tempRor = _parseNum(_tempRorCtrl);
    final humMin = _parseNum(_humMinCtrl);
    final humMax = _parseNum(_humMaxCtrl);

    if ([
      flamePct,
      flameIdle,
      smokePct,
      smokeBase,
      tempBase,
      tempAlert,
      tempRor,
      humMin,
      humMax,
    ].contains(null)) {
      _showConfigPopup(
        isSuccess: false,
        title: 'Input Belum Valid',
        message:
            'Pastikan seluruh kolom ambang batas sensor diisi angka yang benar.',
      );
      return;
    }

    final updated = SensorThresholds(
      flameAlertPercent: flamePct!.clamp(5.0, 95.0),
      flameIdleVolt: flameIdle!.clamp(1.0, 5.0),
      smokeAlertPercent: smokePct!.clamp(5.0, 95.0),
      smokeBaselineVolt: smokeBase!.clamp(0.1, 4.5),
      tempBaselineC: tempBase!.clamp(15.0, 75.0),
      tempAlertC: tempAlert!.clamp(25.0, 85.0),
      tempRateOfRiseLimit: tempRor!.clamp(1.0, 30.0),
      humidityMinPercent: humMin!.clamp(5.0, 80.0),
      humidityMaxPercent: humMax!.clamp(30.0, 99.0),
    );

    final deviceName = ref.read(fireSystemProvider).activeDevice.name;
    FocusScope.of(context).unfocus();
    final err = await ref
        .read(fireSystemProvider.notifier)
        .updateThresholds(updated);

    if (!mounted) return;
    if (err != null) {
      _showConfigPopup(
        isSuccess: false,
        title: 'Gagal Menyimpan',
        message: err,
      );
      return;
    }

    _showConfigPopup(
      isSuccess: true,
      title: 'Konfigurasi Tersimpan',
      message:
          'Ambang batas keempat sensor untuk $deviceName berhasil diperbarui.',
    );
  }

  Future<void> _resetDefaults() async {
    FocusScope.of(context).unfocus();
    final err = await ref
        .read(fireSystemProvider.notifier)
        .resetThresholdsToDefault();
    if (!mounted) return;

    final device = ref.read(fireSystemProvider).activeDevice;
    _populateFields(device);

    if (err != null) {
      _showConfigPopup(
        isSuccess: false,
        title: 'Gagal Mereset',
        message: err,
      );
      return;
    }

    _showConfigPopup(
      isSuccess: true,
      title: 'Konfigurasi Direset',
      message:
          'Seluruh ambang batas sensor pada ${device.name} dikembalikan ke nilai bawaan.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final notifier = ref.read(fireSystemProvider.notifier);
    final device = state.activeDevice;

    if (_loadedDeviceId != device.id) {
      _populateFields(device);
    }

    return RefreshIndicator(
      color: AppTheme.navyDark,
      onRefresh: notifier.refreshConnection,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.hasNoInternet ||
                device.status == SystemStatus.offline) ...[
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
                height: 320,
                decoration: AppTheme.panelBoxDecoration(radius: 16),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: AppTheme.navyDark),
                      SizedBox(height: 12),
                      Text(
                        'Memuat pengaturan perangkat...',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.navyDark,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
            // 1. Kartu Informasi Status Perangkat
            Container(
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.panelBoxDecoration(radius: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.developer_board_rounded,
                        size: 20,
                        color: AppTheme.navyDark,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Informasi Status Perangkat',
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.navyDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  _InfoRow(label: 'Nama Panel', value: device.name),
                  _InfoRow(label: 'Kode Perangkat', value: device.deviceCode),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Status Sistem',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        StatusBadge(status: device.status),
                      ],
                    ),
                  ),
                  _InfoRow(
                    label: 'Penguncian Alarm (Latch)',
                    value: device.isLatched
                        ? 'Terkunci (Aktif)'
                        : 'Tidak Terkunci',
                  ),
                  _InfoRow(
                    label: 'Komunikasi Terakhir',
                    value: device.lastSeenAt != null
                        ? AppFormatters.dateTimeShortId(device.lastSeenAt!)
                        : 'Belum pernah',
                  ),
                  _InfoRow(
                    label: 'Sumber Data',
                    value: state.isUsingDummyMode
                        ? 'Simulation Mode (5 dtk)'
                        : 'Supabase Realtime (5 dtk)',
                  ),
                  ValueListenableBuilder<String>(
                    valueListenable:
                        PushNotificationService.instance.statusNotifier,
                    builder: (context, fcmStatus, _) {
                      return _InfoRow(
                        label: 'Push Notification',
                        value: fcmStatus,
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 2. Kartu Export Report (CSV)
            const ReportExportCard(),
            const SizedBox(height: 12),

          // 3. Kartu Pengaturan Ambang Setiap Sensor
          Container(
            padding: const EdgeInsets.all(14),
            decoration: AppTheme.panelBoxDecoration(radius: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 20, color: AppTheme.navyDark),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pengaturan Ambang Sensor',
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
                  'Atur batas ambang tiap sensor untuk ${device.name}.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 14),

                _SensorSettingGroup(
                  badgeTitle: 'FLAME (SEN-0004)',
                  badgeColor: const Color(0xFF7F1D1D),
                  helperText:
                      'Pemicu aktif saat intensitas ≥ ambang % (tegangan AO turun ≤ ${device.thresholds.flameTriggerVolt.toStringAsFixed(2)} V).',
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _ThresholdField(
                            label: 'Ambang Api (%)',
                            controller: _flameAlertPctCtrl,
                            suffix: '%',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ThresholdField(
                            label: 'Tegangan Idle (V)',
                            controller: _flameIdleVoltCtrl,
                            suffix: 'V',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                _SensorSettingGroup(
                  badgeTitle: 'SMOKE (MQ-2)',
                  badgeColor: const Color(0xFF786A12),
                  helperText:
                      'Pemicu aktif saat asap ≥ ambang % (tegangan AO naik ≥ ${device.thresholds.smokeTriggerVolt.toStringAsFixed(2)} V).',
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _ThresholdField(
                            label: 'Ambang Asap (%)',
                            controller: _smokeAlertPctCtrl,
                            suffix: '%',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ThresholdField(
                            label: 'Baseline Bersih (V)',
                            controller: _smokeBaselineVoltCtrl,
                            suffix: 'V',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                _SensorSettingGroup(
                  badgeTitle: 'TEMPERATURE (AHT20)',
                  badgeColor: const Color(0xFF191266),
                  helperText:
                      'Pemicu aktif bila suhu melampaui batas maksimum atau naik cepat (rate-of-rise).',
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _ThresholdField(
                            label: 'Baseline (°C)',
                            controller: _tempBaselineCtrl,
                            suffix: '°C',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ThresholdField(
                            label: 'Maksimum (°C)',
                            controller: _tempAlertCtrl,
                            suffix: '°C',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ThresholdField(
                            label: 'Kenaikan',
                            controller: _tempRorCtrl,
                            suffix: '°C/m',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                _SensorSettingGroup(
                  badgeTitle: 'HUMIDITY (AHT20)',
                  badgeColor: const Color(0xFF0F766E),
                  helperText:
                      'Batas rentang kelembapan udara normal di dalam panel.',
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _ThresholdField(
                            label: 'Minimum (%)',
                            controller: _humMinCtrl,
                            suffix: '%',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ThresholdField(
                            label: 'Maksimum (%)',
                            controller: _humMaxCtrl,
                            suffix: '%',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                Row(
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.navyDark,
                        side: const BorderSide(
                          color: AppTheme.borderSlate,
                          width: 1.1,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        minimumSize: const Size(0, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _resetDefaults,
                      child: const Text(
                        'Reset',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.navyDark,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 14,
                          ),
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _saveThresholds,
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.save_rounded, size: 19),
                            SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                'Simpan Konfigurasi',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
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
                const SizedBox(height: 4),
              ],
            ),
          ),
          ],
        ],
      ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF475569),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.navyDark,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SensorSettingGroup extends StatelessWidget {
  final String badgeTitle;
  final Color badgeColor;
  final String helperText;
  final List<Widget> children;

  const _SensorSettingGroup({
    required this.badgeTitle,
    required this.badgeColor,
    required this.helperText,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF94A3B8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              badgeTitle,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            helperText,
            style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

class _ThresholdField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String suffix;

  const _ThresholdField({
    required this.label,
    required this.controller,
    required this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppTheme.navyDark,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11.5),
        suffixText: suffix,
      ),
    );
  }
}
