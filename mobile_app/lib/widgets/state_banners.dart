import 'package:material_ui/material_ui.dart';

import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_event.dart';

/// Deretan banner kondisi global yang ditampilkan konsisten di setiap halaman:
/// - Tanpa koneksi internet HP
/// - Perangkat ESP32 OFFLINE (>60 dtk)
/// - Alarm aktif yang belum di-acknowledge
class SystemConditionBanners extends StatelessWidget {
  final bool hasNoInternet;
  final SystemStatus deviceStatus;
  final DateTime? lastSeenAt;
  final FireEvent? activeAlarmEvent;
  final VoidCallback? onOpenActiveAlarm;

  const SystemConditionBanners({
    super.key,
    required this.hasNoInternet,
    required this.deviceStatus,
    required this.lastSeenAt,
    required this.activeAlarmEvent,
    this.onOpenActiveAlarm,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (hasNoInternet)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFFFEF3C7),
            child: const Row(
              children: [
                Icon(
                  Icons.wifi_off_rounded,
                  size: 18,
                  color: Color(0xFF92400E),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Tanpa koneksi internet di HP. Menampilkan data terakhir yang tersimpan.',
                    style: TextStyle(
                      color: Color(0xFF92400E),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (deviceStatus == SystemStatus.offline)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: const Color(0xFFE2E8F0),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 18,
                  color: Color(0xFF334155),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Perangkat ESP32 OFFLINE (terakhir aktif ${AppFormatters.relativeTime(lastSeenAt)}). Alarm lokal LCD & Relay tetap berjalan mandiri.',
                    style: const TextStyle(
                      color: Color(0xFF334155),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (activeAlarmEvent != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
                    'ALARM ${activeAlarmEvent!.newStatus.label} BELUM DI-ACK: ${activeAlarmEvent!.triggerReason}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onOpenActiveAlarm != null) ...[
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
                    ),
                    onPressed: onOpenActiveAlarm,
                    child: const Text(
                      'Detail',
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

/// Tampilan seragam untuk kondisi Loading, Kosong, atau Tanpa Koneksi (saat data belum ada).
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
