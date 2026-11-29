import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_event.dart';

/// Deretan banner kondisi global:
/// - Saat tanpa internet: menampilkan "Koneksi internet tidak tersedia" + menu Refresh di kanan
/// - Saat perangkat ESP32 OFFLINE (>60 dtk, internet tersedia)
/// - Saat alarm aktif di Dashboard: "Alarm Kebakaran" / "Peringatan Waspada" + kotak Acknowledge di kanan
class SystemConditionBanners extends StatelessWidget {
  final bool hasNoInternet;
  final SystemStatus deviceStatus;
  final DateTime? lastSeenAt;
  final DateTime? now;
  final FireEvent? activeAlarmEvent;
  final VoidCallback? onOpenActiveAlarm;
  final VoidCallback? onRefreshInternet;

  const SystemConditionBanners({
    super.key,
    required this.hasNoInternet,
    required this.deviceStatus,
    required this.lastSeenAt,
    this.now,
    required this.activeAlarmEvent,
    this.onOpenActiveAlarm,
    this.onRefreshInternet,
  });

  String _alarmBannerTitle(SystemStatus status) {
    switch (status) {
      case SystemStatus.kebakaran:
        return 'Alarm Kebakaran';
      case SystemStatus.waspada:
        return 'Peringatan Waspada';
      case SystemStatus.fault:
        return 'Gangguan Sensor';
      case SystemStatus.normal:
      case SystemStatus.offline:
        return status.label;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (hasNoInternet) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        color: const Color(0xFFFEF3C7),
        child: Row(
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 18,
              color: Color(0xFF92400E),
            ),
            const SizedBox(width: 9),
            const Expanded(
              child: Text(
                'Koneksi internet tidak tersedia',
                style: TextStyle(
                  color: Color(0xFF92400E),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (onRefreshInternet != null) ...[
              const SizedBox(width: 8),
              TextButton.icon(
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xFF92400E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: onRefreshInternet,
                icon: const Icon(Icons.refresh_rounded, size: 15),
                label: const Text(
                  'Refresh',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        if (deviceStatus == SystemStatus.offline)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFFE2E8F0),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 19,
                  color: Color(0xFF334155),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'ESP32 OFFLINE',
                        style: TextStyle(
                          color: Color(0xFF0F172A),
                          fontSize: 12.8,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppFormatters.lastUpdateLabel(lastSeenAt, now: now),
                        style: const TextStyle(
                          color: Color(0xFF334155),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (activeAlarmEvent != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            color: activeAlarmEvent!.newStatus.primaryColor,
            child: Row(
              children: [
                Icon(
                  activeAlarmEvent!.newStatus.icon,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _alarmBannerTitle(activeAlarmEvent!.newStatus),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (onOpenActiveAlarm != null &&
                    (activeAlarmEvent!.newStatus == SystemStatus.kebakaran ||
                        activeAlarmEvent!.newStatus ==
                            SystemStatus.waspada)) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: activeAlarmEvent!.newStatus.primaryColor,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: onOpenActiveAlarm,
                    child: const Text(
                      'Acknowledge',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Kartu yang hanya menampilkan indikator OFFLINE (tanpa menampilkan data terakhir)
/// ketika koneksi internet tidak tersedia.
class OfflineOnlyIndicatorCard extends StatelessWidget {
  const OfflineOnlyIndicatorCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.panelBoxDecoration(radius: 16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 12),
        decoration: BoxDecoration(
          gradient: SystemStatus.offline.statusBoxGradient,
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
            Icon(SystemStatus.offline.icon, size: 20, color: Colors.white),
            const SizedBox(width: 8),
            Text(
              SystemStatus.offline.label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.6,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tampilan seragam untuk kondisi Loading atau Data Kosong.
class ScreenStatePlaceholder extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const ScreenStatePlaceholder({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Icon(icon, size: 36, color: const Color(0xFF475569)),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                color: Color(0xFF64748B),
                height: 1.45,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
