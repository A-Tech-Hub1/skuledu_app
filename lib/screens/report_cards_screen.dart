import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'learner_report_detail_screen.dart';
import '../database/local_db.dart';
import '../utils/school_branding.dart';

class ReportCardsScreen extends StatefulWidget {
  final bool embedded;
  const ReportCardsScreen({super.key, this.embedded = false});

  @override
  State<ReportCardsScreen> createState() => _ReportCardsScreenState();
}

class _ReportCardsScreenState extends State<ReportCardsScreen> {
  static const Color _navy = Color(0xFF0B2942);
  static const Color _teal = Color(0xFF00A896);
  static const Color _tealBg = Color(0xFFE6F7F5);
  static const Color _info = Color(0xFF0369A1);
  static const Color _infoBg = Color(0xFFE0F2FE);
  static const Color _success = Color(0xFF047857);
  static const Color _successBg = Color(0xFFECFDF5);
  static const Color _warn = Color(0xFFB45309);
  static const Color _warnBg = Color(0xFFFFFBEB);
  static const Color _danger = Color(0xFFB91C1C);
  static const Color _surface = Color(0xFFF8FAFC);
  static const Color _border = Color(0xFFE2E8F0);
  static const Color _muted = Color(0xFF64748B);
  static const Color _pageBg = Color(0xFFF4F7FB);

