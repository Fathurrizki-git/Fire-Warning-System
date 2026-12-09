import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/fire_event.dart';
import '../providers/fire_system_provider.dart';
import '../services/push_notification_service.dart';
import '../widgets/acknowledge_popup_dialog.dart';
import '../widgets/floating_bottom_nav.dart';
import '../widgets/kti_header_and_panel_bar.dart';
import '../widgets/notification_popup_dialog.dart';
import '../widgets/simulation_control_sheet.dart';
import 'dashboard_screen.dart';
import 'setting_screen.dart';
import 'trendline_screen.dart';

/// Kerangka utama aplikasi:
/// - Background gambar `assets/images/bg_main.jpg`
/// - Header KTI + Dropdown Equipment + Kotak Simulation Mode + Lonceng Notifikasi
/// - Saat terjadi kebakaran tidak langsung memunculkan Acknowledge; baru saat
///   notifikasi dibuka akan membuka dialog Acknowledge.
class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen>
    with WidgetsBindingObserver {
  int _currentIndex = 0;
  bool _isPopupCurrentlyOpen = false;

  late final PageController _pageController;
  StreamSubscription<String?>? _notifTapSub;

  static const List<Widget> _pages = [
    DashboardScreen(),
    TrendlineScreen(),
    SettingScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController(initialPage: 0);

    _notifTapSub = PushNotificationService.instance.onNotificationTapStream
        .listen(_handleNotificationOpened);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final (shouldOpen, eventId) = PushNotificationService.instance
          .consumePendingColdStart();
      if (shouldOpen) {
        _handleNotificationOpened(eventId);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState appState) {
    if (appState == AppLifecycleState.resumed) {
      ref.read(fireSystemProvider.notifier).checkConnectivityNow();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notifTapSub?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openNotificationHistorySafely() async {
    if (!mounted || _isPopupCurrentlyOpen) return;
    _isPopupCurrentlyOpen = true;
    await showNotificationPopup(context);
    _isPopupCurrentlyOpen = false;
  }

  /// Ketika notifikasi sistem dibuka/ditap oleh pengguna, langsung buka
  /// dialog Acknowledge untuk alarm yang belum di-acknowledge.
  Future<void> _handleNotificationOpened(String? eventId) async {
    if (!mounted || _isPopupCurrentlyOpen) return;

    final state = ref.read(fireSystemProvider);
    if (state.hasNoInternet) return;

    FireEvent? targetEvent;
    if (eventId != null && eventId.isNotEmpty) {
      for (final evt in state.events) {
        if (evt.id == eventId && evt.needsAttention) {
          targetEvent = evt;
          break;
        }
      }
    }
    targetEvent ??=
        state.activeUnacknowledgedCriticalFireEvent ??
        state.activeUnacknowledgedEvent;

    if (targetEvent != null) {
      final matchedDevice = state.devices.firstWhere(
        (d) => d.id == targetEvent!.deviceId,
        orElse: () => state.activeDevice,
      );
      _isPopupCurrentlyOpen = true;
      await showAcknowledgePopup(
        context,
        event: targetEvent,
        deviceName: matchedDevice.name,
        thresholds: matchedDevice.thresholds,
      );
      _isPopupCurrentlyOpen = false;
      return;
    }

    await _openNotificationHistorySafely();
  }

  void _onSelectTab(int index) {
    if (index == _currentIndex) return;
    setState(() => _currentIndex = index);
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fireSystemProvider);
    final notifier = ref.read(fireSystemProvider.notifier);
    final device = state.activeDevice;

    return Stack(
      children: [
        Positioned.fill(
          child: Image.asset(
            'assets/images/bg_main.jpg',
            fit: BoxFit.cover,
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: KtiHeaderAndPanelBar(
                    devices: state.devices,
                    activeDevice: device,
                    forceOfflineDisplay: state.hasNoInternet,
                    onSelectDevice: notifier.selectDevice,
                    isSimulationMode: state.isSimulationMode,
                    onTapSimulationBox: () =>
                        showSimulationControlSheet(context),
                    blinkRedAlarm:
                        !state.hasNoInternet &&
                        state.hasUnacknowledgedUrgentAlarm,
                    blinkColor: state.hasUnacknowledgedFireAlarm
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF6D28D9),
                    blinkBorderColor: state.hasUnacknowledgedFireAlarm
                        ? const Color(0xFF991B1B)
                        : const Color(0xFF4C1D95),
                    unacknowledgedCount: state.hasNoInternet
                        ? 0
                        : state.unacknowledgedCount,
                    onTapBell: _openNotificationHistorySafely,
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const NeverScrollableScrollPhysics(),
                    children: _pages,
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: FloatingBottomNav(
            currentIndex: _currentIndex,
            onTap: _onSelectTab,
          ),
        ),
      ],
    );
  }
}
