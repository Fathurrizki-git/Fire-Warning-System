import 'package:material_ui/material_ui.dart';

class AppTheme {
  AppTheme._();

  static const Color navyDark = Color(0xFF1B2338);
  static const Color borderSlate = Color(0xFF2B364B);
  static const Color glassFillTop = Color(0xB8F4F9FF);
  static const Color glassFillBottom = Color(0x9EE1EFFC);

  static const LinearGradient glassCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [glassFillTop, glassFillBottom],
  );

  static BoxDecoration panelBoxDecoration({
    Color? color,
    Gradient? gradient,
    double radius = 14,
    Color borderColor = borderSlate,
    double borderWidth = 1.05,
  }) {
    return BoxDecoration(
      color: gradient == null && color != null ? color : null,
      gradient: color == null ? (gradient ?? glassCardGradient) : null,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor, width: borderWidth),
      boxShadow: [
        BoxShadow(
          color: navyDark.withValues(alpha: 0.05),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    );
  }

  static ThemeData get lightTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: navyDark,
      brightness: Brightness.light,
      surface: const Color(0xFFF4F9FF),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFEAF3FC),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.88),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: borderSlate, width: 1.0),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF94A3B8), width: 1.0),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: navyDark, width: 1.5),
        ),
      ),
    );
  }
}
