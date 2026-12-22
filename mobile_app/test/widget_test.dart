import 'dart:async';
import 'dart:io';

import 'package:early_fire_warn_app/core/system_status.dart';
import 'package:early_fire_warn_app/main.dart';
import 'package:early_fire_warn_app/models/fire_device.dart';
import 'package:early_fire_warn_app/models/fire_event.dart';
import 'package:early_fire_warn_app/models/fire_reading.dart';
import 'package:early_fire_warn_app/providers/fire_system_provider.dart';
import 'package:early_fire_warn_app/services/push_notification_service.dart';
import 'package:early_fire_warn_app/services/report_export_service.dart';
import 'package:early_fire_warn_app/widgets/acknowledge_popup_dialog.dart';
import 'package:early_fire_warn_app/widgets/force_relay_popup_dialog.dart';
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
      expect(find.text('NORMAL'), findsNWidgets(4));
      expect(find.text('HUMIDITY'), findsNothing);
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

      // 5. Simulasikan WASPADA -> Tidak ada tombol Acknowledge, tidak ada banner Acknowledge, tidak ada hitungan Belum Ack
      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.waspada);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Peringatan Waspada'), findsNothing);
      expect(find.text('Acknowledge'), findsNothing);
      expect(container.read(fireSystemProvider).unacknowledgedCount, 0);
      expect(
        container.read(fireSystemProvider).hasUnacknowledgedUrgentAlarm,
        isFalse,
      );

      //    Simulasikan FAULT (Gangguan Sensor) -> seperti kebakaran:
      //    Banner "Gangguan Sensor" + kotak "Acknowledge", lonceng berkedip, tidak auto-open dialog,
      //    dan saat notifikasi dibuka -> membuka Acknowledge bertajuk "Gangguan Sensor"
      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.fault);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        container.read(fireSystemProvider).hasUnacknowledgedFaultAlarm,
        isTrue,
      );
      expect(find.byType(AcknowledgePopupDialog), findsNothing);
      expect(find.text('Gangguan Sensor'), findsOneWidget);
      expect(find.text('Acknowledge'), findsOneWidget);

      await tester.tap(find.byType(BlinkingBellBox));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Gangguan sensor terdeteksi'), findsOneWidget);
      expect(find.textContaining('Di-Ack oleh'), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      PushNotificationService.instance.simulateTapNotification();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(AcknowledgePopupDialog), findsOneWidget);
      expect(find.text('Gangguan Sensor'), findsNWidgets(2));
      await tester.enterText(find.byType(TextField).at(0), 'Rizki');
      await tester.enterText(
        find.byType(TextField).at(1),
        'Kabel ADS1115 sudah dikencangkan kembali.',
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
        container.read(fireSystemProvider).hasUnacknowledgedFaultAlarm,
        isFalse,
      );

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
      for (final label in ['FLAME', 'SMOKE', 'TEMP']) {
        expect(
          find.descendant(
            of: find.byType(AcknowledgePopupDialog),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: find.byType(AcknowledgePopupDialog),
          matching: find.text('HUMIDITY'),
        ),
        findsNothing,
      );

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
      expect(find.text('TEMP'), findsOneWidget);
      expect(find.text('HUMIDITY'), findsNothing);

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

      // 9b. Uji animasi loading pada halaman Setting saat refresh / isLoading == true
      container.read(fireSystemProvider.notifier).setLoading(true);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Memuat pengaturan perangkat...'), findsOneWidget);
      container.read(fireSystemProvider.notifier).setLoading(false);
      await tester.pump();
      expect(find.text('Informasi Status Perangkat'), findsOneWidget);

      // 9c. Uji kartu Export Report (CSV) pada halaman Setting
      expect(find.text('Export Report (CSV)'), findsOneWidget);
      String? exportedFileName;
      String? exportedCsv;
      ReportExportService.instance.debugWriterOverride =
          (fileName, csvContent) async {
            exportedFileName = fileName;
            exportedCsv = csvContent;
            return (
              savedPath: 'Download/EarlyFireWarning/$fileName',
              contentUri: null,
            );
          };
      addTearDown(() => ReportExportService.instance.debugWriterOverride = null);

      final downloadBtn = find.text('Download Report (CSV)');
      await Scrollable.ensureVisible(
        tester.element(downloadBtn),
        alignment: 0.4,
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(downloadBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Report CSV Berhasil Diunduh'), findsOneWidget);
      expect(exportedFileName, isNotNull);
      expect(exportedFileName!, endsWith('.csv'));
      expect(exportedCsv, contains('Waktu (WIB)'));
      expect(exportedCsv, contains('Temperature (°C)'));
      await tester.tap(find.text('Selesai'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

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

  test(
    'Deteksi otomatis internet mati di tengah sesi pada Mode Live (SocketException & Timeout)',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(fireSystemProvider.notifier);
      final liveOnlineState = container
          .read(fireSystemProvider)
          .copyWith(isSimulationMode: false, hasNoInternet: false);

      // 1. SocketException langsung (mis. Wi-Fi & data seluler dimatikan) -> langsung hasNoInternet = true
      notifier.debugSetStateForTest(liveOnlineState);
      notifier.handleLiveNetworkError(
        const SocketException('Failed host lookup'),
      );
      expect(container.read(fireSystemProvider).hasNoInternet, isTrue);

      // 2. TimeoutException 1x belum memicu false alarm, 2x berturut-turut -> hasNoInternet = true
      notifier.debugSetStateForTest(liveOnlineState);
      notifier.handleLiveNetworkError(TimeoutException('Request timeout'));
      expect(container.read(fireSystemProvider).hasNoInternet, isFalse);
      notifier.handleLiveNetworkError(TimeoutException('Request timeout'));
      expect(container.read(fireSystemProvider).hasNoInternet, isTrue);

      // 3. Error non-jaringan (mis. validasi database) tidak mengubah hasNoInternet
      notifier.debugSetStateForTest(liveOnlineState);
      notifier.handleLiveNetworkError(Exception('Row permission denied'));
      expect(container.read(fireSystemProvider).hasNoInternet, isFalse);
    },
  );

  test(
    'Generator Report CSV hanya menyertakan kolom pilihan dan meng-escape koma dengan benar',
    () {
      const device = FireDevice(
        id: 'dev-1',
        deviceCode: 'ESP32-32U-01',
        name: 'Panel Trafo 1',
        location: 'PT KTI',
        status: SystemStatus.normal,
      );
      final ts = DateTime.utc(2026, 12, 1, 4, 30, 0); // 11:30:00 WIB

      final sensorCsv = ReportExportService.buildSensorReadingsCsv(
        device: device,
        readings: [
          FireReading(
            id: 'r1',
            deviceId: 'dev-1',
            flameVoltage: 3.30,
            smokeVoltage: 0.70,
            temperature: 45.5,
            tempRateOfRise: 0.4,
            status: SystemStatus.normal,
            recordedAt: ts,
          ),
        ],
        selectedFields: {
          ReportSensorField.temperature,
          ReportSensorField.status,
        },
      );
      expect(sensorCsv.startsWith('\uFEFF'), isTrue);
      expect(sensorCsv, contains('Waktu (WIB),Perangkat,Temperature (°C),Status'));
      expect(sensorCsv, isNot(contains('Flame')));
      expect(sensorCsv, contains('2026-12-01 11:30:00'));

      final eventCsv = ReportExportService.buildEventHistoryCsv(
        device: device,
        events: [
          FireEvent(
            id: 'e1',
            deviceId: 'dev-1',
            previousStatus: SystemStatus.normal,
            newStatus: SystemStatus.kebakaran,
            triggerReason: 'Kebakaran terdeteksi, suhu naik cepat',
            flameVoltage: 0.8,
            smokeVoltage: 2.5,
            temperature: 68.0,
            createdAt: ts,
            acknowledgedAt: ts.add(const Duration(minutes: 2)),
            acknowledgedBy: 'Rizki',
            ackNote: 'Sudah dicek, aman',
          ),
        ],
        selectedFields: {
          ReportEventField.statusChange,
          ReportEventField.triggerReason,
          ReportEventField.acknowledgeInfo,
        },
      );
      expect(eventCsv, contains('"Kebakaran terdeteksi, suhu naik cepat"'));
      expect(eventCsv, contains('"Sudah dicek, aman"'));
      expect(eventCsv, contains('2026-12-01 11:32:00'));
      expect(eventCsv, isNot(contains('Humidity')));
    },
  );

  testWidgets(
    'TrendlinePlotArea selaras 5 detik/10 menit/4 jam, kurva 0 dapat disentuh, & titik kecil tiap data',
    (WidgetTester tester) async {
      final now = DateTime(2026, 12, 2, 16, 10, 0);
      final gappedReadings = [
        FireReading(
          id: 'g1',
          deviceId: 'panel-trafo-1',
          flameVoltage: 3.30,
          smokeVoltage: 0.65,
          temperature: 44.0,
          tempRateOfRise: 0.1,
          status: SystemStatus.normal,
          recordedAt: now.subtract(const Duration(minutes: 40)),
        ),
        FireReading(
          id: 'g2',
          deviceId: 'panel-trafo-1',
          flameVoltage: 3.29,
          smokeVoltage: 0.66,
          temperature: 45.0,
          tempRateOfRise: 0.1,
          status: SystemStatus.normal,
          recordedAt: now.subtract(const Duration(minutes: 39, seconds: 55)),
        ),
        // Jeda offline > 65 detik -> diisi titik `0.0` kelipatan 5 detik (bukan 1 detik)
        FireReading(
          id: 'g3',
          deviceId: 'panel-trafo-1',
          flameVoltage: 3.28,
          smokeVoltage: 0.67,
          temperature: 46.5,
          tempRateOfRise: 0.2,
          status: SystemStatus.normal,
          recordedAt: now,
        ),
      ];

      // 1. Verifikasi area kosong 1 Hour diisi tepat kelipatan 5 detik (tanpa timestamp 1-detikan)
      final hourSeries = TrendlinePlotArea.buildResampledSeries(
        readings: gappedReadings,
        metric: SensorMetric.temperature,
        thresholds: const SensorThresholds(),
        windowStart: now.subtract(const Duration(hours: 1)),
        windowEnd: now,
      );
      final emptyHourPoints = hourSeries.where((p) => !p.hasData).toList();
      expect(emptyHourPoints, isNotEmpty);
      for (final pt in emptyHourPoints) {
        expect(pt.value, 0.0);
        expect(pt.timestamp.second % 5, 0);
      }

      // 2. Pastikan data tunggal di 1 Day hanya masuk ke 1 slot (10 menitan -> 145 slot)
      final singlePoint = [gappedReadings.last];
      final daySeries = TrendlinePlotArea.buildResampledSeries(
        readings: singlePoint,
        metric: SensorMetric.temperature,
        thresholds: const SensorThresholds(),
        windowStart: now.subtract(const Duration(hours: 24)),
        windowEnd: now,
      );
      expect(daySeries.length, 145);
      expect(daySeries.where((p) => p.hasData).length, 1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              height: 220,
              child: TrendlinePlotArea(
                metric: SensorMetric.temperature,
                readings: gappedReadings,
                thresholds: const SensorThresholds(),
                rangePreset: TrendRangePreset.oneHour,
                customWindowStart: now.subtract(const Duration(hours: 1)),
                customWindowEnd: now,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(TrendlinePlotArea), findsOneWidget);
    },
  );

  testWidgets(
    'Force Relay: pop-up seperti Acknowledge tanpa Nama & Catatan, ON/OFF, dan proteksi fail-safe saat KEBAKARAN',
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

      // 1. Klik kotak RELAY OFF -> pop-up Force Relay muncul dengan 3 kotak sensor & TANPA TextField
      await tester.tap(find.text('RELAY OFF'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(ForceRelayPopupDialog), findsOneWidget);
      expect(find.text('Force Relay'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(ForceRelayPopupDialog),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );
      for (final label in ['FLAME', 'SMOKE', 'TEMP']) {
        expect(
          find.descendant(
            of: find.byType(ForceRelayPopupDialog),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(
          of: find.byType(ForceRelayPopupDialog),
          matching: find.text('HUMIDITY'),
        ),
        findsNothing,
      );

      // 2. Aktifkan Force Relay ON
      await tester.tap(find.text('Force Relay ON'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Force Relay Aktif'), findsOneWidget);
      await tester.tap(find.text('Selesai'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(container.read(fireSystemProvider).activeDevice.isRelayOn, isTrue);
      expect(
        container.read(fireSystemProvider).activeDevice.isRelayForced,
        isTrue,
      );
      expect(find.text('RELAY ON'), findsOneWidget);

      // 3. Matikan kembali Force Relay lewat pop-up
      await tester.tap(find.text('RELAY ON'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Matikan Relay'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Force Relay Dimatikan'), findsOneWidget);
      await tester.tap(find.text('Selesai'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        container.read(fireSystemProvider).activeDevice.isRelayOn,
        isFalse,
      );
      expect(
        container.read(fireSystemProvider).activeDevice.isRelayForced,
        isFalse,
      );

      // 4. Proteksi fail-safe: saat KEBAKARAN aktif, Relay tidak boleh dimatikan sebelum Acknowledge
      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.kebakaran);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('RELAY ON'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text('Matikan Relay'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('Alarm kebakaran masih aktif'), findsOneWidget);
      expect(container.read(fireSystemProvider).activeDevice.isRelayOn, isTrue);
      await tester.tap(find.text('Batal'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
    },
  );
}
