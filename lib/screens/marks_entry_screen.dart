import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:excel/excel.dart' as xl;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sfpdf;
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/responsive_ui.dart';
import '../utils/school_branding.dart';

class MarksEntryScreen extends StatefulWidget {
  final bool embedded;
  final VoidCallback? onMarksSaved;
  const MarksEntryScreen({
    super.key,
    this.embedded = false,
    this.onMarksSaved,
  });

  @override
  State<MarksEntryScreen> createState() => _MarksEntryScreenState();
}

class _ParsedMarkRow {
  final int sourceRowNumber;
  final String rawLabel;
  final String? matchedStudentId;
  final String matchedStudentName;
  final String matchedRegNo;
  final double? aoi1;
  final double? aoi2;
  final double? aoi3;
  final double? rawEot;
  final String comment;
  final bool isLocked;

  const _ParsedMarkRow({
    required this.sourceRowNumber,
    required this.rawLabel,
    required this.matchedStudentId,
    required this.matchedStudentName,
    required this.matchedRegNo,
    required this.aoi1,
    required this.aoi2,
    required this.aoi3,
    required this.rawEot,
    required this.comment,
    required this.isLocked,
  });

  bool get isMatched => matchedStudentId != null;
  bool get hasAnyScore =>
      aoi1 != null || aoi2 != null || aoi3 != null || rawEot != null;
}

class _ImportResult {
  final List<_ParsedMarkRow> matchedRows;
  final List<String> unmatchedRows;
  final bool suggestedEotOutOf100;

  const _ImportResult({
    required this.matchedRows,
    required this.unmatchedRows,
    required this.suggestedEotOutOf100,
  });
}

class _MarksEntryScreenState extends State<MarksEntryScreen> {
  List<Map<String, dynamic>> _classes = List.empty();
  List<Map<String, dynamic>> _streams = List.empty();
  List<Map<String, dynamic>> _subjects = List.empty();
  List<Map<String, dynamic>> _examSets = List.empty();
  List<Map<String, dynamic>> _gradingScales = List.empty();
  List<Map<String, dynamic>> _students = List.empty();
  List<Map<String, dynamic>> _allocations = List.empty();
  Map<String, String> _staffNamesById = {};
  Map<String, String> _streamNamesById = {};

  String? _selectedClassId;
  String? _selectedStreamId;
  String? _selectedSubjectId;
  String? _selectedExamSetId;
  String _currentTermId = '';
  String _schoolId = 'default_school';
  String _loggedInUserId = '';
  String _loggedInUserName = '';
  String _loggedInUserRole = 'school_admin';
  String _learnerFilterQuery = '';

  final Map<String, TextEditingController> _aoi1Controllers = {};
  final Map<String, TextEditingController> _aoi2Controllers = {};
  final Map<String, TextEditingController> _aoi3Controllers = {};
  final Map<String, TextEditingController> _eotControllers = {};
  final Map<String, TextEditingController> _commentControllers = {};
  final Map<String, bool> _lockedMap = {};
  final Set<String> _expandedCommentIds = {};

  final TextEditingController _learnerSearchCtrl = TextEditingController();
  final ScrollController _pageVerticalController = ScrollController();
  final ScrollController _tableVerticalController = ScrollController();
  final ScrollController _tableHorizontalController = ScrollController();

  bool _isSaving = false;
  bool _isImporting = false;

  @override
  void initState() {
    super.initState();
    _loadInitialFilters();
  }

  @override
  void dispose() {
    _clearControllers();
    _learnerSearchCtrl.dispose();
    _pageVerticalController.dispose();
    _tableVerticalController.dispose();
    _tableHorizontalController.dispose();
    super.dispose();
  }

  void _clearControllers() {
    for (final c in _aoi1Controllers.values) {
      c.dispose();
    }
    for (final c in _aoi2Controllers.values) {
      c.dispose();
    }
    for (final c in _aoi3Controllers.values) {
      c.dispose();
    }
    for (final c in _eotControllers.values) {
      c.dispose();
    }
    for (final c in _commentControllers.values) {
      c.dispose();
    }
    _aoi1Controllers.clear();
    _aoi2Controllers.clear();
    _aoi3Controllers.clear();
    _eotControllers.clear();
    _commentControllers.clear();
    _lockedMap.clear();
    _expandedCommentIds.clear();
  }

  String? get _allocatedTeacherNameForSelection {
    if (_selectedClassId == null || _selectedSubjectId == null) return null;
    for (final a in _allocations) {
      if (a['class_id'] == _selectedClassId &&
          a['subject_id'] == _selectedSubjectId) {
        final tid = a['teacher_id']?.toString() ?? '';
        return _staffNamesById[tid];
      }
    }
    return null;
  }

  String _selectedClassLevel() {
    for (final c in _classes) {
      if (c['id']?.toString() == _selectedClassId) {
        final lvl = (c['level'] ?? '').toString().trim().toLowerCase();
        if (lvl.isNotEmpty) return lvl;
      }
    }
    return 'o_level';
  }

  List<Map<String, dynamic>> _scalesForCurrentClassLevel() {
    final level = _selectedClassLevel();
    final matching = _gradingScales
        .where(
          (g) => (g['level'] ?? '').toString().trim().toLowerCase() == level,
        )
        .toList();
    matching.sort((a, b) {
      final minA = double.tryParse(a['min_score']?.toString() ?? '') ?? 0.0;
      final minB = double.tryParse(b['min_score']?.toString() ?? '') ?? 0.0;
      return minB.compareTo(minA);
    });
    return matching;
  }

  String _resolveGradeForScore(double score) {
    final scales = _scalesForCurrentClassLevel();
    if (scales.isNotEmpty) {
      for (final g in scales) {
        final minS = double.tryParse(g['min_score']?.toString() ?? '') ?? 0.0;
        final maxS = double.tryParse(g['max_score']?.toString() ?? '') ?? 100.0;
        if (score >= minS && score <= maxS) {
          final label = (g['grade_label'] ?? '').toString().trim();
          if (label.isNotEmpty) return label;
        }
      }
      for (final g in scales) {
        final minS = double.tryParse(g['min_score']?.toString() ?? '') ?? 0.0;
        if (score >= minS) {
          final label = (g['grade_label'] ?? '').toString().trim();
          if (label.isNotEmpty) return label;
        }
      }
      final fallback = (scales.last['grade_label'] ?? '').toString().trim();
      if (fallback.isNotEmpty) return fallback;
    }

    if (score >= 80) return 'A';
    if (score >= 65) return 'B';
    if (score >= 50) return 'C';
    if (score >= 35) return 'D';
    return 'E';
  }

