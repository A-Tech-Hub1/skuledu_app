import 'dart:io';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../services/api_sync_service.dart';
import '../utils/school_branding.dart';

class TimetableScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  const TimetableScreen({super.key, this.onDataChanged});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen>
    with SingleTickerProviderStateMixin {
  static const _navy = Color(0xFF0B2942);
  static const _teal = Color(0xFF00A896);
  static const _amber = Color(0xFFD97706);
  static const _amberBg = Color(0xFFFFFBEB);
  static const _danger = Color(0xFFB91C1C);
  static const _surface = Color(0xFFF8FAFC);
  static const _border = Color(0xFFE2E8F0);
  static const _muted = Color(0xFF64748B);

  static const List<MapEntry<int, String>> _allDays = [
    MapEntry(1, 'Mon'),
    MapEntry(2, 'Tue'),
    MapEntry(3, 'Wed'),
    MapEntry(4, 'Thu'),
    MapEntry(5, 'Fri'),
    MapEntry(6, 'Sat'),
  ];

  static const List<String> _fullDayNames = [
    '',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];

  final _uuid = const Uuid();
  late TabController _tabController;
  final ScrollController _gridHorizCtrl = ScrollController();
  final ScrollController _gridVertCtrl = ScrollController();
  final ScrollController _myHorizCtrl = ScrollController();
  final ScrollController _myVertCtrl = ScrollController();

  bool _loading = true;
  bool _includeSaturday = false;
  int _selectedMobileDay = DateTime.now().weekday.clamp(1, 5);

  String _schoolId = 'default_school';
  String _userId = '';
  String _userRole = 'teacher';

  List<Map<String, dynamic>> _terms = [];
  List<Map<String, dynamic>> _classes = [];
  List<Map<String, dynamic>> _streams = [];
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _teachers = [];
  List<Map<String, dynamic>> _allocations = [];
  List<Map<String, dynamic>> _periods = [];
  List<Map<String, dynamic>> _entries = [];

  String? _selectedTermId;
  String? _selectedClassId;
  String? _selectedStreamId; // null = Whole Class

  bool get _canEdit => const {
        'school_admin',
        'admin',
        'headteacher',
        'dos',
        'director_of_studies',
      }.contains(_userRole);

  List<MapEntry<int, String>> get _activeDays =>
      _includeSaturday ? _allDays : _allDays.take(5).toList();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _gridHorizCtrl.dispose();
    _gridVertCtrl.dispose();
    _myHorizCtrl.dispose();
    _myVertCtrl.dispose();
    super.dispose();
  }

  void _disposeControllersLater(List<TextEditingController> controllers) {
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      for (final c in controllers) {
        c.dispose();
      }
    });
  }

  String _termLabel(String? termId) {
    if (termId == null) return 'No Active Term';
    final match = _terms.where((t) => t['id'].toString() == termId);
    if (match.isEmpty) return 'Selected Term';
    return (match.first['name'] ?? 'Term').toString();
  }

  String _className(String? classId) {
    if (classId == null) return '-';
    final match = _classes.where((c) => c['id'].toString() == classId);
    return match.isNotEmpty ? (match.first['name'] ?? '-').toString() : '-';
  }

  String _streamName(String? streamId) {
    if (streamId == null || streamId.isEmpty) return '';
    final match = _streams.where((s) => s['id'].toString() == streamId);
    return match.isNotEmpty ? (match.first['name'] ?? '').toString() : '';
  }

  String _subjectName(String? subjectId) {
    if (subjectId == null) return '-';
    final match = _subjects.where((s) => s['id'].toString() == subjectId);
    return match.isNotEmpty ? (match.first['name'] ?? '-').toString() : '-';
  }

  String _teacherName(String? teacherId) {
    if (teacherId == null || teacherId.isEmpty) return 'Unassigned';
    final match = _teachers.where((t) => t['id'].toString() == teacherId);
    return match.isNotEmpty
        ? (match.first['full_name'] ?? 'Teacher').toString()
        : 'Teacher';
  }

  List<Map<String, dynamic>> get _streamsForSelectedClass => _streams
      .where((s) => s['class_id'].toString() == (_selectedClassId ?? ''))
      .toList();

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final db = await LocalDatabase.instance.database;

    final schoolId = prefs.getString('school_id') ?? 'default_school';
    final userId = prefs.getString('user_id') ?? '';
    final userRole = (prefs.getString('user_role') ?? 'teacher').toLowerCase();

    final terms = await db.query('terms', orderBy: 'is_current DESC, name ASC');
    final classes = await db.query('classes', orderBy: 'sort_order ASC, name ASC');
    final streams = await db.query('streams', orderBy: 'name ASC');
    final subjects = await db.query('subjects', orderBy: 'name ASC');
    final teachers = await db.query(
      'staff_users',
      where: 'is_active = 1',
      orderBy: 'full_name ASC',
    );
    final allocations = await db.query('teacher_subject_allocations');
    final periods = await db.query(
      'timetable_periods',
      orderBy: 'sort_order ASC, start_time ASC',
    );

    String? termId = _selectedTermId;
    if (termId == null || !terms.any((t) => t['id'].toString() == termId)) {
      final current = terms.where((t) => (t['is_current'] ?? 0) == 1);
      termId = current.isNotEmpty
          ? current.first['id'].toString()
          : (terms.isNotEmpty ? terms.first['id'].toString() : null);
    }

    String? classId = _selectedClassId;
    if (classId == null || !classes.any((c) => c['id'].toString() == classId)) {
      classId = classes.isNotEmpty ? classes.first['id'].toString() : null;
    }

    final entries = termId == null
        ? <Map<String, dynamic>>[]
        : await db.query(
            'timetable_entries',
            where: 'term_id = ?',
            whereArgs: [termId],
          );

    final hasSaturday = entries.any((e) => (e['day_of_week'] ?? 0) == 6);

    if (!mounted) return;
    setState(() {
      _schoolId = schoolId;
      _userId = userId;
      _userRole = userRole;
      _terms = terms;
      _classes = classes;
      _streams = streams;
      _subjects = subjects;
      _teachers = teachers;
      _allocations = allocations;
      _periods = periods;
      _entries = entries;
      _selectedTermId = termId;
      _selectedClassId = classId;
      if (_selectedStreamId != null &&
          !streams.any((s) =>
              s['id'].toString() == _selectedStreamId &&
              s['class_id'].toString() == (_selectedClassId ?? ''))) {
        _selectedStreamId = null;
      }
      if (hasSaturday) _includeSaturday = true;
      _loading = false;
    });
  }

  Map<String, dynamic>? _entryForSlot(int day, String periodId) {
    final targetClass = _selectedClassId ?? '';
    final targetStream = _selectedStreamId ?? '';
    for (final e in _entries) {
      if ((e['day_of_week'] ?? 0) == day &&
          e['period_id'].toString() == periodId &&
          e['class_id'].toString() == targetClass &&
          (e['stream_id'] ?? '').toString() == targetStream) {
        return e;
      }
    }
    return null;
  }

  Map<String, dynamic>? _teacherEntryForSlot(int day, String periodId) {
    for (final e in _entries) {
      if ((e['day_of_week'] ?? 0) == day &&
          e['period_id'].toString() == periodId &&
          (e['teacher_id'] ?? '').toString() == _userId) {
        return e;
      }
    }
    return null;
  }

  Future<void> _loadStandardUgandaSchedule() async {
    if (!_canEdit) return;
    final messenger = ScaffoldMessenger.of(context);
    final db = await LocalDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();

    final preset = <Map<String, dynamic>>[
      {'label': 'Assembly', 'sort': 1, 'start': '07:40', 'end': '08:00', 'brk': 1, 'bLabel': 'Morning Assembly'},
      {'label': 'P1', 'sort': 2, 'start': '08:00', 'end': '08:40', 'brk': 0, 'bLabel': null},
      {'label': 'P2', 'sort': 3, 'start': '08:40', 'end': '09:20', 'brk': 0, 'bLabel': null},
      {'label': 'P3', 'sort': 4, 'start': '09:20', 'end': '10:00', 'brk': 0, 'bLabel': null},
      {'label': 'Break', 'sort': 5, 'start': '10:00', 'end': '10:30', 'brk': 1, 'bLabel': 'Tea / Morning Break'},
      {'label': 'P4', 'sort': 6, 'start': '10:30', 'end': '11:10', 'brk': 0, 'bLabel': null},
      {'label': 'P5', 'sort': 7, 'start': '11:10', 'end': '11:50', 'brk': 0, 'bLabel': null},
      {'label': 'P6', 'sort': 8, 'start': '11:50', 'end': '12:30', 'brk': 0, 'bLabel': null},
      {'label': 'Lunch', 'sort': 9, 'start': '12:30', 'end': '14:00', 'brk': 1, 'bLabel': 'Lunch Break'},
      {'label': 'P7', 'sort': 10, 'start': '14:00', 'end': '14:40', 'brk': 0, 'bLabel': null},
      {'label': 'P8', 'sort': 11, 'start': '14:40', 'end': '15:20', 'brk': 0, 'bLabel': null},
      {'label': 'P9', 'sort': 12, 'start': '15:20', 'end': '16:00', 'brk': 0, 'bLabel': null},
    ];

    await db.transaction((txn) async {
      for (final row in preset) {
        await txn.insert('timetable_periods', {
          'id': _uuid.v4(),
          'school_id': _schoolId,
          'label': row['label'],
          'sort_order': row['sort'],
          'start_time': row['start'],
          'end_time': row['end'],
          'is_break': row['brk'],
          'break_label': row['bLabel'],
          'is_synced': 0,
          'updated_at': nowIso,
        });
      }
    });

    ApiSyncService.scheduleSyncSoon();
    await _loadData();
    widget.onDataChanged?.call();
    messenger.showSnackBar(const SnackBar(
      content: Text('Standard Uganda bell schedule loaded!'),
      backgroundColor: _teal,
    ));
  }

  Future<void> _showPeriodDialog([Map<String, dynamic>? existing]) async {
    if (!_canEdit) return;
    final messenger = ScaffoldMessenger.of(context);
    final isEdit = existing != null;

    final formKey = GlobalKey<FormState>();
    final labelCtrl = TextEditingController(
      text: isEdit ? (existing['label'] ?? '').toString() : 'P${_periods.where((p) => (p['is_break'] ?? 0) == 0).length + 1}',
    );
    final startCtrl = TextEditingController(
      text: isEdit ? (existing['start_time'] ?? '').toString() : '08:00',
    );
    final endCtrl = TextEditingController(
      text: isEdit ? (existing['end_time'] ?? '').toString() : '08:40',
    );
    final sortCtrl = TextEditingController(
      text: isEdit ? '${existing['sort_order'] ?? 1}' : '${_periods.length + 1}',
    );
    final breakLabelCtrl = TextEditingController(
      text: isEdit ? (existing['break_label'] ?? '').toString() : '',
    );
    bool isBreak = isEdit && (existing['is_break'] ?? 0) == 1;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(isEdit ? 'Edit Period / Break' : 'Add Period / Break'),
          content: SizedBox(
            width: 380,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Short Label (e.g. P1, Break, Lunch) *',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: startCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Start (HH:MM) *',
                              hintText: '08:00',
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: endCtrl,
                            decoration: const InputDecoration(
                              labelText: 'End (HH:MM) *',
                              hintText: '08:40',
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Required' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: sortCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Display Order',
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: _amber,
                      title: const Text(
                        'Mark as Break / Lunch / Assembly',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      value: isBreak,
                      onChanged: (v) => setDialogState(() => isBreak = v),
                    ),
                    if (isBreak) ...[
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: breakLabelCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Break Description (optional)',
                          hintText: 'e.g. Tea Break, Lunch Break',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final db = await LocalDatabase.instance.database;
                final nowIso = DateTime.now().toIso8601String();
                final payload = {
                  'school_id': _schoolId,
                  'label': labelCtrl.text.trim(),
                  'sort_order': int.tryParse(sortCtrl.text.trim()) ?? (_periods.length + 1),
                  'start_time': startCtrl.text.trim(),
                  'end_time': endCtrl.text.trim(),
                  'is_break': isBreak ? 1 : 0,
                  'break_label': isBreak ? breakLabelCtrl.text.trim() : null,
                  'is_synced': 0,
                  'updated_at': nowIso,
                };
                if (isEdit) {
                  await db.update(
                    'timetable_periods',
                    payload,
                    where: 'id = ?',
                    whereArgs: [existing['id']],
                  );
                } else {
                  await db.insert('timetable_periods', {
                    'id': _uuid.v4(),
                    ...payload,
                  });
                }
                ApiSyncService.scheduleSyncSoon();
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadData();
                messenger.showSnackBar(SnackBar(
                  content: Text(isEdit ? 'Period updated!' : 'Period added!'),
                  backgroundColor: _teal,
                ));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    _disposeControllersLater([labelCtrl, startCtrl, endCtrl, sortCtrl, breakLabelCtrl]);
  }

  Future<void> _deletePeriod(Map<String, dynamic> period) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${period['label']}"?'),
        content: const Text(
          'Any lessons assigned to this period will also be removed from the timetable.',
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
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final db = await LocalDatabase.instance.database;
    final id = period['id'].toString();
    final affected = await db.query(
      'timetable_entries',
      columns: ['id'],
      where: 'period_id = ?',
      whereArgs: [id],
    );
    await db.transaction((txn) async {
      await txn.delete('timetable_entries', where: 'period_id = ?', whereArgs: [id]);
      await txn.delete('timetable_periods', where: 'id = ?', whereArgs: [id]);
    });
    for (final row in affected) {
      await LocalDatabase.instance.queueDeletion('timetable_entries', row['id'].toString());
    }
    await LocalDatabase.instance.queueDeletion('timetable_periods', id);
    ApiSyncService.scheduleSyncSoon();
    await _loadData();
  }

  Future<void> _showSlotDialog({
    required int day,
    required Map<String, dynamic> period,
    Map<String, dynamic>? existing,
  }) async {
    if (!_canEdit || _selectedTermId == null || _selectedClassId == null) return;
    final messenger = ScaffoldMessenger.of(context);
    if (_subjects.isEmpty) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Add subjects under Classes & Subjects first.'),
        backgroundColor: _danger,
      ));
      return;
    }

    String? selectedSubjectId = existing?['subject_id']?.toString();
    if (selectedSubjectId == null ||
        !_subjects.any((s) => s['id'].toString() == selectedSubjectId)) {
      selectedSubjectId = _subjects.first['id'].toString();
    }

    String? findAllocatedTeacher(String subjectId) {
      final match = _allocations.where((a) =>
          a['class_id'].toString() == _selectedClassId &&
          a['subject_id'].toString() == subjectId);
      if (match.isEmpty) return null;
      final tid = (match.first['teacher_id'] ?? '').toString();
      return _teachers.any((t) => t['id'].toString() == tid) ? tid : null;
    }

    String? selectedTeacherId = existing?['teacher_id']?.toString();
    if (selectedTeacherId == null || selectedTeacherId.isEmpty) {
      selectedTeacherId = findAllocatedTeacher(selectedSubjectId);
    }

    final roomCtrl = TextEditingController(text: (existing?['room'] ?? '').toString());
    final notesCtrl = TextEditingController(text: (existing?['notes'] ?? '').toString());
    String? clashError;

    String? checkClash(String? teacherId, String room) {
      final periodId = period['id'].toString();
      final existingId = existing?['id']?.toString();
      final cleanRoom = room.trim().toLowerCase();

      for (final e in _entries) {
        if (existingId != null && e['id'].toString() == existingId) continue;
        if ((e['day_of_week'] ?? 0) != day) continue;
        if (e['period_id'].toString() != periodId) continue;

        final otherClass = _className(e['class_id']?.toString());
        final otherStream = _streamName(e['stream_id']?.toString());
        final otherLabel = otherStream.isNotEmpty ? '$otherClass ($otherStream)' : otherClass;

        if (teacherId != null &&
            teacherId.isNotEmpty &&
            (e['teacher_id'] ?? '').toString() == teacherId) {
          return 'Teacher clash: ${_teacherName(teacherId)} is already teaching '
              '${_subjectName(e['subject_id']?.toString())} in $otherLabel.';
        }
        final otherRoom = (e['room'] ?? '').toString().trim().toLowerCase();
        if (cleanRoom.isNotEmpty && otherRoom == cleanRoom) {
          return 'Room clash: "$room" is already booked for $otherLabel '
              '(${_subjectName(e['subject_id']?.toString())}).';
        }
      }
      return null;
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          clashError = checkClash(selectedTeacherId, roomCtrl.text);
          final streamLabel = _streamName(_selectedStreamId);
          return AlertDialog(
            title: Text(
              '${_fullDayNames[day]} · ${period['label']} (${period['start_time']}–${period['end_time']})',
              style: const TextStyle(fontSize: 16),
            ),
            content: SizedBox(
              width: 410,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Class: ${_className(_selectedClassId)}${streamLabel.isNotEmpty ? ' · $streamLabel' : ''}',
                      style: const TextStyle(fontSize: 12.5, color: _muted, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('tt_sub_$selectedSubjectId'),
                      initialValue: selectedSubjectId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Subject *'),
                      items: _subjects
                          .map((s) => DropdownMenuItem(
                                value: s['id'].toString(),
                                child: Text((s['name'] ?? '').toString(),
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setDialogState(() {
                          selectedSubjectId = v;
                          final suggested = findAllocatedTeacher(v);
                          if (suggested != null) selectedTeacherId = suggested;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('tt_tch_${selectedTeacherId ?? ''}'),
                      initialValue: (selectedTeacherId != null &&
                              _teachers.any((t) => t['id'].toString() == selectedTeacherId))
                          ? selectedTeacherId
                          : '',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Teacher'),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('Unassigned')),
                        ..._teachers.map((t) => DropdownMenuItem(
                              value: t['id'].toString(),
                              child: Text((t['full_name'] ?? '').toString(),
                                  overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => setDialogState(() {
                        selectedTeacherId = (v == null || v.isEmpty) ? null : v;
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: roomCtrl,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Room / Lab (optional)',
                        hintText: 'e.g. Science Lab, Room 4',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                        hintText: 'e.g. Double lesson, Bring graph books',
                      ),
                    ),
                    if (clashError != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _danger.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.warning_amber_rounded, size: 18, color: _danger),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                clashError!,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: _danger,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              if (existing != null)
                TextButton.icon(
                  onPressed: () async {
                    final db = await LocalDatabase.instance.database;
                    final id = existing['id'].toString();
                    await db.delete('timetable_entries', where: 'id = ?', whereArgs: [id]);
                    await LocalDatabase.instance.queueDeletion('timetable_entries', id);
                    ApiSyncService.scheduleSyncSoon();
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    await _loadData();
                  },
                  icon: const Icon(Icons.delete_outline, color: _danger, size: 18),
                  label: const Text('Clear', style: TextStyle(color: _danger)),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                ),
                onPressed: clashError != null
                    ? null
                    : () async {
                        final db = await LocalDatabase.instance.database;
                        final nowIso = DateTime.now().toIso8601String();
                        final payload = {
                          'school_id': _schoolId,
                          'term_id': _selectedTermId,
                          'class_id': _selectedClassId,
                          'stream_id': _selectedStreamId,
                          'subject_id': selectedSubjectId,
                          'teacher_id': selectedTeacherId,
                          'period_id': period['id'].toString(),
                          'day_of_week': day,
                          'room': roomCtrl.text.trim(),
                          'notes': notesCtrl.text.trim(),
                          'is_synced': 0,
                          'updated_at': nowIso,
                        };
                        if (existing != null) {
                          await db.update(
                            'timetable_entries',
                            payload,
                            where: 'id = ?',
                            whereArgs: [existing['id']],
                          );
                        } else {
                          await db.insert('timetable_entries', {
                            'id': _uuid.v4(),
                            ...payload,
                          });
                        }
                        ApiSyncService.scheduleSyncSoon();
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx);
                        await _loadData();
                        messenger.showSnackBar(const SnackBar(
                          content: Text('Timetable slot saved!'),
                          backgroundColor: _teal,
                        ));
                      },
                child: const Text('Save Lesson'),
              ),
            ],
          );
        },
      ),
    );

    _disposeControllersLater([roomCtrl, notesCtrl]);
  }

  Future<void> _exportPdf({required bool mySchedule}) async {
    final branding = await SchoolBranding.load();
    final doc = pw.Document();
    final days = _activeDays;
    final streamTxt = _streamName(_selectedStreamId);
    final headingTitle = mySchedule
        ? 'MY TEACHING TIMETABLE — ${_teacherName(_userId).toUpperCase()}'
        : 'CLASS TIMETABLE — ${_className(_selectedClassId).toUpperCase()}${streamTxt.isNotEmpty ? ' ($streamTxt)' : ''}';

    pw.MemoryImage? logoImg;
    if (branding.logoPath.trim().isNotEmpty) {
      try {
        final f = File(branding.logoPath.trim());
        if (f.existsSync()) logoImg = pw.MemoryImage(f.readAsBytesSync());
      } catch (_) {}
    }

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(24),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logoImg != null) ...[
                  pw.Image(logoImg, width: 44, height: 44),
                  pw.SizedBox(width: 10),
                ],
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        branding.schoolName.toUpperCase(),
                        style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold),
                      ),
                      if (branding.motto.isNotEmpty)
                        pw.Text(branding.motto,
                            style: pw.TextStyle(fontSize: 9, fontStyle: pw.FontStyle.italic)),
                      if (branding.address.isNotEmpty || branding.phone.isNotEmpty)
                        pw.Text(
                          [branding.address, branding.phone].where((e) => e.isNotEmpty).join(' · '),
                          style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700),
                        ),
                    ],
                  ),
                ),
                pw.Text(
                  _termLabel(_selectedTermId),
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
                ),
              ],
            ),
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
              color: PdfColor.fromHex('#0B2942'),
              child: pw.Text(
                headingTitle,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 10.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.6),
              columnWidths: {
                0: const pw.FixedColumnWidth(76),
              },
              children: [
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: PdfColor.fromHex('#F1F5F9')),
                  children: [
                    _pdfCell('TIME / DAY', bold: true),
                    ...days.map((d) => _pdfCell(_fullDayNames[d.key].toUpperCase(), bold: true)),
                  ],
                ),
                ..._periods.map((p) {
                  final isBreak = (p['is_break'] ?? 0) == 1;
                  if (isBreak) {
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(color: PdfColor.fromHex('#FFFBEB')),
                      children: [
                        _pdfCell('${p['label']}\n${p['start_time']}–${p['end_time']}', bold: true),
                        ...days.map((_) => _pdfCell(
                              ((p['break_label'] ?? '').toString().isNotEmpty
                                      ? p['break_label']
                                      : p['label'])
                                  .toString()
                                  .toUpperCase(),
                              color: PdfColor.fromHex('#92400E'),
                            )),
                      ],
                    );
                  }
                  return pw.TableRow(
                    children: [
                      _pdfCell('${p['label']}\n${p['start_time']}–${p['end_time']}', bold: true),
                      ...days.map((d) {
                        final entry = mySchedule
                            ? _teacherEntryForSlot(d.key, p['id'].toString())
                            : _entryForSlot(d.key, p['id'].toString());
                        if (entry == null) return _pdfCell('—', color: PdfColors.grey500);
                        final line1 = _subjectName(entry['subject_id']?.toString());
                        final line2 = mySchedule
                            ? _className(entry['class_id']?.toString())
                            : _teacherName(entry['teacher_id']?.toString());
                        final room = (entry['room'] ?? '').toString().trim();
                        return _pdfCell(
                          [line1, line2, if (room.isNotEmpty) 'Rm: $room'].join('\n'),
                        );
                      }),
                    ],
                  );
                }),
              ],
            ),
          ],
        ),
      ),
    );

    await Printing.layoutPdf(onLayout: (_) async => doc.save());
  }

  pw.Widget _pdfCell(String text, {bool bold = false, PdfColor? color}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(4.5),
      child: pw.Text(
        text,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          fontSize: 7.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color ?? PdfColors.black,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = MediaQuery.sizeOf(context).width < 680;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Padding(
      padding: EdgeInsets.all(isPhone ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: TabBar(
              controller: _tabController,
              labelColor: _navy,
              unselectedLabelColor: _muted,
              indicatorColor: _teal,
              indicatorWeight: 3,
              labelStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: isPhone ? 11.5 : 13),
              tabs: const [
                Tab(icon: Icon(Icons.grid_view_rounded, size: 18), text: 'Class Timetable'),
                Tab(icon: Icon(Icons.person_outline_rounded, size: 18), text: 'My Schedule'),
                Tab(icon: Icon(Icons.schedule_rounded, size: 18), text: 'Bell Schedule'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildClassTimetableTab(isPhone),
                _buildMyScheduleTab(isPhone),
                _buildBellScheduleTab(isPhone),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClassTimetableTab(bool isPhone) {
    final streams = _streamsForSelectedClass;
    return Container(
      padding: EdgeInsets.all(isPhone ? 12 : 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: isPhone ? double.infinity : 170,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('tt_term_${_selectedTermId ?? ''}'),
                  initialValue: _selectedTermId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Term', isDense: true),
                  items: _terms
                      .map((t) => DropdownMenuItem(
                            value: t['id'].toString(),
                            child: Text((t['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) async {
                    setState(() => _selectedTermId = v);
                    await _loadData();
                  },
                ),
              ),
              SizedBox(
                width: isPhone ? (streams.isNotEmpty ? 150 : double.infinity) : 170,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('tt_cls_${_selectedClassId ?? ''}'),
                  initialValue: _selectedClassId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Class', isDense: true),
                  items: _classes
                      .map((c) => DropdownMenuItem(
                            value: c['id'].toString(),
                            child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) {
                    setState(() {
                      _selectedClassId = v;
                      _selectedStreamId = null;
                    });
                  },
                ),
              ),
              if (streams.isNotEmpty)
                SizedBox(
                  width: isPhone ? 150 : 160,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('tt_str_${_selectedStreamId ?? ''}'),
                    initialValue: _selectedStreamId ?? '',
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Stream', isDense: true),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Whole Class')),
                      ...streams.map((s) => DropdownMenuItem(
                            value: s['id'].toString(),
                            child: Text((s['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (v) => setState(() {
                      _selectedStreamId = (v == null || v.isEmpty) ? null : v;
                    }),
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: _includeSaturday,
                    activeColor: _teal,
                    onChanged: (v) => setState(() => _includeSaturday = v ?? false),
                  ),
                  const Text('Include Sat', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
                onPressed: _periods.isEmpty ? null : () => _exportPdf(mySchedule: false),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                label: const Text('Print PDF'),
              ),
            ],
          ),
          const Divider(height: 18),
          Expanded(
            child: _periods.isEmpty
                ? _emptyPeriodsPrompt()
                : (_classes.isEmpty
                    ? _emptyState(
                        Icons.class_outlined,
                        'No classes found',
                        'Create classes in Classes & Subjects first.',
                      )
                    : (isPhone
                        ? _buildMobileDayView(mySchedule: false)
                        : _buildDesktopGrid(mySchedule: false))),
          ),
        ],
      ),
    );
  }

  Widget _buildMyScheduleTab(bool isPhone) {
    final myCount = _entries.where((e) => (e['teacher_id'] ?? '').toString() == _userId).length;
    return Container(
      padding: EdgeInsets.all(isPhone ? 12 : 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'My Weekly Lessons ($myCount)',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _navy),
                    ),
                    Text(
                      _termLabel(_selectedTermId),
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: _navy, foregroundColor: Colors.white),
                onPressed: _periods.isEmpty ? null : () => _exportPdf(mySchedule: true),
                icon: const Icon(Icons.print_rounded, size: 17),
                label: const Text('Print'),
              ),
            ],
          ),
          const Divider(height: 18),
          Expanded(
            child: _periods.isEmpty
                ? _emptyPeriodsPrompt()
                : (isPhone
                    ? _buildMobileDayView(mySchedule: true)
                    : _buildDesktopGrid(mySchedule: true)),
          ),
        ],
      ),
    );
  }

  Widget _buildBellScheduleTab(bool isPhone) {
    return Container(
      padding: EdgeInsets.all(isPhone ? 12 : 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'School Bell Schedule / Periods',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _navy),
              ),
              if (_canEdit)
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (_periods.isEmpty)
                      OutlinedButton.icon(
                        onPressed: _loadStandardUgandaSchedule,
                        icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
                        label: const Text('Load Uganda Preset'),
                      ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white),
                      onPressed: () => _showPeriodDialog(),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add Period'),
                    ),
                  ],
                ),
            ],
          ),
          const Divider(height: 18),
          Expanded(
            child: _periods.isEmpty
                ? _emptyPeriodsPrompt()
                : ListView.separated(
                    itemCount: _periods.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final p = _periods[i];
                      final isBreak = (p['is_break'] ?? 0) == 1;
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: isBreak ? _amberBg : _surface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isBreak ? _amber.withValues(alpha: 0.4) : _border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 58,
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isBreak ? _amber : _navy,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                (p['label'] ?? '').toString(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${p['start_time']} – ${p['end_time']}',
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: _navy,
                                    ),
                                  ),
                                  Text(
                                    isBreak
                                        ? ((p['break_label'] ?? '').toString().isNotEmpty
                                            ? p['break_label'].toString()
                                            : 'Break / Non-teaching slot')
                                        : 'Teaching Lesson',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: isBreak ? _amber : _muted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_canEdit) ...[
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 19, color: _navy),
                                onPressed: () => _showPeriodDialog(p),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded, size: 19, color: _danger),
                                onPressed: () => _deletePeriod(p),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopGrid({required bool mySchedule}) {
    final days = _activeDays;
    final horiz = mySchedule ? _myHorizCtrl : _gridHorizCtrl;
    final vert = mySchedule ? _myVertCtrl : _gridVertCtrl;

    return Scrollbar(
      controller: horiz,
      thumbVisibility: true,
      trackVisibility: true,
      child: SingleChildScrollView(
        controller: horiz,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 12),
        child: Scrollbar(
          controller: vert,
          thumbVisibility: true,
          trackVisibility: true,
          notificationPredicate: (n) => n.depth == 1,
          child: SingleChildScrollView(
            controller: vert,
            child: Table(
              defaultColumnWidth: const FixedColumnWidth(168),
              columnWidths: const {0: FixedColumnWidth(116)},
              border: TableBorder.all(color: _border, borderRadius: BorderRadius.circular(8)),
              children: [
                TableRow(
                  decoration: const BoxDecoration(color: _navy),
                  children: [
                    _headerCell('TIME / DAY'),
                    ...days.map((d) => _headerCell(_fullDayNames[d.key].toUpperCase())),
                  ],
                ),
                ..._periods.map((p) {
                  final isBreak = (p['is_break'] ?? 0) == 1;
                  if (isBreak) {
                    return TableRow(
                      decoration: const BoxDecoration(color: _amberBg),
                      children: [
                        _timeCell(p, isBreak: true),
                        ...days.map((_) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                              child: Text(
                                ((p['break_label'] ?? '').toString().isNotEmpty
                                        ? p['break_label']
                                        : p['label'])
                                    .toString()
                                    .toUpperCase(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: _amber,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            )),
                      ],
                    );
                  }
                  return TableRow(
                    children: [
                      _timeCell(p, isBreak: false),
                      ...days.map((d) {
                        final entry = mySchedule
                            ? _teacherEntryForSlot(d.key, p['id'].toString())
                            : _entryForSlot(d.key, p['id'].toString());
                        return _lessonCell(
                          day: d.key,
                          period: p,
                          entry: entry,
                          mySchedule: mySchedule,
                        );
                      }),
                    ],
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMobileDayView({required bool mySchedule}) {
    final days = _activeDays;
    final currentDay = days.any((d) => d.key == _selectedMobileDay) ? _selectedMobileDay : 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: days.map((d) {
              final selected = d.key == currentDay;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(d.value),
                  selected: selected,
                  selectedColor: _teal,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : _navy,
                    fontWeight: FontWeight.w700,
                  ),
                  onSelected: (_) => setState(() => _selectedMobileDay = d.key),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.separated(
            itemCount: _periods.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final p = _periods[i];
              final isBreak = (p['is_break'] ?? 0) == 1;
              if (isBreak) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _amberBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _amber.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.coffee_rounded, size: 17, color: _amber),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${((p['break_label'] ?? '').toString().isNotEmpty ? p['break_label'] : p['label'])} · ${p['start_time']}–${p['end_time']}',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _amber),
                        ),
                      ),
                    ],
                  ),
                );
              }
              final entry = mySchedule
                  ? _teacherEntryForSlot(currentDay, p['id'].toString())
                  : _entryForSlot(currentDay, p['id'].toString());
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: (!mySchedule && _canEdit)
                    ? () => _showSlotDialog(day: currentDay, period: p, existing: entry)
                    : null,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: entry != null ? _teal.withValues(alpha: 0.06) : _surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: entry != null ? _teal.withValues(alpha: 0.35) : _border),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 78,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (p['label'] ?? '').toString(),
                              style: const TextStyle(fontWeight: FontWeight.w800, color: _navy, fontSize: 13),
                            ),
                            Text(
                              '${p['start_time']}–${p['end_time']}',
                              style: const TextStyle(fontSize: 10.5, color: _muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: entry == null
                            ? Text(
                                (!mySchedule && _canEdit) ? 'Tap to assign lesson' : 'Free period',
                                style: const TextStyle(fontSize: 12.5, color: _muted, fontStyle: FontStyle.italic),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _subjectName(entry['subject_id']?.toString()),
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: _navy),
                                  ),
                                  Text(
                                    mySchedule
                                        ? '${_className(entry['class_id']?.toString())}${_streamName(entry['stream_id']?.toString()).isNotEmpty ? ' (${_streamName(entry['stream_id']?.toString())})' : ''}'
                                        : _teacherName(entry['teacher_id']?.toString()),
                                    style: const TextStyle(fontSize: 11.8, color: _muted),
                                  ),
                                  if ((entry['room'] ?? '').toString().trim().isNotEmpty)
                                    Text(
                                      'Room: ${entry['room']}',
                                      style: const TextStyle(fontSize: 11, color: _teal, fontWeight: FontWeight.w700),
                                    ),
                                ],
                              ),
                      ),
                      if (!mySchedule && _canEdit)
                        Icon(
                          entry == null ? Icons.add_circle_outline : Icons.edit_outlined,
                          size: 19,
                          color: _teal,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _headerCell(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _timeCell(Map<String, dynamic> p, {required bool isBreak}) {
    return Container(
      color: isBreak ? _amberBg : _surface,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
      child: Column(
        children: [
          Text(
            (p['label'] ?? '').toString(),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12,
              color: isBreak ? _amber : _navy,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${p['start_time']}–${p['end_time']}',
            style: const TextStyle(fontSize: 10.5, color: _muted),
          ),
        ],
      ),
    );
  }

  Widget _lessonCell({
    required int day,
    required Map<String, dynamic> period,
    required Map<String, dynamic>? entry,
    required bool mySchedule,
  }) {
    final canTap = !mySchedule && _canEdit;
    return InkWell(
      onTap: canTap ? () => _showSlotDialog(day: day, period: period, existing: entry) : null,
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: const EdgeInsets.all(8),
        color: entry != null ? _teal.withValues(alpha: 0.06) : Colors.white,
        child: entry == null
            ? Center(
                child: Text(
                  canTap ? '+ Assign' : '—',
                  style: TextStyle(
                    fontSize: 11,
                    color: canTap ? _teal.withValues(alpha: 0.85) : _muted,
                    fontWeight: canTap ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _subjectName(entry['subject_id']?.toString()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w800,
                      color: _navy,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    mySchedule
                        ? '${_className(entry['class_id']?.toString())}${_streamName(entry['stream_id']?.toString()).isNotEmpty ? ' (${_streamName(entry['stream_id']?.toString())})' : ''}'
                        : _teacherName(entry['teacher_id']?.toString()),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                  if ((entry['room'] ?? '').toString().trim().isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Rm: ${entry['room']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.2,
                        color: _teal,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _emptyPeriodsPrompt() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.schedule_outlined, size: 48, color: _muted),
            const SizedBox(height: 10),
            const Text(
              'No bell schedule set up yet',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _navy),
            ),
            const SizedBox(height: 6),
            Text(
              _canEdit
                  ? 'Load the standard Uganda school schedule in 1 click or add custom periods.'
                  : 'Ask your Headteacher, DOS, or School Admin to set up the bell schedule.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: _muted),
            ),
            if (_canEdit) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white),
                    onPressed: _loadStandardUgandaSchedule,
                    icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                    label: const Text('Load Uganda Preset'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      _tabController.animateTo(2);
                      _showPeriodDialog();
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Custom Period'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _emptyState(IconData icon, String title, String subtitle) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: _muted),
          const SizedBox(height: 8),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(fontSize: 12, color: _muted)),
        ],
      ),
    );
  }
}