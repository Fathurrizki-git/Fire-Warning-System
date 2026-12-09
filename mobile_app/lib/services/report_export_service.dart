import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/fire_device.dart';
import '../models/fire_event.dart';
import '../models/fire_reading.dart';
import '../providers/fire_system_provider.dart';

/// Jenis tabel data yang dapat diunduh sebagai Report CSV.
enum ReportDataType {
  sensorReadings('Data Sensor'),
  eventHistory('Riwayat Kejadian');

  final String label;
  const ReportDataType(this.label);
}

/// Pilihan preset rentang waktu pengambilan data Report CSV.
enum ReportRangePreset {
  oneHour('1 Jam'),
  oneDay('24 Jam'),
  sevenDays('7 Hari'),
  thirtyDays('30 Hari'),
  custom('Kustom');

  final String label;
  const ReportRangePreset(this.label);
}

/// Pilihan kolom data untuk export tabel `fire_readings` (Data Sensor).
enum ReportSensorField {
  flame('Flame (% & V)'),
  smoke('Smoke (% & V)'),
  temperature('Temperature (°C)'),
  tempRateOfRise('Rate of Rise (°C/m)'),
  humidity('Humidity (%)'),
  status('Status Sistem');

  final String label;
  const ReportSensorField(this.label);
}

/// Pilihan kolom data untuk export tabel `fire_events` (Riwayat Kejadian).
enum ReportEventField {
  statusChange('Status'),
  triggerReason('Keterangan'),
  flame('Flame (% & V)'),
  smoke('Smoke (% & V)'),
  temperature('Temperature (°C)'),
  humidity('Humidity (%)'),
  acknowledgeInfo('Info Acknowledge');

  final String label;
  const ReportEventField(this.label);
}

class ReportExportResult {
  final String fileName;
  final String savedPath;
  final String? contentUri;
  final int rowCount;
  final String csvContent;

  const ReportExportResult({
    required this.fileName,
    required this.savedPath,
    this.contentUri,
    required this.rowCount,
    required this.csvContent,
  });

  bool get canShare => contentUri != null && contentUri!.isNotEmpty;
}

typedef ReportCsvWriterOverride =
    Future<({String savedPath, String? contentUri})> Function(
      String fileName,
      String csvContent,
    );

class ReportExportService {
  ReportExportService._();
  static final ReportExportService instance = ReportExportService._();

  static const MethodChannel _channel = MethodChannel(
    'id.earlyfirewarn/report_export',
  );
  static const int _pageSize = 1000;
  static const int _maxRows = 50000;

  @visibleForTesting
  ReportCsvWriterOverride? debugWriterOverride;

  /// Menghitung batas waktu awal dan akhir berdasarkan preset atau rentang kustom.
  static (DateTime start, DateTime end) resolveRange({
    required ReportRangePreset preset,
    required DateTime customStart,
    required DateTime customEnd,
    DateTime? now,
  }) {
    final anchor = now ?? DateTime.now();
    switch (preset) {
      case ReportRangePreset.oneHour:
        return (anchor.subtract(const Duration(hours: 1)), anchor);
      case ReportRangePreset.oneDay:
        return (anchor.subtract(const Duration(hours: 24)), anchor);
      case ReportRangePreset.sevenDays:
        return (anchor.subtract(const Duration(days: 7)), anchor);
      case ReportRangePreset.thirtyDays:
        return (anchor.subtract(const Duration(days: 30)), anchor);
      case ReportRangePreset.custom:
        return (customStart, customEnd);
    }
  }

  /// Format timestamp WIB tanpa offset (`YYYY-MM-DD HH:MM:SS`) agar cocok 100%
  /// dengan kolom `timestamp without time zone` (WIB) pada Supabase.
  static String formatWibTimestamp(DateTime dt) {
    final wib = dt.toUtc().add(const Duration(hours: 7));
    String p2(int v) => v.toString().padLeft(2, '0');
    return '${wib.year}-${p2(wib.month)}-${p2(wib.day)} '
        '${p2(wib.hour)}:${p2(wib.minute)}:${p2(wib.second)}';
  }