  Future<void> _loadInitialFilters() async {
    final prefs = await SharedPreferences.getInstance();
    final db = await LocalDatabase.instance.database;

    final userId = prefs.getString('user_id') ?? '';
    final userName = prefs.getString('user_name') ??
        prefs.getString('staff_name') ??
        prefs.getString('full_name') ??
        '';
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
    final subjectsRaw = await db.query(
      'subjects',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [prefSchoolId] : null,
      orderBy: 'name ASC',
    );
    final gradingScales = await db.query(
      'grading_scales',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [prefSchoolId] : null,
      orderBy: 'min_score DESC',
    );
    final terms = await db.query(
      'terms',
      where: hasSchool ? 'school_id = ? AND is_current = 1' : 'is_current = 1',
      whereArgs: hasSchool ? [prefSchoolId] : null,
    );
    final currentTermId = terms.isNotEmpty ? terms.first['id'].toString() : '';

    var examSets = await db.query(
      'exam_sets',
      where: hasSchool && currentTermId.isNotEmpty
          ? 'school_id = ? AND term_id = ?'
          : (hasSchool
              ? 'school_id = ?'
              : (currentTermId.isNotEmpty ? 'term_id = ?' : null)),
      whereArgs: hasSchool && currentTermId.isNotEmpty
          ? [prefSchoolId, currentTermId]
          : (hasSchool
              ? [prefSchoolId]
              : (currentTermId.isNotEmpty ? [currentTermId] : null)),
    );
    if (examSets.isEmpty && hasSchool) {
      examSets = await db.query(
        'exam_sets',
        where: 'school_id = ?',
        whereArgs: [prefSchoolId],
      );
    }

    final allocations = await db.query(
      'teacher_subject_allocations',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [prefSchoolId] : null,
    );
    final staffUsers = await db.query(
      'staff_users',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [prefSchoolId] : null,
    );

    String? initialClassId =
        classes.isNotEmpty ? classes.first['id'] as String : null;
    String? initialSubjectId =
        subjectsRaw.isNotEmpty ? subjectsRaw.first['id'] as String : null;

    if (userRole == 'teacher' && userId.isNotEmpty) {
      final myAllocs = allocations
          .where((a) => a['teacher_id']?.toString() == userId)
          .toList();
      if (myAllocs.isNotEmpty) {
        final allocClass = myAllocs.first['class_id']?.toString();
        final allocSub = myAllocs.first['subject_id']?.toString();
        if (allocClass != null && classes.any((c) => c['id'] == allocClass)) {
          initialClassId = allocClass;
        }
        if (allocSub != null && subjectsRaw.any((s) => s['id'] == allocSub)) {
          initialSubjectId = allocSub;
        }
      }
    }

    final resolvedSchoolId = hasSchool
        ? prefSchoolId
        : (classes.isNotEmpty
            ? (classes.first['school_id'] ?? 'default_school').toString()
            : 'default_school');

    if (!mounted) return;
    setState(() {
      _loggedInUserId = userId;
      _loggedInUserName = userName;
      _loggedInUserRole = userRole;
      _schoolId = resolvedSchoolId;
      _classes = classes;
      _streams = streams;
      _subjects = subjectsRaw;
      _examSets = examSets;
      _gradingScales = gradingScales;
      _allocations = allocations;
      _staffNamesById = {
        for (final u in staffUsers) u['id'].toString(): u['full_name'].toString(),
      };
      _streamNamesById = {
        for (final st in streams)
          st['id'].toString(): (st['name'] ?? '').toString(),
      };

      _selectedClassId = initialClassId;
      _selectedStreamId = null;
      _selectedSubjectId = initialSubjectId;
      if (examSets.isNotEmpty) {
        _selectedExamSetId = examSets.first['id'] as String;
        _currentTermId =
            (examSets.first['term_id'] ?? currentTermId).toString();
      } else if (currentTermId.isNotEmpty) {
        _currentTermId = currentTermId;
      }
    });

    await _loadStudentsAndExistingMarks();
  }

  Future<void> _loadStudentsAndExistingMarks() async {
    if (_selectedClassId == null ||
        _selectedSubjectId == null ||
        _selectedExamSetId == null) {
      return;
    }
    final db = await LocalDatabase.instance.database;

    final rawStudents = await db.query(
      'students',
      where: _schoolId.isNotEmpty
          ? 'school_id = ? AND current_class_id = ?'
          : 'current_class_id = ?',
      whereArgs: _schoolId.isNotEmpty
          ? [_schoolId, _selectedClassId]
          : [_selectedClassId],
      orderBy: 'last_name ASC, first_name ASC',
    );
    final students = rawStudents
        .where((s) =>
            (s['status'] ?? 'active').toString().toLowerCase() == 'active')
        .toList();

    final existingMarks = await db.query(
      'marks',
      where: _schoolId.isNotEmpty
          ? 'school_id = ? AND subject_id = ? AND exam_set_id = ?'
          : 'subject_id = ? AND exam_set_id = ?',
      whereArgs: _schoolId.isNotEmpty
          ? [_schoolId, _selectedSubjectId, _selectedExamSetId]
          : [_selectedSubjectId, _selectedExamSetId],
    );

    final marksByStudent = {
      for (final m in existingMarks) m['student_id'] as String: m,
    };

    _clearControllers();

    for (final s in students) {
      final sid = s['id'] as String;
      final existing = marksByStudent[sid];
      _lockedMap[sid] = (existing?['is_locked'] ?? 0) == 1;

      _aoi1Controllers[sid] = TextEditingController(
        text: existing?['aoi_1'] != null ? existing!['aoi_1'].toString() : '',
      );
      _aoi2Controllers[sid] = TextEditingController(
        text: existing?['aoi_2'] != null ? existing!['aoi_2'].toString() : '',
      );
      _aoi3Controllers[sid] = TextEditingController(
        text: existing?['aoi_3'] != null ? existing!['aoi_3'].toString() : '',
      );
      _eotControllers[sid] = TextEditingController(
        text: existing?['eot_score'] != null
            ? existing!['eot_score'].toString()
            : '',
      );
      final comment = existing?['teacher_comment']?.toString() ?? '';
      _commentControllers[sid] = TextEditingController(text: comment);
      if (comment.isNotEmpty) _expandedCommentIds.add(sid);
    }

    if (!mounted) return;
    setState(() {
      _students = students;
    });
  }

  Map<String, dynamic> _computeNcdcMetrics(String studentId) {
    final aoi1Raw =
        double.tryParse(_aoi1Controllers[studentId]?.text.trim() ?? '');
    final aoi2Raw =
        double.tryParse(_aoi2Controllers[studentId]?.text.trim() ?? '');
    final aoi3Raw =
        double.tryParse(_aoi3Controllers[studentId]?.text.trim() ?? '');
    final eotRaw =
        double.tryParse(_eotControllers[studentId]?.text.trim() ?? '');

    final validAois = [
      if (aoi1Raw != null) aoi1Raw.clamp(0.0, 3.0),
      if (aoi2Raw != null) aoi2Raw.clamp(0.0, 3.0),
      if (aoi3Raw != null) aoi3Raw.clamp(0.0, 3.0),
    ];

    final avgAoiOutOf3 = validAois.isEmpty
        ? 0.0
        : validAois.reduce((a, b) => a + b) / validAois.length;

    final aoi20 = (avgAoiOutOf3 / 3.0) * 20.0;
    final clampedEot = (eotRaw ?? 0.0).clamp(0.0, 80.0);
    final total100 = (aoi20 + clampedEot).clamp(0.0, 100.0);
    final grade = _resolveGradeForScore(total100);
    final identifier = total100 >= 80 ? '3' : (total100 >= 50 ? '2' : '1');

    return {
      'aoi1': aoi1Raw?.clamp(0.0, 3.0),
      'aoi2': aoi2Raw?.clamp(0.0, 3.0),
      'aoi3': aoi3Raw?.clamp(0.0, 3.0),
      'aoiCount': validAois.length,
      'avgBefore20': avgAoiOutOf3,
      'aoi20': aoi20,
      'eot': clampedEot,
      'total': total100,
      'grade': grade,
      'identifier': identifier,
      'hasInput': validAois.isNotEmpty ||
          (_eotControllers[studentId]?.text.trim().isNotEmpty ?? false),
    };
  }

