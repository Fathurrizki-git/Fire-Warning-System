import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/fire_system_provider.dart';
import '../services/push_notification_service.dart';
import '../widgets/floating_bottom_nav.dart';
import '../widgets/kti_header_and_panel_bar.dart';
import '../widgets/notification_popup_dialog.dart';
import 'dashboard_screen.dart';
import 'setting_screen.dart';
import 'trendline_screen.dart';

/// Kerangka utama aplikasi:
/// - Background gambar `assets/images/bg_main.jpg`
/// - Header KTI + kotak panel + kotak lonceng pop-up (juga terbuka otomatis saat tap Push Notification)
/// - Transisi geser halus antar halaman Dashboard, Trendline, dan Setting
class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen> {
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
    _pageController = PageController(initialPage: 0);

    // Buka pop-up lonceng otomatis jika user men-tap Push Notification dari bar HP
    _notifTapSub = PushNotificationService.instance.onNotificationTapStream
        .listen((_) => _openNotificationPopupSafely());

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (PushNotificationService.instance.consumePendingColdStartPopup()) {
        _openNotificationPopupSafely();
      }
    });
  }

  @override
  void dispose() {
    _notifTapSub?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openNotificationPopupSafely() async {
    if (!mounted || _isPopupCurrentlyOpen) return;
    _isPopupCurrentlyOpen = true;
    await showNotificationPopup(context);
    _isPopupCurrentlyOpen = false;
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
                    onSelectDevice: notifier.selectDevice,
                    blinkRedAlarm: state.hasUnacknowledgedFireAlarm,
                    unacknowledgedCount: state.unacknowledgedCount,
                    onTapBell: _openNotificationPopupSafely,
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
