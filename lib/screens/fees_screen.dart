import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/school_branding.dart';

class FeesScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  const FeesScreen({super.key, this.onDataChanged});

  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen> with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0B2942);
  static const Color _teal = Color(0xFF00A896);
  static const Color _purple = Color(0xFF7C3AED);
  static const Color _danger = Color(0xFFB91C1C);
  static const Color _dangerBg = Color(0xFFFEF2F2);
  static const Color _success = Color(0xFF047857);
  static const Color _successBg = Color(0xFFECFDF5);
  static const Color _warn = Color(0xFFB45309);
  static const Color _warnBg = Color(0xFFFFFBEB);
  static const Color _surface = Color(0xFFF8FAFC);
  static const Color _border = Color(0xFFE2E8F0);
  static const Color _muted = Color(0xFF64748B);

  final _uuid = const Uuid();
  final _searchCtrl = TextEditingController();
  final _receiptSearchCtrl = TextEditingController();

  late final TabController _tabController;

  final ScrollController _ledgerVertCtrl = ScrollController();
  final ScrollController _ledgerHorizCtrl = ScrollController();
  final ScrollController _structVertCtrl = ScrollController();
  final ScrollController _structHorizCtrl = ScrollController();
  final ScrollController _receiptsVertCtrl = ScrollController();
  final ScrollController _receiptsHorizCtrl = ScrollController();
  final ScrollController _arrearsVertCtrl = ScrollController();
  final ScrollController _arrearsHorizCtrl = ScrollController();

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

  List<Map<String, dynamic>> _students = List.empty();
  List<Map<String, dynamic>> _classes = List.empty();
  List<Map<String, dynamic>> _feeStructures = List.empty();
  List<Map<String, dynamic>> _payments = List.empty();
  Map<String, String> _classNames = {};
  Map<String, String> _termNamesById = {};
  Map<String, Map<String, dynamic>> _studentsById = {};
  String? _currentTermId;
  String _termLabel = 'Current Term';
  String? _selectedArrearsClassId;
  String? _selectedLedgerClassId;
  bool _showAllTermStructures = false;
  bool _showMobileLedgerFilters = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadFinanceData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    _receiptSearchCtrl.dispose();
    _ledgerVertCtrl.dispose();
    _ledgerHorizCtrl.dispose();
    _structVertCtrl.dispose();
    _structHorizCtrl.dispose();
    _receiptsVertCtrl.dispose();
    _receiptsHorizCtrl.dispose();
    _arrearsVertCtrl.dispose();
    _arrearsHorizCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFinanceData() async {
    final branding = await SchoolBranding.load();
    final db = await LocalDatabase.instance.database;

    final classes = await db.query('classes', orderBy: 'sort_order ASC, name ASC');
    final classMap = <String, String>{};
    for (final c in classes) {
      classMap[c['id'] as String] = (c['name'] ?? '').toString();
    }

    final allStudents = await db.query('students', orderBy: 'last_name ASC, first_name ASC');
    final studentMap = <String, Map<String, dynamic>>{};
    for (final s in allStudents) {
      studentMap[s['id'] as String] = s;
    }

    final activeStudents = allStudents
        .where((s) => (s['status'] ?? 'active').toString().toLowerCase() == 'active')
        .toList();

    final structures = await db.query('fee_structures');
    final payments = await db.query('fee_payments', orderBy: 'paid_at DESC');
    final years = await db.query('academic_years', where: 'is_current = 1');
    final allTerms = await db.query('terms');
    final currentTerms = allTerms.where((t) => (t['is_current'] ?? 0) == 1).toList();

    String? currentTermId;
    String termLabel = 'Current Term';
    if (currentTerms.isNotEmpty) {
      currentTermId = currentTerms.first['id'] as String;
      termLabel = years.isNotEmpty
          ? '${years.first['name']} • ${currentTerms.first['name']}'
          : currentTerms.first['name'].toString();
    } else if (allTerms.isNotEmpty) {
      currentTermId = allTerms.first['id'] as String;
      termLabel = allTerms.first['name'].toString();
    }

    if (!mounted) return;
    setState(() {
      _branding = branding;
      _classes = classes;
      _classNames = classMap;
      _termNamesById = {
        for (final t in allTerms) t['id'].toString(): (t['name'] ?? '').toString(),
      };
      _students = activeStudents;
      _studentsById = studentMap;
      _feeStructures = structures;
      _payments = payments;
      _termLabel = termLabel;
      _currentTermId = currentTermId;
      if (_selectedLedgerClassId != null && !classMap.containsKey(_selectedLedgerClassId)) {
        _selectedLedgerClassId = null;
      }
      if (_selectedArrearsClassId != null && !classMap.containsKey(_selectedArrearsClassId)) {
        _selectedArrearsClassId = null;
      }
    });
  }

  String _normalizeKey(String? raw) {
    return (raw ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  String _safeFileName(String raw) {
    return raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  }

  Future<Directory> _resolveExportDirectory() async {
    try {
      String? baseHome;
      if (Platform.isWindows) {
        baseHome = Platform.environment['USERPROFILE'];
      } else if (Platform.isMacOS || Platform.isLinux) {
        baseHome = Platform.environment['HOME'];
      }

      if (baseHome != null && baseHome.trim().isNotEmpty) {
        final docsDir = Directory(p.join(baseHome, 'Documents'));
        final target = await docsDir.exists()
            ? Directory(p.join(docsDir.path, 'SkulEdu_Exports'))
            : Directory(p.join(baseHome, 'SkulEdu_Exports'));
        if (!await target.exists()) {
          await target.create(recursive: true);
        }
        return target;
      }
    } catch (_) {
      // Fallback below
    }

    final dbPath = await getDatabasesPath();
    final fallbackDir = Directory(p.join(dbPath, 'SkulEdu_Exports'));
    if (!await fallbackDir.exists()) {
      await fallbackDir.create(recursive: true);
    }
    return fallbackDir;
  }

  List<Map<String, dynamic>> _getApplicableStructures(Map<String, dynamic> student) {
    final studentClassId = (student['current_class_id'] ?? '').toString().trim();
    if (studentClassId.isEmpty) return [];

    final studentClassNorm = _normalizeKey(_classNames[studentClassId] ?? studentClassId);
    final rawSec = (student['section'] ?? 'day').toString().trim().toLowerCase();
    final studentSection = rawSec.startsWith('board') ? 'boarding' : 'day';

    bool matchesClassAndSection(Map<String, dynamic> f) {
      final fClassId = (f['class_id'] ?? '').toString().trim();
      final fClassNorm = _normalizeKey(_classNames[fClassId] ?? fClassId);
      final classMatches = fClassId == studentClassId ||
          (studentClassNorm.isNotEmpty && fClassNorm == studentClassNorm);
      if (!classMatches) return false;

      final fSecRaw = (f['section'] ?? '').toString().trim().toLowerCase();
      final fSecNorm = fSecRaw.startsWith('board')
          ? 'boarding'
          : (fSecRaw == 'all' || fSecRaw.isEmpty ? 'all' : 'day');
      return fSecNorm == studentSection || fSecNorm == 'all';
    }

    final classMatches = _feeStructures.where(matchesClassAndSection).toList();
    if (classMatches.isEmpty) return [];

    if (_currentTermId != null && _currentTermId!.isNotEmpty) {
      // Strictly match the active term (or legacy term-less structures); never fall back to prior terms.
      return classMatches.where((f) {
        final fTerm = (f['term_id'] ?? '').toString().trim();
        return fTerm == _currentTermId || fTerm.isEmpty;
      }).toList();
    }

    return classMatches;
  }

  double _getGrossFee(Map<String, dynamic> student) {
    double total = 0;
    for (final f in _getApplicableStructures(student)) {
      total += (f['amount'] as num?)?.toDouble() ?? 0.0;
    }
    return total;
  }

  double _getStudentDiscount(Map<String, dynamic> student) {
    final gross = _getGrossFee(student);
    final pct = (student['bursary_percentage'] as num?)?.toDouble() ?? 0.0;
    final bursaryDiscount = gross * (pct.clamp(0.0, 100.0) / 100.0);
    return bursaryDiscount > gross ? gross : bursaryDiscount;
  }

  double _getMandatoryCharge(Map<String, dynamic> student) {
    final fixed = (student['fee_deduction_amount'] as num?)?.toDouble() ?? 0.0;
    return fixed > 0 ? fixed : 0.0;
  }

  double _getNetBilled(Map<String, dynamic> student) {
    final gross = _getGrossFee(student);
    final discount = _getStudentDiscount(student);
    final mandatory = _getMandatoryCharge(student);
    final afterBursary = (gross - discount) > 0 ? (gross - discount) : 0.0;
    return afterBursary + mandatory;
  }

  double _getStudentPaid(String studentId) {
    double paid = 0;
    for (final pay in _payments) {
      if (pay['student_id'] == studentId) {
        final pTerm = (pay['term_id'] ?? '').toString().trim();
        if (_currentTermId != null &&
            _currentTermId!.isNotEmpty &&
            pTerm.isNotEmpty &&
            pTerm != _currentTermId) {
          continue;
        }
        paid += (pay['amount_paid'] as num?)?.toDouble() ?? 0.0;
      }
    }
    return paid;
  }

  String _formatUgx(double amount) {
    final intVal = amount.round();
    final str = intVal.toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    return 'UGX ${str.replaceAllMapped(reg, (m) => '${m[1]},')}';
  }

  String _formatCompactUgx(double amount) {
    final intVal = amount.round();
    final str = intVal.toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    return str.replaceAllMapped(reg, (m) => '${m[1]},');
  }

  String _formatPaymentMethod(String method) {
    switch (method) {
      case 'cash':
        return 'Cash (Bursar Office)';
      case 'bank_deposit':
        return 'Bank Deposit';
      case 'mtn_momo':
        return 'MTN Mobile Money';
      case 'airtel_money':
        return 'Airtel Money';
      case 'schoolpay':
        return 'SchoolPay';
      default:
        return method.toUpperCase();
    }
  }

  String _shortPaymentMethod(String method) {
    switch (method) {
      case 'cash':
        return 'Cash';
      case 'bank_deposit':
        return 'Bank';
      case 'mtn_momo':
        return 'MTN MoMo';
      case 'airtel_money':
        return 'Airtel Money';
      case 'schoolpay':
        return 'SchoolPay';
      default:
        return method.toUpperCase();
    }
  }

  String _formatIsoDate(String? iso) {
    if (iso == null || iso.isEmpty) return '-';
    try {
      final dt = DateTime.parse(iso);
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      return iso.split('T').first;
    }
  }

  Future<void> _exportArrearsCsv(List<Map<String, dynamic>> defaulters) async {
    if (defaulters.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No learners with outstanding arrears in this list.')),
      );
      return;
    }

    try {
      final exportDir = await _resolveExportDirectory();

      final buffer = StringBuffer();
      buffer.writeln(
        'LIN / Reg No,Learner Name,Class,Section,Guardian Name,Guardian Phone,Net Billed (UGX),Paid (UGX),Arrears Due (UGX)',
      );

      for (final s in defaulters) {
        final net = _getNetBilled(s);
        final paid = _getStudentPaid(s['id'] as String);
        final arrears = net - paid;
        final row = [
          s['registration_no'] ?? '',
          '${s['first_name']} ${s['last_name']}',
          _classNames[s['current_class_id']] ?? '-',
          (s['section'] ?? 'day').toString().toUpperCase(),
          s['guardian_name'] ?? '',
          s['guardian_phone'] ?? '',
          net.round(),
          paid.round(),
          arrears.round(),
        ].map((v) => '"${v.toString().replaceAll('"', '""')}"').join(',');
        buffer.writeln(row);
      }

      final cleanSchool = _branding.schoolName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').split('.').first;
      final filePath = p.join(exportDir.path, '${cleanSchool}_Fees_Arrears_$stamp.csv');
      await File(filePath).writeAsString(buffer.toString());

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported ${defaulters.length} arrears records to: $filePath'),
          backgroundColor: _teal,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Copy Path',
            textColor: Colors.white,
            onPressed: () => Clipboard.setData(ClipboardData(text: filePath)),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Future<Uint8List> _buildReceiptPdf(
    Map<String, dynamic> payment,
    Map<String, dynamic> student,
  ) async {
    final branding = await SchoolBranding.load();
    _branding = branding;

    final pdf = pw.Document();
    final className = _classNames[student['current_class_id']] ?? '-';
    final netBilled = _getNetBilled(student);
    final totalPaid = _getStudentPaid(student['id'] as String);
    final balance = (netBilled - totalPaid) > 0 ? (netBilled - totalPaid) : 0.0;
    final amountPaidNow = (payment['amount_paid'] as num).toDouble();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              branding.buildPdfHeader(
                documentTitle: 'OFFICIAL SCHOOL FEES PAYMENT RECEIPT',
                subtitle: '$_termLabel  •  Receipt No: ${payment['receipt_number']}',
              ),
              pw.SizedBox(height: 16),
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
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
                          'Received From: ${student['first_name']} ${student['last_name']}',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text('LIN / Reg No: ${student['registration_no']}', style: const pw.TextStyle(fontSize: 10)),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Class & Section: $className (${(student['section'] ?? 'DAY').toString().toUpperCase()})',
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'Receipt No: ${payment['receipt_number']}',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 11,
                            color: PdfColor.fromHex('#0B2942'),
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Date Paid: ${_formatIsoDate(payment['paid_at']?.toString())}',
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Mode: ${_formatPaymentMethod((payment['payment_method'] ?? 'cash').toString())}',
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 16),
              pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 10),
                headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#00A896')),
                cellStyle: const pw.TextStyle(fontSize: 10),
                cellPadding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                headers: ['Description', 'Reference / Slip No.', 'Amount'],
                data: [
                  [
                    'School Fees Payment ($_termLabel)',
                    (payment['transaction_reference'] ?? 'N/A').toString(),
                    _formatUgx(amountPaidNow),
                  ],
                ],
              ),
              pw.SizedBox(height: 14),
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#F1F5F9'),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'Net Term Billed: ${_formatUgx(netBilled)}',
                      style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
                    ),
                    pw.Text(
                      'Total Paid to Date: ${_formatUgx(totalPaid)}',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 10,
                        color: PdfColor.fromHex('#047857'),
                      ),
                    ),
                    pw.Text(
                      'Balance Due: ${_formatUgx(balance)}',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 10.5,
                        color: balance > 0 ? PdfColor.fromHex('#B91C1C') : PdfColor.fromHex('#047857'),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 32),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('___________________________'),
                      pw.SizedBox(height: 3),
                      pw.Text('Parent / Payer Signature', style: const pw.TextStyle(fontSize: 9.5)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('___________________________'),
                      pw.SizedBox(height: 3),
                      pw.Text('School Bursar Signature & Stamp', style: const pw.TextStyle(fontSize: 9.5)),
                    ],
                  ),
                ],
              ),
              pw.Spacer(),
              branding.buildPdfFooter(),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  Future<Uint8List> _buildStudentStatementPdf(Map<String, dynamic> student) async {
    final branding = await SchoolBranding.load();
    _branding = branding;

    final pdf = pw.Document();
    final studentId = student['id'] as String;
    final classId = student['current_class_id'];
    final className = _classNames[classId] ?? '-';
    final section = (student['section'] ?? 'day').toString().toLowerCase();

    final applicableStructures = _getApplicableStructures(student);

    final studentPayments = _payments.where((pay) {
      if (pay['student_id'] != studentId) return false;
      final pTerm = (pay['term_id'] ?? '').toString().trim();
      if (_currentTermId != null &&
          _currentTermId!.isNotEmpty &&
          pTerm.isNotEmpty &&
          pTerm != _currentTermId) {
        return false;
      }
      return true;
    }).toList();

    final gross = _getGrossFee(student);
    final discount = _getStudentDiscount(student);
    final mandatory = _getMandatoryCharge(student);
    final netBilled = _getNetBilled(student);
    final paid = _getStudentPaid(studentId);
    final balance = (netBilled - paid) > 0 ? (netBilled - paid) : 0.0;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(26),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              branding.buildPdfHeader(
                documentTitle: 'STUDENT TERM FEES STATEMENT',
                subtitle: '$_termLabel  •  ${student['first_name']} ${student['last_name']}',
              ),
              pw.SizedBox(height: 12),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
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
                          'Learner: ${student['first_name']} ${student['last_name']}',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5),
                        ),
                        pw.Text('LIN / Reg No: ${student['registration_no']}', style: const pw.TextStyle(fontSize: 9.5)),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'Class: $className (${section.toUpperCase()})',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10.5),
                        ),
                        pw.Text(
                          'Guardian: ${student['guardian_name'] ?? '-'} (${student['guardian_phone'] ?? '-'})',
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Text(
                '1. Billed Fee Structure Breakdown',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: PdfColor.fromHex('#0B2942')),
              ),
              pw.SizedBox(height: 4),
              pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
                headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#0B2942')),
                cellStyle: const pw.TextStyle(fontSize: 9),
                cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                headers: ['Vote Head / Fee Item', 'Applicable Section', 'Amount'],
                data: applicableStructures.isEmpty
                    ? [
                        ['No fee structure configured for this class/section', '-', 'UGX 0']
                      ]
                    : applicableStructures
                        .map((f) => [
                              (f['vote_head'] ?? '-').toString(),
                              (f['section'] ?? '-').toString().toUpperCase(),
                              _formatUgx((f['amount'] as num).toDouble()),
                            ])
                        .toList(),
              ),
              pw.SizedBox(height: 14),
              pw.Text(
                '2. Payments & Receipts History',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10, color: PdfColor.fromHex('#0B2942')),
              ),
              pw.SizedBox(height: 4),
              pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
                headerDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#00A896')),
                cellStyle: const pw.TextStyle(fontSize: 9),
                cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                headers: ['Receipt No.', 'Date', 'Payment Method', 'Reference', 'Amount Paid'],
                data: studentPayments.isEmpty
                    ? [
                        ['-', '-', 'No payments recorded yet', '-', 'UGX 0']
                      ]
                    : studentPayments
                        .map((pay) => [
                              (pay['receipt_number'] ?? '-').toString(),
                              _formatIsoDate(pay['paid_at']?.toString()),
                              _formatPaymentMethod((pay['payment_method'] ?? 'cash').toString()),
                              (pay['transaction_reference'] ?? '-').toString(),
                              _formatUgx((pay['amount_paid'] as num).toDouble()),
                            ])
                        .toList(),
              ),
              pw.SizedBox(height: 14),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#F1F5F9'),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  children: [
                    pw.Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      alignment: pw.WrapAlignment.spaceBetween,
                      children: [
                        pw.Text('Gross Fees: ${_formatUgx(gross)}', style: const pw.TextStyle(fontSize: 9.5)),
                        pw.Text(
                          'Bursary / Waiver: -${_formatUgx(discount)}',
                          style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#6D28D9')),
                        ),
                        if (mandatory > 0)
                          pw.Text(
                            'Must-Pay Charge: +${_formatUgx(mandatory)}',
                            style: pw.TextStyle(fontSize: 9.5, color: PdfColor.fromHex('#0B2942')),
                          ),
                        pw.Text(
                          'Net Billed: ${_formatUgx(netBilled)}',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                        ),
                      ],
                    ),
                    pw.Divider(),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          'Total Paid: ${_formatUgx(paid)}',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10,
                            color: PdfColor.fromHex('#047857'),
                          ),
                        ),
                        pw.Text(
                          'Outstanding Balance: ${_formatUgx(balance)}',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 10.5,
                            color: balance > 0 ? PdfColor.fromHex('#B91C1C') : PdfColor.fromHex('#047857'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.Spacer(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.end,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('___________________________'),
                      pw.SizedBox(height: 3),
                      pw.Text('School Bursar Signature & Stamp', style: const pw.TextStyle(fontSize: 9)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 6),
              branding.buildPdfFooter(),
            ],
          );
        },
      ),
    );

    return pdf.save();
  }

  void _openPdfDialog({
    required Future<Uint8List> Function(PdfPageFormat) buildPdf,
    required String title,
    required String fileName,
  }) {
    final screenSize = MediaQuery.sizeOf(context);
    final isMobile = screenSize.width < 650;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: EdgeInsets.all(isMobile ? 8 : 24),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: SizedBox(
          width: isMobile ? screenSize.width : 820,
          height: isMobile ? screenSize.height * 0.9 : 690,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                color: _navy,
                child: Row(
                  children: [
                    const Icon(Icons.picture_as_pdf_outlined, color: Colors.white, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PdfPreview(
                  build: buildPdf,
                  pdfFileName: _safeFileName(fileName),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  double _dialogWidth(BuildContext context, {double desktop = 450}) {
    final w = MediaQuery.sizeOf(context).width;
    return w < 650 ? (w - 28).clamp(280.0, desktop) : desktop;
  }

  Widget _dialogHeader({
    required BuildContext ctx,
    required IconData icon,
    required Color accent,
    required String title,
    String? subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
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
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _navy),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(subtitle, style: const TextStyle(fontSize: 12, color: _muted)),
              ],
            ],
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: () => Navigator.pop(ctx),
          icon: const Icon(Icons.close, size: 20, color: _muted),
        ),
      ],
    );
  }

  Future<void> _showSetFeeStructureDialog({
    String? preselectedClassId,
    String? preselectedSection,
  }) async {
    if (_classes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please create classes first in Classes & Subjects.')),
      );
      return;
    }

    final formKey = GlobalKey<FormState>();
    final voteHeadCtrl = TextEditingController(text: 'Term Tuition & Welfare');
    final amountCtrl = TextEditingController();
    String selectedClassId = (preselectedClassId != null && _classNames.containsKey(preselectedClassId))
        ? preselectedClassId
        : _classes.first['id'] as String;
    String selectedSection = ['day', 'boarding', 'all'].contains(preselectedSection) ? preselectedSection! : 'day';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isPhone = MediaQuery.sizeOf(context).width < 650;
          return Dialog(
            insetPadding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 24, vertical: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SizedBox(
              width: _dialogWidth(context, desktop: 460),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _dialogHeader(
                          ctx: ctx,
                          icon: Icons.account_balance_wallet_outlined,
                          accent: _teal,
                          title: 'Set Class Fee Structure',
                          subtitle: _termLabel,
                        ),
                        const Divider(height: 22),
                        DropdownButtonFormField<String>(
                          key: ValueKey('struct_class_$selectedClassId'),
                          initialValue: selectedClassId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Class *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: _classes
                              .map((c) => DropdownMenuItem(
                                    value: c['id'] as String,
                                    child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                                  ))
                              .toList(),
                          onChanged: (v) => setDialogState(() => selectedClassId = v!),
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          key: ValueKey('struct_sec_$selectedSection'),
                          initialValue: selectedSection,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Student Section *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'boarding', child: Text('Boarding Students', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'day', child: Text('Day Scholars', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'all', child: Text('All Students (Day & Boarding)', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setDialogState(() => selectedSection = v!),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: voteHeadCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Fee Item / Vote Head *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: amountCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(
                            labelText: 'Amount (UGX) *',
                            hintText: 'e.g. 650000',
                            prefixText: 'UGX ',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) {
                            final val = double.tryParse(v ?? '');
                            if (val == null || val <= 0) return 'Enter a valid UGX amount';
                            return null;
                          },
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _teal,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              ),
                              icon: const Icon(Icons.save_outlined, size: 18),
                              label: const Text('Save Fee'),
                              onPressed: () async {
                                if (!formKey.currentState!.validate()) return;
                                final prefs = await SharedPreferences.getInstance();
                                final db = await LocalDatabase.instance.database;

                                await db.insert(
                                  'fee_structures',
                                  {
                                    'id': _uuid.v4(),
                                    'school_id': prefs.getString('school_id') ?? 'default_school',
                                    'term_id': _currentTermId ?? '',
                                    'class_id': selectedClassId,
                                    'section': selectedSection,
                                    'vote_head': voteHeadCtrl.text.trim(),
                                    'amount': double.parse(amountCtrl.text.trim()),
                                  },
                                  conflictAlgorithm: ConflictAlgorithm.replace,
                                );

                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                await _loadFinanceData();
                                widget.onDataChanged?.call();
                              },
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
        },
      ),
    );

    voteHeadCtrl.dispose();
    amountCtrl.dispose();
  }

  Future<void> _showBursaryDialog(Map<String, dynamic> student) async {
    final formKey = GlobalKey<FormState>();
    final grossFee = _getGrossFee(student);
    final currentPct = (student['bursary_percentage'] as num?)?.toDouble() ?? 0.0;
    final currentFixed = (student['fee_deduction_amount'] as num?)?.toDouble() ?? 0.0;

    final pctCtrl = TextEditingController(text: currentPct > 0 ? currentPct.toStringAsFixed(0) : '0');
    final fixedCtrl = TextEditingController(text: currentFixed > 0 ? currentFixed.toStringAsFixed(0) : '0');

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isPhone = MediaQuery.sizeOf(context).width < 650;
          final pctVal = (double.tryParse(pctCtrl.text.trim()) ?? 0.0).clamp(0.0, 100.0);
          final fixedVal = (double.tryParse(fixedCtrl.text.trim()) ?? 0.0).clamp(0.0, double.infinity);
          final afterBursary = (grossFee - grossFee * (pctVal / 100.0)).clamp(0.0, double.infinity);
          final previewNet = afterBursary + fixedVal;

          return Dialog(
            insetPadding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 24, vertical: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SizedBox(
              width: _dialogWidth(context, desktop: 460),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _dialogHeader(
                          ctx: ctx,
                          icon: Icons.percent_rounded,
                          accent: _purple,
                          title: 'Bursary & Fee Deduction',
                          subtitle: '${student['first_name']} ${student['last_name']}',
                        ),
                        const Divider(height: 22),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _border),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Gross Class Fee', style: TextStyle(fontSize: 11, color: _muted)),
                                  Text(
                                    _formatUgx(grossFee),
                                    style: const TextStyle(fontWeight: FontWeight.bold, color: _navy, fontSize: 13.5),
                                  ),
                                ],
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Text('New Net Billed', style: TextStyle(fontSize: 11, color: _muted)),
                                  Text(
                                    _formatUgx(previewNet),
                                    style: const TextStyle(fontWeight: FontWeight.bold, color: _purple, fontSize: 14),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: pctCtrl,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setDialogState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Bursary Percentage (0% - 100%)',
                            hintText: 'e.g. 50 for Half, 100 for Full',
                            suffixText: '%',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) {
                            final val = double.tryParse(v ?? '');
                            if (val == null || val < 0 || val > 100) {
                              return 'Enter a percentage between 0 and 100';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [0, 25, 50, 75, 100].map((preset) {
                            final selected = pctVal.round() == preset;
                            return ChoiceChip(
                              label: Text('$preset%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected ? _purple : _navy)),
                              selected: selected,
                              selectedColor: _purple.withValues(alpha: 0.14),
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) => setDialogState(() => pctCtrl.text = preset.toString()),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: fixedCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          onChanged: (_) => setDialogState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Mandatory Must-Pay Charge (UGX)',
                            hintText: 'Paid even on 100% bursary',
                            prefixText: 'UGX ',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) {
                            final val = double.tryParse(v ?? '');
                            if (val == null || val < 0) {
                              return 'Enter a valid UGX amount (or 0)';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _purple,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              ),
                              icon: const Icon(Icons.check, size: 18),
                              label: const Text('Apply Bursary'),
                              onPressed: () async {
                                if (!formKey.currentState!.validate()) return;
                                final db = await LocalDatabase.instance.database;

                                await db.update(
                                  'students',
                                  {
                                    'bursary_percentage': double.parse(pctCtrl.text.trim()),
                                    'fee_deduction_amount': double.parse(fixedCtrl.text.trim()),
                                    'is_synced': 0,
                                    'updated_at': DateTime.now().toIso8601String(),
                                  },
                                  where: 'id = ?',
                                  whereArgs: [student['id']],
                                );

                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                await _loadFinanceData();
                                widget.onDataChanged?.call();

                                if (!ctx.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Bursary / Deduction applied! Auto-syncing to cloud.'),
                                    backgroundColor: _purple,
                                  ),
                                );
                              },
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
        },
      ),
    );

    pctCtrl.dispose();
    fixedCtrl.dispose();
  }

  Future<void> _showCollectFeesDialog(Map<String, dynamic> student) async {
    final formKey = GlobalKey<FormState>();
    final shortTag = _uuid.v4().replaceAll('-', '').substring(0, 6).toUpperCase();
    final nextReceiptNo =
        'RCP-${DateTime.now().year}-${(_payments.length + 1).toString().padLeft(4, '0')}-$shortTag';

    final amountCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    String paymentMethod = 'cash';

    final netBilled = _getNetBilled(student);
    final paid = _getStudentPaid(student['id'] as String);
    final balance = netBilled - paid;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isPhone = MediaQuery.sizeOf(context).width < 650;
          return Dialog(
            insetPadding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 24, vertical: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: SizedBox(
              width: _dialogWidth(context, desktop: 470),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _dialogHeader(
                          ctx: ctx,
                          icon: Icons.payments_outlined,
                          accent: _teal,
                          title: 'Collect School Fees',
                          subtitle: '${student['first_name']} ${student['last_name']} • ${_classNames[student['current_class_id']] ?? '-'}',
                        ),
                        const Divider(height: 22),
                        Container(
                          padding: const EdgeInsets.all(12),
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
                                    const Text('Receipt Number', style: TextStyle(fontSize: 11, color: _muted)),
                                    const SizedBox(height: 2),
                                    Text(
                                      nextReceiptNo,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: _navy),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  const Text('Balance Due', style: TextStyle(fontSize: 11, color: _muted)),
                                  const SizedBox(height: 2),
                                  Text(
                                    _formatUgx(balance > 0 ? balance : 0),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: balance > 0 ? _danger : _success,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: amountCtrl,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: InputDecoration(
                            labelText: 'Amount Paid (UGX) *',
                            hintText: 'e.g. 300000',
                            prefixText: 'UGX ',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: balance > 0
                                ? TextButton(
                                    onPressed: () {
                                      setDialogState(() {
                                        amountCtrl.text = balance.round().toString();
                                      });
                                    },
                                    child: const Text('Full', style: TextStyle(fontWeight: FontWeight.bold, color: _teal)),
                                  )
                                : null,
                          ),
                          validator: (v) {
                            final val = double.tryParse(v ?? '');
                            if (val == null || val <= 0) return 'Enter a valid payment amount';
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          key: ValueKey('pay_method_$paymentMethod'),
                          initialValue: paymentMethod,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Payment Method *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'cash', child: Text('Cash at Bursar Office', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'bank_deposit', child: Text('Bank Deposit Slip', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'mtn_momo', child: Text('MTN Mobile Money', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'airtel_money', child: Text('Airtel Money', overflow: TextOverflow.ellipsis)),
                            DropdownMenuItem(value: 'schoolpay', child: Text('SchoolPay', overflow: TextOverflow.ellipsis)),
                          ],
                          onChanged: (v) => setDialogState(() => paymentMethod = v!),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: refCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Bank Slip / MoMo Transaction ID (Optional)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _teal,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              ),
                              icon: const Icon(Icons.receipt_long, size: 18),
                              label: const Text('Save & Receipt'),
                              onPressed: () async {
                                if (!formKey.currentState!.validate()) return;
                                final prefs = await SharedPreferences.getInstance();
                                final db = await LocalDatabase.instance.database;

                                final paymentRow = <String, dynamic>{
                                  'id': _uuid.v4(),
                                  'school_id': prefs.getString('school_id') ?? 'default_school',
                                  'student_id': student['id'],
                                  'term_id': _currentTermId ?? '',
                                  'receipt_number': nextReceiptNo,
                                  'amount_paid': double.parse(amountCtrl.text.trim()),
                                  'payment_method': paymentMethod,
                                  'transaction_reference': refCtrl.text.trim().isEmpty ? null : refCtrl.text.trim(),
                                  'received_by': prefs.getString('user_id'),
                                  'paid_at': DateTime.now().toIso8601String(),
                                  'is_synced': 0,
                                };

                                await db.insert(
                                  'fee_payments',
                                  paymentRow,
                                  conflictAlgorithm: ConflictAlgorithm.replace,
                                );

                                if (!ctx.mounted) return;
                                Navigator.pop(ctx);
                                await _loadFinanceData();
                                widget.onDataChanged?.call();

                                if (!mounted) return;
                                _openPdfDialog(
                                  buildPdf: (_) => _buildReceiptPdf(paymentRow, student),
                                  title: 'Official Receipt — $nextReceiptNo',
                                  fileName: '${_branding.schoolName}_$nextReceiptNo.pdf',
                                );
                              },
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
        },
      ),
    );

    amountCtrl.dispose();
    refCtrl.dispose();
  }

  Future<void> _deleteFeeStructure(Map<String, dynamic> structure) async {
    final className = _classNames[structure['class_id']] ?? 'Class';
    final voteHead = (structure['vote_head'] ?? 'Fee Item').toString();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Delete Fee Item?',
                style: TextStyle(fontWeight: FontWeight.bold, color: _navy, fontSize: 16),
              ),
            ),
          ],
        ),
        content: Text('Delete "$voteHead" for $className (${(structure['section'] ?? '-').toString().toUpperCase()})?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red.shade700, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final id = structure['id'].toString();
    final db = await LocalDatabase.instance.database;
    await LocalDatabase.instance.queueDeletion('fee_structures', id);
    await db.delete('fee_structures', where: 'id = ?', whereArgs: [id]);
    await _loadFinanceData();
    widget.onDataChanged?.call();
  }

  void _copyPhone(String phone) {
    final cleaned = phone.trim();
    if (cleaned.isEmpty || cleaned == '-') return;
    Clipboard.setData(ClipboardData(text: cleaned));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied guardian phone: $cleaned'),
        duration: const Duration(seconds: 2),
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

  Widget _miniAmountCell(String label, String amount, Color color, {CrossAxisAlignment align = CrossAxisAlignment.start}) {
    return Expanded(
      child: Column(
        crossAxisAlignment: align,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: _muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: align == CrossAxisAlignment.end
                ? Alignment.centerRight
                : (align == CrossAxisAlignment.center ? Alignment.center : Alignment.centerLeft),
            child: Text(
              amount,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(IconData icon, String title, String subtitle, {Widget? action}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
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

  Widget _buildDualScrollDataTable({
    required ScrollController horizController,
    required ScrollController vertController,
    required DataTable table,
  }) {
    return Scrollbar(
      controller: horizController,
      thumbVisibility: true,
      trackVisibility: true,
      child: SingleChildScrollView(
        controller: horizController,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 14),
        child: Scrollbar(
          controller: vertController,
          thumbVisibility: true,
          trackVisibility: true,
          notificationPredicate: (notif) => notif.depth == 1,
          child: SingleChildScrollView(
            controller: vertController,
            scrollDirection: Axis.vertical,
            child: table,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 650;
    final outerPadding = isPhone ? 12.0 : 22.0;

    double totalNetExpected = 0;
    double totalCollected = 0;
    int defaulterCount = 0;
    for (final s in _students) {
      final net = _getNetBilled(s);
      final paid = _getStudentPaid(s['id'] as String);
      totalNetExpected += net;
      totalCollected += paid;
      if (net - paid > 0) defaulterCount++;
    }
    final totalArrears = (totalNetExpected - totalCollected) > 0 ? (totalNetExpected - totalCollected) : 0.0;
    final collectionRatio = totalNetExpected > 0 ? (totalCollected / totalNetExpected).clamp(0.0, 1.0) : 0.0;
    final collectionPct = (collectionRatio * 100).round();

    return Padding(
      padding: EdgeInsets.fromLTRB(outerPadding, isPhone ? 10 : 18, outerPadding, isPhone ? 8 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isPhone)
            _buildMobileSummary(totalNetExpected, totalCollected, totalArrears, collectionRatio, collectionPct)
          else
            _buildDesktopSummary(totalNetExpected, totalCollected, totalArrears, collectionRatio, collectionPct),
          SizedBox(height: isPhone ? 10 : 14),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: !isPhone,
              tabAlignment: isPhone ? TabAlignment.fill : TabAlignment.start,
              labelColor: _navy,
              unselectedLabelColor: _muted,
              indicatorColor: _teal,
              indicatorWeight: 3,
              dividerColor: Colors.transparent,
              labelPadding: EdgeInsets.symmetric(horizontal: isPhone ? 4 : 18),
              labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: isPhone ? 11.5 : 13.5),
              unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: isPhone ? 11.5 : 13.5),
              tabs: isPhone
                  ? [
                      const Tab(icon: Icon(Icons.payments_outlined, size: 17), text: 'Ledger', iconMargin: EdgeInsets.only(bottom: 2)),
                      const Tab(icon: Icon(Icons.account_balance_wallet_outlined, size: 17), text: 'Fees', iconMargin: EdgeInsets.only(bottom: 2)),
                      const Tab(icon: Icon(Icons.receipt_long_outlined, size: 17), text: 'Receipts', iconMargin: EdgeInsets.only(bottom: 2)),
                      Tab(
                        icon: const Icon(Icons.warning_amber_rounded, size: 17),
                        text: defaulterCount > 0 ? 'Arrears ($defaulterCount)' : 'Arrears',
                        iconMargin: const EdgeInsets.only(bottom: 2),
                      ),
                    ]
                  : [
                      const Tab(icon: Icon(Icons.payments_outlined, size: 18), text: 'Collection Ledger'),
                      const Tab(icon: Icon(Icons.account_balance_wallet_outlined, size: 18), text: 'Class Fee Structures'),
                      const Tab(icon: Icon(Icons.receipt_long_outlined, size: 18), text: 'Receipts & Payments'),
                      Tab(
                        icon: const Icon(Icons.warning_amber_rounded, size: 18),
                        text: defaulterCount > 0 ? 'Arrears & Defaulters ($defaulterCount)' : 'Arrears & Defaulters',
                      ),
                    ],
            ),
          ),
          SizedBox(height: isPhone ? 10 : 14),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildCollectionLedgerTab(isPhone),
                _buildFeeStructuresTab(isPhone),
                _buildReceiptsHistoryTab(isPhone),
                _buildArrearsReportTab(isPhone),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileSummary(
    double expected,
    double collected,
    double arrears,
    double ratio,
    int pct,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _navy,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _termLabel,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _teal.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$pct% Collected',
                  style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Collected', style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.7))),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formatUgx(collected),
                        style: const TextStyle(color: Color(0xFF5EEAD4), fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.16), margin: const EdgeInsets.symmetric(horizontal: 10)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Arrears Due', style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.7))),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formatUgx(arrears),
                        style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 5,
              backgroundColor: Colors.white.withValues(alpha: 0.16),
              valueColor: const AlwaysStoppedAnimation<Color>(_teal),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Net expected: ${_formatUgx(expected)}  •  ${_students.length} active learners',
            style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.72)),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopSummary(
    double expected,
    double collected,
    double arrears,
    double ratio,
    int pct,
  ) {
    return Row(
      children: [
        Expanded(
          child: _financeCard(
            title: 'Net Expected Fees',
            value: _formatUgx(expected),
            subtitle: _termLabel,
            icon: Icons.account_balance,
            color: _navy,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _financeCard(
            title: 'Total Collected ($pct%)',
            value: _formatUgx(collected),
            icon: Icons.check_circle_outline,
            color: _teal,
            progress: ratio,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _financeCard(
            title: 'Outstanding Arrears',
            value: _formatUgx(arrears),
            subtitle: '${_students.length} active learners',
            icon: Icons.pending_actions,
            color: _danger,
          ),
        ),
      ],
    );
  }

  Widget _buildCollectionLedgerTab(bool isPhone) {
    final safeLedgerClassId =
        (_selectedLedgerClassId != null && _classNames.containsKey(_selectedLedgerClassId))
            ? _selectedLedgerClassId
            : null;

    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = _students.where((s) {
      if (safeLedgerClassId != null && s['current_class_id'] != safeLedgerClassId) {
        return false;
      }
      final name = '${s['first_name']} ${s['last_name']}'.toLowerCase();
      final reg = (s['registration_no'] ?? '').toString().toLowerCase();
      return query.isEmpty || name.contains(query) || reg.contains(query);
    }).toList();

    if (isPhone) {
      final hasFilter = safeLedgerClassId != null;
      return ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Search student or LIN...',
                          prefixIcon: const Icon(Icons.search, size: 19),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                )
                              : null,
                          border: const OutlineInputBorder(),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Badge(
                      isLabelVisible: hasFilter,
                      backgroundColor: _teal,
                      label: const Text('1'),
                      child: IconButton.outlined(
                        tooltip: 'Filter by Class',
                        onPressed: () => setState(() => _showMobileLedgerFilters = !_showMobileLedgerFilters),
                        icon: Icon(
                          _showMobileLedgerFilters ? Icons.filter_alt : Icons.filter_alt_outlined,
                          color: hasFilter ? _teal : _navy,
                          size: 20,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: _navy),
                      tooltip: 'Add Class Fee Structure',
                      onPressed: _showSetFeeStructureDialog,
                      icon: const Icon(Icons.add_card, color: Colors.white, size: 19),
                    ),
                  ],
                ),
                if (_showMobileLedgerFilters || hasFilter) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    key: ValueKey('mob_ledger_class_$safeLedgerClassId'),
                    initialValue: safeLedgerClassId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Filter Class',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('All Classes', overflow: TextOverflow.ellipsis)),
                      ..._classes.map((c) => DropdownMenuItem<String?>(
                            value: c['id'] as String,
                            child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                          )),
                    ],
                    onChanged: (val) => setState(() => _selectedLedgerClassId = val),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              'Showing ${filtered.length} learner${filtered.length == 1 ? '' : 's'}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted),
            ),
          ),
          if (filtered.isEmpty)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: _emptyState(
                Icons.person_search_outlined,
                'No matching learners',
                'Try a different name, LIN, or class filter.',
              ),
            )
          else
            ...filtered.map((s) => _buildMobileLedgerCard(s)),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Search student by name or LIN...',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 195,
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('desk_ledger_class_$safeLedgerClassId'),
                  initialValue: safeLedgerClassId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Filter Class', border: OutlineInputBorder(), isDense: true),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('All Classes', overflow: TextOverflow.ellipsis)),
                    ..._classes.map((c) => DropdownMenuItem<String?>(
                          value: c['id'] as String,
                          child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (val) => setState(() => _selectedLedgerClassId = val),
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                onPressed: _showSetFeeStructureDialog,
                icon: const Icon(Icons.add_card, size: 18),
                label: const Text('Add Class Fee Structure'),
              ),
            ],
          ),
          const Divider(height: 22),
          Expanded(
            child: filtered.isEmpty
                ? _emptyState(
                    Icons.person_search_outlined,
                    'No active students match your search',
                    'Clear filters or register learners in Students.',
                  )
                : _buildDualScrollDataTable(
                    horizController: _ledgerHorizCtrl,
                    vertController: _ledgerVertCtrl,
                    table: DataTable(
                      columnSpacing: 22,
                      dataRowMinHeight: 58,
                      dataRowMaxHeight: 68,
                      headingRowColor: WidgetStateProperty.all(_surface),
                      columns: const [
                        DataColumn(label: Text('Student', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Class', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Net Fee & Bursary', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Paid', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Balance', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                      ],
                      rows: filtered.map((s) {
                        final gross = _getGrossFee(s);
                        final discount = _getStudentDiscount(s);
                        final mandatory = _getMandatoryCharge(s);
                        final net = _getNetBilled(s);
                        final paid = _getStudentPaid(s['id'] as String);
                        final balance = net - paid;
                        final className = _classNames[s['current_class_id']] ?? '-';
                        final pct = (s['bursary_percentage'] as num?)?.toDouble() ?? 0.0;

                        return DataRow(cells: [
                          DataCell(Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('${s['first_name']} ${s['last_name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text((s['registration_no'] ?? '-').toString(), style: const TextStyle(fontSize: 11, color: _muted)),
                            ],
                          )),
                          DataCell(Text('$className (${(s['section'] ?? 'day').toString().toUpperCase()})')),
                          DataCell(Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(_formatUgx(net), style: const TextStyle(fontWeight: FontWeight.bold)),
                              if (gross == 0)
                                InkWell(
                                  onTap: () => _showSetFeeStructureDialog(
                                    preselectedClassId: s['current_class_id']?.toString(),
                                    preselectedSection: (s['section'] ?? 'day').toString().toLowerCase(),
                                  ),
                                  child: Text(
                                    'No $className fee set — Tap to configure',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: _warn,
                                      fontWeight: FontWeight.w600,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                )
                              else if (discount > 0 || mandatory > 0)
                                Text(
                                  'Gross ${_formatUgx(gross)}${pct > 0 ? ' (-${pct.toInt()}% Bursary)' : ''}${mandatory > 0 ? ' + ${_formatUgx(mandatory)} Must-Pay' : ''}',
                                  style: const TextStyle(fontSize: 11, color: _purple, fontWeight: FontWeight.w600),
                                ),
                            ],
                          )),
                          DataCell(Text(_formatUgx(paid), style: const TextStyle(color: _teal, fontWeight: FontWeight.w600))),
                          DataCell(
                            Text(
                              _formatUgx(balance > 0 ? balance : 0),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: balance > 0 ? _danger : _success,
                              ),
                            ),
                          ),
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: _purple,
                                    side: const BorderSide(color: _purple),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                  onPressed: () => _showBursaryDialog(s),
                                  icon: const Icon(Icons.percent, size: 14),
                                  label: const Text('Bursary', style: TextStyle(fontSize: 12)),
                                ),
                                const SizedBox(width: 6),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _teal,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  ),
                                  onPressed: () => _showCollectFeesDialog(s),
                                  icon: const Icon(Icons.payments_outlined, size: 14),
                                  label: const Text('Pay', style: TextStyle(fontSize: 12)),
                                ),
                                const SizedBox(width: 6),
                                IconButton(
                                  tooltip: 'Print Student Fee Statement',
                                  icon: const Icon(Icons.picture_as_pdf_outlined, color: _navy),
                                  onPressed: () => _openPdfDialog(
                                    buildPdf: (_) => _buildStudentStatementPdf(s),
                                    title: 'Fee Statement — ${s['first_name']} ${s['last_name']}',
                                    fileName: '${_branding.schoolName}_${s['registration_no']}_Statement.pdf',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLedgerCard(Map<String, dynamic> s) {
    final gross = _getGrossFee(s);
    final discount = _getStudentDiscount(s);
    final mandatory = _getMandatoryCharge(s);
    final net = _getNetBilled(s);
    final paid = _getStudentPaid(s['id'] as String);
    final balance = net - paid;
    final className = _classNames[s['current_class_id']] ?? '-';
    final sec = (s['section'] ?? 'day').toString().toUpperCase();
    final pct = (s['bursary_percentage'] as num?)?.toDouble() ?? 0.0;

    final String statusLabel;
    final Color statusFg;
    final Color statusBg;
    if (gross == 0 && mandatory == 0) {
      statusLabel = 'No Fee Set';
      statusFg = _warn;
      statusBg = _warnBg;
    } else if (balance <= 0) {
      statusLabel = 'Cleared';
      statusFg = _success;
      statusBg = _successBg;
    } else if (paid > 0) {
      statusLabel = 'Partial';
      statusFg = _warn;
      statusBg = _warnBg;
    } else {
      statusLabel = 'Unpaid';
      statusFg = _danger;
      statusBg = _dangerBg;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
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
                      '${s['first_name']} ${s['last_name']}',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: _navy),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${s['registration_no'] ?? '-'}  •  $className ($sec)',
                      style: const TextStyle(fontSize: 11.5, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _tag(statusLabel, statusFg, statusBg),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _border),
            ),
            child: Row(
              children: [
                _miniAmountCell('NET BILLED', _formatCompactUgx(net), _navy),
                _miniAmountCell('PAID', _formatCompactUgx(paid), _teal, align: CrossAxisAlignment.center),
                _miniAmountCell('BALANCE', _formatCompactUgx(balance > 0 ? balance : 0), balance > 0 ? _danger : _success, align: CrossAxisAlignment.end),
              ],
            ),
          ),
          if (gross == 0) ...[
            const SizedBox(height: 8),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _showSetFeeStructureDialog(
                preselectedClassId: s['current_class_id']?.toString(),
                preselectedSection: (s['section'] ?? 'day').toString().toLowerCase(),
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: _warnBg, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, size: 14, color: _warn),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'No $className fee configured — Tap to set',
                        style: const TextStyle(fontSize: 11.5, color: _warn, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else if (discount > 0 || mandatory > 0) ...[
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                if (pct > 0) _tag('Bursary -${pct.toInt()}%', _purple, _purple.withValues(alpha: 0.08)),
                if (mandatory > 0) _tag('Must-Pay +${_formatCompactUgx(mandatory)}', _navy, _surface),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _purple,
                    side: const BorderSide(color: _purple),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _showBursaryDialog(s),
                  icon: const Icon(Icons.percent, size: 14),
                  label: const Text('Bursary', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _showCollectFeesDialog(s),
                  icon: const Icon(Icons.payments_outlined, size: 14),
                  label: const Text('Collect', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                tooltip: 'Print Statement PDF',
                visualDensity: VisualDensity.compact,
                onPressed: () => _openPdfDialog(
                  buildPdf: (_) => _buildStudentStatementPdf(s),
                  title: 'Fee Statement — ${s['first_name']} ${s['last_name']}',
                  fileName: '${_branding.schoolName}_${s['registration_no']}_Statement.pdf',
                ),
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 18, color: _navy),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFeeStructuresTab(bool isPhone) {
    final visibleStructures = _showAllTermStructures || _currentTermId == null || _currentTermId!.isEmpty
        ? _feeStructures
        : _feeStructures.where((f) {
            final fTerm = (f['term_id'] ?? '').toString().trim();
            return fTerm == _currentTermId || fTerm.isEmpty;
          }).toList();

    if (isPhone) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _showAllTermStructures ? 'All Terms Fee Structures' : 'Structures • $_termLabel',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold, color: _navy),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilterChip(
                      label: const Text('All Terms', style: TextStyle(fontSize: 12)),
                      selected: _showAllTermStructures,
                      visualDensity: VisualDensity.compact,
                      onSelected: (val) => setState(() => _showAllTermStructures = val),
                    ),
                    const Spacer(),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _teal,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      onPressed: _showSetFeeStructureDialog,
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('New Fee Item', style: TextStyle(fontSize: 12.5)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (visibleStructures.isEmpty)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: _emptyState(
                Icons.account_balance_wallet_outlined,
                'No fee structures yet',
                'Add tuition and functional fees for each class and section.',
                action: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white),
                  onPressed: _showSetFeeStructureDialog,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add First Fee Item'),
                ),
              ),
            )
          else
            ...visibleStructures.map((f) {
              final termName = _termNamesById[(f['term_id'] ?? '').toString()] ?? 'General';
              final section = (f['section'] ?? '-').toString().toUpperCase();
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: _navy.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        _classNames[f['class_id']] ?? '-',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _navy),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (f['vote_head'] ?? '-').toString(),
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: _navy),
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _tag(section, _teal, _teal.withValues(alpha: 0.08)),
                              _tag(termName, _muted, _surface),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _formatUgx((f['amount'] as num).toDouble()),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _navy),
                        ),
                        IconButton(
                          tooltip: 'Delete Fee Item',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                          icon: Icon(Icons.delete_outline, color: Colors.red.shade600, size: 19),
                          onPressed: () => _deleteFeeStructure(f),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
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
              Text(
                _showAllTermStructures
                    ? 'Configured Class Fee Structures (All Terms)'
                    : 'Configured Class Fee Structures ($_termLabel)',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _navy),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilterChip(
                    label: const Text('Show All Terms', style: TextStyle(fontSize: 12)),
                    selected: _showAllTermStructures,
                    onSelected: (val) => setState(() => _showAllTermStructures = val),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: _teal, foregroundColor: Colors.white),
                    onPressed: _showSetFeeStructureDialog,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('New Fee Item'),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 22),
          Expanded(
            child: visibleStructures.isEmpty
                ? _emptyState(
                    Icons.account_balance_wallet_outlined,
                    'No fee structures configured for this term',
                    'Click "New Fee Item" to set class tuition and functional fees.',
                  )
                : _buildDualScrollDataTable(
                    horizController: _structHorizCtrl,
                    vertController: _structVertCtrl,
                    table: DataTable(
                      headingRowColor: WidgetStateProperty.all(_surface),
                      columns: const [
                        DataColumn(label: Text('Class', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Section', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Vote Head / Fee Item', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Term', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Amount (UGX)', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Delete', style: TextStyle(fontWeight: FontWeight.bold))),
                      ],
                      rows: visibleStructures.map((f) {
                        final termName = _termNamesById[(f['term_id'] ?? '').toString()] ?? '-';
                        return DataRow(cells: [
                          DataCell(Text(_classNames[f['class_id']] ?? '-', style: const TextStyle(fontWeight: FontWeight.w600))),
                          DataCell(Text((f['section'] ?? '-').toString().toUpperCase())),
                          DataCell(Text((f['vote_head'] ?? '-').toString())),
                          DataCell(Text(termName)),
                          DataCell(Text(
                            _formatUgx((f['amount'] as num).toDouble()),
                            style: const TextStyle(fontWeight: FontWeight.bold, color: _navy),
                          )),
                          DataCell(
                            IconButton(
                              tooltip: 'Delete Fee Item',
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: () => _deleteFeeStructure(f),
                            ),
                          ),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildReceiptsHistoryTab(bool isPhone) {
    final q = _receiptSearchCtrl.text.trim().toLowerCase();
    final filteredPayments = _payments.where((pay) {
      final student = _studentsById[pay['student_id']] ?? {};
      final sName = '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.toLowerCase();
      final rcp = (pay['receipt_number'] ?? '').toString().toLowerCase();
      return q.isEmpty || sName.contains(q) || rcp.contains(q);
    }).toList();

    if (isPhone) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: TextField(
              controller: _receiptSearchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search receipt no. or student...',
                prefixIcon: const Icon(Icons.receipt_long, size: 19),
                suffixIcon: _receiptSearchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _receiptSearchCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
                border: const OutlineInputBorder(),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              '${filteredPayments.length} receipt${filteredPayments.length == 1 ? '' : 's'}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted),
            ),
          ),
          if (filteredPayments.isEmpty)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: _emptyState(
                Icons.receipt_long_outlined,
                'No payment receipts yet',
                'Recorded fee payments will appear here for reprinting.',
              ),
            )
          else
            ...filteredPayments.map((pay) {
              final student = _studentsById[pay['student_id']] ??
                  {'first_name': 'Unknown', 'last_name': 'Learner', 'registration_no': '-'};
              final className = _classNames[student['current_class_id']] ?? '-';
              final ref = pay['transaction_reference']?.toString();
              final method = _shortPaymentMethod((pay['payment_method'] ?? 'cash').toString());

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            (pay['receipt_number'] ?? '-').toString(),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _navy),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatIsoDate(pay['paid_at']?.toString()),
                          style: const TextStyle(fontSize: 11.5, color: _muted),
                        ),
                      ],
                    ),
                    const Divider(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${student['first_name']} ${student['last_name']}',
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _navy),
                              ),
                              const SizedBox(height: 3),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  _tag(className, _navy, _surface),
                                  _tag(
                                    ref != null && ref.isNotEmpty ? '$method • $ref' : method,
                                    _teal,
                                    _teal.withValues(alpha: 0.08),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              _formatUgx((pay['amount_paid'] as num).toDouble()),
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: _teal),
                            ),
                            const SizedBox(height: 6),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _navy,
                                foregroundColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              ),
                              onPressed: () => _openPdfDialog(
                                buildPdf: (_) => _buildReceiptPdf(pay, student),
                                title: 'Receipt — ${pay['receipt_number']}',
                                fileName: '${_branding.schoolName}_${pay['receipt_number']}.pdf',
                              ),
                              icon: const Icon(Icons.print, size: 14),
                              label: const Text('PDF', style: TextStyle(fontSize: 11.5)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 360,
            child: TextField(
              controller: _receiptSearchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search receipt number or student name...',
                prefixIcon: Icon(Icons.receipt_long),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const Divider(height: 22),
          Expanded(
            child: filteredPayments.isEmpty
                ? _emptyState(
                    Icons.receipt_long_outlined,
                    'No fee payment receipts recorded yet',
                    'Collect a payment in the Ledger tab to generate receipts.',
                  )
                : _buildDualScrollDataTable(
                    horizController: _receiptsHorizCtrl,
                    vertController: _receiptsVertCtrl,
                    table: DataTable(
                      headingRowColor: WidgetStateProperty.all(_surface),
                      columns: const [
                        DataColumn(label: Text('Receipt No.', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Student', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Class', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Date', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Method & Ref', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Amount Paid', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Print Receipt', style: TextStyle(fontWeight: FontWeight.bold))),
                      ],
                      rows: filteredPayments.map((pay) {
                        final student = _studentsById[pay['student_id']] ??
                            {'first_name': 'Unknown', 'last_name': 'Learner', 'registration_no': '-'};
                        final className = _classNames[student['current_class_id']] ?? '-';
                        final ref = pay['transaction_reference']?.toString();

                        return DataRow(cells: [
                          DataCell(Text((pay['receipt_number'] ?? '-').toString(), style: const TextStyle(fontWeight: FontWeight.bold))),
                          DataCell(Text('${student['first_name']} ${student['last_name']}')),
                          DataCell(Text(className)),
                          DataCell(Text(_formatIsoDate(pay['paid_at']?.toString()))),
                          DataCell(Text(
                            '${_formatPaymentMethod((pay['payment_method'] ?? 'cash').toString())}${ref != null && ref.isNotEmpty ? ' ($ref)' : ''}',
                          )),
                          DataCell(Text(
                            _formatUgx((pay['amount_paid'] as num).toDouble()),
                            style: const TextStyle(fontWeight: FontWeight.bold, color: _teal),
                          )),
                          DataCell(
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _navy,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              ),
                              onPressed: () => _openPdfDialog(
                                buildPdf: (_) => _buildReceiptPdf(pay, student),
                                title: 'Receipt — ${pay['receipt_number']}',
                                fileName: '${_branding.schoolName}_${pay['receipt_number']}.pdf',
                              ),
                              icon: const Icon(Icons.print, size: 15),
                              label: const Text('Reprint', style: TextStyle(fontSize: 12)),
                            ),
                          ),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildArrearsReportTab(bool isPhone) {
    final safeArrearsClassId =
        (_selectedArrearsClassId != null && _classNames.containsKey(_selectedArrearsClassId))
            ? _selectedArrearsClassId
            : null;

    final defaulters = _students.where((s) {
      if (safeArrearsClassId != null && s['current_class_id'] != safeArrearsClassId) {
        return false;
      }
      final balance = _getNetBilled(s) - _getStudentPaid(s['id'] as String);
      return balance > 0;
    }).toList();

    double filteredTotalDue = 0;
    for (final s in defaulters) {
      filteredTotalDue += _getNetBilled(s) - _getStudentPaid(s['id'] as String);
    }

    if (isPhone) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        key: ValueKey('mob_arrears_class_$safeArrearsClassId'),
                        initialValue: safeArrearsClassId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Filter Class',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem<String?>(value: null, child: Text('All Classes', overflow: TextOverflow.ellipsis)),
                          ..._classes.map((c) => DropdownMenuItem<String?>(
                                value: c['id'] as String,
                                child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                              )),
                        ],
                        onChanged: (val) => setState(() => _selectedArrearsClassId = val),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                      onPressed: defaulters.isEmpty ? null : () => _exportArrearsCsv(defaulters),
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: const Text('CSV', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: _dangerBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _danger.withValues(alpha: 0.16)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, size: 16, color: _danger),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${defaulters.length} pending balance${defaulters.length == 1 ? '' : 's'}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _danger),
                        ),
                      ),
                      Text(
                        _formatUgx(filteredTotalDue),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: _danger),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (defaulters.isEmpty)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: _emptyState(
                Icons.verified_outlined,
                'No outstanding arrears!',
                'All learners in this selection have cleared their fees.',
              ),
            )
          else
            ...defaulters.map((s) {
              final net = _getNetBilled(s);
              final paid = _getStudentPaid(s['id'] as String);
              final arrears = net - paid;
              final guardianName = (s['guardian_name'] ?? '-').toString();
              final guardianPhone = (s['guardian_phone'] ?? '').toString().trim();

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _border),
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
                                '${s['first_name']} ${s['last_name']}',
                                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: _navy),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _classNames[s['current_class_id']] ?? '-',
                                style: const TextStyle(fontSize: 11.5, color: _muted),
                              ),
                            ],
                          ),
                        ),
                        _tag(_formatUgx(arrears), _danger, _dangerBg),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: guardianPhone.isEmpty ? null : () => _copyPhone(guardianPhone),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _border),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.phone_outlined, size: 14, color: _navy),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '$guardianName${guardianPhone.isNotEmpty ? ' • $guardianPhone' : ''}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: _navy, fontWeight: FontWeight.w500),
                              ),
                            ),
                            if (guardianPhone.isNotEmpty)
                              const Icon(Icons.copy_rounded, size: 13, color: _muted),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _miniAmountCell('NET BILLED', _formatCompactUgx(net), _navy),
                        _miniAmountCell('PAID', _formatCompactUgx(paid), _teal, align: CrossAxisAlignment.center),
                        _miniAmountCell('DUE', _formatCompactUgx(arrears), _danger, align: CrossAxisAlignment.end),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _teal,
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                            onPressed: () => _showCollectFeesDialog(s),
                            icon: const Icon(Icons.payments_outlined, size: 15),
                            label: const Text('Collect Payment', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.outlined(
                          tooltip: 'Print Statement PDF',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _openPdfDialog(
                            buildPdf: (_) => _buildStudentStatementPdf(s),
                            title: 'Fee Statement — ${s['first_name']} ${s['last_name']}',
                            fileName: '${_branding.schoolName}_${s['registration_no']}_Statement.pdf',
                          ),
                          icon: const Icon(Icons.picture_as_pdf_outlined, size: 18, color: _navy),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 250,
                child: DropdownButtonFormField<String?>(
                  key: ValueKey('desk_arrears_class_$safeArrearsClassId'),
                  initialValue: safeArrearsClassId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Filter by Class', border: OutlineInputBorder(), isDense: true),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('All Classes', overflow: TextOverflow.ellipsis)),
                    ..._classes.map((c) => DropdownMenuItem<String?>(
                          value: c['id'] as String,
                          child: Text((c['name'] ?? '').toString(), overflow: TextOverflow.ellipsis),
                        )),
                  ],
                  onChanged: (val) => setState(() => _selectedArrearsClassId = val),
                ),
              ),
              Text(
                'Pending: ${defaulters.length} learner${defaulters.length == 1 ? '' : 's'} (${_formatUgx(filteredTotalDue)})',
                style: const TextStyle(fontWeight: FontWeight.bold, color: _danger),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                ),
                onPressed: defaulters.isEmpty ? null : () => _exportArrearsCsv(defaulters),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Export Arrears CSV'),
              ),
            ],
          ),
          const Divider(height: 22),
          Expanded(
            child: defaulters.isEmpty
                ? _emptyState(
                    Icons.verified_outlined,
                    'No learners with outstanding arrears!',
                    'Every learner in this class selection is cleared.',
                  )
                : _buildDualScrollDataTable(
                    horizController: _arrearsHorizCtrl,
                    vertController: _arrearsVertCtrl,
                    table: DataTable(
                      headingRowColor: WidgetStateProperty.all(_dangerBg),
                      columns: const [
                        DataColumn(label: Text('Student', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Class', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Guardian Contact', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Net Billed', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Paid', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Arrears Due', style: TextStyle(fontWeight: FontWeight.bold))),
                        DataColumn(label: Text('Quick Collect', style: TextStyle(fontWeight: FontWeight.bold))),
                      ],
                      rows: defaulters.map((s) {
                        final net = _getNetBilled(s);
                        final paid = _getStudentPaid(s['id'] as String);
                        final arrears = net - paid;

                        return DataRow(cells: [
                          DataCell(Text('${s['first_name']} ${s['last_name']}', style: const TextStyle(fontWeight: FontWeight.w600))),
                          DataCell(Text(_classNames[s['current_class_id']] ?? '-')),
                          DataCell(Text('${s['guardian_name'] ?? '-'} (${s['guardian_phone'] ?? '-'})')),
                          DataCell(Text(_formatUgx(net))),
                          DataCell(Text(_formatUgx(paid))),
                          DataCell(Text(
                            _formatUgx(arrears),
                            style: const TextStyle(fontWeight: FontWeight.bold, color: _danger),
                          )),
                          DataCell(
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _teal,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              onPressed: () => _showCollectFeesDialog(s),
                              icon: const Icon(Icons.payments_outlined, size: 14),
                              label: const Text('Collect', style: TextStyle(fontSize: 12)),
                            ),
                          ),
                        ]);
                      }).toList(),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _financeCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    String? subtitle,
    double? progress,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold, color: color),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  title,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _muted),
                  overflow: TextOverflow.ellipsis,
                ),
                if (progress != null) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 4,
                      backgroundColor: _border,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                ] else if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 11, color: _muted), overflow: TextOverflow.ellipsis),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}