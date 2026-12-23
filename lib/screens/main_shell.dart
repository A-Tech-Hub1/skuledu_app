import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../database/local_db.dart';
import '../services/api_sync_service.dart';
import '../services/app_updater_service.dart';
import '../services/doh_http_client.dart';
import '../services/local_notification_service.dart';
import '../services/push_notification_service.dart';
import '../services/school_config_service.dart';
import '../utils/demo_seeder.dart';
import '../utils/license_manager.dart';
import '../utils/responsive_ui.dart';
import '../utils/school_branding.dart';
import 'attendance_screen.dart';
import 'classes_subjects_screen.dart';
import 'fees_screen.dart';
import 'id_cards_screen.dart';
import 'marks_entry_screen.dart';
import 'my_profile_screen.dart';
import 'notifications_panel.dart';
import 'parent_portal_screen.dart';
import 'onboarding_screen.dart';
import 'procurement_expenses_screen.dart';
import 'report_cards_screen.dart';
import 'settings_screen.dart';
import 'staff_payroll_screen.dart';
import 'student_detail_screen.dart';
import 'students_screen.dart';
import 'super_admin_screen.dart';
import 'timetable_screen.dart';

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  final _syncService = ApiSyncService();
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  final ScrollController _dashVertCtrl = ScrollController();
  final ScrollController _dashTableHorizCtrl = ScrollController();
  final ScrollController _sidebarScrollCtrl = ScrollController();
  final TextEditingController _licenseCodeCtrl = TextEditingController();

  int _selectedRouteKey = 0;
  bool _hasInitializedRoute = false;
  int _academicsInitialTab = 0;
  bool _isSyncing = false;
  bool _isDemoMode = false;

  UpdateCheckResult? _updateCheckResult;
  bool _dismissedUpdateBanner = false;
  bool _mandatoryDialogShown = false;

  LicenseState _licenseState = const LicenseState(
    status: 'active',
    plan: 'termly',
    expiresAt: null,
    daysRemaining: 120,
  );

  SchoolBranding _branding = const SchoolBranding(
    schoolName: 'SkulEdu School',
    motto: '',
    address: '',
    phone: '',
    email: '',
    unebCenterNo: '',
    logoPath: '',
    termEndDate: 'TBD',
    nextTermStartDate: 'TBD',
    showFeesOnReport: true,
  );

  String _schoolId = '';
  String _userName = 'Administrator';
  String _userRoleRaw = 'school_admin';
  String _userRoleLabel = 'SCHOOL ADMIN';
  String _activeTermLabel = 'No Active Term';
  String _lastSyncedText = 'Not synced yet';
  Uint8List? _userAvatarBytes;

  int _totalStudents = 0;
  int _totalClasses = 0;
  int _totalSubjects = 0;
  int _unsyncedSetupCount = 0;
  int _unsyncedUsersCount = 0;
  int _unsyncedAllocationsCount = 0;
  int _unsyncedStreamsScalesCount = 0;
  int _unsyncedAttendanceCount = 0;
  int _unsyncedStudentsCount = 0;
  int _unsyncedMarksCount = 0;
  int _unsyncedPaymentsCount = 0;
  int _unsyncedStaffFinanceCount = 0;
  int _unsyncedNotificationsCount = 0;
  int _unreadNotificationsCount = 0;
  int _pendingSyncCount = 0;
  List<Map<String, dynamic>> _recentStudents = List.empty();

  static const List<_NavItem> _allNavItems = [
    _NavItem(
      routeKey: 8,
      title: 'Creator Control Center',
      shortTitle: 'Creator',
      icon: Icons.admin_panel_settings_rounded,
    ),
    _NavItem(
      routeKey: 0,
      title: 'Dashboard',
      shortTitle: 'Home',
      icon: Icons.dashboard_rounded,
    ),
    _NavItem(
      routeKey: 1,
      title: 'Students & Registration',
      shortTitle: 'Students',
      icon: Icons.people_alt_rounded,
    ),
    _NavItem(
      routeKey: 9,
      title: 'Daily Attendance',
      shortTitle: 'Attendance',
      icon: Icons.fact_check_rounded,
    ),
    _NavItem(
      routeKey: 2,
      title: 'Classes & Subjects',
      shortTitle: 'Classes',
      icon: Icons.class_rounded,
    ),
    _NavItem(
      routeKey: 12,
      title: 'Timetable',
      shortTitle: 'Timetable',
      icon: Icons.schedule_rounded,
    ),
    _NavItem(
      routeKey: 3,
      title: 'Academics & Marks',
      shortTitle: 'Marks',
      icon: Icons.edit_note_rounded,
    ),
    _NavItem(
      routeKey: 10,
      title: 'ID Cards',
      shortTitle: 'ID Cards',
      icon: Icons.badge_outlined,
    ),
    _NavItem(
      routeKey: 4,
      title: 'Bursar & Fees',
      shortTitle: 'Fees',
      icon: Icons.account_balance_wallet_rounded,
    ),
    _NavItem(
      routeKey: 5,
      title: 'Teachers & Payroll',
      shortTitle: 'Payroll',
      icon: Icons.badge_rounded,
    ),
    _NavItem(
      routeKey: 6,
      title: 'Procurement & Expenses',
      shortTitle: 'Expenses',
      icon: Icons.shopping_cart_checkout_rounded,
    ),
    _NavItem(
      routeKey: 13,
      title: 'Parent Portal',
      shortTitle: 'Children',
      icon: Icons.family_restroom_rounded,
    ),
    _NavItem(
      routeKey: 11,
      title: 'My Profile & Signature',
      shortTitle: 'Profile',
      icon: Icons.account_circle_rounded,
    ),
    _NavItem(
      routeKey: 7,
      title: 'System Settings',
      shortTitle: 'Settings',
      icon: Icons.settings_rounded,
    ),
  ];

  bool _isRouteEnabledByConfig(int routeKey) {
    if (_userRoleRaw == 'super_admin' && !_isDemoMode) return true;
    switch (routeKey) {
      case 5:
        return SchoolConfigService.isFeatureEnabled('enable_payroll');
      case 6:
        return SchoolConfigService.isFeatureEnabled('enable_procurement');
      case 9:
        return SchoolConfigService.isFeatureEnabled('enable_attendance');
      case 10:
        return SchoolConfigService.isFeatureEnabled('enable_id_cards');
      default:
        return true;
    }
  }

  List<_NavItem> get _visibleNavItems {
    if (_userRoleRaw == 'super_admin') {
      if (_isDemoMode) {
        return _allNavItems;
      }
      return _allNavItems.where((i) => i.routeKey == 8).toList();
    }
    final clientItems = _allNavItems
        .where((i) => i.routeKey != 8 && _isRouteEnabledByConfig(i.routeKey))
        .toList();
    switch (_userRoleRaw) {
      case 'parent':
        return clientItems
            .where((i) => {13, 11}.contains(i.routeKey))
            .toList();
      case 'bursar':
        return clientItems
            .where((i) => {0, 10, 4, 5, 6, 11}.contains(i.routeKey))
            .toList();
      case 'teacher':
        return clientItems
            .where((i) => {0, 9, 2, 12, 3, 11}.contains(i.routeKey))
            .toList();
      case 'dos':
      case 'director_of_studies':
        return clientItems
            .where((i) => {0, 1, 9, 2, 12, 3, 10, 5, 11}.contains(i.routeKey))
            .toList();
      case 'school_admin':
      case 'admin':
      case 'headteacher':
        return clientItems;
      default:
        return clientItems
            .where((i) => {0, 9, 3, 12, 11}.contains(i.routeKey))
            .toList();
    }
  }

  /// Up to 4 primary role-appropriate tabs for the phone bottom NavigationBar.
  List<_NavItem> get _mobilePrimaryNavItems {
    final visible = _visibleNavItems;
    if (visible.length <= 1) return const [];
    final List<int> preferredKeys;
    switch (_userRoleRaw) {
      case 'parent':
        preferredKeys = [13, 11];
      case 'bursar':
        preferredKeys = [0, 4, 5, 11];
      case 'teacher':
        preferredKeys = [0, 9, 3, 11];
      case 'dos':
      case 'director_of_studies':
        preferredKeys = [0, 1, 9, 3];
      default:
        preferredKeys = [0, 1, 9, 3];
    }
    final picks = <_NavItem>[];
    for (final key in preferredKeys) {
      final matches = visible.where((i) => i.routeKey == key);
      if (matches.isNotEmpty) picks.add(matches.first);
    }
    if (picks.length < 4) {
      for (final item in visible) {
        if (picks.length >= 4) break;
        if (!picks.any((p) => p.routeKey == item.routeKey)) {
          picks.add(item);
        }
      }
    }
    return picks;
  }

  bool get _canAccessStudentRegistration =>
      _visibleNavItems.any((i) => i.routeKey == 1);

  bool get _canAccessMyProfile =>
      _visibleNavItems.any((i) => i.routeKey == 11);

  bool get _isAdminRole =>
      _userRoleRaw == 'school_admin' ||
      _userRoleRaw == 'admin' ||
      _userRoleRaw == 'headteacher' ||
      _userRoleRaw == 'super_admin';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDashboardStats();
    _syncService.startAutoSync(
      onAutoSynced: (msg) {
        if (!mounted) return;
        _loadDashboardStats();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Auto-Sync: $msg'),
            backgroundColor: SkulColors.teal,
            duration: const Duration(seconds: 3),
          ),
        );
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAppUpdate();
      void openNotificationsCenter() {
        if (!mounted || (_userRoleRaw == 'super_admin' && !_isDemoMode)) return;
        showDialog(
          context: context,
          builder: (_) => NotificationsDialog(
            onUpdated: _loadDashboardStats,
          ),
        );
      }
      LocalNotificationService.instance.requestPermission();
      LocalNotificationService.instance.attachOpenHandler(openNotificationsCenter);
      PushNotificationService.instance.syncDeviceTokenWithServer();
      PushNotificationService.instance.attachOpenHandler(openNotificationsCenter);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_isDemoMode) {
      ApiSyncService.triggerImmediateSync();
      _checkAppUpdate();
    }
  }

  Future<void> _checkAppUpdate() async {
    final result = await AppUpdaterService.checkForUpdates();
    if (!mounted) return;
    setState(() {
      _updateCheckResult = result.hasUpdate ? result : null;
    });
    if (result.isMandatory && !_mandatoryDialogShown) {
      _mandatoryDialogShown = true;
      await AppUpdaterService.showUpdateDialog(context, result);
      if (mounted) {
        _mandatoryDialogShown = false;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LocalNotificationService.instance.detachOpenHandler();
    PushNotificationService.instance.detachOpenHandler();
    _syncService.stopAutoSync();
    _dashVertCtrl.dispose();
    _dashTableHorizCtrl.dispose();
    _sidebarScrollCtrl.dispose();
    _licenseCodeCtrl.dispose();
    super.dispose();
  }

  Uint8List? _decodeAvatarSafe(String? raw) {
    if (raw == null) return null;
    var cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    final commaIdx = cleaned.indexOf(',');
    if (cleaned.startsWith('data:image') && commaIdx != -1) {
      cleaned = cleaned.substring(commaIdx + 1).trim();
    }
    try {
      final bytes = base64Decode(cleaned);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadDashboardStats() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_plain_cache');
    final roleRaw =
        (prefs.getString('user_role') ?? 'teacher').trim().toLowerCase();
    final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
    final branding = await SchoolBranding.load();

    // Instant load path for Super Admin when not in Pitch Demo Mode
    if (roleRaw == 'super_admin' && !isDemo) {
      if (!mounted) return;
      setState(() {
        _isDemoMode = false;
        _branding = branding;
        _schoolId = '';
        _userName = prefs.getString('user_name') ?? 'Platform Creator';
        _userRoleRaw = roleRaw;
        _userRoleLabel = 'PLATFORM CREATOR';
        _userAvatarBytes = null;
        if (!_hasInitializedRoute) {
          _hasInitializedRoute = true;
        }
        _selectedRouteKey = 8;
      });
      return;
    }

    final licState = await LicenseManager.evaluateCurrentLicense();
    final db = await LocalDatabase.instance.database;
    final schoolId = (prefs.getString('school_id') ?? '').trim();
    final userId = (prefs.getString('user_id') ?? '').trim();

    Future<int> countWhere(String table, [String? where]) async {
      final clauses = <String>[
        if (schoolId.isNotEmpty) 'school_id = ?',
        if (where != null && where.trim().isNotEmpty) '($where)',
      ];
      final sql = clauses.isEmpty
          ? 'SELECT COUNT(*) FROM $table'
          : 'SELECT COUNT(*) FROM $table WHERE ${clauses.join(' AND ')}';
      final args = schoolId.isNotEmpty ? [schoolId] : const <Object?>[];
      return Sqflite.firstIntValue(await db.rawQuery(sql, args)) ?? 0;
    }

    Uint8List? avatarBytes;
    if (userId.isNotEmpty) {
      try {
        final profileRows = await db.query(
          'staff_profiles',
          columns: ['photo_base64'],
          where: schoolId.isNotEmpty
              ? 'school_id = ? AND user_id = ?'
              : 'user_id = ?',
          whereArgs: schoolId.isNotEmpty ? [schoolId, userId] : [userId],
          limit: 1,
        );
        if (profileRows.isNotEmpty) {
          avatarBytes = _decodeAvatarSafe(
            profileRows.first['photo_base64']?.toString(),
          );
        }
      } catch (_) {}
    }

    final totalStudents =
        await countWhere('students', "LOWER(status) = 'active'");
    final totalClasses = await countWhere('classes');
    final totalSubjects = await countWhere('subjects');
    final uYears = await countWhere('academic_years', 'is_synced = 0');
    final uTerms = await countWhere('terms', 'is_synced = 0');
    final uClasses = await countWhere('classes', 'is_synced = 0');
    final uSubjects = await countWhere('subjects', 'is_synced = 0');
    final uExamSets = await countWhere('exam_sets', 'is_synced = 0');
    final uFeeStructures = await countWhere('fee_structures', 'is_synced = 0');
    final uUsers = await countWhere('staff_users', 'is_synced = 0');
    final uAlloc =
        await countWhere('teacher_subject_allocations', 'is_synced = 0');
    final uStreams = await countWhere('streams', 'is_synced = 0');
    final uScales = await countWhere('grading_scales', 'is_synced = 0');
    final uAttendance = await countWhere('student_attendance', 'is_synced = 0');
    final uMarks = await countWhere('marks', 'is_synced = 0');
    final uStudents = await countWhere('students', 'is_synced = 0');
    final uPayments = await countWhere('fee_payments', 'is_synced = 0');
    final uStaff = await countWhere('staff_profiles', 'is_synced = 0');
    final uPayroll = await countWhere('staff_payroll', 'is_synced = 0');
    final uLpos = await countWhere('procurement_orders', 'is_synced = 0');
    final uExp = await countWhere('school_expenditures', 'is_synced = 0');
    final uNotifs = await countWhere('school_notifications', 'is_synced = 0');
    final uDeletions = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM sync_deletions'),
        ) ??
        0;
    final unreadNotifs = await NotificationsHelper.getUnreadCount();

    final recentStudents = schoolId.isNotEmpty
        ? await db.query(
            'students',
            where: "school_id = ? AND LOWER(status) = 'active'",
            whereArgs: [schoolId],
            orderBy: 'last_name ASC, first_name ASC',
            limit: 8,
          )
        : await db.query(
            'students',
            where: "LOWER(status) = 'active'",
            orderBy: 'last_name ASC, first_name ASC',
            limit: 8,
          );

    final terms = schoolId.isNotEmpty
        ? await db.query(
            'terms',
            where: 'school_id = ? AND is_current = 1',
            whereArgs: [schoolId],
            limit: 1,
          )
        : await db.query('terms', where: 'is_current = 1', limit: 1);

    final years = schoolId.isNotEmpty
        ? await db.query(
            'academic_years',
            where: 'school_id = ? AND is_current = 1',
            whereArgs: [schoolId],
            limit: 1,
          )
        : await db.query('academic_years', where: 'is_current = 1', limit: 1);

    String termText = 'No Active Term';
    if (years.isNotEmpty && terms.isNotEmpty) {
      termText = '${years.first['name']} • ${terms.first['name']}';
    } else if (terms.isNotEmpty) {
      termText = terms.first['name'].toString();
    }

    final rawLastSync = prefs.getString('last_synced_at');
    String formattedSync = 'Not synced yet';
    if (rawLastSync != null && rawLastSync.length >= 16) {
      formattedSync = rawLastSync.substring(0, 16).replaceAll('T', ' ');
    }

    final setupUnsynced =
        uYears + uTerms + uClasses + uSubjects + uExamSets + uFeeStructures;
    final streamsScalesUnsynced = uStreams + uScales;
    final staffFinanceUnsynced = uStaff + uPayroll + uLpos + uExp;

    if (!mounted) return;
    setState(() {
      _isDemoMode = isDemo;
      _licenseState = licState;
      _branding = branding;
      _schoolId = schoolId;
      _userName = prefs.getString('user_name') ?? 'Staff User';
      _userRoleRaw = roleRaw;
      _userRoleLabel = isDemo
          ? 'PITCH DEMO MODE'
          : roleRaw.replaceAll('_', ' ').toUpperCase();
      _userAvatarBytes = avatarBytes;
      _activeTermLabel = termText;
      _lastSyncedText = formattedSync;

      if (!_hasInitializedRoute) {
        _hasInitializedRoute = true;
        if (roleRaw == 'super_admin') {
          _selectedRouteKey = isDemo ? 0 : 8;
        }
      }

      if (!_visibleNavItems.any((i) => i.routeKey == _selectedRouteKey) &&
          _visibleNavItems.isNotEmpty) {
        _selectedRouteKey = _visibleNavItems.first.routeKey;
      }

      _totalStudents = totalStudents;
      _totalClasses = totalClasses;
      _totalSubjects = totalSubjects;
      _unsyncedSetupCount = setupUnsynced;
      _unsyncedUsersCount = uUsers;
      _unsyncedAllocationsCount = uAlloc;
      _unsyncedStreamsScalesCount = streamsScalesUnsynced;
      _unsyncedAttendanceCount = uAttendance;
      _unsyncedStudentsCount = uStudents;
      _unsyncedMarksCount = uMarks;
      _unsyncedPaymentsCount = uPayments;
      _unsyncedStaffFinanceCount = staffFinanceUnsynced;
      _unsyncedNotificationsCount = uNotifs;
      _unreadNotificationsCount = unreadNotifs;
      _pendingSyncCount = setupUnsynced +
          uUsers +
          uAlloc +
          streamsScalesUnsynced +
          uAttendance +
          uMarks +
          uStudents +
          uPayments +
          staffFinanceUnsynced +
          uNotifs +
          uDeletions;
      _recentStudents = recentStudents;
    });
  }

  Future<void> _handleEnterDemoMode() async {
    setState(() {
      _isDemoMode = true;
      _selectedRouteKey = 0;
    });
    await _loadDashboardStats();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Pitch Demo School loaded! You can now showcase every feature safely.',
        ),
        backgroundColor: Color(0xFF7C3AED),
      ),
    );
  }

  Future<void> _handleExitDemoMode() async {
    await DemoSeeder.exitPitchDemoMode();
    if (!mounted) return;
    setState(() {
      _isDemoMode = false;
      _selectedRouteKey = 8;
    });
    await _loadDashboardStats();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Exited Pitch Demo Mode.'),
        backgroundColor: SkulColors.navy,
      ),
    );
  }

  void _navigateToRoute(int routeKey, {int academicsTab = 0}) {
    final allowed = _visibleNavItems.any((item) => item.routeKey == routeKey);
    if (!allowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Access restricted for your current user role.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    setState(() {
      _selectedRouteKey = routeKey;
      if (routeKey == 3) {
        _academicsInitialTab = academicsTab;
      }
    });
    _loadDashboardStats();
  }

  void _openStudentDetailPage(Map<String, dynamic> student) {
    if (!_canAccessStudentRegistration) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Access restricted for your current user role.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    final canAccessAcademics = _visibleNavItems.any((i) => i.routeKey == 3);
    final canAccessFees = _visibleNavItems.any((i) => i.routeKey == 4);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudentDetailScreen(
          student: student,
          onNavigateToMarks: canAccessAcademics
              ? () => _navigateToRoute(3, academicsTab: 0)
              : null,
          onNavigateToReportCard: canAccessAcademics
              ? () => _navigateToRoute(3, academicsTab: 1)
              : null,
          onNavigateToFees: canAccessFees ? () => _navigateToRoute(4) : null,
        ),
      ),
    ).then((_) => _loadDashboardStats());
  }

  void _showUnsyncedDetailsDialog() {
    Widget rowItem(IconData icon, Color color, String label, int count) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 17, color: color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  color: SkulColors.textPrimary,
                ),
              ),
            ),
            SkulStatusTag(
              text: '$count',
              color: count > 0 ? SkulColors.warning : SkulColors.success,
            ),
          ],
        ),
      );
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Offline Sync Queue'),
        content: SkulDialogBody(
          desktopWidth: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Last Cloud Sync: $_lastSyncedText',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: SkulColors.textMuted,
                ),
              ),
              const SizedBox(height: 10),
              const Divider(),
              const SizedBox(height: 6),
              rowItem(Icons.tune_rounded, const Color(0xFF0F766E),
                  'School Setup (Terms, Classes, Fees)', _unsyncedSetupCount),
              rowItem(Icons.manage_accounts_rounded, SkulColors.navy,
                  'Staff Accounts', _unsyncedUsersCount),
              rowItem(Icons.person_pin_rounded, const Color(0xFF0F3D5E),
                  'Teacher Allocations', _unsyncedAllocationsCount),
              rowItem(Icons.account_tree_outlined, const Color(0xFF0369A1),
                  'Streams & Grading Scales', _unsyncedStreamsScalesCount),
              rowItem(Icons.fact_check_rounded, SkulColors.success,
                  'Daily Attendance', _unsyncedAttendanceCount),
              rowItem(Icons.people_alt_rounded, const Color(0xFF1D4ED8),
                  'Learner Records', _unsyncedStudentsCount),
              rowItem(Icons.edit_note_rounded, SkulColors.teal,
                  'Exam & AoI Marks', _unsyncedMarksCount),
              rowItem(Icons.receipt_long_rounded, const Color(0xFF7C3AED),
                  'Fee Receipts', _unsyncedPaymentsCount),
              rowItem(Icons.badge_rounded, Colors.teal,
                  'Profiles, Payroll & Expenses', _unsyncedStaffFinanceCount),
              rowItem(Icons.notifications_active_outlined, Colors.deepOrange,
                  'Notifications', _unsyncedNotificationsCount),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: SkulColors.teal,
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.pop(ctx);
              _handleSyncNow();
            },
            icon: const Icon(Icons.sync_rounded, size: 17),
            label: const Text('Sync Now'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSyncNow() async {
    setState(() => _isSyncing = true);
    try {
      await AppUpdaterService.assertSyncVersionAllowed();
      final msg = await _syncService.syncAll();
      await _loadDashboardStats();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: SkulColors.teal,
        ),
      );
      _checkAppUpdate();
    } on ForceUpdateRequiredException {
      if (!mounted) return;
      await _checkAppUpdate();
    } catch (e) {
      if (!mounted) return;
      final msg = DohHttpClient.friendlyErrorMessage(e);
      final lower = msg.toLowerCase();
      if (lower.contains('offline session') ||
          lower.contains('session expired')) {
        setState(() => _isSyncing = false);
        await _promptOnlineSignInAndSync();
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: Colors.orange.shade800,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  Future<void> _promptOnlineSignInAndSync() async {
    final prefs = await SharedPreferences.getInstance();
    final savedEmail =
        (prefs.getString('user_email') ?? '').trim().toLowerCase();
    final emailCtrl = TextEditingController(text: savedEmail);
    final passCtrl = TextEditingController();
    bool obscure = true;
    bool busy = false;
    String? dialogError;

    if (!mounted) {
      emailCtrl.dispose();
      passCtrl.dispose();
      return;
    }

    final connected = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> submitReconnect() async {
            final email = emailCtrl.text.trim().toLowerCase();
            final password = passCtrl.text.trim();
            if (!email.contains('@') || password.isEmpty) {
              setDialogState(
                () => dialogError = 'Enter your email and password.',
              );
              return;
            }
            setDialogState(() {
              busy = true;
              dialogError = null;
            });
            try {
              final loginData = await _syncService
                  .login(email, password)
                  .timeout(const Duration(seconds: 45));
              final userObj = loginData['user'];
              if (userObj is Map) {
                final role =
                    (userObj['role'] ?? 'teacher').toString().toLowerCase();
                if (role != 'super_admin') {
                  final db = await LocalDatabase.instance.database;
                  final passHash =
                      sha256.convert(utf8.encode(password)).toString();
                  final schoolId = (loginData['school']?['id'] ??
                          prefs.getString('school_id') ??
                          'local_school_01')
                      .toString();
                  await db.rawInsert('''
                    INSERT OR REPLACE INTO staff_users
                    (id, school_id, full_name, email, password_hash, role, phone, is_active, is_synced, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, 1, 1, ?)
                  ''', [
                    userObj['id'].toString(),
                    schoolId,
                    (userObj['full_name'] ?? 'Staff User').toString(),
                    email,
                    passHash,
                    role,
                    userObj['phone']?.toString(),
                    DateTime.now().toUtc().toIso8601String(),
                  ]);
                }
              }
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (err) {
              setDialogState(() {
                busy = false;
                dialogError = DohHttpClient.friendlyErrorMessage(err);
              });
            }
          }

          return AlertDialog(
            title: const Text('Connect Online to Sync'),
            content: SkulDialogBody(
              desktopWidth: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'You signed in offline. Enter your password once to reconnect this session and sync — no need to sign out.',
                    style: TextStyle(fontSize: 13, height: 1.35),
                  ),
                  const SizedBox(height: 14),
                  if (dialogError != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Text(
                        dialogError!,
                        style: TextStyle(
                          color: Colors.red.shade800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passCtrl,
                    obscureText: obscure,
                    autofocus: savedEmail.isNotEmpty,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => busy ? null : submitReconnect(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () =>
                            setDialogState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: SkulColors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: busy ? null : submitReconnect,
                child: busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text('Connect & Sync'),
              ),
            ],
          );
        },
      ),
    );

    emailCtrl.dispose();
    passCtrl.dispose();

    if (connected == true && mounted) {
      await _handleSyncNow();
    }
  }

  Future<void> _handleLogout() async {
    _syncService.stopAutoSync();
    final prefs = await SharedPreferences.getInstance();
    if (_isDemoMode) {
      await DemoSeeder.exitPitchDemoMode();
    }
    await PushNotificationService.instance.unregisterDeviceToken();
    await prefs.remove('auth_token');
    await prefs.remove('user_id');
    await prefs.remove('user_name');
    await prefs.remove('user_email');
    await prefs.remove('user_plain_cache');
    await prefs.remove('user_role');
    await prefs.setBool('has_seen_onboarding', false);

    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const OnboardingScreen()),
      (_) => false,
    );
  }

  Future<void> _showChangeOwnPasswordDialog() async {
    final messenger = ScaffoldMessenger.of(context);
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => const _ChangeOwnPasswordDialog(),
    );
    if (updated == true && mounted) {
      await _loadDashboardStats();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Your password has been updated!'),
          backgroundColor: SkulColors.teal,
        ),
      );
    }
  }

  Widget _buildLicenseLockView() {
    final isSuspended = _licenseState.status == 'suspended';
    final phone = SkulResponsive.isPhone(context);

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(phone ? 14 : 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Container(
            padding: EdgeInsets.all(phone ? 20 : 28),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: SkulColors.border),
              boxShadow: [
                BoxShadow(
                  color: SkulColors.navy.withValues(alpha: 0.06),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isSuspended
                        ? Icons.lock_person_rounded
                        : Icons.event_busy_rounded,
                    size: 40,
                    color: Colors.red.shade700,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  isSuspended
                      ? 'School Account Suspended'
                      : 'SkulEdu License Expired',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: SkulColors.navy,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  isSuspended
                      ? 'Access for ${_branding.schoolName} has been paused by the platform administrator. Contact SkulEdu Support to restore access.'
                      : 'Your school subscription for ${_branding.schoolName} has expired. Renew online or enter an Offline Renewal Key from SkulEdu Support.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: SkulColors.textMuted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: SkulColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: SkulColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          'School ID: $_schoolId',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: SkulColors.navy,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy School ID',
                        icon: const Icon(
                          Icons.copy_rounded,
                          size: 17,
                          color: SkulColors.teal,
                        ),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _schoolId));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'School ID copied! Send this to SkulEdu Support for a renewal key.',
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _licenseCodeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Offline Renewal Activation Key',
                    hintText: 'SKL-YYYYMMDD-XXXXXXXX',
                  ),
                ),
                const SizedBox(height: 14),
                ResponsiveFieldRow(
                  breakpoint: 400,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isSyncing ? null : _handleSyncNow,
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: const Text('Check Online'),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SkulColors.teal,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final ok = await LicenseManager.activateWithOfflineCode(
                          schoolId: _schoolId,
                          rawCode: _licenseCodeCtrl.text,
                        );
                        if (!mounted) return;
                        if (ok) {
                          _licenseCodeCtrl.clear();
                          await _loadDashboardStats();
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'License activated offline! Thank you for renewing SkulEdu.',
                              ),
                              backgroundColor: SkulColors.teal,
                            ),
                          );
                        } else {
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Invalid or expired activation key for this School ID.',
                              ),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.vpn_key_rounded, size: 17),
                      label: const Text('Activate Key'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavigationSidebar({required bool isDrawer}) {
    final logoBytes = _branding.loadLogoBytes();
    final items = _visibleNavItems;
    final headerTitle = (_userRoleRaw == 'super_admin' && !_isDemoMode)
        ? 'SkulEdu Platform HQ'
        : _branding.schoolName;
    final headerSub = (_userRoleRaw == 'super_admin' && !_isDemoMode)
        ? 'Creator Control Plane'
        : (_branding.unebCenterNo.isNotEmpty
            ? 'Center: ${_branding.unebCenterNo}'
            : 'SkulEdu School Suite');

    return Container(
      width: isDrawer ? 280 : 256,
      color: SkulColors.navy,
      child: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: logoBytes != null ? Colors.white : SkulColors.teal,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: logoBytes != null
                        ? Image.memory(logoBytes, fit: BoxFit.contain)
                        : const Icon(
                            Icons.school_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headerTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          headerSub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            Expanded(
              child: Scrollbar(
                controller: _sidebarScrollCtrl,
                child: ListView.builder(
                  controller: _sidebarScrollCtrl,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final isSelected = _selectedRouteKey == item.routeKey;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? (item.routeKey == 8
                                ? const Color(0xFF7C3AED)
                                : SkulColors.teal)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        leading: Icon(
                          item.icon,
                          color: isSelected ? Colors.white : Colors.white70,
                          size: 19,
                        ),
                        title: Text(
                          item.title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.white70,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            fontSize: 13.5,
                          ),
                        ),
                        onTap: () {
                          _navigateToRoute(
                            item.routeKey,
                            academicsTab:
                                item.routeKey == 3 ? 0 : _academicsInitialTab,
                          );
                          if (isDrawer) Navigator.pop(context);
                        },
                      ),
                    );
                  },
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                color: SkulColors.navyDeep,
                border: Border(top: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: _canAccessMyProfile
                          ? () {
                              _navigateToRoute(11);
                              if (isDrawer) Navigator.pop(context);
                            }
                          : null,
                      child: Tooltip(
                        message: _canAccessMyProfile
                            ? 'Open My Profile, Photo & Signature'
                            : _userName,
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 17,
                              backgroundColor: SkulColors.teal,
                              backgroundImage: _userAvatarBytes != null
                                  ? MemoryImage(_userAvatarBytes!)
                                  : null,
                              child: _userAvatarBytes == null
                                  ? Text(
                                      _userName.isNotEmpty
                                          ? _userName
                                              .substring(0, 1)
                                              .toUpperCase()
                                          : 'U',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _userName,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    _userRoleLabel,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Change My Password',
                    icon: const Icon(
                      Icons.key_rounded,
                      color: Colors.white70,
                      size: 18,
                    ),
                    onPressed: _showChangeOwnPasswordDialog,
                  ),
                  IconButton(
                    tooltip: 'Sign Out',
                    icon: const Icon(
                      Icons.logout_rounded,
                      color: Colors.white70,
                      size: 18,
                    ),
                    onPressed: _handleLogout,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUpdateBanner() {
    final result = _updateCheckResult;
    final manifest = result?.manifest;
    if (result == null || !result.hasUpdate || manifest == null) {
      return const SizedBox.shrink();
    }
    if (!result.isMandatory && _dismissedUpdateBanner) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: result.isMandatory ? Colors.red.shade900 : SkulColors.navy,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: result.isMandatory ? Colors.red.shade300 : SkulColors.teal,
          width: 1.2,
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.system_update_alt_rounded,
                color: Color(0xFF5EEAD4),
                size: 19,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  result.isMandatory
                      ? 'Required update: SkulEdu v${manifest.latestVersion} must be installed before syncing.'
                      : 'SkulEdu v${manifest.latestVersion} is available! ${manifest.releaseNotes}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: SkulColors.teal,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                onPressed: () =>
                    AppUpdaterService.showUpdateDialog(context, result),
                icon: const Icon(Icons.download_rounded, size: 15),
                label: const Text('Update Now', style: TextStyle(fontSize: 12)),
              ),
              if (!result.isMandatory) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Dismiss',
                  icon:
                      const Icon(Icons.close, color: Colors.white70, size: 18),
                  onPressed: () =>
                      setState(() => _dismissedUpdateBanner = true),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavBar() {
    final primaries = _mobilePrimaryNavItems;
    if (primaries.isEmpty) return const SizedBox.shrink();

    final idx = primaries.indexWhere((i) => i.routeKey == _selectedRouteKey);
    final selectedIndex = idx >= 0 ? idx : primaries.length;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: SkulColors.border)),
      ),
      child: NavigationBar(
        height: 64,
        backgroundColor: Colors.white,
        indicatorColor: SkulColors.teal.withValues(alpha: 0.14),
        surfaceTintColor: Colors.transparent,
        selectedIndex: selectedIndex,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (tappedIdx) {
          if (tappedIdx == primaries.length) {
            _scaffoldKey.currentState?.openDrawer();
            return;
          }
          _navigateToRoute(
            primaries[tappedIdx].routeKey,
            academicsTab: primaries[tappedIdx].routeKey == 3
                ? 0
                : _academicsInitialTab,
          );
        },
        destinations: [
          for (final item in primaries)
            NavigationDestination(
              icon: Icon(item.icon, size: 22, color: SkulColors.textMuted),
              selectedIcon: Icon(item.icon, size: 22, color: SkulColors.navy),
              label: item.shortTitle,
            ),
          const NavigationDestination(
            icon: Icon(Icons.grid_view_rounded,
                size: 22, color: SkulColors.textMuted),
            selectedIcon:
                Icon(Icons.grid_view_rounded, size: 22, color: SkulColors.navy),
            label: 'More',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;
    final isPhone = screenWidth < 650;

    final activeNav = _allNavItems.firstWhere(
      (i) => i.routeKey == _selectedRouteKey,
      orElse: () => _allNavItems.first,
    );

    final showBottomNav = !isDesktop &&
        !(_licenseState.isLocked && _userRoleRaw != 'super_admin') &&
        _mobilePrimaryNavItems.isNotEmpty;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: SkulColors.bg,
        drawer: isDesktop
            ? null
            : Drawer(child: _buildNavigationSidebar(isDrawer: true)),
        bottomNavigationBar: showBottomNav ? _buildBottomNavBar() : null,
        body: Row(
          children: [
            if (isDesktop) _buildNavigationSidebar(isDrawer: false),
            Expanded(
              child: Column(
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        bottom: BorderSide(color: SkulColors.border),
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Container(
                        constraints:
                            BoxConstraints(minHeight: isPhone ? 56 : 64),
                        padding: EdgeInsets.symmetric(
                          horizontal: isPhone ? 8 : 22,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            if (!isDesktop)
                              IconButton(
                                tooltip: 'Open Menu',
                                icon: const Icon(
                                  Icons.menu_rounded,
                                  color: SkulColors.navy,
                                ),
                                onPressed: () =>
                                    _scaffoldKey.currentState?.openDrawer(),
                              ),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isPhone
                                        ? activeNav.shortTitle
                                        : activeNav.title,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: isPhone ? 17 : 19,
                                      fontWeight: FontWeight.w800,
                                      color: SkulColors.navy,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                  if (isPhone &&
                                      (_userRoleRaw != 'super_admin' ||
                                          _isDemoMode))
                                    Text(
                                      _activeTermLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: SkulColors.textMuted,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (_userRoleRaw != 'super_admin' ||
                                _isDemoMode) ...[
                              if (!isPhone) ...[
                                InkWell(
                                  borderRadius: BorderRadius.circular(20),
                                  onTap: _isAdminRole
                                      ? () => _navigateToRoute(7)
                                      : null,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEBF3FA),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.calendar_today_outlined,
                                          size: 13,
                                          color: Color(0xFF0F3D5E),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          _activeTermLabel,
                                          style: const TextStyle(
                                            color: Color(0xFF0F3D5E),
                                            fontWeight: FontWeight.w600,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: _isDemoMode
                                      ? null
                                      : _showUnsyncedDetailsDialog,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _isDemoMode
                                          ? Colors.purple.shade50
                                          : (_pendingSyncCount > 0
                                              ? Colors.orange.shade50
                                              : Colors.green.shade50),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: _isDemoMode
                                            ? Colors.purple.shade200
                                            : (_pendingSyncCount > 0
                                                ? Colors.orange.shade200
                                                : Colors.green.shade200),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _isDemoMode
                                              ? Icons.slideshow_rounded
                                              : (_pendingSyncCount > 0
                                                  ? Icons.cloud_upload_outlined
                                                  : Icons.cloud_done_outlined),
                                          size: 14,
                                          color: _isDemoMode
                                              ? Colors.purple.shade800
                                              : (_pendingSyncCount > 0
                                                  ? Colors.orange.shade800
                                                  : Colors.green.shade700),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          _isDemoMode
                                              ? 'Demo'
                                              : (_pendingSyncCount > 0
                                                  ? '$_pendingSyncCount pending'
                                                  : 'Synced'),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: _isDemoMode
                                                ? Colors.purple.shade900
                                                : (_pendingSyncCount > 0
                                                    ? Colors.orange.shade900
                                                    : Colors.green.shade800),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  IconButton(
                                    tooltip: 'Notifications',
                                    icon: const Icon(
                                      Icons.notifications_outlined,
                                      color: SkulColors.navy,
                                      size: 22,
                                    ),
                                    onPressed: () {
                                      showDialog(
                                        context: context,
                                        builder: (_) => NotificationsDialog(
                                          onUpdated: _loadDashboardStats,
                                        ),
                                      );
                                    },
                                  ),
                                  if (_unreadNotificationsCount > 0)
                                    Positioned(
                                      right: 6,
                                      top: 6,
                                      child: IgnorePointer(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4.5,
                                            vertical: 1.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.red.shade600,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            _unreadNotificationsCount > 99
                                                ? '99+'
                                                : '$_unreadNotificationsCount',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              if (!_isDemoMode) ...[
                                const SizedBox(width: 2),
                                if (isPhone)
                                  IconButton(
                                    tooltip: 'Sync Now',
                                    style: IconButton.styleFrom(
                                      backgroundColor: SkulColors.navy,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    onPressed:
                                        _isSyncing ? null : _handleSyncNow,
                                    icon: _isSyncing
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              color: Colors.white,
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.sync_rounded,
                                            size: 19,
                                          ),
                                  )
                                else
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: SkulColors.navy,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                    ),
                                    onPressed:
                                        _isSyncing ? null : _handleSyncNow,
                                    icon: _isSyncing
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(
                                              color: Colors.white,
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.sync_rounded,
                                            size: 16),
                                    label: Text(
                                      _isSyncing ? 'Syncing...' : 'Sync Now',
                                    ),
                                  ),
                              ],
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  _buildUpdateBanner(),
                  if (_isDemoMode)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      color: const Color(0xFF4C1D95),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.slideshow_rounded,
                                color: Colors.white,
                                size: 17,
                              ),
                              SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  'PITCH DEMO MODE — Local sample data',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF4C1D95),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                            ),
                            onPressed: _handleExitDemoMode,
                            icon: const Icon(
                              Icons.exit_to_app_rounded,
                              size: 15,
                            ),
                            label: const Text(
                              'Exit Demo',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_licenseState.isExpiringSoon &&
                      _userRoleRaw != 'super_admin')
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      color: Colors.amber.shade100,
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            color: Colors.amber.shade900,
                            size: 17,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              'License expires in ${_licenseState.daysRemaining} day(s). Contact SkulEdu Support to renew.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.amber.shade900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: (_licenseState.isLocked &&
                            _userRoleRaw != 'super_admin')
                        ? _buildLicenseLockView()
                        : _buildSelectedPage(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedPage() {
    if (_userRoleRaw == 'super_admin' && !_isDemoMode) {
      return SuperAdminScreen(onEnterDemo: _handleEnterDemoMode);
    }

    final isAllowed =
        _visibleNavItems.any((item) => item.routeKey == _selectedRouteKey);
    if (!isAllowed) {
      return _buildDashboardView();
    }

    switch (_selectedRouteKey) {
      case 0:
        return _buildDashboardView();
      case 1:
        return StudentsScreen(onDataChanged: _loadDashboardStats);
      case 2:
        return ClassesSubjectsScreen(onDataChanged: _loadDashboardStats);
      case 3:
        return MarksEntryBodyOnly(
          key: ValueKey('academics_tab_$_academicsInitialTab'),
          initialTabIndex: _academicsInitialTab,
          onMarksChanged: _loadDashboardStats,
        );
      case 4:
        return FeesScreen(onDataChanged: _loadDashboardStats);
      case 5:
        return StaffPayrollScreen(onDataChanged: _loadDashboardStats);
      case 6:
        return ProcurementExpensesScreen(onDataChanged: _loadDashboardStats);
      case 7:
        return SettingsScreen(onSettingsChanged: _loadDashboardStats);
      case 8:
        return SuperAdminScreen(onEnterDemo: _handleEnterDemoMode);
      case 9:
        return AttendanceScreen(
          embedded: true,
          onDataChanged: _loadDashboardStats,
        );
      case 10:
        return const IdCardsScreen(embedded: true);
      case 13:
        return ParentPortalScreen(onDataChanged: _loadDashboardStats);
      case 11:
        return MyProfileScreen(onProfileUpdated: _loadDashboardStats);
      case 12:
        return TimetableScreen(onDataChanged: _loadDashboardStats);
      default:
        return _buildDashboardView();
    }
  }

  Widget _quickActionTile({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: Colors.white, size: 17),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileStudentCard(Map<String, dynamic> s) {
    final fullName =
        '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim();
    final initials = fullName.isNotEmpty
        ? fullName
            .split(' ')
            .where((p) => p.isNotEmpty)
            .take(2)
            .map((p) => p[0].toUpperCase())
            .join()
        : 'S';
    final isBoarding =
        (s['section'] ?? 'day').toString().toLowerCase() == 'boarding';
    final regNo = (s['registration_no'] ?? '-').toString();
    final guardianPhone = (s['guardian_phone'] ?? '').toString().trim();

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openStudentDetailPage(s),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: SkulColors.surfaceMuted,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: SkulColors.border),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: SkulColors.navy.withValues(alpha: 0.10),
              child: Text(
                initials,
                style: const TextStyle(
                  color: SkulColors.navy,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: SkulColors.navy,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        regNo,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: SkulColors.textMuted,
                        ),
                      ),
                      SkulStatusTag(
                        text: isBoarding ? 'BOARDING' : 'DAY',
                        color: isBoarding
                            ? const Color(0xFF7C3AED)
                            : const Color(0xFF1D4ED8),
                      ),
                    ],
                  ),
                  if (guardianPhone.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      guardianPhone,
                      style: const TextStyle(
                        fontSize: 11,
                        color: SkulColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: Colors.grey.shade400),
          ],
        ),
      ),
    );
  }

  Widget _buildDashboardView() {
    final screenWidth = MediaQuery.of(context).size.width;
    final isPhone = screenWidth < 650;
    final canSeeStudentsModule = _canAccessStudentRegistration;
    final canSeeAttendanceModule =
        _visibleNavItems.any((i) => i.routeKey == 9);
    final canSeeClassesModule = _visibleNavItems.any((i) => i.routeKey == 2);
    final canSeeAcademicsModule = _visibleNavItems.any((i) => i.routeKey == 3);
    final canSeeIdCardsModule = _visibleNavItems.any((i) => i.routeKey == 10);

    final quickActions = <Widget>[
      if (_userRoleRaw == 'super_admin')
        _quickActionTile(
          label: 'Creator Panel',
          icon: Icons.admin_panel_settings_rounded,
          color: const Color(0xFF7C3AED),
          onTap: () => _navigateToRoute(8),
        ),
      if (canSeeAttendanceModule)
        _quickActionTile(
          label: 'Attendance',
          icon: Icons.fact_check_rounded,
          color: SkulColors.success,
          onTap: () => _navigateToRoute(9),
        ),
      if (canSeeAcademicsModule)
        _quickActionTile(
          label: 'Enter Marks',
          icon: Icons.edit_note_rounded,
          color: SkulColors.teal,
          onTap: () => _navigateToRoute(3, academicsTab: 0),
        ),
      if (canSeeAcademicsModule)
        _quickActionTile(
          label: 'Report Cards',
          icon: Icons.description_rounded,
          color: const Color(0xFF0284C7),
          onTap: () => _navigateToRoute(3, academicsTab: 1),
        ),
      if (canSeeIdCardsModule)
        _quickActionTile(
          label: 'ID Cards',
          icon: Icons.badge_outlined,
          color: const Color(0xFF6366F1),
          onTap: () => _navigateToRoute(10),
        ),
      if (_canAccessMyProfile)
        _quickActionTile(
          label: 'My Profile',
          icon: Icons.account_circle_rounded,
          color: const Color(0xFF0D9488),
          onTap: () => _navigateToRoute(11),
        ),
      if (_isAdminRole && !isPhone)
        _quickActionTile(
          label: 'Settings',
          icon: Icons.settings_rounded,
          color: const Color(0xFF475569),
          onTap: () => _navigateToRoute(7),
        ),
    ];

    final kpiTiles = <Widget>[
      if (canSeeStudentsModule)
        SkulKpiTile(
          label: 'Active Students',
          value: '$_totalStudents',
          subtitle: 'View learners',
          icon: Icons.people_alt_rounded,
          color: const Color(0xFF1D4ED8),
          onTap: () => _navigateToRoute(1),
        ),
      SkulKpiTile(
        label: 'Active Classes',
        value: '$_totalClasses',
        subtitle: canSeeClassesModule ? 'Manage classes' : 'School classes',
        icon: Icons.class_rounded,
        color: SkulColors.teal,
        onTap: canSeeClassesModule ? () => _navigateToRoute(2) : null,
      ),
      SkulKpiTile(
        label: 'Subjects',
        value: '$_totalSubjects',
        subtitle: canSeeClassesModule ? 'Allocations' : 'Curriculum',
        icon: Icons.menu_book_rounded,
        color: const Color(0xFF7C3AED),
        onTap: canSeeClassesModule ? () => _navigateToRoute(2) : null,
      ),
      SkulKpiTile(
        label: 'Sync Queue',
        value: '$_pendingSyncCount',
        subtitle: _pendingSyncCount > 0 ? 'Pending upload' : 'All synced',
        icon: Icons.cloud_sync_rounded,
        color: _pendingSyncCount > 0 ? SkulColors.warning : SkulColors.success,
        onTap: _showUnsyncedDetailsDialog,
      ),
    ];

    return Scrollbar(
      controller: _dashVertCtrl,
      child: SingleChildScrollView(
        controller: _dashVertCtrl,
        padding: SkulResponsive.pagePadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(isPhone ? 16 : 22),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [
                    SkulColors.navyDeep,
                    SkulColors.navy,
                    SkulColors.navySoft,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Hello, $_userName',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: isPhone ? 19 : 22,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _branding.schoolName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isPhone)
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: _isDemoMode ? null : _showUnsyncedDetailsDialog,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: (_pendingSyncCount > 0
                                      ? Colors.amber
                                      : SkulColors.teal)
                                  .withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: (_pendingSyncCount > 0
                                        ? Colors.amber.shade300
                                        : const Color(0xFF5EEAD4))
                                    .withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _pendingSyncCount > 0
                                      ? Icons.cloud_upload_outlined
                                      : Icons.cloud_done_outlined,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _pendingSyncCount > 0
                                      ? '$_pendingSyncCount'
                                      : 'Synced',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  LayoutBuilder(
                    builder: (_, constraints) {
                      final cols = constraints.maxWidth >= 780
                          ? 4
                          : (constraints.maxWidth >= 480 ? 3 : 2);
                      const spacing = 8.0;
                      final itemW =
                          (constraints.maxWidth - (spacing * (cols - 1))) /
                              cols;
                      return Wrap(
                        spacing: spacing,
                        runSpacing: spacing,
                        children: quickActions
                            .map((w) => SizedBox(width: itemW, child: w))
                            .toList(),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Last cloud sync: $_lastSyncedText',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.62),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (_, constraints) {
                final cols = constraints.maxWidth >= 820
                    ? kpiTiles.length.clamp(2, 4)
                    : 2;
                final spacing = isPhone ? 10.0 : 14.0;
                final tileW =
                    (constraints.maxWidth - (spacing * (cols - 1))) / cols;
                return Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: kpiTiles
                      .map((t) => SizedBox(width: tileW, child: t))
                      .toList(),
                );
              },
            ),
            const SizedBox(height: 16),
            if (canSeeStudentsModule)
              SkulSectionCard(
                title:
                    isPhone ? 'Recent Students' : 'Enrolled Students Directory',
                subtitle:
                    'Showing ${_recentStudents.length} of $_totalStudents active learners',
                icon: Icons.people_alt_rounded,
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => _navigateToRoute(1),
                    icon: const Icon(Icons.list_alt_rounded, size: 16),
                    label: Text(isPhone ? 'All' : 'All Students'),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SkulColors.navy,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _navigateToRoute(1),
                    icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                    label: Text(isPhone ? 'Add' : 'Register Student'),
                  ),
                ],
                child: _recentStudents.isEmpty
                    ? const SkulEmptyState(
                        icon: Icons.school_outlined,
                        title: 'No students yet',
                        message:
                            'Register learners or tap Sync to download your school roster.',
                      )
                    : (isPhone
                        ? Column(
                            children: _recentStudents
                                .map(_buildMobileStudentCard)
                                .toList(),
                          )
                        : Scrollbar(
                            controller: _dashTableHorizCtrl,
                            child: SingleChildScrollView(
                              controller: _dashTableHorizCtrl,
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.only(bottom: 8),
                              child: DataTable(
                                showCheckboxColumn: false,
                                columns: const [
                                  DataColumn(label: Text('LIN / Reg No.')),
                                  DataColumn(label: Text('Student Name')),
                                  DataColumn(label: Text('Gender')),
                                  DataColumn(label: Text('Section')),
                                  DataColumn(label: Text('Guardian Phone')),
                                  DataColumn(label: Text('Details')),
                                ],
                                rows: _recentStudents.map((s) {
                                  final isBoarding = s['section'] == 'boarding';
                                  return DataRow(
                                    onSelectChanged: (_) =>
                                        _openStudentDetailPage(s),
                                    cells: [
                                      DataCell(
                                          Text(s['registration_no'] ?? '-')),
                                      DataCell(
                                        Text(
                                          '${s['first_name']} ${s['last_name']}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            color: SkulColors.navy,
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          (s['gender'] ?? '')
                                              .toString()
                                              .toUpperCase(),
                                        ),
                                      ),
                                      DataCell(
                                        SkulStatusTag(
                                          text: (s['section'] ?? 'day')
                                              .toString()
                                              .toUpperCase(),
                                          color: isBoarding
                                              ? const Color(0xFF7C3AED)
                                              : const Color(0xFF1D4ED8),
                                        ),
                                      ),
                                      DataCell(
                                          Text(s['guardian_phone'] ?? '-')),
                                      DataCell(
                                        TextButton.icon(
                                          onPressed: () =>
                                              _openStudentDetailPage(s),
                                          icon: const Icon(
                                            Icons.open_in_new_rounded,
                                            size: 15,
                                          ),
                                          label: const Text('View'),
                                        ),
                                      ),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),
                          )),
              )
            else if (canSeeAcademicsModule)
              SkulSectionCard(
                title: 'Teacher Workspace',
                subtitle:
                    'Roll call, NCDC CBC marks, report cards, and your staff ID profile.',
                icon: Icons.school_rounded,
                child: ResponsiveFieldRow(
                  breakpoint: 520,
                  children: [
                    if (canSeeAttendanceModule)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: SkulColors.success,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _navigateToRoute(9),
                        icon: const Icon(Icons.fact_check_rounded, size: 18),
                        label: const Text('Daily Attendance'),
                      ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: SkulColors.teal,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => _navigateToRoute(3, academicsTab: 0),
                      icon: const Icon(Icons.edit_note_rounded, size: 18),
                      label: const Text('Marks Entry'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _navigateToRoute(3, academicsTab: 1),
                      icon: const Icon(Icons.description_rounded, size: 18),
                      label: const Text('Report Cards'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ChangeOwnPasswordDialog extends StatefulWidget {
  const _ChangeOwnPasswordDialog();

  @override
  State<_ChangeOwnPasswordDialog> createState() =>
      _ChangeOwnPasswordDialogState();
}

class _ChangeOwnPasswordDialogState extends State<_ChangeOwnPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _newPassCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _isSaving = false;

  @override
  void dispose() {
    _newPassCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _update() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('user_plain_cache');
      final userId = prefs.getString('user_id');
      final newPlain = _newPassCtrl.text.trim();
      final hash = sha256.convert(utf8.encode(newPlain)).toString();
      final db = await LocalDatabase.instance.database;

      if (userId != null && userId.isNotEmpty) {
        await db.update(
          'staff_users',
          {
            'password_hash': hash,
            'is_synced': 0,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [userId],
        );
        ApiSyncService.scheduleSyncSoon();
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change My Password'),
      content: SkulDialogBody(
        desktopWidth: 380,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _newPassCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New Password *'),
                validator: (v) => (v == null || v.trim().length < 6)
                    ? 'Minimum 6 characters'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirmCtrl,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Confirm Password *'),
                validator: (v) =>
                    v != _newPassCtrl.text ? 'Passwords do not match' : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: SkulColors.teal,
            foregroundColor: Colors.white,
          ),
          onPressed: _isSaving ? null : _update,
          child: Text(_isSaving ? 'Updating...' : 'Update Password'),
        ),
      ],
    );
  }
}

class _NavItem {
  final int routeKey;
  final String title;
  final String shortTitle;
  final IconData icon;
  const _NavItem({
    required this.routeKey,
    required this.title,
    required this.shortTitle,
    required this.icon,
  });
}

class MarksEntryBodyOnly extends StatefulWidget {
  final int initialTabIndex;
  final VoidCallback? onMarksChanged;
  const MarksEntryBodyOnly({
    super.key,
    this.initialTabIndex = 0,
    this.onMarksChanged,
  });

  @override
  State<MarksEntryBodyOnly> createState() => _MarksEntryBodyOnlyState();
}

class _MarksEntryBodyOnlyState extends State<MarksEntryBodyOnly>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _reportsRefreshTick = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    _tabController.addListener(_handleTabChanged);
  }

  void _handleTabChanged() {
    if (!_tabController.indexIsChanging && _tabController.index == 1) {
      setState(() => _reportsRefreshTick++);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final phone = SkulResponsive.isPhone(context);
    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: EdgeInsets.fromLTRB(phone ? 12 : 16, 10, phone ? 12 : 16, 0),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: SkulColors.border),
          ),
          child: TabBar(
            controller: _tabController,
            isScrollable: !phone,
            tabAlignment: phone ? TabAlignment.fill : TabAlignment.start,
            labelColor: SkulColors.navy,
            unselectedLabelColor: SkulColors.textMuted,
            indicatorColor: SkulColors.teal,
            indicatorWeight: 3,
            labelStyle: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: phone ? 12.5 : 13.5,
            ),
            tabs: [
              Tab(
                icon: const Icon(Icons.edit_note_rounded, size: 18),
                text: phone ? 'Marks Entry' : 'CBC Marks Entry (AoI & EoT)',
              ),
              Tab(
                icon: const Icon(Icons.description_rounded, size: 18),
                text: phone ? 'Report Cards' : 'NCDC Report Cards & Printing',
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              MarksEntryScreen(
                embedded: true,
                onMarksSaved: widget.onMarksChanged,
              ),
              ReportCardsScreen(
                key: ValueKey('live_reports_$_reportsRefreshTick'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}