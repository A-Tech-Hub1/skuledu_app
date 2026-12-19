import 'package:flutter/material.dart';
import '../database/local_db.dart';

class StudentDetailScreen extends StatefulWidget {
  final Map<String, dynamic> student;
  final VoidCallback? onNavigateToMarks;
  final VoidCallback? onNavigateToFees;
  final VoidCallback? onNavigateToReportCard;

  const StudentDetailScreen({
    super.key,
    required this.student,
    this.onNavigateToMarks,
    this.onNavigateToFees,
    this.onNavigateToReportCard,
  });

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  static const Color _navy = Color(0xFF0B2942);
  static const Color _teal = Color(0xFF00A896);
  static const Color _tealBg = Color(0xFFE6F7F5);
  static const Color _purple = Color(0xFF7C3AED);
  static const Color _blue = Color(0xFF1D4ED8);
  static const Color _info = Color(0xFF0369A1);
  static const Color _infoBg = Color(0xFFE0F2FE);
  static const Color _amber = Color(0xFFD97706);
  static const Color _success = Color(0xFF047857);
  static const Color _successBg = Color(0xFFECFDF5);
  static const Color _warn = Color(0xFFB45309);
  static const Color _warnBg = Color(0xFFFFFBEB);
  static const Color _danger = Color(0xFFB91C1C);
  static const Color _dangerBg = Color(0xFFFEF2F2);
  static const Color _surface = Color(0xFFF8FAFC);
  static const Color _border = Color(0xFFE2E8F0);
  static const Color _muted = Color(0xFF64748B);
  static const Color _pageBg = Color(0xFFF4F7FB);

  final ScrollController _pageVertCtrl = ScrollController();
  final ScrollController _marksHorizCtrl = ScrollController();
  final ScrollController _paymentsHorizCtrl = ScrollController();

  String _className = '-';
  String _currentTermId = '';
  String _activeTermLabel = 'Current Term';
  bool _showAllTermsHistory = false;

  List<Map<String, dynamic>> _allMarksEnriched = List.empty();
  List<Map<String, dynamic>> _allPayments = List.empty();
  Map<String, String> _termNames = {};

