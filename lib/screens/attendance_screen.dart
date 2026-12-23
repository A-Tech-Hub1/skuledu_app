import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/responsive_ui.dart';
import '../utils/school_branding.dart';

class _TermAttendanceStats {
  final int present;
  final int late;
  final int absent;
  final int excused;

  const _TermAttendanceStats({
    this.present = 0,
    this.late = 0,
    this.absent = 0,
    this.excused = 0,
  });

  int get total => present + late + absent + excused;
  int get attended => present + late;

  double get attendanceRate => total == 0 ? 0.0 : (attended / total) * 100.0;
}

class AttendanceScreen extends StatefulWidget {
  final bool embedded;
  final String? initialClassId;
  final VoidCallback? onDataChanged;

  const AttendanceScreen({
    super.key,
    this.embedded = false,
    this.initialClassId,
    this.onDataChanged,
  });

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  static const _uuid = Uuid();

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasUnsavedChanges = false;
  bool _showMobileSearch = false;

  String _schoolId = 'default_school';
  String _userId = '';
  String _userRole = 'school_admin';
  String _currentTermId = '';
  String _currentTermName = 'Current Term';

  DateTime _selectedDate = DateTime.now();
  String? _selectedClassId;
  String? _selectedStreamId;
  String _statusFilter = 'all';

  List<Map<String, dynamic>> _classes = List.empty();
  List<Map<String, dynamic>> _streams = List.empty();
  List<Map<String, dynamic>> _classStudents = List.empty();

  Map<String, String> _streamNamesById = {};
  Map<String, _TermAttendanceStats> _termStatsByStudent = {};

  final Map<String, String> _statusByStudentId = {};
  final Map<String, String> _existingRecordIdByStudentId = {};
  final Map<String, TextEditingController> _remarkControllers = {};
  final Set<String> _expandedNoteIds = {};

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _disposeRemarkControllers();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _disposeRemarkControllers() {
    for (final ctrl in _remarkControllers.values) {
      ctrl.dispose();
    }
    _remarkControllers.clear();
  }

  String get _dateKey => DateFormat('yyyy-MM-dd').format(_selectedDate);

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  List<Map<String, dynamic>> get _streamsForSelectedClass {
    if (_selectedClassId == null) return List.empty();
    return _streams
        .where((s) => s['class_id']?.toString() == _selectedClassId)
        .toList();
  }

  List<Map<String, dynamic>> get _streamFilteredStudents {
    if (_selectedStreamId == null) return _classStudents;
    return _classStudents
        .where((s) => s['current_stream_id']?.toString() == _selectedStreamId)
        .toList();
  }

  List<Map<String, dynamic>> get _visibleStudents {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _streamFilteredStudents.where((s) {
      final sid = s['id'].toString();
      final status = _statusByStudentId[sid];

      if (_statusFilter == 'unmarked' && status != null) return false;
      if (_statusFilter != 'all' &&
          _statusFilter != 'unmarked' &&
          status != _statusFilter) {
        return false;
      }

      if (q.isEmpty) return true;
      final name =
          '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.toLowerCase();
      final reg = (s['registration_no'] ?? '').toString().toLowerCase();
      final phone = (s['guardian_phone'] ?? '').toString().toLowerCase();
      return name.contains(q) || reg.contains(q) || phone.contains(q);
    }).toList();
  }

  String _selectedClassName() {
    for (final c in _classes) {
      if (c['id']?.toString() == _selectedClassId) {
        return (c['name'] ?? '').toString();
      }
    }
    return 'Class';
  }

  String _selectedStreamName() {
    if (_selectedStreamId == null) return 'All Streams';
    return _streamNamesById[_selectedStreamId!] ?? 'Stream';
  }

  String _sanitizePdfText(String input) {
    return input
        .replaceAll('•', '|')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"');
  }

