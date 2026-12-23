import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../services/api_sync_service.dart';
import '../services/local_notification_service.dart';
import '../utils/school_branding.dart';

// Unified Phase C design tokens
const Color _navy = Color(0xFF0B2942);
const Color _teal = Color(0xFF00A896);
const Color _tealBg = Color(0xFFE6F7F5);
const Color _purple = Color(0xFF7C3AED);
const Color _purpleBg = Color(0xFFF3E8FF);
const Color _info = Color(0xFF1D4ED8);
const Color _infoBg = Color(0xFFEFF6FF);
const Color _danger = Color(0xFFB91C1C);
const Color _dangerBg = Color(0xFFFEF2F2);
const Color _surface = Color(0xFFF8FAFC);
const Color _border = Color(0xFFE2E8F0);
const Color _muted = Color(0xFF64748B);
const Color _pageBg = Color(0xFFF4F7FB);

class NotificationsHelper {
  static Future<int> getUnreadCount() async {
    final prefs = await SharedPreferences.getInstance();
    final role = (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
    final userId = prefs.getString('user_id') ?? 'local_user';
    final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
    if (role == 'super_admin' && !isDemo) return 0;

    final db = await LocalDatabase.instance.database;
    final rows = await db.query('school_notifications');
    final isAdminViewer = role == 'school_admin' ||
        role == 'admin' ||
        (role == 'super_admin' && isDemo);

    int unread = 0;
    for (final r in rows) {
      final target = (r['target_role'] ?? 'all').toString().toLowerCase().trim();
      final ownParentTag = 'parent:${userId.toLowerCase()}';
      if (role == 'parent') {
        if (target != ownParentTag && target != 'parents' && target != 'parent') continue;
      } else {
        if (target.startsWith('parent:')) continue;
        if (target != 'all' && target != role && !isAdminViewer) continue;
      }
      final readList = (r['read_by_users'] ?? '')
          .toString()
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet();
      if (!readList.map((e) => e.toLowerCase()).contains(userId.toLowerCase())) {
        unread++;
      }
    }

    if (role == 'parent') return unread;
    final smartAlerts = await computeSmartSystemAlerts();
    return unread + smartAlerts.length;
  }

  static Future<List<Map<String, String>>> computeSmartSystemAlerts() async {
    final prefs = await SharedPreferences.getInstance();
    final role = (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
    final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
    final db = await LocalDatabase.instance.database;
    final branding = await SchoolBranding.load();
    final alerts = <Map<String, String>>[];

    if (branding.termEndDate.isNotEmpty &&
        branding.termEndDate.toUpperCase() != 'TBD') {
      alerts.add({
        'title': 'Term Closing Date: ${branding.termEndDate}',
        'message':
            'Finalize all AoI/EoT marks, report cards, and bursar fee balances before term closure.',
        'category': 'deadline',
      });
    }

    if ({'school_admin', 'admin', 'dos', 'teacher'}.contains(role) ||
        (role == 'super_admin' && isDemo)) {
      final activeStudents = Sqflite.firstIntValue(
            await db.rawQuery(
              "SELECT COUNT(*) FROM students WHERE LOWER(status) = 'active'",
            ),
          ) ??
          0;
      final currentTerms =
          await db.query('terms', where: 'is_current = 1', limit: 1);
      final currentTermId =
          currentTerms.isNotEmpty ? currentTerms.first['id'].toString() : null;

      final marksCount = currentTermId != null
          ? (Sqflite.firstIntValue(
                await db.rawQuery(
                  'SELECT COUNT(*) FROM marks WHERE term_id = ?',
                  [currentTermId],
                ),
              ) ??
              0)
          : (Sqflite.firstIntValue(
                await db.rawQuery('SELECT COUNT(*) FROM marks'),
              ) ??
              0);

      if (activeStudents > 0 && marksCount == 0) {
        alerts.add({
          'title': 'No CBC Exam Marks Entered Yet',
          'message':
              '$activeStudents active learners are registered, with 0 marks entered for the active term.',
          'category': 'academic',
        });
      }
    }

    if (!isDemo) {
      final unsynced = Sqflite.firstIntValue(await db.rawQuery('''
            SELECT
              (SELECT COUNT(*) FROM staff_users WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM teacher_subject_allocations WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM students WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM marks WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM fee_payments WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM staff_profiles WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM staff_payroll WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM procurement_orders WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM school_expenditures WHERE is_synced = 0) +
              (SELECT COUNT(*) FROM school_notifications WHERE is_synced = 0)
          ''')) ??
          0;
      if (unsynced > 0) {
        alerts.add({
          'title': '$unsynced Offline Record(s) Pending Sync',
          'message':
              'Connect online or tap "Sync Now" to push updates and notices to all staff computers.',
          'category': 'general',
        });
      }
    }

    return alerts;
  }
}

class NotificationsDialog extends StatefulWidget {
  final VoidCallback onUpdated;
  const NotificationsDialog({super.key, required this.onUpdated});

  @override
  State<NotificationsDialog> createState() => _NotificationsDialogState();
}

class _NotificationsDialogState extends State<NotificationsDialog> {
  final _uuid = const Uuid();
  List<Map<String, dynamic>> _notices = [];
  List<Map<String, String>> _smartAlerts = [];
  String _userId = '';
  String _userName = 'Staff';
  String _userRole = 'school_admin';
  String _schoolId = 'default_school';
  bool _isDemoMode = false;
  bool _isLoading = true;
  bool _isMarkingAll = false;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final role = (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
    final userId = prefs.getString('user_id') ?? 'local_user';
    final isDemo = prefs.getBool('is_pitch_demo_mode') ?? false;
    final isAdminViewer = role == 'school_admin' ||
        role == 'admin' ||
        (role == 'super_admin' && isDemo);
    final db = await LocalDatabase.instance.database;

    final allRows =
        await db.query('school_notifications', orderBy: 'created_at DESC');
    final ownParentTag = 'parent:${userId.toLowerCase()}';
    final visible = allRows.where((r) {
      final target = (r['target_role'] ?? 'all').toString().toLowerCase().trim();
      if (role == 'parent') {
        return target == ownParentTag || target == 'parents' || target == 'parent';
      }
      if (target.startsWith('parent:')) return false;
      return target == 'all' || target == role || isAdminViewer;
    }).toList();

    final smart = role == 'parent' ? <Map<String, String>>[] : await NotificationsHelper.computeSmartSystemAlerts();

    if (!mounted) return;
    setState(() {
      _userId = userId;
      _userName = prefs.getString('user_name') ?? 'Staff';
      _userRole = role;
      _schoolId = prefs.getString('school_id') ?? 'default_school';
      _isDemoMode = isDemo;
      _notices = visible;
      _smartAlerts = smart;
      _isLoading = false;
    });
  }

  bool _isRead(Map<String, dynamic> row) {
    final list = (row['read_by_users'] ?? '')
        .toString()
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    return list.map((e) => e.toLowerCase()).contains(_userId.toLowerCase());
  }

  int get _unreadNoticeCount => _notices.where((n) => !_isRead(n)).length;

  List<Map<String, dynamic>> get _filteredNotices {
    return _notices.where((n) {
      if (_filter == 'all') return true;
      if (_filter == 'unread') return !_isRead(n);
      return (n['category'] ?? 'general').toString().toLowerCase() == _filter;
    }).toList();
  }

  Future<void> _markAsRead(Map<String, dynamic> row) async {
    if (_isRead(row)) return;
    final db = await LocalDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    final current = (row['read_by_users'] ?? '')
        .toString()
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    current.add(_userId);

    await db.update(
      'school_notifications',
      {
        'read_by_users': current.join(','),
        'is_synced': 0,
        'updated_at': nowIso,
      },
      where: 'id = ?',
      whereArgs: [row['id']],
    );
    ApiSyncService.scheduleSyncSoon();
    await _loadNotifications();
    if (mounted) widget.onUpdated();
  }

  Future<void> _markAllRead() async {
    if (_isMarkingAll || _unreadNoticeCount == 0) return;
    setState(() => _isMarkingAll = true);
    try {
      final db = await LocalDatabase.instance.database;
      final nowIso = DateTime.now().toIso8601String();

      await db.transaction((txn) async {
        for (final row in _notices) {
          if (_isRead(row)) continue;
          final current = (row['read_by_users'] ?? '')
              .toString()
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toSet();
          current.add(_userId);
          await txn.update(
            'school_notifications',
            {
              'read_by_users': current.join(','),
              'is_synced': 0,
              'updated_at': nowIso,
            },
            where: 'id = ?',
            whereArgs: [row['id']],
          );
        }
      });

      ApiSyncService.scheduleSyncSoon();
      await _loadNotifications();
      if (mounted) widget.onUpdated();
    } finally {
      if (mounted) setState(() => _isMarkingAll = false);
    }
  }

  Future<void> _deleteNotice(Map<String, dynamic> row) async {
    final title = (row['title'] ?? 'this notice').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _dialogShell(
        context: ctx,
        maxWidth: 400,
        icon: Icons.delete_outline_rounded,
        title: 'Delete Notice?',
        subtitle: 'This action queues removal for all synced devices',
        accentColor: _danger,
        body: Text(
          'Remove "$title" from staff broadcasts across synced computers?',
          style: const TextStyle(fontSize: 13.5, color: _navy, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _danger,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete Notice',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final db = await LocalDatabase.instance.database;
    final id = row['id'].toString();
    await db.delete('school_notifications', where: 'id = ?', whereArgs: [id]);
    await LocalDatabase.instance.queueDeletion('school_notifications', id);
    ApiSyncService.scheduleSyncSoon();
    await _loadNotifications();
    if (!mounted) return;
    widget.onUpdated();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Notice deleted and queued for sync.'),
        backgroundColor: _navy,
      ),
    );
  }

  Future<void> _showCreateNoticeDialog() async {
    final published = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreateNoticeDialog(
        uuid: _uuid,
        schoolId: _schoolId,
        userId: _userId,
        userName: _userName,
        userRole: _userRole,
      ),
    );

    if (published == true && mounted) {
      await _loadNotifications();
      if (mounted) widget.onUpdated();
    }
  }

  _CatMeta _categoryMeta(String cat) {
    switch (cat.toLowerCase()) {
      case 'deadline':
        return const _CatMeta(
          'DEADLINE',
          Icons.alarm_on_rounded,
          _danger,
          _dangerBg,
        );
      case 'academic':
        return const _CatMeta(
          'ACADEMIC',
          Icons.menu_book_rounded,
          _info,
          _infoBg,
        );
      case 'finance':
        return const _CatMeta(
          'FINANCE',
          Icons.payments_outlined,
          _purple,
          _purpleBg,
        );
      default:
        return const _CatMeta(
          'GENERAL',
          Icons.campaign_rounded,
          _teal,
          _tealBg,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isPhone = size.width < 650;
    final canPost =
        {'school_admin', 'admin', 'dos', 'bursar'}.contains(_userRole) ||
            (_userRole == 'super_admin' && _isDemoMode);

    final content = Column(
      children: [
        _buildHeader(isPhone),
        if (!isPhone) _buildDesktopSubheader(canPost),
        _buildFilterStrip(),
        const Divider(height: 1, color: _border),
        Expanded(
          child: Container(
            color: _pageBg,
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: _teal),
                  )
                : RefreshIndicator(
                    color: _teal,
                    onRefresh: _loadNotifications,
                    child: _buildBodyList(canPost, isPhone),
                  ),
          ),
        ),
        if (isPhone && canPost) _buildPhoneStickyFooter(),
      ],
    );

    if (isPhone) {
      return Dialog.fullscreen(
        backgroundColor: _pageBg,
        child: content,
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 700,
          maxHeight: (size.height * 0.88).clamp(480.0, 680.0),
        ),
        child: content,
      ),
    );
  }

  Widget _buildHeader(bool isPhone) {
    final unread = _unreadNoticeCount;
    final alerts = _smartAlerts.length;
    final subtitleParts = <String>[
      if (unread > 0) '$unread unread',
      if (alerts > 0) '$alerts reminder${alerts == 1 ? '' : 's'}',
      if (unread == 0 && alerts == 0) 'All caught up',
    ];

    final headerInner = Padding(
      padding: EdgeInsets.fromLTRB(isPhone ? 14 : 18, 12, isPhone ? 8 : 12, 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.notifications_active_rounded,
              color: Color(0xFF5EEAD4),
              size: 20,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isPhone
                      ? 'Notifications & Deadlines'
                      : 'School Notifications & Deadlines Center',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 1),
                Text(
                  subtitleParts.join(' • '),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (unread > 0)
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF5EEAD4),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 34),
              ),
              onPressed: _isMarkingAll ? null : _markAllRead,
              icon: _isMarkingAll
                  ? const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        color: Color(0xFF5EEAD4),
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.done_all_rounded, size: 17),
              label: Text(
                isPhone ? 'Read All' : 'Mark All Read',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );

    return Container(
      width: double.infinity,
      color: _navy,
      child: isPhone ? SafeArea(bottom: false, child: headerInner) : headerInner,
    );
  }

  Widget _buildDesktopSubheader(bool canPost) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
      child: Row(
        children: [
          const Icon(Icons.sync_rounded, size: 16, color: _muted),
          const SizedBox(width: 7),
          const Expanded(
            child: Text(
              'Broadcasts sync automatically across all staff computers and phones',
              style: TextStyle(fontSize: 12, color: _muted),
            ),
          ),
          if (canPost)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: _showCreateNoticeDialog,
              icon: const Icon(Icons.add_alert_rounded, size: 17),
              label: const Text(
                'Post Notice / Deadline',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterStrip() {
    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _filterChip('all', 'All (${_notices.length})'),
            const SizedBox(width: 6),
            _filterChip('unread', 'Unread ($_unreadNoticeCount)'),
            const SizedBox(width: 6),
            _filterChip('deadline', 'Deadlines'),
            const SizedBox(width: 6),
            _filterChip('academic', 'Academic'),
            const SizedBox(width: 6),
            _filterChip('finance', 'Finance'),
            const SizedBox(width: 6),
            _filterChip('general', 'General'),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String value, String label) {
    final selected = _filter == value;
    Color activeColor = _navy;
    if (value == 'unread') activeColor = _teal;
    if (value == 'deadline') activeColor = _danger;
    if (value == 'academic') activeColor = _info;
    if (value == 'finance') activeColor = _purple;

    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : _navy,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selectedColor: activeColor,
      backgroundColor: _surface,
      side: BorderSide(color: selected ? activeColor : _border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  Widget _buildBodyList(bool canPost, bool isPhone) {
    final filtered = _filteredNotices;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        isPhone ? 12 : 18,
        14,
        isPhone ? 12 : 18,
        24,
      ),
      children: [
        if (_smartAlerts.isNotEmpty && _filter == 'all') ...[
          _sectionLabel(
            'Automatic System & Deadline Reminders',
            Icons.alarm_on_rounded,
          ),
          const SizedBox(height: 8),
          for (final a in _smartAlerts) _buildSmartAlertCard(a),
          const SizedBox(height: 14),
        ],
        _sectionLabel(
          'Staff Announcements & Scheduled Deadlines',
          Icons.campaign_rounded,
        ),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          _emptyState(
            icon: _filter == 'all'
                ? Icons.notifications_none_rounded
                : Icons.filter_list_off_rounded,
            title: _filter == 'all'
                ? 'No staff announcements yet'
                : 'No notices in this category',
            subtitle: _filter == 'all'
                ? (canPost
                    ? 'Tap "Post Notice / Deadline" to broadcast an update to staff.'
                    : 'Announcements and deadlines from administration will appear here.')
                : 'Switch filter back to All to see every announcement.',
            actionLabel: _filter == 'all'
                ? (canPost ? 'Post Notice' : null)
                : 'Show All',
            onAction: _filter == 'all'
                ? (canPost ? _showCreateNoticeDialog : null)
                : () => setState(() => _filter = 'all'),
          )
        else
          for (final n in filtered) _buildNoticeCard(n, canPost),
      ],
    );
  }

  Widget _buildSmartAlertCard(Map<String, String> a) {
    final meta = _categoryMeta(a['category'] ?? 'general');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: meta.bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: meta.fg.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.75),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(meta.icon, color: meta.fg, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  a['title'] ?? '',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: meta.fg,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  a['message'] ?? '',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: _navy,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoticeCard(Map<String, dynamic> n, bool canPost) {
    final read = _isRead(n);
    final meta = _categoryMeta((n['category'] ?? 'general').toString());
    final dueDate = (n['due_date'] ?? '').toString().trim();
    final rawAudience = (n['target_role'] ?? 'all').toString().trim();
    final audience = rawAudience.toLowerCase().startsWith('parent:') ? 'YOUR CHILD' : rawAudience.toUpperCase();
    final postedBy = (n['created_by_name'] ?? 'Admin').toString();
    final postedRole = (n['created_by_role'] ?? 'STAFF').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: read ? Colors.white : const Color(0xFFF0FDFA),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: read ? _border : _teal,
          width: read ? 1 : 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () => _markAsRead(n),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Overflow-safe header row: wrapping left badges + trailing actions
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _tag(meta.label, meta.bg, meta.fg),
                          if (dueDate.isNotEmpty)
                            _tag('Due: $dueDate', _dangerBg, _danger),
                          if (!read) _tag('NEW', _teal, Colors.white),
                        ],
                      ),
                    ),
                    if (canPost)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        tooltip: 'Delete Notice',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: _danger,
                        ),
                        onPressed: () => _deleteNotice(n),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  (n['title'] ?? '').toString(),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: _navy,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  (n['message'] ?? '').toString(),
                  style: const TextStyle(
                    fontSize: 12.8,
                    color: Color(0xFF1E293B),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 9),
                const Divider(height: 1, color: _border),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.person_outline_rounded,
                          size: 13.5,
                          color: _muted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '$postedBy ($postedRole)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: _muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.group_outlined,
                          size: 13.5,
                          color: _muted,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            'Audience: $audience',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: _muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!read)
                      const Text(
                        'Tap to mark read',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: _teal,
                          fontWeight: FontWeight.w700,
                        ),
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

  Widget _buildPhoneStickyFooter() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: _border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _showCreateNoticeDialog,
            icon: const Icon(Icons.add_alert_rounded, size: 19),
            label: const Text(
              'Post Notice / Deadline',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Dedicated Create Notice Dialog (safe controller lifecycle & responsive rows)
// =============================================================================
class _CreateNoticeDialog extends StatefulWidget {
  final Uuid uuid;
  final String schoolId;
  final String userId;
  final String userName;
  final String userRole;

  const _CreateNoticeDialog({
    required this.uuid,
    required this.schoolId,
    required this.userId,
    required this.userName,
    required this.userRole,
  });

  @override
  State<_CreateNoticeDialog> createState() => _CreateNoticeDialogState();
}

class _CreateNoticeDialogState extends State<_CreateNoticeDialog> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();
  final _dueCtrl = TextEditingController();
  String _category = 'deadline';
  String _targetRole = 'all';
  bool _isSaving = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _msgCtrl.dispose();
    _dueCtrl.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    try {
      final db = await LocalDatabase.instance.database;
      final nowIso = DateTime.now().toIso8601String();
      final noticeId = widget.uuid.v4();

      await db.insert('school_notifications', {
        'id': noticeId,
        'school_id': widget.schoolId,
        'title': _titleCtrl.text.trim(),
        'message': _msgCtrl.text.trim(),
        'category': _category,
        'target_role': _targetRole,
        'due_date': _dueCtrl.text.trim(),
        'created_by_name': widget.userName,
        'created_by_role': widget.userRole.toUpperCase(),
        'read_by_users': widget.userId,
        'is_synced': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      await LocalNotificationService.instance.markIdsAsSeen([noticeId]);
      ApiSyncService.scheduleSyncSoon();

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not publish notice: $e'),
            backgroundColor: _danger,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _dialogShell(
      context: context,
      maxWidth: 460,
      icon: Icons.campaign_rounded,
      title: 'Post Notice / Deadline',
      subtitle: 'Queued for automatic sync across staff devices',
      accentColor: _navy,
      body: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _titleCtrl,
              textInputAction: TextInputAction.next,
              decoration: _inputDeco(
                label: 'Notice / Deadline Title *',
                hint: 'e.g. S.1 - S.4 AoI Marks Submission Deadline',
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Title is required'
                  : null,
            ),
            const SizedBox(height: 12),
            _responsivePair(
              first: DropdownButtonFormField<String>(
                key: ValueKey(_category),
                initialValue: _category,
                isExpanded: true,
                decoration: _inputDeco(label: 'Category'),
                items: const [
                  DropdownMenuItem(
                    value: 'deadline',
                    child: Text('Deadline / Urgent'),
                  ),
                  DropdownMenuItem(
                    value: 'academic',
                    child: Text('Academics & Exams'),
                  ),
                  DropdownMenuItem(
                    value: 'finance',
                    child: Text('Bursar & Fees'),
                  ),
                  DropdownMenuItem(
                    value: 'general',
                    child: Text('General Notice'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _category = v);
                },
              ),
              second: DropdownButtonFormField<String>(
                key: ValueKey(_targetRole),
                initialValue: _targetRole,
                isExpanded: true,
                decoration: _inputDeco(label: 'Send To'),
                items: const [
                  DropdownMenuItem(
                    value: 'all',
                    child: Text('All School Staff'),
                  ),
                  DropdownMenuItem(
                    value: 'teacher',
                    child: Text('Teachers Only'),
                  ),
                  DropdownMenuItem(
                    value: 'dos',
                    child: Text('Director of Studies'),
                  ),
                  DropdownMenuItem(
                    value: 'bursar',
                    child: Text('Bursar Office'),
                  ),
                  DropdownMenuItem(
                    value: 'parents',
                    child: Text('Parents / Guardians Only'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _targetRole = v);
                },
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _dueCtrl,
              decoration: _inputDeco(
                label: 'Deadline Date (Optional)',
                hint: 'e.g. 2026-12-18 or Friday 18 Dec',
                prefixIcon: Icons.event_rounded,
                suffix: IconButton(
                  tooltip: 'Pick Date',
                  icon: const Icon(Icons.calendar_month_rounded, size: 19),
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: DateTime.now(),
                      firstDate:
                          DateTime.now().subtract(const Duration(days: 30)),
                      lastDate: DateTime.now().add(const Duration(days: 730)),
                    );
                    if (picked != null && mounted) {
                      setState(() {
                        _dueCtrl.text =
                            picked.toIso8601String().split('T').first;
                      });
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _msgCtrl,
              maxLines: 4,
              decoration: _inputDeco(
                label: 'Message / Instructions *',
                hint: 'Enter full details for staff...',
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Message is required'
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: _teal,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: _isSaving
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Icon(Icons.send_rounded, size: 16),
          label: Text(
            _isSaving ? 'Publishing...' : 'Publish & Queue Sync',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          onPressed: _isSaving ? null : _publish,
        ),
      ],
    );
  }
}

// =============================================================================
// Self-contained Phase C UI helpers
// =============================================================================
class _CatMeta {
  final String label;
  final IconData icon;
  final Color fg;
  final Color bg;
  const _CatMeta(this.label, this.icon, this.fg, this.bg);
}

Widget _tag(String text, Color bg, Color fg) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w800,
        color: fg,
        letterSpacing: 0.2,
      ),
    ),
  );
}

Widget _sectionLabel(String text, IconData icon) {
  return Row(
    children: [
      Icon(icon, size: 15, color: _navy),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: _muted,
            letterSpacing: 0.4,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}

InputDecoration _inputDeco({
  required String label,
  String? hint,
  IconData? prefixIcon,
  Widget? suffix,
}) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 12.5, color: _muted),
    prefixIcon: prefixIcon != null
        ? Icon(prefixIcon, size: 18, color: _muted)
        : null,
    suffixIcon: suffix,
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: _border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: _border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: _teal, width: 1.4),
    ),
  );
}

Widget _responsivePair({required Widget first, required Widget second}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 400) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            const SizedBox(height: 10),
            second,
          ],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 10),
          Expanded(child: second),
        ],
      );
    },
  );
}

Widget _dialogShell({
  required BuildContext context,
  required double maxWidth,
  required IconData icon,
  required String title,
  required String subtitle,
  required Color accentColor,
  required Widget body,
  required List<Widget> actions,
}) {
  final mq = MediaQuery.sizeOf(context);
  final inset = mq.width < 520 ? 12.0 : 24.0;
  return Dialog(
    insetPadding: EdgeInsets.symmetric(horizontal: inset, vertical: 18),
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth,
        maxHeight: mq.height * 0.9,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 15, 16, 15),
            decoration: BoxDecoration(color: accentColor),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: body,
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: _surface,
              border: Border(top: BorderSide(color: _border)),
            ),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: actions,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _emptyState({
  required IconData icon,
  required String title,
  required String subtitle,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  return Center(
    child: Container(
      constraints: const BoxConstraints(maxWidth: 360),
      margin: const EdgeInsets.symmetric(vertical: 20),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(13),
            decoration: const BoxDecoration(
              color: _surface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: _muted),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: _navy,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: _muted),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: onAction,
              child: Text(actionLabel),
            ),
          ],
        ],
      ),
    ),
  );
}