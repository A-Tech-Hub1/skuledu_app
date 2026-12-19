import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import '../utils/school_branding.dart';

class LearnerReportDetailScreen extends StatefulWidget {
  final Map<String, dynamic> student;
  final String className;
  final String streamName;
  final String examName;
  final String termLabel;
  final SchoolBranding branding;
  final List<Map<String, dynamic>> rows;
  final int subjectsSat;
  final int totalSubjects;
  final double totalScoreSum;
  final double average;
  final String overallGrade;
  final String skillRating;
  final String teacherComment;
  final Map<String, double> fees;
  final Map<String, int>? attendanceSummary;
  final String? gradingKeyText;
  final Future<Uint8List> Function() onBuildPdf;

  const LearnerReportDetailScreen({
    super.key,
    required this.student,
    required this.className,
    this.streamName = '',
    required this.examName,
    required this.termLabel,
    required this.branding,
    required this.rows,
    required this.subjectsSat,
    required this.totalSubjects,
    required this.totalScoreSum,
    required this.average,
    required this.overallGrade,
    required this.skillRating,
    required this.teacherComment,
    required this.fees,
    this.attendanceSummary,
    this.gradingKeyText,
    required this.onBuildPdf,
  });

  @override
  State<LearnerReportDetailScreen> createState() =>
      _LearnerReportDetailScreenState();
}

class _LearnerReportDetailScreenState extends State<LearnerReportDetailScreen> {
  static const Color _navy = Color(0xFF0B2942);
  static const Color _teal = Color(0xFF00A896);
  static const Color _tealBg = Color(0xFFE6F7F5);
  static const Color _success = Color(0xFF047857);
  static const Color _successBg = Color(0xFFECFDF5);
  static const Color _successBorder = Color(0xFFA7F3D0);
  static const Color _warn = Color(0xFFB45309);
  static const Color _warnBg = Color(0xFFFFFBEB);
  static const Color _warnBorder = Color(0xFFF59E0B);
  static const Color _danger = Color(0xFFB91C1C);
  static const Color _surface = Color(0xFFF8FAFC);
  static const Color _border = Color(0xFFE2E8F0);
  static const Color _muted = Color(0xFF64748B);
  static const Color _pageBg = Color(0xFFF4F7FB);

  final ScrollController _vertCtrl = ScrollController();
  final ScrollController _horizCtrl = ScrollController();
  final NumberFormat _ugxFormat = NumberFormat('#,##0', 'en_US');

  @override
  void dispose() {
    _vertCtrl.dispose();
    _horizCtrl.dispose();
    super.dispose();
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

  Color _gradeAccent(String grade, bool isEntered) {
    if (!isEntered) return _muted;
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
        return const Color(0xFF0369A1);
      case 'D':
      case 'P7':
      case 'P8':
        return _warn;
      default:
        return _danger;
    }
  }

