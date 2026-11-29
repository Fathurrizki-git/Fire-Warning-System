import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_env.dart';
import '../core/app_theme.dart';
import '../core/system_status.dart';
import '../providers/fire_system_provider.dart';

/// Menampilkan Pop-up Simulation Mode saat kotak "Simulation\nMode" diklik:
/// - Jika perangkat ESP32 sedang aktif (online): menolak pengaktifan simulasi.
/// - Jika Simulation Mode masih mati: meminta konfirmasi sebelum menyalakan simulasi.
/// - Jika Simulation Mode sudah menyala: menampilkan kontrol skenario & tombol Matikan Simulasi.
Future<void> showSimulationControlSheet(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Tutup Simulation Mode',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (dialogContext, _, _) {
      return const Center(child: SimulationModePopupDialog());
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
}

class SimulationModePopupDialog extends ConsumerStatefulWidget {
  const SimulationModePopupDialog({super.key});

  @override
  ConsumerState<SimulationModePopupDialog> createState() =>
      _SimulationModePopupDialogState();
}

class _SimulationModePopupDialogState
    extends ConsumerState<SimulationModePopupDialog> {
  /// Menahan tampilan agar saat tombol "Matikan Simulation Mode" ditekan,
  /// dialog langsung tertutup tanpa sempat berganti ke tampilan "Aktifkan Simulation Mode?".
  bool _isDisablingAndClosing = false;

  Future<void> _handleDisableSimulation() async {
    if (_isDisablingAndClosing) return;

    if (!AppEnv.isSupabaseConfigured) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'File env.json belum dikonfigurasi. Mode Live memerlukan SUPABASE_URL & SUPABASE_ANON_KEY.',
          ),
        ),
      );
      return;
    }

    final notifier = ref.read(fireSystemProvider.notifier);
    final messenger = ScaffoldMessenger.maybeOf(context);

    setState(() => _isDisablingAndClosing = true);
    Navigator.of(context).pop();

    final err = await notifier.toggleSimulationMode(false);
    if (err != null && messenger != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final notifier = ref.read(fireSystemProvider.notifier);
    final isSimOn = state.isSimulationMode || _isDisablingAndClosing;
    final espActive = !_isDisablingAndClosing && state.isEspDeviceActive;
    final size = MediaQuery.sizeOf(context);
    final double dialogWidth = (size.width - 32).clamp(285.0, 385.0);

    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: dialogWidth,
          maxHeight: size.height * 0.82,
        ),
        child: Container(
          width: dialogWidth,
          decoration: BoxDecoration(
            color: const Color(0xFFF8FBFF),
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
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header Pop-up Simulation Mode
              Container(
                padding: const EdgeInsets.fromLTRB(16, 13, 10, 12),
                decoration: BoxDecoration(
                  color: isSimOn ? const Color(0xFF15803D) : AppTheme.navyDark,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(18.5),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.science_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Text(
                        'Simulation Mode',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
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

              Flexible(
                child: Material(
                  color: Colors.transparent,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                    child: espActive
                        ? _EspActiveBlockedView(
                            deviceName: state.activeDevice.name,
                            onClose: () => Navigator.of(context).pop(),
                          )
                        : (!isSimOn
                              ? _ConfirmEnableSimulationView(
                                  onCancel: () => Navigator.of(context).pop(),
                                  onConfirmEnable: () async {
                                    final err = await notifier
                                        .toggleSimulationMode(true);
                                    if (err != null && context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                            SnackBar(content: Text(err)),
                                          );
                                    }
                                  },
                                )
                              : _ActiveSimulationControlsView(
                                  state: state,
                                  notifier: notifier,
                                  onDisableSimulation: _handleDisableSimulation,
                                )),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EspActiveBlockedView extends StatelessWidget {
  final String deviceName;
  final VoidCallback onClose;

  const _EspActiveBlockedView({
    required this.deviceName,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: const Color(0xFFFEE2E2),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFFCA5A5)),
          ),
          child: const Icon(
            Icons.lock_outline_rounded,
            color: Color(0xFFDC2626),
            size: 28,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'ESP32 Sedang Aktif',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            color: AppTheme.navyDark,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Perangkat $deviceName sedang terhubung aktif. Simulation Mode tidak dapat diaktifkan selama perangkat ESP32 aktif.',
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
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            onPressed: onClose,
            child: const Text(
              'Mengerti',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConfirmEnableSimulationView extends StatelessWidget {
  final VoidCallback onCancel;
  final VoidCallback onConfirmEnable;

  const _ConfirmEnableSimulationView({
    required this.onCancel,
    required this.onConfirmEnable,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            color: const Color(0xFFDCFCE7),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF86EFAC)),
          ),
          child: const Icon(
            Icons.science_outlined,
            color: Color(0xFF15803D),
            size: 28,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Aktifkan Simulation Mode?',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            color: AppTheme.navyDark,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Aplikasi akan menjalankan data uji lokal tanpa mengubah data pada server Supabase.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.navyDark,
                side: const BorderSide(color: AppTheme.borderSlate),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              onPressed: onCancel,
              child: const Text(
                'Batal',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: onConfirmEnable,
                child: const Text(
                  'Aktifkan',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ActiveSimulationControlsView extends StatelessWidget {
  final FireSystemState state;
  final FireSystemNotifier notifier;
  final VoidCallback onDisableSimulation;

  const _ActiveSimulationControlsView({
    required this.state,
    required this.notifier,
    required this.onDisableSimulation,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Pilih Status Uji Sensor',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: AppTheme.navyDark,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: SystemStatus.values.map((st) {
            final selected =
                !state.isEmptyState && state.activeDevice.status == st;
            return ChoiceChip(
              selected: selected,
              selectedColor: st.softBackground,
              avatar: Icon(st.icon, size: 16, color: st.primaryColor),
              label: Text(
                st.label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? st.onSoftBackground
                      : const Color(0xFF334155),
                ),
              ),
              onSelected: (_) => notifier.simulateStatus(st),
            );
          }).toList(),
        ),
        const Divider(height: 20),
        const Text(
          'Pengaturan Kondisi Uji',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            color: AppTheme.navyDark,
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Update Sampel Otomatis (5 detik)'),
          value: state.isAutoTickRunning,
          onChanged: notifier.toggleAutoTick,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Uji Status Relay (ON / OFF)'),
          value: state.activeDevice.isRelayOn,
          onChanged: notifier.toggleRelayManual,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Uji Multi-Panel (2 Equipment)'),
          value: state.devices.length > 1,
          onChanged: notifier.toggleMultiPanelDemo,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text('Simulasi Tanpa Koneksi Internet'),
          value: state.hasNoInternet,
          onChanged: notifier.setNoInternet,
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
              side: const BorderSide(color: Color(0xFFDC2626)),
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            onPressed: onDisableSimulation,
            icon: const Icon(Icons.power_settings_new_rounded, size: 18),
            label: const Text(
              'Matikan Simulation Mode',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }
}
