import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/local_db.dart';
import '../services/api_sync_service.dart';
import '../utils/school_branding.dart';

class ParentPortalScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  const ParentPortalScreen({super.key, this.onDataChanged});

  @override
  State<ParentPortalScreen> createState() => _ParentPortalScreenState();
}

class _ParentPortalScreenState extends State<ParentPortalScreen>
    with SingleTickerProviderStateMixin {
  static const _navy = Color(0xFF0B2942);
  static const _teal = Color(0xFF00A896);
  static const _tealBg = Color(0xFFE6F7F5);
  static const _success = Color(0xFF047857);
  static const _successBg = Color(0xFFECFDF5);
  static const _amber = Color(0xFFD97706);
  static const _amberBg = Color(0xFFFFFBEB);
  static const _danger = Color(0xFFB91C1C);
  static const _dangerBg = Color(0xFFFEF2F2);
  static const _surface = Color(0xFFF8FAFC);
  static const _border = Color(0xFFE2E8F0);
  static const _muted = Color(0xFF64748B);

  static const List<MapEntry<int, String>> _days = [
    MapEntry(1, 'Mon'),
    MapEntry(2, 'Tue'),
    MapEntry(3, 'Wed'),
    MapEntry(4, 'Thu'),
    MapEntry(5, 'Fri'),
    MapEntry(6, 'Sat'),
  ];

  late TabController _tabController;
  bool _loading = true;
  String? _loadError;
  int _selectedDay = DateTime.now().weekday.clamp(1, 5);

  String _parentName = 'Parent';
  String _parentUserId = '';
  String _currentTermId = '';
  String _currentTermName = 'Current Term';

  List<Map<String, dynamic>> _children = [];
  String? _selectedStudentId;

  Map<String, String> _classNames = {};
  Map<String, String> _streamNames = {};
  Map<String, String> _subjectNames = {};
  Map<String, String> _examSetNames = {};

  List<Map<String, dynamic>> _attendance = [];
  List<Map<String, dynamic>> _feeStructures = [];
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _marks = [];
  List<Map<String, dynamic>> _periods = [];
  List<Map<String, dynamic>> _ttEntries = [];
  List<Map<String, dynamic>> _alerts = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 6, vsync: this);
    _tabController.addListener(_handleTabChange);
    _loadPortal();
  }

  void _handleTabChange() {
    if (_tabController.index == 5 && !_tabController.indexIsChanging) {
      _markAlertsRead();
    }
  }

  Future<void> _markAlertsRead() async {
    if (_parentUserId.isEmpty || _alerts.isEmpty) return;
    final db = await LocalDatabase.instance.database;
    final nowIso = DateTime.now().toIso8601String();
    final me = _parentUserId.toLowerCase();
    bool changed = false;

    await db.transaction((txn) async {
      for (final n in _alerts) {
        final readers = (n['read_by_users'] ?? '')
            .toString()
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet();
        if (readers.map((e) => e.toLowerCase()).contains(me)) continue;
        readers.add(_parentUserId);
        await txn.update(
          'school_notifications',
          {
            'read_by_users': readers.join(','),
            'is_synced': 0,
            'updated_at': nowIso,
          },
          where: 'id = ?',
          whereArgs: [n['id']],
        );
        changed = true;
      }
    });

    if (changed) {
      ApiSyncService.scheduleSyncSoon();
      widget.onDataChanged?.call();
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_handleTabChange);
    _tabController.dispose();
    super.dispose();
  }

  String _studentName(Map<String, dynamic> s) {
    final full = (s['full_name'] ?? '').toString().trim();
    if (full.isNotEmpty) return full;
    final combined = '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim();
    return combined.isNotEmpty ? combined : 'Student';
  }

  String _normalizeKey(String? raw) {
    return (raw ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  String _formatUgx(double value) {
    final rounded = value.round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < rounded.length; i++) {
      final fromRight = rounded.length - i;
      buf.write(rounded[i]);
      if (fromRight > 1 && fromRight % 3 == 1) buf.write(',');
    }
    return 'UGX $buf';
  }

  String _formatIsoDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '-';
    final s = raw.trim();
    return s.contains('T') ? s.split('T').first : s.split(' ').first;
  }

  String _formatPaymentMethod(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'mobile_money':
      case 'momo':
        return 'Mobile Money';
      case 'bank':
      case 'bank_slip':
      case 'bank_transfer':
        return 'Bank Deposit';
      case 'cheque':
        return 'Cheque';
      default:
        return 'Cash';
    }
  }

  Map<String, dynamic>? get _activeChild {
    if (_children.isEmpty) return null;
    for (final c in _children) {
      if (c['id'].toString() == _selectedStudentId) return c;
    }
    return _children.first;
  }

  List<Map<String, dynamic>> _getApplicableStructures(Map<String, dynamic> student) {
    final studentClassId = (student['current_class_id'] ?? '').toString().trim();
    if (studentClassId.isEmpty) return [];

    final studentClassNorm = _normalizeKey(_classNames[studentClassId] ?? studentClassId);
    final rawSec = (student['section'] ?? 'day').toString().trim().toLowerCase();
    final studentSection = rawSec.startsWith('board') ? 'boarding' : 'day';

    final classMatches = _feeStructures.where((f) {
      final fClassId = (f['class_id'] ?? '').toString().trim();
      final fClassNorm = _normalizeKey(_classNames[fClassId] ?? fClassId);
      final classOk = fClassId == studentClassId ||
          (studentClassNorm.isNotEmpty && fClassNorm == studentClassNorm);
      if (!classOk) return false;

      final fSecRaw = (f['section'] ?? '').toString().trim().toLowerCase();
      final fSecNorm = fSecRaw.startsWith('board')
          ? 'boarding'
          : (fSecRaw == 'all' || fSecRaw.isEmpty ? 'all' : 'day');
      return fSecNorm == studentSection || fSecNorm == 'all';
    }).toList();

    if (classMatches.isEmpty) return [];
    if (_currentTermId.isNotEmpty) {
      final termMatches = classMatches.where((f) {
        final fTerm = (f['term_id'] ?? '').toString().trim();
        return fTerm == _currentTermId || fTerm.isEmpty;
      }).toList();
      if (termMatches.isNotEmpty) return termMatches;
    }
    return classMatches;
  }

  double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0.0;
  }

  double get _grossFee {
    final child = _activeChild;
    if (child == null) return 0.0;
    return _getApplicableStructures(child)
        .fold<double>(0.0, (sum, row) => sum + _toDouble(row['amount']));
  }

  double get _bursaryDiscount {
    final child = _activeChild;
    if (child == null) return 0.0;
    final gross = _grossFee;
    final pct = _toDouble(child['bursary_percentage']).clamp(0.0, 100.0);
    final discount = gross * (pct / 100.0);
    return discount > gross ? gross : discount;
  }

  double get _mandatoryCharge {
    final child = _activeChild;
    if (child == null) return 0.0;
    final fixed = _toDouble(child['fee_deduction_amount']);
    return fixed > 0 ? fixed : 0.0;
  }

  double get _netBilled {
    final afterBursary = (_grossFee - _bursaryDiscount) > 0 ? (_grossFee - _bursaryDiscount) : 0.0;
    return afterBursary + _mandatoryCharge;
  }

  double get _totalPaidTerm => _payments
      .where((p) => _currentTermId.isEmpty || (p['term_id'] ?? '').toString().isEmpty || (p['term_id'] ?? '').toString() == _currentTermId)
      .fold<double>(0.0, (sum, row) => sum + _toDouble(row['amount_paid']));

  double get _balance => (_netBilled - _totalPaidTerm).clamp(0.0, double.infinity);

  Future<void> _loadPortal() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final db = await LocalDatabase.instance.database;

      final userId = (prefs.getString('user_id') ?? '').trim();
      final userName = (prefs.getString('user_name') ?? 'Parent / Guardian').trim();

      final terms = await db.query('terms', orderBy: 'is_current DESC, name ASC');
      String termId = '';
      String termName = 'Current Term';
      if (terms.isNotEmpty) {
        termId = terms.first['id'].toString();
        termName = (terms.first['name'] ?? 'Current Term').toString();
      }

      final classes = await db.query('classes');
      final streams = await db.query('streams');
      final subjects = await db.query('subjects');
      final examSets = await db.query('exam_sets');

      final guardianRows = await db.query(
        'student_guardians',
        where: 'user_id = ?',
        whereArgs: [userId],
      );
      final linkedIds = guardianRows
          .map((g) => (g['student_id'] ?? '').toString())
          .where((id) => id.isNotEmpty)
          .toSet()
          .toList();

      List<Map<String, dynamic>> children = [];
      if (linkedIds.isNotEmpty) {
        final placeholders = List.filled(linkedIds.length, '?').join(',');
        children = await db.rawQuery(
          'SELECT * FROM students WHERE id IN ($placeholders) ORDER BY first_name ASC, last_name ASC',
          linkedIds,
        );
      }

      String? selectedId = _selectedStudentId;
      if (children.isNotEmpty &&
          (selectedId == null || !children.any((c) => c['id'].toString() == selectedId))) {
        selectedId = children.first['id'].toString();
      }

      final periods = await db.query('timetable_periods', orderBy: 'sort_order ASC, start_time ASC');
      final ownTag = 'parent:${userId.toLowerCase()}';
      final rawNotifs = await db.query(
        'school_notifications',
        orderBy: 'updated_at DESC, created_at DESC',
        limit: 100,
      );
      final alerts = rawNotifs.where((n) {
        final t = (n['target_role'] ?? '').toString().toLowerCase().trim();
        return t == ownTag || t == 'parents' || t == 'parent';
      }).toList();

      if (!mounted) return;
      setState(() {
        _parentName = userName;
        _parentUserId = userId;
        _currentTermId = termId;
        _currentTermName = termName;
        _classNames = {for (final c in classes) c['id'].toString(): (c['name'] ?? '').toString()};
        _streamNames = {for (final s in streams) s['id'].toString(): (s['name'] ?? '').toString()};
        _subjectNames = {for (final s in subjects) s['id'].toString(): (s['name'] ?? '').toString()};
        _examSetNames = {for (final e in examSets) e['id'].toString(): (e['name'] ?? '').toString()};
        _children = children;
        _selectedStudentId = selectedId;
        _periods = periods;
        _alerts = alerts;
      });

      await _loadChildDetails();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load parent portal: $e';
        _loading = false;
      });
    }
  }

  Future<void> _loadChildDetails() async {
    final child = _activeChild;
    if (child == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    try {
      final db = await LocalDatabase.instance.database;
      final sid = child['id'].toString();
      final classId = (child['current_class_id'] ?? '').toString();

      final attendance = await db.query(
        'student_attendance',
        where: 'student_id = ?',
        whereArgs: [sid],
        orderBy: 'attendance_date DESC',
        limit: 90,
      );
      final payments = await db.query(
        'fee_payments',
        where: 'student_id = ?',
        whereArgs: [sid],
        orderBy: 'paid_at DESC',
      );
      final feeStructures = await db.query('fee_structures');
      final marks = await db.query(
        'marks',
        where: 'student_id = ?',
        whereArgs: [sid],
        orderBy: 'updated_at DESC',
      );
      final ttEntries = classId.isEmpty
          ? <Map<String, dynamic>>[]
          : await db.query(
              'timetable_entries',
              where: _currentTermId.isEmpty ? 'class_id = ?' : 'class_id = ? AND term_id = ?',
              whereArgs: _currentTermId.isEmpty ? [classId] : [classId, _currentTermId],
            );

      if (!mounted) return;
      setState(() {
        _attendance = attendance;
        _feeStructures = feeStructures;
        _payments = payments;
        _marks = marks;
        _ttEntries = ttEntries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load child records: $e';
        _loading = false;
      });
    }
  }

  Future<Uint8List> _buildReceiptPdf(
    Map<String, dynamic> payment,
    Map<String, dynamic> student,
  ) async {
    final branding = await SchoolBranding.load();
    final pdf = pw.Document();
    final className = _classNames[(student['current_class_id'] ?? '').toString()] ?? '-';
    final streamName = _streamNames[(student['current_stream_id'] ?? '').toString()] ?? '';
    final section = (student['section'] ?? 'DAY').toString().toUpperCase();
    final amountPaidNow = _toDouble(payment['amount_paid']);
    final netBilled = _netBilled;
    final totalPaid = _totalPaidTerm;
    final balance = _balance;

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
                subtitle: '$_currentTermName  •  Receipt No: ${payment['receipt_number'] ?? '-'}',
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
                          'Received From: ${_studentName(student)}',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text('LIN / Reg No: ${student['registration_no'] ?? '-'}',
                            style: const pw.TextStyle(fontSize: 10)),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          'Class & Section: $className${streamName.isNotEmpty ? ' $streamName' : ''} ($section)',
                          style: const pw.TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'Receipt No: ${payment['receipt_number'] ?? '-'}',
                          style: pw.TextStyle(
                            fontWeight: pw.FontWeight.bold,
                            fontSize: 11,
                            color: PdfColor.fromHex('#0B2942'),
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text('Date Paid: ${_formatIsoDate(payment['paid_at']?.toString())}',
                            style: const pw.TextStyle(fontSize: 10)),
                        pw.SizedBox(height: 4),
                        pw.Text('Mode: ${_formatPaymentMethod((payment['payment_method'] ?? 'cash').toString())}',
                            style: const pw.TextStyle(fontSize: 10)),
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
                    'School Fees Payment ($_currentTermName)',
                    (payment['transaction_reference'] ?? 'N/A').toString().trim().isEmpty
                        ? 'N/A'
                        : (payment['transaction_reference'] ?? 'N/A').toString(),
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
                    pw.Text('Net Term Billed: ${_formatUgx(netBilled)}',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10)),
                    pw.Text('Total Paid to Date: ${_formatUgx(totalPaid)}',
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 10,
                          color: PdfColor.fromHex('#047857'),
                        )),
                    pw.Text('Balance Due: ${_formatUgx(balance)}',
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 10.5,
                          color: balance > 0 ? PdfColor.fromHex('#B91C1C') : PdfColor.fromHex('#047857'),
                        )),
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

  Future<void> _showReceiptDialog(Map<String, dynamic> payment) async {
    final child = _activeChild;
    if (child == null) return;

    final branding = await SchoolBranding.load();
    if (!mounted) return;

    final className = _classNames[(child['current_class_id'] ?? '').toString()] ?? '-';
    final streamName = _streamNames[(child['current_stream_id'] ?? '').toString()] ?? '';
    final section = (child['section'] ?? 'DAY').toString().toUpperCase();
    final receiptNo = (payment['receipt_number'] ?? '-').toString();
    final refNo = (payment['transaction_reference'] ?? '').toString().trim();
    final amountNow = _toDouble(payment['amount_paid']);

    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _navy,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        branding.schoolName.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      if (branding.motto.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            branding.motto,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11, fontStyle: FontStyle.italic),
                          ),
                        ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(
                          color: _teal,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'OFFICIAL FEES PAYMENT RECEIPT',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 10.5, letterSpacing: 0.4),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _detailRow('Receipt No.', receiptNo, bold: true),
                _detailRow('Date Paid', _formatIsoDate(payment['paid_at']?.toString())),
                _detailRow('Payment Mode', _formatPaymentMethod((payment['payment_method'] ?? 'cash').toString())),
                _detailRow('Reference / Slip No.', refNo.isEmpty ? 'N/A' : refNo),
                const Divider(height: 20),
                _detailRow('Student Name', _studentName(child), bold: true),
                _detailRow('LIN / Reg No.', (child['registration_no'] ?? '-').toString()),
                _detailRow('Class & Section', '$className${streamName.isNotEmpty ? ' $streamName' : ''} ($section)'),
                _detailRow('Term', _currentTermName),
                const Divider(height: 20),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _successBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _success.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Amount Paid', style: TextStyle(fontWeight: FontWeight.w700, color: _navy)),
                      Text(_formatUgx(amountNow), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: _success)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _border),
                  ),
                  child: Column(
                    children: [
                      _feeRow('Net Term Billed', _formatUgx(_netBilled), _navy),
                      const SizedBox(height: 5),
                      _feeRow('Total Paid to Date', _formatUgx(_totalPaidTerm), _success),
                      const Divider(height: 14),
                      _feeRow('Balance Due', _formatUgx(_balance), _balance > 0 ? _danger : _teal, bold: true),
                    ],
                  ),
                ),
                if ((payment['received_by'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _detailRow('Received By', (payment['received_by']).toString()),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Close'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _teal,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () async {
                          final bytes = await _buildReceiptPdf(payment, child);
                          await Printing.layoutPdf(
                            name: 'Receipt_$receiptNo.pdf',
                            onLayout: (_) async => bytes,
                          );
                        },
                        icon: const Icon(Icons.print_rounded, size: 18),
                        label: const Text('Print / Share PDF'),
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

  Widget _detailRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, color: _muted)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.8,
                color: _navy,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = MediaQuery.sizeOf(context).width < 680;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, size: 46, color: _danger),
              const SizedBox(height: 10),
              Text(_loadError!, textAlign: TextAlign.center, style: const TextStyle(color: _navy, fontSize: 13)),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _loadPortal,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_children.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.family_restroom_rounded, size: 58, color: _muted),
              const SizedBox(height: 12),
              Text('Welcome, $_parentName', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _navy)),
              const SizedBox(height: 8),
              const Text(
                'No learner has been linked to your account yet. Please ask the school administrator to link your child in Settings → Users.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: _muted, height: 1.45),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadPortal,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Refresh'),
              ),
            ],
          ),
        ),
      );
    }

    final child = _activeChild!;
    final childName = _studentName(child);
    final classLabel = _classNames[(child['current_class_id'] ?? '').toString()] ?? '-';
    final streamLabel = _streamNames[(child['current_stream_id'] ?? '').toString()] ?? '';

    return Padding(
      padding: EdgeInsets.all(isPhone ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [_navy, Color(0xFF144266)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
                      backgroundColor: Colors.white.withValues(alpha: 0.16),
                      child: const Icon(Icons.child_care_rounded, color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            childName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w800),
                          ),
                          Text(
                            '$classLabel${streamLabel.isNotEmpty ? ' · $streamLabel' : ''} · $_currentTermName',
                            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _loadPortal,
                      icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                    ),
                  ],
                ),
                if (_children.length > 1) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _children.map((c) {
                      final cid = c['id'].toString();
                      final selected = cid == _selectedStudentId;
                      return ChoiceChip(
                        label: Text(_studentName(c)),
                        selected: selected,
                        selectedColor: _teal,
                        labelStyle: TextStyle(
                          color: selected ? Colors.white : _navy,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                        onSelected: (_) async {
                          setState(() {
                            _selectedStudentId = cid;
                            _loading = true;
                          });
                          await _loadChildDetails();
                        },
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: isPhone,
              tabAlignment: isPhone ? TabAlignment.start : TabAlignment.fill,
              labelColor: _navy,
              unselectedLabelColor: _muted,
              indicatorColor: _teal,
              indicatorWeight: 3,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              tabs: [
                const Tab(icon: Icon(Icons.dashboard_rounded, size: 17), text: 'Overview'),
                const Tab(icon: Icon(Icons.fact_check_rounded, size: 17), text: 'Attendance'),
                const Tab(icon: Icon(Icons.payments_rounded, size: 17), text: 'Fees'),
                const Tab(icon: Icon(Icons.grade_rounded, size: 17), text: 'Results'),
                const Tab(icon: Icon(Icons.schedule_rounded, size: 17), text: 'Timetable'),
                Tab(icon: const Icon(Icons.notifications_active_rounded, size: 17), text: 'Alerts (${_alerts.length})'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildOverviewTab(),
                _buildAttendanceTab(),
                _buildFeesTab(),
                _buildResultsTab(),
                _buildTimetableTab(),
                _buildAlertsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab() {
    final present = _attendance.where((a) => (a['status'] ?? '').toString().toLowerCase() == 'present').length;
    final absent = _attendance.where((a) => (a['status'] ?? '').toString().toLowerCase() == 'absent').length;
    final late = _attendance.where((a) => (a['status'] ?? '').toString().toLowerCase() == 'late').length;
    final totalDays = _attendance.length;
    final rate = totalDays == 0 ? 100 : ((present / totalDays) * 100).round();

    return ListView(
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _statCard('Attendance Rate', '$rate%', '$present present · $absent absent · $late late', _success),
            _statCard('Fee Balance', _formatUgx(_balance), 'Paid: ${_formatUgx(_totalPaidTerm)}', _balance > 0 ? _danger : _teal),
            _statCard('Recorded Marks', '${_marks.length}', _currentTermName, _navy),
            _statCard('Child Alerts', '${_alerts.length}', 'Stored updates & notices', _teal),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Latest Child Alerts & Notices',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _navy),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => _tabController.animateTo(5),
                    child: const Text('View All'),
                  ),
                ],
              ),
              const Divider(height: 12),
              if (_alerts.isEmpty)
                const Text('No alerts for your child yet.', style: TextStyle(fontSize: 12.5, color: _muted))
              else
                ..._alerts.take(5).map(_buildAlertTile),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAlertTile(Map<String, dynamic> n) {
    final category = (n['category'] ?? 'general').toString().toLowerCase();
    final target = (n['target_role'] ?? '').toString().toLowerCase();
    final isPrivate = target == 'parent:${_parentUserId.toLowerCase()}';
    final dateText = _formatIsoDate((n['created_at'] ?? n['updated_at'])?.toString());

    IconData icon = Icons.campaign_rounded;
    Color fg = _navy;
    Color bg = _surface;
    String badge = isPrivate ? 'YOUR CHILD' : 'NOTICE';

    if (category == 'attendance') {
      icon = Icons.fact_check_rounded;
      final msg = (n['message'] ?? '').toString().toUpperCase();
      if (msg.contains('ABSENT')) {
        fg = _danger;
        bg = _dangerBg;
      } else if (msg.contains('LATE')) {
        fg = _amber;
        bg = _amberBg;
      } else {
        fg = _success;
        bg = _successBg;
      }
      badge = 'ATTENDANCE';
    } else if (category == 'payment') {
      icon = Icons.receipt_long_rounded;
      fg = _teal;
      bg = _tealBg;
      badge = 'FEE PAYMENT';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fg.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: fg, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: fg.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(badge, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: fg)),
                    ),
                    Text(dateText, style: const TextStyle(fontSize: 10.5, color: _muted)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  (n['title'] ?? 'Notification').toString(),
                  style: const TextStyle(fontWeight: FontWeight.w800, color: _navy, fontSize: 13),
                ),
                const SizedBox(height: 2),
                Text(
                  (n['message'] ?? '').toString(),
                  style: const TextStyle(fontSize: 12, color: _muted, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlertsTab() {
    if (_alerts.isEmpty) {
      return _empty(
        'No child alerts yet',
        'Attendance updates (Present / Absent / Late), fee payment receipts, and parent notices will be stored here.',
      );
    }
    return ListView.builder(
      itemCount: _alerts.length,
      itemBuilder: (_, i) => _buildAlertTile(_alerts[i]),
    );
  }

  Widget _buildAttendanceTab() {
    if (_attendance.isEmpty) {
      return _empty('No attendance records yet', 'Daily Present, Late, and Absent alerts will also be stored in your Alerts tab.');
    }
    return ListView.separated(
      itemCount: _attendance.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final a = _attendance[i];
        final st = (a['status'] ?? 'present').toString().toLowerCase();
        final Color fg = st == 'absent' ? _danger : (st == 'late' ? _amber : _success);
        final Color bg = st == 'absent' ? _dangerBg : (st == 'late' ? _amberBg : _successBg);
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((a['attendance_date'] ?? '-').toString(),
                        style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
                    if ((a['remarks'] ?? '').toString().trim().isNotEmpty)
                      Text((a['remarks']).toString(), style: const TextStyle(fontSize: 11.5, color: _muted)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
                child: Text(st.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFeesTab() {
    return ListView(
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _border),
          ),
          child: Column(
            children: [
              _feeRow('Term Fee Structure', _formatUgx(_grossFee), _navy),
              if (_bursaryDiscount > 0) ...[
                const SizedBox(height: 5),
                _feeRow('Bursary Discount', '- ${_formatUgx(_bursaryDiscount)}', _teal),
              ],
              if (_mandatoryCharge > 0) ...[
                const SizedBox(height: 5),
                _feeRow('Other Charges', _formatUgx(_mandatoryCharge), _navy),
              ],
              const SizedBox(height: 5),
              _feeRow('Total Paid ($_currentTermName)', _formatUgx(_totalPaidTerm), _success),
              const Divider(height: 16),
              _feeRow('Outstanding Balance', _formatUgx(_balance), _balance > 0 ? _danger : _teal, bold: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Payment Receipts (tap to view / print)',
              style: TextStyle(fontWeight: FontWeight.w800, color: _navy, fontSize: 13.5)),
        ),
        if (_payments.isEmpty)
          _empty('No payments recorded yet', 'You will receive an alert and printable receipt here whenever a payment is recorded.')
        else
          ..._payments.map((p) {
            final amt = _toDouble(p['amount_paid']);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showReceiptDialog(p),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _border),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.receipt_long_rounded, color: _teal),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Receipt #${p['receipt_number'] ?? '-'}',
                                  style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
                              Text(
                                '${_formatPaymentMethod((p['payment_method'] ?? 'cash').toString())} · ${_formatIsoDate(p['paid_at']?.toString())}',
                                style: const TextStyle(fontSize: 11.5, color: _muted),
                              ),
                            ],
                          ),
                        ),
                        Text(_formatUgx(amt), style: const TextStyle(fontWeight: FontWeight.w800, color: _success)),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, color: _muted),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildResultsTab() {
    if (_marks.isEmpty) {
      return _empty('No marks recorded yet', 'Subject marks and grades will appear here once teachers enter them.');
    }
    return ListView.separated(
      itemCount: _marks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final m = _marks[i];
        final subject = _subjectNames[(m['subject_id'] ?? '').toString()] ?? 'Subject';
        final exam = _examSetNames[(m['exam_set_id'] ?? '').toString()] ?? 'Assessment';
        final score = m['score'] ?? '-';
        final grade = (m['grade'] ?? '').toString();
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(subject, style: const TextStyle(fontWeight: FontWeight.w800, color: _navy)),
                    Text(exam, style: const TextStyle(fontSize: 11.5, color: _muted)),
                  ],
                ),
              ),
              Text(
                '$score${grade.isNotEmpty ? ' ($grade)' : ''}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _teal),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTimetableTab() {
    if (_periods.isEmpty) {
      return _empty('Timetable not published yet', 'The school timetable will show here once created.');
    }
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _days.map((d) {
              final selected = d.key == _selectedDay;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(d.value),
                  selected: selected,
                  selectedColor: _teal,
                  labelStyle: TextStyle(color: selected ? Colors.white : _navy, fontWeight: FontWeight.w700),
                  onSelected: (_) => setState(() => _selectedDay = d.key),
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
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _amberBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _amber.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    '${((p['break_label'] ?? '').toString().isNotEmpty ? p['break_label'] : p['label'])} · ${p['start_time']}–${p['end_time']}',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: _amber, fontSize: 12),
                  ),
                );
              }
              final match = _ttEntries.where((e) =>
                  (e['day_of_week'] ?? 0) == _selectedDay &&
                  e['period_id'].toString() == p['id'].toString());
              final entry = match.isNotEmpty ? match.first : null;
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _border),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 78,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text((p['label'] ?? '').toString(),
                              style: const TextStyle(fontWeight: FontWeight.w800, color: _navy)),
                          Text('${p['start_time']}–${p['end_time']}',
                              style: const TextStyle(fontSize: 10.5, color: _muted)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: entry == null
                          ? const Text('Free / No lesson', style: TextStyle(color: _muted, fontSize: 12.5))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _subjectNames[(entry['subject_id'] ?? '').toString()] ?? 'Subject',
                                  style: const TextStyle(fontWeight: FontWeight.w800, color: _navy),
                                ),
                                if ((entry['room'] ?? '').toString().trim().isNotEmpty)
                                  Text('Room: ${entry['room']}',
                                      style: const TextStyle(fontSize: 11, color: _teal, fontWeight: FontWeight.w700)),
                              ],
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _statCard(String label, String value, String sub, Color color) {
    return Container(
      width: 210,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11.5, color: _muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: color)),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(fontSize: 11, color: _muted)),
        ],
      ),
    );
  }

  Widget _feeRow(String label, String value, Color color, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: _muted, fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        Text(value, style: TextStyle(fontSize: bold ? 15 : 13.5, color: color, fontWeight: FontWeight.w800)),
      ],
    );
  }

  Widget _empty(String title, String subtitle) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.inbox_outlined, size: 42, color: _muted),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: _navy)),
            const SizedBox(height: 4),
            Text(subtitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: _muted)),
          ],
        ),
      ),
    );
  }
}