  SchoolBranding _branding = const SchoolBranding(
    schoolName: 'SkulEdu Secondary School',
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
  String _termLabel = '2026 - Term 1';
  String _currentTermId = '';

  List<Map<String, dynamic>> _classes = List.empty();
  List<Map<String, dynamic>> _streams = List.empty();
  List<Map<String, dynamic>> _gradingScales = List.empty();
  List<Map<String, dynamic>> _examSets = List.empty();
  List<Map<String, dynamic>> _allTerms = List.empty();
  List<Map<String, dynamic>> _allYears = List.empty();
  List<Map<String, dynamic>> _subjects = List.empty();
  List<Map<String, dynamic>> _allStudents = List.empty();
  List<Map<String, dynamic>> _students = List.empty();
  List<Map<String, dynamic>> _marks = List.empty();
  List<Map<String, dynamic>> _feeStructures = List.empty();
  List<Map<String, dynamic>> _feePayments = List.empty();
  Map<String, String> _allocatedTeacherByClassSubject = {};
  Map<String, String> _streamNamesById = {};
  Map<String, Map<String, int>> _attendanceByStudent = {};

  String? _selectedClassId;
  String? _selectedStreamId;
  String? _selectedExamSetId;
  String _searchQuery = '';
  bool _onlyEnteredSubjects = false;
  bool _showMobileFilters = false;
  bool _isLoading = false;
  List<String> _searchHistory = [];
  static const String _historyKey = 'skuledu_report_cards_search_history';

  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _verticalScrollController = ScrollController();
  final ScrollController _horizontalScrollController = ScrollController();
  final NumberFormat _ugxFormat = NumberFormat('#,##0', 'en_US');

  @override
  void initState() {
    super.initState();
    _loadSearchHistory();
    _loadReportData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _verticalScrollController.dispose();
    _horizontalScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _searchHistory = prefs.getStringList(_historyKey) ?? [];
    });
  }

  Future<void> _saveSearchTerm(String raw) async {
    final term = raw.trim();
    if (term.length < 2) return;
    final prefs = await SharedPreferences.getInstance();
    final updated = [
      term,
      ..._searchHistory.where((e) => e.toLowerCase() != term.toLowerCase()),
    ].take(8).toList();
    await prefs.setStringList(_historyKey, updated);
    if (mounted) setState(() => _searchHistory = updated);
  }

  Future<void> _clearSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_historyKey);
    if (mounted) setState(() => _searchHistory = []);
  }

  String _resolveTermLabelForTermId(
    String termId,
    List<Map<String, dynamic>> terms,
    List<Map<String, dynamic>> years,
  ) {
    if (termId.isEmpty) return _termLabel;
    final term = terms.firstWhere(
      (t) => t['id'].toString() == termId,
      orElse: () => {},
    );
    if (term.isEmpty) return _termLabel;
    final yr = years.firstWhere(
      (y) => y['id'].toString() == (term['academic_year_id'] ?? '').toString(),
      orElse: () => {},
    );
    if (yr.isNotEmpty) {
      return '${yr['name']} - ${term['name']}';
    }
    return term['name'].toString();
  }

  String get _activeExamTermId {
    if (_selectedExamSetId != null) {
      final selectedExam = _examSets.firstWhere(
        (e) => e['id'] == _selectedExamSetId,
        orElse: () => {},
      );
      final tid = (selectedExam['term_id'] ?? '').toString().trim();
      if (tid.isNotEmpty) return tid;
    }
    return _currentTermId;
  }

  List<Map<String, dynamic>> get _streamsForSelectedClass {
    if (_selectedClassId == null) return List.empty();
    return _streams
        .where((s) => s['class_id']?.toString() == _selectedClassId)
        .toList();
  }

  String _studentStreamName(Map<String, dynamic> student) {
    final sid = student['current_stream_id']?.toString() ?? '';
    if (sid.isEmpty) return '';
    return _streamNamesById[sid] ?? '';
  }

  String _selectedExamSetName() {
    if (_selectedExamSetId == null) return 'Term Assessment';
    final match = _examSets.firstWhere(
      (e) => e['id'] == _selectedExamSetId,
      orElse: () => {'name': 'Term Assessment'},
    );
    return (match['name'] ?? 'Term Assessment').toString();
  }

  Future<void> _loadReportData() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final branding = await SchoolBranding.load();
      final prefs = await SharedPreferences.getInstance();
      final prefSchoolId = (prefs.getString('school_id') ?? '').trim();
      final hasSchool = prefSchoolId.isNotEmpty;
      final db = await LocalDatabase.instance.database;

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
      final gradingScales = await db.query(
        'grading_scales',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [prefSchoolId] : null,
        orderBy: 'min_score DESC',
      );
      final examSets = await db.query(
        'exam_sets',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [prefSchoolId] : null,
      );
      final subjects = await db.query(
        'subjects',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [prefSchoolId] : null,
        orderBy: 'name ASC',
      );
      final allRawStudents = await db.query(
        'students',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [prefSchoolId] : null,
        orderBy: 'last_name ASC, first_name ASC',
      );
      final activeAll = allRawStudents
          .where((s) => (s['status'] ?? 'active').toString().toLowerCase() == 'active')
          .toList();
      final allYears = await db.query(
        'academic_years',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [prefSchoolId] : null,
      );
      final allTerms = await db.query(
        'terms',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [prefSchoolId] : null,
      );
      final currentTerms = allTerms.where((t) => (t['is_current'] ?? 0) == 1).toList();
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

      final staffNameById = {
        for (final u in staffUsers) u['id'].toString(): u['full_name'].toString(),
      };
      final allocMap = <String, String>{};
      for (final a in allocations) {
        final key = '${a['class_id']}_${a['subject_id']}';
        final tName = staffNameById[a['teacher_id']?.toString() ?? ''];
        if (tName != null && tName.isNotEmpty) {
          allocMap[key] = tName;
        }
      }

      final streamMap = <String, String>{
        for (final st in streams) st['id'].toString(): (st['name'] ?? '').toString(),
      };

      String termId = '';
      if (currentTerms.isNotEmpty) {
        termId = currentTerms.first['id'].toString();
      } else if (allTerms.isNotEmpty) {
        termId = allTerms.first['id'].toString();
      }
      final termText = _resolveTermLabelForTermId(termId, allTerms, allYears);

      String? nextExamSetId = _selectedExamSetId;
      if (examSets.isNotEmpty &&
          (nextExamSetId == null || !examSets.any((e) => e['id'] == nextExamSetId))) {
        final activeTermExams = termId.isNotEmpty
            ? examSets.where((e) => (e['term_id'] ?? '').toString() == termId).toList()
            : <Map<String, dynamic>>[];
        nextExamSetId =
            (activeTermExams.isNotEmpty ? activeTermExams.first['id'] : examSets.first['id']) as String;
      }

      String? nextClassId = _selectedClassId;
      if (classes.isNotEmpty &&
          (nextClassId == null || !classes.any((c) => c['id'] == nextClassId))) {
        nextClassId = classes.first['id'] as String;
      }

      String? nextStreamId = _selectedStreamId;
      if (nextStreamId != null &&
          !streams.any((s) =>
              s['id'].toString() == nextStreamId && s['class_id']?.toString() == nextClassId)) {
        nextStreamId = null;
      }

      if (!mounted) return;
      setState(() {
        _schoolId = prefSchoolId;
        _branding = branding;
        _allTerms = allTerms;
        _allYears = allYears;
        _currentTermId = termId;
        _classes = classes;
        _streams = streams;
        _streamNamesById = streamMap;
        _gradingScales = gradingScales;
        _examSets = examSets;
        _subjects = subjects;
        _allStudents = activeAll;
        _allocatedTeacherByClassSubject = allocMap;
        _selectedClassId = nextClassId;
        _selectedStreamId = nextStreamId;
        _selectedExamSetId = nextExamSetId;
        _termLabel = _resolveTermLabelForTermId(
          _activeExamTermId.isNotEmpty ? _activeExamTermId : termId,
          allTerms,
          allYears,
        );
        if (_termLabel.isEmpty) _termLabel = termText;
      });

      await _loadClassStudentsAndMarks(toggleSpinner: false);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadClassStudentsAndMarks({bool toggleSpinner = true}) async {
    if (_selectedClassId == null) return;
    if (toggleSpinner && mounted) setState(() => _isLoading = true);
    try {
      final db = await LocalDatabase.instance.database;
      final hasSchool = _schoolId.isNotEmpty;
      final activeTermId = _activeExamTermId;

      final rawStudents = await db.query(
        'students',
        where: hasSchool ? 'school_id = ? AND current_class_id = ?' : 'current_class_id = ?',
        whereArgs: hasSchool ? [_schoolId, _selectedClassId] : [_selectedClassId],
        orderBy: 'last_name ASC, first_name ASC',
      );
      final students = rawStudents
          .where((s) => (s['status'] ?? 'active').toString().toLowerCase() == 'active')
          .toList();

      List<Map<String, dynamic>> scopedMarks;
      if (_selectedExamSetId != null && _selectedExamSetId!.isNotEmpty) {
        scopedMarks = await db.query(
          'marks',
          where: hasSchool ? 'school_id = ? AND exam_set_id = ?' : 'exam_set_id = ?',
          whereArgs: hasSchool ? [_schoolId, _selectedExamSetId] : [_selectedExamSetId],
          orderBy: 'updated_at DESC',
        );
      } else if (activeTermId.isNotEmpty) {
        scopedMarks = await db.query(
          'marks',
          where: hasSchool ? 'school_id = ? AND term_id = ?' : 'term_id = ?',
          whereArgs: hasSchool ? [_schoolId, activeTermId] : [activeTermId],
          orderBy: 'updated_at DESC',
        );
      } else {
        scopedMarks = await db.query(
          'marks',
          where: hasSchool ? 'school_id = ?' : null,
          whereArgs: hasSchool ? [_schoolId] : null,
          orderBy: 'updated_at DESC',
        );
      }

      final feeStructures = await db.query(
        'fee_structures',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [_schoolId] : null,
      );
      final feePayments = await db.query(
        'fee_payments',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [_schoolId] : null,
      );

      // Load term attendance records for class learners
      List<Map<String, dynamic>> attRows = List.empty();
      if (activeTermId.isNotEmpty) {
        attRows = await db.query(
          'student_attendance',
          columns: ['student_id', 'status'],
          where: hasSchool
              ? 'school_id = ? AND class_id = ? AND term_id = ?'
              : 'class_id = ? AND term_id = ?',
          whereArgs: hasSchool
              ? [_schoolId, _selectedClassId, activeTermId]
              : [_selectedClassId, activeTermId],
        );
      }
      if (attRows.isEmpty) {
        attRows = await db.query(
          'student_attendance',
          columns: ['student_id', 'status'],
          where: hasSchool ? 'school_id = ? AND class_id = ?' : 'class_id = ?',
          whereArgs: hasSchool ? [_schoolId, _selectedClassId] : [_selectedClassId],
        );
      }

      final attMap = <String, Map<String, int>>{};
      for (final row in attRows) {
        final sid = row['student_id'].toString();
        final status = (row['status'] ?? 'present').toString().toLowerCase();
        final entry = attMap.putIfAbsent(
          sid,
          () => {
            'present': 0,
            'late': 0,
            'absent': 0,
            'excused': 0,
            'total': 0,
            'attended': 0,
          },
        );
        if (status == 'present') {
          entry['present'] = entry['present']! + 1;
          entry['attended'] = entry['attended']! + 1;
        } else if (status == 'late') {
          entry['late'] = entry['late']! + 1;
          entry['attended'] = entry['attended']! + 1;
        } else if (status == 'absent') {
          entry['absent'] = entry['absent']! + 1;
        } else if (status == 'excused') {
          entry['excused'] = entry['excused']! + 1;
        }
        entry['total'] = entry['total']! + 1;
      }

      if (!mounted) return;
      setState(() {
        _students = students;
        _marks = scopedMarks;
        _feeStructures = feeStructures;
        _feePayments = feePayments;
        _attendanceByStudent = attMap;
        _termLabel = _resolveTermLabelForTermId(activeTermId, _allTerms, _allYears);
      });
    } finally {
      if (toggleSpinner && mounted) setState(() => _isLoading = false);
    }
  }

  List<Map<String, dynamic>> _marksForStudent(String studentId) {
    final bySubject = <String, Map<String, dynamic>>{};
    for (final m in _marks) {
      if (m['student_id'].toString() != studentId) continue;
      if (_selectedExamSetId != null && m['exam_set_id'].toString() != _selectedExamSetId) {
        continue;
      }
      final subId = m['subject_id'].toString();
      bySubject.putIfAbsent(subId, () => m);
    }
    return bySubject.values.toList();
  }

  Future<void> _onSearchTextChanged(String raw) async {
    final q = raw.trim().toLowerCase();
    setState(() => _searchQuery = q);

    if (q.length < 2) return;
    final inCurrent = _students.any((s) {
      final matchesStream =
          _selectedStreamId == null || s['current_stream_id']?.toString() == _selectedStreamId;
      if (!matchesStream) return false;
      final fullName = '${s['first_name']} ${s['last_name']}'.toLowerCase();
      final regNo = (s['registration_no'] ?? '').toString().toLowerCase();
      return fullName.contains(q) || regNo.contains(q);
    });

    if (!inCurrent) {
      final match = _allStudents.firstWhere(
        (s) {
          final fullName = '${s['first_name']} ${s['last_name']}'.toLowerCase();
          final regNo = (s['registration_no'] ?? '').toString().toLowerCase();
          return fullName.contains(q) || regNo.contains(q);
        },
        orElse: () => {},
      );
      final targetClassId = match['current_class_id']?.toString();
      if (targetClassId != null &&
          targetClassId.isNotEmpty &&
          _classes.any((c) => c['id'] == targetClassId)) {
        final needsClassSwitch = targetClassId != _selectedClassId;
        final targetStreamId = match['current_stream_id']?.toString();
        setState(() {
          _selectedClassId = targetClassId;
          if (_selectedStreamId != null && _selectedStreamId != targetStreamId) {
            _selectedStreamId = null;
          }
        });
        if (needsClassSwitch) {
          await _loadClassStudentsAndMarks();
        }
      }
    }
  }

  String _normalizeKey(String? raw) {
    return (raw ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  Map<String, double> _computeStudentFeeSummary(Map<String, dynamic> student) {
    final studentId = student['id'].toString();
    final studentClassId = (student['current_class_id'] ?? _selectedClassId ?? '').toString().trim();
    final classNames = {for (final c in _classes) c['id'].toString(): c['name'].toString()};
    final studentClassNorm = _normalizeKey(classNames[studentClassId] ?? studentClassId);

    final rawSec = (student['section'] ?? 'day').toString().trim().toLowerCase();
    final studentSection = rawSec.startsWith('board') ? 'boarding' : 'day';
    final bursaryPct = (student['bursary_percentage'] as num?)?.toDouble() ?? 0.0;
    final deduction = (student['fee_deduction_amount'] as num?)?.toDouble() ?? 0.0;

    final activeTermId = _activeExamTermId.trim();

    final classMatches = _feeStructures.where((fs) {
      final fClassId = (fs['class_id'] ?? '').toString().trim();
      final fClassNorm = _normalizeKey(classNames[fClassId] ?? fClassId);
      final classOk = fClassId == studentClassId ||
          (studentClassNorm.isNotEmpty && fClassNorm == studentClassNorm);
      if (!classOk) return false;

      final fsSecRaw = (fs['section'] ?? '').toString().trim().toLowerCase();
      final fsSecNorm = fsSecRaw.startsWith('board')
          ? 'boarding'
          : (fsSecRaw == 'all' || fsSecRaw.isEmpty ? 'all' : 'day');
      return fsSecNorm == studentSection || fsSecNorm == 'all';
    }).toList();

    final termMatches = activeTermId.isNotEmpty
        ? classMatches.where((fs) {
            final fTerm = (fs['term_id'] ?? '').toString().trim();
            return fTerm == activeTermId || fTerm.isEmpty;
          }).toList()
        : classMatches;

    final applicableStructures = termMatches.isNotEmpty ? termMatches : classMatches;
    double grossBilled = 0;
    for (final fs in applicableStructures) {
      grossBilled += (fs['amount'] as num?)?.toDouble() ?? 0.0;
    }

    final afterBursary = grossBilled * (1.0 - (bursaryPct.clamp(0.0, 100.0) / 100.0));
    final netPayable = (afterBursary + (deduction > 0 ? deduction : 0.0)).clamp(0.0, double.infinity);

    final studentPayments = _feePayments
        .where((fp) => (fp['student_id'] ?? '').toString().trim() == studentId)
        .toList();

    final applicablePayments = activeTermId.isNotEmpty
        ? studentPayments.where((fp) {
            final pTerm = (fp['term_id'] ?? '').toString().trim();
            return pTerm == activeTermId || pTerm.isEmpty;
          }).toList()
        : studentPayments;

    double totalPaid = 0;
    for (final fp in applicablePayments) {
      totalPaid += (fp['amount_paid'] as num?)?.toDouble() ?? 0.0;
    }

    final balance = (netPayable - totalPaid).clamp(0.0, double.infinity);
    return {
      'billed': netPayable,
      'paid': totalPaid,
      'balance': balance,
    };
  }

  String _extractInitials(String? fullName) {
    if (fullName == null || fullName.trim().isEmpty) return '-';
    final parts = fullName
        .trim()
        .replaceAll(RegExp(r'^(Mr\.|Mrs\.|Ms\.|Dr\.|Tr\.)\s*', caseSensitive: false), '')
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '-';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return parts.take(2).map((p) => p[0].toUpperCase()).join('.');
  }

  String _learnerAvatarLetters(Map<String, dynamic> student) {
    final first = (student['first_name'] ?? '').toString().trim();
    final last = (student['last_name'] ?? '').toString().trim();
    final f = first.isNotEmpty ? first[0].toUpperCase() : '';
    final l = last.isNotEmpty ? last[0].toUpperCase() : '';
    final combined = '$f$l';
    return combined.isEmpty ? 'ST' : combined;
  }

  List<Map<String, dynamic>> _scalesForClassLevel(String? level) {
    final normLevel = (level ?? '').trim().toLowerCase();
    if (normLevel.isEmpty) return List.empty();
    final matching = _gradingScales
        .where((g) => (g['level'] ?? '').toString().trim().toLowerCase() == normLevel)
        .toList();
    matching.sort((a, b) {
      final minA = (a['min_score'] as num?)?.toDouble() ?? 0.0;
      final minB = (b['min_score'] as num?)?.toDouble() ?? 0.0;
      return minB.compareTo(minA);
    });
    return matching;
  }

  ({String grade, String? customRemark}) _resolveGradeAndRemark(
    double totalScore,
    String? classLevel,
  ) {
    final bands = _scalesForClassLevel(classLevel);
    if (bands.isNotEmpty) {
      for (final b in bands) {
        final minS = (b['min_score'] as num?)?.toDouble() ?? 0.0;
        final maxS = (b['max_score'] as num?)?.toDouble() ?? 100.0;
        if (totalScore >= minS && totalScore <= maxS) {
          final rem = (b['remark'] ?? '').toString().trim();
          return (
            grade: (b['grade_label'] ?? '').toString(),
            customRemark: rem.isNotEmpty ? rem : null,
          );
        }
      }
      for (final b in bands) {
        final minS = (b['min_score'] as num?)?.toDouble() ?? 0.0;
        if (totalScore >= minS) {
          final rem = (b['remark'] ?? '').toString().trim();
          return (
            grade: (b['grade_label'] ?? '').toString(),
            customRemark: rem.isNotEmpty ? rem : null,
          );
        }
      }
      final last = bands.last;
      final rem = (last['remark'] ?? '').toString().trim();
      return (
        grade: (last['grade_label'] ?? 'E').toString(),
        customRemark: rem.isNotEmpty ? rem : null,
      );
    }

    return (grade: _getDefaultCbcGrade(totalScore), customRemark: null);
  }

  String _getDefaultCbcGrade(double totalScore) {
    if (totalScore >= 80) return 'A';
    if (totalScore >= 65) return 'B';
    if (totalScore >= 50) return 'C';
    if (totalScore >= 35) return 'D';
    return 'E';
  }

  String _getIdentifier(double totalScore) {
    if (totalScore >= 80) return '3';
    if (totalScore >= 50) return '2';
    return '1';
  }

  String _getCompetencyDescriptor(String grade) {
    switch (grade.toUpperCase()) {
      case 'A':
      case 'D1':
      case 'D2':
        return 'Exceptional - Applies competencies creatively in new situations';
      case 'B':
      case 'C3':
      case 'C4':
        return 'Outstanding - Demonstrates high mastery of subject competencies';
      case 'C':
      case 'C5':
      case 'C6':
        return 'Satisfactory - Demonstrates adequate understanding & skills';
      case 'D':
      case 'P7':
      case 'P8':
        return 'Basic - Demonstrates minimum competencies; needs support';
      default:
        return 'Elementary - Below expected competency level; remedial needed';
    }
  }

  String _buildGradingKeyText(String? classLevel) {
    final bands = _scalesForClassLevel(classLevel);
    final gradeSummary = bands.isNotEmpty
        ? bands.map((b) {
            final label = (b['grade_label'] ?? '').toString();
            final minS = ((b['min_score'] as num?)?.toDouble() ?? 0).toStringAsFixed(0);
            final maxS = ((b['max_score'] as num?)?.toDouble() ?? 100).toStringAsFixed(0);
            final rem = (b['remark'] ?? '').toString().trim();
            return rem.isNotEmpty ? '$label ($minS-$maxS $rem)' : '$label ($minS-$maxS)';
          }).join(', ')
        : 'A (80-100 Exceptional), B (65-79 Outstanding), C (50-64 Satisfactory), D (35-49 Basic), E (0-34 Elementary)';

    return 'KEY: AoI = Activity of Integration (0-3 each; Avg = Average before 20%) | EoT = End of Term (80%) | ID: 3 = Outstanding (80-100%), 2 = Satisfactory (50-79%), 1 = Basic (0-49%) | Grades: $gradeSummary';
  }

  String _getSkillRating(double average) {
    if (average >= 80) return 'Outstanding';
    if (average >= 50) return 'Satisfactory';
    return 'Developing';
  }

  String _getClassTeacherComment(double average, int subjectsSat) {
    if (subjectsSat == 0) {
      return 'Continuous assessment marks are being compiled. Next subject scores will appear automatically as entered.';
    }
    if (average >= 80) {
      return 'An exceptional learner who demonstrates strong critical thinking, creativity, and self-direction across assessed subjects. Keep it up!';
    } else if (average >= 65) {
      return 'Outstanding performance across assessed subjects. Actively participates in learning activities and applies competencies well.';
    } else if (average >= 50) {
      return 'Satisfactory progress in assessed subjects. Greater consistency in Activities of Integration and independent research will elevate results.';
    } else {
      return 'Basic achievement recorded in assessed subjects. Requires closer mentorship, remedial support, and active engagement in group tasks.';
    }
  }

  String _sanitizePdfText(String input) {
    return input
        .replaceAll('•', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"');
  }

  Map<String, dynamic> _compileStudentReportBreakdown(
    Map<String, dynamic> student,
    Map<String, dynamic> classRow,
  ) {
    final studentId = student['id'].toString();
    final classId = (classRow['id'] ?? _selectedClassId ?? '').toString();
    final classLevel = classRow['level']?.toString().trim().toLowerCase();

    final studentMarksList = _marksForStudent(studentId);
    final studentMarksMap = <String, Map<String, dynamic>>{
      for (final m in studentMarksList) m['subject_id'].toString(): m,
    };

    final subjectById = <String, Map<String, dynamic>>{
      for (final s in _subjects) s['id'].toString(): s,
    };

    final levelSubjects = (classLevel != null && classLevel.isNotEmpty)
        ? _subjects
            .where((s) => (s['level'] ?? '').toString().trim().toLowerCase() == classLevel)
            .toList()
        : _subjects;
    final baseSubjects = levelSubjects.isNotEmpty ? levelSubjects : _subjects;

    final mergedSubjects = <Map<String, dynamic>>[];
    final seenIds = <String>{};

    for (final m in studentMarksList) {
      final subId = m['subject_id'].toString();
      if (seenIds.contains(subId)) continue;
      seenIds.add(subId);
      final existingSub = subjectById[subId];
      mergedSubjects.add(
        existingSub ??
            {
              'id': subId,
              'name': (m['subject_name'] ?? 'Assessed Subject').toString(),
              'level': classLevel ?? '',
            },
      );
    }

    if (!_onlyEnteredSubjects) {
      for (final sub in baseSubjects) {
        final subId = sub['id'].toString();
        if (seenIds.contains(subId)) continue;
        seenIds.add(subId);
        mergedSubjects.add(sub);
      }
    }

    double totalScoreSum = 0;
    int subjectsSat = 0;
    final enteredRows = <Map<String, dynamic>>[];
    final pendingRows = <Map<String, dynamic>>[];

    for (final sub in mergedSubjects) {
      final subId = sub['id'].toString();
      final markRow = studentMarksMap[subId];
      final allocatedTeacher = _allocatedTeacherByClassSubject['${classId}_$subId'];

      if (markRow != null) {
        final aoi1 = markRow['aoi_1'] != null ? (markRow['aoi_1'] as num).toDouble() : null;
        final aoi2 = markRow['aoi_2'] != null ? (markRow['aoi_2'] as num).toDouble() : null;
        final aoi3 = markRow['aoi_3'] != null ? (markRow['aoi_3'] as num).toDouble() : null;
        final validAois = [
          ?aoi1,
          ?aoi2,
          ?aoi3,
        ];

        final total = (markRow['score'] as num).toDouble();
        final avgBefore20 = validAois.isNotEmpty
            ? (validAois.reduce((a, b) => a + b) / validAois.length)
            : ((total * 0.20) / 20.0) * 3.0;
        final formative20 = validAois.isNotEmpty ? (avgBefore20 / 3.0) * 20.0 : total * 0.20;
        final summative80 =
            markRow['eot_score'] != null ? (markRow['eot_score'] as num).toDouble() : total * 0.80;

        final resolved = _resolveGradeAndRemark(total, classLevel);
        final grade = resolved.grade;
        final identifier = _getIdentifier(total);
        final savedComment = markRow['teacher_comment']?.toString().trim() ?? '';
        final remark = savedComment.isNotEmpty
            ? savedComment
            : (resolved.customRemark ?? _getCompetencyDescriptor(grade));
        final teacherName = allocatedTeacher ?? markRow['entered_by']?.toString() ?? '-';
        final initials = _extractInitials(teacherName);

        totalScoreSum += total;
        subjectsSat++;

        enteredRows.add({
          'isEntered': true,
          'subject': (sub['name'] ?? '-').toString(),
          'aoi1': aoi1 != null ? aoi1.toStringAsFixed(1) : '-',
          'aoi2': aoi2 != null ? aoi2.toStringAsFixed(1) : '-',
          'aoi3': aoi3 != null ? aoi3.toStringAsFixed(1) : '-',
          'avg': avgBefore20.toStringAsFixed(2),
          'aoi20': formative20.toStringAsFixed(1),
          'eot80': summative80.toStringAsFixed(1),
          'total': total.toStringAsFixed(0),
          'identifier': identifier,
          'grade': grade,
          'remark': remark,
          'initials': initials,
          'teacherName': teacherName,
        });
      } else {
        final initials = _extractInitials(allocatedTeacher);
        pendingRows.add({
          'isEntered': false,
          'subject': (sub['name'] ?? '-').toString(),
          'aoi1': '-',
          'aoi2': '-',
          'aoi3': '-',
          'avg': '-',
          'aoi20': '-',
          'eot80': '-',
          'total': '-',
          'identifier': '-',
          'grade': '-',
          'remark': 'Pending Entry',
          'initials': initials,
          'teacherName': allocatedTeacher ?? 'Unassigned',
        });
      }
    }

    final rows = _onlyEnteredSubjects ? enteredRows : [...enteredRows, ...pendingRows];
    final totalSubjectsCount = baseSubjects.length > subjectsSat ? baseSubjects.length : subjectsSat;
    final average = subjectsSat > 0 ? (totalScoreSum / subjectsSat) : 0.0;
    final overallGrade =
        subjectsSat > 0 ? _resolveGradeAndRemark(average, classLevel).grade : '-';
    final skillRating = subjectsSat > 0 ? _getSkillRating(average) : 'Satisfactory';

    return {
      'rows': rows,
      'subjectsSat': subjectsSat,
      'totalSubjects': totalSubjectsCount,
      'totalScoreSum': totalScoreSum,
      'average': average,
      'overallGrade': overallGrade,
      'skillRating': skillRating,
      'teacherComment': _getClassTeacherComment(average, subjectsSat),
      'fees': _computeStudentFeeSummary(student),
      'gradingKeyText': _buildGradingKeyText(classLevel),
      'attendance': _attendanceByStudent[studentId],
    };
  }

  String _formatAttendanceText(Map<String, int>? att) {
    if (att == null || (att['total'] ?? 0) == 0) {
      return 'Term Attendance: Not recorded yet';
    }
    final total = att['total']!;
    final attended = att['attended'] ?? 0;
    final late = att['late'] ?? 0;
    final absent = att['absent'] ?? 0;
    final excused = att['excused'] ?? 0;
    final pct = ((attended / total) * 100).round();
    return 'Term Attendance: $attended / $total days ($pct%)'
        '${late > 0 ? '  |  Late: $late' : ''}'
        '${absent > 0 ? '  |  Absent: $absent' : ''}'
        '${excused > 0 ? '  |  Excused: $excused' : ''}';
  }

  Future<void> _openDetailedLearnerReportPage(Map<String, dynamic> student) async {
    await _loadClassStudentsAndMarks();
    if (!mounted) return;

    final fullName = '${student['first_name']} ${student['last_name']}'.trim();
    _saveSearchTerm(fullName);

    final classRow = _classes.firstWhere(
      (c) => c['id'] == _selectedClassId,
      orElse: () => {'name': '-'},
    );
    final className = (classRow['name'] ?? '-').toString();
    final streamName = _studentStreamName(student);
    final examName = _selectedExamSetName();

    final report = _compileStudentReportBreakdown(student, classRow);

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LearnerReportDetailScreen(
          student: student,
          className: className,
          streamName: streamName,
          examName: examName,
          termLabel: _termLabel,
          branding: _branding,
          rows: List<Map<String, dynamic>>.from(report['rows'] as List),
          subjectsSat: report['subjectsSat'] as int,
          totalSubjects: report['totalSubjects'] as int,
          totalScoreSum: report['totalScoreSum'] as double,
          average: report['average'] as double,
          overallGrade: report['overallGrade'] as String,
          skillRating: report['skillRating'] as String,
          teacherComment: report['teacherComment'] as String,
          fees: Map<String, double>.from(report['fees'] as Map),
          attendanceSummary: report['attendance'] as Map<String, int>?,
          gradingKeyText: report['gradingKeyText'] as String?,
          onBuildPdf: () => _buildReportsPdf([student]),
        ),
      ),
    );

    if (mounted) {
      await _loadClassStudentsAndMarks();
    }
  }

  pw.Page _buildSingleStudentPage(
    Map<String, dynamic> student,
    Map<String, dynamic> classRow,
    String examName,
  ) {
    final className = _sanitizePdfText((classRow['name'] ?? '-').toString());
    final streamName = _sanitizePdfText(_studentStreamName(student));
    final classAndStream = streamName.isNotEmpty ? '$className ($streamName)' : className;
    final safeExamName = _sanitizePdfText(examName);
    final safeTermLabel = _sanitizePdfText(_termLabel);
    final report = _compileStudentReportBreakdown(student, classRow);
    final rows = List<Map<String, dynamic>>.from(report['rows'] as List);
    final subjectsSat = report['subjectsSat'] as int;
    final totalSubjects = report['totalSubjects'] as int;
    final totalScoreSum = report['totalScoreSum'] as double;
    final average = report['average'] as double;
    final overallGrade = report['overallGrade'] as String;
    final skillRating = report['skillRating'] as String;
    final teacherComment = _sanitizePdfText(report['teacherComment'] as String);
    final fees = Map<String, double>.from(report['fees'] as Map);
    final attendance = report['attendance'] as Map<String, int>?;
    final gradingKeyText = _sanitizePdfText(report['gradingKeyText'] as String);

    final tableRows = rows.isEmpty
        ? [
            ['No marks entered yet', '-', '-', '-', '-', '-', '-', '-', '-', '-', 'Awaiting teacher entry', '-']
          ]
        : rows
            .map((r) => [
                  _sanitizePdfText(r['subject'].toString()),
                  _sanitizePdfText(r['aoi1'].toString()),
                  _sanitizePdfText(r['aoi2'].toString()),
                  _sanitizePdfText(r['aoi3'].toString()),
                  _sanitizePdfText(r['avg'].toString()),
                  _sanitizePdfText(r['aoi20'].toString()),
                  _sanitizePdfText(r['eot80'].toString()),
                  _sanitizePdfText(r['total'].toString()),
                  _sanitizePdfText(r['identifier'].toString()),
                  _sanitizePdfText(r['grade'].toString()),
                  _sanitizePdfText(r['remark'].toString()),
                  _sanitizePdfText(r['initials'].toString()),
                ])
            .toList();

    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(22),
      build: (pw.Context context) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _branding.buildPdfHeader(
              documentTitle: 'LOWER SECONDARY COMPETENCY-BASED CURRICULUM (CBC) REPORT CARD',
              subtitle: '$safeTermLabel  |  $safeExamName',
            ),
            pw.SizedBox(height: 8),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        _sanitizePdfText('Learner Name: ${student['first_name']} ${student['last_name']}'),
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5),
                      ),
                      pw.SizedBox(height: 2.5),
                      pw.Text(
                        _sanitizePdfText('LIN / Admission No: ${student['registration_no'] ?? '-'}'),
                        style: const pw.TextStyle(fontSize: 9.5),
                      ),
                      pw.SizedBox(height: 2.5),
                      pw.Text(
                        'Gender: ${(student['gender'] ?? '-').toString().toUpperCase()}',
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Class: $classAndStream',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5),
                      ),
                      pw.SizedBox(height: 2.5),
                      pw.Text(
                        'Section: ${(student['section'] ?? 'DAY').toString().toUpperCase()}',
                        style: const pw.TextStyle(fontSize: 9.5),
                      ),
                      pw.SizedBox(height: 2.5),
                      pw.Text(
                        'Printed: ${DateFormat('dd MMM yyyy').format(DateTime.now())}',
                        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 8),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 7.4,
              ),
              headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#00A896')),
              cellStyle: const pw.TextStyle(fontSize: 7.4),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 2.5, vertical: 3.8),
              columnWidths: {
                0: const pw.FixedColumnWidth(72),
                1: const pw.FixedColumnWidth(24),
                2: const pw.FixedColumnWidth(24),
                3: const pw.FixedColumnWidth(24),
                4: const pw.FixedColumnWidth(26),
                5: const pw.FixedColumnWidth(31),
                6: const pw.FixedColumnWidth(31),
                7: const pw.FixedColumnWidth(26),
                8: const pw.FixedColumnWidth(17),
                9: const pw.FixedColumnWidth(26),
                10: const pw.FlexColumnWidth(),
                11: const pw.FixedColumnWidth(24),
              },
              headers: const [
                'Subject',
                'AoI 1',
                'AoI 2',
                'AoI 3',
                'Avg',
                'AoI 20%',
                'EoT 80%',
                'Total',
                'ID',
                'Grade',
                'Competency Achievement Descriptor',
                'Init.',
              ],
              data: tableRows,
            ),
            pw.SizedBox(height: 7),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F1F5F9'),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Subjects Assessed: $subjectsSat / $totalSubjects',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
                  ),
                  pw.Text(
                    'Total Score: ${totalScoreSum.toStringAsFixed(0)}',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
                  ),
                  pw.Text(
                    'Average: ${average.toStringAsFixed(1)}%',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                  ),
                  pw.Text(
                    'Overall Grade: $overallGrade',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 9.5,
                      color: PdfColor.fromHex('#0B2942'),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#ECFDF5'),
                border: pw.Border.all(color: PdfColor.fromHex('#A7F3D0'), width: 0.7),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Text(
                _sanitizePdfText(_formatAttendanceText(attendance)),
                style: pw.TextStyle(
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 8.4,
                  color: PdfColor.fromHex('#065F46'),
                ),
              ),
            ),
            pw.SizedBox(height: 7),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(7),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'GENERIC SKILLS, VALUES & CO-CURRICULAR / PROJECT WORK',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 8.5,
                      color: PdfColor.fromHex('#0B2942'),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('- Critical Thinking: $skillRating', style: const pw.TextStyle(fontSize: 8)),
                      pw.Text('- Communication: $skillRating', style: const pw.TextStyle(fontSize: 8)),
                      pw.Text('- Cooperation & Self-Direction: $skillRating', style: const pw.TextStyle(fontSize: 8)),
                    ],
                  ),
                  pw.SizedBox(height: 2.5),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('- Creativity & Innovation: $skillRating', style: const pw.TextStyle(fontSize: 8)),
                      pw.Text('- ICT Proficiency: $skillRating', style: const pw.TextStyle(fontSize: 8)),
                      pw.Text('- Project & Clubs: Active Participation', style: const pw.TextStyle(fontSize: 8)),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 7),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(7),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    "Class Teacher's Comment: $teacherComment",
                    style: const pw.TextStyle(fontSize: 8.2),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    "Headteacher's Comment: ______________________________________________________________________________",
                    style: const pw.TextStyle(fontSize: 8.2),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 7),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#FFFBEB'),
                border: pw.Border.all(color: PdfColor.fromHex('#F59E0B'), width: 0.7),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    _sanitizePdfText('Term Ended: ${_branding.termEndDate}   |   Next Term Begins: ${_branding.nextTermStartDate}'),
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.2),
                  ),
                  if (_branding.showFeesOnReport)
                    pw.Text(
                      'Fees Paid: UGX ${_ugxFormat.format(fees['paid'])}   |   Balance Due: UGX ${_ugxFormat.format(fees['balance'])}',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 8.2,
                        color: (fees['balance'] ?? 0) > 0
                            ? PdfColor.fromHex('#B91C1C')
                            : PdfColor.fromHex('#047857'),
                      ),
                    ),
                ],
              ),
            ),
            pw.SizedBox(height: 5),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(5),
              color: PdfColor.fromHex('#F8FAFC'),
              child: pw.Text(
                gradingKeyText,
                style: const pw.TextStyle(fontSize: 7.0, color: PdfColors.grey700),
              ),
            ),
            pw.Spacer(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('___________________________', style: const pw.TextStyle(fontSize: 8.5)),
                    pw.SizedBox(height: 2),
                    pw.Text('Class Teacher Signature', style: const pw.TextStyle(fontSize: 8.5)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('___________________________', style: const pw.TextStyle(fontSize: 8.5)),
                    pw.SizedBox(height: 2),
                    pw.Text('Headteacher Signature & Stamp', style: const pw.TextStyle(fontSize: 8.5)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 5),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  _sanitizePdfText('Official Academic Record - ${_branding.schoolName}'),
                  style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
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
        );
      },
    );
  }

  Future<Uint8List> _buildReportsPdf(List<Map<String, dynamic>> targetStudents) async {
    final freshBranding = await SchoolBranding.load();
    _branding = freshBranding;
    await _loadClassStudentsAndMarks(toggleSpinner: false);

    final pdf = pw.Document();
    final classRow = _classes.firstWhere(
      (c) => c['id'] == _selectedClassId,
      orElse: () => {'name': '-'},
    );
    final examName = _selectedExamSetName();

    for (final student in targetStudents) {
      pdf.addPage(_buildSingleStudentPage(student, classRow, examName));
    }
    return pdf.save();
  }

  void _openPdfPreview(List<Map<String, dynamic>> targetStudents, String title, String fileName) {
    final isPhone = MediaQuery.sizeOf(context).width < 650;
    showDialog(
      context: context,
      builder: (ctx) {
        final content = Column(
          children: [
            Container(
              color: _navy,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(Icons.picture_as_pdf_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: PdfPreview(
                build: (format) => _buildReportsPdf(targetStudents),
                pdfFileName: fileName,
              ),
            ),
          ],
        );

        if (isPhone) {
          return Dialog.fullscreen(
            backgroundColor: _pageBg,
            child: content,
          );
        }

        return Dialog(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          insetPadding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 880,
            height: 740,
            child: content,
          ),
        );
      },
    );
  }

  void _openBrandingSettingsDialog() {
    final nameCtrl = TextEditingController(text: _branding.schoolName);
    final mottoCtrl = TextEditingController(text: _branding.motto);
    final addressCtrl = TextEditingController(text: _branding.address);
    final phoneCtrl = TextEditingController(text: _branding.phone);
    final emailCtrl = TextEditingController(text: _branding.email);
    final unebCtrl = TextEditingController(text: _branding.unebCenterNo);
    final logoCtrl = TextEditingController(text: _branding.logoPath);
    final termEndCtrl = TextEditingController(text: _branding.termEndDate);
    final nextTermCtrl = TextEditingController(text: _branding.nextTermStartDate);
    bool showFees = _branding.showFeesOnReport;
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final stackFields = MediaQuery.sizeOf(context).width < 600;
          return _dialogShell(
            context: ctx,
            title: 'Letterhead & Report Dates',
            subtitle: 'Customize school identity printed on CBC report cards',
            icon: Icons.business_rounded,
            maxWidth: 540,
            body: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: _inputDeco('School Name *', icon: Icons.school_outlined),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: mottoCtrl,
                  decoration: _inputDeco('School Motto', icon: Icons.format_quote_rounded),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: addressCtrl,
                  decoration: _inputDeco('Postal / Physical Address', icon: Icons.location_on_outlined),
                ),
                const SizedBox(height: 10),
                _responsivePair(
                  stack: stackFields,
                  first: TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: _inputDeco('Phone Contact', icon: Icons.phone_outlined),
                  ),
                  second: TextField(
                    controller: unebCtrl,
                    decoration: _inputDeco('UNEB Center No.', icon: Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: _inputDeco('School Email', icon: Icons.email_outlined),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: logoCtrl,
                  decoration: _inputDeco(
                    'School Logo File Path (PNG/JPG)',
                    hint: r'C:\school\logo.png',
                    icon: Icons.image_outlined,
                  ),
                ),
                const SizedBox(height: 10),
                _responsivePair(
                  stack: stackFields,
                  first: TextField(
                    controller: termEndCtrl,
                    decoration: _inputDeco(
                      'Term Closing Date',
                      hint: 'e.g. 04 Dec 2026',
                      icon: Icons.event_outlined,
                    ),
                  ),
                  second: TextField(
                    controller: nextTermCtrl,
                    decoration: _inputDeco(
                      'Next Term Begins',
                      hint: 'e.g. 01 Feb 2027',
                      icon: Icons.calendar_today_outlined,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _border),
                  ),
                  child: SwitchListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    activeThumbColor: _teal,
                    title: const Text(
                      'Show Bursar Fee Balance on Report Cards',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _navy),
                    ),
                    subtitle: const Text(
                      'Displays fees paid & balance due in the term summary box',
                      style: TextStyle(fontSize: 11.5, color: _muted),
                    ),
                    value: showFees,
                    onChanged: (val) => setDialogState(() => showFees = val),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        setDialogState(() => saving = true);
                        try {
                          await SchoolBranding.save(
                            schoolName: nameCtrl.text.trim().isEmpty
                                ? 'SkulEdu Secondary School'
                                : nameCtrl.text.trim(),
                            motto: mottoCtrl.text.trim(),
                            address: addressCtrl.text.trim(),
                            phone: phoneCtrl.text.trim(),
                            email: emailCtrl.text.trim(),
                            unebCenterNo: unebCtrl.text.trim(),
                            logoPath: logoCtrl.text.trim(),
                            termEndDate: termEndCtrl.text.trim(),
                            nextTermStartDate: nextTermCtrl.text.trim(),
                            showFeesOnReport: showFees,
                          );
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _loadReportData();
                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            const SnackBar(
                              content: Text('School branding & report card settings saved!'),
                            ),
                          );
                        } finally {
                          if (ctx.mounted) setDialogState(() => saving = false);
                        }
                      },
                icon: saving
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.save_rounded, size: 17),
                label: Text(saving ? 'Saving...' : 'Save Settings'),
              ),
            ],
          );
        },
      ),
    ).then((_) {
      nameCtrl.dispose();
      mottoCtrl.dispose();
      addressCtrl.dispose();
      phoneCtrl.dispose();
      emailCtrl.dispose();
      unebCtrl.dispose();
      logoCtrl.dispose();
      termEndCtrl.dispose();
      nextTermCtrl.dispose();
    });
  }

  InputDecoration _inputDeco(String label, {String? hint, IconData? icon}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      prefixIcon: icon != null ? Icon(icon, size: 18, color: _muted) : null,
      filled: true,
      fillColor: Colors.white,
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
        borderSide: const BorderSide(color: _teal, width: 1.5),
      ),
    );
  }

  Widget _tag({
    required String text,
    required Color color,
    required Color bg,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? action,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: const BoxDecoration(
              color: _surface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: _muted, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: _navy,
            ),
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
    );
  }

  Widget _responsivePair({
    required bool stack,
    required Widget first,
    required Widget second,
    double spacing = 10,
  }) {
    if (stack) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          first,
          SizedBox(height: spacing),
          second,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: first),
        SizedBox(width: spacing),
        Expanded(child: second),
      ],
    );
  }

  Widget _dialogShell({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required Widget body,
    required List<Widget> actions,
    double maxWidth = 540,
  }) {
    final screen = MediaQuery.sizeOf(context);
    final isPhone = screen.width < 600;
    return Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: EdgeInsets.symmetric(
        horizontal: isPhone ? 12 : 24,
        vertical: isPhone ? 16 : 24,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: screen.height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
              color: _navy,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: Colors.white, size: 19),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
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

  Widget _bannerStat(String label, String value, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: Colors.white.withValues(alpha: 0.78),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              value,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClassDropdown() {
    return DropdownButtonFormField<String>(
      key: ValueKey('rc_class_$_selectedClassId'),
      initialValue: _selectedClassId,
      isExpanded: true,
      decoration: _inputDeco('Select Class'),
      items: _classes
          .map(
            (c) => DropdownMenuItem(
              value: c['id'] as String,
              child: Text(c['name'].toString(), overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: (val) {
        setState(() {
          _selectedClassId = val;
          _selectedStreamId = null;
        });
        _loadClassStudentsAndMarks();
      },
    );
  }

  Widget _buildStreamDropdown(List<Map<String, dynamic>> classStreams) {
    return DropdownButtonFormField<String?>(
      key: ValueKey('rc_stream_${_selectedClassId}_$_selectedStreamId'),
      initialValue: _selectedStreamId,
      isExpanded: true,
      decoration: _inputDeco('Stream'),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('All Streams'),
        ),
        ...classStreams.map(
          (s) => DropdownMenuItem<String?>(
            value: s['id'].toString(),
            child: Text((s['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
      onChanged: (val) => setState(() => _selectedStreamId = val),
    );
  }

  Widget _buildExamSetDropdown() {
    return DropdownButtonFormField<String>(
      key: ValueKey('rc_exam_$_selectedExamSetId'),
      initialValue: _selectedExamSetId,
      isExpanded: true,
      decoration: _inputDeco('Primary Assessment Set'),
      items: _examSets.map((e) {
        final tId = (e['term_id'] ?? '').toString();
        final tLabel = _allTerms.length > 1 && tId.isNotEmpty
            ? _resolveTermLabelForTermId(tId, _allTerms, _allYears)
            : '';
        final text = tLabel.isNotEmpty ? '${e['name']} ($tLabel)' : e['name'].toString();
        return DropdownMenuItem(
          value: e['id'] as String,
          child: Text(text, overflow: TextOverflow.ellipsis),
        );
      }).toList(),
      onChanged: (val) {
        setState(() => _selectedExamSetId = val);
        _loadClassStudentsAndMarks();
      },
    );
  }

  Widget _buildRecentSearchChips() {
    if (_searchHistory.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          'Recent:',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: _muted,
          ),
        ),
        ..._searchHistory.map(
          (term) => ActionChip(
            visualDensity: VisualDensity.compact,
            backgroundColor: _surface,
            side: const BorderSide(color: _border),
            avatar: const Icon(Icons.history_rounded, size: 14, color: _muted),
            label: Text(term, style: const TextStyle(fontSize: 11.5, color: _navy)),
            onPressed: () async {
              _searchCtrl.text = term;
              await _onSearchTextChanged(term);
            },
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          ),
          onPressed: _clearSearchHistory,
          child: const Text('Clear', style: TextStyle(fontSize: 11.5)),
        ),
      ],
    );
  }

  Widget _buildMobileLearnerCard({
    required Map<String, dynamic> student,
    required String selectedClassLevel,
  }) {
    final studentId = student['id'].toString();
    final fullName = '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.trim();
    final regNo = (student['registration_no'] ?? '-').toString();
    final streamName = _studentStreamName(student);
    final studentMarks = _marksForStudent(studentId);
    final hasAnyMarks = studentMarks.isNotEmpty;

    double avg = 0;
    if (hasAnyMarks) {
      final sum = studentMarks.fold(
        0.0,
        (prev, m) => prev + (m['score'] as num).toDouble(),
      );
      avg = sum / studentMarks.length;
    }
    final grade = hasAnyMarks ? _resolveGradeAndRemark(avg, selectedClassLevel).grade : '-';

    final fees = _computeStudentFeeSummary(student);
    final feeBalance = fees['balance'] ?? 0.0;

    final att = _attendanceByStudent[studentId];
    final attTotal = att?['total'] ?? 0;
    final attAttended = att?['attended'] ?? 0;
    final attPct = attTotal > 0 ? ((attAttended / attTotal) * 100).round() : 0;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetailedLearnerReportPage(student),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: hasAnyMarks ? _tealBg : _surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: hasAnyMarks ? _teal.withValues(alpha: 0.35) : _border,
                      ),
                    ),
                    child: Text(
                      _learnerAvatarLetters(student),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: hasAnyMarks ? _teal : _muted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fullName.isEmpty ? 'Unnamed Learner' : fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: _navy,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                regNo,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11.5, color: _muted),
                              ),
                            ),
                            if (streamName.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              _tag(text: streamName, color: _info, bg: _infoBg),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  _tag(
                    text: hasAnyMarks
                        ? 'Ready (${studentMarks.length})'
                        : 'Pending',
                    color: hasAnyMarks ? _success : _warn,
                    bg: hasAnyMarks ? _successBg : _warnBg,
                    icon: hasAnyMarks ? Icons.check_circle_rounded : Icons.schedule_rounded,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: _surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'AVERAGE',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: _muted,
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            hasAnyMarks ? '${avg.toStringAsFixed(1)}% ($grade)' : 'Awaiting',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: hasAnyMarks ? _teal : _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(width: 1, height: 26, color: _border, margin: const EdgeInsets.symmetric(horizontal: 8)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ATTENDANCE',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: _muted,
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            attTotal > 0 ? '$attAttended/$attTotal ($attPct%)' : 'None',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: attTotal > 0
                                  ? (attPct >= 75 ? _success : _warn)
                                  : _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(width: 1, height: 26, color: _border, margin: const EdgeInsets.symmetric(horizontal: 8)),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'FEE BALANCE',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: _muted,
                              letterSpacing: 0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            feeBalance <= 0
                                ? 'Cleared'
                                : 'UGX ${_ugxFormat.format(feeBalance)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: feeBalance > 0 ? _danger : _success,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _navy,
                        side: const BorderSide(color: _border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                      ),
                      onPressed: () => _openDetailedLearnerReportPage(student),
                      icon: const Icon(Icons.visibility_rounded, size: 16),
                      label: const Text('View Marks', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _navy,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 9),
                      ),
                      onPressed: () => _openPdfPreview(
                        [student],
                        'Report Card - $fullName',
                        '${_branding.schoolName}_${student['registration_no']}_CBC_Report.pdf'
                            .replaceAll('/', '_')
                            .replaceAll(' ', '_'),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: const Text('PDF', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneLayout({
    required String classScopeLabel,
    required String selectedClassLevel,
    required List<Map<String, dynamic>> classStreams,
    required List<Map<String, dynamic>> streamScopedStudents,
    required List<Map<String, dynamic>> filteredStudents,
    required List<Map<String, dynamic>> learnersWithEnteredMarks,
  }) {
    final pendingCount = streamScopedStudents.length - learnersWithEnteredMarks.length;
    final hasCustomScale = _scalesForClassLevel(selectedClassLevel).isNotEmpty;
    final activeFilterCount = (_selectedStreamId != null ? 1 : 0) + (_onlyEnteredSubjects ? 1 : 0);

    return ColoredBox(
      color: _pageBg,
      child: Column(
        children: [
          if (_isLoading)
            const LinearProgressIndicator(
              minHeight: 2.5,
              color: _teal,
              backgroundColor: _border,
            ),
          Expanded(
            child: RefreshIndicator(
              color: _teal,
              onRefresh: _loadReportData,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  12,
                  widget.embedded ? 10 : 12,
                  12,
                  streamScopedStudents.isNotEmpty ? 16 : 24,
                ),
                children: [
                  // Compact Navy Summary Banner
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _navy,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'CBC Report Cards',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$classScopeLabel  •  ${_selectedExamSetName()}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.85),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      _tag(
                                        text: _termLabel,
                                        color: Colors.white,
                                        bg: Colors.white.withValues(alpha: 0.14),
                                        icon: Icons.calendar_month_rounded,
                                      ),
                                      _tag(
                                        text: hasCustomScale
                                            ? '${selectedClassLevel.toUpperCase()} Scale'
                                            : 'NCDC A–E',
                                        color: const Color(0xFF99F6E4),
                                        bg: _teal.withValues(alpha: 0.28),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Refresh Marks',
                              onPressed: _loadReportData,
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(alpha: 0.1),
                                foregroundColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.refresh_rounded, size: 19),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: 'Letterhead & Dates',
                              onPressed: _openBrandingSettingsDialog,
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(alpha: 0.1),
                                foregroundColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.business_rounded, size: 19),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _bannerStat('Learners', '${streamScopedStudents.length}', const Color(0xFF38BDF8)),
                            const SizedBox(width: 8),
                            _bannerStat('Ready', '${learnersWithEnteredMarks.length}', const Color(0xFF34D399)),
                            const SizedBox(width: 8),
                            _bannerStat('Pending', '$pendingCount', const Color(0xFFFBBF24)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Search + Collapsible Filter Toggle Row
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: _onSearchTextChanged,
                          onSubmitted: _saveSearchTerm,
                          decoration: InputDecoration(
                            hintText: 'Search learner or LIN...',
                            prefixIcon: const Icon(Icons.search_rounded, size: 19, color: _muted),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded, size: 18),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            isDense: true,
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: _border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: _border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: _teal, width: 1.5),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Material(
                        color: (_showMobileFilters || activeFilterCount > 0) ? _navy : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => _showMobileFilters = !_showMobileFilters),
                          child: Container(
                            height: 44,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: (_showMobileFilters || activeFilterCount > 0) ? _navy : _border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 18,
                                  color: (_showMobileFilters || activeFilterCount > 0)
                                      ? Colors.white
                                      : _navy,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  activeFilterCount > 0 ? 'Filters ($activeFilterCount)' : 'Filters',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: (_showMobileFilters || activeFilterCount > 0)
                                        ? Colors.white
                                        : _navy,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Collapsible Filter Panel
                  AnimatedCrossFade(
                    duration: const Duration(milliseconds: 200),
                    crossFadeState: _showMobileFilters
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    firstChild: const SizedBox.shrink(),
                    secondChild: Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildClassDropdown(),
                          const SizedBox(height: 10),
                          _buildStreamDropdown(classStreams),
                          const SizedBox(height: 10),
                          _buildExamSetDropdown(),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                              color: _surface,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: _border),
                            ),
                            child: SwitchListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                              activeThumbColor: _teal,
                              title: const Text(
                                'Entered Subjects Only',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: _navy,
                                ),
                              ),
                              subtitle: const Text(
                                'Hide pending unentered subjects on reports',
                                style: TextStyle(fontSize: 11, color: _muted),
                              ),
                              value: _onlyEnteredSubjects,
                              onChanged: (val) => setState(() => _onlyEnteredSubjects = val),
                            ),
                          ),
                          if (_searchHistory.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            _buildRecentSearchChips(),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Active Learner List Header
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(
                      children: [
                        Text(
                          filteredStudents.length == streamScopedStudents.length
                              ? '${filteredStudents.length} ${filteredStudents.length == 1 ? 'Learner' : 'Learners'}'
                              : 'Showing ${filteredStudents.length} of ${streamScopedStudents.length}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: _navy,
                          ),
                        ),
                        const Spacer(),
                        if (_onlyEnteredSubjects)
                          _tag(
                            text: 'Entered Only',
                            color: _teal,
                            bg: _tealBg,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (filteredStudents.isEmpty)
                    _emptyState(
                      icon: Icons.assignment_outlined,
                      title: 'No learners found',
                      subtitle: _searchQuery.isNotEmpty
                          ? 'No active learner matches "$_searchQuery". Try clearing search or changing class.'
                          : 'No active learners found in $classScopeLabel.',
                      action: _searchQuery.isNotEmpty
                          ? OutlinedButton.icon(
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              label: const Text('Clear Search'),
                            )
                          : null,
                    )
                  else
                    for (int i = 0; i < filteredStudents.length; i++) ...[
                      _buildMobileLearnerCard(
                        student: filteredStudents[i],
                        selectedClassLevel: selectedClassLevel,
                      ),
                      if (i < filteredStudents.length - 1) const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
          ),
          // Sticky Safe-Area Batch Print Bar
          if (streamScopedStudents.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: const Border(top: BorderSide(color: _border)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _navy,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: _border,
                            disabledForegroundColor: _muted,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: learnersWithEnteredMarks.isEmpty
                              ? null
                              : () => _openPdfPreview(
                                    learnersWithEnteredMarks,
                                    'Ready Report Cards - $classScopeLabel (${learnersWithEnteredMarks.length})',
                                    '${_branding.schoolName}_${classScopeLabel}_Ready_Reports.pdf'
                                        .replaceAll(' ', '_'),
                                  ),
                          icon: const Icon(Icons.verified_rounded, size: 17),
                          label: Text(
                            'Print Ready (${learnersWithEnteredMarks.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _teal,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onPressed: () => _openPdfPreview(
                            streamScopedStudents,
                            'All Report Cards - $classScopeLabel (${streamScopedStudents.length})',
                            '${_branding.schoolName}_${classScopeLabel}_CBC_Report_Cards.pdf'
                                .replaceAll(' ', '_'),
                          ),
                          icon: const Icon(Icons.print_rounded, size: 17),
                          label: Text(
                            'Print All (${streamScopedStudents.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout({
    required double screenWidth,
    required double outerPadding,
    required String classScopeLabel,
    required String selectedClassLevel,
    required List<Map<String, dynamic>> classStreams,
    required List<Map<String, dynamic>> streamScopedStudents,
    required List<Map<String, dynamic>> filteredStudents,
    required List<Map<String, dynamic>> learnersWithEnteredMarks,
  }) {
    final hasCustomScale = _scalesForClassLevel(selectedClassLevel).isNotEmpty;

    return ColoredBox(
      color: _pageBg,
      child: Column(
        children: [
          if (_isLoading)
            const LinearProgressIndicator(
              minHeight: 2.5,
              color: _teal,
              backgroundColor: _border,
            ),
          Expanded(
            child: Scrollbar(
              controller: _verticalScrollController,
              thumbVisibility: true,
              trackVisibility: true,
              child: SingleChildScrollView(
                controller: _verticalScrollController,
                padding: EdgeInsets.all(outerPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.025),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(width: 210, child: _buildClassDropdown()),
                          SizedBox(width: 175, child: _buildStreamDropdown(classStreams)),
                          SizedBox(width: 230, child: _buildExamSetDropdown()),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _navy,
                              side: const BorderSide(color: _border),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                            ),
                            onPressed: _loadReportData,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: const Text('Refresh Marks'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _navy,
                              side: const BorderSide(color: _border),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                            ),
                            onPressed: _openBrandingSettingsDialog,
                            icon: const Icon(Icons.business_rounded, size: 18),
                            label: const Text('Letterhead & Dates'),
                          ),
                          if (learnersWithEnteredMarks.isNotEmpty)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _navy,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              ),
                              onPressed: () => _openPdfPreview(
                                learnersWithEnteredMarks,
                                'Ready Report Cards - $classScopeLabel (${learnersWithEnteredMarks.length} With Marks)',
                                '${_branding.schoolName}_${classScopeLabel}_Ready_Reports.pdf'
                                    .replaceAll(' ', '_'),
                              ),
                              icon: const Icon(Icons.verified_rounded, size: 18),
                              label: Text('Print Ready (${learnersWithEnteredMarks.length})'),
                            ),
                          if (streamScopedStudents.isNotEmpty)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _teal,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                              ),
                              onPressed: () => _openPdfPreview(
                                streamScopedStudents,
                                'All Report Cards - $classScopeLabel (${streamScopedStudents.length} Learners)',
                                '${_branding.schoolName}_${classScopeLabel}_CBC_Report_Cards.pdf'
                                    .replaceAll(' ', '_'),
                              ),
                              icon: const Icon(Icons.print_rounded, size: 18),
                              label: Text('Print All (${streamScopedStudents.length})'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.025),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_branding.schoolName} - Live NCDC CBC Report Cards',
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      color: _navy,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Reports update immediately as marks & daily attendance are saved — using ${hasCustomScale ? 'custom ${selectedClassLevel.toUpperCase()} grading bands' : 'default NCDC A-E grading'}.',
                                    style: const TextStyle(fontSize: 12, color: _muted),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  FilterChip(
                                    selected: _onlyEnteredSubjects,
                                    selectedColor: _tealBg,
                                    checkmarkColor: _teal,
                                    side: BorderSide(
                                      color: _onlyEnteredSubjects ? _teal : _border,
                                    ),
                                    label: const Text(
                                      'Entered Subjects Only',
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                    onSelected: (val) => setState(() => _onlyEnteredSubjects = val),
                                  ),
                                  if (_allStudents.isNotEmpty)
                                    SizedBox(
                                      width: 280,
                                      child: TextField(
                                        controller: _searchCtrl,
                                        onChanged: _onSearchTextChanged,
                                        onSubmitted: _saveSearchTerm,
                                        decoration: InputDecoration(
                                          hintText: 'Search learner name or LIN...',
                                          prefixIcon: const Icon(Icons.search_rounded, size: 18, color: _muted),
                                          suffixIcon: _searchQuery.isNotEmpty
                                              ? IconButton(
                                                  icon: const Icon(Icons.clear_rounded, size: 17),
                                                  onPressed: () {
                                                    _searchCtrl.clear();
                                                    setState(() => _searchQuery = '');
                                                  },
                                                )
                                              : null,
                                          isDense: true,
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
                                            borderSide: const BorderSide(color: _teal, width: 1.5),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                          if (_searchHistory.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            _buildRecentSearchChips(),
                          ],
                          const Divider(height: 22, color: _border),
                          filteredStudents.isEmpty
                              ? _emptyState(
                                  icon: Icons.assignment_outlined,
                                  title: 'No active students found',
                                  subtitle: 'No active learners match the selected class, stream, or search query.',
                                )
                              : Scrollbar(
                                  controller: _horizontalScrollController,
                                  thumbVisibility: true,
                                  trackVisibility: true,
                                  child: SingleChildScrollView(
                                    controller: _horizontalScrollController,
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minWidth: (screenWidth - 140).clamp(760, 1400),
                                      ),
                                      child: DataTable(
                                        showCheckboxColumn: false,
                                        headingRowColor: WidgetStateProperty.all(const Color(0xFFF1F5F9)),
                                        columns: const [
                                          DataColumn(label: Text('#', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('Learner Name', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('LIN / Reg No', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('Stream', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('Attendance', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('Report Status', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('Current Avg / Grade', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('Fee Balance', style: TextStyle(fontWeight: FontWeight.bold))),
                                          DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                                        ],
                                        rows: List.generate(filteredStudents.length, (index) {
                                          final student = filteredStudents[index];
                                          final studentId = student['id'].toString();
                                          final streamName = _studentStreamName(student);
                                          final studentMarks = _marksForStudent(studentId);
                                          double avg = 0;
                                          if (studentMarks.isNotEmpty) {
                                            final sum = studentMarks.fold(
                                              0.0,
                                              (prev, m) => prev + (m['score'] as num).toDouble(),
                                            );
                                            avg = sum / studentMarks.length;
                                          }
                                          final grade = studentMarks.isNotEmpty
                                              ? _resolveGradeAndRemark(avg, selectedClassLevel).grade
                                              : '-';
                                          final fees = _computeStudentFeeSummary(student);
                                          final hasAnyMarks = studentMarks.isNotEmpty;
                                          final att = _attendanceByStudent[studentId];
                                          final attTotal = att?['total'] ?? 0;
                                          final attAttended = att?['attended'] ?? 0;
                                          final attPct = attTotal > 0 ? ((attAttended / attTotal) * 100).round() : 0;

                                          return DataRow(
                                            onSelectChanged: (_) => _openDetailedLearnerReportPage(student),
                                            cells: [
                                              DataCell(Text('${index + 1}')),
                                              DataCell(Text(
                                                '${student['first_name']} ${student['last_name']}',
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: _navy,
                                                ),
                                              )),
                                              DataCell(Text((student['registration_no'] ?? '-').toString())),
                                              DataCell(
                                                streamName.isEmpty
                                                    ? const Text('-', style: TextStyle(color: _muted))
                                                    : _tag(text: streamName, color: _info, bg: _infoBg),
                                              ),
                                              DataCell(
                                                Text(
                                                  attTotal > 0 ? '$attAttended/$attTotal ($attPct%)' : 'No records',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: attTotal > 0 ? FontWeight.w600 : FontWeight.normal,
                                                    color: attTotal > 0
                                                        ? (attPct >= 75 ? _success : _warn)
                                                        : _muted,
                                                  ),
                                                ),
                                              ),
                                              DataCell(
                                                _tag(
                                                  text: hasAnyMarks
                                                      ? 'Ready (${studentMarks.length} ${studentMarks.length == 1 ? 'Subject' : 'Subjects'})'
                                                      : '0 Subjects Yet',
                                                  color: hasAnyMarks ? _teal : _muted,
                                                  bg: hasAnyMarks ? _tealBg : _surface,
                                                ),
                                              ),
                                              DataCell(Text(
                                                !hasAnyMarks
                                                    ? 'Awaiting Marks'
                                                    : '${avg.toStringAsFixed(1)}% ($grade)',
                                                style: TextStyle(
                                                  fontWeight: hasAnyMarks ? FontWeight.w600 : FontWeight.normal,
                                                  color: hasAnyMarks ? _teal : _muted,
                                                ),
                                              )),
                                              DataCell(Text(
                                                'UGX ${_ugxFormat.format(fees['balance'])}',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                  color: (fees['balance'] ?? 0) > 0 ? _danger : _success,
                                                ),
                                              )),
                                              DataCell(
                                                Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    OutlinedButton.icon(
                                                      style: OutlinedButton.styleFrom(
                                                        foregroundColor: _navy,
                                                        side: const BorderSide(color: _border),
                                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                      ),
                                                      onPressed: () => _openDetailedLearnerReportPage(student),
                                                      icon: const Icon(Icons.visibility_rounded, size: 15),
                                                      label: const Text('View Marks', style: TextStyle(fontSize: 12)),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    ElevatedButton.icon(
                                                      style: ElevatedButton.styleFrom(
                                                        backgroundColor: _navy,
                                                        foregroundColor: Colors.white,
                                                        elevation: 0,
                                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                      ),
                                                      onPressed: () => _openPdfPreview(
                                                        [student],
                                                        'Report Card - ${student['first_name']} ${student['last_name']}',
                                                        '${_branding.schoolName}_${student['registration_no']}_CBC_Report.pdf'
                                                            .replaceAll('/', '_')
                                                            .replaceAll(' ', '_'),
                                                      ),
                                                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 15),
                                                      label: const Text('PDF', style: TextStyle(fontSize: 12)),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          );
                                        }),
                                      ),
                                    ),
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 650;
    final outerPadding = widget.embedded ? 16.0 : 28.0;

    final selectedClassRow = _classes.firstWhere(
      (c) => c['id'] == _selectedClassId,
      orElse: () => {'name': 'Class', 'level': ''},
    );
    final selectedClassName = (selectedClassRow['name'] ?? 'Class').toString();
    final selectedClassLevel = (selectedClassRow['level'] ?? '').toString();
    final selectedStreamLabel =
        _selectedStreamId != null ? (_streamNamesById[_selectedStreamId!] ?? '') : '';

    final streamScopedStudents = _selectedStreamId == null
        ? _students
        : _students
            .where((s) => s['current_stream_id']?.toString() == _selectedStreamId)
            .toList();

    final filteredStudents = streamScopedStudents.where((s) {
      if (_searchQuery.isEmpty) return true;
      final fullName = '${s['first_name']} ${s['last_name']}'.toLowerCase();
      final regNo = (s['registration_no'] ?? '').toString().toLowerCase();
      return fullName.contains(_searchQuery) || regNo.contains(_searchQuery);
    }).toList();

    final learnersWithEnteredMarks = streamScopedStudents
        .where((s) => _marksForStudent(s['id'].toString()).isNotEmpty)
        .toList();

    final classStreams = _streamsForSelectedClass;
    final classScopeLabel = selectedStreamLabel.isNotEmpty
        ? '$selectedClassName ($selectedStreamLabel)'
        : selectedClassName;

    if (isPhone) {
      return _buildPhoneLayout(
        classScopeLabel: classScopeLabel,
        selectedClassLevel: selectedClassLevel,
        classStreams: classStreams,
        streamScopedStudents: streamScopedStudents,
        filteredStudents: filteredStudents,
        learnersWithEnteredMarks: learnersWithEnteredMarks,
      );
    }

    return _buildDesktopLayout(
      screenWidth: screenWidth,
      outerPadding: outerPadding,
      classScopeLabel: classScopeLabel,
      selectedClassLevel: selectedClassLevel,
      classStreams: classStreams,
      streamScopedStudents: streamScopedStudents,
      filteredStudents: filteredStudents,
      learnersWithEnteredMarks: learnersWithEnteredMarks,
    );
  }
}