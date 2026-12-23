import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/license_manager.dart';

/// Handles real OS-level pop-up notifications on Android & Windows.
/// Also prepares the high-importance Android channel used by FCM push alerts.
class LocalNotificationService {
  LocalNotificationService._();
  static final LocalNotificationService instance = LocalNotificationService._();

  static const String channelId = 'skuledu_alerts';
  static const String channelName = 'SkulEdu Alerts & Notices';
  static const String channelDescription =
      'School announcements, deadlines, and urgent SkulEdu updates';

  static const String _seenIdsKey = 'seen_os_notification_ids';
  static const String _lastLicenseAlertKey = 'last_license_os_alert';
  static const int _maxStoredIds = 300;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _pendingOpenCenter = false;
  VoidCallback? _onOpenNotificationsCenter;

  bool get _isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isWindows);

  Future<void> init() async {
    if (_initialized || !_isSupportedPlatform) return;

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const windowsSettings = WindowsInitializationSettings(
      appName: 'SkulEdu',
      appUserModelId: 'com.skuledu.app',
      guid: '9e4c2a1b-7d3f-4c88-a2b1-5e6d7f8a9b0c',
    );

    const initSettings = InitializationSettings(
      android: androidSettings,
      windows: windowsSettings,
    );

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (NotificationResponse response) {
          _handleNotificationTap();
        },
      );

      if (Platform.isAndroid) {
        final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.createNotificationChannel(
          const AndroidNotificationChannel(
            channelId,
            channelName,
            description: channelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
          ),
        );
      }

      // Handle cold-start launch triggered by tapping a notification.
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp ?? false) {
        _pendingOpenCenter = true;
      }

      _initialized = true;
    } catch (e) {
      debugPrint('LocalNotificationService init skipped: $e');
    }
  }

  /// Registers the UI handler to open the Notifications Center when tapped.
  void attachOpenHandler(VoidCallback handler) {
    _onOpenNotificationsCenter = handler;
    if (_pendingOpenCenter) {
      _pendingOpenCenter = false;
      handler();
    }
  }

  void detachOpenHandler() {
    _onOpenNotificationsCenter = null;
  }

  void _handleNotificationTap() {
    if (_onOpenNotificationsCenter != null) {
      _onOpenNotificationsCenter!.call();
    } else {
      _pendingOpenCenter = true;
    }
  }

  /// Requests Android 13+ runtime POST_NOTIFICATIONS permission.
  Future<bool> requestPermission() async {
    if (!_isSupportedPlatform) return false;
    if (!_initialized) await init();
    if (Platform.isAndroid) {
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidPlugin?.requestNotificationsPermission();
      return granted ?? true;
    }
    return true;
  }

  /// Shows an immediate OS pop-up banner with sound & vibration.
  Future<void> showPopup({
    required String idKey,
    required String title,
    required String body,
    String payload = 'open_notifications',
  }) async {
    if (!_isSupportedPlatform) return;
    if (!_initialized) await init();

    final notificationId = idKey.hashCode & 0x7fffffff;

    const androidDetails = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      styleInformation: BigTextStyleInformation(''),
    );

    const details = NotificationDetails(
      android: androidDetails,
      windows: WindowsNotificationDetails(),
    );

    try {
      await _plugin.show(
        id: notificationId,
        title: title.trim().isEmpty ? 'SkulEdu Notification' : title.trim(),
        body: body.trim(),
        notificationDetails: details,
        payload: payload,
      );
    } catch (e) {
      debugPrint('LocalNotificationService showPopup failed: $e');
    }
  }

  /// Marks specific notice IDs as already seen (e.g., notices posted by this user).
  Future<void> markIdsAsSeen(Iterable<String> ids) async {
    final cleaned = ids.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (cleaned.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final existing = (prefs.getStringList(_seenIdsKey) ?? const []).toList();
    final seenSet = existing.toSet();

    for (final id in cleaned) {
      if (seenSet.add(id)) {
        existing.add(id);
      }
    }

    final trimmed = existing.length > _maxStoredIds
        ? existing.sublist(existing.length - _maxStoredIds)
        : existing;
    await prefs.setStringList(_seenIdsKey, trimmed);
  }

  /// Checks newly pulled school_notifications and pops OS alerts once per notice.
  Future<void> notifyNewNotices(List<Map<String, dynamic>> pulledNotices) async {
    if (pulledNotices.isEmpty || !_isSupportedPlatform) return;

    final prefs = await SharedPreferences.getInstance();
    final role = (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
    final userId = (prefs.getString('user_id') ?? 'local_user').trim();
    final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
    if (role == 'super_admin' && !isDemo) return;

    final isAdminViewer =
        role == 'school_admin' || role == 'admin' || (role == 'super_admin' && isDemo);

    final existingSeen = (prefs.getStringList(_seenIdsKey) ?? const []).toList();
    final seenSet = existingSeen.toSet();
    final toAlert = <Map<String, dynamic>>[];
    final newSeenIds = <String>[];

    for (final item in pulledNotices) {
      final id = (item['id'] ?? '').toString().trim();
      if (id.isEmpty || seenSet.contains(id)) continue;

      seenSet.add(id);
      newSeenIds.add(id);

      final target = (item['target_role'] ?? 'all').toString().toLowerCase().trim();
      final ownParentTag = 'parent:${userId.toLowerCase()}';
      if (role == 'parent') {
        if (target != ownParentTag && target != 'parents' && target != 'parent') continue;
      } else {
        if (target.startsWith('parent:')) continue;
        if (target != 'all' && target != role && !isAdminViewer) continue;
      }

      final readBy = (item['read_by_users'] ?? '')
          .toString()
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      if (readBy.map((e) => e.toLowerCase()).contains(userId.toLowerCase())) continue;

      toAlert.add(item);
    }

    if (newSeenIds.isNotEmpty) {
      final updated = [...existingSeen, ...newSeenIds];
      final trimmed = updated.length > _maxStoredIds
          ? updated.sublist(updated.length - _maxStoredIds)
          : updated;
      await prefs.setStringList(_seenIdsKey, trimmed);
    }

    if (toAlert.isEmpty) return;

    // Avoid notification spam on fresh installs with many historical notices.
    if (toAlert.length > 3) {
      final latest = toAlert.first;
      final latestTitle = (latest['title'] ?? 'School Notice').toString();
      await showPopup(
        idKey: 'summary_${DateTime.now().millisecondsSinceEpoch}',
        title: '${toAlert.length} New SkulEdu Notices',
        body: 'Latest: $latestTitle. Tap to open Notifications Center.',
      );
      return;
    }

    for (final notice in toAlert) {
      final id = (notice['id'] ?? '').toString();
      final title = (notice['title'] ?? 'School Notice').toString();
      final message = (notice['message'] ?? '').toString();
      final dueDate = (notice['due_date'] ?? '').toString().trim();
      final body = dueDate.isNotEmpty ? '$message\nDue: $dueDate' : message;
      await showPopup(idKey: id, title: title, body: body);
    }
  }

  /// Sends at most one OS alert per calendar day for subscription warnings.
  Future<void> notifyLicenseStatus(LicenseState state) async {
    if (!_isSupportedPlatform) return;
    if (!state.isExpiringSoon && !state.isLocked) return;

    final prefs = await SharedPreferences.getInstance();
    final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
    final role = (prefs.getString('user_role') ?? '').toLowerCase();
    if (isDemo || role == 'super_admin') return;

    final today = DateTime.now().toIso8601String().split('T').first;
    final stamp = '${state.status}_$today';
    if (prefs.getString(_lastLicenseAlertKey) == stamp) return;

    await prefs.setString(_lastLicenseAlertKey, stamp);

    if (state.status == 'suspended') {
      await showPopup(
        idKey: 'license_suspended_$today',
        title: 'SkulEdu Account Suspended',
        body:
            'Your school subscription is currently suspended. Contact SkulEdu support to restore sync.',
      );
    } else if (state.status == 'expired') {
      await showPopup(
        idKey: 'license_expired_$today',
        title: 'SkulEdu License Expired',
        body:
            'Renew your school subscription to continue syncing records across devices.',
      );
    } else if (state.isExpiringSoon) {
      await showPopup(
        idKey: 'license_expiring_$today',
        title: 'SkulEdu License Expiring Soon',
        body:
            'Your subscription expires in ${state.daysRemaining} day(s). Renew early to avoid interruption.',
      );
    }
  }
}