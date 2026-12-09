import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';
import '../models/fire_reading.dart';
import '../providers/fire_system_provider.dart';

/// Menampilkan dialog Force Relay bergaya seragam dengan dialog Acknowledge
/// (header berwarna + 4 kotak data sensor), tanpa kolom Nama Pemeriksa dan Catatan.
Future<bool> showForceRelayPopup(
  BuildContext context, {
  required FireDevice device,
  required FireReading reading,
}) async {
  final bool targetEnable = !device.isRelayOn;
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup Force Relay',
    barrierColor: Colors.black.withValues(alpha: 0.5),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogContext, _, _) {
      return Center(
        child: ForceRelayPopupDialog(
          device: device,
          reading: reading,
          targetEnable: targetEnable,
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
          scale: Tween<double>(begin: 0.9, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );

  final success = result == true;
  if (success && context.mounted) {
    await _showForceRelaySuccessPopup(
      context,
      deviceName: device.name,
      enabled: targetEnable,
    );
  }
  return success;
}

Future<void> _showForceRelaySuccessPopup(
  BuildContext context, {
  required String deviceName,
  required bool enabled,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup Konfirmasi Force Relay',
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogContext, _, _) {
      const Color accent = Color(0xFF16A34A);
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
                  builder: (context, scale, child) =>
                      Transform.scale(scale: scale, child: child),
                  child: Container(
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
                      Icons.verified_rounded,
                      color: accent,
                      size: 30,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  enabled ? 'Force Relay Aktif' : 'Force Relay Dimatikan',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.navyDark,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  enabled
                      ? 'Perintah Force Relay ON pada $deviceName telah dikirim ke perangkat.'
                      : 'Perintah mematikan Relay pada $deviceName telah dikirim ke perangkat.',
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
                      'Selesai',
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

class ForceRelayPopupDialog extends ConsumerStatefulWidget {
  final FireDevice device;
  final FireReading reading;
  final bool targetEnable;

  const ForceRelayPopupDialog({
    super.key,
    required this.device,
    required this.reading,
    required this.targetEnable,
  });

  @override
  ConsumerState<ForceRelayPopupDialog> createState() =>
      _ForceRelayPopupDialogState();
}

class _ForceRelayPopupDialogState extends ConsumerState<ForceRelayPopupDialog> {
  bool _isSubmitting = false;
  String? _errorText;

  Future<void> _handleConfirm() async {
    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final err = await ref
        .read(fireSystemProvider.notifier)
        .setForceRelay(widget.targetEnable);

    if (!mounted) return;
    if (err != null) {
      setState(() {
        _isSubmitting = false;
        _errorText = err;
      });
      return;
    }

    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final device = widget.device;
    final reading = widget.reading;
    final t = device.thresholds;
    final flamePct = t.flameVoltToPercent(reading.flameVoltage);
    final smokePct = t.smokeVoltToPercent(reading.smokeVoltage);
    final bool enable = widget.targetEnable;

    final LinearGradient headerGradient = enable
        ? SystemStatus.kebakaran.statusBoxGradient
        : const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF334155), Color(0xFF1B2338)],
          );
    final Color actionColor = enable
        ? SystemStatus.kebakaran.primaryColor
        : AppTheme.navyDark;
    final IconData actionIcon = enable
        ? Icons.bolt_rounded
        : Icons.power_settings_new_rounded;

    final size = MediaQuery.sizeOf(context);
    final double dialogWidth = (size.width - 32).clamp(285.0, 375.0);

    return Material(
      color: Colors.transparent,
      child: SingleChildScrollView(
        child: Container(
          width: dialogWidth,
          margin: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FBFF),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.borderSlate, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: AppTheme.navyDark.withValues(alpha: 0.28),
                blurRadius: 26,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header seragam dengan dialog Acknowledge
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 13),
                decoration: BoxDecoration(
                  gradient: headerGradient,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(18.5),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(actionIcon, color: Colors.white, size: 21),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Force Relay',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            device.name,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.92),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _isSubmitting
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 4 kotak data sensor terkini (2x2) seperti Acknowledge
                    Row(
                      children: [
                        Expanded(
                          child: _RelaySensorBox(
                            title: 'FLAME',
                            badgeColor: const Color(0xFF7F1D1D),
                            mainValue: '${flamePct.toStringAsFixed(0)}%',
                            subValue:
                                '${AppFormatters.decimalComma(reading.flameVoltage, digits: 2)} V',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _RelaySensorBox(
                            title: 'SMOKE',
                            badgeColor: const Color(0xFF786A12),
                            mainValue: '${smokePct.toStringAsFixed(0)}%',
                            subValue:
                                '${AppFormatters.decimalComma(reading.smokeVoltage, digits: 2)} V',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _RelaySensorBox(
                            title: 'TEMP',
                            badgeColor: const Color(0xFF191266),
                            mainValue:
                                '${AppFormatters.decimalComma(reading.temperature, digits: 1)} °C',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _RelaySensorBox(
                            title: 'HUMIDITY',
                            badgeColor: const Color(0xFF0F766E),
                            mainValue: '${reading.humidity.toStringAsFixed(0)}%',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Ringkasan aksi Force Relay (tanpa input nama & catatan)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: enable
                            ? const Color(0xFFFEF2F2)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: enable
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            actionIcon,
                            size: 18,
                            color: actionColor,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              enable
                                  ? 'Aktifkan paksa Relay (ON) pada ${device.name}?'
                                  : 'Matikan Force Relay (OFF) pada ${device.name}?',
                              style: TextStyle(
                                fontSize: 12.2,
                                fontWeight: FontWeight.w700,
                                color: enable
                                    ? const Color(0xFF991B1B)
                                    : AppTheme.navyDark,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (_errorText != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: const Color(0xFFFCA5A5)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 16,
                              color: Color(0xFFB91C1C),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                _errorText!,
                                style: const TextStyle(
                                  color: Color(0xFF991B1B),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),
                    Row(
                      children: [
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.navyDark,
                            side: const BorderSide(
                              color: AppTheme.borderSlate,
                              width: 1.05,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11),
                            ),
                          ),
                          onPressed: _isSubmitting
                              ? null
                              : () => Navigator.of(context).pop(false),
                          child: const Text(
                            'Batal',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: actionColor,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(11),
                              ),
                            ),
                            onPressed: _isSubmitting ? null : _handleConfirm,
                            icon: _isSubmitting
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Icon(actionIcon, size: 18),
                            label: Text(
                              _isSubmitting
                                  ? 'Mengirim...'
                                  : (enable
                                        ? 'Force Relay ON'
                                        : 'Matikan Relay'),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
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
            ],
          ),
        ),
      ),
    );
  }
}

class _RelaySensorBox extends StatelessWidget {
  final String title;
  final Color badgeColor;
  final String mainValue;
  final String? subValue;

  const _RelaySensorBox({
    required this.title,
    required this.badgeColor,
    required this.mainValue,
    this.subValue,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: AppTheme.borderSlate.withValues(alpha: 0.45),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    mainValue,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                      height: 1.1,
                    ),
                  ),
                ),
              ),
              if (subValue != null) ...[
                const SizedBox(width: 6),
                Text(
                  subValue!,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