  double _grossFee = 0;
  double _discount = 0;
  double _mandatoryCharge = 0;
  double _netBilled = 0;
  double _totalPaid = 0;
  double _balance = 0;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadStudentFullRecord();
  }

  @override
  void dispose() {
    _pageVertCtrl.dispose();
    _marksHorizCtrl.dispose();
    _paymentsHorizCtrl.dispose();
    super.dispose();
  }

  String _formatUgx(double amount) {
    final str = amount.round().toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    return 'UGX ${str.replaceAllMapped(reg, (m) => '${m[1]},')}';
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'L';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  String _paymentModeLabel(String? raw) {
    switch ((raw ?? 'cash').toLowerCase()) {
      case 'bank_transfer':
        return 'Bank / Cheque';
      case 'mtn_momo':
        return 'MTN MoMo';
      case 'airtel_money':
        return 'Airtel Money';
      default:
        return (raw ?? 'cash').toString().toUpperCase();
    }
  }

  Color _gradeAccent(String grade) {
    switch (grade.trim().toUpperCase()) {
      case 'A':
      case 'D1':
      case 'D2':
        return _success;
      case 'B':
      case 'C3':
      case 'C4':
        return _teal;
      case 'C':
      case 'C5':
      case 'C6':
        return _info;
      case 'D':
      case 'P7':
      case 'P8':
        return _warn;
      case '-':
      case '':
        return _muted;
      default:
        return _danger;
    }
  }

  Color _gradeBg(String grade) {
    switch (grade.trim().toUpperCase()) {
      case 'A':
      case 'D1':
      case 'D2':
        return _successBg;
      case 'B':
      case 'C3':
      case 'C4':
        return _tealBg;
      case 'C':
      case 'C5':
      case 'C6':
        return _infoBg;
      case 'D':
      case 'P7':
      case 'P8':
        return _warnBg;
      case '-':
      case '':
        return _surface;
      default:
        return _dangerBg;
    }
  }

  Future<void> _loadStudentFullRecord() async {
    final db = await LocalDatabase.instance.database;
    final student = widget.student;
    final studentId = student['id'].toString();
    final classId = student['current_class_id']?.toString();
    final section = (student['section'] ?? 'day').toString().toLowerCase();

    String className = '-';
    if (classId != null && classId.isNotEmpty) {
      final cls =
          await db.query('classes', where: 'id = ?', whereArgs: [classId]);
      if (cls.isNotEmpty) className = (cls.first['name'] ?? '-').toString();
    }

    final years = await db.query('academic_years', where: 'is_current = 1');
    final allYears = await db.query('academic_years');
    final yearNames = {
      for (final y in allYears) y['id'].toString(): (y['name'] ?? '').toString(),
    };

    final allTerms = await db.query('terms');
    final termNames = <String, String>{};
    for (final t in allTerms) {
      final yName = yearNames[t['academic_year_id']?.toString() ?? ''] ?? '';
      final tName = (t['name'] ?? '').toString();
      termNames[t['id'].toString()] =
          yName.isNotEmpty ? '$yName • $tName' : tName;
    }

    final terms = await db.query('terms', where: 'is_current = 1');
    String termId = '';
    String termLabel = 'No Active Term';
    if (years.isNotEmpty && terms.isNotEmpty) {
      termId = terms.first['id'].toString();
      termLabel = '${years.first['name']} • ${terms.first['name']}';
    } else if (terms.isNotEmpty) {
      termId = terms.first['id'].toString();
      termLabel = terms.first['name'].toString();
    }

    final subjects = await db.query('subjects');
    final subjectNames = {
      for (final s in subjects) s['id'].toString(): (s['name'] ?? '').toString(),
    };
    final examSets = await db.query('exam_sets');
    final examNames = {
      for (final e in examSets) e['id'].toString(): (e['name'] ?? '').toString(),
    };

    final rawMarks = await db.query(
      'marks',
      where: 'student_id = ?',
      whereArgs: [studentId],
      orderBy: 'updated_at DESC',
    );

    final enrichedMarks = rawMarks.map((m) {
      final a1 = m['aoi_1'] != null ? (m['aoi_1'] as num).toDouble() : null;
      final a2 = m['aoi_2'] != null ? (m['aoi_2'] as num).toDouble() : null;
      final a3 = m['aoi_3'] != null ? (m['aoi_3'] as num).toDouble() : null;

      final validAois = [
        ?a1,
        ?a2,
        ?a3,
      ];

      final avgBefore20 = validAois.isEmpty
          ? 0.0
          : validAois.reduce((a, b) => a + b) / validAois.length;
      final aoi20 = (avgBefore20 / 3.0) * 20.0;
      final eotRaw =
          m['eot_score'] != null ? (m['eot_score'] as num).toDouble() : 0.0;
      final eot80 = (eotRaw / 100.0) * 80.0;
      final totalScore = (m['score'] as num?)?.toDouble() ?? (aoi20 + eot80);

      return {
        ...m,
        'subject_name':
            subjectNames[m['subject_id']?.toString() ?? ''] ?? 'Subject',
        'exam_name':
            examNames[m['exam_set_id']?.toString() ?? ''] ?? 'Assessment',
        'term_label': termNames[m['term_id']?.toString() ?? ''] ?? '-',
        'aoi_count': validAois.length,
        'avg_before_20': avgBefore20,
        'aoi_20': aoi20,
        'eot_raw': eotRaw,
        'eot_80': eot80,
        'total_val': totalScore,
      };
    }).toList();

    // Fees & Payments (Strictly scoped to active term)
    String normKey(String? raw) =>
        (raw ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final allClasses = await db.query('classes');
    final classNames = {
      for (final c in allClasses) c['id'].toString(): (c['name'] ?? '').toString(),
    };
    final allStructures = await db.query('fee_structures');

    final studentClassNorm = normKey(classNames[classId ?? ''] ?? classId);
    final studentSecNorm = section.startsWith('board') ? 'boarding' : 'day';

    final classMatches = allStructures.where((f) {
      final fClassId = (f['class_id'] ?? '').toString().trim();
      final fClassNorm = normKey(classNames[fClassId] ?? fClassId);
      final classOk = (classId != null && fClassId == classId) ||
          (studentClassNorm.isNotEmpty && fClassNorm == studentClassNorm);
      if (!classOk) return false;

      final fSecRaw = (f['section'] ?? '').toString().trim().toLowerCase();
      final fSecNorm = fSecRaw.startsWith('board')
          ? 'boarding'
          : (fSecRaw == 'all' || fSecRaw.isEmpty ? 'all' : 'day');
      return fSecNorm == studentSecNorm || fSecNorm == 'all';
    }).toList();

    final applicableStructures = termId.isNotEmpty
        ? classMatches
            .where((f) => (f['term_id'] ?? '').toString().trim() == termId)
            .toList()
        : <Map<String, dynamic>>[];

    double gross = 0;
    for (final f in applicableStructures) {
      gross += (f['amount'] as num?)?.toDouble() ?? 0.0;
    }

    final bursaryPct =
        (student['bursary_percentage'] as num?)?.toDouble() ?? 0.0;
    final rawMandatory =
        (student['fee_deduction_amount'] as num?)?.toDouble() ?? 0.0;
    final mandatoryCharge = rawMandatory > 0 ? rawMandatory : 0.0;
    final rawDiscount = gross * (bursaryPct.clamp(0.0, 100.0) / 100.0);
    final discount = rawDiscount > gross ? gross : rawDiscount;
    final netBilled =
        ((gross - discount) > 0 ? (gross - discount) : 0.0) + mandatoryCharge;

    final payments = await db.query(
      'fee_payments',
      where: 'student_id = ?',
      whereArgs: [studentId],
      orderBy: 'paid_at DESC',
    );

    double paid = 0;
    for (final p in payments) {
      if (termId.isNotEmpty && (p['term_id'] ?? '').toString().trim() != termId) {
        continue;
      }
      paid += (p['amount_paid'] as num?)?.toDouble() ?? 0.0;
    }

    if (!mounted) return;
    setState(() {
      _className = className;
      _currentTermId = termId;
      _activeTermLabel = termLabel;
      _termNames = termNames;
      _allMarksEnriched = enrichedMarks;
      _allPayments = payments;
      _grossFee = gross;
      _discount = discount;
      _mandatoryCharge = mandatoryCharge;
      _netBilled = netBilled;
      _totalPaid = paid;
      _balance = (netBilled - paid) > 0 ? (netBilled - paid) : 0.0;
      _isLoading = false;
    });
  }

  Widget _tag({
    required String text,
    required Color color,
    required Color bg,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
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
    );
  }

  Widget _miniMetric(String label, String value, {Color? valueColor}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: _muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.8,
              fontWeight: FontWeight.w700,
              color: valueColor ?? _navy,
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyBox({required IconData icon, required String message}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28, color: _muted),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: _muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneHeroCard({
    required Map<String, dynamic> s,
    required String fullName,
    required int visibleMarksCount,
    required double overallTotalScore,
  }) {
    final status = (s['status'] ?? 'active').toString().toUpperCase();
    final isActive = status == 'ACTIVE';
    final guardianName = (s['guardian_name'] ?? 'Not Recorded').toString();
    final guardianPhone = (s['guardian_phone'] ?? '-').toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _navy,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _teal.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: const Color(0xFF5EEAD4).withValues(alpha: 0.45)),
                ),
                child: Text(
                  _initials(fullName),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fullName.isEmpty ? 'Learner' : fullName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'LIN: ${s['registration_no'] ?? '-'}  •  $_className',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _tag(
                text: (s['section'] ?? 'day').toString().toUpperCase(),
                color: Colors.white,
                bg: Colors.white.withValues(alpha: 0.14),
              ),
              _tag(
                text: (s['gender'] ?? '-').toString().toUpperCase(),
                color: Colors.white,
                bg: Colors.white.withValues(alpha: 0.14),
              ),
              _tag(
                text: status,
                color: isActive
                    ? const Color(0xFF6EE7B7)
                    : const Color(0xFFFCD34D),
                bg: isActive
                    ? _success.withValues(alpha: 0.35)
                    : _warn.withValues(alpha: 0.35),
              ),
            ],
          ),
          const SizedBox(height: 11),
          // Guardian Contact Strip
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(
              children: [
                const Icon(Icons.family_restroom_rounded,
                    color: Color(0xFF99F6E4), size: 18),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Parent / Guardian',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.white.withValues(alpha: 0.72),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        guardianName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    guardianPhone,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF5EEAD4),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          // Quick Glance Row
          Row(
            children: [
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Overall Mean',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.white.withValues(alpha: 0.74),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        visibleMarksCount > 0
                            ? '${overallTotalScore.toStringAsFixed(1)}%'
                            : 'No marks',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF5EEAD4),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Fee Balance',
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.white.withValues(alpha: 0.74),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _balance <= 0 ? 'Cleared' : _formatUgx(_balance),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: _balance > 0
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFF6EE7B7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneFinanceGrid() {
    final tiles = <Widget>[
      _compactSummaryTile('Gross Term Fee', _formatUgx(_grossFee), _navy),
      _compactSummaryTile('Bursary / Waiver', '- ${_formatUgx(_discount)}', _purple),
      if (_mandatoryCharge > 0)
        _compactSummaryTile(
          'Must-Pay Charge',
          '+ ${_formatUgx(_mandatoryCharge)}',
          _amber,
        ),
      _compactSummaryTile('Net Billed', _formatUgx(_netBilled), _blue),
      _compactSummaryTile('Total Paid', _formatUgx(_totalPaid), _teal),
      _compactSummaryTile(
        'Balance Due',
        _formatUgx(_balance),
        _balance > 0 ? _danger : _success,
      ),
    ];

    final rows = <Widget>[];
    for (int i = 0; i < tiles.length; i += 2) {
      rows.add(
        Row(
          children: [
            Expanded(child: tiles[i]),
            const SizedBox(width: 8),
            Expanded(
              child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink(),
            ),
          ],
        ),
      );
      if (i + 2 < tiles.length) rows.add(const SizedBox(height: 8));
    }

    return Column(children: rows);
  }

  Widget _compactSummaryTile(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              color: _muted,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneMarkCard(Map<String, dynamic> m) {
    final total = m['total_val'] as double;
    final avgBefore20 = m['avg_before_20'] as double;
    final aoi20 = m['aoi_20'] as double;
    final eot80 = m['eot_80'] as double;
    final aoiCount = m['aoi_count'] as int;
    final grade = (m['grade'] ?? '-').toString();
    final comment = (m['teacher_comment'] ?? '').toString().trim();

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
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
                      m['subject_name'].toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _navy,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _showAllTermsHistory
                          ? '${m['exam_name']} • ${m['term_label']}'
                          : m['exam_name'].toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _tag(
                text: grade == '-' ? '-' : 'Grade $grade',
                color: _gradeAccent(grade),
                bg: _gradeBg(grade),
              ),
              const SizedBox(width: 5),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _navy,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${total.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    _miniMetric(
                        'AoI 1', m['aoi_1'] != null ? '${m['aoi_1']}' : '-'),
                    _miniMetric(
                        'AoI 2', m['aoi_2'] != null ? '${m['aoi_2']}' : '-'),
                    _miniMetric(
                        'AoI 3', m['aoi_3'] != null ? '${m['aoi_3']}' : '-'),
                    _miniMetric(
                      'Avg ($aoiCount)',
                      avgBefore20.toStringAsFixed(2),
                    ),
                  ],
                ),
                const Divider(height: 11, color: _border),
                Row(
                  children: [
                    _miniMetric(
                      'AoI (20%)',
                      aoi20.toStringAsFixed(1),
                      valueColor: _teal,
                    ),
                    _miniMetric(
                      'EoT (80%)',
                      m['eot_score'] != null ? eot80.toStringAsFixed(1) : '-',
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (comment.isNotEmpty && comment != '-') ...[
            const SizedBox(height: 7),
            Text(
              comment,
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF334155),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPhonePaymentCard(Map<String, dynamic> p) {
    final rawDate = (p['paid_at'] ?? '').toString();
    final dateStr = rawDate.contains('T') ? rawDate.split('T').first : rawDate;
    final pTermLabel = _termNames[p['term_id']?.toString() ?? ''] ?? '-';
    final ref = (p['transaction_reference'] ?? '').toString().trim();
    final receiptNo = (p['receipt_number'] ?? '-').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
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
                      receiptNo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                    Text(
                      dateStr.isEmpty ? '-' : dateStr,
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _tealBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _formatUgx((p['amount_paid'] as num?)?.toDouble() ?? 0.0),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: _teal,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _tag(text: pTermLabel, color: _info, bg: _infoBg),
              _tag(
                text: _paymentModeLabel(p['payment_method']?.toString()),
                color: _navy,
                bg: Colors.white,
              ),
              if (ref.isNotEmpty && ref != '-')
                _tag(text: 'Ref: $ref', color: _muted, bg: Colors.white),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneBottomBar() {
    final hasAnyAction = widget.onNavigateToMarks != null ||
        widget.onNavigateToReportCard != null ||
        widget.onNavigateToFees != null;
    if (!hasAnyAction) return const SizedBox.shrink();

    Widget actionBtn({
      required IconData icon,
      required String label,
      required Color bg,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () {
              Navigator.pop(context);
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: Colors.white, size: 18),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final buttons = <Widget>[
      if (widget.onNavigateToMarks != null)
        actionBtn(
          icon: Icons.edit_note_rounded,
          label: 'Marks',
          bg: _navy,
          onTap: widget.onNavigateToMarks!,
        ),
      if (widget.onNavigateToReportCard != null)
        actionBtn(
          icon: Icons.description_rounded,
          label: 'Report Card',
          bg: _teal,
          onTap: widget.onNavigateToReportCard!,
        ),
      if (widget.onNavigateToFees != null)
        actionBtn(
          icon: Icons.payments_outlined,
          label: 'Fees',
          bg: _purple,
          onTap: widget.onNavigateToFees!,
        ),
    ];

    final spaced = <Widget>[];
    for (int i = 0; i < buttons.length; i++) {
      spaced.add(buttons[i]);
      if (i < buttons.length - 1) spaced.add(const SizedBox(width: 8));
    }

    return Container(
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
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
          child: Row(children: spaced),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final isMobile = MediaQuery.sizeOf(context).width < 650;
    final fullName = '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim();

    final visibleMarks = (_showAllTermsHistory || _currentTermId.isEmpty)
        ? _allMarksEnriched
        : _allMarksEnriched
            .where((m) => (m['term_id'] ?? '').toString() == _currentTermId)
            .toList();

    final visiblePayments = (_showAllTermsHistory || _currentTermId.isEmpty)
        ? _allPayments
        : _allPayments
            .where((p) => (p['term_id'] ?? '').toString() == _currentTermId)
            .toList();

    // Compute overall learner averages across displayed marks
    double overallAvgBefore20 = 0.0;
    double overallAoi20 = 0.0;
    double overallTotalScore = 0.0;
    if (visibleMarks.isNotEmpty) {
      for (final m in visibleMarks) {
        overallAvgBefore20 += (m['avg_before_20'] as double);
        overallAoi20 += (m['aoi_20'] as double);
        overallTotalScore += (m['total_val'] as double);
      }
      overallAvgBefore20 /= visibleMarks.length;
      overallAoi20 /= visibleMarks.length;
      overallTotalScore /= visibleMarks.length;
    }

    return Scaffold(
      backgroundColor: _pageBg,
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        elevation: 0,
        title: isMobile
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fullName.isEmpty ? 'Learner Profile' : fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15.5,
                    ),
                  ),
                  Text(
                    '$_className • $_activeTermLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.78),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              )
            : Text(
                fullName.isEmpty ? 'Learner Profile' : fullName,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
        actions: [
          if (isMobile)
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loadStudentFullRecord,
              icon: const Icon(Icons.refresh_rounded),
            )
          else ...[
            if (widget.onNavigateToMarks != null)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onNavigateToMarks!();
                },
                icon: const Icon(
                  Icons.edit_note,
                  color: Color(0xFF7FFFD4),
                  size: 18,
                ),
                label: const Text(
                  'Enter Marks',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            if (widget.onNavigateToReportCard != null)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onNavigateToReportCard!();
                },
                icon: const Icon(
                  Icons.description_rounded,
                  color: Color(0xFF7FFFD4),
                  size: 18,
                ),
                label: const Text(
                  'Report Card',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            if (widget.onNavigateToFees != null)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onNavigateToFees!();
                },
                icon: const Icon(
                  Icons.payments_outlined,
                  color: Color(0xFF7FFFD4),
                  size: 18,
                ),
                label: const Text(
                  'Fees',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loadStudentFullRecord,
              icon: const Icon(Icons.refresh_rounded),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      bottomNavigationBar: isMobile ? _buildPhoneBottomBar() : null,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: _teal))
          : RefreshIndicator(
              color: _teal,
              onRefresh: _loadStudentFullRecord,
              child: Scrollbar(
                controller: _pageVertCtrl,
                thumbVisibility: !isMobile,
                trackVisibility: !isMobile,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  controller: _pageVertCtrl,
                  padding: EdgeInsets.all(isMobile ? 12 : 26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Learner Bio & Guardian Header
                      if (isMobile)
                        _buildPhoneHeroCard(
                          s: s,
                          fullName: fullName,
                          visibleMarksCount: visibleMarks.length,
                          overallTotalScore: overallTotalScore,
                        )
                      else
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: _border),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.03),
                                blurRadius: 12,
                              ),
                            ],
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: 28,
                                backgroundColor: _navy,
                                child: Text(
                                  _initials(fullName),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      fullName.isEmpty ? 'Learner' : fullName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                        color: _navy,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'LIN / Reg No: ${s['registration_no'] ?? '-'}  •  Class: $_className (${(s['section'] ?? 'day').toString().toUpperCase()})',
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: Colors.grey.shade700,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Gender: ${(s['gender'] ?? '-').toString().toUpperCase()}  •  Status: ${(s['status'] ?? 'active').toString().toUpperCase()}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: _muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              Container(
                                padding: const EdgeInsets.all(12),
                                constraints: const BoxConstraints(maxWidth: 260),
                                decoration: BoxDecoration(
                                  color: _surface,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: _border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Parent / Guardian Contact',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: _muted,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      (s['guardian_name'] ?? 'Not Recorded')
                                          .toString(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: _navy,
                                      ),
                                    ),
                                    Text(
                                      (s['guardian_phone'] ?? '-').toString(),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: _teal,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                      SizedBox(height: isMobile ? 12 : 18),

                      // 2. Fees & Bursary Financial Summary
                      if (isMobile)
                        _buildPhoneFinanceGrid()
                      else
                        Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: [
                            _summaryTile(
                              'Gross Term Fee',
                              _formatUgx(_grossFee),
                              _navy,
                            ),
                            _summaryTile(
                              'Bursary / Waiver',
                              '- ${_formatUgx(_discount)}',
                              _purple,
                            ),
                            if (_mandatoryCharge > 0)
                              _summaryTile(
                                'Must-Pay Charge',
                                '+ ${_formatUgx(_mandatoryCharge)}',
                                _amber,
                              ),
                            _summaryTile(
                              'Net Billed ($_activeTermLabel)',
                              _formatUgx(_netBilled),
                              _blue,
                            ),
                            _summaryTile(
                              'Total Paid ($_activeTermLabel)',
                              _formatUgx(_totalPaid),
                              _teal,
                            ),
                            _summaryTile(
                              'Balance Due',
                              _formatUgx(_balance),
                              _balance > 0 ? _danger : _success,
                            ),
                          ],
                        ),

                      const SizedBox(height: 12),

                      // Term Scope Filter Chip
                      FilterChip(
                        selected: _showAllTermsHistory,
                        selectedColor: _tealBg,
                        checkmarkColor: _teal,
                        side: BorderSide(
                          color: _showAllTermsHistory ? _teal : _border,
                        ),
                        label: Text(
                          _showAllTermsHistory
                              ? 'Showing All Terms History'
                              : 'Scoped to Active Term ($_activeTermLabel)',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        avatar: Icon(
                          _showAllTermsHistory
                              ? Icons.history_rounded
                              : Icons.calendar_today_rounded,
                          size: 16,
                          color: _showAllTermsHistory ? _teal : _navy,
                        ),
                        onSelected: (val) =>
                            setState(() => _showAllTermsHistory = val),
                      ),

                      const SizedBox(height: 12),

                      // 3. NCDC CBC Academic Results
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(isMobile ? 12 : 20),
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
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Entered Academic Marks (${visibleMarks.length} ${visibleMarks.length == 1 ? 'Record' : 'Records'})',
                                      style: TextStyle(
                                        fontSize: isMobile ? 14.5 : 16,
                                        fontWeight: FontWeight.w800,
                                        color: _navy,
                                      ),
                                    ),
                                    if (visibleMarks.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        'Mean AoI (0–3): ${overallAvgBefore20.toStringAsFixed(2)}  •  AoI (20%): ${overallAoi20.toStringAsFixed(1)}  •  Mean: ${overallTotalScore.toStringAsFixed(1)}%',
                                        style: const TextStyle(
                                          fontSize: 11.8,
                                          fontWeight: FontWeight.w600,
                                          color: _teal,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                if (!isMobile &&
                                    widget.onNavigateToReportCard != null)
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _navy,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10)),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(context);
                                      widget.onNavigateToReportCard!();
                                    },
                                    icon: const Icon(
                                      Icons.picture_as_pdf_outlined,
                                      size: 17,
                                    ),
                                    label: const Text('Generate Report Card'),
                                  ),
                              ],
                            ),
                            const Divider(height: 20, color: _border),
                            if (visibleMarks.isEmpty)
                              _emptyBox(
                                icon: Icons.assignment_outlined,
                                message: _showAllTermsHistory
                                    ? 'No exam or AoI marks recorded for this learner yet.'
                                    : 'No marks recorded for $_activeTermLabel yet.',
                              )
                            else if (isMobile)
                              Column(
                                children: visibleMarks
                                    .map(_buildPhoneMarkCard)
                                    .toList(),
                              )
                            else
                              Scrollbar(
                                controller: _marksHorizCtrl,
                                thumbVisibility: true,
                                trackVisibility: true,
                                child: SingleChildScrollView(
                                  controller: _marksHorizCtrl,
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: DataTable(
                                    headingRowColor:
                                        WidgetStateProperty.all(_surface),
                                    columns: [
                                      if (_showAllTermsHistory)
                                        const DataColumn(
                                          label: Text('Term',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold)),
                                        ),
                                      const DataColumn(
                                        label: Text('Subject',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('Exam Set',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('AoI 1',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('AoI 2',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('AoI 3',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('Avg (0–3)',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('AoI (20%)',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('EoT (80%)',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('Total %',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('Grade',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                      const DataColumn(
                                        label: Text('Comment',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold)),
                                      ),
                                    ],
                                    rows: visibleMarks.map((m) {
                                      final total = m['total_val'] as double;
                                      final avgBefore20 =
                                          m['avg_before_20'] as double;
                                      final aoi20 = m['aoi_20'] as double;
                                      final eot80 = m['eot_80'] as double;
                                      final aoiCount = m['aoi_count'] as int;
                                      final grade =
                                          (m['grade'] ?? '-').toString();

                                      return DataRow(
                                        cells: [
                                          if (_showAllTermsHistory)
                                            DataCell(Text(
                                                m['term_label'].toString())),
                                          DataCell(Text(
                                            m['subject_name'].toString(),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w600),
                                          )),
                                          DataCell(
                                              Text(m['exam_name'].toString())),
                                          DataCell(Text(m['aoi_1'] != null
                                              ? m['aoi_1'].toString()
                                              : '-')),
                                          DataCell(Text(m['aoi_2'] != null
                                              ? m['aoi_2'].toString()
                                              : '-')),
                                          DataCell(Text(m['aoi_3'] != null
                                              ? m['aoi_3'].toString()
                                              : '-')),
                                          DataCell(Text(
                                            '${avgBefore20.toStringAsFixed(2)} ($aoiCount AoI)',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: _navy,
                                            ),
                                          )),
                                          DataCell(Text(
                                            aoi20.toStringAsFixed(1),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: _teal,
                                            ),
                                          )),
                                          DataCell(Text(m['eot_score'] != null
                                              ? eot80.toStringAsFixed(1)
                                              : '-')),
                                          DataCell(Text(
                                            total.toStringAsFixed(1),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold),
                                          )),
                                          DataCell(Text(
                                            grade,
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: _gradeAccent(grade),
                                            ),
                                          )),
                                          DataCell(Text(
                                            (m['teacher_comment'] ?? '-')
                                                .toString(),
                                          )),
                                        ],
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      SizedBox(height: isMobile ? 14 : 22),

                      // 4. Fee Payment Receipts History
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(isMobile ? 12 : 20),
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
                            Text(
                              'Fee Payment Receipts History (${visiblePayments.length})',
                              style: TextStyle(
                                fontSize: isMobile ? 14.5 : 16,
                                fontWeight: FontWeight.w800,
                                color: _navy,
                              ),
                            ),
                            const Divider(height: 20, color: _border),
                            if (visiblePayments.isEmpty)
                              _emptyBox(
                                icon: Icons.receipt_long_outlined,
                                message: _showAllTermsHistory
                                    ? 'No fee payments recorded for this learner yet.'
                                    : 'No fee payments recorded for $_activeTermLabel yet.',
                              )
                            else if (isMobile)
                              Column(
                                children: visiblePayments
                                    .map(_buildPhonePaymentCard)
                                    .toList(),
                              )
                            else
                              Scrollbar(
                                controller: _paymentsHorizCtrl,
                                thumbVisibility: true,
                                trackVisibility: true,
                                child: SingleChildScrollView(
                                  controller: _paymentsHorizCtrl,
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: DataTable(
                                    headingRowColor:
                                        WidgetStateProperty.all(_surface),
                                    columns: const [
                                      DataColumn(
                                          label: Text('Receipt No.',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold))),
                                      DataColumn(
                                          label: Text('Term',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold))),
                                      DataColumn(
                                          label: Text('Date',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold))),
                                      DataColumn(
                                          label: Text('Payment Mode',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold))),
                                      DataColumn(
                                          label: Text('Reference',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold))),
                                      DataColumn(
                                          label: Text('Amount Paid',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.bold))),
                                    ],
                                    rows: visiblePayments.map((p) {
                                      final rawDate =
                                          (p['paid_at'] ?? '').toString();
                                      final dateStr = rawDate.contains('T')
                                          ? rawDate.split('T').first
                                          : rawDate;
                                      final pTermLabel = _termNames[
                                              p['term_id']?.toString() ?? ''] ??
                                          '-';
                                      return DataRow(
                                        cells: [
                                          DataCell(Text(
                                            (p['receipt_number'] ?? '-')
                                                .toString(),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold),
                                          )),
                                          DataCell(Text(pTermLabel)),
                                          DataCell(Text(
                                              dateStr.isEmpty ? '-' : dateStr)),
                                          DataCell(Text(
                                            (p['payment_method'] ?? 'cash')
                                                .toString()
                                                .toUpperCase(),
                                          )),
                                          DataCell(Text(
                                            (p['transaction_reference'] ?? '-')
                                                .toString(),
                                          )),
                                          DataCell(Text(
                                            _formatUgx(
                                              (p['amount_paid'] as num?)
                                                      ?.toDouble() ??
                                                  0.0,
                                            ),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: _teal,
                                            ),
                                          )),
                                        ],
                                      );
                                    }).toList(),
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
    );
  }

  Widget _summaryTile(String label, String value, Color color) {
    return Container(
      width: 200,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: _muted),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}