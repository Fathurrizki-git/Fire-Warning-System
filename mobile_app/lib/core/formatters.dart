class AppFormatters {
  AppFormatters._();

  static const List<String> _daysId = [
    'Senin',
    'Selasa',
    'Rabu',
    'Kamis',
    'Jumat',
    'Sabtu',
    'Minggu',
  ];

  static const List<String> _monthsFullId = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  static const List<String> _monthsShortId = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// Contoh: `15:09:22`
  static String timeHms(DateTime dt) {
    final l = dt.toLocal();
    return '${_two(l.hour)}:${_two(l.minute)}:${_two(l.second)}';
  }

  /// Contoh: `15:09`
  static String timeHm(DateTime dt) {
    final l = dt.toLocal();
    return '${_two(l.hour)}:${_two(l.minute)}';
  }

  /// Contoh sesuai referensi UI: `Senin, 19 Oktober 2026`
  static String dayAndDateFullId(DateTime dt) {
    final l = dt.toLocal();
    final dayName = _daysId[l.weekday - 1];
    final monthName = _monthsFullId[l.month - 1];
    return '$dayName, ${l.day} $monthName ${l.year}';
  }

  /// Contoh: `25 Nov 2026, 15:09:22`
  static String dateTimeShortId(DateTime dt) {
    final l = dt.toLocal();
    return '${l.day} ${_monthsShortId[l.month - 1]} ${l.year}, ${timeHms(l)}';
  }

  /// Contoh: `25 Nov 2026`
  static String dateShortId(DateTime dt) {
    final l = dt.toLocal();
    return '${l.day} ${_monthsShortId[l.month - 1]} ${l.year}';
  }

  /// Contoh untuk sumbu X rentang 1 Bulan: `25 Nov`
  static String dayMonthShortId(DateTime dt) {
    final l = dt.toLocal();
    return '${_two(l.day)} ${_monthsShortId[l.month - 1]}';
  }

  /// Contoh sesuai footer kartu sensor referensi UI: `Last Update: 2 Second ago`
  static String lastUpdateLabel(DateTime? dt, {DateTime? now}) {
    if (dt == null) return 'Last Update: Never';
    final diff = (now ?? DateTime.now()).difference(dt);
    final sec = diff.inSeconds < 0 ? 0 : diff.inSeconds;
    if (sec < 60) {
      return 'Last Update: $sec Second ago';
    }
    if (diff.inMinutes < 60) {
      return 'Last Update: ${diff.inMinutes} Minute ago';
    }
    if (diff.inHours < 24) {
      return 'Last Update: ${diff.inHours} Hour ago';
    }
    return 'Last Update: ${diff.inDays} Day ago';
  }

  /// Contoh: `Baru saja`, `5 dtk lalu`, `2 mnt lalu`
  static String relativeTime(DateTime? dt, {DateTime? now}) {
    if (dt == null) return 'belum pernah';
    final diff = (now ?? DateTime.now()).difference(dt);
    if (diff.inSeconds < 5) return 'baru saja';
    if (diff.inSeconds < 60) return '${diff.inSeconds} dtk lalu';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
    return '${diff.inDays} hari lalu';
  }

  /// Angka desimal koma khas Indonesia (misal `48,2`)
  static String decimalComma(double value, {int digits = 1}) {
    return value.toStringAsFixed(digits).replaceAll('.', ',');
  }

  /// Parsing timestamp server Supabase (format WIB `YYYY-MM-DD HH:MM:SS` tanpa offset
  /// maupun ISO-8601 dengan offset) ke waktu lokal perangkat secara akurat.
  static DateTime? parseServerTimestamp(Object? raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    final hasZone = s.endsWith('Z') ||
        s.endsWith('z') ||
        RegExp(r'[+-]\d{2}(:?\d{2})?$').hasMatch(s);
    final normalized = s.contains('T') ? s : s.replaceFirst(' ', 'T');
    final parsed =
        DateTime.tryParse(hasZone ? normalized : '$normalized+07:00');
    return parsed?.toLocal();
  }
}
