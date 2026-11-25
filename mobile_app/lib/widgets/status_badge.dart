import 'package:material_ui/material_ui.dart';

import '../core/system_status.dart';

/// Badge status yang selalu menampilkan Warna + Ikon + Teks.
class StatusBadge extends StatelessWidget {
  final SystemStatus status;
  final bool inverted;

  const StatusBadge({
    super.key,
    required this.status,
    this.inverted = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = inverted
        ? Colors.white.withValues(alpha: 0.20)
        : status.softBackground;
    final fg = inverted ? Colors.white : status.onSoftBackground;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: inverted
              ? Colors.white.withValues(alpha: 0.35)
              : status.primaryColor.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(status.icon, size: 16, color: fg),
          const SizedBox(width: 6),
          Text(
            status.label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
            ),
          ),
        ],
      ),
    );
  }
}
