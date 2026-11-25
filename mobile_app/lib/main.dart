import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/app_env.dart';
import 'core/app_theme.dart';
import 'screens/main_shell_screen.dart';
import 'services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final supabaseReady = AppEnv.isSupabaseConfigured;
  if (supabaseReady) {
    await Supabase.initialize(
      url: AppEnv.supabaseUrl,
      publishableKey: AppEnv.supabaseAnonKey,
    );
  }

  await PushNotificationService.instance.initialize(
    isSupabaseReady: supabaseReady,
  );

  runApp(const ProviderScope(child: EarlyFireWarnApp()));
}

class EarlyFireWarnApp extends StatelessWidget {
  const EarlyFireWarnApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Early Fire Warning - PT KTI',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const MainShellScreen(),
    );
  }
}
