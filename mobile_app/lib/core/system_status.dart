import 'package:material_ui/material_ui.dart';

/// Status utama sistem deteksi dini kebakaran.
/// Setiap status wajib ditampilkan dengan kombinasi Warna + Ikon + Teks.
enum SystemStatus {
  normal,
  waspada,
  kebakaran,
  fault,
  offline;

  String get code {
    switch (this) {
      case SystemStatus.normal:
        return 'NORMAL';
      case SystemStatus.waspada:
        return 'WASPADA';
      case SystemStatus.kebakaran:
        return 'KEBAKARAN';
      case SystemStatus.fault:
        return 'FAULT';
      case SystemStatus.offline:
        return 'OFFLINE';
    }
  }

  String get label {
    switch (this) {
      case SystemStatus.normal:
        return 'NORMAL';
      case SystemStatus.waspada:
        return 'WASPADA';
      case SystemStatus.kebakaran:
        return 'KEBAKARAN';
      case SystemStatus.fault:
        return 'FAULT (SENSOR)';
      case SystemStatus.offline:
        return 'OFFLINE';
    }
  }

  String get subtitle {
    switch (this) {
      case SystemStatus.normal:
        return 'Seluruh sensor panel berada dalam batas aman.';
      case SystemStatus.waspada:
        return '1 sensor melewati ambang batas ≥ 2 detik. Periksa kondisi panel.';
      case SystemStatus.kebakaran:
        return 'Indikasi kebakaran aktif! Segera periksa panel & lakukan penanganan.';
      case SystemStatus.fault:
        return ' Kegagalan pembacaan sensor/ADC atau nilai sinyal macet.';
      case SystemStatus.offline:
        return 'Perangkat ESP32 tidak mengirim data lebih dari 60 detik.';
    }
  }

  /// Gradasi seragam untuk kotak status utama (kartu jam) & kotak status tiap sensor
  LinearGradient get statusBoxGradient {
    switch (this) {
      case SystemStatus.normal:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF22C55E), Color(0xFF15803D)],
        );
      case SystemStatus.waspada:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF97316), Color(0xFFC2410C)],
        );
      case SystemStatus.kebakaran:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFEF4444), Color(0xFF991B1B)],
        );
      case SystemStatus.fault:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
        );
      case SystemStatus.offline:
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF94A3B8), Color(0xFF475569)],
        );
    }
  }

  /// Warna utama (kartu besar & aksen tegas)
  Color get primaryColor {
    switch (this) {
      case SystemStatus.normal:
        return const Color(0xFF16A34A); // Hijau
      case SystemStatus.waspada:
        return const Color(0xFFEA580C); // Oranye
      case SystemStatus.kebakaran:
        return const Color(0xFFDC2626); // Merah
      case SystemStatus.fault:
        return const Color(0xFF6D28D9); // Ungu tua
      case SystemStatus.offline:
        return const Color(0xFF64748B); // Abu-abu
    }
  }

  /// Warna latar lembut untuk badge/chip
  Color get softBackground {
    switch (this) {
      case SystemStatus.normal:
        return const Color(0xFFDCFCE7);
      case SystemStatus.waspada:
        return const Color(0xFFFFEDD5);
      case SystemStatus.kebakaran:
        return const Color(0xFFFEE2E2);
      case SystemStatus.fault:
        return const Color(0xFFEDE9FE);
      case SystemStatus.offline:
        return const Color(0xFFF1F5F9);
    }
  }

  /// Warna teks di atas latar lembut
  Color get onSoftBackground {
    switch (this) {
      case SystemStatus.normal:
        return const Color(0xFF166534);
      case SystemStatus.waspada:
        return const Color(0xFF9A3412);
      case SystemStatus.kebakaran:
        return const Color(0xFF991B1B);
      case SystemStatus.fault:
        return const Color(0xFF5B21B6);
      case SystemStatus.offline:
        return const Color(0xFF334155);
    }
  }

  IconData get icon {
    switch (this) {
      case SystemStatus.normal:
        return Icons.verified_user_rounded;
      case SystemStatus.waspada:
        return Icons.warning_amber_rounded;
      case SystemStatus.kebakaran:
        return Icons.local_fire_department_rounded;
      case SystemStatus.fault:
        return Icons.build_circle_rounded;
      case SystemStatus.offline:
        return Icons.cloud_off_rounded;
    }
  }

  bool get isCritical => this == SystemStatus.kebakaran;
  bool get isAbnormal => this != SystemStatus.normal;

  static SystemStatus fromString(String? raw) {
    switch (raw?.toUpperCase().trim()) {
      case 'NORMAL':
        return SystemStatus.normal;
      case 'WASPADA':
        return SystemStatus.waspada;
      case 'KEBAKARAN':
        return SystemStatus.kebakaran;
      case 'FAULT':
        return SystemStatus.fault;
      case 'OFFLINE':
      default:
        return SystemStatus.offline;
    }
  }
}
