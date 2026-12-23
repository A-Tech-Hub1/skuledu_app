import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';

class ClassesSubjectsScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  const ClassesSubjectsScreen({super.key, this.onDataChanged});

  @override
  State<ClassesSubjectsScreen> createState() => _ClassesSubjectsScreenState();
}

class _ClassesSubjectsScreenState extends State<ClassesSubjectsScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0B2942);
  static const Color _teal = Color(0xFF00A896);
  static const Color _purple = Color(0xFF7C3AED);
  static const Color _danger = Color(0xFFB91C1C);
  static const Color _surface = Color(0xFFF8FAFC);
  static const Color _border = Color(0xFFE2E8F0);
  static const Color _muted = Color(0xFF64748B);

  final _uuid = const Uuid();
  late final TabController _tabController;

  final ScrollController _classesScrollCtrl = ScrollController();
  final ScrollController _streamsScrollCtrl = ScrollController();
  final ScrollController _subjectsScrollCtrl = ScrollController();
  final ScrollController _allocVertCtrl = ScrollController();
  final ScrollController _allocHorizCtrl = ScrollController();
  final ScrollController _examsScrollCtrl = ScrollController();
  final ScrollController _scalesScrollCtrl = ScrollController();
  final _subjectSearchCtrl = TextEditingController();

  List<Map<String, dynamic>> _classes = List.empty();
  List<Map<String, dynamic>> _streams = List.empty();
  List<Map<String, dynamic>> _subjects = List.empty();
  List<Map<String, dynamic>> _examSets = List.empty();
  List<Map<String, dynamic>> _gradingScales = List.empty();
  List<Map<String, dynamic>> _teachers = List.empty();
  List<Map<String, dynamic>> _allStaffUsers = List.empty();
  List<Map<String, dynamic>> _allocations = List.empty();

  Map<String, String> _classNames = {};
  Map<String, String> _subjectNames = {};
  Map<String, String> _teacherNames = {};
  Map<String, String> _termNamesById = {};
  Map<String, int> _studentCountByClass = {};
  Map<String, int> _studentCountByStream = {};
  Map<String, int> _streamCountByClass = {};

  String? _currentTermId;
  String _activeTermName = 'Current Term';
  String? _filterStreamClassId;
  String? _filterAllocClassId;
  String? _filterScaleLevel;
  String _userRole = 'school_admin';

  bool get _canManageCurriculum =>
      _userRole == 'school_admin' || _userRole == 'admin' || _userRole == 'dos';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _classesScrollCtrl.dispose();
    _streamsScrollCtrl.dispose();
    _subjectsScrollCtrl.dispose();
    _allocVertCtrl.dispose();
    _allocHorizCtrl.dispose();
    _examsScrollCtrl.dispose();
    _scalesScrollCtrl.dispose();
    _subjectSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final db = await LocalDatabase.instance.database;

    final role = (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
    final schoolId = (prefs.getString('school_id') ?? '').trim();

    Future<List<Map<String, dynamic>>> fetchTable(
      String table, {
      String? orderBy,
    }) {
      if (schoolId.isNotEmpty) {
        return db.query(
          table,
          where: 'school_id = ?',
          whereArgs: [schoolId],
          orderBy: orderBy,
        );
      }
      return db.query(table, orderBy: orderBy);
    }

    final classes = await fetchTable('classes', orderBy: 'sort_order ASC, name ASC');
    final streams = await fetchTable('streams', orderBy: 'name ASC');
    final subjects = await fetchTable('subjects', orderBy: 'name ASC');
    final examSets = await fetchTable('exam_sets');
    final gradingScales = await fetchTable(
      'grading_scales',
      orderBy: 'level ASC, min_score DESC',
    );
    final allTerms = await fetchTable('terms');
    final students = await fetchTable('students');
    final allUsers = await fetchTable('staff_users', orderBy: 'full_name ASC');
    final activeUsers =
        allUsers.where((u) => (u['is_active'] ?? 1) == 1).toList();
    final allocations = await fetchTable('teacher_subject_allocations');

    final counts = <String, int>{};
    final streamCounts = <String, int>{};
    for (final s in students) {
      final status = (s['status'] ?? 'active').toString().toLowerCase();
      if (status != 'active') continue;
      final cid = s['current_class_id']?.toString() ?? '';
      if (cid.isNotEmpty) {
        counts[cid] = (counts[cid] ?? 0) + 1;
      }
      final stId = s['current_stream_id']?.toString() ?? '';
      if (stId.isNotEmpty) {
        streamCounts[stId] = (streamCounts[stId] ?? 0) + 1;
      }
    }

    final streamsPerClass = <String, int>{};
    for (final st in streams) {
      final cid = (st['class_id'] ?? '').toString();
      if (cid.isNotEmpty) {
        streamsPerClass[cid] = (streamsPerClass[cid] ?? 0) + 1;
      }
    }

    String? currentTermId;
    String activeTermName = 'Current Term';
    for (final t in allTerms) {
      if ((t['is_current'] ?? 0) == 1) {
        currentTermId = t['id'].toString();
        activeTermName = (t['name'] ?? 'Current Term').toString();
        break;
      }
    }
    if (currentTermId == null && allTerms.isNotEmpty) {
      currentTermId = allTerms.first['id'].toString();
      activeTermName = (allTerms.first['name'] ?? 'Current Term').toString();
    }

    if (!mounted) return;
    setState(() {
      _userRole = role;
      _classes = classes;
      _streams = streams;
      _subjects = subjects;
      _examSets = examSets;
      _gradingScales = gradingScales;
      _teachers = activeUsers;
      _allStaffUsers = allUsers;
      _allocations = allocations;

      _classNames = {
        for (final c in classes) c['id'].toString(): (c['name'] ?? '').toString()
      };
      _subjectNames = {
        for (final s in subjects) s['id'].toString(): (s['name'] ?? '').toString()
      };
      _teacherNames = {
        for (final u in activeUsers)
          u['id'].toString(): (u['full_name'] ?? '').toString()
      };
      _termNamesById = {
        for (final t in allTerms) t['id'].toString(): (t['name'] ?? '').toString()
      };
      _studentCountByClass = counts;
      _studentCountByStream = streamCounts;
      _streamCountByClass = streamsPerClass;

      _currentTermId = currentTermId;
      _activeTermName = activeTermName;
      if (_filterAllocClassId != null &&
          !_classNames.containsKey(_filterAllocClassId)) {
        _filterAllocClassId = null;
      }
      if (_filterStreamClassId != null &&
          !_classNames.containsKey(_filterStreamClassId)) {
        _filterStreamClassId = null;
      }
    });
  }

  String _formatLevelLabel(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'nursery':
        return 'Nursery / ECD';
      case 'primary':
        return 'Primary';
      case 'o_level':
        return 'O-Level (Lower Sec)';
      case 'a_level':
        return 'A-Level (Upper Sec)';
      default:
        return (raw ?? '').toUpperCase();
    }
  }

  String _shortLevelLabel(String? raw) {
    switch ((raw ?? '').toLowerCase()) {
      case 'nursery':
        return 'Nursery';
      case 'primary':
        return 'Primary';
      case 'o_level':
        return 'O-Level';
      case 'a_level':
        return 'A-Level';
      default:
        return (raw ?? '').toUpperCase();
    }
  }

  String _formatScoreBound(dynamic val) {
    final d = double.tryParse(val?.toString() ?? '') ?? 0.0;
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(1);
  }

  Widget _responsivePair(bool isPhone, Widget first, Widget second) {
    if (isPhone) {
      return Column(
        children: [
          first,
          const SizedBox(height: 12),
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
  }

  Widget _dialogShell({
    required BuildContext ctx,
    required IconData icon,
    required Color accent,
    required String title,
    String? subtitle,
    required Widget body,
    required List<Widget> actions,
    double desktopWidth = 440,
  }) {
    final size = MediaQuery.sizeOf(ctx);
    final isPhone = size.width < 650;
    final width = isPhone ? (size.width - 24).clamp(280.0, desktopWidth) : desktopWidth;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 24, vertical: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width,
          maxHeight: size.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: accent, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _navy,
                          ),
                        ),
                        if (subtitle != null && subtitle.isNotEmpty)
                          Text(subtitle, style: const TextStyle(fontSize: 11.5, color: _muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, color: _muted),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: body,
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tag(String label, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fg.withValues(alpha: 0.18)),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }

  Widget _emptyState(IconData icon, String title, String subtitle, {Widget? action}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _surface,
                shape: BoxShape.circle,
                border: Border.all(color: _border),
              ),
              child: Icon(icon, size: 28, color: _muted),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: _navy),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: _muted),
            ),
            if (action != null) ...[
              const SizedBox(height: 14),
              action,
            ],
          ],
        ),
      ),
    );
  }

  Future<bool> _confirmDeleteDialog({
    required String title,
    required String message,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold, color: _navy, fontSize: 16),
              ),
            ),
          ],
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// Assign a Teacher to a Specific Class & Subject
  Future<void> _showAssignTeacherDialog({
    String? preselectedClassId,
    String? preselectedSubjectId,
    String? preselectedTeacherId,
  }) async {
    if (!_canManageCurriculum) return;

    if (_classes.isEmpty || _subjects.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please ensure at least one Class and one Subject exist first.'),
        ),
      );
      return;
    }

    String selectedClassId =
        (preselectedClassId != null && _classNames.containsKey(preselectedClassId))
            ? preselectedClassId
            : _classes.first['id'].toString();
    String selectedSubjectId = (preselectedSubjectId != null &&
            _subjectNames.containsKey(preselectedSubjectId))
        ? preselectedSubjectId
        : _subjects.first['id'].toString();
    String? selectedTeacherId = (preselectedTeacherId != null &&
            _teacherNames.containsKey(preselectedTeacherId))
        ? preselectedTeacherId
        : (_teachers.isNotEmpty
            ? _teachers.first['id'].toString()
            : '__NEW_TEACHER__');

    final quickTeacherNameCtrl = TextEditingController();
    final quickTeacherEmailCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isAddingQuickTeacher = selectedTeacherId == '__NEW_TEACHER__';

          return _dialogShell(
            ctx: ctx,
            icon: Icons.person_pin_rounded,
            accent: _navy,
            title: 'Assign Subject Teacher',
            subtitle: 'Shown automatically on report cards',
            body: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey('alloc_cls_$selectedClassId'),
                    initialValue: selectedClassId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Class *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _classes
                        .map((c) => DropdownMenuItem(
                              value: c['id'].toString(),
                              child: Text(
                                (c['name'] ?? '').toString(),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setDialogState(() => selectedClassId = v!),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: ValueKey('alloc_sub_$selectedSubjectId'),
                    initialValue: selectedSubjectId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Subject *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _subjects
                        .map((s) => DropdownMenuItem(
                              value: s['id'].toString(),
                              child: Text(
                                '${s['name']} (${s['code'] ?? ''})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ))
                        .toList(),
                    onChanged: (v) => setDialogState(() => selectedSubjectId = v!),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    key: ValueKey('alloc_tch_$selectedTeacherId'),
                    initialValue: selectedTeacherId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Assigned Teacher *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      ..._teachers.map((t) => DropdownMenuItem(
                            value: t['id'].toString(),
                            child: Text(
                              '${t['full_name']} (${(t['role'] ?? 'teacher').toString().toUpperCase()})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          )),
                      const DropdownMenuItem(
                        value: '__NEW_TEACHER__',
                        child: Text(
                          '+ Add New Teacher Now...',
                          style: TextStyle(color: _teal, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                    onChanged: (v) => setDialogState(() => selectedTeacherId = v),
                  ),
                  if (isAddingQuickTeacher) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Quick Teacher Registration (Default: password123)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: _navy,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: quickTeacherNameCtrl,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Teacher Full Name *',
                              hintText: 'e.g. Mr. Mugisha Robert',
                              border: OutlineInputBorder(),
                              filled: true,
                              fillColor: Colors.white,
                              isDense: true,
                            ),
                            validator: (v) => isAddingQuickTeacher &&
                                    (v == null || v.trim().isEmpty)
                                ? 'Enter teacher full name'
                                : null,
                          ),
                          const SizedBox(height: 10),
                          TextFormField(
                            controller: quickTeacherEmailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Teacher Login Email *',
                              hintText: 'e.g. mugisha@school.ac.ug',
                              border: OutlineInputBorder(),
                              filled: true,
                              fillColor: Colors.white,
                              isDense: true,
                            ),
                            validator: (v) {
                              if (!isAddingQuickTeacher) return null;
                              final email = (v ?? '').trim().toLowerCase();
                              if (email.isEmpty || !email.contains('@')) {
                                return 'Enter a valid teacher email';
                              }
                              final duplicate = _allStaffUsers.any(
                                (u) =>
                                    (u['email'] ?? '')
                                        .toString()
                                        .trim()
                                        .toLowerCase() ==
                                    email,
                              );
                              if (duplicate) {
                                return 'A staff account with this email already exists';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Save Allocation'),
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final prefs = await SharedPreferences.getInstance();
                  final schoolId =
                      prefs.getString('school_id') ?? 'default_school';
                  final db = await LocalDatabase.instance.database;
                  final nowIso = DateTime.now().toIso8601String();

                  String finalTeacherId = selectedTeacherId!;
                  if (isAddingQuickTeacher) {
                    finalTeacherId = _uuid.v4();
                    final hash =
                        sha256.convert(utf8.encode('password123')).toString();
                    await db.insert(
                      'staff_users',
                      {
                        'id': finalTeacherId,
                        'school_id': schoolId,
                        'full_name': quickTeacherNameCtrl.text.trim(),
                        'email': quickTeacherEmailCtrl.text.trim().toLowerCase(),
                        'password_hash': hash,
                        'role': 'teacher',
                        'is_active': 1,
                        'is_synced': 0,
                        'updated_at': nowIso,
                      },
                      conflictAlgorithm: ConflictAlgorithm.abort,
                    );
                  }

                  final existing = await db.query(
                    'teacher_subject_allocations',
                    where: 'class_id = ? AND subject_id = ?',
                    whereArgs: [selectedClassId, selectedSubjectId],
                  );

                  if (existing.isNotEmpty) {
                    final primaryId = existing.first['id'].toString();
                    await db.update(
                      'teacher_subject_allocations',
                      {
                        'teacher_id': finalTeacherId,
                        'is_synced': 0,
                        'updated_at': nowIso,
                      },
                      where: 'id = ?',
                      whereArgs: [primaryId],
                    );

                    for (int i = 1; i < existing.length; i++) {
                      final dupId = existing[i]['id'].toString();
                      await LocalDatabase.instance
                          .queueDeletion('teacher_subject_allocations', dupId);
                      await db.delete(
                        'teacher_subject_allocations',
                        where: 'id = ?',
                        whereArgs: [dupId],
                      );
                    }
                  } else {
                    await db.insert(
                      'teacher_subject_allocations',
                      {
                        'id': _uuid.v4(),
                        'school_id': schoolId,
                        'teacher_id': finalTeacherId,
                        'class_id': selectedClassId,
                        'subject_id': selectedSubjectId,
                        'is_synced': 0,
                        'updated_at': nowIso,
                      },
                      conflictAlgorithm: ConflictAlgorithm.replace,
                    );
                  }

                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadAll();
                  widget.onDataChanged?.call();

                  if (!ctx.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Subject teacher assigned!'),
                      backgroundColor: _teal,
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );

    quickTeacherNameCtrl.dispose();
    quickTeacherEmailCtrl.dispose();
  }

  /// Create or Edit a Class Stream (e.g. S.1 East, P.4 North)
  Future<void> _showStreamDialog({
    Map<String, dynamic>? existingStream,
    String? preselectedClassId,
  }) async {
    if (!_canManageCurriculum) return;

    if (_classes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please create at least one Class first before adding streams.'),
        ),
      );
      return;
    }

    final isEditing = existingStream != null;
    final formKey = GlobalKey<FormState>();
    String selectedClassId = isEditing
        ? (existingStream['class_id'] ?? _classes.first['id']).toString()
        : ((preselectedClassId != null &&
                _classNames.containsKey(preselectedClassId))
            ? preselectedClassId
            : _classes.first['id'].toString());
    if (!_classNames.containsKey(selectedClassId)) {
      selectedClassId = _classes.first['id'].toString();
    }

    String? selectedTeacherId = isEditing
        ? existingStream['class_teacher_id']?.toString()
        : null;
    if (selectedTeacherId != null &&
        !_teacherNames.containsKey(selectedTeacherId)) {
      selectedTeacherId = null;
    }

    final nameCtrl = TextEditingController(
      text: isEditing ? (existingStream['name'] ?? '').toString() : '',
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => _dialogShell(
          ctx: ctx,
          icon: Icons.account_tree_outlined,
          accent: _teal,
          title: isEditing ? 'Edit Stream' : 'Add New Stream',
          subtitle: 'Subdivide a class (e.g. East, West, North)',
          desktopWidth: 420,
          body: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('str_cls_$selectedClassId'),
                  initialValue: selectedClassId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Parent Class *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: _classes
                      .map((c) => DropdownMenuItem(
                            value: c['id'].toString(),
                            child: Text(
                              (c['name'] ?? '').toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ))
                      .toList(),
                  onChanged: (v) => setDialogState(() => selectedClassId = v!),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Stream Name * (e.g. East, West, A)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    final trimmed = (v ?? '').trim();
                    if (trimmed.isEmpty) return 'Stream name is required';
                    final dup = _streams.any((st) {
                      if (isEditing && st['id'] == existingStream['id']) {
                        return false;
                      }
                      return st['class_id']?.toString() == selectedClassId &&
                          (st['name'] ?? '').toString().trim().toLowerCase() ==
                              trimmed.toLowerCase();
                    });
                    if (dup) {
                      return 'This stream already exists for the selected class';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String?>(
                  key: ValueKey('str_tch_$selectedTeacherId'),
                  initialValue: selectedTeacherId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Class / Stream Teacher (Optional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Unassigned', overflow: TextOverflow.ellipsis),
                    ),
                    ..._teachers.map((t) => DropdownMenuItem(
                          value: t['id'].toString(),
                          child: Text(
                            '${t['full_name']} (${(t['role'] ?? 'teacher').toString().toUpperCase()})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        )),
                  ],
                  onChanged: (v) => setDialogState(() => selectedTeacherId = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final prefs = await SharedPreferences.getInstance();
                final schoolId =
                    prefs.getString('school_id') ?? 'default_school';
                final db = await LocalDatabase.instance.database;

                await db.insert(
                  'streams',
                  {
                    'id': isEditing ? existingStream['id'] : _uuid.v4(),
                    'school_id': isEditing
                        ? (existingStream['school_id'] ?? schoolId)
                        : schoolId,
                    'class_id': selectedClassId,
                    'name': nameCtrl.text.trim(),
                    'class_teacher_id': selectedTeacherId,
                    'is_synced': 0,
                    'updated_at': DateTime.now().toIso8601String(),
                  },
                  conflictAlgorithm: ConflictAlgorithm.replace,
                );

                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadAll();
                widget.onDataChanged?.call();

                if (!ctx.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(isEditing ? 'Stream updated!' : 'Stream saved!'),
                    backgroundColor: _teal,
                  ),
                );
              },
              child: Text(isEditing ? 'Update Stream' : 'Save Stream'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
  }

  Future<void> _deleteStream(Map<String, dynamic> st) async {
    if (!_canManageCurriculum) return;

    final streamId = st['id'].toString();
    final className = _classNames[st['class_id']] ?? 'Class';
    final streamName = (st['name'] ?? '').toString();
    final assignedLearners = _studentCountByStream[streamId] ?? 0;

    final msg = assignedLearners > 0
        ? 'Delete "$className $streamName"? Warning: $assignedLearners active learner(s) assigned to this stream will have their stream cleared.'
        : 'Delete stream "$className $streamName"?';

    final ok = await _confirmDeleteDialog(title: 'Delete Stream?', message: msg);
    if (!ok) return;

    final db = await LocalDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    await db.update(
      'students',
      {
        'current_stream_id': null,
        'is_synced': 0,
        'updated_at': nowIso,
      },
      where: 'current_stream_id = ?',
      whereArgs: [streamId],
    );
    await LocalDatabase.instance.queueDeletion('streams', streamId);
    await db.delete('streams', where: 'id = ?', whereArgs: [streamId]);

    await _loadAll();
    widget.onDataChanged?.call();
  }

  /// Create or Edit a Custom Grading Scale Band
  Future<void> _showGradingScaleDialog({
    Map<String, dynamic>? existingScale,
    String? preselectedLevel,
  }) async {
    if (!_canManageCurriculum) return;

    final isEditing = existingScale != null;
    final formKey = GlobalKey<FormState>();
    String selectedLevel = isEditing
        ? (existingScale['level'] ?? 'o_level').toString()
        : (preselectedLevel ?? 'o_level');

    final labelCtrl = TextEditingController(
      text: isEditing ? (existingScale['grade_label'] ?? '').toString() : '',
    );
    final minCtrl = TextEditingController(
      text: isEditing ? _formatScoreBound(existingScale['min_score']) : '',
    );
    final maxCtrl = TextEditingController(
      text: isEditing ? _formatScoreBound(existingScale['max_score']) : '',
    );
    final pointsCtrl = TextEditingController(
      text: isEditing ? (existingScale['points'] ?? 0).toString() : '0',
    );
    final remarkCtrl = TextEditingController(
      text: isEditing ? (existingScale['remark'] ?? '').toString() : '',
    );

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isPhone = MediaQuery.sizeOf(context).width < 650;
          return _dialogShell(
            ctx: ctx,
            icon: Icons.grading_rounded,
            accent: _navy,
            title: isEditing ? 'Edit Grading Band' : 'Add Grading Band',
            subtitle: 'Used automatically in Marks & Report Cards',
            desktopWidth: 440,
            body: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey('gs_lvl_$selectedLevel'),
                    initialValue: selectedLevel,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Education Level *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'nursery', child: Text('Nursery / ECD')),
                      DropdownMenuItem(value: 'primary', child: Text('Primary (P.1 - P.7)')),
                      DropdownMenuItem(value: 'o_level', child: Text('O-Level (S.1 - S.4)')),
                      DropdownMenuItem(value: 'a_level', child: Text('A-Level (S.5 - S.6)')),
                    ],
                    onChanged: (v) => setDialogState(() => selectedLevel = v!),
                  ),
                  const SizedBox(height: 12),
                  _responsivePair(
                    isPhone,
                    TextFormField(
                      controller: labelCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Grade Label * (e.g. A, D1)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    TextFormField(
                      controller: pointsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Points',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) => int.tryParse((v ?? '').trim()) == null ? 'Integer' : null,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _responsivePair(
                    isPhone,
                    TextFormField(
                      controller: minCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Min Score * (0-100)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) {
                        final n = double.tryParse((v ?? '').trim());
                        if (n == null || n < 0 || n > 100) return '0 - 100';
                        return null;
                      },
                    ),
                    TextFormField(
                      controller: maxCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Max Score * (0-100)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) {
                        final n = double.tryParse((v ?? '').trim());
                        final minV = double.tryParse(minCtrl.text.trim()) ?? 0;
                        if (n == null || n < 0 || n > 100) return '0 - 100';
                        if (n < minV) return '>= Min Score';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: remarkCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Remark / Descriptor (e.g. Exceptional)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final prefs = await SharedPreferences.getInstance();
                  final schoolId =
                      prefs.getString('school_id') ?? 'default_school';
                  final db = await LocalDatabase.instance.database;

                  await db.insert(
                    'grading_scales',
                    {
                      'id': isEditing ? existingScale['id'] : _uuid.v4(),
                      'school_id': isEditing
                          ? (existingScale['school_id'] ?? schoolId)
                          : schoolId,
                      'level': selectedLevel,
                      'grade_label': labelCtrl.text.trim().toUpperCase(),
                      'min_score': double.parse(minCtrl.text.trim()),
                      'max_score': double.parse(maxCtrl.text.trim()),
                      'points': int.parse(pointsCtrl.text.trim()),
                      'remark': remarkCtrl.text.trim().isEmpty
                          ? null
                          : remarkCtrl.text.trim(),
                      'is_synced': 0,
                      'updated_at': DateTime.now().toIso8601String(),
                    },
                    conflictAlgorithm: ConflictAlgorithm.replace,
                  );

                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadAll();
                  widget.onDataChanged?.call();
                },
                child: Text(isEditing ? 'Update Band' : 'Save Band'),
              ),
            ],
          );
        },
      ),
    );

    labelCtrl.dispose();
    minCtrl.dispose();
    maxCtrl.dispose();
    pointsCtrl.dispose();
    remarkCtrl.dispose();
  }

  Future<void> _deleteGradingScale(Map<String, dynamic> gs) async {
    if (!_canManageCurriculum) return;

    final id = gs['id'].toString();
    final ok = await _confirmDeleteDialog(
      title: 'Delete Grading Band?',
      message:
          'Delete grade "${gs['grade_label']}" (${_formatScoreBound(gs['min_score'])}-${_formatScoreBound(gs['max_score'])}) for ${_formatLevelLabel(gs['level']?.toString())}?',
    );
    if (!ok) return;

    final db = await LocalDatabase.instance.database;
    await LocalDatabase.instance.queueDeletion('grading_scales', id);
    await db.delete('grading_scales', where: 'id = ?', whereArgs: [id]);

    await _loadAll();
    widget.onDataChanged?.call();
  }

  Future<void> _loadGradingPreset(String presetKey) async {
    if (!_canManageCurriculum) return;

    late final String targetLevel;
    late final String presetTitle;
    late final List<Map<String, dynamic>> bands;

    switch (presetKey) {
      case 'uneb_d1_f9':
        targetLevel =
            (_filterScaleLevel == 'primary' || _filterScaleLevel == 'o_level')
                ? _filterScaleLevel!
                : 'primary';
        presetTitle = 'UNEB D1–F9 (${_formatLevelLabel(targetLevel)})';
        bands = const [
          {'grade_label': 'D1', 'min_score': 80.0, 'max_score': 100.0, 'points': 1, 'remark': 'Distinction 1'},
          {'grade_label': 'D2', 'min_score': 70.0, 'max_score': 79.0, 'points': 2, 'remark': 'Distinction 2'},
          {'grade_label': 'C3', 'min_score': 65.0, 'max_score': 69.0, 'points': 3, 'remark': 'Credit 3'},
          {'grade_label': 'C4', 'min_score': 60.0, 'max_score': 64.0, 'points': 4, 'remark': 'Credit 4'},
          {'grade_label': 'C5', 'min_score': 55.0, 'max_score': 59.0, 'points': 5, 'remark': 'Credit 5'},
          {'grade_label': 'C6', 'min_score': 50.0, 'max_score': 54.0, 'points': 6, 'remark': 'Credit 6'},
          {'grade_label': 'P7', 'min_score': 45.0, 'max_score': 49.0, 'points': 7, 'remark': 'Pass 7'},
          {'grade_label': 'P8', 'min_score': 35.0, 'max_score': 44.0, 'points': 8, 'remark': 'Pass 8'},
          {'grade_label': 'F9', 'min_score': 0.0, 'max_score': 34.0, 'points': 9, 'remark': 'Failure'},
        ];
        break;
      case 'uace_a_f':
        targetLevel = 'a_level';
        presetTitle = 'UACE A-Level (A–F)';
        bands = const [
          {'grade_label': 'A', 'min_score': 80.0, 'max_score': 100.0, 'points': 6, 'remark': 'Principal Pass A'},
          {'grade_label': 'B', 'min_score': 70.0, 'max_score': 79.0, 'points': 5, 'remark': 'Principal Pass B'},
          {'grade_label': 'C', 'min_score': 60.0, 'max_score': 69.0, 'points': 4, 'remark': 'Principal Pass C'},
          {'grade_label': 'D', 'min_score': 50.0, 'max_score': 59.0, 'points': 3, 'remark': 'Principal Pass D'},
          {'grade_label': 'E', 'min_score': 40.0, 'max_score': 49.0, 'points': 2, 'remark': 'Principal Pass E'},
          {'grade_label': 'O', 'min_score': 30.0, 'max_score': 39.0, 'points': 1, 'remark': 'Subsidiary Pass'},
          {'grade_label': 'F', 'min_score': 0.0, 'max_score': 29.0, 'points': 0, 'remark': 'Fail'},
        ];
        break;
      case 'ncdc_cbc':
      default:
        targetLevel = 'o_level';
        presetTitle = 'NCDC CBC O-Level (A–E)';
        bands = const [
          {'grade_label': 'A', 'min_score': 80.0, 'max_score': 100.0, 'points': 5, 'remark': 'Exceptional'},
          {'grade_label': 'B', 'min_score': 65.0, 'max_score': 79.0, 'points': 4, 'remark': 'Outstanding'},
          {'grade_label': 'C', 'min_score': 50.0, 'max_score': 64.0, 'points': 3, 'remark': 'Satisfactory'},
          {'grade_label': 'D', 'min_score': 35.0, 'max_score': 49.0, 'points': 2, 'remark': 'Basic'},
          {'grade_label': 'E', 'min_score': 0.0, 'max_score': 34.0, 'points': 1, 'remark': 'Elementary'},
        ];
        break;
    }

    final existingForLevel =
        _gradingScales.where((g) => g['level'] == targetLevel).toList();
    if (existingForLevel.isNotEmpty) {
      final confirmed = await _confirmDeleteDialog(
        title: 'Replace Existing Grading Bands?',
        message:
            'Replace the ${existingForLevel.length} existing grading band(s) for ${_formatLevelLabel(targetLevel)} with the $presetTitle preset?',
      );
      if (!confirmed) return;
    }

    final prefs = await SharedPreferences.getInstance();
    final schoolId = prefs.getString('school_id') ?? 'default_school';
    final db = await LocalDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();

    for (final old in existingForLevel) {
      final oldId = old['id'].toString();
      await LocalDatabase.instance.queueDeletion('grading_scales', oldId);
      await db.delete('grading_scales', where: 'id = ?', whereArgs: [oldId]);
    }

    for (final b in bands) {
      await db.insert(
        'grading_scales',
        {
          'id': _uuid.v4(),
          'school_id': schoolId,
          'level': targetLevel,
          'grade_label': b['grade_label'],
          'min_score': b['min_score'],
          'max_score': b['max_score'],
          'points': b['points'],
          'remark': b['remark'],
          'is_synced': 0,
          'updated_at': nowIso,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await _loadAll();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Loaded $presetTitle (${bands.length} bands)!'),
        backgroundColor: _teal,
      ),
    );
  }

  /// One-click preset for standard Uganda NCDC Lower Secondary (O-Level) Subjects
  Future<void> _seedNcdcOLevelSubjects() async {
    if (!_canManageCurriculum) return;

    const presetSubjects = [
      {'name': 'English Language', 'code': 'ENG'},
      {'name': 'Mathematics', 'code': 'MTC'},
      {'name': 'Physics', 'code': 'PHY'},
      {'name': 'Chemistry', 'code': 'CHE'},
      {'name': 'Biology', 'code': 'BIO'},
      {'name': 'History & Political Education', 'code': 'HIS'},
      {'name': 'Geography', 'code': 'GEO'},
      {'name': 'Christian Religious Education', 'code': 'CRE'},
      {'name': 'Entrepreneurship Education', 'code': 'ENT'},
      {'name': 'Information & Comm. Technology', 'code': 'ICT'},
      {'name': 'Agriculture', 'code': 'AGR'},
      {'name': 'Literature in English', 'code': 'LIT'},
      {'name': 'Kiswahili', 'code': 'KIS'},
      {'name': 'Fine Art & Design', 'code': 'ART'},
      {'name': 'Physical Education', 'code': 'PE'},
    ];

    final prefs = await SharedPreferences.getInstance();
    final schoolId = prefs.getString('school_id') ?? 'default_school';
    final db = await LocalDatabase.instance.database;

    final existingNames = _subjects
        .map((s) => (s['name'] ?? '').toString().trim().toLowerCase())
        .toSet();

    int addedCount = 0;
    for (final item in presetSubjects) {
      if (existingNames.contains(item['name']!.toLowerCase())) continue;
      await db.insert(
        'subjects',
        {
          'id': _uuid.v4(),
          'school_id': schoolId,
          'name': item['name'],
          'code': item['code'],
          'level': 'o_level',
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      addedCount++;
    }

    await _loadAll();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          addedCount > 0
              ? 'Added $addedCount NCDC O-Level subjects!'
              : 'All standard NCDC O-Level subjects are already added.',
        ),
        backgroundColor: _teal,
      ),
    );
  }

  Future<void> _showClassDialog({Map<String, dynamic>? existingClass}) async {
    if (!_canManageCurriculum) return;

    final isEditing = existingClass != null;
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(
      text: isEditing ? (existingClass['name'] ?? '').toString() : '',
    );
    final orderCtrl = TextEditingController(
      text: isEditing
          ? (existingClass['sort_order'] ?? 1).toString()
          : '${_classes.length + 1}',
    );
    String selectedLevel = isEditing
        ? (existingClass['level'] ?? 'o_level').toString()
        : 'o_level';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => _dialogShell(
          ctx: ctx,
          icon: Icons.class_rounded,
          accent: _navy,
          title: isEditing ? 'Edit Class' : 'Add New Class',
          subtitle: 'Set promotion order for batch promotions',
          desktopWidth: 410,
          body: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Class Name * (e.g. S.1, S.2, P.7)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    final trimmed = (v ?? '').trim();
                    if (trimmed.isEmpty) return 'Class name is required';
                    final dup = _classes.any((c) {
                      if (isEditing && c['id'] == existingClass['id']) {
                        return false;
                      }
                      return (c['name'] ?? '')
                              .toString()
                              .trim()
                              .toLowerCase() ==
                          trimmed.toLowerCase();
                    });
                    if (dup) return 'A class with this name already exists';
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey('cls_lvl_$selectedLevel'),
                  initialValue: selectedLevel,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Education Level *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'nursery', child: Text('Nursery / ECD')),
                    DropdownMenuItem(value: 'primary', child: Text('Primary (P.1 - P.7)')),
                    DropdownMenuItem(value: 'o_level', child: Text('O-Level (S.1 - S.4)')),
                    DropdownMenuItem(value: 'a_level', child: Text('A-Level (S.5 - S.6)')),
                  ],
                  onChanged: (v) => setDialogState(() => selectedLevel = v!),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: orderCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Promotion Order (1 = Lowest)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final prefs = await SharedPreferences.getInstance();
                final schoolId =
                    prefs.getString('school_id') ?? 'default_school';
                final db = await LocalDatabase.instance.database;

                await db.insert(
                  'classes',
                  {
                    'id': isEditing ? existingClass['id'] : _uuid.v4(),
                    'school_id': isEditing
                        ? (existingClass['school_id'] ?? schoolId)
                        : schoolId,
                    'name': nameCtrl.text.trim(),
                    'level': selectedLevel,
                    'sort_order': int.tryParse(orderCtrl.text.trim()) ??
                        (_classes.length + 1),
                  },
                  conflictAlgorithm: ConflictAlgorithm.replace,
                );

                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadAll();
                widget.onDataChanged?.call();
              },
              child: Text(isEditing ? 'Update Class' : 'Save Class'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    orderCtrl.dispose();
  }

  Future<void> _showSubjectDialog({Map<String, dynamic>? existingSubject}) async {
    if (!_canManageCurriculum) return;

    final isEditing = existingSubject != null;
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(
      text: isEditing ? (existingSubject['name'] ?? '').toString() : '',
    );
    final codeCtrl = TextEditingController(
      text: isEditing ? (existingSubject['code'] ?? '').toString() : '',
    );
    String selectedLevel = isEditing
        ? (existingSubject['level'] ?? 'o_level').toString()
        : 'o_level';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => _dialogShell(
          ctx: ctx,
          icon: Icons.menu_book_rounded,
          accent: _teal,
          title: isEditing ? 'Edit Subject' : 'Add New Subject',
          subtitle: 'Used across Marks Entry & Report Cards',
          desktopWidth: 410,
          body: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Subject Name * (e.g. English Language)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Subject name is required'
                      : null,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: codeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Subject Code * (e.g. ENG, PHY, MTC)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Subject code is required'
                      : null,
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  key: ValueKey('sub_lvl_$selectedLevel'),
                  initialValue: selectedLevel,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Education Level *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'nursery', child: Text('Nursery / ECD')),
                    DropdownMenuItem(value: 'primary', child: Text('Primary')),
                    DropdownMenuItem(value: 'o_level', child: Text('O-Level')),
                    DropdownMenuItem(value: 'a_level', child: Text('A-Level')),
                  ],
                  onChanged: (v) => setDialogState(() => selectedLevel = v!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final prefs = await SharedPreferences.getInstance();
                final schoolId =
                    prefs.getString('school_id') ?? 'default_school';
                final db = await LocalDatabase.instance.database;

                await db.insert(
                  'subjects',
                  {
                    'id': isEditing ? existingSubject['id'] : _uuid.v4(),
                    'school_id': isEditing
                        ? (existingSubject['school_id'] ?? schoolId)
                        : schoolId,
                    'name': nameCtrl.text.trim(),
                    'code': codeCtrl.text.trim().toUpperCase(),
                    'level': selectedLevel,
                  },
                  conflictAlgorithm: ConflictAlgorithm.replace,
                );

                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadAll();
                widget.onDataChanged?.call();
              },
              child: Text(isEditing ? 'Update Subject' : 'Save Subject'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    codeCtrl.dispose();
  }

  Future<void> _showExamSetDialog({Map<String, dynamic>? existingExam}) async {
    if (!_canManageCurriculum) return;

    final isEditing = existingExam != null;
    if (!isEditing && _currentTermId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please create or activate a Term in System Settings first.',
          ),
        ),
      );
      return;
    }

    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController(
      text: isEditing ? (existingExam['name'] ?? '').toString() : '',
    );
    final weightCtrl = TextEditingController(
      text: isEditing
          ? (existingExam['weight_percentage'] ?? '100').toString()
          : '100',
    );

    await showDialog(
      context: context,
      builder: (ctx) => _dialogShell(
        ctx: ctx,
        icon: Icons.assignment_turned_in_rounded,
        accent: _purple,
        title: isEditing ? 'Edit Exam Set' : 'Add Exam Set',
        subtitle: 'Active term: $_activeTermName',
        desktopWidth: 410,
        body: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Exam Set Name * (e.g. End of Term 1)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Exam name is required'
                    : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: weightCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Weight Percentage * (1 - 100)',
                  suffixText: '%',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                validator: (v) {
                  final numVal = double.tryParse(v ?? '');
                  if (numVal == null || numVal <= 0 || numVal > 100) {
                    return 'Enter a valid percentage (1 - 100)';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              final prefs = await SharedPreferences.getInstance();
              final schoolId =
                  prefs.getString('school_id') ?? 'default_school';
              final db = await LocalDatabase.instance.database;

              await db.insert(
                'exam_sets',
                {
                  'id': isEditing ? existingExam['id'] : _uuid.v4(),
                  'school_id': isEditing
                      ? (existingExam['school_id'] ?? schoolId)
                      : schoolId,
                  'term_id': isEditing
                      ? (existingExam['term_id'] ?? _currentTermId!)
                      : _currentTermId!,
                  'name': nameCtrl.text.trim(),
                  'weight_percentage': double.parse(weightCtrl.text.trim()),
                },
                conflictAlgorithm: ConflictAlgorithm.replace,
              );

              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await _loadAll();
            },
            child: Text(isEditing ? 'Update Exam Set' : 'Save Exam Set'),
          ),
        ],
      ),
    );

    nameCtrl.dispose();
    weightCtrl.dispose();
  }

  Future<void> _deleteClass(Map<String, dynamic> c) async {
    if (!_canManageCurriculum) return;

    final classId = c['id'].toString();
    final enrolled = _studentCountByClass[classId] ?? 0;
    if (enrolled > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Cannot delete ${c['name']} while $enrolled active learners are assigned to it.',
          ),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }

    final ok = await _confirmDeleteDialog(
      title: 'Delete Class?',
      message:
          'Delete "${c['name']}" and remove any streams or subject teacher allocations for this class?',
    );
    if (!ok) return;

    final db = await LocalDatabase.instance.database;
    final classAllocs = await db.query(
      'teacher_subject_allocations',
      columns: ['id'],
      where: 'class_id = ?',
      whereArgs: [classId],
    );
    for (final a in classAllocs) {
      await LocalDatabase.instance
          .queueDeletion('teacher_subject_allocations', a['id'].toString());
    }

    final classStreams = await db.query(
      'streams',
      columns: ['id'],
      where: 'class_id = ?',
      whereArgs: [classId],
    );
    for (final st in classStreams) {
      await LocalDatabase.instance
          .queueDeletion('streams', st['id'].toString());
    }

    await LocalDatabase.instance.queueDeletion('classes', classId);

    await db.delete(
      'teacher_subject_allocations',
      where: 'class_id = ?',
      whereArgs: [classId],
    );
    await db.delete('streams', where: 'class_id = ?', whereArgs: [classId]);
    await db.delete('classes', where: 'id = ?', whereArgs: [classId]);

    await _loadAll();
    widget.onDataChanged?.call();
  }

  Future<void> _deleteSubject(Map<String, dynamic> s) async {
    if (!_canManageCurriculum) return;

    final subjectId = s['id'].toString();
    final db = await LocalDatabase.instance.database;
    final marksCountRows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM marks WHERE subject_id = ?',
      [subjectId],
    );
    final marksCount = (marksCountRows.first['cnt'] as int?) ?? 0;

    final msg = marksCount > 0
        ? 'Delete "${s['name']}"? Warning: $marksCount mark record(s) reference this subject.'
        : 'Delete "${s['name']}" and remove its teacher allocations?';
    final ok = await _confirmDeleteDialog(title: 'Delete Subject?', message: msg);
    if (!ok) return;

    final subjectAllocs = await db.query(
      'teacher_subject_allocations',
      columns: ['id'],
      where: 'subject_id = ?',
      whereArgs: [subjectId],
    );
    for (final a in subjectAllocs) {
      await LocalDatabase.instance
          .queueDeletion('teacher_subject_allocations', a['id'].toString());
    }
    await LocalDatabase.instance.queueDeletion('subjects', subjectId);

    await db.delete(
      'teacher_subject_allocations',
      where: 'subject_id = ?',
      whereArgs: [subjectId],
    );
    await db.delete('subjects', where: 'id = ?', whereArgs: [subjectId]);

    await _loadAll();
    widget.onDataChanged?.call();
  }

  Future<void> _deleteExamSet(Map<String, dynamic> e) async {
    if (!_canManageCurriculum) return;

    final examSetId = e['id'].toString();
    final db = await LocalDatabase.instance.database;
    final marksCountRows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM marks WHERE exam_set_id = ?',
      [examSetId],
    );
    final marksCount = (marksCountRows.first['cnt'] as int?) ?? 0;

    final msg = marksCount > 0
        ? 'Delete "${e['name']}"? Warning: $marksCount mark record(s) currently use this exam set.'
        : 'Delete exam set "${e['name']}"?';
    final ok = await _confirmDeleteDialog(title: 'Delete Exam Set?', message: msg);
    if (!ok) return;

    await LocalDatabase.instance.queueDeletion('exam_sets', examSetId);
    await db.delete('exam_sets', where: 'id = ?', whereArgs: [examSetId]);

    await _loadAll();
    widget.onDataChanged?.call();
  }

  Future<void> _deleteAllocation(Map<String, dynamic> a) async {
    if (!_canManageCurriculum) return;

    final allocId = a['id'].toString();
    final className = _classNames[a['class_id']] ?? 'Class';
    final subjectName = _subjectNames[a['subject_id']] ?? 'Subject';
    final ok = await _confirmDeleteDialog(
      title: 'Remove Subject Teacher?',
      message: 'Remove teacher assignment for $subjectName in $className?',
    );
    if (!ok) return;

    final db = await LocalDatabase.instance.database;
    await LocalDatabase.instance
        .queueDeletion('teacher_subject_allocations', allocId);
    await db.delete(
      'teacher_subject_allocations',
      where: 'id = ?',
      whereArgs: [allocId],
    );

    await _loadAll();
    widget.onDataChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = MediaQuery.sizeOf(context).width < 650;

    return Padding(
      padding: EdgeInsets.fromLTRB(isPhone ? 12 : 22, isPhone ? 10 : 18, isPhone ? 12 : 22, isPhone ? 8 : 18),
      child: Column(
        children: [
          if (isPhone) ...[
            _buildMobileSummaryStrip(),
            const SizedBox(height: 10),
          ],
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: _navy,
              unselectedLabelColor: _muted,
              indicatorColor: _teal,
              indicatorWeight: 3,
              dividerColor: Colors.transparent,
              labelPadding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 16),
              labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: isPhone ? 12 : 13.5),
              unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: isPhone ? 12 : 13.5),
              tabs: isPhone
                  ? [
                      Tab(icon: const Icon(Icons.class_rounded, size: 17), text: 'Classes (${_classes.length})', iconMargin: const EdgeInsets.only(bottom: 2)),
                      Tab(icon: const Icon(Icons.account_tree_outlined, size: 17), text: 'Streams (${_streams.length})', iconMargin: const EdgeInsets.only(bottom: 2)),
                      Tab(icon: const Icon(Icons.menu_book_rounded, size: 17), text: 'Subjects (${_subjects.length})', iconMargin: const EdgeInsets.only(bottom: 2)),
                      Tab(icon: const Icon(Icons.person_pin_rounded, size: 17), text: 'Teachers (${_allocations.length})', iconMargin: const EdgeInsets.only(bottom: 2)),
                      Tab(icon: const Icon(Icons.assignment_turned_in_rounded, size: 17), text: 'Exams (${_examSets.length})', iconMargin: const EdgeInsets.only(bottom: 2)),
                      Tab(icon: const Icon(Icons.grading_rounded, size: 17), text: 'Grades (${_gradingScales.length})', iconMargin: const EdgeInsets.only(bottom: 2)),
                    ]
                  : [
                      Tab(icon: const Icon(Icons.class_rounded, size: 18), text: 'Classes (${_classes.length})'),
                      Tab(icon: const Icon(Icons.account_tree_outlined, size: 18), text: 'Streams (${_streams.length})'),
                      Tab(icon: const Icon(Icons.menu_book_rounded, size: 18), text: 'Subjects (${_subjects.length})'),
                      Tab(icon: const Icon(Icons.person_pin_rounded, size: 18), text: 'Subject Teachers (${_allocations.length})'),
                      Tab(icon: const Icon(Icons.assignment_turned_in_rounded, size: 18), text: 'Exam Sets (${_examSets.length})'),
                      Tab(icon: const Icon(Icons.grading_rounded, size: 18), text: 'Grading Scales (${_gradingScales.length})'),
                    ],
            ),
          ),
          SizedBox(height: isPhone ? 10 : 14),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildClassesCard(isPhone),
                _buildStreamsCard(isPhone),
                _buildSubjectsCard(isPhone),
                _buildTeacherAllocationsCard(isPhone),
                _buildExamSetsCard(isPhone),
                _buildGradingScalesCard(isPhone),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileSummaryStrip() {
    Widget cell(String label, int count, int tabIndex) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _tabController.animateTo(tabIndex),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Text(
                  '$count',
                  style: const TextStyle(color: Color(0xFF5EEAD4), fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: _navy,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          cell('Classes', _classes.length, 0),
          Container(width: 1, height: 24, color: Colors.white.withValues(alpha: 0.14)),
          cell('Streams', _streams.length, 1),
          Container(width: 1, height: 24, color: Colors.white.withValues(alpha: 0.14)),
          cell('Subjects', _subjects.length, 2),
          Container(width: 1, height: 24, color: Colors.white.withValues(alpha: 0.14)),
          cell('Assigned', _allocations.length, 3),
        ],
      ),
    );
  }

  Widget _buildClassesCard(bool isPhone) {
    return _sectionCard(
      isPhone: isPhone,
      title: 'Classes (${_classes.length})',
      subtitle: 'Ordered by promotion sequence',
      actions: [
        if (_canManageCurriculum)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              visualDensity: isPhone ? VisualDensity.compact : VisualDensity.standard,
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 14, vertical: isPhone ? 8 : 10),
            ),
            onPressed: () => _showClassDialog(),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add Class', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
          ),
      ],
      child: _classes.isEmpty
          ? _emptyState(
              Icons.class_outlined,
              'No classes yet',
              'Add classes like S.1, S.2 or P.1 to begin setting up your school.',
            )
          : Scrollbar(
              controller: _classesScrollCtrl,
              thumbVisibility: !isPhone,
              child: ListView.separated(
                controller: _classesScrollCtrl,
                padding: EdgeInsets.only(right: isPhone ? 0 : 8, bottom: 12),
                itemCount: _classes.length,
                separatorBuilder: (_, _) => SizedBox(height: isPhone ? 8 : 0, child: isPhone ? null : const Divider(height: 1)),
                itemBuilder: (_, i) {
                  final c = _classes[i];
                  final cid = c['id'].toString();
                  final count = _studentCountByClass[cid] ?? 0;
                  final stCount = _streamCountByClass[cid] ?? 0;

                  if (isPhone) {
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 19,
                            backgroundColor: _navy,
                            foregroundColor: Colors.white,
                            child: Text(
                              '${c['sort_order'] ?? (i + 1)}',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (c['name'] ?? '').toString(),
                                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: _navy),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: [
                                    _tag(_shortLevelLabel(c['level']?.toString()), _navy, Colors.white),
                                    _tag('$stCount Stream${stCount == 1 ? '' : 's'}', _teal, _teal.withValues(alpha: 0.08)),
                                    _tag('$count Learner${count == 1 ? '' : 's'}', _muted, Colors.white),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_canManageCurriculum) ...[
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Edit Class',
                              icon: const Icon(Icons.edit_outlined, size: 19, color: _teal),
                              onPressed: () => _showClassDialog(existingClass: c),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Delete Class',
                              icon: Icon(Icons.delete_outline, size: 19, color: Colors.red.shade600),
                              onPressed: () => _deleteClass(c),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    leading: CircleAvatar(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      child: Text(
                        '${c['sort_order'] ?? (i + 1)}',
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    title: Text((c['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      '${_formatLevelLabel(c['level']?.toString())} • $stCount Stream(s) • $count Active Learners',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: _canManageCurriculum
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edit Class',
                                icon: const Icon(Icons.edit_outlined, size: 18, color: _teal),
                                onPressed: () => _showClassDialog(existingClass: c),
                              ),
                              IconButton(
                                tooltip: 'Delete Class',
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                onPressed: () => _deleteClass(c),
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
    );
  }

  /// TAB 2: Class Streams & Stream Class Teachers
  Widget _buildStreamsCard(bool isPhone) {
    final safeFilterClassId = (_filterStreamClassId != null &&
            _classNames.containsKey(_filterStreamClassId))
        ? _filterStreamClassId
        : null;

    final filteredStreams = _streams.where((st) {
      if (safeFilterClassId != null &&
          st['class_id']?.toString() != safeFilterClassId) {
        return false;
      }
      return true;
    }).toList();

    return _sectionCard(
      isPhone: isPhone,
      title: 'Class Streams (${filteredStreams.length})',
      subtitle: 'Subdivide classes and assign class teachers',
      actions: [
        if (_canManageCurriculum)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              visualDensity: isPhone ? VisualDensity.compact : VisualDensity.standard,
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 14, vertical: isPhone ? 8 : 10),
            ),
            onPressed: () => _showStreamDialog(preselectedClassId: safeFilterClassId),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add Stream', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
          ),
      ],
      topExtra: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          width: isPhone ? double.infinity : 260,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('flt_str_cls_$safeFilterClassId'),
            initialValue: safeFilterClassId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Filter by Class',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('All Classes', overflow: TextOverflow.ellipsis)),
              ..._classes.map((c) => DropdownMenuItem(
                    value: c['id'].toString(),
                    child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                  )),
            ],
            onChanged: (v) => setState(() => _filterStreamClassId = v),
          ),
        ),
      ),
      child: filteredStreams.isEmpty
          ? _emptyState(
              Icons.account_tree_outlined,
              'No streams configured',
              'Add streams like East, West or North to organize large classes.',
            )
          : Scrollbar(
              controller: _streamsScrollCtrl,
              thumbVisibility: !isPhone,
              child: ListView.separated(
                controller: _streamsScrollCtrl,
                padding: EdgeInsets.only(right: isPhone ? 0 : 8, bottom: 12),
                itemCount: filteredStreams.length,
                separatorBuilder: (_, _) => SizedBox(height: isPhone ? 8 : 0, child: isPhone ? null : const Divider(height: 1)),
                itemBuilder: (_, i) {
                  final st = filteredStreams[i];
                  final stId = st['id'].toString();
                  final className = _classNames[st['class_id']] ?? 'Unknown Class';
                  final streamName = (st['name'] ?? '').toString();
                  final teacherId = st['class_teacher_id']?.toString();
                  final hasTeacher = teacherId != null && teacherId.isNotEmpty;
                  final teacherName = hasTeacher
                      ? (_teacherNames[teacherId] ?? 'Assigned Staff')
                      : 'No Class Teacher';
                  final learnerCount = _studentCountByStream[stId] ?? 0;

                  if (isPhone) {
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: _teal.withValues(alpha: 0.14),
                            foregroundColor: _navy,
                            child: const Icon(Icons.account_tree_outlined, size: 17),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$className — $streamName',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _navy),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  teacherName,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: hasTeacher ? _navy : _muted),
                                ),
                                const SizedBox(height: 4),
                                _tag('$learnerCount Learner${learnerCount == 1 ? '' : 's'}', _muted, Colors.white),
                              ],
                            ),
                          ),
                          if (_canManageCurriculum) ...[
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Edit Stream',
                              icon: const Icon(Icons.edit_outlined, size: 19, color: _teal),
                              onPressed: () => _showStreamDialog(existingStream: st),
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Delete Stream',
                              icon: Icon(Icons.delete_outline, size: 19, color: Colors.red.shade600),
                              onPressed: () => _deleteStream(st),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    leading: CircleAvatar(
                      backgroundColor: _teal.withValues(alpha: 0.14),
                      foregroundColor: _navy,
                      child: const Icon(Icons.account_tree_outlined, size: 18),
                    ),
                    title: Text('$className — $streamName', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      'Class Teacher: $teacherName • $learnerCount Active Learners',
                      style: TextStyle(fontSize: 12, color: hasTeacher ? _navy : _muted),
                    ),
                    trailing: _canManageCurriculum
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edit Stream',
                                icon: const Icon(Icons.edit_outlined, size: 18, color: _teal),
                                onPressed: () => _showStreamDialog(existingStream: st),
                              ),
                              IconButton(
                                tooltip: 'Delete Stream',
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                onPressed: () => _deleteStream(st),
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
    );
  }

  Widget _buildSubjectsCard(bool isPhone) {
    final q = _subjectSearchCtrl.text.trim().toLowerCase();
    final filteredSubjects = _subjects.where((s) {
      final name = (s['name'] ?? '').toString().toLowerCase();
      final code = (s['code'] ?? '').toString().toLowerCase();
      return q.isEmpty || name.contains(q) || code.contains(q);
    }).toList();

    return _sectionCard(
      isPhone: isPhone,
      title: 'Subjects (${_subjects.length})',
      subtitle: 'Assign teachers directly per class',
      actions: [
        if (_canManageCurriculum) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: _navy,
              visualDensity: isPhone ? VisualDensity.compact : VisualDensity.standard,
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 10 : 12, vertical: isPhone ? 8 : 10),
            ),
            onPressed: _seedNcdcOLevelSubjects,
            icon: const Icon(Icons.auto_awesome, size: 15),
            label: Text(isPhone ? 'NCDC Preset' : 'Load NCDC Preset', style: const TextStyle(fontSize: 12)),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              visualDensity: isPhone ? VisualDensity.compact : VisualDensity.standard,
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 11 : 14, vertical: isPhone ? 8 : 10),
            ),
            onPressed: () => _showSubjectDialog(),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add Subject', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ],
      topExtra: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: _subjectSearchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Filter subjects by name or code...',
            prefixIcon: const Icon(Icons.search, size: 18),
            suffixIcon: _subjectSearchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 17),
                    onPressed: () {
                      _subjectSearchCtrl.clear();
                      setState(() {});
                    },
                  )
                : null,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ),
      child: filteredSubjects.isEmpty
          ? _emptyState(
              Icons.menu_book_outlined,
              'No subjects found',
              'Tap "Load NCDC Preset" or "Add Subject" to populate your curriculum.',
            )
          : Scrollbar(
              controller: _subjectsScrollCtrl,
              thumbVisibility: !isPhone,
              child: ListView.separated(
                controller: _subjectsScrollCtrl,
                padding: EdgeInsets.only(right: isPhone ? 0 : 8, bottom: 12),
                itemCount: filteredSubjects.length,
                separatorBuilder: (_, _) => SizedBox(height: isPhone ? 8 : 0, child: isPhone ? null : const Divider(height: 1)),
                itemBuilder: (_, i) {
                  final s = filteredSubjects[i];
                  final sid = s['id'].toString();
                  final subjectAllocs =
                      _allocations.where((a) => a['subject_id'] == sid).toList();
                  final assignedSummary = subjectAllocs.isEmpty
                      ? 'No teacher assigned yet'
                      : subjectAllocs
                          .map((a) =>
                              '${_classNames[a['class_id']] ?? '?'}: ${_teacherNames[a['teacher_id']] ?? 'Staff'}')
                          .join(' • ');

                  if (isPhone) {
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                decoration: BoxDecoration(
                                  color: _teal.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  (s['code'] ?? 'SUB').toString(),
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _navy),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      (s['name'] ?? '').toString(),
                                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _navy),
                                    ),
                                    const SizedBox(height: 2),
                                    _tag(_shortLevelLabel(s['level']?.toString()), _muted, Colors.white),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            assignedSummary,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: subjectAllocs.isEmpty ? _muted : _navy,
                            ),
                          ),
                          if (_canManageCurriculum) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: _navy,
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    ),
                                    onPressed: () => _showAssignTeacherDialog(preselectedSubjectId: sid),
                                    icon: const Icon(Icons.person_add_alt_1, size: 15),
                                    label: const Text(
                                      'Assign Teacher',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Edit Subject',
                                  icon: const Icon(Icons.edit_outlined, size: 19, color: _teal),
                                  onPressed: () => _showSubjectDialog(existingSubject: s),
                                ),
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Delete Subject',
                                  icon: Icon(Icons.delete_outline, size: 19, color: Colors.red.shade600),
                                  onPressed: () => _deleteSubject(s),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    leading: CircleAvatar(
                      backgroundColor: _teal.withValues(alpha: 0.15),
                      foregroundColor: _teal,
                      child: Text(
                        (s['code'] ?? 'SUB').toString(),
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                    title: Text(
                      (s['name'] ?? '').toString(),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text(
                      '${_formatLevelLabel(s['level']?.toString())}  |  $assignedSummary',
                      style: TextStyle(fontSize: 12, color: subjectAllocs.isEmpty ? _muted : _navy),
                    ),
                    trailing: _canManageCurriculum
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _navy,
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                ),
                                onPressed: () => _showAssignTeacherDialog(preselectedSubjectId: sid),
                                icon: const Icon(Icons.person_add_alt_1, size: 15),
                                label: const Text('Assign Teacher', style: TextStyle(fontSize: 11.5)),
                              ),
                              IconButton(
                                tooltip: 'Edit Subject',
                                icon: const Icon(Icons.edit_outlined, size: 18, color: _teal),
                                onPressed: () => _showSubjectDialog(existingSubject: s),
                              ),
                              IconButton(
                                tooltip: 'Delete Subject',
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                onPressed: () => _deleteSubject(s),
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
    );
  }

  /// TAB 4: Dedicated Class & Subject Teacher Allocations Matrix
  Widget _buildTeacherAllocationsCard(bool isPhone) {
    final safeFilterClassId = (_filterAllocClassId != null &&
            _classNames.containsKey(_filterAllocClassId))
        ? _filterAllocClassId
        : null;

    final filteredAllocs = _allocations.where((a) {
      if (safeFilterClassId != null && a['class_id'] != safeFilterClassId) {
        return false;
      }
      return true;
    }).toList();

    return _sectionCard(
      isPhone: isPhone,
      title: 'Subject Teachers (${filteredAllocs.length})',
      subtitle: 'Printed automatically on NCDC Report Cards',
      actions: [
        if (_canManageCurriculum)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _navy,
              foregroundColor: Colors.white,
              visualDensity: isPhone ? VisualDensity.compact : VisualDensity.standard,
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 14, vertical: isPhone ? 8 : 10),
            ),
            onPressed: () => _showAssignTeacherDialog(preselectedClassId: safeFilterClassId),
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
            label: Text(
              isPhone ? 'Assign' : 'Assign Teacher to Subject',
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
            ),
          ),
      ],
      topExtra: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          width: isPhone ? double.infinity : 240,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('flt_alloc_cls_$safeFilterClassId'),
            initialValue: safeFilterClassId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Filter by Class',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              const DropdownMenuItem(value: null, child: Text('All Classes', overflow: TextOverflow.ellipsis)),
              ..._classes.map((c) => DropdownMenuItem(
                    value: c['id'].toString(),
                    child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                  )),
            ],
            onChanged: (v) => setState(() => _filterAllocClassId = v),
          ),
        ),
      ),
      child: filteredAllocs.isEmpty
          ? _emptyState(
              Icons.person_pin_outlined,
              'No teachers assigned yet',
              'Assign subject teachers so their names appear on report cards.',
            )
          : isPhone
              ? ListView.separated(
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: filteredAllocs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final a = filteredAllocs[i];
                    final className = _classNames[a['class_id']] ?? '-';
                    final subjectName = _subjectNames[a['subject_id']] ?? '-';
                    final teacherName = _teacherNames[a['teacher_id']] ?? 'Unknown Staff';

                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _tag(className, _navy, Colors.white),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  subjectName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _navy),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Icon(Icons.person_outline, size: 16, color: _teal),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  teacherName,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _navy),
                                ),
                              ),
                              if (_canManageCurriculum) ...[
                                TextButton(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  onPressed: () => _showAssignTeacherDialog(
                                    preselectedClassId: a['class_id']?.toString(),
                                    preselectedSubjectId: a['subject_id']?.toString(),
                                    preselectedTeacherId: a['teacher_id']?.toString(),
                                  ),
                                  child: const Text('Change', style: TextStyle(fontSize: 12)),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Remove Assignment',
                                  icon: Icon(Icons.delete_outline, size: 18, color: Colors.red.shade600),
                                  onPressed: () => _deleteAllocation(a),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                )
              : Scrollbar(
                  controller: _allocHorizCtrl,
                  thumbVisibility: true,
                  trackVisibility: true,
                  child: SingleChildScrollView(
                    controller: _allocHorizCtrl,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Scrollbar(
                      controller: _allocVertCtrl,
                      thumbVisibility: true,
                      trackVisibility: true,
                      notificationPredicate: (n) => n.depth == 1,
                      child: SingleChildScrollView(
                        controller: _allocVertCtrl,
                        scrollDirection: Axis.vertical,
                        child: DataTable(
                          headingRowColor: WidgetStateProperty.all(_surface),
                          columns: [
                            const DataColumn(label: Text('Class', style: TextStyle(fontWeight: FontWeight.bold))),
                            const DataColumn(label: Text('Subject', style: TextStyle(fontWeight: FontWeight.bold))),
                            const DataColumn(label: Text('Assigned Teacher', style: TextStyle(fontWeight: FontWeight.bold))),
                            if (_canManageCurriculum)
                              const DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                          ],
                          rows: filteredAllocs.map((a) {
                            final className = _classNames[a['class_id']] ?? '-';
                            final subjectName = _subjectNames[a['subject_id']] ?? '-';
                            final teacherName = _teacherNames[a['teacher_id']] ?? 'Unknown Staff';

                            return DataRow(cells: [
                              DataCell(Text(className, style: const TextStyle(fontWeight: FontWeight.bold))),
                              DataCell(Text(subjectName, style: const TextStyle(fontWeight: FontWeight.w600))),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.person_outline, size: 17, color: _teal),
                                  const SizedBox(width: 6),
                                  Text(teacherName, style: const TextStyle(fontWeight: FontWeight.w600, color: _navy)),
                                ],
                              )),
                              if (_canManageCurriculum)
                                DataCell(Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _showAssignTeacherDialog(
                                        preselectedClassId: a['class_id']?.toString(),
                                        preselectedSubjectId: a['subject_id']?.toString(),
                                        preselectedTeacherId: a['teacher_id']?.toString(),
                                      ),
                                      icon: const Icon(Icons.swap_horiz, size: 16),
                                      label: const Text('Change', style: TextStyle(fontSize: 12)),
                                    ),
                                    IconButton(
                                      tooltip: 'Remove Assignment',
                                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                      onPressed: () => _deleteAllocation(a),
                                    ),
                                  ],
                                )),
                            ]);
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                ),
    );
  }

  Widget _buildExamSetsCard(bool isPhone) {
    return _sectionCard(
      isPhone: isPhone,
      title: 'Exam Sets (${_examSets.length})',
      subtitle: 'Active Term: $_activeTermName',
      actions: [
        if (_canManageCurriculum)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              visualDensity: isPhone ? VisualDensity.compact : VisualDensity.standard,
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 14, vertical: isPhone ? 8 : 10),
            ),
            onPressed: () => _showExamSetDialog(),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add Exam', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
          ),
      ],
      child: _examSets.isEmpty
          ? _emptyState(
              Icons.assignment_outlined,
              'No exam sets yet',
              'Add exams such as Mid-Term or End of Term to track assessments.',
            )
          : Scrollbar(
              controller: _examsScrollCtrl,
              thumbVisibility: !isPhone,
              child: ListView.separated(
                controller: _examsScrollCtrl,
                padding: EdgeInsets.only(right: isPhone ? 0 : 8, bottom: 12),
                itemCount: _examSets.length,
                separatorBuilder: (_, _) => SizedBox(height: isPhone ? 8 : 0, child: isPhone ? null : const Divider(height: 1)),
                itemBuilder: (_, i) {
                  final e = _examSets[i];
                  final termLabel = _termNamesById[(e['term_id'] ?? '').toString()] ?? '';

                  if (isPhone) {
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 18,
                            backgroundColor: _purple.withValues(alpha: 0.12),
                            foregroundColor: _purple,
                            child: const Icon(Icons.assignment_turned_in_rounded, size: 17),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (e['name'] ?? '').toString(),
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _navy),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: [
                                    _tag('Weight: ${e['weight_percentage']}%', _purple, _purple.withValues(alpha: 0.08)),
                                    if (termLabel.isNotEmpty) _tag(termLabel, _muted, Colors.white),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_canManageCurriculum) ...[
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Edit Exam Set',
                              icon: const Icon(Icons.edit_outlined, size: 19, color: _teal),
                              onPressed: () => _showExamSetDialog(existingExam: e),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Delete Exam Set',
                              icon: Icon(Icons.delete_outline, size: 19, color: Colors.red.shade600),
                              onPressed: () => _deleteExamSet(e),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    leading: const CircleAvatar(
                      backgroundColor: _purple,
                      foregroundColor: Colors.white,
                      child: Icon(Icons.assignment_turned_in_rounded, size: 18),
                    ),
                    title: Text((e['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(
                      termLabel.isNotEmpty
                          ? '$termLabel • Weight: ${e['weight_percentage']}%'
                          : 'Weight: ${e['weight_percentage']}%',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: _canManageCurriculum
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edit Exam Set',
                                icon: const Icon(Icons.edit_outlined, size: 18, color: _teal),
                                onPressed: () => _showExamSetDialog(existingExam: e),
                              ),
                              IconButton(
                                tooltip: 'Delete Exam Set',
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                onPressed: () => _deleteExamSet(e),
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
    );
  }

  /// TAB 6: Custom Grading Scales by Education Level
  Widget _buildGradingScalesCard(bool isPhone) {
    final filteredScales = _gradingScales.where((g) {
      if (_filterScaleLevel != null && g['level'] != _filterScaleLevel) {
        return false;
      }
      return true;
    }).toList();

    return _sectionCard(
      isPhone: isPhone,
      title: 'Grading Scales (${filteredScales.length})',
      subtitle: 'Defaults to NCDC A–E when empty',
      actions: [
        if (_canManageCurriculum) ...[
          PopupMenuButton<String>(
            onSelected: _loadGradingPreset,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'ncdc_cbc', child: Text('NCDC CBC O-Level (A–E)')),
              PopupMenuItem(value: 'uneb_d1_f9', child: Text('UNEB D1–F9 Scale')),
              PopupMenuItem(value: 'uace_a_f', child: Text('UACE A-Level (A–F)')),
            ],
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 10 : 12, vertical: isPhone ? 7 : 9),
              decoration: BoxDecoration(
                border: Border.all(color: _navy),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome, size: 15, color: _navy),
                  SizedBox(width: 5),
                  Text('Preset', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _navy)),
                  SizedBox(width: 2),
                  Icon(Icons.arrow_drop_down, size: 18, color: _navy),
                ],
              ),
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              visualDensity: isPhone ? VisualDensity.compact : VisualDensity.standard,
              padding: EdgeInsets.symmetric(horizontal: isPhone ? 11 : 14, vertical: isPhone ? 8 : 10),
            ),
            onPressed: () => _showGradingScaleDialog(preselectedLevel: _filterScaleLevel ?? 'o_level'),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add Band', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ],
      topExtra: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          width: isPhone ? double.infinity : 260,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('flt_gs_lvl_$_filterScaleLevel'),
            initialValue: _filterScaleLevel,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Filter by Level',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: const [
              DropdownMenuItem(value: null, child: Text('All Levels')),
              DropdownMenuItem(value: 'nursery', child: Text('Nursery / ECD')),
              DropdownMenuItem(value: 'primary', child: Text('Primary (P.1 - P.7)')),
              DropdownMenuItem(value: 'o_level', child: Text('O-Level (S.1 - S.4)')),
              DropdownMenuItem(value: 'a_level', child: Text('A-Level (S.5 - S.6)')),
            ],
            onChanged: (v) => setState(() => _filterScaleLevel = v),
          ),
        ),
      ),
      child: filteredScales.isEmpty
          ? _emptyState(
              Icons.grading_rounded,
              'No custom grading bands yet',
              'Tap "Preset" to load NCDC, UNEB D1–F9, or UACE bands instantly.',
            )
          : Scrollbar(
              controller: _scalesScrollCtrl,
              thumbVisibility: !isPhone,
              child: ListView.separated(
                controller: _scalesScrollCtrl,
                padding: EdgeInsets.only(right: isPhone ? 0 : 8, bottom: 12),
                itemCount: filteredScales.length,
                separatorBuilder: (_, _) => SizedBox(height: isPhone ? 8 : 0, child: isPhone ? null : const Divider(height: 1)),
                itemBuilder: (_, i) {
                  final gs = filteredScales[i];
                  final label = (gs['grade_label'] ?? '').toString();
                  final minS = _formatScoreBound(gs['min_score']);
                  final maxS = _formatScoreBound(gs['max_score']);
                  final pts = gs['points'] ?? 0;
                  final remark = (gs['remark'] ?? '').toString().trim();

                  if (isPhone) {
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 19,
                            backgroundColor: _navy,
                            foregroundColor: Colors.white,
                            child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$minS% – $maxS%',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _navy),
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 4,
                                  children: [
                                    _tag(_shortLevelLabel(gs['level']?.toString()), _navy, Colors.white),
                                    _tag('$pts pts', _teal, _teal.withValues(alpha: 0.08)),
                                    if (remark.isNotEmpty) _tag(remark, _muted, Colors.white),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (_canManageCurriculum) ...[
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Edit Band',
                              icon: const Icon(Icons.edit_outlined, size: 19, color: _teal),
                              onPressed: () => _showGradingScaleDialog(existingScale: gs),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Delete Band',
                              icon: Icon(Icons.delete_outline, size: 19, color: _danger),
                              onPressed: () => _deleteGradingScale(gs),
                            ),
                          ],
                        ],
                      ),
                    );
                  }

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    leading: CircleAvatar(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                    title: Text(
                      '$minS% – $maxS%   •   Grade $label ($pts pts)',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${_formatLevelLabel(gs['level']?.toString())}${remark.isNotEmpty ? ' • $remark' : ''}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: _canManageCurriculum
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Edit Band',
                                icon: const Icon(Icons.edit_outlined, size: 18, color: _teal),
                                onPressed: () => _showGradingScaleDialog(existingScale: gs),
                              ),
                              IconButton(
                                tooltip: 'Delete Band',
                                icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                                onPressed: () => _deleteGradingScale(gs),
                              ),
                            ],
                          )
                        : null,
                  );
                },
              ),
            ),
    );
  }

  Widget _sectionCard({
    required bool isPhone,
    required String title,
    required String subtitle,
    required List<Widget> actions,
    Widget? topExtra,
    required Widget child,
  }) {
    return Container(
      padding: EdgeInsets.all(isPhone ? 12 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: isPhone ? 14.5 : 16, fontWeight: FontWeight.bold, color: _navy),
                  ),
                  Text(subtitle, style: const TextStyle(fontSize: 11.5, color: _muted)),
                ],
              ),
              Wrap(spacing: 6, runSpacing: 6, children: actions),
            ],
          ),
          Divider(height: isPhone ? 16 : 20),
          ?topExtra,
          Expanded(child: child),
        ],
      ),
    );
  }
}