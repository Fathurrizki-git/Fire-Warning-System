import 'package:early_fire_warn_app/core/system_status.dart';
import 'package:early_fire_warn_app/main.dart';
import 'package:early_fire_warn_app/models/fire_device.dart';
import 'package:early_fire_warn_app/models/fire_reading.dart';
import 'package:early_fire_warn_app/providers/fire_system_provider.dart';
import 'package:early_fire_warn_app/services/push_notification_service.dart';
import 'package:early_fire_warn_app/widgets/acknowledge_popup_dialog.dart';
import 'package:early_fire_warn_app/widgets/kti_header_and_panel_bar.dart';
import 'package:early_fire_warn_app/widgets/simulation_control_sheet.dart';
import 'package:early_fire_warn_app/widgets/trendline_chart_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Uji 9 revisi UI: Dropdown Equipment, Simulation Mode Pop-up, Offline Refresh, & Acknowledge dari Notifikasi',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EarlyFireWarnApp(),
        ),
      );
      await tester.pump();

      // 1. Kotak header menampilkan "Simulation\nMode" (tanpa teks ON/OFF) & Dashboard awal
      expect(find.text('Panel Trafo 1'), findsOneWidget);
      expect(find.text('Simulation\nMode'), findsOneWidget);
      expect(find.text('SIM'), findsNothing);
      expect(find.text('TEMPERATURE'), findsOneWidget);
      expect(find.textContaining('Sampling'), findsNothing);
      expect(find.textContaining('Agregasi'), findsNothing);
      expect(find.text('1 Hour'), findsOneWidget);
      expect(find.text('NORMAL'), findsNWidgets(5));
      expect(find.text('RELAY'), findsOneWidget);
      expect(find.text('RELAY OFF'), findsOneWidget);

      // Verifikasi data 1 Hour memiliki titik rapat tiap 5 detik (> 700 titik)
      final initialState = container.read(fireSystemProvider);
      final nowInit = initialState.latestReading!.recordedAt;
      final series5s = TrendlinePlotArea.buildResampledSeries(
        readings: initialState.readingsHistory,
        metric: SensorMetric.temperature,
        thresholds: initialState.activeDevice.thresholds,
        windowStart: nowInit.subtract(const Duration(hours: 1)),
        windowEnd: nowInit,
      );
      expect(series5s.where((p) => p.hasData).length, greaterThanOrEqualTo(700));

      // 2. Uji Dropdown Equipment: judul hanya "Daftar Equipment" (tanpa jumlah panel)
      container.read(fireSystemProvider.notifier).toggleMultiPanelDemo(true);
      await tester.pump();
      await tester.tap(find.text('Panel Trafo 1').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Daftar Equipment'), findsOneWidget);
      expect(find.textContaining('PANEL)'), findsNothing);
      expect(find.textContaining('Panel)'), findsNothing);
      expect(find.text('Panel Pompa Distribusi 2'), findsOneWidget);
      await tester.tap(find.text('Panel Trafo 1').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      container.read(fireSystemProvider.notifier).toggleMultiPanelDemo(false);
      await tester.pump();

      // 3. Uji Pop-up Simulation Mode:
      //    a) Saat aktif -> buka pop-up kontrol skenario
      await tester.tap(find.byType(SimulationModeHeaderBox));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(SimulationModePopupDialog), findsOneWidget);
      expect(find.text('Matikan Simulation Mode'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      //    b) Saat ESP32 aktif (online) -> Simulation Mode TIDAK bisa diaktifkan
      final simSnapshot = container.read(fireSystemProvider);
      container.read(fireSystemProvider.notifier).debugSetStateForTest(
        simSnapshot.copyWith(
          isSimulationMode: false,
          devices: [
            simSnapshot.activeDevice.copyWith(
              status: SystemStatus.normal,
              lastSeenAt: DateTime.now(),
            ),
          ],
        ),
      );
      await tester.pump();
      expect(container.read(fireSystemProvider).isEspDeviceActive, isTrue);
      await tester.tap(find.byType(SimulationModeHeaderBox));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('ESP32 Sedang Aktif'), findsOneWidget);
      expect(find.text('Aktifkan'), findsNothing);
      expect(container.read(fireSystemProvider).isSimulationMode, isFalse);
      await tester.tap(find.text('Mengerti'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      //    c) Saat ESP32 offline & Simulasi mati -> 1x klik buka konfirmasi, belum langsung menyala
      container.read(fireSystemProvider.notifier).debugSetStateForTest(
        simSnapshot.copyWith(
          isSimulationMode: false,
          devices: [
            simSnapshot.activeDevice.copyWith(status: SystemStatus.offline),
          ],
        ),
      );
      await tester.pump();
      await tester.tap(find.byType(SimulationModeHeaderBox));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Aktifkan Simulation Mode?'), findsOneWidget);
      expect(container.read(fireSystemProvider).isSimulationMode, isFalse);
      await tester.tap(find.text('Aktifkan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(container.read(fireSystemProvider).isSimulationMode, isTrue);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 4. Setelah 5 detik, Trendline Dashboard bergeser otomatis ke parameter FLAME
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('TEMPERATURE'), findsNothing);
      expect(find.text('FLAME'), findsNWidgets(2));

      // 5. Simulasikan WASPADA -> Banner "Peringatan Waspada" + kotak "Acknowledge" tampil di Dashboard
      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.waspada);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Peringatan Waspada'), findsOneWidget);
      expect(find.text('Acknowledge'), findsOneWidget);

      //    Simulasikan KEBAKARAN -> Acknowledge TIDAK langsung muncul otomatis!
      //    Pada Dashboard tampil "Alarm Kebakaran" (tanpa "BELUM DI-ACK") + kotak "Acknowledge".
      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.kebakaran);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        container.read(fireSystemProvider).hasUnacknowledgedFireAlarm,
        isTrue,
      );
      expect(find.byType(AcknowledgePopupDialog), findsNothing);
      expect(find.text('Alarm Kebakaran'), findsOneWidget);
      expect(find.text('Acknowledge'), findsOneWidget);
      expect(find.textContaining('BELUM DI-ACK'), findsNothing);

      // 6. Buka Riwayat Notifikasi -> isi kotak kebakaran hanya "Kebakaran terdeteksi"
      await tester.tap(find.byType(BlinkingBellBox));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Riwayat Notifikasi & Alarm'), findsOneWidget);
      expect(find.text('Kebakaran terdeteksi'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 7. Saat notifikasi dibuka -> membuka pop-up Acknowledge bertajuk "Alarm Kebakaran" (tanpa kata "Pop-up")
      PushNotificationService.instance.simulateTapNotification();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.byType(AcknowledgePopupDialog), findsOneWidget);
      expect(find.textContaining('Pop-up'), findsNothing);
      expect(find.text('Alarm Kebakaran'), findsNWidgets(2)); // Banner + Dialog Header
      for (final label in ['FLAME', 'SMOKE', 'TEMP', 'HUMIDITY']) {
        expect(
          find.descendant(
            of: find.byType(AcknowledgePopupDialog),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }

      await tester.enterText(find.byType(TextField).at(0), 'Rizki');
      await tester.enterText(
        find.byType(TextField).at(1),
        'Panel Trafo 1 aman terkendali.',
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AcknowledgePopupDialog),
          matching: find.text('Acknowledge'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Acknowledge Berhasil'), findsOneWidget);
      await tester.tap(find.text('Selesai'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        container.read(fireSystemProvider).hasUnacknowledgedFireAlarm,
        isFalse,
      );

      // 8. Uji kondisi tanpa internet:
      //    - Teks: "Koneksi internet tidak tersedia" + tombol "Refresh" di samping kanan
      //    - Jangan tampilkan data terakhir, hanya indikator OFFLINE saja
      container.read(fireSystemProvider.notifier).setNoInternet(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Koneksi internet tidak tersedia'), findsOneWidget);
      expect(find.text('Refresh'), findsOneWidget);
      expect(find.text('OFFLINE'), findsOneWidget);
      expect(find.text('SMOKE'), findsNothing);
      expect(find.textContaining('Last Update'), findsNothing);

      // Klik Refresh -> kembali menampilkan data normal
      await tester.tap(find.text('Refresh'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(container.read(fireSystemProvider).hasNoInternet, isFalse);
      expect(find.text('SMOKE'), findsWidgets);
      expect(find.textContaining('Last Update'), findsOneWidget);

      // 8b. Uji kondisi ESP32 OFFLINE (HP tetap ada internet):
      //     Banner menampilkan "ESP32 OFFLINE" + "Last Update: ...", kartu sensor tetap tampil
      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.offline);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('ESP32 OFFLINE'), findsOneWidget);
      expect(find.textContaining('Last Update:'), findsNWidgets(2));
      expect(find.text('HUMIDITY'), findsOneWidget);

      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.normal);
      await tester.pump();

      // 9. Pindah ke tab Trendline & Setting -> cek Simpan Konfigurasi
      await tester.tap(find.text('Trendline').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Pilih Parameter Trendline'), findsOneWidget);
      expect(find.textContaining('Sampling'), findsNothing);
      expect(find.textContaining('Agregasi'), findsNothing);

      await tester.tap(find.text('Setting'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.text('Informasi Status Perangkat'), findsOneWidget);
      expect(find.textContaining('Mode Simulasi: ON'), findsNothing);

      final saveBtn = find.text('Simpan Konfigurasi');
      await Scrollable.ensureVisible(tester.element(saveBtn), alignment: 0.3);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.text('Konfigurasi Tersimpan'), findsOneWidget);
      await tester.tap(find.text('Mengerti'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 10. Pastikan slot waktu yang belum memiliki data rekaman bernilai 0 (hasData == false)
      final now = DateTime(2026, 11, 25, 16, 0);
      final singleRecentReading = [
        FireReading(
          id: '1',
          deviceId: 'panel-trafo-1',
          flameVoltage: 3.28,
          smokeVoltage: 0.66,
          temperature: 44.0,
          tempRateOfRise: 0.2,
          humidity: 60.0,
          status: SystemStatus.normal,
          recordedAt: now,
        ),
      ];
      final series = TrendlinePlotArea.buildResampledSeries(
        readings: singleRecentReading,
        metric: SensorMetric.temperature,
        thresholds: const SensorThresholds(),
        windowStart: now.subtract(const Duration(hours: 24)),
        windowEnd: now,
      );
      expect(series.first.hasData, isFalse);
      expect(series.first.value, 0.0);
      expect(series.last.hasData, isTrue);
      expect(series.last.value, 44.0);
    },
  );
}
