import 'package:early_fire_warn_app/core/system_status.dart';
import 'package:early_fire_warn_app/main.dart';
import 'package:early_fire_warn_app/models/fire_device.dart';
import 'package:early_fire_warn_app/models/fire_reading.dart';
import 'package:early_fire_warn_app/providers/fire_system_provider.dart';
import 'package:early_fire_warn_app/widgets/kti_header_and_panel_bar.dart';
import 'package:early_fire_warn_app/widgets/trendline_chart_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Uji auto-slide Trendline 5 detik, pop-up lonceng Acknowledge, & grid 2x2 Trendline',
    (WidgetTester tester) async {
      // Gunakan ukuran layar HP Android standar (412 x 915 dp)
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

      // 1. Dashboard tampil dengan Trendline awal TEMPERATURE & hanya rentang 1 Hour
      expect(find.text('Panel Trafo 1'), findsOneWidget);
      expect(find.text('TEMPERATURE'), findsOneWidget);
      expect(find.text('1 Hour'), findsOneWidget);
      expect(find.text('1 Day'), findsNothing);
      expect(find.text('1 Month'), findsNothing);
      expect(find.text('Custom'), findsNothing);
      expect(find.text('NORMAL'), findsNWidgets(5)); // 1 kartu jam + 4 sensor (termasuk Humidity)
      expect(find.text('RELAY'), findsOneWidget);
      expect(find.text('RELAY OFF'), findsOneWidget);

      // Setelah 5 detik, Trendline Dashboard bergeser otomatis ke parameter berikutnya (FLAME)
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('TEMPERATURE'), findsNothing);
      expect(find.text('FLAME'), findsNWidgets(2)); // 1 di kartu sensor, 1 di judul Trendline

      // 2. Simulasikan KEBAKARAN -> Lonceng berkedip merah, klik buka Pop-up Dialog
      container
          .read(fireSystemProvider.notifier)
          .simulateStatus(SystemStatus.kebakaran);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        container.read(fireSystemProvider).hasUnacknowledgedFireAlarm,
        isTrue,
      );
      // Pastikan teks tambahan KLIK LONCENG UNTUK ACK sudah dihapus & Relay berubah jadi ON
      expect(find.textContaining('KLIK LONCENG'), findsNothing);
      expect(find.text('RELAY ON'), findsOneWidget);

      await tester.tap(find.byType(BlinkingBellBox));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Riwayat Notifikasi & Alarm'), findsOneWidget);
      await tester.tap(find.text('Acknowledge').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.enterText(find.byType(TextField).at(0), 'Rizki');
      await tester.enterText(
        find.byType(TextField).at(1),
        'Panel Trafo 1 aman terkendali.',
      );
      final confirmBtn = find.text('Konfirmasi Acknowledge');
      await Scrollable.ensureVisible(
        tester.element(confirmBtn),
        alignment: 0.5,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(confirmBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        container.read(fireSystemProvider).hasUnacknowledgedFireAlarm,
        isFalse,
      );

      // Tutup pop-up dialog
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 3. Pindah ke tab Trendline dengan animasi -> cek 4 pilihan 2x2 & tanpa Custom
      await tester.tap(find.text('Trendline').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.text('Pilih Parameter Trendline'), findsOneWidget);
      expect(find.text('Suhu (°C)'), findsOneWidget);
      expect(find.text('Flame (%)'), findsOneWidget);
      expect(find.text('Smoke (%)'), findsOneWidget);
      expect(find.text('Humidity (%)'), findsOneWidget);
      expect(find.text('Pemilihan Rentang Waktu'), findsOneWidget);
      expect(find.text('Batas Atas Sumbu Y'), findsOneWidget);
      expect(find.text('Manual'), findsOneWidget);
      expect(find.text('Custom'), findsNothing);

      // Uji klik mode Manual batas atas Sumbu Y & transisi rentang 1 Month -> 1 Day -> 1 Hour
      await tester.tap(find.text('Manual'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Batas Atas'), findsOneWidget);

      await tester.tap(find.text('1 Month').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('1 Day').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('1 Hour').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // 4. Pindah ke tab Setting -> uji tombol Simpan Konfigurasi & pop-up animasi
      await tester.pump(const Duration(seconds: 4)); // Tunggu snackbar sebelumnya hilang
      await tester.tap(find.text('Setting'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      final saveBtn = find.text('Simpan Konfigurasi');
      expect(saveBtn, findsOneWidget);
      await Scrollable.ensureVisible(tester.element(saveBtn), alignment: 0.3);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(saveBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));

      expect(find.text('Konfigurasi Tersimpan'), findsOneWidget);
      await tester.tap(find.text('Mengerti'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 5. Pastikan slot waktu yang belum memiliki data rekaman bernilai 0 (hasData == false)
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
