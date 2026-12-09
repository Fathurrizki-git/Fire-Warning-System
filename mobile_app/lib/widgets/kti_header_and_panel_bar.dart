import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../core/system_status.dart';
import '../models/fire_device.dart';

/// Header atas aplikasi:
/// - Logo PT Krakatau Tirta Industri di tengah atas
/// - Dropdown Equipment ("Daftar Equipment" saja, tanpa jumlah panel)
/// - Kotak "Simulation\nMode" (hijau menyala saat aktif, tanpa warna saat mati; klik membuka pop-up)
/// - Kotak lonceng notifikasi di kanan (berkedip merah saat KEBAKARAN belum di-ack)
class KtiHeaderAndPanelBar extends StatelessWidget {
  final List<FireDevice> devices;
  final FireDevice activeDevice;
  final bool forceOfflineDisplay;
  final ValueChanged<String> onSelectDevice;
  final bool isSimulationMode;
  final VoidCallback onTapSimulationBox;
  final bool blinkRedAlarm;
  final Color blinkColor;
  final Color blinkBorderColor;
  final int unacknowledgedCount;
  final VoidCallback onTapBell;

  const KtiHeaderAndPanelBar({
    super.key,
    required this.devices,
    required this.activeDevice,
    this.forceOfflineDisplay = false,
    required this.onSelectDevice,
    required this.isSimulationMode,
    required this.onTapSimulationBox,
    required this.blinkRedAlarm,
    this.blinkColor = const Color(0xFFDC2626),
    this.blinkBorderColor = const Color(0xFF991B1B),
    required this.unacknowledgedCount,
    required this.onTapBell,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 11),
          child: Center(
            child: Image.asset(
              'assets/images/logo_kti.png',
              height: 44,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Text(
                'PT KRAKATAU TIRTA INDUSTRI',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: AppTheme.navyDark,
                ),
              ),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: _EquipmentDropdownBox(
                devices: devices,
                activeDevice: activeDevice,
                forceOfflineDisplay: forceOfflineDisplay,
                onSelectDevice: onSelectDevice,
              ),
            ),
            const SizedBox(width: 7),
            SimulationModeHeaderBox(
              isSimulationOn: isSimulationMode,
              onTap: onTapSimulationBox,
            ),
            const SizedBox(width: 7),
            BlinkingBellBox(
              isBlinkingRed: blinkRedAlarm,
              blinkColor: blinkColor,
              blinkBorderColor: blinkBorderColor,
              badgeCount: unacknowledgedCount,
              onTap: onTapBell,
            ),
          ],
        ),
      ],
    );
  }
}

class _EquipmentDropdownBox extends StatefulWidget {
  final List<FireDevice> devices;
  final FireDevice activeDevice;
  final bool forceOfflineDisplay;
  final ValueChanged<String> onSelectDevice;

  const _EquipmentDropdownBox({
    required this.devices,
    required this.activeDevice,
    required this.forceOfflineDisplay,
    required this.onSelectDevice,
  });

  @override
  State<_EquipmentDropdownBox> createState() => _EquipmentDropdownBoxState();
}

class _EquipmentDropdownBoxState extends State<_EquipmentDropdownBox> {
  bool _isMenuOpen = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.activeDevice;
    final effectiveActiveStatus = widget.forceOfflineDisplay
        ? SystemStatus.offline
        : active.status;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double menuWidth = constraints.maxWidth.clamp(200.0, 360.0);