  Color _gradeBg(String grade, bool isEntered) {
    if (!isEntered) return _surface;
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
        return const Color(0xFFE0F2FE);
      case 'D':
      case 'P7':
      case 'P8':
        return _warnBg;
      default:
        return const Color(0xFFFEF2F2);
    }
  }

  void _openPdfPreview() {
    final isPhone = MediaQuery.sizeOf(context).width < 650;
    final fileName =
        '${widget.branding.schoolName}_${widget.student['registration_no'] ?? 'learner'}_CBC_Report.pdf'
            .replaceAll('/', '_')
            .replaceAll(' ', '_');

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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(Icons.picture_as_pdf_rounded,
                          color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Report Card - ${widget.student['first_name']} ${widget.student['last_name']}',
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
                        icon: const Icon(Icons.close_rounded,
                            color: Colors.white),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: PdfPreview(
                build: (PdfPageFormat format) => widget.onBuildPdf(),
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
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: valueColor ?? _navy,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryTile(String label, String value, {Color? accent}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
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
              fontWeight: FontWeight.w600,
              color: _muted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: accent ?? _navy,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLetterhead({
    required bool isPhone,
    required SchoolBranding branding,
    required Uint8List? logoBytes,
    required List<String> contactParts,
  }) {
    final textBlock = Column(
      crossAxisAlignment: (logoBytes != null && !isPhone)
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          branding.schoolName.toUpperCase(),
          textAlign: (logoBytes != null && !isPhone)
              ? TextAlign.start
              : TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: isPhone ? 16 : 19,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.3,
          ),
        ),
        if (branding.motto.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            '"${branding.motto}"',
            textAlign: (logoBytes != null && !isPhone)
                ? TextAlign.start
                : TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 11.5,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        if (contactParts.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            contactParts.join('  |  '),
            textAlign: (logoBytes != null && !isPhone)
                ? TextAlign.start
                : TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: 10.5,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: _teal.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF7FFFD4).withValues(alpha: 0.4)),
          ),
          child: Text(
            'LOWER SECONDARY CBC REPORT CARD',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: const Color(0xFF99F6E4),
              fontSize: isPhone ? 10.5 : 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          '${widget.termLabel}  |  ${widget.examName}',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.92),
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        vertical: isPhone ? 14 : 16,
        horizontal: isPhone ? 14 : 20,
      ),
      decoration: BoxDecoration(
        color: _navy,
        borderRadius: BorderRadius.circular(12),
      ),
      child: isPhone
          ? Column(
              children: [
                if (logoBytes != null) ...[
                  Container(
                    width: 54,
                    height: 54,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Image.memory(logoBytes, fit: BoxFit.contain),
                  ),
                  const SizedBox(height: 10),
                ],
                textBlock,
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (logoBytes != null) ...[
                  Container(
                    width: 64,
                    height: 64,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Image.memory(logoBytes, fit: BoxFit.contain),
                  ),
                  const SizedBox(width: 16),
                ],
                Expanded(child: textBlock),
              ],
            ),
    );
  }

  Widget _buildInfoRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(
                fontSize: 12,
                color: _muted,
                fontWeight: FontWeight.w500,
              ),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                fontSize: bold ? 13 : 12.2,
                color: _navy,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileSubjectCard(Map<String, dynamic> r) {
    final isEntered = r['isEntered'] == true;
    final grade = (r['grade'] ?? '-').toString();
    final total = (r['total'] ?? '-').toString();
    final remark = (r['remark'] ?? '').toString();
    final teacherName = (r['teacherName'] ?? '').toString();
    final initials = (r['initials'] ?? '-').toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isEntered ? Colors.white : _surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isEntered ? _border : _border.withValues(alpha: 0.8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  r['subject'].toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: isEntered ? _navy : _muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _tag(
                text: isEntered ? 'Grade $grade' : 'Pending',
                color: _gradeAccent(grade, isEntered),
                bg: _gradeBg(grade, isEntered),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isEntered ? _navy : _border,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isEntered ? '$total%' : '-',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: isEntered ? Colors.white : _muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: isEntered ? _surface : Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    _miniMetric('AoI 1', (r['aoi1'] ?? '-').toString()),
                    _miniMetric('AoI 2', (r['aoi2'] ?? '-').toString()),
                    _miniMetric('AoI 3', (r['aoi3'] ?? '-').toString()),
                    _miniMetric('Avg', (r['avg'] ?? '-').toString()),
                  ],
                ),
                const Divider(height: 12, color: _border),
                Row(
                  children: [
                    _miniMetric(
                      'AoI 20%',
                      (r['aoi20'] ?? '-').toString(),
                      valueColor: isEntered ? _teal : _muted,
                    ),
                    _miniMetric('EoT 80%', (r['eot80'] ?? '-').toString()),
                    _miniMetric('ID', (r['identifier'] ?? '-').toString()),
                    _miniMetric('Init.', initials),
                  ],
                ),
              ],
            ),
          ),
          if (remark.isNotEmpty || teacherName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    remark.isNotEmpty ? remark : 'Pending Entry',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isEntered ? const Color(0xFF334155) : _muted,
                      fontStyle:
                          isEntered ? FontStyle.normal : FontStyle.italic,
                    ),
                  ),
                ),
                if (teacherName.isNotEmpty && teacherName != '-') ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message: teacherName,
                    child: Icon(
                      Icons.person_outline_rounded,
                      size: 15,
                      color: _muted.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDesktopSubjectTable() {
    return Scrollbar(
      controller: _horizCtrl,
      thumbVisibility: true,
      trackVisibility: true,
      child: SingleChildScrollView(
        controller: _horizCtrl,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 900),
          child: DataTable(
            columnSpacing: 13,
            headingRowHeight: 38,
            dataRowMinHeight: 38,
            dataRowMaxHeight: 54,
            border: TableBorder.all(color: Colors.grey.shade300, width: 0.8),
            headingRowColor: WidgetStateProperty.all(_teal),
            headingTextStyle: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 11.5,
            ),
            dataTextStyle:
                const TextStyle(fontSize: 11.5, color: Colors.black87),
            columns: const [
              DataColumn(label: Text('Subject')),
              DataColumn(label: Text('AoI 1')),
              DataColumn(label: Text('AoI 2')),
              DataColumn(label: Text('AoI 3')),
              DataColumn(label: Text('Avg')),
              DataColumn(label: Text('AoI 20%')),
              DataColumn(label: Text('EoT 80%')),
              DataColumn(label: Text('Total')),
              DataColumn(label: Text('ID')),
              DataColumn(label: Text('Grade')),
              DataColumn(label: Text('Competency Achievement Descriptor')),
              DataColumn(label: Text('Init.')),
            ],
            rows: widget.rows.map((r) {
              final isEntered = r['isEntered'] == true;
              final grade = (r['grade'] ?? '-').toString();
              return DataRow(
                color: WidgetStateProperty.all(
                  isEntered ? Colors.white : _surface,
                ),
                cells: [
                  DataCell(Text(
                    r['subject'].toString(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  )),
                  DataCell(Text((r['aoi1'] ?? '-').toString())),
                  DataCell(Text((r['aoi2'] ?? '-').toString())),
                  DataCell(Text((r['aoi3'] ?? '-').toString())),
                  DataCell(Text((r['avg'] ?? '-').toString())),
                  DataCell(Text(
                    (r['aoi20'] ?? '-').toString(),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isEntered ? _teal : _muted,
                    ),
                  )),
                  DataCell(Text((r['eot80'] ?? '-').toString())),
                  DataCell(Text(
                    (r['total'] ?? '-').toString(),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  )),
                  DataCell(Text((r['identifier'] ?? '-').toString())),
                  DataCell(Text(
                    grade,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _gradeAccent(grade, isEntered),
                    ),
                  )),
                  DataCell(SizedBox(
                    width: 230,
                    child: Text((r['remark'] ?? '').toString()),
                  )),
                  DataCell(Tooltip(
                    message: r['teacherName']?.toString() ?? '',
                    child: Text((r['initials'] ?? '-').toString()),
                  )),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildSignatureBlock(String label, {CrossAxisAlignment align = CrossAxisAlignment.start}) {
    return Column(
      crossAxisAlignment: align,
      children: [
        const SizedBox(height: 20),
        Container(
          width: double.infinity,
          height: 1,
          color: const Color(0xFF94A3B8),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: _navy,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isMobile = width < 650;
    final isVeryNarrow = width < 420;
    final student = widget.student;
    final branding = widget.branding;
    final logoBytes = branding.loadLogoBytes();
    final fullName =
        '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.trim();

    final contactParts = [
      if (branding.address.isNotEmpty) branding.address,
      if (branding.phone.isNotEmpty) 'Tel: ${branding.phone}',
      if (branding.email.isNotEmpty) branding.email,
      if (branding.unebCenterNo.isNotEmpty)
        'UNEB Center: ${branding.unebCenterNo}',
    ];

    final printedDate = DateFormat('dd MMM yyyy').format(DateTime.now());
    final balanceDue = widget.fees['balance'] ?? 0.0;
    final paidAmount = widget.fees['paid'] ?? 0.0;
    final trimmedStream = widget.streamName.trim();
    final classDisplay = trimmedStream.isNotEmpty
        ? '${widget.className} ($trimmedStream)'
        : widget.className;

    const defaultKey =
        'KEY: AoI = Activity of Integration (0-3 each; Avg = Average before 20%) | EoT = End of Term (80%) | ID: 3 = Outstanding (80-100%), 2 = Satisfactory (50-79%), 1 = Basic (0-49%) | Grades: A (80-100 Exceptional), B (65-79 Outstanding), C (50-64 Satisfactory), D (35-49 Basic), E (0-34 Elementary)';

    final skills = [
      'Critical Thinking: ${widget.skillRating}',
      'Communication: ${widget.skillRating}',
      'Cooperation & Self-Direction: ${widget.skillRating}',
      'Creativity & Innovation: ${widget.skillRating}',
      'ICT Proficiency: ${widget.skillRating}',
      'Project & Clubs: Active Participation',
    ];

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
                    fullName.isEmpty ? 'Learner Report Card' : fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '$classDisplay • ${widget.examName}',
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
                '$fullName - NCDC CBC Report Card',
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
        actions: [
          if (isMobile)
            IconButton(
              tooltip: 'Print / Save PDF',
              onPressed: _openPdfPreview,
              icon: const Icon(Icons.picture_as_pdf_rounded),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _openPdfPreview,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                label: const Text('Print / Save PDF'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: isMobile
          ? Container(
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
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _teal,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _openPdfPreview,
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text(
                        'Print / Save PDF Report Card',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
      body: Scrollbar(
        controller: _vertCtrl,
        thumbVisibility: true,
        trackVisibility: true,
        child: SingleChildScrollView(
          controller: _vertCtrl,
          padding: EdgeInsets.all(isMobile ? 12 : 24),
          child: Center(
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxWidth: 940),
              padding: EdgeInsets.all(isMobile ? 14 : 28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(isMobile ? 14 : 12),
                border: Border.all(color: _border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildLetterhead(
                    isPhone: isMobile,
                    branding: branding,
                    logoBytes: logoBytes,
                    contactParts: contactParts,
                  ),
                  const SizedBox(height: 12),
                  // Learner Identity Box
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 12 : 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _surface,
                      border: Border.all(color: _border),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: isMobile
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildInfoRow(
                                'Learner',
                                fullName.isEmpty ? '-' : fullName,
                                bold: true,
                              ),
                              _buildInfoRow(
                                'LIN / Adm No',
                                (student['registration_no'] ?? '-').toString(),
                              ),
                              _buildInfoRow('Class', classDisplay, bold: true),
                              const Divider(height: 12, color: _border),
                              Wrap(
                                spacing: 14,
                                runSpacing: 4,
                                children: [
                                  _buildInfoRow(
                                    'Gender',
                                    (student['gender'] ?? '-')
                                        .toString()
                                        .toUpperCase(),
                                  ),
                                  _buildInfoRow(
                                    'Section',
                                    (student['section'] ?? 'DAY')
                                        .toString()
                                        .toUpperCase(),
                                  ),
                                  _buildInfoRow('Printed', printedDate),
                                ],
                              ),
                            ],
                          )
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildInfoRow(
                                      'Learner Name',
                                      fullName.isEmpty ? '-' : fullName,
                                      bold: true,
                                    ),
                                    _buildInfoRow(
                                      'LIN / Admission No',
                                      (student['registration_no'] ?? '-')
                                          .toString(),
                                    ),
                                    _buildInfoRow(
                                      'Gender',
                                      (student['gender'] ?? '-')
                                          .toString()
                                          .toUpperCase(),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    _buildInfoRow('Class', classDisplay,
                                        bold: true),
                                    _buildInfoRow(
                                      'Section',
                                      (student['section'] ?? 'DAY')
                                          .toString()
                                          .toUpperCase(),
                                    ),
                                    _buildInfoRow('Printed', printedDate),
                                  ],
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 14),
                  // Summary Metrics (2x2 grid on phones, strip on desktop)
                  if (isMobile)
                    Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _summaryTile(
                                'Subjects Assessed',
                                '${widget.subjectsSat} / ${widget.totalSubjects}',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _summaryTile(
                                'Total Score',
                                widget.totalScoreSum.toStringAsFixed(0),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: _summaryTile(
                                'Average',
                                '${widget.average.toStringAsFixed(1)}%',
                                accent: widget.subjectsSat > 0 ? _teal : _muted,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _summaryTile(
                                'Overall Grade',
                                widget.overallGrade,
                                accent: _gradeAccent(
                                  widget.overallGrade,
                                  widget.subjectsSat > 0,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  if (isMobile) const SizedBox(height: 14),
                  // Subjects Breakdown
                  if (isMobile) ...[
                    Row(
                      children: [
                        const Text(
                          'Subject Assessment Breakdown',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: _navy,
                          ),
                        ),
                        const Spacer(),
                        _tag(
                          text: '${widget.rows.length} listed',
                          color: _muted,
                          bg: _surface,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (widget.rows.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 24),
                      decoration: BoxDecoration(
                        color: _surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _border),
                      ),
                      child: const Column(
                        children: [
                          Icon(Icons.assignment_outlined,
                              size: 28, color: _muted),
                          SizedBox(height: 8),
                          Text(
                            'No subject marks recorded yet',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: _navy,
                              fontSize: 13.5,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Scores will appear here as teachers submit marks.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: _muted),
                          ),
                        ],
                      ),
                    )
                  else if (isMobile)
                    Column(
                      children:
                          widget.rows.map(_buildMobileSubjectCard).toList(),
                    )
                  else
                    _buildDesktopSubjectTable(),
                  // Desktop Summary Strip
                  if (!isMobile) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            'Subjects Assessed: ${widget.subjectsSat} / ${widget.totalSubjects}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          Text(
                            'Total Score: ${widget.totalScoreSum.toStringAsFixed(0)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 12.5),
                          ),
                          Text(
                            'Average: ${widget.average.toStringAsFixed(1)}%',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          Text(
                            'Overall Grade: ${widget.overallGrade}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: _navy,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Term Attendance Banner
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: _successBg,
                      border: Border.all(color: _successBorder, width: 0.9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.fact_check_rounded,
                          size: 16,
                          color: _success,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _formatAttendanceText(widget.attendanceSummary),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Generic Skills
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(color: _border),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'GENERIC SKILLS, VALUES & CO-CURRICULAR / PROJECT WORK',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 11,
                            color: _navy,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: skills
                              .map(
                                (item) => Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: _surface,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: _border),
                                  ),
                                  child: Text(
                                    item,
                                    style: const TextStyle(
                                      fontSize: 11.2,
                                      fontWeight: FontWeight.w500,
                                      color: _navy,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Comments
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      border: Border.all(color: _border),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Class Teacher's Comment",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _muted,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          widget.teacherComment,
                          style: const TextStyle(
                            fontSize: 12.2,
                            color: _navy,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          "Headteacher's Comment",
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _muted,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          width: double.infinity,
                          height: 1,
                          color: const Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Term Dates & Fees
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: _warnBg,
                      border: Border.all(color: _warnBorder, width: 0.9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(
                          'Term Ended: ${branding.termEndDate}   |   Next Term Begins: ${branding.nextTermStartDate}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                            color: _navy,
                          ),
                        ),
                        if (branding.showFeesOnReport)
                          Text(
                            'Fees Paid: UGX ${_ugxFormat.format(paidAmount)}   |   Balance Due: UGX ${_ugxFormat.format(balanceDue)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: balanceDue > 0 ? _danger : _success,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Grading Key
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _border),
                    ),
                    child: Text(
                      (widget.gradingKeyText != null &&
                              widget.gradingKeyText!.trim().isNotEmpty)
                          ? widget.gradingKeyText!
                          : defaultKey,
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: _muted,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Signatures (never overflow on narrow screens)
                  isVeryNarrow
                      ? Column(
                          children: [
                            _buildSignatureBlock('Class Teacher Signature'),
                            const SizedBox(height: 12),
                            _buildSignatureBlock('Headteacher Signature & Stamp'),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: _buildSignatureBlock(
                                'Class Teacher Signature',
                              ),
                            ),
                            const SizedBox(width: 28),
                            Expanded(
                              child: _buildSignatureBlock(
                                'Headteacher Signature & Stamp',
                                align: CrossAxisAlignment.end,
                              ),
                            ),
                          ],
                        ),
                  const Divider(height: 24, color: _border),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        'Official Academic Record - ${branding.schoolName}',
                        style: const TextStyle(fontSize: 11, color: _muted),
                      ),
                      const Text(
                        'Not valid without official school stamp',
                        style: TextStyle(
                          fontSize: 11,
                          color: _muted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}