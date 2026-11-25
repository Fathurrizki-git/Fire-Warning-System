/// Konfigurasi environment aplikasi yang dibaca lewat:
/// `flutter run --dart-define-from-file=env.json`
///
/// PENTING: Hanya simpan URL publik dan anon key di `env.json`.
/// Jangan pernah menaruh `service_role` key atau kunci server Firebase di sini.
class AppEnv {
  AppEnv._();

  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty &&
      !supabaseUrl.contains('YOUR_PROJECT_ID');
}