  Future<void> _loadInitialData() async {
    setState(() => _isLoading = true);

    final prefs = await SharedPreferences.getInstance();
    final db = await LocalDatabase.instance.database;

    final userId = (prefs.getString('user_id') ?? '').trim();
    final userRole =
        (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
    final prefSchoolId = (prefs.getString('school_id') ?? '').trim();
    final hasSchool = prefSchoolId.isNotEmpty;

    final classes = await db.query(
      'classes',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [prefSchoolId] : null,
      orderBy: 'sort_order ASC, name ASC',
    );

    final streams = await db.query(
      'streams',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [prefSchoolId] : null,
      orderBy: 'name ASC',
    );

    var terms = await db.query(
      'terms',
      where: hasSchool ? 'school_id = ? AND is_current = 1' : 'is_current = 1',
      whereArgs: hasSchool ? [prefSchoolId] : null,
      limit: 1,
    );
    if (terms.isEmpty) {
      terms = await db.query(
        'terms',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [prefSchoolId] : null,
        limit: 1,
      );
    }

    String? initialClass = widget.initialClassId;
    if (initialClass != null &&
        !classes.any((c) => c['id'].toString() == initialClass)) {
      initialClass = null;
    }

    String? initialStream;
    if (initialClass == null && userRole == 'teacher' && userId.isNotEmpty) {
      for (final st in streams) {
        if (st['class_teacher_id']?.toString() == userId) {
          final cid = st['class_id']?.toString();
          if (cid != null && classes.any((c) => c['id'].toString() == cid)) {
            initialClass = cid;
            initialStream = st['id'].toString();
            break;
          }
        }
      }
      if (initialClass == null) {
        final allocs = await db.query(
          'teacher_subject_allocations',
          where:
              hasSchool ? 'school_id = ? AND teacher_id = ?' : 'teacher_id = ?',
          whereArgs: hasSchool ? [prefSchoolId, userId] : [userId],
          limit: 1,
        );
        if (allocs.isNotEmpty) {
          final cid = allocs.first['class_id']?.toString();
          if (cid != null && classes.any((c) => c['id'].toString() == cid)) {
            initialClass = cid;
          }
        }
      }
    }

    initialClass ??=
        classes.isNotEmpty ? classes.first['id'].toString() : null;

    final resolvedSchoolId = hasSchool
        ? prefSchoolId
        : (classes.isNotEmpty
            ? (classes.first['school_id'] ?? 'default_school').toString()
            : 'default_school');

    if (!mounted) return;
    setState(() {
      _schoolId = resolvedSchoolId;
      _userId = userId;
      _userRole = userRole;
      _classes = classes;
      _streams = streams;
      _streamNamesById = {
        for (final s in streams)
          s['id'].toString(): (s['name'] ?? '').toString(),
      };
      _currentTermId = terms.isNotEmpty ? terms.first['id'].toString() : '';
      _currentTermName = terms.isNotEmpty
          ? (terms.first['name'] ?? 'Current Term').toString()
          : 'Current Term';
      _selectedClassId = initialClass;
      _selectedStreamId = initialStream;
    });

    await _loadClassRollCall();
  }

  Future<void> _loadClassRollCall() async {
    if (_selectedClassId == null) {
      _disposeRemarkControllers();
      if (!mounted) return;
      setState(() {
        _classStudents = List.empty();
        _statusByStudentId.clear();
        _existingRecordIdByStudentId.clear();
        _expandedNoteIds.clear();
        _termStatsByStudent.clear();
        _hasUnsavedChanges = false;
        _isLoading = false;
      });
      return;
    }

    setState(() => _isLoading = true);
    final db = await LocalDatabase.instance.database;

    final students = await db.query(
      'students',
      where: 'school_id = ? AND current_class_id = ? AND status = ?',
      whereArgs: [_schoolId, _selectedClassId, 'active'],
      orderBy: 'last_name ASC, first_name ASC',
    );

    final dayRecords = await db.query(
      'student_attendance',
      where: 'school_id = ? AND attendance_date = ?',
      whereArgs: [_schoolId, _dateKey],
    );

    final dayMap = <String, Map<String, dynamic>>{};
    for (final row in dayRecords) {
      dayMap[row['student_id'].toString()] = row;
    }

    final termWhere = _currentTermId.isNotEmpty
        ? 'school_id = ? AND term_id = ? AND class_id = ?'
        : 'school_id = ? AND class_id = ?';
    final termArgs = _currentTermId.isNotEmpty
        ? [_schoolId, _currentTermId, _selectedClassId]
        : [_schoolId, _selectedClassId];

    final termRecords = await db.query(
      'student_attendance',
      columns: ['student_id', 'status'],
      where: termWhere,
      whereArgs: termArgs,
    );

    final counts = <String, List<int>>{};
    for (final r in termRecords) {
      final sid = r['student_id'].toString();
      final status = (r['status'] ?? 'present').toString().toLowerCase();
      final c = counts.putIfAbsent(sid, () => [0, 0, 0, 0]);
      if (status == 'present') {
        c[0]++;
      } else if (status == 'late') {
        c[1]++;
      } else if (status == 'absent') {
        c[2]++;
      } else if (status == 'excused') {
        c[3]++;
      }
    }

    final statsMap = <String, _TermAttendanceStats>{};
    counts.forEach((sid, c) {
      statsMap[sid] = _TermAttendanceStats(
        present: c[0],
        late: c[1],
        absent: c[2],
        excused: c[3],
      );
    });

    _disposeRemarkControllers();
    _statusByStudentId.clear();
    _existingRecordIdByStudentId.clear();
    _expandedNoteIds.clear();

    for (final s in students) {
      final sid = s['id'].toString();
      final existing = dayMap[sid];
      if (existing != null) {
        _existingRecordIdByStudentId[sid] = existing['id'].toString();
        _statusByStudentId[sid] =
            (existing['status'] ?? 'present').toString().toLowerCase();
        final rem = (existing['remarks'] ?? '').toString();
        _remarkControllers[sid] = TextEditingController(text: rem);
        if (rem.isNotEmpty) _expandedNoteIds.add(sid);
      } else {
        _remarkControllers[sid] = TextEditingController();
      }
    }

    if (!mounted) return;
    setState(() {
      _classStudents = students;
      _termStatsByStudent = statsMap;
      _hasUnsavedChanges = false;
      _isLoading = false;
    });
  }

  Future<bool> _confirmProceedWithUnsaved() async {
    if (!_hasUnsavedChanges) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: const Text(
          'You have marked attendance changes that have not been saved yet. Save before switching?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text(
              'Discard',
              style: TextStyle(color: Color(0xFFBE123C)),
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: SkulColors.teal,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, 'save'),
            icon: const Icon(Icons.save_rounded, size: 16),
            label: const Text('Save'),
          ),
        ],
      ),
    );

    if (choice == 'save') {
      return await _saveRollCall();
    }
    return choice == 'discard';
  }

  Future<void> _changeDate(DateTime nextDate) async {
    final normalized = DateTime(nextDate.year, nextDate.month, nextDate.day);
    if (normalized.year == _selectedDate.year &&
        normalized.month == _selectedDate.month &&
        normalized.day == _selectedDate.day) {
      return;
    }
    final canProceed = await _confirmProceedWithUnsaved();
    if (!canProceed || !mounted) return;
    setState(() => _selectedDate = normalized);
    await _loadClassRollCall();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2023, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null) {
      await _changeDate(picked);
    }
  }

  Future<void> _changeClass(String? newClassId) async {
    if (newClassId == null || newClassId == _selectedClassId) return;
    final canProceed = await _confirmProceedWithUnsaved();
    if (!canProceed || !mounted) return;
    setState(() {
      _selectedClassId = newClassId;
      _selectedStreamId = null;
      _statusFilter = 'all';
    });
    await _loadClassRollCall();
  }

  void _setStudentStatus(String studentId, String status) {
    setState(() {
      _statusByStudentId[studentId] = status;
      _hasUnsavedChanges = true;
    });
  }

  Future<void> _markAllVisiblePresent() async {
    final visible = _visibleStudents;
    if (visible.isEmpty) return;

    final hasNonPresent = visible.any((s) {
      final st = _statusByStudentId[s['id'].toString()];
      return st != null && st != 'present';
    });

    bool overwriteExisting = true;
    if (hasNonPresent) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mark Visible Present'),
          content: const Text(
            'Some learners are already marked Absent, Late, or Excused. What should we do?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'unmarked_only'),
              child: const Text('Unmarked Only'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: SkulColors.success,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, 'overwrite'),
              child: const Text('All Present'),
            ),
          ],
        ),
      );
      if (choice == null || choice == 'cancel' || !mounted) return;
      overwriteExisting = choice == 'overwrite';
    }

    int count = 0;
    setState(() {
      for (final s in visible) {
        final sid = s['id'].toString();
        if (overwriteExisting || !_statusByStudentId.containsKey(sid)) {
          _statusByStudentId[sid] = 'present';
          count++;
        }
      }
      if (count > 0) _hasUnsavedChanges = true;
    });

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count == 0
              ? 'All visible learners already marked.'
              : 'Marked $count Present. Tap Save to finish.',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<bool> _saveRollCall() async {
    if (_selectedClassId == null) return false;

    final studentsToSave = _classStudents.where((s) {
      final sid = s['id'].toString();
      return _statusByStudentId.containsKey(sid);
    }).toList();

    if (studentsToSave.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Mark at least one learner before saving.'),
            backgroundColor: Color(0xFFB45309),
          ),
        );
      }
      return false;
    }

    setState(() => _isSaving = true);
    try {
      final db = await LocalDatabase.instance.database;
      final nowIso = DateTime.now().toUtc().toIso8601String();

      await db.transaction((txn) async {
        for (final student in studentsToSave) {
          final sid = student['id'].toString();
          final status = _statusByStudentId[sid]!;
          final remarks = _remarkControllers[sid]?.text.trim() ?? '';
          final recordId = _existingRecordIdByStudentId[sid] ?? _uuid.v4();
          final streamId = student['current_stream_id']?.toString();

          await txn.insert(
            'student_attendance',
            {
              'id': recordId,
              'school_id': _schoolId,
              'student_id': sid,
              'class_id': _selectedClassId!,
              'stream_id':
                  (streamId != null && streamId.isNotEmpty) ? streamId : null,
              'term_id': _currentTermId.isNotEmpty ? _currentTermId : null,
              'attendance_date': _dateKey,
              'status': status,
              'remarks': remarks.isEmpty ? null : remarks,
              'recorded_by': _userId.isNotEmpty ? _userId : null,
              'is_synced': 0,
              'updated_at': nowIso,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          _existingRecordIdByStudentId[sid] = recordId;
        }
      });

      widget.onDataChanged?.call();
      await _loadClassRollCall();

      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Saved attendance for ${studentsToSave.length} learner(s) on $_dateKey.',
          ),
          backgroundColor: SkulColors.success,
        ),
      );
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save roll call: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _openAbsenteesDialog() async {
    final branding = await SchoolBranding.load();
    if (!mounted) return;

    final followUps = _streamFilteredStudents.where((s) {
      final st = _statusByStudentId[s['id'].toString()];
      return st == 'absent' || st == 'late';
    }).toList();

    final classLabel = _selectedClassName();
    final uniquePhones = <String>{};
    for (final s in followUps) {
      final phone = (s['guardian_phone'] ?? '').toString().trim();
      if (phone.isNotEmpty) uniquePhones.add(phone);
    }

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFBE123C).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.phone_in_talk_rounded,
                    color: Color(0xFFBE123C),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Absentees & Late (${followUps.length})',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$classLabel • ${_selectedStreamName()} • $_dateKey',
              style: const TextStyle(
                fontSize: 12,
                color: SkulColors.textMuted,
                fontWeight: FontWeight.normal,
              ),
            ),
            if (uniquePhones.isNotEmpty) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: uniquePhones.join(', ')),
                  );
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Copied ${uniquePhones.length} phone number(s).',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.copy_all_rounded, size: 15),
                label: const Text('Copy All Guardian Phones'),
              ),
            ],
          ],
        ),
        content: SizedBox(
          width: SkulResponsive.dialogWidth(ctx, desktopMax: 620),
          height: (MediaQuery.of(ctx).size.height * 0.52).clamp(240.0, 420.0),
          child: followUps.isEmpty
              ? const SkulEmptyState(
                  icon: Icons.verified_rounded,
                  title: 'No Absentees or Late',
                  message:
                      'Everyone marked in this class/stream is present or excused.',
                )
              : ListView.separated(
                  itemCount: followUps.length,
                  separatorBuilder: (_, _) => const Divider(height: 14),
                  itemBuilder: (context, index) {
                    final s = followUps[index];
                    final sid = s['id'].toString();
                    final fullName =
                        '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'
                            .trim();
                    final regNo = (s['registration_no'] ?? '').toString();
                    final streamId = s['current_stream_id']?.toString();
                    final streamName = streamId != null
                        ? (_streamNamesById[streamId] ?? '')
                        : '';
                    final status = _statusByStudentId[sid] ?? 'absent';
                    final isAbsent = status == 'absent';
                    final guardianName =
                        (s['guardian_name'] ?? 'Guardian').toString().trim();
                    final guardianPhone =
                        (s['guardian_phone'] ?? '').toString().trim();
                    final remark = _remarkControllers[sid]?.text.trim() ?? '';

                    final smsDraft =
                        'Dear ${guardianName.isEmpty ? 'Parent/Guardian' : guardianName}, '
                        'this is ${branding.schoolName}. $fullName ($classLabel'
                        '${streamName.isNotEmpty ? ' $streamName' : ''}) was marked '
                        '${status.toUpperCase()} today ($_dateKey).'
                        '${remark.isNotEmpty ? ' Note: $remark.' : ''} '
                        'Please reach out to the school office if needed.';

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            SkulStatusTag(
                              text: status.toUpperCase(),
                              color: isAbsent
                                  ? const Color(0xFFBE123C)
                                  : SkulColors.warning,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                fullName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: SkulColors.navy,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'LIN: $regNo • Guardian: $guardianName'
                          '${guardianPhone.isNotEmpty ? ' ($guardianPhone)' : ''}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: SkulColors.textMuted,
                          ),
                        ),
                        if (remark.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Note: $remark',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontStyle: FontStyle.italic,
                              color: SkulColors.textSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            if (guardianPhone.isNotEmpty)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: guardianPhone),
                                  );
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      SnackBar(
                                        content: Text('Copied $guardianPhone'),
                                      ),
                                    );
                                  }
                                },
                                icon:
                                    const Icon(Icons.phone_outlined, size: 14),
                                label: const Text(
                                  'Copy Phone',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: smsDraft),
                                );
                                if (ctx.mounted) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(
                                      content: Text('Copied SMS follow-up.'),
                                    ),
                                  );
                                }
                              },
                              icon: const Icon(Icons.sms_outlined, size: 14),
                              label: const Text(
                                'Copy SMS',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: SkulColors.navy,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildAsciiSafePdfHeader(
    SchoolBranding branding, {
    required String documentTitle,
    required String subtitle,
  }) {
    final logoBytes = branding.loadLogoBytes();
    final contactParts = [
      if (branding.address.isNotEmpty) _sanitizePdfText(branding.address),
      if (branding.phone.isNotEmpty) 'Tel: ${_sanitizePdfText(branding.phone)}',
      if (branding.email.isNotEmpty) _sanitizePdfText(branding.email),
      if (branding.unebCenterNo.isNotEmpty)
        'UNEB Center: ${_sanitizePdfText(branding.unebCenterNo)}',
    ];

    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 14),
      decoration: pw.BoxDecoration(
        color: PdfColor.fromHex('#0B2942'),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          if (logoBytes != null) ...[
            pw.Container(
              width: 50,
              height: 50,
              padding: const pw.EdgeInsets.all(3),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Image(pw.MemoryImage(logoBytes), fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(width: 12),
          ],
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: logoBytes != null
                  ? pw.CrossAxisAlignment.start
                  : pw.CrossAxisAlignment.center,
              children: [
                pw.Text(
                  _sanitizePdfText(branding.schoolName.toUpperCase()),
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (branding.motto.isNotEmpty) ...[
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    '"${_sanitizePdfText(branding.motto)}"',
                    style: pw.TextStyle(
                      color: PdfColors.grey300,
                      fontSize: 8.5,
                      fontStyle: pw.FontStyle.italic,
                    ),
                  ),
                ],
                if (contactParts.isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    contactParts.join('  |  '),
                    style: const pw.TextStyle(
                      color: PdfColors.grey200,
                      fontSize: 7.8,
                    ),
                  ),
                ],
                pw.SizedBox(height: 4),
                pw.Text(
                  _sanitizePdfText(documentTitle.toUpperCase()),
                  style: pw.TextStyle(
                    color: PdfColor.fromHex('#7FFFD4'),
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 1.5),
                pw.Text(
                  _sanitizePdfText(subtitle),
                  style: const pw.TextStyle(color: PdfColors.white, fontSize: 9),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _printDailyRegister() async {
    final rows = _streamFilteredStudents;
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No learners in view to print.')),
      );
      return;
    }

    final branding = await SchoolBranding.load();
    final classLabel = _selectedClassName();
    final streamLabel = _selectedStreamName();

    int present = 0;
    int absent = 0;
    int late = 0;
    int excused = 0;
    int unmarked = 0;
    for (final s in rows) {
      final st = _statusByStudentId[s['id'].toString()];
      switch (st) {
        case 'present':
          present++;
        case 'absent':
          absent++;
        case 'late':
          late++;
        case 'excused':
          excused++;
        default:
          unmarked++;
      }
    }

    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        header: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _buildAsciiSafePdfHeader(
              branding,
              documentTitle: 'DAILY CLASS ATTENDANCE REGISTER',
              subtitle: '$classLabel  |  $streamLabel  |  Date: $_dateKey',
            ),
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 6,
              ),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F8FAFC'),
                border: pw.Border.all(color: PdfColors.grey300),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Term: ${_sanitizePdfText(_currentTermName)}',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'Total: ${rows.length}   Present: $present   Late: $late   Absent: $absent   Excused: $excused   Unmarked: $unmarked',
                    style: const pw.TextStyle(fontSize: 8.5),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 8),
          ],
        ),
        footer: (ctx) => pw.Column(
          children: [
            pw.SizedBox(height: 8),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  _sanitizePdfText(
                    'Official Academic Record - ${branding.schoolName}',
                  ),
                  style: const pw.TextStyle(
                    fontSize: 7.5,
                    color: PdfColors.grey600,
                  ),
                ),
                pw.Text(
                  'Not valid without official school stamp',
                  style: pw.TextStyle(
                    fontSize: 7.5,
                    color: PdfColors.grey600,
                    fontStyle: pw.FontStyle.italic,
                  ),
                ),
              ],
            ),
          ],
        ),
        build: (ctx) => [
          pw.TableHelper.fromTextArray(
            headerStyle: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
            headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#0B2942'),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.2),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 4.5,
            ),
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            columnWidths: {
              0: const pw.FixedColumnWidth(24),
              1: const pw.FixedColumnWidth(72),
              2: const pw.FlexColumnWidth(2.4),
              3: const pw.FixedColumnWidth(62),
              4: const pw.FixedColumnWidth(62),
              5: const pw.FlexColumnWidth(1.8),
            },
            headers: const [
              '#',
              'Reg No',
              'Learner Name',
              'Stream',
              'Status',
              'Remarks',
            ],
            data: List<List<String>>.generate(rows.length, (i) {
              final s = rows[i];
              final sid = s['id'].toString();
              final name = _sanitizePdfText(
                '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim(),
              );
              final reg =
                  _sanitizePdfText((s['registration_no'] ?? '').toString());
              final streamId = s['current_stream_id']?.toString();
              final streamName = _sanitizePdfText(
                streamId != null ? (_streamNamesById[streamId] ?? '-') : '-',
              );
              final status =
                  (_statusByStudentId[sid] ?? 'unmarked').toUpperCase();
              final remark = _sanitizePdfText(
                _remarkControllers[sid]?.text.trim() ?? '',
              );
              return ['${i + 1}', reg, name, streamName, status, remark];
            }),
          ),
        ],
      ),
    );

    await Printing.layoutPdf(
      name: 'Attendance_${classLabel.replaceAll(' ', '_')}_$_dateKey.pdf',
      onLayout: (_) async => doc.save(),
    );
  }

  Widget _buildFilterStatChip({
    required String value,
    required String label,
    required int count,
    required Color color,
  }) {
    final selected = _statusFilter == value;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _statusFilter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? color : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? color : SkulColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$count',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: selected ? Colors.white : color,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : SkulColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactToggle({
    required String studentId,
    required String value,
    required String shortLabel,
    required String fullLabel,
    required IconData icon,
    required Color color,
    required bool selected,
    required bool compact,
  }) {
    return InkWell(
      onTap: () => _setStudentStatus(studentId, value),
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 10,
          vertical: compact ? 9 : 7,
        ),
        decoration: BoxDecoration(
          color: selected ? color : SkulColors.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? color : SkulColors.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 13.5 : 14, color: selected ? Colors.white : color),
            const SizedBox(width: 3),
            Text(
              compact ? shortLabel : fullLabel,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 11 : 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : SkulColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDatePickerBar({required bool expand}) {
    final dateFormatted = DateFormat('EEE, dd MMM yyyy').format(_selectedDate);
    final inner = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: 'Previous Day',
          onPressed: () =>
              _changeDate(_selectedDate.subtract(const Duration(days: 1))),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        InkWell(
          onTap: _pickDate,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_rounded,
                  size: 14,
                  color: SkulColors.navy,
                ),
                const SizedBox(width: 7),
                Text(
                  dateFormatted,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: SkulColors.navy,
                  ),
                ),
              ],
            ),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!_isToday)
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                ),
                onPressed: () => _changeDate(DateTime.now()),
                child: const Text('Today', style: TextStyle(fontSize: 12)),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Next Day',
              onPressed: () =>
                  _changeDate(_selectedDate.add(const Duration(days: 1))),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ],
    );

    return Container(
      width: expand ? double.infinity : null,
      decoration: BoxDecoration(
        color: SkulColors.surfaceMuted,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: SkulColors.border),
      ),
      child: inner,
    );
  }

  Widget _buildMobileStudentCard(Map<String, dynamic> student, int index) {
    final sid = student['id'].toString();
    final fullName =
        '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.trim();
    final regNo = (student['registration_no'] ?? '').toString();
    final streamId = student['current_stream_id']?.toString();
    final streamName = streamId != null ? _streamNamesById[streamId] : null;
    final status = _statusByStudentId[sid];
    final stats = _termStatsByStudent[sid];
    final remarkCtrl = _remarkControllers[sid];
    final noteExpanded = _expandedNoteIds.contains(sid);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: status == 'absent'
              ? const Color(0xFFFECACA)
              : (status == 'present'
                  ? const Color(0xFFA7F3D0)
                  : SkulColors.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: SkulColors.navy.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: SkulColors.navy,
                  ),
                ),
              ),
              const SizedBox(width: 9),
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
                        fontSize: 14,
                        color: SkulColors.navy,
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          regNo,
                          style: const TextStyle(
                            fontSize: 11,
                            color: SkulColors.textMuted,
                          ),
                        ),
                        if (streamName != null && streamName.isNotEmpty)
                          Text(
                            '• $streamName',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0369A1),
                            ),
                          ),
                        if (stats != null && stats.total > 0)
                          Text(
                            '• ${stats.attendanceRate.round()}% term',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: stats.attendanceRate >= 75
                                  ? SkulColors.success
                                  : SkulColors.warning,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: noteExpanded ? 'Hide note' : 'Add note',
                icon: Icon(
                  noteExpanded
                      ? Icons.comment_rounded
                      : Icons.add_comment_outlined,
                  size: 18,
                  color: noteExpanded ? SkulColors.teal : SkulColors.textMuted,
                ),
                onPressed: () {
                  setState(() {
                    if (noteExpanded) {
                      _expandedNoteIds.remove(sid);
                    } else {
                      _expandedNoteIds.add(sid);
                    }
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildCompactToggle(
                  studentId: sid,
                  value: 'present',
                  shortLabel: 'Present',
                  fullLabel: 'Present',
                  icon: Icons.check_circle_outline,
                  color: SkulColors.success,
                  selected: status == 'present',
                  compact: true,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildCompactToggle(
                  studentId: sid,
                  value: 'absent',
                  shortLabel: 'Absent',
                  fullLabel: 'Absent',
                  icon: Icons.cancel_outlined,
                  color: const Color(0xFFBE123C),
                  selected: status == 'absent',
                  compact: true,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildCompactToggle(
                  studentId: sid,
                  value: 'late',
                  shortLabel: 'Late',
                  fullLabel: 'Late',
                  icon: Icons.schedule_rounded,
                  color: SkulColors.warning,
                  selected: status == 'late',
                  compact: true,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildCompactToggle(
                  studentId: sid,
                  value: 'excused',
                  shortLabel: 'Exc.',
                  fullLabel: 'Excused',
                  icon: Icons.verified_user_outlined,
                  color: const Color(0xFF4338CA),
                  selected: status == 'excused',
                  compact: true,
                ),
              ),
            ],
          ),
          if (noteExpanded && remarkCtrl != null) ...[
            const SizedBox(height: 8),
            TextField(
              controller: remarkCtrl,
              decoration: const InputDecoration(
                hintText: 'Add reason or remark...',
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              ),
              style: const TextStyle(fontSize: 12.5),
              onChanged: (_) {
                if (!_hasUnsavedChanges) {
                  setState(() => _hasUnsavedChanges = true);
                }
              },
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = SkulResponsive.isPhone(context);
    final streamStudents = _streamFilteredStudents;
    final visible = _visibleStudents;

    int presentCount = 0;
    int absentCount = 0;
    int lateCount = 0;
    int excusedCount = 0;
    int unmarkedCount = 0;

    for (final s in streamStudents) {
      switch (_statusByStudentId[s['id'].toString()]) {
        case 'present':
          presentCount++;
        case 'absent':
          absentCount++;
        case 'late':
          lateCount++;
        case 'excused':
          excusedCount++;
        default:
          unmarkedCount++;
      }
    }

    final markedCount = streamStudents.length - unmarkedCount;
    final followUpCount = absentCount + lateCount;

    final body = isPhone
        ? Column(
            children: [
              Expanded(
                child: ListView(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
                  children: [
                    // Compact controls card
                    SkulSectionCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          _buildDatePickerBar(expand: true),
                          const SizedBox(height: 10),
                          ResponsiveFieldRow(
                            breakpoint: 340,
                            runSpacing: 10,
                            children: [
                              DropdownButtonFormField<String>(
                                key: ValueKey('att_cls_m_$_selectedClassId'),
                                initialValue: _selectedClassId,
                                isExpanded: true,
                                decoration:
                                    const InputDecoration(labelText: 'Class'),
                                items: _classes
                                    .map(
                                      (c) => DropdownMenuItem<String>(
                                        value: c['id'].toString(),
                                        child: Text(
                                          (c['name'] ?? '').toString(),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: _changeClass,
                              ),
                              if (_streamsForSelectedClass.isNotEmpty)
                                DropdownButtonFormField<String?>(
                                  key: ValueKey(
                                    'att_st_m_${_selectedClassId}_$_selectedStreamId',
                                  ),
                                  initialValue: _selectedStreamId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Stream',
                                  ),
                                  items: [
                                    const DropdownMenuItem<String?>(
                                      value: null,
                                      child: Text(
                                        'All Streams',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    ..._streamsForSelectedClass.map(
                                      (s) => DropdownMenuItem<String?>(
                                        value: s['id'].toString(),
                                        child: Text(
                                          (s['name'] ?? '').toString(),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (val) =>
                                      setState(() => _selectedStreamId = val),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 9,
                                    ),
                                  ),
                                  onPressed: _openAbsenteesDialog,
                                  icon: Icon(
                                    Icons.phone_in_talk_rounded,
                                    size: 16,
                                    color: followUpCount > 0
                                        ? const Color(0xFFBE123C)
                                        : SkulColors.textMuted,
                                  ),
                                  label: Text(
                                    'Absent ($followUpCount)',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Search learner',
                                style: IconButton.styleFrom(
                                  backgroundColor: _showMobileSearch
                                      ? SkulColors.tealSoft
                                      : SkulColors.surfaceMuted,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: const BorderSide(
                                      color: SkulColors.border,
                                    ),
                                  ),
                                ),
                                onPressed: () => setState(
                                  () => _showMobileSearch = !_showMobileSearch,
                                ),
                                icon: const Icon(Icons.search_rounded, size: 19),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                tooltip: 'Print Register PDF',
                                style: IconButton.styleFrom(
                                  backgroundColor: SkulColors.surfaceMuted,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: const BorderSide(
                                      color: SkulColors.border,
                                    ),
                                  ),
                                ),
                                onPressed: _printDailyRegister,
                                icon: const Icon(Icons.print_outlined, size: 19),
                              ),
                            ],
                          ),
                          if (_showMobileSearch) ...[
                            const SizedBox(height: 10),
                            TextField(
                              controller: _searchCtrl,
                              decoration: InputDecoration(
                                hintText: 'Search learner or LIN...',
                                prefixIcon:
                                    const Icon(Icons.search_rounded, size: 18),
                                suffixIcon: _searchCtrl.text.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear, size: 16),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() {});
                                        },
                                      )
                                    : null,
                              ),
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Interactive horizontal filter strip
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterStatChip(
                            value: 'all',
                            label: 'All',
                            count: streamStudents.length,
                            color: SkulColors.navy,
                          ),
                          const SizedBox(width: 6),
                          _buildFilterStatChip(
                            value: 'present',
                            label: 'Present',
                            count: presentCount,
                            color: SkulColors.success,
                          ),
                          const SizedBox(width: 6),
                          _buildFilterStatChip(
                            value: 'absent',
                            label: 'Absent',
                            count: absentCount,
                            color: const Color(0xFFBE123C),
                          ),
                          const SizedBox(width: 6),
                          _buildFilterStatChip(
                            value: 'late',
                            label: 'Late',
                            count: lateCount,
                            color: SkulColors.warning,
                          ),
                          const SizedBox(width: 6),
                          _buildFilterStatChip(
                            value: 'excused',
                            label: 'Excused',
                            count: excusedCount,
                            color: const Color(0xFF4338CA),
                          ),
                          const SizedBox(width: 6),
                          _buildFilterStatChip(
                            value: 'unmarked',
                            label: 'Unmarked',
                            count: unmarkedCount,
                            color: SkulColors.textMuted,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (_isLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 48),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_classes.isEmpty)
                      const SkulSectionCard(
                        child: SkulEmptyState(
                          icon: Icons.class_outlined,
                          title: 'No Classes Yet',
                          message:
                              'Create classes under Classes & Subjects first.',
                        ),
                      )
                    else if (visible.isEmpty)
                      SkulSectionCard(
                        child: SkulEmptyState(
                          icon: Icons.fact_check_outlined,
                          title: 'No Learners In View',
                          message: streamStudents.isEmpty
                              ? 'No active learners enrolled in ${_selectedClassName()}.'
                              : 'Try another filter or clear your search.',
                        ),
                      )
                    else
                      ...List.generate(
                        visible.length,
                        (i) => _buildMobileStudentCard(visible[i], i),
                      ),
                  ],
                ),
              ),

              // Sticky phone bottom action bar
              if (!_isLoading && visible.isNotEmpty)
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: const Border(
                      top: BorderSide(color: SkulColors.border),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: SkulColors.navy.withValues(alpha: 0.06),
                        blurRadius: 10,
                        offset: const Offset(0, -3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _markAllVisiblePresent,
                          icon: const Icon(Icons.done_all_rounded, size: 17),
                          label: const Text('All Present'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _hasUnsavedChanges
                                ? SkulColors.success
                                : SkulColors.navy,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _isSaving ? null : _saveRollCall,
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_rounded, size: 17),
                          label: Text(
                            _isSaving
                                ? 'Saving...'
                                : 'Save ($markedCount/${streamStudents.length})',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          )
        : Padding(
            padding: SkulResponsive.pagePadding(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkulPageHeader(
                  title: 'Daily Student Attendance',
                  subtitle: _userRole == 'teacher'
                      ? '$_currentTermName • Take roll call for your assigned classes.'
                      : '$_currentTermName • Record roll call, notify guardians, and print registers.',
                  actions: [
                    if (_hasUnsavedChanges)
                      const SkulStatusTag(
                        text: 'UNSAVED',
                        color: SkulColors.warning,
                      ),
                    OutlinedButton.icon(
                      onPressed: _printDailyRegister,
                      icon: const Icon(Icons.print_outlined, size: 17),
                      label: const Text('Print Register'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openAbsenteesDialog,
                      icon: Icon(
                        Icons.phone_in_talk_rounded,
                        size: 17,
                        color: followUpCount > 0
                            ? const Color(0xFFBE123C)
                            : SkulColors.textMuted,
                      ),
                      label: Text('Absentees ($followUpCount)'),
                    ),
                    OutlinedButton.icon(
                      onPressed: visible.isEmpty ? null : _markAllVisiblePresent,
                      icon: const Icon(Icons.done_all_rounded, size: 17),
                      label: const Text('Mark All Present'),
                    ),
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : _saveRollCall,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _hasUnsavedChanges
                            ? SkulColors.success
                            : SkulColors.navy,
                        foregroundColor: Colors.white,
                      ),
                      icon: _isSaving
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.save_rounded, size: 17),
                      label: Text(_isSaving ? 'Saving...' : 'Save Roll Call'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SkulSectionCard(
                  padding: const EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _buildDatePickerBar(expand: false),
                      SizedBox(
                        width: 185,
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('att_class_$_selectedClassId'),
                          initialValue: _selectedClassId,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Class'),
                          items: _classes
                              .map(
                                (c) => DropdownMenuItem<String>(
                                  value: c['id'].toString(),
                                  child: Text(
                                    (c['name'] ?? '').toString(),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: _changeClass,
                        ),
                      ),
                      SizedBox(
                        width: 185,
                        child: DropdownButtonFormField<String?>(
                          key: ValueKey(
                            'att_stream_${_selectedClassId}_$_selectedStreamId',
                          ),
                          initialValue: _selectedStreamId,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Stream'),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text(
                                'All Streams',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ..._streamsForSelectedClass.map(
                              (s) => DropdownMenuItem<String?>(
                                value: s['id'].toString(),
                                child: Text(
                                  (s['name'] ?? '').toString(),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: (val) =>
                              setState(() => _selectedStreamId = val),
                        ),
                      ),
                      SizedBox(
                        width: 230,
                        child: TextField(
                          controller: _searchCtrl,
                          decoration: InputDecoration(
                            hintText: 'Search learner or LIN...',
                            prefixIcon:
                                const Icon(Icons.search_rounded, size: 18),
                            suffixIcon: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded,
                                        size: 16),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _buildFilterStatChip(
                      value: 'all',
                      label: 'Total',
                      count: streamStudents.length,
                      color: SkulColors.navy,
                    ),
                    _buildFilterStatChip(
                      value: 'present',
                      label: 'Present',
                      count: presentCount,
                      color: SkulColors.success,
                    ),
                    _buildFilterStatChip(
                      value: 'absent',
                      label: 'Absent',
                      count: absentCount,
                      color: const Color(0xFFBE123C),
                    ),
                    _buildFilterStatChip(
                      value: 'late',
                      label: 'Late',
                      count: lateCount,
                      color: SkulColors.warning,
                    ),
                    _buildFilterStatChip(
                      value: 'excused',
                      label: 'Excused',
                      count: excusedCount,
                      color: const Color(0xFF4338CA),
                    ),
                    _buildFilterStatChip(
                      value: 'unmarked',
                      label: 'Unmarked',
                      count: unmarkedCount,
                      color: SkulColors.textMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _isLoading
                      ? const Center(child: CircularProgressIndicator())
                      : _classes.isEmpty
                          ? const SkulSectionCard(
                              child: SkulEmptyState(
                                icon: Icons.class_outlined,
                                title: 'No Classes Yet',
                                message:
                                    'Create classes under Classes & Subjects first.',
                              ),
                            )
                          : visible.isEmpty
                              ? SkulSectionCard(
                                  child: SkulEmptyState(
                                    icon: Icons.fact_check_outlined,
                                    title: 'No Matching Learners',
                                    message: streamStudents.isEmpty
                                        ? 'No active learners enrolled in ${_selectedClassName()}.'
                                        : 'Try clearing your filter or search.',
                                  ),
                                )
                              : Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(14),
                                    border:
                                        Border.all(color: SkulColors.border),
                                  ),
                                  child: Scrollbar(
                                    controller: _scrollCtrl,
                                    child: ListView.separated(
                                      controller: _scrollCtrl,
                                      padding: const EdgeInsets.all(12),
                                      itemCount: visible.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(height: 10),
                                      itemBuilder: (context, index) {
                                        final student = visible[index];
                                        final sid = student['id'].toString();
                                        final fullName =
                                            '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'
                                                .trim();
                                        final regNo =
                                            (student['registration_no'] ?? '')
                                                .toString();
                                        final streamId =
                                            student['current_stream_id']
                                                ?.toString();
                                        final streamName = streamId != null
                                            ? _streamNamesById[streamId]
                                            : null;
                                        final status = _statusByStudentId[sid];
                                        final stats = _termStatsByStudent[sid];
                                        final remarkCtrl =
                                            _remarkControllers[sid];

                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 5,
                                            horizontal: 4,
                                          ),
                                          child: Wrap(
                                            spacing: 12,
                                            runSpacing: 8,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            alignment:
                                                WrapAlignment.spaceBetween,
                                            children: [
                                              ConstrainedBox(
                                                constraints: const BoxConstraints(maxWidth: 300),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      width: 30,
                                                      height: 30,
                                                      alignment:
                                                          Alignment.center,
                                                      decoration: BoxDecoration(
                                                        color: SkulColors
                                                            .surfaceMuted,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(8),
                                                        border: Border.all(
                                                          color:
                                                              SkulColors.border,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        '${index + 1}',
                                                        style: const TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          color: SkulColors
                                                              .textSecondary,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment:
                                                            CrossAxisAlignment
                                                                .start,
                                                        children: [
                                                          Text(
                                                            fullName,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              fontSize: 13.5,
                                                              color: SkulColors
                                                                  .navy,
                                                            ),
                                                          ),
                                                          Wrap(
                                                            spacing: 6,
                                                            runSpacing: 2,
                                                            children: [
                                                              Text(
                                                                regNo,
                                                                style:
                                                                    const TextStyle(
                                                                  fontSize:
                                                                      11.5,
                                                                  color: SkulColors
                                                                      .textMuted,
                                                                ),
                                                              ),
                                                              if (streamName !=
                                                                      null &&
                                                                  streamName
                                                                      .isNotEmpty)
                                                                SkulStatusTag(
                                                                  text:
                                                                      streamName,
                                                                  color: const Color(
                                                                    0xFF0369A1,
                                                                  ),
                                                                ),
                                                              if (stats !=
                                                                      null &&
                                                                  stats.total >
                                                                      0)
                                                                Text(
                                                                  'Term: ${stats.attended}/${stats.total}d (${stats.attendanceRate.round()}%)',
                                                                  style:
                                                                      TextStyle(
                                                                    fontSize:
                                                                        11,
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w600,
                                                                    color: stats.attendanceRate >=
                                                                            75
                                                                        ? SkulColors
                                                                            .success
                                                                        : SkulColors
                                                                            .warning,
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 6,
                                                children: [
                                                  _buildCompactToggle(
                                                    studentId: sid,
                                                    value: 'present',
                                                    shortLabel: 'P',
                                                    fullLabel: 'Present',
                                                    icon: Icons
                                                        .check_circle_outline,
                                                    color: SkulColors.success,
                                                    selected:
                                                        status == 'present',
                                                    compact: false,
                                                  ),
                                                  _buildCompactToggle(
                                                    studentId: sid,
                                                    value: 'absent',
                                                    shortLabel: 'A',
                                                    fullLabel: 'Absent',
                                                    icon: Icons.cancel_outlined,
                                                    color:
                                                        const Color(0xFFBE123C),
                                                    selected:
                                                        status == 'absent',
                                                    compact: false,
                                                  ),
                                                  _buildCompactToggle(
                                                    studentId: sid,
                                                    value: 'late',
                                                    shortLabel: 'L',
                                                    fullLabel: 'Late',
                                                    icon:
                                                        Icons.schedule_rounded,
                                                    color: SkulColors.warning,
                                                    selected: status == 'late',
                                                    compact: false,
                                                  ),
                                                  _buildCompactToggle(
                                                    studentId: sid,
                                                    value: 'excused',
                                                    shortLabel: 'E',
                                                    fullLabel: 'Excused',
                                                    icon: Icons
                                                        .verified_user_outlined,
                                                    color:
                                                        const Color(0xFF4338CA),
                                                    selected:
                                                        status == 'excused',
                                                    compact: false,
                                                  ),
                                                ],
                                              ),
                                              if (remarkCtrl != null)
                                                ConstrainedBox(
                                                  constraints: const BoxConstraints(maxWidth: 210),
                                                  child: TextField(
                                                    controller: remarkCtrl,
                                                    decoration:
                                                        const InputDecoration(
                                                      hintText:
                                                          'Remark (optional)...',
                                                      contentPadding:
                                                          EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                        vertical: 9,
                                                      ),
                                                    ),
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                    ),
                                                    onChanged: (_) {
                                                      if (!_hasUnsavedChanges) {
                                                        setState(() =>
                                                            _hasUnsavedChanges =
                                                                true);
                                                      }
                                                    },
                                                  ),
                                                ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                ),
              ],
            ),
          );

    if (widget.embedded) {
      return body;
    }

    return Scaffold(
      backgroundColor: SkulColors.bg,
      appBar: AppBar(
        title: const Text('Daily Student Attendance'),
        backgroundColor: SkulColors.navy,
        foregroundColor: Colors.white,
      ),
      body: body,
    );
  }
}