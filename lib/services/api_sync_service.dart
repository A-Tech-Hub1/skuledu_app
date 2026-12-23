import 'doh_http_client.dart';
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/license_manager.dart';
import '../utils/school_branding.dart';

class ApiSyncService {
  static const String defaultBaseUrl = String.fromEnvironment(
    'SKULEDU_API_URL',
    defaultValue: 'https://skuledu-api.onrender.com/api',
  );

  static const String _baseUrlPrefsKey = 'api_base_url';
  static const String _demoSchoolId = 'demo_pitch_school_001';
  static const Duration _autoPullInterval = Duration(seconds: 60);
  final _uuid = const Uuid();

  static Timer? _autoSyncTimer;
  static Timer? _debouncePushTimer;
  static bool _isBackgroundSyncRunning = false;
  static bool _queuedImmediateSync = false;
  static bool _hasSyncedThisSession = false;
  static DateTime? _lastAutoPullAt;
  static bool _lastPullHadChanges = false;
  static void Function(String message)? _activeOnAutoSynced;

  static bool _isLocalHostUrl(String rawUrl) {
    final lower = rawUrl.trim().toLowerCase();
    return lower.contains('127.0.0.1') ||
        lower.contains('localhost') ||
        lower.contains('10.0.2.2');
  }

  static String _normalizeBaseUrl(String rawUrl) {
    var trimmed = rawUrl.trim();
    if (trimmed.isEmpty) {
      return defaultBaseUrl;
    }
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = _isLocalHostUrl(trimmed)
          ? 'http://$trimmed'
          : 'https://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static Future<String> getBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_baseUrlPrefsKey);
    if (saved != null && saved.trim().isNotEmpty) {
      if (_isLocalHostUrl(saved) && !_isLocalHostUrl(defaultBaseUrl)) {
        await prefs.remove(_baseUrlPrefsKey);
        return _normalizeBaseUrl(defaultBaseUrl);
      }
      return _normalizeBaseUrl(saved);
    }
    return _normalizeBaseUrl(defaultBaseUrl);
  }