        return PopupMenuButton<String>(
          tooltip: 'Daftar Equipment',
          offset: const Offset(0, 48),
          elevation: 12,
          color: const Color(0xFFF8FBFF),
          surfaceTintColor: Colors.transparent,
          shadowColor: AppTheme.navyDark.withValues(alpha: 0.28),
          constraints: BoxConstraints(
            minWidth: menuWidth,
            maxWidth: menuWidth,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: AppTheme.borderSlate, width: 1.1),
          ),
          onOpened: () => setState(() => _isMenuOpen = true),
          onCanceled: () => setState(() => _isMenuOpen = false),
          onSelected: (id) {
            setState(() => _isMenuOpen = false);
            widget.onSelectDevice(id);
          },
          itemBuilder: (context) {
            return [
              const PopupMenuItem<String>(
                enabled: false,
                height: 30,
                padding: EdgeInsets.fromLTRB(14, 6, 14, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.precision_manufacturing_outlined,
                      size: 13.5,
                      color: Color(0xFF64748B),
                    ),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Daftar Equipment',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.2,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const PopupMenuDivider(height: 6),
              ...widget.devices.map((d) {
                final isSelected = d.id == active.id;
                final itemStatus = widget.forceOfflineDisplay
                    ? SystemStatus.offline
                    : d.status;
                return PopupMenuItem<String>(
                  value: d.id,
                  height: 52,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFE2EEFB)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: isSelected
                          ? Border.all(
                              color: AppTheme.navyDark.withValues(alpha: 0.25),
                            )
                          : null,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: itemStatus.primaryColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                d.name,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w700,
                                  color: AppTheme.navyDark,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '${d.deviceCode} • ${itemStatus.code}',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: itemStatus.primaryColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 17,
                            color: AppTheme.navyDark,
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ];
          },
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: AppTheme.panelBoxDecoration(
              radius: 12,
              borderColor: _isMenuOpen
                  ? AppTheme.navyDark
                  : AppTheme.borderSlate,
              borderWidth: _isMenuOpen ? 1.35 : 1.05,
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: AppTheme.navyDark.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.dns_rounded,
                    size: 16,
                    color: AppTheme.navyDark,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        active.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.navyDark,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            width: 6.5,
                            height: 6.5,
                            decoration: BoxDecoration(
                              color: effectiveActiveStatus.primaryColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '${active.deviceCode} • ${effectiveActiveStatus.code}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF475569),
                                height: 1.05,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: AnimatedRotation(
                    turns: _isMenuOpen ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppTheme.navyDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Kotak indikator "Simulation\nMode" di Header:
/// - Saat menyala (`isSimulationOn == true`): kotak berwarna hijau menyala, teks putih.
/// - Saat mati (`isSimulationOn == false`): kotak berwarna default sesuai tema aplikasi, teks gelap.
/// - Sekali klik membuka pop-up Simulation Mode (tidak langsung otomatis menyala).
class SimulationModeHeaderBox extends StatelessWidget {
  final bool isSimulationOn;
  final VoidCallback onTap;

  const SimulationModeHeaderBox({
    super.key,
    required this.isSimulationOn,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);

    return SizedBox(
      height: 44,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        decoration: isSimulationOn
            ? BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF22C55E), Color(0xFF15803D)],
                ),
                borderRadius: radius,
                border: Border.all(
                  color: const Color(0xFF15803D),
                  width: 1.25,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF22C55E).withValues(alpha: 0.38),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              )
            : AppTheme.panelBoxDecoration(radius: 12),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Center(
                  child: Text(
                    'Simulation\nMode',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                      letterSpacing: 0.2,
                      color: isSimulationOn ? Colors.white : AppTheme.navyDark,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Kotak ikon lonceng dengan sudut membulat bersih yang berkedip merah
/// secara halus saat terjadi status KEBAKARAN yang belum di-acknowledge.
class BlinkingBellBox extends StatefulWidget {
  final bool isBlinkingRed;
  final Color blinkColor;
  final Color blinkBorderColor;
  final int badgeCount;
  final VoidCallback onTap;

  const BlinkingBellBox({
    super.key,
    required this.isBlinkingRed,
    this.blinkColor = const Color(0xFFDC2626),
    this.blinkBorderColor = const Color(0xFF991B1B),
    required this.badgeCount,
    required this.onTap,
  });

  @override
  State<BlinkingBellBox> createState() => _BlinkingBellBoxState();
}

class _BlinkingBellBoxState extends State<BlinkingBellBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant BlinkingBellBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isBlinkingRed != widget.isBlinkingRed) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.isBlinkingRed) {
      _controller.repeat(reverse: true);
    } else {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(12);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final double t = widget.isBlinkingRed
            ? Curves.easeInOut.transform(_controller.value)
            : 0.0;

        final Color boxColor = Color.lerp(
          const Color(0xBDEDF6FF),
          widget.blinkColor,
          t,
        )!;
        final Color borderColor = Color.lerp(
          AppTheme.borderSlate,
          widget.blinkBorderColor,
          t,
        )!;
        final Color iconColor = Color.lerp(
          AppTheme.navyDark,
          Colors.white,
          t,
        )!;

        return SizedBox(
          width: 44,
          height: 44,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: boxColor,
              borderRadius: radius,
              border: Border.all(color: borderColor, width: 1.05),
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onTap,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        widget.isBlinkingRed
                            ? Icons.notifications_active_rounded
                            : Icons.notifications_none_rounded,
                        color: iconColor,
                        size: 22,
                      ),
                      if (widget.badgeCount > 0)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: t > 0.5
                                  ? const Color(0xFFFACC15)
                                  : const Color(0xFFF59E0B),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 1.2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