  static String _escapeCsvCell(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _csvRow(List<String> cells) =>
      cells.map(_escapeCsvCell).join(',');

  static String _sanitizeFileSegment(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_');
    return cleaned.isEmpty ? 'device' : cleaned;
  }

  static String buildFileName({
    required ReportDataType dataType,
    required String deviceCode,
    DateTime? now,
  }) {
    final wib = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
    String p2(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${wib.year}${p2(wib.month)}${p2(wib.day)}_${p2(wib.hour)}${p2(wib.minute)}${p2(wib.second)}';
    final prefix = dataType == ReportDataType.sensorReadings
        ? 'report_sensor'
        : 'report_kejadian';
    return '${prefix}_${_sanitizeFileSegment(deviceCode)}_$stamp.csv';
  }

  /// Menyusun isi CSV (UTF-8 + BOM agar rapi di Excel) untuk `fire_readings`.
  static String buildSensorReadingsCsv({
    required FireDevice device,
    required List<FireReading> readings,
    required Set<ReportSensorField> selectedFields,
  }) {
    final headers = <String>[
      'Waktu (WIB)',
      'Perangkat',
      if (selectedFields.contains(ReportSensorField.flame)) ...[
        'Flame (%)',
        'Flame (V)',
      ],
      if (selectedFields.contains(ReportSensorField.smoke)) ...[
        'Smoke (%)',
        'Smoke (V)',
      ],
      if (selectedFields.contains(ReportSensorField.temperature))
        'Temperature (°C)',
      if (selectedFields.contains(ReportSensorField.tempRateOfRise))
        'Rate of Rise (°C/menit)',
      if (selectedFields.contains(ReportSensorField.humidity)) 'Humidity (%)',
      if (selectedFields.contains(ReportSensorField.status)) 'Status',
    ];

    final buf = StringBuffer('\uFEFF');
    buf.writeln(_csvRow(headers));

    final t = device.thresholds;
    for (final r in readings) {
      final row = <String>[
        formatWibTimestamp(r.recordedAt),
        '${device.name} (${device.deviceCode})',
        if (selectedFields.contains(ReportSensorField.flame)) ...[
          r.flamePercent(t).toStringAsFixed(1),
          r.flameVoltage.toStringAsFixed(3),
        ],
        if (selectedFields.contains(ReportSensorField.smoke)) ...[
          r.smokePercent(t).toStringAsFixed(1),
          r.smokeVoltage.toStringAsFixed(3),
        ],
        if (selectedFields.contains(ReportSensorField.temperature))
          r.temperature.toStringAsFixed(2),
        if (selectedFields.contains(ReportSensorField.tempRateOfRise))
          r.tempRateOfRise.toStringAsFixed(2),
        if (selectedFields.contains(ReportSensorField.humidity))
          r.humidity.toStringAsFixed(1),
        if (selectedFields.contains(ReportSensorField.status)) r.status.code,
      ];
      buf.writeln(_csvRow(row));
    }

    return buf.toString();
  }

  /// Menyusun isi CSV (UTF-8 + BOM agar rapi di Excel) untuk `fire_events`.
  static String buildEventHistoryCsv({
    required FireDevice device,
    required List<FireEvent> events,
    required Set<ReportEventField> selectedFields,
  }) {
    final headers = <String>[
      'Waktu Kejadian (WIB)',
      'Perangkat',
      if (selectedFields.contains(ReportEventField.statusChange)) ...[
        'Status Sebelum',
        'Status Baru',
      ],
      if (selectedFields.contains(ReportEventField.triggerReason)) 'Keterangan',
      if (selectedFields.contains(ReportEventField.flame)) ...[
        'Flame (%)',
        'Flame (V)',
      ],
      if (selectedFields.contains(ReportEventField.smoke)) ...[
        'Smoke (%)',
        'Smoke (V)',
      ],
      if (selectedFields.contains(ReportEventField.temperature))
        'Temperature (°C)',
      if (selectedFields.contains(ReportEventField.humidity)) 'Humidity (%)',
      if (selectedFields.contains(ReportEventField.acknowledgeInfo)) ...[
        'Waktu Acknowledge (WIB)',
        'Nama Pemeriksa',
        'Catatan Pemeriksaan',
      ],
    ];

    final buf = StringBuffer('\uFEFF');
    buf.writeln(_csvRow(headers));

    final t = device.thresholds;
    for (final e in events) {
      final row = <String>[
        formatWibTimestamp(e.createdAt),
        '${device.name} (${device.deviceCode})',
        if (selectedFields.contains(ReportEventField.statusChange)) ...[
          e.previousStatus?.code ?? '-',
          e.newStatus.code,
        ],
        if (selectedFields.contains(ReportEventField.triggerReason))
          e.triggerReason,
        if (selectedFields.contains(ReportEventField.flame)) ...[
          t.flameVoltToPercent(e.flameVoltage).toStringAsFixed(1),
          e.flameVoltage.toStringAsFixed(3),
        ],
        if (selectedFields.contains(ReportEventField.smoke)) ...[
          t.smokeVoltToPercent(e.smokeVoltage).toStringAsFixed(1),
          e.smokeVoltage.toStringAsFixed(3),
        ],
        if (selectedFields.contains(ReportEventField.temperature))
          e.temperature.toStringAsFixed(2),
        if (selectedFields.contains(ReportEventField.humidity))
          e.humidity.toStringAsFixed(1),
        if (selectedFields.contains(ReportEventField.acknowledgeInfo)) ...[
          e.acknowledgedAt != null ? formatWibTimestamp(e.acknowledgedAt!) : '',
          e.acknowledgedBy ?? '',
          e.ackNote ?? '',
        ],
      ];
      buf.writeln(_csvRow(row));
    }

    return buf.toString();
  }

  /// Mengambil data sesuai rentang & pilihan kolom dari Supabase (atau data lokal
  /// saat Simulation Mode aktif), lalu menyimpannya sebagai file `.csv`.
  Future<ReportExportResult> exportReport({
    required FireSystemState state,
    required ReportDataType dataType,
    required DateTime start,
    required DateTime end,
    required Set<ReportSensorField> sensorFields,
    required Set<ReportEventField> eventFields,
    ValueChanged<String>? onProgress,
  }) async {
    if (state.hasNoInternet) {
      throw Exception('Koneksi internet tidak tersedia.');
    }
    if (!end.isAfter(start)) {
      throw Exception('Waktu selesai harus lebih besar dari waktu mulai.');
    }
    if (dataType == ReportDataType.sensorReadings && sensorFields.isEmpty) {
      throw Exception('Pilih minimal 1 kolom data sensor untuk diunduh.');
    }
    if (dataType == ReportDataType.eventHistory && eventFields.isEmpty) {
      throw Exception('Pilih minimal 1 kolom riwayat kejadian untuk diunduh.');
    }

    final device = state.activeDevice;
    late final String csvContent;
    late final int rowCount;

    if (dataType == ReportDataType.sensorReadings) {
      final readings = state.isUsingDummyMode
          ? _filterLocalReadings(state.readingsHistory, device.id, start, end)
          : await _fetchReadingsFromSupabase(
              deviceId: device.id,
              start: start,
              end: end,
              onProgress: onProgress,
            );
      rowCount = readings.length;
      if (rowCount == 0) {
        throw Exception(
          'Tidak ada data sensor pada rentang waktu yang dipilih.',
        );
      }
      onProgress?.call('Menyusun file CSV ($rowCount baris)...');
      csvContent = buildSensorReadingsCsv(
        device: device,
        readings: readings,
        selectedFields: sensorFields,
      );
    } else {
      final events = state.isUsingDummyMode
          ? _filterLocalEvents(state.events, device.id, start, end)
          : await _fetchEventsFromSupabase(
              deviceId: device.id,
              start: start,
              end: end,
              onProgress: onProgress,
            );
      rowCount = events.length;
      if (rowCount == 0) {
        throw Exception(
          'Tidak ada riwayat kejadian pada rentang waktu yang dipilih.',
        );
      }
      onProgress?.call('Menyusun file CSV ($rowCount baris)...');
      csvContent = buildEventHistoryCsv(
        device: device,
        events: events,
        selectedFields: eventFields,
      );
    }

    final fileName = buildFileName(
      dataType: dataType,
      deviceCode: device.deviceCode,
    );

    onProgress?.call('Menyimpan ke folder Downloads...');
    final saved = await _saveCsvFile(fileName, csvContent);

    return ReportExportResult(
      fileName: fileName,
      savedPath: saved.savedPath,
      contentUri: saved.contentUri,
      rowCount: rowCount,
      csvContent: csvContent,
    );
  }

  Future<void> shareSavedReport(ReportExportResult result) async {
    if (!result.canShare || kIsWeb || !Platform.isAndroid) return;
    await _channel.invokeMethod<bool>('shareSavedFile', {
      'uri': result.contentUri,
      'fileName': result.fileName,
    });
  }

  List<FireReading> _filterLocalReadings(
    List<FireReading> source,
    String deviceId,
    DateTime start,
    DateTime end,
  ) {
    final list = source
        .where(
          (r) =>
              r.deviceId == deviceId &&
              !r.recordedAt.isBefore(start) &&
              !r.recordedAt.isAfter(end),
        )
        .toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    return list;
  }

  List<FireEvent> _filterLocalEvents(
    List<FireEvent> source,
    String deviceId,
    DateTime start,
    DateTime end,
  ) {
    final list = source
        .where(
          (e) =>
              e.deviceId == deviceId &&
              !e.createdAt.isBefore(start) &&
              !e.createdAt.isAfter(end),
        )
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  Future<List<FireReading>> _fetchReadingsFromSupabase({
    required String deviceId,
    required DateTime start,
    required DateTime end,
    ValueChanged<String>? onProgress,
  }) async {
    final supabase = Supabase.instance.client;
    final startStr = formatWibTimestamp(start);
    final endStr = formatWibTimestamp(end);
    final results = <FireReading>[];

    int offset = 0;
    while (offset < _maxRows) {
      onProgress?.call(
        results.isEmpty
            ? 'Mengambil data dari database...'
            : 'Mengambil data (${results.length} baris)...',
      );
      final rows = await supabase
          .from('fire_readings')
          .select()
          .eq('device_id', deviceId)
          .gte('recorded_at', startStr)
          .lte('recorded_at', endStr)
          .order('recorded_at', ascending: true)
          .range(offset, offset + _pageSize - 1)
          .timeout(const Duration(seconds: 15));

      if (rows.isEmpty) break;
      for (final row in rows) {
        results.add(FireReading.fromJson(row));
      }
      if (rows.length < _pageSize) break;
      offset += _pageSize;
    }

    return results;
  }

  Future<List<FireEvent>> _fetchEventsFromSupabase({
    required String deviceId,
    required DateTime start,
    required DateTime end,
    ValueChanged<String>? onProgress,
  }) async {
    final supabase = Supabase.instance.client;
    final startStr = formatWibTimestamp(start);
    final endStr = formatWibTimestamp(end);
    final results = <FireEvent>[];

    int offset = 0;
    while (offset < _maxRows) {
      onProgress?.call(
        results.isEmpty
            ? 'Mengambil riwayat kejadian...'
            : 'Mengambil data (${results.length} baris)...',
      );
      final rows = await supabase
          .from('fire_events')
          .select()
          .eq('device_id', deviceId)
          .gte('created_at', startStr)
          .lte('created_at', endStr)
          .order('created_at', ascending: true)
          .range(offset, offset + _pageSize - 1)
          .timeout(const Duration(seconds: 15));

      if (rows.isEmpty) break;
      for (final row in rows) {
        results.add(FireEvent.fromJson(row));
      }
      if (rows.length < _pageSize) break;
      offset += _pageSize;
    }

    return results;
  }

  Future<({String savedPath, String? contentUri})> _saveCsvFile(
    String fileName,
    String csvContent,
  ) async {
    if (debugWriterOverride != null) {
      return debugWriterOverride!(fileName, csvContent);
    }

    if (!kIsWeb && Platform.isAndroid) {
      final resp = await _channel.invokeMapMethod<String, dynamic>(
        'saveCsvToDownloads',
        {'fileName': fileName, 'content': csvContent},
      );
      final savedPath =
          resp?['savedPath']?.toString() ?? 'Download/EarlyFireWarning/$fileName';
      final uri = resp?['uri']?.toString();
      return (savedPath: savedPath, contentUri: uri);
    }

    // Fallback untuk Windows / macOS / Linux desktop
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    final targetDir = Directory(
      home != null && home.isNotEmpty
          ? '$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}EarlyFireWarning'
          : '${Directory.systemTemp.path}${Platform.pathSeparator}EarlyFireWarning',
    );
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }
    final outFile = File('${targetDir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsString(csvContent);
    return (savedPath: outFile.path, contentUri: null);
  }
}