  static Future<void> setBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = _normalizeBaseUrl(url);
    await prefs.setString(_baseUrlPrefsKey, normalized);
  }

  /// Call right after any local save/edit/delete to sync changes within ~2s.
  /// Rapid edits are debounced into a single push request.
  static void scheduleSyncSoon({
    Duration delay = const Duration(seconds: 2),
  }) {
    _debouncePushTimer?.cancel();
    _debouncePushTimer = Timer(delay, () {
      ApiSyncService()._runSilentAutoSync(
        onAutoSynced: _activeOnAutoSynced,
        forceImmediate: true,
      );
    });
  }

  /// Call on AppLifecycleState.resumed or when internet reconnects.
  static Future<void> triggerImmediateSync() {
    return ApiSyncService()._runSilentAutoSync(
      onAutoSynced: _activeOnAutoSynced,
      forceImmediate: true,
    );
  }

  Map<String, dynamic> _decodeJsonObject(
    http.Response response, {
    required String actionLabel,
  }) {
    final body = response.body.trim();
    if (body.isEmpty || body.startsWith('<')) {
      throw Exception(
        '$actionLabel failed: Server is waking up or unavailable (HTTP ${response.statusCode}). Please wait a few seconds and try again.',
      );
    }
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      throw Exception('$actionLabel failed (HTTP ${response.statusCode}).');
    } on FormatException {
      throw Exception(
        '$actionLabel failed: Server returned an invalid response (HTTP ${response.statusCode}). Please try again.',
      );
    }
  }

  /// Normalizes outgoing `updated_at` timestamps to UTC ISO-8601 (`Z`) so the
  /// server can apply accurate Last-Write-Wins conflict checks across timezones.
  List<Map<String, dynamic>> _normalizeRowsForPush(
    List<Map<String, dynamic>> rows,
  ) {
    return rows.map((row) {
      final rawUpdated = row['updated_at'];
      if (rawUpdated == null) return row;
      final rawStr = rawUpdated.toString().trim();
      if (rawStr.isEmpty) return row;
      final parsed = DateTime.tryParse(rawStr);
      if (parsed == null) return row;
      final copy = Map<String, dynamic>.from(row);
      copy['updated_at'] = parsed.toUtc().toIso8601String();
      return copy;
    }).toList();
  }

  Future<void> _purgeStaleLocalData({String? keepSchoolId}) async {
    final db = await LocalDatabase.instance.database;
    const schoolScopedTables = [
      'academic_years',
      'terms',
      'classes',
      'streams',
      'subjects',
      'exam_sets',
      'grading_scales',
      'students',
      'marks',
      'student_attendance',
      'fee_structures',
      'fee_payments',
      'staff_users',
      'teacher_subject_allocations',
      'staff_profiles',
      'staff_payroll',
      'procurement_orders',
      'school_expenditures',
      'school_notifications',
      'timetable_periods',
      'timetable_entries',
      'student_guardians',
    ];

    for (final table in schoolScopedTables) {
      if (keepSchoolId == null || keepSchoolId.isEmpty) {
        await db.delete(
          table,
          where: 'school_id = ?',
          whereArgs: [_demoSchoolId],
        );
      } else {
        await db.delete(
          table,
          where: 'school_id != ?',
          whereArgs: [keepSchoolId],
        );
      }
    }
  }

  void startAutoSync({void Function(String message)? onAutoSynced}) {
    _autoSyncTimer?.cancel();
    _debouncePushTimer?.cancel();
    _activeOnAutoSynced = onAutoSynced;
    _queuedImmediateSync = false;
    _hasSyncedThisSession = false;
    _lastAutoPullAt = null;
    Future.delayed(const Duration(seconds: 2), () {
      _runSilentAutoSync(onAutoSynced: _activeOnAutoSynced);
    });
    _autoSyncTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _runSilentAutoSync(onAutoSynced: _activeOnAutoSynced);
    });
  }

  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = null;
    _debouncePushTimer?.cancel();
    _debouncePushTimer = null;
    _activeOnAutoSynced = null;
    _queuedImmediateSync = false;
    _hasSyncedThisSession = false;
    _lastAutoPullAt = null;
  }

  Future<void> _runSilentAutoSync({
    void Function(String message)? onAutoSynced,
    bool forceImmediate = false,
  }) async {
    if (_isBackgroundSyncRunning) {
      if (forceImmediate) {
        _queuedImmediateSync = true;
      }
      return;
    }
    _isBackgroundSyncRunning = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final role = (prefs.getString('user_role') ?? '').toLowerCase();
      final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
      final token = (prefs.getString('auth_token') ?? '').trim();
      if (role == 'super_admin' ||
          isDemo ||
          token.isEmpty ||
          token == 'offline_local_token' ||
          token.startsWith('offline_session_')) {
        return;
      }

      final db = await LocalDatabase.instance.database;
      final pendingResult = await db.rawQuery('''
        SELECT
          (SELECT COUNT(*) FROM academic_years WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM terms WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM classes WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM streams WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM subjects WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM exam_sets WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM grading_scales WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM fee_structures WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM staff_users WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM teacher_subject_allocations WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM students WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM marks WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM student_attendance WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM fee_payments WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM staff_profiles WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM staff_payroll WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM procurement_orders WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM school_expenditures WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM school_notifications WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM timetable_periods WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM timetable_entries WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM student_guardians WHERE is_synced = 0) +
          (SELECT COUNT(*) FROM sync_deletions) AS total
      ''');
      final pendingTotal = Sqflite.firstIntValue(pendingResult) ?? 0;
      final lastSync = prefs.getString('last_synced_at');
      final isInitialSessionPull = !_hasSyncedThisSession;
      final isPullDue = _lastAutoPullAt == null ||
          DateTime.now().difference(_lastAutoPullAt!) >= _autoPullInterval;

      if (isInitialSessionPull ||
          forceImmediate ||
          pendingTotal > 0 ||
          lastSync == null ||
          isPullDue) {
        final msg = await syncAll();
        _hasSyncedThisSession = true;
        _lastAutoPullAt = DateTime.now();
        if (isInitialSessionPull || pendingTotal > 0 || _lastPullHadChanges) {
          onAutoSynced?.call(msg);
        }
      }
    } catch (_) {
      // Stay silently in offline mode when server/internet is unreachable; retries automatically.
    } finally {
      _isBackgroundSyncRunning = false;
      if (_queuedImmediateSync) {
        _queuedImmediateSync = false;
        Future.delayed(const Duration(seconds: 1), () {
          _runSilentAutoSync(
            onAutoSynced: _activeOnAutoSynced,
            forceImmediate: true,
          );
        });
      }
    }
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    final baseUrl = await getBaseUrl();
    final cleanEmail = email.trim().toLowerCase();

    final response = await DohHttpClient.post(
      Uri.parse('$baseUrl/login'),
      headers: const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({
        'email': cleanEmail,
        'password': password,
      }),
      timeout: const Duration(seconds: 55),
    );

    final data = _decodeJsonObject(response, actionLabel: 'Login');
    if (response.statusCode != 200) {
      final errMsg = data['message'] != null
          ? data['message'].toString()
          : 'Login failed (${response.statusCode})';
      throw Exception(errMsg);
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_plain_cache');
    _hasSyncedThisSession = false;
    _lastAutoPullAt = null;

    final userObj = (data['user'] is Map)
        ? Map<String, dynamic>.from(data['user'] as Map)
        : <String, dynamic>{};
    final role = (userObj['role'] ?? 'teacher').toString().trim().toLowerCase();
    final previousSchoolId = (prefs.getString('school_id') ?? '').trim();

    await prefs.setBool('is_pitch_demo_mode', false);
    await prefs.setString('auth_token', (data['token'] ?? '').toString());
    await prefs.setString('user_id', (userObj['id'] ?? '').toString());
    await prefs.setString(
      'user_name',
      (userObj['full_name'] ?? userObj['name'] ?? 'Staff User').toString(),
    );
    await prefs.setString('user_email', cleanEmail);
    await prefs.setString('user_role', role);

    if (role == 'super_admin') {
      await _purgeStaleLocalData();
      await prefs.remove('school_id');
      await prefs.setString('school_name', 'SkulEdu Platform HQ');
      await prefs.remove('school_motto');
      await prefs.remove('school_address');
      await prefs.remove('school_phone');
      await prefs.remove('school_email');
      await prefs.remove('school_uneb_center');
      return data;
    }

    final schoolObj = data['school'];
    if (schoolObj is Map) {
      final newSchoolId = (schoolObj['id'] ?? '').toString().trim();
      if (newSchoolId.isNotEmpty) {
        await _purgeStaleLocalData(keepSchoolId: newSchoolId);
        if (previousSchoolId != newSchoolId) {
          final db = await LocalDatabase.instance.database;
          await db.delete('sync_deletions');
          await prefs.remove('last_synced_at');
          await prefs.remove('school_logo_path');
        }
        await prefs.setString('school_id', newSchoolId);
      }

      if (schoolObj['name'] != null) {
        await prefs.setString('school_name', schoolObj['name'].toString());
      }
      if (schoolObj['motto'] != null) {
        await prefs.setString('school_motto', schoolObj['motto'].toString());
      }
      if (schoolObj['address'] != null) {
        await prefs.setString('school_address', schoolObj['address'].toString());
      }
      if (schoolObj['phone'] != null) {
        await prefs.setString('school_phone', schoolObj['phone'].toString());
      }
      if (schoolObj['email'] != null) {
        await prefs.setString('school_email', schoolObj['email'].toString());
      }
      if (schoolObj['uneb_center'] != null) {
        await prefs.setString(
          'school_uneb_center',
          schoolObj['uneb_center'].toString(),
        );
      }
      if (schoolObj['license_expires_at'] != null && newSchoolId.isNotEmpty) {
        await LicenseManager.saveLicenseFromServer(
          schoolId: newSchoolId,
          status: (schoolObj['subscription_status'] ?? 'active').toString(),
          plan: (schoolObj['subscription_plan'] ?? 'termly').toString(),
          expiresAt: schoolObj['license_expires_at'].toString(),
        );
      }
    }

    return data;
  }

  Future<String> syncAll({bool fullResync = false}) async {
    _lastPullHadChanges = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_plain_cache');

    final role = (prefs.getString('user_role') ?? '').toLowerCase();
    final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;

    if (isDemo) {
      return 'Pitch Demo Mode active — sample data remains local.';
    }
    if (role == 'super_admin') {
      return 'Creator Control Center active — client school data remains strictly isolated.';
    }

    final token = (prefs.getString('auth_token') ?? '').trim();
    if (token.isEmpty ||
        token == 'offline_local_token' ||
        token.startsWith('offline_session_')) {
      throw Exception(
        'Offline session active. Please sign in online with your password to sync with the server.',
      );
    }

    final baseUrl = await getBaseUrl();
    final db = await LocalDatabase.instance.database;
    final branding = await SchoolBranding.load();
    final schoolId = (prefs.getString('school_id') ?? '').trim();

    // --- PART A: DELTA-ONLY PUSH (ALL 19 TABLES + QUEUED DELETIONS) ---
    final unsyncedAcademicYears = await _queryUnsynced(db, 'academic_years', schoolId);
    final unsyncedTerms = await _queryUnsynced(db, 'terms', schoolId);
    final unsyncedClasses = await _queryUnsynced(db, 'classes', schoolId);
    final unsyncedStreams = await _queryUnsynced(db, 'streams', schoolId);
    final unsyncedSubjects = await _queryUnsynced(db, 'subjects', schoolId);
    final unsyncedExamSets = await _queryUnsynced(db, 'exam_sets', schoolId);
    final unsyncedGradingScales = await _queryUnsynced(db, 'grading_scales', schoolId);
    final unsyncedFeeStructures = await _queryUnsynced(db, 'fee_structures', schoolId);
    final unsyncedAllocations = await _queryUnsynced(db, 'teacher_subject_allocations', schoolId);
    final unsyncedUsers = await _queryUnsynced(db, 'staff_users', schoolId);
    final unsyncedStudents = await _queryUnsynced(db, 'students', schoolId);
    final unsyncedMarks = await _queryUnsynced(db, 'marks', schoolId);
    final unsyncedAttendance = await _queryUnsynced(db, 'student_attendance', schoolId);
    final unsyncedPayments = await _queryUnsynced(db, 'fee_payments', schoolId);
    final unsyncedStaffProfiles = await _queryUnsynced(db, 'staff_profiles', schoolId);
    final unsyncedStaffPayroll = await _queryUnsynced(db, 'staff_payroll', schoolId);
    final unsyncedProcurements = await _queryUnsynced(db, 'procurement_orders', schoolId);
    final unsyncedExpenditures = await _queryUnsynced(db, 'school_expenditures', schoolId);
    final unsyncedNotifications = await _queryUnsynced(db, 'school_notifications', schoolId);
    final unsyncedTtPeriods = await _queryUnsynced(db, 'timetable_periods', schoolId);
    final unsyncedTtEntries = await _queryUnsynced(db, 'timetable_entries', schoolId);
    final unsyncedGuardians = await _queryUnsynced(db, 'student_guardians', schoolId);
    final pendingDeletions = await db.query('sync_deletions');

    final pushResponse = await DohHttpClient.post(
      Uri.parse('$baseUrl/sync/push'),
      headers: {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'school_profile': {
          'name': branding.schoolName,
          'motto': branding.motto,
          'address': branding.address,
          'phone': branding.phone,
          'email': branding.email,
          'uneb_center': branding.unebCenterNo,
        },
        'deletions': pendingDeletions,
        'academic_years': _normalizeRowsForPush(unsyncedAcademicYears),
        'terms': _normalizeRowsForPush(unsyncedTerms),
        'classes': _normalizeRowsForPush(unsyncedClasses),
        'streams': _normalizeRowsForPush(unsyncedStreams),
        'subjects': _normalizeRowsForPush(unsyncedSubjects),
        'exam_sets': _normalizeRowsForPush(unsyncedExamSets),
        'grading_scales': _normalizeRowsForPush(unsyncedGradingScales),
        'fee_structures': _normalizeRowsForPush(unsyncedFeeStructures),
        'allocations': _normalizeRowsForPush(unsyncedAllocations),
        'staff_users': _normalizeRowsForPush(unsyncedUsers),
        'students': _normalizeRowsForPush(unsyncedStudents),
        'marks': _normalizeRowsForPush(unsyncedMarks),
        'attendance': _normalizeRowsForPush(unsyncedAttendance),
        'payments': _normalizeRowsForPush(unsyncedPayments),
        'staff_profiles': _normalizeRowsForPush(unsyncedStaffProfiles),
        'staff_payroll': _normalizeRowsForPush(unsyncedStaffPayroll),
        'procurement_orders': _normalizeRowsForPush(unsyncedProcurements),
        'school_expenditures': _normalizeRowsForPush(unsyncedExpenditures),
        'notifications': _normalizeRowsForPush(unsyncedNotifications),
        'timetable_periods': _normalizeRowsForPush(unsyncedTtPeriods),
        'timetable_entries': _normalizeRowsForPush(unsyncedTtEntries),
            'student_guardians': _normalizeRowsForPush(unsyncedGuardians),
      }),
      timeout: const Duration(seconds: 60),
    );

    int rejectedDeletionCount = 0;

    if (pushResponse.statusCode == 200) {
      final trimmedPushBody = pushResponse.body.trim();
      if (trimmedPushBody.isNotEmpty && !trimmedPushBody.startsWith('<')) {
        try {
          final pushJson = jsonDecode(trimmedPushBody);
          if (pushJson is Map && pushJson['rejected_deletions'] is List) {
            rejectedDeletionCount =
                (pushJson['rejected_deletions'] as List).length;
          }
        } catch (_) {
          // Ignore non-JSON extras if server still returned HTTP 200
        }
      }

      await db.transaction((txn) async {
        final pushedDeletionIds = pendingDeletions
            .map((e) => e['id'])
            .where((id) => id != null)
            .toList();
        await _deleteRowsByColumn(txn, 'sync_deletions', 'id', pushedDeletionIds);

        await _markIdsSynced(txn, 'academic_years', unsyncedAcademicYears);
        await _markIdsSynced(txn, 'terms', unsyncedTerms);
        await _markIdsSynced(txn, 'classes', unsyncedClasses);
        await _markIdsSynced(txn, 'streams', unsyncedStreams);
        await _markIdsSynced(txn, 'subjects', unsyncedSubjects);
        await _markIdsSynced(txn, 'exam_sets', unsyncedExamSets);
        await _markIdsSynced(txn, 'grading_scales', unsyncedGradingScales);
        await _markIdsSynced(txn, 'fee_structures', unsyncedFeeStructures);
        await _markIdsSynced(txn, 'teacher_subject_allocations', unsyncedAllocations);
        await _markIdsSynced(txn, 'staff_users', unsyncedUsers);
        await _markIdsSynced(txn, 'students', unsyncedStudents);
        await _markIdsSynced(txn, 'marks', unsyncedMarks);
        await _markIdsSynced(txn, 'student_attendance', unsyncedAttendance);
        await _markIdsSynced(txn, 'fee_payments', unsyncedPayments);
        await _markIdsSynced(txn, 'staff_profiles', unsyncedStaffProfiles);
        await _markIdsSynced(txn, 'staff_payroll', unsyncedStaffPayroll);
        await _markIdsSynced(txn, 'procurement_orders', unsyncedProcurements);
        await _markIdsSynced(txn, 'school_expenditures', unsyncedExpenditures);
        await _markIdsSynced(txn, 'school_notifications', unsyncedNotifications);
        await _markIdsSynced(txn, 'student_guardians', unsyncedGuardians);
        await _markIdsSynced(txn, 'timetable_periods', unsyncedTtPeriods);
        await _markIdsSynced(txn, 'timetable_entries', unsyncedTtEntries);
      });
    } else if (pushResponse.statusCode == 401) {
      await prefs.remove('auth_token');
      throw Exception('Session expired. Please sign in online to continue syncing.');
    } else {
      final body = pushResponse.body.trimLeft();
      if (body.startsWith('<')) {
        throw Exception(
          'Server is waking up or unavailable (HTTP ${pushResponse.statusCode}). Please sync again in a few seconds.',
        );
      }
      throw Exception(
        'Sync push failed (${pushResponse.statusCode}): ${pushResponse.body}',
      );
    }

    // --- PART B: INCREMENTAL DELTA PULL (OR FULL PULL IF LOCAL DB IS EMPTY) ---
    final localClassCount = Sqflite.firstIntValue(
          await db.rawQuery(
            schoolId.isNotEmpty
                ? 'SELECT COUNT(*) FROM classes WHERE school_id = ?'
                : 'SELECT COUNT(*) FROM classes',
            schoolId.isNotEmpty ? [schoolId] : null,
          ),
        ) ??
        0;
    final localStudentCount = Sqflite.firstIntValue(
          await db.rawQuery(
            schoolId.isNotEmpty
                ? 'SELECT COUNT(*) FROM students WHERE school_id = ?'
                : 'SELECT COUNT(*) FROM students',
            schoolId.isNotEmpty ? [schoolId] : null,
          ),
        ) ??
        0;
    final needsFullPull =
        fullResync || (localClassCount == 0 && localStudentCount == 0);
    final lastSyncedAt =
        needsFullPull ? null : prefs.getString('last_synced_at');
    final pullUri = (lastSyncedAt != null && lastSyncedAt.isNotEmpty)
        ? Uri.parse('$baseUrl/sync/pull').replace(
            queryParameters: {'last_synced_at': lastSyncedAt},
          )
        : Uri.parse('$baseUrl/sync/pull');

    final pullResponse = await DohHttpClient.get(
      pullUri,
      headers: {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      },
      timeout: const Duration(seconds: 60),
    );

    if (pullResponse.statusCode == 401) {
      await prefs.remove('auth_token');
      throw Exception('Session expired. Please sign in online to continue syncing.');
    }
    if (pullResponse.statusCode != 200) {
      throw Exception(
        'Failed to pull data from server (${pullResponse.statusCode})',
      );
    }

    final payload = _decodeJsonObject(pullResponse, actionLabel: 'Sync pull');

    final releaseObj = payload['app_release'];
    if (releaseObj is Map) {
      await prefs.setString(
        'latest_app_version',
        (releaseObj['latest_version'] ?? '').toString().trim(),
      );
      await prefs.setString(
        'app_update_url',
        (releaseObj['download_url'] ?? '').toString().trim(),
      );
      await prefs.setString(
        'app_update_notes',
        (releaseObj['release_notes'] ?? '').toString().trim(),
      );
    }

    final pulledSchool = payload['school'];
    if (pulledSchool is Map && pulledSchool['id'] != null) {
      final pulledSchoolId = pulledSchool['id'].toString().trim();
      if (pulledSchoolId.isNotEmpty) {
        await prefs.setString('school_id', pulledSchoolId);
      }
      if (pulledSchool['name'] != null &&
          pulledSchool['name'].toString().trim().isNotEmpty) {
        await prefs.setString('school_name', pulledSchool['name'].toString().trim());
      }
      if (pulledSchool['motto'] != null) {
        await prefs.setString('school_motto', pulledSchool['motto'].toString());
      }
      if (pulledSchool['address'] != null) {
        await prefs.setString('school_address', pulledSchool['address'].toString());
      }
      if (pulledSchool['phone'] != null) {
        await prefs.setString('school_phone', pulledSchool['phone'].toString());
      }
      if (pulledSchool['email'] != null) {
        await prefs.setString('school_email', pulledSchool['email'].toString());
      }
      if (pulledSchool['uneb_center'] != null) {
        await prefs.setString(
          'school_uneb_center',
          pulledSchool['uneb_center'].toString(),
        );
      }
      if (pulledSchool['license_expires_at'] != null && pulledSchoolId.isNotEmpty) {
        await LicenseManager.saveLicenseFromServer(
          schoolId: pulledSchoolId,
          status: (pulledSchool['subscription_status'] ?? 'active').toString(),
          plan: (pulledSchool['subscription_plan'] ?? 'termly').toString(),
          expiresAt: pulledSchool['license_expires_at'].toString(),
        );
      }
    }

    final existingStaff = await db.query('staff_users');
    final existingHashByEmail = {
      for (final s in existingStaff)
        (s['email'] ?? '').toString().toLowerCase():
            (s['password_hash'] ?? '').toString(),
    };

    final existingStudents = await db.query(
      'students',
      columns: ['id', 'photo_base64', 'signature_base64'],
    );
    final existingStudentMedia = {
      for (final s in existingStudents) s['id'].toString(): s,
    };

    final existingProfiles = await db.query(
      'staff_profiles',
      columns: ['id', 'photo_base64', 'signature_base64'],
    );
    final existingProfileMedia = {
      for (final p in existingProfiles) p['id'].toString(): p,
    };

    final currentUserId = (prefs.getString('user_id') ?? '').trim();
    final currentUserEmail =
        (prefs.getString('user_email') ?? '').trim().toLowerCase();
    String? refreshedUserName;
    int pulledChanges = 0;

    final batch = db.batch();

    for (final item in (payload['academic_years'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'academic_years', item['id']);
        continue;
      }
      batch.insert(
        'academic_years',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'name': item['name'],
          'is_current':
              (item['is_current'] == true || item['is_current'] == 1) ? 1 : 0,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['terms'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'terms', item['id']);
        continue;
      }
      batch.insert(
        'terms',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'academic_year_id': item['academic_year_id'].toString(),
          'name': item['name'],
          'is_current':
              (item['is_current'] == true || item['is_current'] == 1) ? 1 : 0,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['classes'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'classes', item['id']);
        continue;
      }
      batch.insert(
        'classes',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'name': item['name'],
          'level': item['level'],
          'sort_order': item['sort_order'] ?? 1,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['streams'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'streams', item['id']);
        continue;
      }
      batch.insert(
        'streams',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'class_id': item['class_id'].toString(),
          'name': (item['name'] ?? '').toString(),
          'class_teacher_id': item['class_teacher_id']?.toString(),
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['subjects'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'subjects', item['id']);
        continue;
      }
      batch.insert(
        'subjects',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'name': item['name'],
          'code': item['code'],
          'level': item['level'],
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['exam_sets'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'exam_sets', item['id']);
        continue;
      }
      batch.insert(
        'exam_sets',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'term_id': item['term_id'].toString(),
          'name': item['name'],
          'weight_percentage':
              double.tryParse(item['weight_percentage']?.toString() ?? '100') ??
                  100.0,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['grading_scales'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'grading_scales', item['id']);
        continue;
      }
      batch.insert(
        'grading_scales',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'level': (item['level'] ?? 'o_level').toString(),
          'grade_label': (item['grade_label'] ?? '').toString(),
          'min_score':
              double.tryParse(item['min_score']?.toString() ?? '0') ?? 0.0,
          'max_score':
              double.tryParse(item['max_score']?.toString() ?? '100') ?? 100.0,
          'points': int.tryParse(item['points']?.toString() ?? '0') ?? 0,
          'remark': item['remark']?.toString(),
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['allocations'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'teacher_subject_allocations', item['id']);
        continue;
      }
      batch.insert(
        'teacher_subject_allocations',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'teacher_id': item['teacher_id'].toString(),
          'class_id': item['class_id'].toString(),
          'subject_id': item['subject_id'].toString(),
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['staff_users'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'staff_users', item['id']);
        continue;
      }
      final email = (item['email'] ?? '').toString().toLowerCase();
      if (email.isEmpty) continue;
      final staffUserId = item['id'].toString();
      final fullName = (item['full_name'] ?? 'Staff Member').toString();
      final serverHash =
          (item['offline_password_hash'] ?? item['password_hash'] ?? '')
              .toString();
      final finalHash = serverHash.isNotEmpty
          ? serverHash
          : (existingHashByEmail[email] ?? '');

      if (staffUserId == currentUserId ||
          (currentUserEmail.isNotEmpty && email == currentUserEmail)) {
        if (fullName.trim().isNotEmpty) {
          refreshedUserName = fullName.trim();
        }
      }

      batch.insert(
        'staff_users',
        {
          'id': staffUserId,
          'school_id': item['school_id'].toString(),
          'full_name': fullName,
          'email': email,
          'password_hash': finalHash,
          'role': item['role'] ?? 'teacher',
          'phone': item['phone'],
          'is_active':
              (item['is_active'] == false || item['is_active'] == 0) ? 0 : 1,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['students'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'students', item['id']);
        continue;
      }
      final studentId = item['id'].toString();
      final prevMedia = existingStudentMedia[studentId];
      final photoBase64 = (item is Map && item.containsKey('photo_base64'))
          ? item['photo_base64']?.toString()
          : prevMedia?['photo_base64']?.toString();
      final signatureBase64 =
          (item is Map && item.containsKey('signature_base64'))
              ? item['signature_base64']?.toString()
              : prevMedia?['signature_base64']?.toString();

      batch.insert(
        'students',
        {
          'id': studentId,
          'school_id': item['school_id'].toString(),
          'registration_no': item['registration_no'],
          'first_name': item['first_name'],
          'last_name': item['last_name'],
          'gender': item['gender'],
          'current_class_id': item['current_class_id']?.toString(),
          'current_stream_id': item['current_stream_id']?.toString(),
          'section': item['section'] ?? 'day',
          'bursary_percentage': double.tryParse(
                  item['bursary_percentage']?.toString() ?? '0') ??
              0.0,
          'fee_deduction_amount': double.tryParse(
                  item['fee_deduction_amount']?.toString() ?? '0') ??
              0.0,
          'guardian_name': item['guardian_name'],
          'guardian_phone': item['guardian_phone'],
          'status': item['status'] ?? 'active',
          'photo_base64': photoBase64,
          'signature_base64': signatureBase64,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['marks'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'marks', item['id']);
        continue;
      }
      final totalScore =
          double.tryParse(item['score']?.toString() ?? '0') ?? 0.0;
      batch.insert(
        'marks',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'student_id': item['student_id'].toString(),
          'subject_id': item['subject_id'].toString(),
          'exam_set_id': item['exam_set_id'].toString(),
          'term_id': (item['term_id'] ?? '').toString(),
          'aoi_1': item['aoi_1'] != null
              ? double.tryParse(item['aoi_1'].toString())
              : null,
          'aoi_2': item['aoi_2'] != null
              ? double.tryParse(item['aoi_2'].toString())
              : null,
          'aoi_3': item['aoi_3'] != null
              ? double.tryParse(item['aoi_3'].toString())
              : null,
          'eot_score': item['eot_score'] != null
              ? double.tryParse(item['eot_score'].toString())
              : null,
          'score': totalScore,
          'grade': item['grade'] ?? _calculateCbcGrade(totalScore),
          'teacher_comment': item['teacher_comment'],
          'entered_by': item['entered_by'],
          'is_locked':
              (item['is_locked'] == true || item['is_locked'] == 1) ? 1 : 0,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['attendance'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'student_attendance', item['id']);
        continue;
      }
      final rawDate = (item['attendance_date'] ?? '').toString().trim();
      final attendanceDate =
          rawDate.length >= 10 ? rawDate.substring(0, 10) : rawDate;
      final studentId = (item['student_id'] ?? '').toString().trim();
      if (attendanceDate.isEmpty || studentId.isEmpty) continue;

      batch.insert(
        'student_attendance',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'student_id': studentId,
          'class_id': (item['class_id'] ?? '').toString(),
          'stream_id': item['stream_id']?.toString(),
          'term_id': item['term_id']?.toString(),
          'attendance_date': attendanceDate,
          'status': (item['status'] ?? 'present').toString(),
          'remarks': item['remarks']?.toString(),
          'recorded_by': item['recorded_by']?.toString(),
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['fee_structures'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'fee_structures', item['id']);
        continue;
      }
      batch.insert(
        'fee_structures',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'term_id': item['term_id'].toString(),
          'class_id': item['class_id'].toString(),
          'section': item['section'],
          'vote_head': item['vote_head'],
          'amount': double.tryParse(item['amount']?.toString() ?? '0') ?? 0.0,
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['payments'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'fee_payments', item['id']);
        continue;
      }
      batch.insert(
        'fee_payments',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'student_id': item['student_id'].toString(),
          'term_id': (item['term_id'] ?? '').toString(),
          'receipt_number': item['receipt_number'],
          'amount_paid':
              double.tryParse(item['amount_paid']?.toString() ?? '0') ?? 0.0,
          'payment_method': item['payment_method'],
          'transaction_reference': item['transaction_reference'],
          'received_by': item['received_by'],
          'paid_at': item['paid_at'],
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['staff_profiles'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'staff_profiles', item['id']);
        continue;
      }
      final profileId = item['id'].toString();
      final prevMedia = existingProfileMedia[profileId];
      final photoBase64 = (item is Map && item.containsKey('photo_base64'))
          ? item['photo_base64']?.toString()
          : prevMedia?['photo_base64']?.toString();
      final signatureBase64 =
          (item is Map && item.containsKey('signature_base64'))
              ? item['signature_base64']?.toString()
              : prevMedia?['signature_base64']?.toString();

      batch.insert(
        'staff_profiles',
        {
          'id': profileId,
          'school_id': item['school_id'].toString(),
          'user_id': item['user_id']?.toString(),
          'staff_no': item['staff_no'],
          'full_name': item['full_name'],
          'staff_category': item['staff_category'] ?? 'teaching',
          'role_title': item['role_title'] ?? 'Teacher',
          'department': item['department']?.toString(),
          'phone': item['phone'],
          'email': item['email'],
          'qualification': item['qualification'],
          'nin': item['nin']?.toString(),
          'teacher_reg_no': item['teacher_reg_no']?.toString(),
          'emergency_contact': item['emergency_contact']?.toString(),
          'photo_base64': photoBase64,
          'signature_base64': signatureBase64,
          'contract_type': item['contract_type'] ?? 'full_time',
          'base_salary':
              double.tryParse(item['base_salary']?.toString() ?? '0') ?? 0.0,
          'allowances':
              double.tryParse(item['allowances']?.toString() ?? '0') ?? 0.0,
          'nssf_deduction':
              double.tryParse(item['nssf_deduction']?.toString() ?? '0') ?? 0.0,
          'paye_deduction':
              double.tryParse(item['paye_deduction']?.toString() ?? '0') ?? 0.0,
          'payment_method': item['payment_method'] ?? 'bank_transfer',
          'account_details': item['account_details'],
          'status': item['status'] ?? 'active',
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['staff_payroll'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'staff_payroll', item['id']);
        continue;
      }
      batch.insert(
        'staff_payroll',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'staff_id': item['staff_id'].toString(),
          'term_id': (item['term_id'] ?? '').toString(),
          'payroll_month': item['payroll_month'],
          'payment_type': item['payment_type'] ?? 'salary',
          'voucher_number': item['voucher_number'],
          'base_salary':
              double.tryParse(item['base_salary']?.toString() ?? '0') ?? 0.0,
          'allowances':
              double.tryParse(item['allowances']?.toString() ?? '0') ?? 0.0,
          'deductions':
              double.tryParse(item['deductions']?.toString() ?? '0') ?? 0.0,
          'net_paid':
              double.tryParse(item['net_paid']?.toString() ?? '0') ?? 0.0,
          'payment_method': item['payment_method'] ?? 'cash',
          'transaction_reference': item['transaction_reference'],
          'notes': item['notes'],
          'paid_by': item['paid_by']?.toString(),
          'paid_at': item['paid_at'],
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['procurement_orders'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'procurement_orders', item['id']);
        continue;
      }
      batch.insert(
        'procurement_orders',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'term_id': (item['term_id'] ?? '').toString(),
          'lpo_number': item['lpo_number'],
          'supplier_name': item['supplier_name'],
          'supplier_phone': item['supplier_phone'],
          'category': item['category'] ?? 'Food & Welfare',
          'item_description': item['item_description'],
          'quantity':
              double.tryParse(item['quantity']?.toString() ?? '1') ?? 1.0,
          'unit': item['unit'] ?? 'Units',
          'unit_price':
              double.tryParse(item['unit_price']?.toString() ?? '0') ?? 0.0,
          'total_cost':
              double.tryParse(item['total_cost']?.toString() ?? '0') ?? 0.0,
          'status': item['status'] ?? 'pending',
          'order_date': item['order_date'],
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['school_expenditures'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'school_expenditures', item['id']);
        continue;
      }
      batch.insert(
        'school_expenditures',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'term_id': (item['term_id'] ?? '').toString(),
          'procurement_id': item['procurement_id']?.toString(),
          'voucher_number': item['voucher_number'],
          'category': item['category'],
          'description': item['description'],
          'payee_name': item['payee_name'],
          'amount': double.tryParse(item['amount']?.toString() ?? '0') ?? 0.0,
          'payment_method': item['payment_method'] ?? 'cash',
          'reference_no': item['reference_no'],
          'approved_by': item['approved_by']?.toString(),
          'spent_at': item['spent_at'],
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    final existingNotifRows = await db.query(
      'school_notifications',
      columns: ['id', 'read_by_users', 'is_synced'],
    );
    final localNotifById = <String, Map<String, dynamic>>{
      for (final row in existingNotifRows)
        (row['id'] ?? '').toString(): row,
    };

    for (final item in (payload['notifications'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'school_notifications', item['id']);
        continue;
      }
      final id = item['id'].toString();
      final serverReaders = (item['read_by_users'] ?? '')
          .toString()
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      final localRow = localNotifById[id];
      final localReaders = (localRow?['read_by_users'] ?? '')
          .toString()
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      final mergedReaders = <String>{...serverReaders, ...localReaders};
      final localHasUnreadPush = localReaders.any((r) => !serverReaders.contains(r));

      batch.insert(
        'school_notifications',
        {
          'id': id,
          'school_id': item['school_id'].toString(),
          'title': item['title'] ?? 'School Notice',
          'message': item['message'] ?? '',
          'category': item['category'] ?? 'general',
          'target_role': item['target_role'] ?? 'all',
          'due_date': item['due_date'] ?? '',
          'created_by_name': item['created_by_name'] ?? 'Admin',
          'created_by_role': item['created_by_role'] ?? 'ADMIN',
          'read_by_users': mergedReaders.join(','),
          'is_synced': localHasUnreadPush ? 0 : 1,
          'created_at': item['created_at'],
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['timetable_periods'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'timetable_periods', item['id']);
        continue;
      }
      batch.insert(
        'timetable_periods',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'label': item['label'] ?? 'P1',
          'sort_order': item['sort_order'] ?? 1,
          'start_time': item['start_time'] ?? '08:00',
          'end_time': item['end_time'] ?? '08:40',
          'is_break': (item['is_break'] == true || item['is_break'] == 1) ? 1 : 0,
          'break_label': item['break_label'],
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['timetable_entries'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'timetable_entries', item['id']);
        continue;
      }
      batch.insert(
        'timetable_entries',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'term_id': item['term_id'].toString(),
          'class_id': item['class_id'].toString(),
          'stream_id': item['stream_id'],
          'subject_id': item['subject_id'].toString(),
          'teacher_id': item['teacher_id'],
          'period_id': item['period_id'].toString(),
          'day_of_week': item['day_of_week'] ?? 1,
          'room': item['room'],
          'notes': item['notes'],
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    for (final item in (payload['student_guardians'] ?? const [])) {
      pulledChanges++;
      if (_isSoftDeleted(item)) {
        _deleteItemInBatch(batch, 'student_guardians', item['id']);
        continue;
      }
      batch.insert(
        'student_guardians',
        {
          'id': item['id'].toString(),
          'school_id': item['school_id'].toString(),
          'user_id': item['user_id'].toString(),
          'student_id': item['student_id'].toString(),
          'relationship': (item['relationship'] ?? 'Parent / Guardian').toString(),
          'is_synced': 1,
          'updated_at': item['updated_at'],
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    const allowedLocalTables = {
      'student_guardians',
      'academic_years',
      'terms',
      'classes',
      'streams',
      'subjects',
      'exam_sets',
      'grading_scales',
      'students',
      'marks',
      'student_attendance',
      'fee_structures',
      'fee_payments',
      'staff_users',
      'teacher_subject_allocations',
      'staff_profiles',
      'staff_payroll',
      'procurement_orders',
      'school_expenditures',
      'school_notifications',
      'timetable_periods',
      'timetable_entries',
    };
    final serverDeletions =
        payload['deletions'] ?? payload['deleted_records'] ?? const [];
    if (serverDeletions is List) {
      for (final del in serverDeletions) {
        if (del is Map) {
          final table = (del['table_name'] ?? '').toString().trim();
          final recordId = (del['record_id'] ?? del['id'] ?? '').toString().trim();
          if (allowedLocalTables.contains(table) && recordId.isNotEmpty) {
            pulledChanges++;
            batch.delete(table, where: 'id = ?', whereArgs: [recordId]);
          }
        }
      }
    }

    await batch.commit(noResult: true);
    _lastPullHadChanges = pulledChanges > 0;
    if (refreshedUserName != null) {
      await prefs.setString('user_name', refreshedUserName);
    }
    final nextSyncCursor =
        (payload['server_time'] ?? DateTime.now().toUtc().toIso8601String())
            .toString();
    await prefs.setString('last_synced_at', nextSyncCursor);

    final setupCount = unsyncedAcademicYears.length +
        unsyncedTerms.length +
        unsyncedClasses.length +
        unsyncedStreams.length +
        unsyncedSubjects.length +
        unsyncedExamSets.length +
        unsyncedGradingScales.length +
        unsyncedFeeStructures.length +
        unsyncedAllocations.length;
    final rejectedNote = rejectedDeletionCount > 0
        ? ' ($rejectedDeletionCount unauthorized deletion(s) skipped)'
        : '';
    return 'Synced! (${unsyncedStudents.length} students, ${unsyncedMarks.length} marks, ${unsyncedAttendance.length} attendance, ${unsyncedPayments.length} fees, ${unsyncedStaffPayroll.length} payroll, ${unsyncedExpenditures.length} expenses, $setupCount setup, ${pendingDeletions.length} deletions)$rejectedNote';
  }

  Future<List<Map<String, dynamic>>> _queryUnsynced(
    Database db,
    String table,
    String schoolId,
  ) {
    if (schoolId.isNotEmpty) {
      return db.query(
        table,
        where: 'is_synced = 0 AND school_id = ?',
        whereArgs: [schoolId],
      );
    }
    return db.query(table, where: 'is_synced = 0');
  }

  Future<void> _markIdsSynced(
    DatabaseExecutor db,
    String table,
    List<Map<String, dynamic>> rows,
  ) async {
    final ids = rows
        .map((r) => (r['id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toList();
    if (ids.isEmpty) return;

    const chunkSize = 200;
    for (var i = 0; i < ids.length; i += chunkSize) {
      final chunk = ids.sublist(
        i,
        i + chunkSize > ids.length ? ids.length : i + chunkSize,
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      await db.update(
        table,
        {'is_synced': 1},
        where: 'id IN ($placeholders)',
        whereArgs: chunk,
      );
    }
  }

  Future<void> _deleteRowsByColumn(
    DatabaseExecutor db,
    String table,
    String column,
    List<dynamic> values,
  ) async {
    if (values.isEmpty) return;
    const chunkSize = 200;
    for (var i = 0; i < values.length; i += chunkSize) {
      final chunk = values.sublist(
        i,
        i + chunkSize > values.length ? values.length : i + chunkSize,
      );
      final placeholders = List.filled(chunk.length, '?').join(',');
      await db.delete(
        table,
        where: '$column IN ($placeholders)',
        whereArgs: chunk,
      );
    }
  }

  bool _isSoftDeleted(dynamic item) {
    return item is Map &&
        item['deleted_at'] != null &&
        item['deleted_at'].toString().trim().isNotEmpty;
  }

  void _deleteItemInBatch(Batch batch, String table, dynamic id) {
    final cleanId = (id ?? '').toString().trim();
    if (cleanId.isNotEmpty) {
      batch.delete(table, where: 'id = ?', whereArgs: [cleanId]);
    }
  }

  Future<void> saveMarkOffline({
    required String studentId,
    required String subjectId,
    required String examSetId,
    required String termId,
    double? aoi1,
    double? aoi2,
    double? aoi3,
    double? eotScore,
    required double score,
    String? grade,
    String? comment,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final schoolId = prefs.getString('school_id') ?? 'default_school';
    final enteredBy = prefs.getString('user_name') ?? prefs.getString('user_id');
    final db = await LocalDatabase.instance.database;

    final existing = await db.query(
      'marks',
      where: 'student_id = ? AND subject_id = ? AND exam_set_id = ? AND school_id = ?',
      whereArgs: [studentId, subjectId, examSetId, schoolId],
    );

    final markId =
        existing.isNotEmpty ? existing.first['id'] as String : _uuid.v4();
    final resolvedGrade =
        (grade != null && grade.trim().isNotEmpty) ? grade.trim() : _calculateCbcGrade(score);

    await db.insert(
      'marks',
      {
        'id': markId,
        'school_id': schoolId,
        'student_id': studentId,
        'subject_id': subjectId,
        'exam_set_id': examSetId,
        'term_id': termId,
        'aoi_1': aoi1,
        'aoi_2': aoi2,
        'aoi_3': aoi3,
        'eot_score': eotScore,
        'score': score,
        'grade': resolvedGrade,
        'teacher_comment': comment,
        'entered_by': enteredBy,
        'is_locked': 0,
        'is_synced': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  String _calculateCbcGrade(double score) {
    if (score >= 80) return 'A';
    if (score >= 65) return 'B';
    if (score >= 50) return 'C';
    if (score >= 35) return 'D';
    return 'E';
  }
}