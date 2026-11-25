import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/formatters.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';
import '../models/fire_event.dart';
import '../providers/fire_system_provider.dart';
import 'status_badge.dart';

/// Menampilkan pop-up dialog beranimasi (Scale + Fade) dengan ukuran TETAP
/// untuk Riwayat Kejadian & Acknowledge.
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

enum _PopupFilter { all, unacknowledged, kebakaran, waspada }

class NotificationPopupDialog extends ConsumerStatefulWidget {
  const NotificationPopupDialog({super.key});

  @override
  ConsumerState<NotificationPopupDialog> createState() =>
      _NotificationPopupDialogState();
}

class _NotificationPopupDialogState
    extends ConsumerState<NotificationPopupDialog> {
  _PopupFilter _filter = _PopupFilter.all;
  String? _acknowledgingEventId;

  final TextEditingController _inspectorCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController();
  String? _formError;

  @override
  void dispose() {
    _inspectorCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _openInlineAckForm(FireEvent evt) {
    setState(() {
      _acknowledgingEventId = evt.id;
      _formError = null;
    });
  }

  Future<void> _submitAck(String eventId) async {
    final err = await ref
        .read(fireSystemProvider.notifier)
        .acknowledgeEvent(
          eventId: eventId,
          inspectorName: _inspectorCtrl.text,
          note: _noteCtrl.text,
        );
    if (err != null) {
      setState(() => _formError = err);
      return;
    }

    _inspectorCtrl.clear();
    _noteCtrl.clear();
    if (mounted) {
      setState(() {
        _acknowledgingEventId = null;
        _formError = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Alarm berhasil di-Acknowledge. Kedip merah lonceng dihentikan.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final device = state.activeDevice;
    final thresholds = device.thresholds;
    final size = MediaQuery.sizeOf(context);

    // Ukuran pop-up dibuat TETAP (tidak membesar/mengecil saat ganti tab filter atau kosong)
    final double fixedWidth = (size.width - 32).clamp(280.0, 390.0);
    final double fixedHeight = (size.height * 0.68).clamp(400.0, 520.0);

    final filteredEvents = state.events
        .where((e) => e.deviceId == device.id)
        .where((e) {
          switch (_filter) {
            case _PopupFilter.all:
              return true;
            case _PopupFilter.unacknowledged:
              return e.needsAttention;
            case _PopupFilter.kebakaran:
              return e.newStatus == SystemStatus.kebakaran;
            case _PopupFilter.waspada:
              return e.newStatus == SystemStatus.waspada;
          }
        })
        .toList();

    return Material(
      color: Colors.transparent,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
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
                // Header Pop-up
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
                          'Belum Ack (${state.unacknowledgedCount})',
                          _PopupFilter.unacknowledged,
                        ),
                        const SizedBox(width: 6),
                        _filterPill('KEBAKARAN', _PopupFilter.kebakaran),
                        const SizedBox(width: 6),
                        _filterPill('WASPADA', _PopupFilter.waspada),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),

                // Area Isi dengan tinggi tetap (Expanded)
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: filteredEvents.isEmpty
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
                              final isExpandedAck =
                                  _acknowledgingEventId == evt.id;
                              return _PopupEventItem(
                                event: evt,
                                thresholds: thresholds,
                                isAckFormOpen: isExpandedAck,
                                inspectorCtrl: _inspectorCtrl,
                                noteCtrl: _noteCtrl,
                                formError: isExpandedAck ? _formError : null,
                                onOpenAck: () => _openInlineAckForm(evt),
                                onCancelAck: () => setState(
                                  () => _acknowledgingEventId = null,
                                ),
                                onSubmitAck: () => _submitAck(evt.id),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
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
  final bool isAckFormOpen;
  final TextEditingController inspectorCtrl;
  final TextEditingController noteCtrl;
  final String? formError;
  final VoidCallback onOpenAck;
  final VoidCallback onCancelAck;
  final VoidCallback onSubmitAck;

  const _PopupEventItem({
    required this.event,
    required this.thresholds,
    required this.isAckFormOpen,
    required this.inspectorCtrl,
    required this.noteCtrl,
    required this.formError,
    required this.onOpenAck,
    required this.onCancelAck,
    required this.onSubmitAck,
  });

  @override
  Widget build(BuildContext context) {
    final flamePct = thresholds.flameVoltToPercent(event.flameVoltage);
    final smokePct = thresholds.smokeVoltToPercent(event.smokeVoltage);
    final urgent = event.needsAttention;

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: urgent
                ? event.newStatus.primaryColor
                : const Color(0xFFCBD5E1),
            width: urgent ? 1.6 : 1.0,
          ),
        ),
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
              event.triggerReason,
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

            if (event.isAcknowledged) ...[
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
                    Text(
                      'Sudah Di-Ack oleh ${event.acknowledgedBy ?? '-'} (${AppFormatters.timeHms(event.acknowledgedAt!)})',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF166534),
                      ),
                    ),
                    if (event.ackNote != null && event.ackNote!.isNotEmpty)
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
            ] else if (urgent && !isAckFormOpen) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: event.newStatus.primaryColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                  ),
                  onPressed: onOpenAck,
                  icon: const Icon(Icons.fact_check_rounded, size: 17),
                  label: const Text(
                    'Acknowledge',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                ),
              ),
            ] else if (urgent && isAckFormOpen) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: inspectorCtrl,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Nama Pemeriksa *',
                        hintText: 'Contoh: Rizki',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: noteCtrl,
                      minLines: 1,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Catatan Pemeriksaan *',
                        hintText: 'Contoh: Panel sudah dicek, aman.',
                      ),
                    ),
                    if (formError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        formError!,
                        style: const TextStyle(
                          color: Color(0xFFDC2626),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        TextButton(
                          onPressed: onCancelAck,
                          child: const Text('Batal'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.navyDark,
                            ),
                            onPressed: onSubmitAck,
                            child: const FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'Konfirmasi Acknowledge',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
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
          ],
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
