import 'dart:convert';
import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_sync_service.dart';
import 'doh_http_client.dart';
import 'local_notification_service.dart';

/// Top-level handler required by Firebase Messaging for closed/background pushes.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

/// Manages Firebase Cloud Messaging (Android) for instant closed-app push alerts.
/// Safely no-ops on Windows/Web so desktop builds continue working unchanged.
class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  bool _initialized = false;
  VoidCallback? _onOpenCenter;

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Future<void> init() async {
    if (_initialized || !_isAndroid) return;
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );

      // Foreground push -> show OS banner immediately + avoid duplicate pull alert.
      FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
        final noticeId = (message.data['notice_id'] ?? '').toString().trim();
        if (noticeId.isNotEmpty) {
          await LocalNotificationService.instance.markIdsAsSeen([noticeId]);
        }

        final title = message.notification?.title ??
            (message.data['title'] ?? 'SkulEdu Notification').toString();
        final body = message.notification?.body ??
            (message.data['body'] ?? '').toString();

        await LocalNotificationService.instance.showPopup(
          idKey: noticeId.isNotEmpty
              ? noticeId
              : 'fcm_${DateTime.now().millisecondsSinceEpoch}',
          title: title,
          body: body,
        );

        // Pull the new notice into local SQLite immediately.
        ApiSyncService.triggerImmediateSync();
      });

      // Tapping a push notification when app was in background.
      FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        _onOpenCenter?.call();
      });

      // Cold-start tap from a closed app.
      final initialMsg = await messaging.getInitialMessage();
      if (initialMsg != null) {
        _onOpenCenter?.call();
      }

      // Re-register automatically whenever FCM rotates the device token.
      messaging.onTokenRefresh.listen((newToken) {
        _sendTokenToServer(newToken);
      });

      _initialized = true;
    } catch (e) {
      debugPrint('PushNotificationService init skipped: $e');
    }
  }

  void attachOpenHandler(VoidCallback handler) {
    _onOpenCenter = handler;
  }

  void detachOpenHandler() {
    _onOpenCenter = null;
  }

  /// Registers this Android device's FCM token under the signed-in user/school.
  Future<void> syncDeviceTokenWithServer() async {
    if (!_isAndroid) return;
    if (!_initialized) await init();
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.trim().isNotEmpty) {
        await _sendTokenToServer(token.trim());
      }
    } catch (e) {
      debugPrint('FCM getToken skipped: $e');
    }
  }

  /// Removes this device's FCM token on logout so the next user doesn't get stale alerts.
  Future<void> unregisterDeviceToken() async {
    if (!_isAndroid || !_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('auth_token');
      if (authToken == null || authToken.isEmpty) return;

      final fcmToken = await FirebaseMessaging.instance.getToken();
      if (fcmToken == null || fcmToken.trim().isEmpty) return;

      final baseUrl = await ApiSyncService.getBaseUrl();
      await DohHttpClient.post(
        Uri.parse('$baseUrl/device-tokens/unregister'),
        headers: {
          'Authorization': 'Bearer $authToken',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({'fcm_token': fcmToken.trim()}),
        timeout: const Duration(seconds: 10),
      );
    } catch (_) {
      // Never block logout if offline.
    }
  }

  Future<void> _sendTokenToServer(String fcmToken) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final authToken = prefs.getString('auth_token');
      final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
      if (authToken == null || authToken.isEmpty || isDemo) return;

      final baseUrl = await ApiSyncService.getBaseUrl();
      await DohHttpClient.post(
        Uri.parse('$baseUrl/device-tokens'),
        headers: {
          'Authorization': 'Bearer $authToken',
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'fcm_token': fcmToken,
          'platform': 'android',
        }),
        timeout: const Duration(seconds: 15),
      );
    } catch (_) {
      // Will retry automatically on next app launch / reconnect.
    }
  }
}