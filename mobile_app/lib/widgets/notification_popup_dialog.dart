import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';
import '../models/fire_event.dart';
import '../providers/fire_system_provider.dart';
import 'acknowledge_popup_dialog.dart';
import 'status_badge.dart';

/// Menampilkan dialog Riwayat Notifikasi & Alarm dengan ukuran tetap.
/// Membuka/mengklik item notifikasi yang belum di-acknowledge akan membuka dialog Acknowledge.
Future<void> showNotificationPopup(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup Notifikasi',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, _, _) {
      return const Center(child: NotificationPopupDialog());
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
          scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

enum _PopupFilter { all, unacknowledged, kebakaran, fault, waspada }

class NotificationPopupDialog extends ConsumerStatefulWidget {
  const NotificationPopupDialog({super.key});

  @override
  ConsumerState<NotificationPopupDialog> createState() =>
      _NotificationPopupDialogState();
}

class _NotificationPopupDialogState
    extends ConsumerState<NotificationPopupDialog> {
  _PopupFilter _filter = _PopupFilter.all;

  Future<void> _openAckPopup(
    FireEvent evt,
    FireDevice device,
  ) async {
    await showAcknowledgePopup(
      context,
      event: evt,
      deviceName: device.name,
      thresholds: device.thresholds,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final device = state.activeDevice;
    final thresholds = device.thresholds;
    final size = MediaQuery.sizeOf(context);

    final double fixedWidth = (size.width - 32).clamp(280.0, 390.0);
    final double fixedHeight = (size.height * 0.68).clamp(400.0, 520.0);

    final filteredEvents = state.hasNoInternet
        ? const <FireEvent>[]
        : state.events
              .where((e) => e.deviceId == device.id)
              .where((e) {
                switch (_filter) {
                  case _PopupFilter.all:
                    return true;
                  case _PopupFilter.unacknowledged:
                    return e.needsAttention;
                  case _PopupFilter.kebakaran:
                    return e.newStatus == SystemStatus.kebakaran;
                  case _PopupFilter.fault:
                    return e.newStatus == SystemStatus.fault;
                  case _PopupFilter.waspada:
                    return e.newStatus == SystemStatus.waspada;
                }
              })
              .toList();

    final int unackCount = state.hasNoInternet ? 0 : state.unacknowledgedCount;

    return Material(
      color: Colors.transparent,
      child: SizedBox(
        width: fixedWidth,
        height: fixedHeight,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF6FAFF),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.borderSlate, width: 1.2),
            boxShadow: [
              BoxShadow(
                color: AppTheme.navyDark.withValues(alpha: 0.25),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(16, 13, 10, 11),
                decoration: const BoxDecoration(
                  color: AppTheme.navyDark,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(18),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.notifications_active_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Riwayat Notifikasi & Alarm',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            device.name,
                            style: const TextStyle(
                              color: Color(0xFFCBD5E1),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),

              // Baris Filter
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterPill('Semua', _PopupFilter.all),
                      const SizedBox(width: 6),
                      _filterPill(
                        'Belum Ack ($unackCount)',
                        _PopupFilter.unacknowledged,
                      ),
                      const SizedBox(width: 6),
                      _filterPill('KEBAKARAN', _PopupFilter.kebakaran),
                      const SizedBox(width: 6),
                      _filterPill('FAULT', _PopupFilter.fault),
                      const SizedBox(width: 6),
                      _filterPill('WASPADA', _PopupFilter.waspada),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),

              // Area Isi
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: state.hasNoInternet
                      ? const Center(
                          key: ValueKey('offline'),
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.cloud_off_rounded,
                                  size: 36,
                                  color: Color(0xFF64748B),
                                ),
                                SizedBox(height: 10),
                                Text(
                                  'OFFLINE',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Color(0xFF334155),
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : filteredEvents.isEmpty
                      ? const Center(
                          key: ValueKey('empty'),
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.notifications_paused_rounded,
                                  size: 36,
                                  color: Color(0xFF64748B),
                                ),
                                SizedBox(height: 10),
                                Text(
                                  'Belum ada riwayat kejadian pada filter ini.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF475569),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          key: ValueKey(_filter),
                          padding: const EdgeInsets.all(12),
                          itemCount: filteredEvents.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final evt = filteredEvents[index];
                            return _PopupEventItem(
                              event: evt,
                              thresholds: thresholds,
                              onOpenAck: () => _openAckPopup(evt, device),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterPill(String text, _PopupFilter value) {
    final active = _filter == value;
    return GestureDetector(
      onTap: () => setState(() => _filter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppTheme.navyDark : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? AppTheme.navyDark : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppTheme.navyDark,
          ),
        ),
      ),
    );
  }
}

class _PopupEventItem extends StatelessWidget {
  final FireEvent event;
  final SensorThresholds thresholds;
  final VoidCallback onOpenAck;

  const _PopupEventItem({
    required this.event,
    required this.thresholds,
    required this.onOpenAck,
  });

  @override
  Widget build(BuildContext context) {
    final flamePct = thresholds.flameVoltToPercent(event.flameVoltage);
    final smokePct = thresholds.smokeVoltToPercent(event.smokeVoltage);
    final urgent = event.needsAttention;
    final String bodyText = event.newStatus == SystemStatus.kebakaran
        ? 'Kebakaran terdeteksi'
        : (event.newStatus == SystemStatus.fault
              ? 'Gangguan sensor terdeteksi'
              : event.triggerReason);
    final bool showAckRecord =
        event.isAcknowledged && event.newStatus != SystemStatus.waspada;
    final radius = BorderRadius.circular(14);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: radius,
        border: Border.all(
          color: urgent
              ? event.newStatus.primaryColor
              : const Color(0xFFCBD5E1),
          width: urgent ? 1.6 : 1.0,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: urgent ? onOpenAck : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      StatusBadge(status: event.newStatus),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          AppFormatters.dateTimeShortId(event.createdAt),
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  Text(
                    bodyText,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _chip(
                        'Flame ${flamePct.toStringAsFixed(0)}% (${event.flameVoltage.toStringAsFixed(2)} V)',
                      ),
                      _chip(
                        'Smoke ${smokePct.toStringAsFixed(0)}% (${event.smokeVoltage.toStringAsFixed(2)} V)',
                      ),
                      _chip('Temp ${event.temperature.toStringAsFixed(1)} °C'),
                      _chip('Hum ${event.humidity.toStringAsFixed(0)}%'),
                    ],
                  ),
                  if (showAckRecord) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: const Color(0xFF86EFAC)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.verified_rounded,
                                size: 14,
                                color: Color(0xFF15803D),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  'Di-Ack oleh ${event.acknowledgedBy ?? '-'} (${AppFormatters.timeHms(event.acknowledgedAt!)})',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF166534),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (event.ackNote != null &&
                              event.ackNote!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                'Catatan: ${event.ackNote}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF334155),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ] else if (urgent) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: event.newStatus.primaryColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: onOpenAck,
                        icon: const Icon(Icons.fact_check_rounded, size: 16),
                        label: const Text(
                          'Acknowledge',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Color(0xFF334155),
        ),
      ),
    );
  }
}
