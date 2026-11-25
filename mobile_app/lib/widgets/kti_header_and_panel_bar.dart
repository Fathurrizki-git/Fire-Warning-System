import 'package:material_ui/material_ui.dart';

import '../core/app_theme.dart';
import '../models/fire_device.dart';

/// Header atas sesuai referensi UI:
/// - Logo PT Krakatau Tirta Industri di tengah atas
/// - Baris kotak nama panel (statis untuk 1 panel, otomatis jadi dropdown jika multi-panel)
/// - Kotak lonceng notifikasi di kanan (berkedip merah berulang secara rapi saat KEBAKARAN belum di-ack)
class KtiHeaderAndPanelBar extends StatelessWidget {
  final List<FireDevice> devices;
  final FireDevice activeDevice;
  final ValueChanged<String> onSelectDevice;
  final bool blinkRedAlarm;
  final int unacknowledgedCount;
  final VoidCallback onTapBell;

  const KtiHeaderAndPanelBar({
    super.key,
    required this.devices,
    required this.activeDevice,
    required this.onSelectDevice,
    required this.blinkRedAlarm,
    required this.unacknowledgedCount,
    required this.onTapBell,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 12),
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
              child: _PanelSelectorBox(
                devices: devices,
                activeDevice: activeDevice,
                onSelectDevice: onSelectDevice,
              ),
            ),
            const SizedBox(width: 8),
            BlinkingBellBox(
              isBlinkingRed: blinkRedAlarm,
              badgeCount: unacknowledgedCount,
              onTap: onTapBell,
            ),
          ],
        ),
      ],
    );
  }
}

class _PanelSelectorBox extends StatelessWidget {
  final List<FireDevice> devices;
  final FireDevice activeDevice;
  final ValueChanged<String> onSelectDevice;

  const _PanelSelectorBox({
    required this.devices,
    required this.activeDevice,
    required this.onSelectDevice,
  });

  @override
  Widget build(BuildContext context) {
    if (devices.length <= 1) {
      return Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: AppTheme.panelBoxDecoration(radius: 11),
        alignment: Alignment.centerLeft,
        child: Row(
          children: [
            Expanded(
              child: Text(
                activeDevice.name,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.navyDark,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: AppTheme.panelBoxDecoration(radius: 11),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: activeDevice.id,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: AppTheme.navyDark,
          ),
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppTheme.navyDark,
          ),
          items: devices
              .map(
                (d) => DropdownMenuItem<String>(
                  value: d.id,
                  child: Text(d.name),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) onSelectDevice(val);
          },
        ),
      ),
    );
  }
}

/// Kotak ikon lonceng dengan sudut membulat bersih (tanpa artefak persegi Ink/BoxShadow)
/// yang berkedip merah <-> warna asal secara halus saat terjadi status KEBAKARAN.
class BlinkingBellBox extends StatefulWidget {
  final bool isBlinkingRed;
  final int badgeCount;
  final VoidCallback onTap;

  const BlinkingBellBox({
    super.key,
    required this.isBlinkingRed,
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
    final radius = BorderRadius.circular(11);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final double t = widget.isBlinkingRed
            ? Curves.easeInOut.transform(_controller.value)
            : 0.0;

        final Color boxColor = Color.lerp(
          const Color(0xBDEDF6FF),
          const Color(0xFFDC2626),
          t,
        )!;
        final Color borderColor = Color.lerp(
          AppTheme.borderSlate,
          const Color(0xFF991B1B),
          t,
        )!;
        final Color iconColor = Color.lerp(
          AppTheme.navyDark,
          Colors.white,
          t,
        )!;

        return SizedBox(
          width: 44,
          height: 42,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: boxColor,
              borderRadius: radius,
              border: Border.all(color: borderColor, width: 1.1),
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
                          top: 7,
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