  Future<void> _saveAllMarks() async {
    if (_selectedSubjectId == null || _selectedExamSetId == null) return;

    final singleAoiLearners = <String>[];
    for (final s in _students) {
      final sid = s['id'].toString();
      if (_lockedMap[sid] == true) continue;
      final calc = _computeNcdcMetrics(sid);
      if (calc['hasInput'] == true && (calc['aoiCount'] as int) < 2) {
        singleAoiLearners.add(
          '${s['first_name']} ${s['last_name']} (${calc['aoiCount']} AoI)',
        );
      }
    }

    if (singleAoiLearners.isNotEmpty) {
      final confirmedMissed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Fewer Than 2 AoIs',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: SkulColors.navy,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          content: SkulDialogBody(
            desktopWidth: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'NCDC CBC guidelines require at least 2 Activities of Integration (AoI 1 & AoI 2) unless a learner missed an activity:',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 10),
                Container(
                  constraints: const BoxConstraints(maxHeight: 160),
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: singleAoiLearners
                          .map((name) => Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Text(
                                  '• $name',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Confirm these learners missed the remaining AoI(s) and save with available scores?',
                  style: TextStyle(fontSize: 12.5),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Go Back'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: SkulColors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm & Save'),
            ),
          ],
        ),
      );

      if (confirmedMissed != true) return;
    }

    setState(() => _isSaving = true);

    try {
      final db = await LocalDatabase.instance.database;
      final selectedExam = _examSets.firstWhere(
        (e) => e['id'] == _selectedExamSetId,
        orElse: () => {'term_id': _currentTermId, 'school_id': _schoolId},
      );
      final termId = (selectedExam['term_id'] ?? _currentTermId).toString();
      final nowIso = DateTime.now().toIso8601String();
      final recorderName = _allocatedTeacherNameForSelection ?? _loggedInUserName;

      int savedCount = 0;
      for (final s in _students) {
        final sid = s['id'] as String;
        if (_lockedMap[sid] == true) continue;

        final calc = _computeNcdcMetrics(sid);
        if (calc['hasInput'] != true) continue;

        if (calc['aoi1'] != null) {
          _aoi1Controllers[sid]?.text = _formatScore(calc['aoi1'] as double);
        }
        if (calc['aoi2'] != null) {
          _aoi2Controllers[sid]?.text = _formatScore(calc['aoi2'] as double);
        }
        if (calc['aoi3'] != null) {
          _aoi3Controllers[sid]?.text = _formatScore(calc['aoi3'] as double);
        }
        if (_eotControllers[sid]?.text.trim().isNotEmpty ?? false) {
          _eotControllers[sid]?.text = _formatScore(calc['eot'] as double);
        }

        final studentSchoolId = (s['school_id'] ?? _schoolId).toString();

        final existing = await db.query(
          'marks',
          where: 'student_id = ? AND subject_id = ? AND exam_set_id = ?',
          whereArgs: [sid, _selectedSubjectId, _selectedExamSetId],
        );

        final row = <String, dynamic>{
          'school_id': studentSchoolId,
          'student_id': sid,
          'subject_id': _selectedSubjectId,
          'exam_set_id': _selectedExamSetId,
          'term_id': termId,
          'aoi_1': calc['aoi1'],
          'aoi_2': calc['aoi2'],
          'aoi_3': calc['aoi3'],
          'eot_score': calc['eot'],
          'score': calc['total'],
          'grade': calc['grade'],
          'teacher_comment': _commentControllers[sid]?.text.trim() ?? '',
          if (recorderName.isNotEmpty) 'entered_by': recorderName,
          'is_synced': 0,
          'updated_at': nowIso,
        };

        if (existing.isNotEmpty) {
          await db.update(
            'marks',
            row,
            where: 'id = ?',
            whereArgs: [existing.first['id']],
          );
        } else {
          row['id'] = const Uuid().v4();
          await db.insert(
            'marks',
            row,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        savedCount++;
      }

      widget.onMarksSaved?.call();

      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Saved marks for $savedCount learner(s)!'),
            backgroundColor: SkulColors.teal,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // =========================================================================
  // EXCEL / CSV / PDF MARKSHEET UPLOAD & AUTO-FILL ENGINE
  // =========================================================================

  String _formatScore(double v) {
    if ((v - v.roundToDouble()).abs() < 0.001) {
      return v.round().toString();
    }
    final oneDec = double.parse(v.toStringAsFixed(1));
    if ((v - oneDec).abs() < 0.001) {
      return v.toStringAsFixed(1);
    }
    return v.toStringAsFixed(2);
  }

  String _normCode(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  String _normName(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  double? _parseNum(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().replaceAll('%', '').replaceAll(',', '');
    if (cleaned.isEmpty ||
        cleaned == '-' ||
        cleaned.toLowerCase() == 'miss') {
      return null;
    }
    return double.tryParse(cleaned);
  }

  double? _parseAoi(String? raw) {
    final val = _parseNum(raw);
    if (val == null || val < 0 || val > 3.0) return null;
    return val;
  }

  double? _parseEotRaw(String? raw) {
    final val = _parseNum(raw);
    if (val == null || val < 0 || val > 100.0) return null;
    return val;
  }

  String _excelCellText(xl.Data? cell) {
    final v = cell?.value;
    if (v == null) return '';
    if (v is xl.IntCellValue) return v.value.toString();
    if (v is xl.DoubleCellValue) return v.value.toString();
    if (v is xl.FormulaCellValue) return v.formula.toString();
    if (v is xl.TextCellValue) {
      final dynamic raw = v.value;
      if (raw is String) return raw.trim();
      try {
        final plain = raw.toPlainText();
        if (plain is String) return plain.trim();
      } catch (_) {}
      return raw.toString().trim();
    }
    return v.toString().trim();
  }

  List<List<String>> _parseCsvRows(String content) {
    final clean = content.replaceFirst('\uFEFF', '');
    final firstLine = clean.split(RegExp(r'\r?\n')).firstWhere(
          (l) => l.trim().isNotEmpty,
          orElse: () => '',
        );
    final commaCount = ','.allMatches(firstLine).length;
    final semiCount = ';'.allMatches(firstLine).length;
    final tabCount = '\t'.allMatches(firstLine).length;
    String sep = ',';
    if (tabCount > commaCount && tabCount >= semiCount) {
      sep = '\t';
    } else if (semiCount > commaCount) {
      sep = ';';
    }

    final rows = <List<String>>[];
    var currentRow = <String>[];
    final currentCell = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < clean.length; i++) {
      final ch = clean[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < clean.length && clean[i + 1] == '"') {
          currentCell.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (!inQuotes && ch == sep) {
        currentRow.add(currentCell.toString().trim());
        currentCell.clear();
      } else if (!inQuotes && (ch == '\n' || ch == '\r')) {
        if (ch == '\r' && i + 1 < clean.length && clean[i + 1] == '\n') {
          i++;
        }
        currentRow.add(currentCell.toString().trim());
        currentCell.clear();
        if (currentRow.any((c) => c.isNotEmpty)) {
          rows.add(currentRow);
        }
        currentRow = [];
      } else {
        currentCell.write(ch);
      }
    }
    currentRow.add(currentCell.toString().trim());
    if (currentRow.any((c) => c.isNotEmpty)) {
      rows.add(currentRow);
    }
    return rows;
  }

  List<List<String>> _extractPdfTableRows(Uint8List bytes) {
    final sfpdf.PdfDocument doc = sfpdf.PdfDocument(inputBytes: bytes);
    try {
      final sfpdf.PdfTextExtractor extractor = sfpdf.PdfTextExtractor(doc);
      final List<sfpdf.TextLine> lines = extractor.extractTextLines();
      if (lines.isEmpty) return [];

      lines.sort((a, b) {
        final pageCmp = a.pageIndex.compareTo(b.pageIndex);
        if (pageCmp != 0) return pageCmp;
        final topCmp = a.bounds.top.compareTo(b.bounds.top);
        if (topCmp != 0) return topCmp;
        return a.bounds.left.compareTo(b.bounds.left);
      });

      final groupedRows = <List<sfpdf.TextLine>>[];
      for (final line in lines) {
        if (line.text.trim().isEmpty) continue;
        if (groupedRows.isEmpty) {
          groupedRows.add([line]);
          continue;
        }
        final lastRow = groupedRows.last;
        final anchor = lastRow.first;
        if (anchor.pageIndex == line.pageIndex &&
            (line.bounds.top - anchor.bounds.top).abs() <= 6.5) {
          lastRow.add(line);
        } else {
          groupedRows.add([line]);
        }
      }

      final tableRows = <List<String>>[];
      for (final rowLines in groupedRows) {
        rowLines.sort((a, b) => a.bounds.left.compareTo(b.bounds.left));
        if (rowLines.length == 1) {
          final raw = rowLines.first.text.trim();
          final splitMultiSpace = raw
              .split(RegExp(r'\t|\s{2,}'))
              .map((s) => s.trim())
              .where((s) => s.isNotEmpty)
              .toList();
          tableRows.add(splitMultiSpace.length > 1 ? splitMultiSpace : [raw]);
        } else {
          final mergedCells = <String>[];
          double? prevRight;
          for (final frag in rowLines) {
            final t = frag.text.trim();
            if (t.isEmpty) continue;
            if (prevRight != null &&
                (frag.bounds.left - prevRight) <= 4.0 &&
                mergedCells.isNotEmpty) {
              mergedCells[mergedCells.length - 1] = '${mergedCells.last} $t';
            } else {
              mergedCells.add(t);
            }
            prevRight = frag.bounds.right;
          }
          if (mergedCells.isNotEmpty) tableRows.add(mergedCells);
        }
      }
      return tableRows;
    } finally {
      doc.dispose();
    }
  }

  Map<String, int> _detectHeaderColumns(List<String> row) {
    final map = <String, int>{};
    for (int i = 0; i < row.length; i++) {
      final h = _normName(row[i]);
      if (h.isEmpty) continue;

      if ((h.contains('lin') ||
              h.contains('reg') ||
              h.contains('adm') ||
              h == 'student id' ||
              h == 'id no') &&
          !map.containsKey('reg')) {
        map['reg'] = i;
      } else if ((h.contains('first name') || h == 'firstname') &&
          !map.containsKey('firstName')) {
        map['firstName'] = i;
      } else if ((h.contains('last name') ||
              h == 'lastname' ||
              h.contains('surname')) &&
          !map.containsKey('lastName')) {
        map['lastName'] = i;
      } else if ((h.contains('learner') ||
              h.contains('student') ||
              h.contains('pupil') ||
              h.contains('candidate') ||
              h == 'name' ||
              h == 'full name') &&
          !map.containsKey('name')) {
        map['name'] = i;
      } else if ((h == 'aoi 1' ||
              h == 'aoi1' ||
              h.startsWith('aoi 1 ') ||
              h.contains('activity 1') ||
              h == 'act 1' ||
              h == 'a1') &&
          !map.containsKey('aoi1')) {
        map['aoi1'] = i;
      } else if ((h == 'aoi 2' ||
              h == 'aoi2' ||
              h.startsWith('aoi 2 ') ||
              h.contains('activity 2') ||
              h == 'act 2' ||
              h == 'a2') &&
          !map.containsKey('aoi2')) {
        map['aoi2'] = i;
      } else if ((h == 'aoi 3' ||
              h == 'aoi3' ||
              h.startsWith('aoi 3 ') ||
              h.contains('activity 3') ||
              h == 'act 3' ||
              h == 'a3') &&
          !map.containsKey('aoi3')) {
        map['aoi3'] = i;
      } else if ((h == 'eot' ||
              h.startsWith('eot ') ||
              h.contains('eot score') ||
              h.contains('end of term') ||
              h.contains('summative') ||
              h == 'exam' ||
              h == 'exam score') &&
          !map.containsKey('eot')) {
        map['eot'] = i;
      } else if ((h.contains('comment') ||
              h.contains('remark') ||
              h.contains('descriptor')) &&
          !map.containsKey('comment')) {
        map['comment'] = i;
      }
    }
    return map;
  }

  Map<String, dynamic>? _matchStudentFromFields({
    String? regText,
    String? nameText,
    String? fullRowText,
  }) {
    final regClean = _normCode(regText ?? '');
    if (regClean.length >= 2) {
      for (final s in _students) {
        final sReg = _normCode((s['registration_no'] ?? '').toString());
        if (sReg.isNotEmpty && sReg == regClean) return s;
      }
    }

    if ((fullRowText ?? '').isNotEmpty) {
      final rowLower = fullRowText!.toLowerCase();
      for (final s in _students) {
        final rawReg =
            (s['registration_no'] ?? '').toString().trim().toLowerCase();
        if (rawReg.length >= 3 && rowLower.contains(rawReg)) {
          return s;
        }
      }
    }

    final nameClean = _normName(nameText ?? '');
    if (nameClean.length >= 3) {
      for (final s in _students) {
        final first = (s['first_name'] ?? '').toString().trim();
        final last = (s['last_name'] ?? '').toString().trim();
        final fl = _normName('$first $last');
        final lf = _normName('$last $first');
        if (nameClean == fl || nameClean == lf) return s;
      }

      final inputTokens =
          nameClean.split(' ').where((t) => t.length >= 2).toSet();
      if (inputTokens.length >= 2) {
        final candidates = <Map<String, dynamic>>[];
        for (final s in _students) {
          final fl = _normName('${s['first_name']} ${s['last_name']}');
          final studentTokens =
              fl.split(' ').where((t) => t.length >= 2).toSet();
          if (studentTokens.isEmpty) continue;
          if (inputTokens.containsAll(studentTokens) ||
              studentTokens.containsAll(inputTokens)) {
            candidates.add(s);
          }
        }
        if (candidates.length == 1) return candidates.first;
      }
    }

    if ((fullRowText ?? '').isNotEmpty) {
      final rowNorm = ' ${_normName(fullRowText!)} ';
      final candidates = <Map<String, dynamic>>[];
      for (final s in _students) {
        final first = (s['first_name'] ?? '').toString().trim();
        final last = (s['last_name'] ?? '').toString().trim();
        final fl = _normName('$first $last');
        final lf = _normName('$last $first');
        if ((fl.length >= 4 && rowNorm.contains(' $fl ')) ||
            (lf.length >= 4 && rowNorm.contains(' $lf '))) {
          candidates.add(s);
        }
      }
      if (candidates.length == 1) return candidates.first;
    }

    return null;
  }

  _ImportResult _mapRowsToStudents(List<List<String>> rawRows) {
    int headerIndex = -1;
    Map<String, int> headerCols = {};
    final scanLimit = math.min(rawRows.length, 15);
    for (int i = 0; i < scanLimit; i++) {
      final detected = _detectHeaderColumns(rawRows[i]);
      final hasIdentity = detected.containsKey('reg') ||
          detected.containsKey('name') ||
          (detected.containsKey('firstName') &&
              detected.containsKey('lastName'));
      final hasMarks = detected.containsKey('aoi1') ||
          detected.containsKey('aoi2') ||
          detected.containsKey('aoi3') ||
          detected.containsKey('eot');
      if (hasIdentity && hasMarks) {
        headerIndex = i;
        headerCols = detected;
        break;
      }
    }

    final startRow = headerIndex >= 0 ? headerIndex + 1 : 0;
    final matchedByStudent = <String, _ParsedMarkRow>{};
    final unmatchedRows = <String>[];
    bool detectedOver80 = false;

    for (int r = startRow; r < rawRows.length; r++) {
      final row = rawRows[r];
      if (row.every((c) => c.trim().isEmpty)) continue;

      final fullRowText = row.join(' ').trim();
      String? regCell;
      String? nameCell;

      if (headerIndex >= 0) {
        if (headerCols.containsKey('reg') && headerCols['reg']! < row.length) {
          regCell = row[headerCols['reg']!];
        }
        if (headerCols.containsKey('name') &&
            headerCols['name']! < row.length) {
          nameCell = row[headerCols['name']!];
        } else if (headerCols.containsKey('firstName') &&
            headerCols.containsKey('lastName') &&
            headerCols['firstName']! < row.length &&
            headerCols['lastName']! < row.length) {
          nameCell =
              '${row[headerCols['firstName']!]} ${row[headerCols['lastName']!]}';
        }
      }

      final student = _matchStudentFromFields(
        regText: regCell,
        nameText: nameCell,
        fullRowText: fullRowText,
      );

      double? aoi1;
      double? aoi2;
      double? aoi3;
      double? rawEot;
      String comment = '';

      if (headerIndex >= 0 && row.length >= 2) {
        if (headerCols.containsKey('aoi1') &&
            headerCols['aoi1']! < row.length) {
          aoi1 = _parseAoi(row[headerCols['aoi1']!]);
        }
        if (headerCols.containsKey('aoi2') &&
            headerCols['aoi2']! < row.length) {
          aoi2 = _parseAoi(row[headerCols['aoi2']!]);
        }
        if (headerCols.containsKey('aoi3') &&
            headerCols['aoi3']! < row.length) {
          aoi3 = _parseAoi(row[headerCols['aoi3']!]);
        }
        if (headerCols.containsKey('eot') && headerCols['eot']! < row.length) {
          rawEot = _parseEotRaw(row[headerCols['eot']!]);
        }
        if (headerCols.containsKey('comment') &&
            headerCols['comment']! < row.length) {
          comment = row[headerCols['comment']!].trim();
        }
      } else {
        final tokens = row.length > 1
            ? row
            : fullRowText
                .split(RegExp(r'\s+'))
                .where((t) => t.isNotEmpty)
                .toList();
        final nums = <double>[];
        final textTail = <String>[];
        bool passedFirstNameMatch = false;

        for (int idx = 0; idx < tokens.length; idx++) {
          final tok = tokens[idx].trim();
          final parsed = _parseNum(tok);
          if (idx == 0 && parsed != null && parsed == (r + 1).toDouble()) {
            continue;
          }
          if (parsed != null && parsed >= 0 && parsed <= 100) {
            nums.add(parsed);
            passedFirstNameMatch = true;
          } else if (passedFirstNameMatch &&
              tok.length > 2 &&
              !RegExp(r'^[A-E]$').hasMatch(tok)) {
            textTail.add(tok);
          }
        }

        if (nums.length >= 4) {
          aoi1 = nums[0] <= 3.0 ? nums[0] : null;
          aoi2 = nums[1] <= 3.0 ? nums[1] : null;
          aoi3 = nums[2] <= 3.0 ? nums[2] : null;
          rawEot = nums[3];
        } else if (nums.length == 3) {
          aoi1 = nums[0] <= 3.0 ? nums[0] : null;
          aoi2 = nums[1] <= 3.0 ? nums[1] : null;
          rawEot = nums[2];
        } else if (nums.length == 2) {
          aoi1 = nums[0] <= 3.0 ? nums[0] : null;
          rawEot = nums[1];
        } else if (nums.length == 1) {
          if (nums[0] <= 3.0) {
            aoi1 = nums[0];
          } else {
            rawEot = nums[0];
          }
        }
        if (textTail.isNotEmpty) {
          comment = textTail.join(' ');
        }
      }

      if (rawEot != null && rawEot > 80.0) {
        detectedOver80 = true;
      }

      final hasScores =
          aoi1 != null || aoi2 != null || aoi3 != null || rawEot != null;
      if (student == null) {
        if (hasScores &&
            (nameCell != null || regCell != null || row.length >= 3)) {
          final label = [
            if ((regCell ?? '').trim().isNotEmpty) regCell!.trim(),
            if ((nameCell ?? '').trim().isNotEmpty) nameCell!.trim(),
          ].join(' - ');
          unmatchedRows.add(
            'Row ${r + 1}: ${label.isNotEmpty ? label : fullRowText}',
          );
        }
        continue;
      }

      if (!hasScores && comment.isEmpty) continue;

      final sid = student['id'].toString();
      matchedByStudent[sid] = _ParsedMarkRow(
        sourceRowNumber: r + 1,
        rawLabel: nameCell ?? regCell ?? fullRowText,
        matchedStudentId: sid,
        matchedStudentName: '${student['first_name']} ${student['last_name']}',
        matchedRegNo: (student['registration_no'] ?? '').toString(),
        aoi1: aoi1,
        aoi2: aoi2,
        aoi3: aoi3,
        rawEot: rawEot,
        comment: comment,
        isLocked: _lockedMap[sid] == true,
      );
    }

    return _ImportResult(
      matchedRows: matchedByStudent.values.toList(),
      unmatchedRows: unmatchedRows,
      suggestedEotOutOf100: detectedOver80,
    );
  }

  Future<void> _importMarksFromFile() async {
    if (_students.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select a class with active learners before uploading marks.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isImporting = true);
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx', 'csv', 'pdf'],
      );
      if (pickedFiles.isEmpty) return;

      final picked = pickedFiles.single;
      final Uint8List bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not read the selected file.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      final ext = p.extension(picked.name).toLowerCase();
      var rawRows = <List<String>>[];

      if (ext == '.xlsx') {
        final workbook = xl.Excel.decodeBytes(bytes);
        if (workbook.tables.isEmpty) {
          throw Exception('This Excel workbook contains no sheets.');
        }
        xl.Sheet? targetSheet;
        for (final sheet in workbook.tables.values) {
          if (sheet.rows.isNotEmpty) {
            targetSheet = sheet;
            break;
          }
        }
        if (targetSheet == null) {
          throw Exception('The Excel sheet is empty.');
        }
        rawRows = targetSheet.rows
            .map((row) => row.map(_excelCellText).toList())
            .where((r) => r.any((c) => c.isNotEmpty))
            .toList();
      } else if (ext == '.csv') {
        final text = utf8.decode(bytes, allowMalformed: true);
        rawRows = _parseCsvRows(text);
      } else if (ext == '.pdf') {
        rawRows = _extractPdfTableRows(bytes);
      } else {
        throw Exception(
          'Unsupported file type "$ext". Please upload .xlsx, .csv, or .pdf.',
        );
      }

      if (rawRows.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No readable table rows were found inside that file.',
            ),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final parsed = _mapRowsToStudents(rawRows);
      if (!mounted) return;

      if (parsed.matchedRows.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No learners in the current class matched rows in "${picked.name}".',
            ),
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 5),
          ),
        );
        return;
      }

      final approval = await showDialog<_ImportApplyOptions>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _MarksImportPreviewDialog(
          fileName: picked.name,
          importResult: parsed,
          formatScore: _formatScore,
        ),
      );

      if (approval == null || !mounted) return;

      int appliedCount = 0;
      for (final item in parsed.matchedRows) {
        final sid = item.matchedStudentId;
        if (sid == null || item.isLocked) continue;

        bool touched = false;
        void applyField(TextEditingController? ctrl, String newVal) {
          if (ctrl == null || newVal.isEmpty) return;
          if (!approval.overwriteExisting && ctrl.text.trim().isNotEmpty) return;
          ctrl.text = newVal;
          touched = true;
        }

        if (item.aoi1 != null) {
          applyField(
            _aoi1Controllers[sid],
            _formatScore(item.aoi1!.clamp(0.0, 3.0)),
          );
        }
        if (item.aoi2 != null) {
          applyField(
            _aoi2Controllers[sid],
            _formatScore(item.aoi2!.clamp(0.0, 3.0)),
          );
        }
        if (item.aoi3 != null) {
          applyField(
            _aoi3Controllers[sid],
            _formatScore(item.aoi3!.clamp(0.0, 3.0)),
          );
        }
        if (item.rawEot != null) {
          final scaledEot = approval.eotIsOutOf100
              ? (item.rawEot! * 0.8).clamp(0.0, 80.0)
              : item.rawEot!.clamp(0.0, 80.0);
          applyField(_eotControllers[sid], _formatScore(scaledEot));
        }
        if (item.comment.isNotEmpty) {
          applyField(_commentControllers[sid], item.comment);
          _expandedCommentIds.add(sid);
        }
        if (touched) appliedCount++;
      }

      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Auto-filled $appliedCount learner(s) from "${picked.name}". Review & Save.',
          ),
          backgroundColor: SkulColors.teal,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Upload error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<Directory> _resolveExportDir() async {
    Directory? baseDir;
    if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.trim().isNotEmpty) {
        baseDir = Directory(p.join(userProfile.trim(), 'Documents'));
      }
    } else if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        baseDir = Directory(p.join(home.trim(), 'Documents'));
      }
    }
    if (baseDir == null || !await baseDir.exists()) {
      baseDir = Directory(await getDatabasesPath());
    }
    final exportDir = Directory(p.join(baseDir.path, 'SkulEdu_Exports'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    return exportDir;
  }

  String _safeCsvCell(dynamic raw) {
    var s = (raw ?? '').toString();
    if (s.isNotEmpty &&
        (s.startsWith('=') ||
            s.startsWith('+') ||
            s.startsWith('-') ||
            s.startsWith('@') ||
            s.startsWith('\t') ||
            s.startsWith('\r'))) {
      s = "'$s";
    }
    return '"${s.replaceAll('"', '""')}"';
  }

  Future<void> _exportMarksheetCsv() async {
    if (_students.isEmpty) return;

    try {
      final branding = await SchoolBranding.load();
      final exportDir = await _resolveExportDir();

      final className = _classes.firstWhere(
        (c) => c['id'] == _selectedClassId,
        orElse: () => {'name': 'Class'},
      )['name'];
      final streamSuffix = (_selectedStreamId != null &&
              _streamNamesById.containsKey(_selectedStreamId))
          ? '_${_streamNamesById[_selectedStreamId]}'
          : '';
      final subjectName = _subjects.firstWhere(
        (s) => s['id'] == _selectedSubjectId,
        orElse: () => {'name': 'Subject'},
      )['name'];

      final exportStudents = _students.where((s) {
        if (_selectedStreamId != null &&
            s['current_stream_id']?.toString() != _selectedStreamId) {
          return false;
        }
        return true;
      }).toList();

      final buffer = StringBuffer();
      buffer.writeln(
        'LIN / Reg No,Learner Name,AoI 1 (0-3),AoI 2 (0-3),AoI 3 (0-3),Avg Before 20% (0-3),AoI (20%),EoT (0-80),Total %,Identifier,Grade,Comment',
      );

      for (final s in exportStudents) {
        final sid = s['id'].toString();
        final calc = _computeNcdcMetrics(sid);
        final row = [
          s['registration_no'] ?? '',
          '${s['first_name']} ${s['last_name']}',
          calc['aoi1']?.toString() ?? '',
          calc['aoi2']?.toString() ?? '',
          calc['aoi3']?.toString() ?? '',
          (calc['avgBefore20'] as double).toStringAsFixed(2),
          (calc['aoi20'] as double).toStringAsFixed(1),
          calc['hasInput'] == true
              ? (calc['eot'] as double).toStringAsFixed(1)
              : '',
          calc['hasInput'] == true
              ? (calc['total'] as double).toStringAsFixed(0)
              : '',
          calc['hasInput'] == true ? calc['identifier'] : '',
          calc['hasInput'] == true ? calc['grade'] : '',
          _commentControllers[sid]?.text.trim() ?? '',
        ].map(_safeCsvCell).join(',');
        buffer.writeln(row);
      }

      final cleanSchool =
          branding.schoolName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final filePath = p.join(
        exportDir.path,
        '${cleanSchool}_$className${streamSuffix}_${subjectName}_$stamp.csv',
      );
      await File(filePath).writeAsString(buffer.toString());

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Marksheet exported to: $filePath'),
          backgroundColor: SkulColors.teal,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export error: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Widget _buildScoreCardMobile({
    required Map<String, dynamic> student,
    required int index,
    required TextInputFormatter decimalFormatter,
  }) {
    final sid = student['id'] as String;
    final isLocked = _lockedMap[sid] == true;
    final calc = _computeNcdcMetrics(sid);
    final aoiCount = calc['aoiCount'] as int;
    final hasInput = calc['hasInput'] == true;
    final streamName =
        _streamNamesById[student['current_stream_id']?.toString() ?? ''];
    final commentOpen = _expandedCommentIds.contains(sid);

    final totalVal = calc['total'] as double;
    final badgeColor = !hasInput
        ? SkulColors.textMuted
        : (totalVal >= 80
            ? SkulColors.success
            : (totalVal >= 50 ? const Color(0xFF0284C7) : SkulColors.warning));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isLocked ? const Color(0xFFFEF2F2) : Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isLocked ? const Color(0xFFFECACA) : SkulColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: SkulColors.navy.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(
                    fontSize: 11,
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
                      '${student['first_name']} ${student['last_name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: SkulColors.navy,
                      ),
                    ),
                    Text(
                      streamName != null && streamName.isNotEmpty
                          ? '${student['registration_no'] ?? '-'} • $streamName'
                          : (student['registration_no'] ?? '-').toString(),
                      style: const TextStyle(
                        fontSize: 11,
                        color: SkulColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (isLocked)
                const SkulStatusTag(text: 'LOCKED', color: SkulColors.danger)
              else if (hasInput)
                SkulStatusTag(
                  text: '${totalVal.toStringAsFixed(0)}% • ${calc['grade']}',
                  color: badgeColor,
                )
              else
                const SkulStatusTag(text: '—', color: SkulColors.textMuted),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  enabled: !isLocked,
                  controller: _aoi1Controllers[sid],
                  inputFormatters: [decimalFormatter],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'AoI 1',
                    hintText: '0-3',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  enabled: !isLocked,
                  controller: _aoi2Controllers[sid],
                  inputFormatters: [decimalFormatter],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'AoI 2',
                    hintText: '0-3',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  enabled: !isLocked,
                  controller: _aoi3Controllers[sid],
                  inputFormatters: [decimalFormatter],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'AoI 3',
                    hintText: 'Opt',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 1,
                child: TextField(
                  enabled: !isLocked,
                  controller: _eotControllers[sid],
                  inputFormatters: [decimalFormatter],
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: SkulColors.navy,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'EoT /80',
                    hintText: '0-80',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'AoI 20%: ${(calc['aoi20'] as double).toStringAsFixed(1)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: SkulColors.teal,
                      ),
                    ),
                    Text(
                      'ID ${calc['identifier']}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: SkulColors.textSecondary,
                      ),
                    ),
                    if (hasInput && aoiCount < 2)
                      const SkulStatusTag(
                        text: '<2 AoI',
                        color: SkulColors.warning,
                      ),
                  ],
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 28),
                ),
                onPressed: () {
                  setState(() {
                    if (commentOpen) {
                      _expandedCommentIds.remove(sid);
                    } else {
                      _expandedCommentIds.add(sid);
                    }
                  });
                },
                icon: Icon(
                  commentOpen ? Icons.comment_rounded : Icons.add_comment_outlined,
                  size: 14,
                ),
                label: Text(
                  commentOpen ? 'Hide' : 'Comment',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
          if (commentOpen) ...[
            const SizedBox(height: 6),
            TextField(
              enabled: !isLocked,
              controller: _commentControllers[sid],
              decoration: const InputDecoration(
                hintText: 'Competency remark (optional)...',
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              ),
              style: const TextStyle(fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = SkulResponsive.isPhone(context);
    final outerPadding =
        widget.embedded ? (isPhone ? 12.0 : 16.0) : (isPhone ? 12.0 : 22.0);

    final classStreams = _streams
        .where((st) => st['class_id']?.toString() == _selectedClassId)
        .toList();
    final safeStreamId = (_selectedStreamId != null &&
            classStreams.any((st) => st['id'].toString() == _selectedStreamId))
        ? _selectedStreamId
        : null;

    final visibleStudents = _students.where((s) {
      if (safeStreamId != null &&
          s['current_stream_id']?.toString() != safeStreamId) {
        return false;
      }
      if (_learnerFilterQuery.isEmpty) return true;
      final name = '${s['first_name']} ${s['last_name']}'.toLowerCase();
      final lin = (s['registration_no'] ?? '').toString().toLowerCase();
      return name.contains(_learnerFilterQuery) ||
          lin.contains(_learnerFilterQuery);
    }).toList();

    final allocatedTeacher = _allocatedTeacherNameForSelection;
    final anyLocked = _lockedMap.values.any((locked) => locked);
    final activeLevelScales = _scalesForCurrentClassLevel();

    int enteredCount = 0;
    double scoreSum = 0;
    for (final s in visibleStudents) {
      final calc = _computeNcdcMetrics(s['id'].toString());
      if (calc['hasInput'] == true) {
        enteredCount++;
        scoreSum += (calc['total'] as double);
      }
    }
    final classMean = enteredCount > 0 ? (scoreSum / enteredCount) : 0.0;
    final decimalFormatter =
        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'));

    final selectorCard = SkulSectionCard(
      padding: EdgeInsets.all(isPhone ? 12 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ResponsiveFieldRow(
            breakpoint: 320,
            runSpacing: 10,
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey('class_$_selectedClassId'),
                initialValue: _classes.any((c) => c['id'] == _selectedClassId)
                    ? _selectedClassId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Class'),
                items: _classes
                    .map((c) => DropdownMenuItem(
                          value: c['id'] as String,
                          child: Text(
                            c['name'],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (val) {
                  setState(() {
                    _selectedClassId = val;
                    _selectedStreamId = null;
                  });
                  _loadStudentsAndExistingMarks();
                },
              ),
              if (classStreams.isNotEmpty)
                DropdownButtonFormField<String?>(
                  key: ValueKey('stream_${_selectedClassId}_$safeStreamId'),
                  initialValue: safeStreamId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Stream'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text(
                        'All Streams',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...classStreams.map((st) => DropdownMenuItem(
                          value: st['id'].toString(),
                          child: Text(
                            (st['name'] ?? '').toString(),
                            overflow: TextOverflow.ellipsis,
                          ),
                        )),
                  ],
                  onChanged: (val) => setState(() => _selectedStreamId = val),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ResponsiveFieldRow(
            breakpoint: 340,
            runSpacing: 10,
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey('subject_$_selectedSubjectId'),
                initialValue: _subjects.any((s) => s['id'] == _selectedSubjectId)
                    ? _selectedSubjectId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Subject'),
                items: _subjects.map((s) {
                  final sid = s['id'].toString();
                  final isMySubject = _loggedInUserRole == 'teacher' &&
                      _allocations.any((a) =>
                          a['class_id'] == _selectedClassId &&
                          a['subject_id'] == sid &&
                          a['teacher_id']?.toString() == _loggedInUserId);
                  return DropdownMenuItem(
                    value: sid,
                    child: Text(
                      isMySubject ? '★ ${s['name']}' : s['name'],
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  setState(() => _selectedSubjectId = val);
                  _loadStudentsAndExistingMarks();
                },
              ),
              DropdownButtonFormField<String>(
                key: ValueKey('exam_$_selectedExamSetId'),
                initialValue: _examSets.any((e) => e['id'] == _selectedExamSetId)
                    ? _selectedExamSetId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Exam Set'),
                items: _examSets
                    .map((e) => DropdownMenuItem(
                          value: e['id'] as String,
                          child: Text(
                            e['name'],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (val) {
                  setState(() => _selectedExamSetId = val);
                  _loadStudentsAndExistingMarks();
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: SkulColors.teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: (_students.isEmpty || _isImporting)
                    ? null
                    : _importMarksFromFile,
                icon: _isImporting
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.upload_file_rounded, size: 17),
                label: Text(
                  _isImporting
                      ? 'Reading...'
                      : (isPhone ? 'Upload File' : 'Upload Excel / PDF'),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _students.isEmpty ? null : _exportMarksheetCsv,
                icon: const Icon(Icons.download_rounded, size: 17),
                label: Text(isPhone ? 'CSV' : 'Export CSV'),
              ),
              if (!isPhone)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SkulColors.navy,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isSaving ? null : _saveAllMarks,
                  icon: const Icon(Icons.save_rounded, size: 17),
                  label: Text(_isSaving ? 'Saving...' : 'Save CBC Marks'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SkulStatusTag(
                text: 'Entered $enteredCount/${visibleStudents.length}',
                color: const Color(0xFF1D4ED8),
              ),
              SkulStatusTag(
                text: 'Mean ${classMean.toStringAsFixed(1)}%',
                color: const Color(0xFF7C3AED),
              ),
              SkulStatusTag(
                text: activeLevelScales.isNotEmpty
                    ? 'Custom Scale (${activeLevelScales.length})'
                    : 'NCDC A-E',
                color: SkulColors.teal,
              ),
              if (anyLocked)
                const SkulStatusTag(
                  text: 'MARKS LOCKED',
                  color: SkulColors.danger,
                ),
            ],
          ),
          if (allocatedTeacher != null || _loggedInUserName.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              allocatedTeacher != null
                  ? 'Subject Teacher: $allocatedTeacher'
                  : 'Recorded by: ${_loggedInUserName.isEmpty ? 'Staff' : _loggedInUserName}',
              style: const TextStyle(
                fontSize: 11.5,
                color: SkulColors.textMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );

    if (isPhone) {
      return Column(
        children: [
          Expanded(
            child: ListView(
              controller: _pageVerticalController,
              padding: EdgeInsets.fromLTRB(outerPadding, outerPadding, outerPadding, 16),
              children: [
                selectorCard,
                const SizedBox(height: 12),
                if (_students.isNotEmpty) ...[
                  TextField(
                    controller: _learnerSearchCtrl,
                    onChanged: (v) => setState(
                      () => _learnerFilterQuery = v.trim().toLowerCase(),
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Filter learner by name or LIN...',
                      prefixIcon: Icon(Icons.search, size: 18),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (visibleStudents.isEmpty)
                  const SkulSectionCard(
                    child: SkulEmptyState(
                      icon: Icons.edit_note_rounded,
                      title: 'No Learners In View',
                      message:
                          'Select a class with enrolled learners or clear your search.',
                    ),
                  )
                else
                  ...List.generate(
                    visibleStudents.length,
                    (i) => _buildScoreCardMobile(
                      student: visibleStudents[i],
                      index: i,
                      decimalFormatter: decimalFormatter,
                    ),
                  ),
              ],
            ),
          ),
          if (visibleStudents.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: const Border(top: BorderSide(color: SkulColors.border)),
                boxShadow: [
                  BoxShadow(
                    color: SkulColors.navy.withValues(alpha: 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SkulColors.navy,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: _isSaving ? null : _saveAllMarks,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(
                    _isSaving
                        ? 'Saving...'
                        : 'Save CBC Marks ($enteredCount/${visibleStudents.length})',
                  ),
                ),
              ),
            ),
        ],
      );
    }

    // Desktop / Tablet full 11-column DataTable
    return Scrollbar(
      controller: _pageVerticalController,
      child: SingleChildScrollView(
        controller: _pageVerticalController,
        padding: EdgeInsets.all(outerPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            selectorCard,
            const SizedBox(height: 14),
            SkulSectionCard(
              title: 'CBC Marks Sheet (${visibleStudents.length} learners)',
              subtitle:
                  'Export CSV as a template, or upload Excel (.xlsx), CSV, or PDF to auto-fill scores.',
              icon: Icons.edit_note_rounded,
              actions: [
                if (_students.isNotEmpty)
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _learnerSearchCtrl,
                      onChanged: (v) => setState(
                        () => _learnerFilterQuery = v.trim().toLowerCase(),
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Filter name or LIN...',
                        prefixIcon: Icon(Icons.search, size: 18),
                      ),
                    ),
                  ),
              ],
              child: visibleStudents.isEmpty
                  ? const SkulEmptyState(
                      icon: Icons.edit_note_rounded,
                      title: 'No Active Learners',
                      message:
                          'No active learners found in the selected class/stream.',
                    )
                  : SizedBox(
                      height: 520,
                      child: Scrollbar(
                        controller: _tableHorizontalController,
                        child: SingleChildScrollView(
                          controller: _tableHorizontalController,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Scrollbar(
                            controller: _tableVerticalController,
                            notificationPredicate: (notif) => notif.depth == 1,
                            child: SingleChildScrollView(
                              controller: _tableVerticalController,
                              child: DataTable(
                                columnSpacing: 18,
                                columns: const [
                                  DataColumn(label: Text('#')),
                                  DataColumn(label: Text('Learner Name')),
                                  DataColumn(label: Text('AoI 1 (0–3)')),
                                  DataColumn(label: Text('AoI 2 (0–3)')),
                                  DataColumn(label: Text('AoI 3 (Opt)')),
                                  DataColumn(label: Text('Avg (0–3)')),
                                  DataColumn(label: Text('AoI (20%)')),
                                  DataColumn(label: Text('EoT (0–80)')),
                                  DataColumn(label: Text('Total %')),
                                  DataColumn(label: Text('ID / Grade')),
                                  DataColumn(label: Text('Comment')),
                                ],
                                rows: List.generate(visibleStudents.length,
                                    (index) {
                                  final student = visibleStudents[index];
                                  final sid = student['id'] as String;
                                  final isLocked = _lockedMap[sid] == true;
                                  final calc = _computeNcdcMetrics(sid);
                                  final aoiCount = calc['aoiCount'] as int;
                                  final hasInput = calc['hasInput'] == true;
                                  final streamName = _streamNamesById[
                                      student['current_stream_id']
                                              ?.toString() ??
                                          ''];

                                  return DataRow(
                                    cells: [
                                      DataCell(Text('${index + 1}')),
                                      DataCell(Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Text(
                                            '${student['first_name']} ${student['last_name']}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            streamName != null &&
                                                    streamName.isNotEmpty
                                                ? '${student['registration_no'] ?? '-'} • $streamName'
                                                : (student['registration_no'] ??
                                                        '-')
                                                    .toString(),
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              color: SkulColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      )),
                                      DataCell(SizedBox(
                                        width: 66,
                                        child: TextField(
                                          enabled: !isLocked,
                                          controller: _aoi1Controllers[sid],
                                          inputFormatters: [decimalFormatter],
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            hintText: '0-3',
                                          ),
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      )),
                                      DataCell(SizedBox(
                                        width: 66,
                                        child: TextField(
                                          enabled: !isLocked,
                                          controller: _aoi2Controllers[sid],
                                          inputFormatters: [decimalFormatter],
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            hintText: '0-3',
                                          ),
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      )),
                                      DataCell(SizedBox(
                                        width: 66,
                                        child: TextField(
                                          enabled: !isLocked,
                                          controller: _aoi3Controllers[sid],
                                          inputFormatters: [decimalFormatter],
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            hintText: '0-3',
                                          ),
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      )),
                                      DataCell(Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            (calc['avgBefore20'] as double)
                                                .toStringAsFixed(2),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: SkulColors.navy,
                                            ),
                                          ),
                                          if (hasInput) ...[
                                            const SizedBox(width: 5),
                                            SkulStatusTag(
                                              text: aoiCount >= 2
                                                  ? '${aoiCount}x'
                                                  : '<2',
                                              color: aoiCount >= 2
                                                  ? SkulColors.teal
                                                  : SkulColors.warning,
                                            ),
                                          ],
                                        ],
                                      )),
                                      DataCell(Text(
                                        (calc['aoi20'] as double)
                                            .toStringAsFixed(1),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: SkulColors.teal,
                                        ),
                                      )),
                                      DataCell(SizedBox(
                                        width: 76,
                                        child: TextField(
                                          enabled: !isLocked,
                                          controller: _eotControllers[sid],
                                          inputFormatters: [decimalFormatter],
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          decoration: const InputDecoration(
                                            hintText: '0-80',
                                          ),
                                          onChanged: (_) => setState(() {}),
                                        ),
                                      )),
                                      DataCell(Text(
                                        (calc['total'] as double)
                                            .toStringAsFixed(0),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      )),
                                      DataCell(Text(
                                        'ID ${calc['identifier']} • ${calc['grade']}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: SkulColors.navy,
                                        ),
                                      )),
                                      DataCell(SizedBox(
                                        width: 185,
                                        child: TextField(
                                          enabled: !isLocked,
                                          controller: _commentControllers[sid],
                                          decoration: const InputDecoration(
                                            hintText: 'Auto-filled if blank',
                                          ),
                                        ),
                                      )),
                                    ],
                                  );
                                }),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImportApplyOptions {
  final bool eotIsOutOf100;
  final bool overwriteExisting;

  const _ImportApplyOptions({
    required this.eotIsOutOf100,
    required this.overwriteExisting,
  });
}

class _MarksImportPreviewDialog extends StatefulWidget {
  final String fileName;
  final _ImportResult importResult;
  final String Function(double) formatScore;

  const _MarksImportPreviewDialog({
    required this.fileName,
    required this.importResult,
    required this.formatScore,
  });

  @override
  State<_MarksImportPreviewDialog> createState() =>
      _MarksImportPreviewDialogState();
}

class _MarksImportPreviewDialogState extends State<_MarksImportPreviewDialog> {
  late bool _eotIsOutOf100;
  bool _overwriteExisting = true;

  @override
  void initState() {
    super.initState();
    _eotIsOutOf100 = widget.importResult.suggestedEotOutOf100;
  }

  @override
  Widget build(BuildContext context) {
    final matched = widget.importResult.matchedRows;
    final unmatched = widget.importResult.unmatchedRows;
    final lockedCount = matched.where((m) => m.isLocked).length;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.fact_check_rounded, color: SkulColors.teal),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Review Upload: ${widget.fileName}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: SkulColors.navy,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SkulDialogBody(
        desktopWidth: 720,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                SkulStatusTag(
                  text: 'Matched: ${matched.length}',
                  color: SkulColors.teal,
                ),
                if (unmatched.isNotEmpty)
                  SkulStatusTag(
                    text: 'Unmatched: ${unmatched.length}',
                    color: SkulColors.warning,
                  ),
                if (lockedCount > 0)
                  SkulStatusTag(
                    text: 'Locked: $lockedCount',
                    color: SkulColors.danger,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: SkulColors.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: SkulColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'EoT Score Scale in File',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                      color: SkulColors.navy,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Out of 80 (NCDC)'),
                        selected: !_eotIsOutOf100,
                        onSelected: (_) =>
                            setState(() => _eotIsOutOf100 = false),
                      ),
                      ChoiceChip(
                        label: const Text('Out of 100 (× 0.8)'),
                        selected: _eotIsOutOf100,
                        onSelected: (_) =>
                            setState(() => _eotIsOutOf100 = true),
                      ),
                    ],
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: _overwriteExisting,
                    onChanged: (v) =>
                        setState(() => _overwriteExisting = v ?? true),
                    title: const Text(
                      'Overwrite existing scores already typed',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              decoration: BoxDecoration(
                border: Border.all(color: SkulColors.border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 36,
                    dataRowMinHeight: 34,
                    dataRowMaxHeight: 42,
                    columns: const [
                      DataColumn(label: Text('Learner')),
                      DataColumn(label: Text('AoI 1')),
                      DataColumn(label: Text('AoI 2')),
                      DataColumn(label: Text('AoI 3')),
                      DataColumn(label: Text('EoT (/80)')),
                      DataColumn(label: Text('Comment')),
                    ],
                    rows: matched.map((m) {
                      final scaledEot = m.rawEot == null
                          ? '-'
                          : widget.formatScore(
                              _eotIsOutOf100
                                  ? (m.rawEot! * 0.8).clamp(0.0, 80.0)
                                  : m.rawEot!.clamp(0.0, 80.0),
                            );
                      return DataRow(
                        color: m.isLocked
                            ? WidgetStateProperty.all(Colors.red.shade50)
                            : null,
                        cells: [
                          DataCell(Text(
                            m.isLocked
                                ? '${m.matchedStudentName} (Locked)'
                                : m.matchedStudentName,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                            ),
                          )),
                          DataCell(Text(
                            m.aoi1 != null ? widget.formatScore(m.aoi1!) : '-',
                          )),
                          DataCell(Text(
                            m.aoi2 != null ? widget.formatScore(m.aoi2!) : '-',
                          )),
                          DataCell(Text(
                            m.aoi3 != null ? widget.formatScore(m.aoi3!) : '-',
                          )),
                          DataCell(Text(
                            scaledEot,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: SkulColors.teal,
                            ),
                          )),
                          DataCell(SizedBox(
                            width: 140,
                            child: Text(
                              m.comment.isEmpty ? '-' : m.comment,
                              overflow: TextOverflow.ellipsis,
                            ),
                          )),
                        ],
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
            if (unmatched.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text(
                'Unmatched rows (not in selected class):',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: SkulColors.warning,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                constraints: const BoxConstraints(maxHeight: 80),
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    unmatched.take(15).join('\n'),
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: SkulColors.navy,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(
            context,
            _ImportApplyOptions(
              eotIsOutOf100: _eotIsOutOf100,
              overwriteExisting: _overwriteExisting,
            ),
          ),
          icon: const Icon(Icons.auto_fix_high_rounded, size: 17),
          label: const Text('Auto-Fill Marks'),
        ),
      ],
    );
  }
}