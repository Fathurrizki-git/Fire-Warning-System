import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Handler background tingkat atas (wajib top-level & diberi pragma entry-point)
/// agar pesan FCM tetap tertangani ketika aplikasi ditutup / background.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Abaikan jika sudah terinisialisasi oleh engine native
  }
}

class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  /// Wajib sama persis dengan `channel_id` pada Edge Function `send-fire-push`
  /// dan `AndroidManifest.xml`.
  static const String alarmChannelId = 'early_fire_alarm_v2';
  static const String alarmChannelName = 'Early Fire Warning Alarm';
  static const String alarmChannelDesc =
      'Notifikasi darurat deteksi dini kebakaran panel listrik PT KTI';

  static final Int64List _alarmVibrationPattern = Int64List.fromList([
    0,
    600,
    250,
    600,
    250,
    800,
  ]);

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  final StreamController<String?> _openPopupController =
      StreamController<String?>.broadcast();

  bool _initialized = false;
  bool _pendingPopupFromColdStart = false;
  String? _pendingColdStartEventId;
  String? _fcmToken;
  bool _isTokenRegisteredInSupabase = false;

  final ValueNotifier<String> statusNotifier = ValueNotifier<String>(
    'Menunggu Perangkat',
  );

  Stream<String?> get onNotificationTapStream => _openPopupController.stream;
  String? get fcmToken => _fcmToken;
  bool get isTokenRegistered => _isTokenRegisteredInSupabase;

  /// Dipanggil oleh `MainShellScreen` saat frame pertama selesai digambar
  /// untuk mengecek apakah aplikasi baru saja dibuka dari tap notifikasi saat mati.
  (bool, String?) consumePendingColdStart() {
    if (_pendingPopupFromColdStart) {
      _pendingPopupFromColdStart = false;
      final eventId = _pendingColdStartEventId;
      _pendingColdStartEventId = null;
      return (true, eventId);
    }
    return (false, null);
  }

  /// Memicu pembukaan notifikasi secara terprogram (termasuk untuk pengujian widget).
  void simulateTapNotification({String? eventId}) {
    _openPopupController.add(eventId);
  }

  Future<void> initialize({required bool isSupabaseReady}) async {
    if (_initialized || kIsWeb || !Platform.isAndroid) return;

    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('Firebase init dilewati/gagal: $e');
      return;
    }

    _initialized = true;
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    // 1. Inisialisasi Flutter Local Notifications & Channel Prioritas Maksimum
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidInit);

    await _localNotifications.initialize(
      settings: initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        _openPopupController.add(response.payload);
      },
    );

    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(
        AndroidNotificationChannel(
          alarmChannelId,
          alarmChannelName,
          description: alarmChannelDesc,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
          vibrationPattern: _alarmVibrationPattern,
          enableLights: true,
        ),
      );
      await androidPlugin.requestNotificationsPermission();
    }

    // 2. Minta izin FCM
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      criticalAlert: true,
    );

    // 3. Tampilkan notifikasi heads-up nyaring saat aplikasi sedang dibuka (foreground)
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final notification = message.notification;
      final title =
          notification?.title ??
          'PERINGATAN PANEL - ${message.data['new_status'] ?? 'ALARM'}';
      final body =
          notification?.body ??
          (message.data['trigger_reason']?.toString() ??
              'Terjadi perubahan status pada panel.');

      showForegroundAlarmNotification(
        title: title,
        body: body,
        payload: message.data['event_id']?.toString(),
      );
    });

    // 4. Jika user men-tap notifikasi saat aplikasi di background -> buka pop-up lonceng
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      _openPopupController.add(message.data['event_id']?.toString());
    });

    // 5. Cek apakah aplikasi dibuka dari kondisi tertutup total lewat tap notifikasi
    final initialMessage = await messaging.getInitialMessage();
    if (initialMessage != null) {
      _pendingPopupFromColdStart = true;
      _pendingColdStartEventId = initialMessage.data['event_id']?.toString();
    }

    // 6. Ambil & daftarkan FCM Registration Token ke Supabase RPC `register_push_token`
    // (tetap memakai getToken/onTokenRefresh karena Edge Function `send-fire-push`
    // mengirim ke field `message.token` pada endpoint FCM HTTP v1).
    try {
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _fcmToken = token;
        statusNotifier.value = 'FCM Aktif (Menyambung...)';
        if (isSupabaseReady) {
          await _registerTokenToSupabase(token);
        } else {
          statusNotifier.value = 'FCM Aktif (Mode Lokal)';
        }
      }
    } catch (e) {
      statusNotifier.value = 'Gagal Ambil Token FCM';
      debugPrint('Gagal mengambil FCM token: $e');
    }

    // ignore: deprecated_member_use
    messaging.onTokenRefresh.listen((newToken) {
      _fcmToken = newToken;
      if (isSupabaseReady) {
        _registerTokenToSupabase(newToken);
      }
    });
  }

  Future<void> _registerTokenToSupabase(String token) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String? installLabel = prefs.getString('efw_device_install_label');
      if (installLabel == null || installLabel.isEmpty) {
        final suffix = (1000 + Random().nextInt(9000)).toString();
        installLabel = 'Android-KTI-$suffix';
        await prefs.setString('efw_device_install_label', installLabel);
      }

      await Supabase.instance.client.rpc(
        'register_push_token',
        params: {
          'p_fcm_token': token,
          'p_device_label': installLabel,
        },
      );
      _isTokenRegisteredInSupabase = true;
      statusNotifier.value = 'Aktif (FCM Terdaftar)';
    } catch (e) {
      statusNotifier.value = 'Gagal Daftar ke Supabase';
      debugPrint('Gagal mendaftarkan token ke Supabase: $e');
    }
  }

  Future<void> showForegroundAlarmNotification({
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!_initialized) return;

    HapticFeedback.vibrate();

    final androidDetails = AndroidNotificationDetails(
      alarmChannelId,
      alarmChannelName,
      channelDescription: alarmChannelDesc,
      importance: Importance.max,
      priority: Priority.max,
      visibility: NotificationVisibility.public,
      playSound: true,
      enableVibration: true,
      vibrationPattern: _alarmVibrationPattern,
      ticker: 'Early Fire Warning Alarm',
    );

    await _localNotifications.show(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(android: androidDetails),
      payload: payload,
    );
  }
}
