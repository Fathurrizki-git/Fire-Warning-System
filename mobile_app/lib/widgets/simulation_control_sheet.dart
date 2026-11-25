import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_theme.dart';
import '../core/system_status.dart';
import '../providers/fire_system_provider.dart';

void showSimulationControlSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => const SimulationControlSheet(),
  );
}

class SimulationControlSheet extends ConsumerWidget {
  const SimulationControlSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fireSystemProvider);
    final notifier = ref.read(fireSystemProvider.notifier);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.science_rounded, color: AppTheme.navyDark),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Panel Uji Simulasi UI & Skenario',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.navyDark,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const Text(
                'Uji kedip merah lonceng saat KEBAKARAN, perubahan warna sensor, mode multi-panel, dan kondisi layar.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 14),
              const Text(
                '1. Simulasi Status Sensor ESP32',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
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
              const Divider(height: 22),
              const Text(
                '2. Simulasi Multi-Panel & Kondisi Layar',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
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
                title: const Text('Update Berkala Otomatis (tiap 5 detik)'),
                value: state.isAutoTickRunning,
                onChanged: notifier.toggleAutoTick,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Uji Mode Multi-Panel (Dropdown 2 Panel)'),
                value: state.devices.length > 1,
                onChanged: notifier.toggleMultiPanelDemo,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Kondisi Loading'),
                value: state.isLoading,
                onChanged: notifier.setLoading,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Kondisi Data Kosong'),
                value: state.isEmptyState,
                onChanged: notifier.setEmptyState,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Kondisi Tanpa Koneksi Internet HP'),
                value: state.hasNoInternet,
                onChanged: notifier.setNoInternet,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
