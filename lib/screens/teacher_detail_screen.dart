import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/school_branding.dart';

class TeacherDetailScreen extends StatefulWidget {
  final Map<String, dynamic> teacher;
  final String initialMonth;
  final VoidCallback? onDataChanged;

  const TeacherDetailScreen({
    super.key,
    required this.teacher,
    required this.initialMonth,
    this.onDataChanged,
  });

  @override
  State<TeacherDetailScreen> createState() => _TeacherDetailScreenState();
}

class _TeacherDetailScreenState extends State<TeacherDetailScreen> {
  static const Color _navy = Color(0xFF0B2942);
  static const Color _teal = Color(0xFF00A896);
  static const Color _tealBg = Color(0xFFE6F7F5);
  static const Color _purple = Color(0xFF7C3AED);
  static const Color _purpleBg = Color(0xFFF3E8FF);
  static const Color _success = Color(0xFF047857);
  static const Color _danger = Color(0xFFB91C1C);
  static const Color _dangerBg = Color(0xFFFEF2F2);
  static const Color _surface = Color(0xFFF8FAFC);
  static const Color _border = Color(0xFFE2E8F0);
  static const Color _muted = Color(0xFF64748B);
  static const Color _pageBg = Color(0xFFF4F7FB);

  final _uuid = const Uuid();
  final ScrollController _histHorizCtrl = ScrollController();

  late Map<String, dynamic> _teacher;
  late String _selectedMonth;

  List<Map<String, dynamic>> _payments = List.empty();
  List<Map<String, dynamic>> _allocations = List.empty();
  String _schoolId = 'default_school';
  String _currentTermId = '';
  String _userRole = 'school_admin';
  bool _isDemoMode = false;
  bool _isLoading = false;

  bool get _canManagePayroll =>
      {'school_admin', 'admin', 'bursar'}.contains(_userRole) || _isDemoMode;

  @override
  void initState() {
    super.initState();
    _teacher = Map<String, dynamic>.from(widget.teacher);
    _selectedMonth = widget.initialMonth;
    _loadTeacherDetails();
  }

  @override
  void dispose() {
    _histHorizCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadTeacherDetails() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final db = await LocalDatabase.instance.database;
      final staffId = _teacher['id'].toString();

      final freshProfile = await db.query(
        'staff_profiles',
        where: 'id = ?',
        whereArgs: [staffId],
      );
      final payments = await db.query(
        'staff_payroll',
        where: 'staff_id = ?',
        whereArgs: [staffId],
        orderBy: 'paid_at DESC',
      );
      final terms = await db.query('terms', where: 'is_current = 1');

      // Load allocated subjects & classes if linked to a system user
      List<Map<String, dynamic>> allocRows = List.empty();
      final userId = _teacher['user_id']?.toString() ?? '';
      if (userId.isNotEmpty) {
        allocRows = await db.rawQuery('''
          SELECT c.name AS class_name, s.name AS subject_name
          FROM teacher_subject_allocations a
          LEFT JOIN classes c ON c.id = a.class_id
          LEFT JOIN subjects s ON s.id = a.subject_id
          WHERE a.teacher_id = ?
          ORDER BY c.sort_order ASC, s.name ASC
        ''', [userId]);
      }

      if (!mounted) return;
      setState(() {
        _schoolId = prefs.getString('school_id') ?? 'default_school';
        _userRole =
            (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
        _isDemoMode = prefs.getBool('is_pitch_demo_mode') ?? false;
        _currentTermId = terms.isNotEmpty ? terms.first['id'].toString() : '';
        if (freshProfile.isNotEmpty) {
          _teacher = Map<String, dynamic>.from(freshProfile.first);
        }
        _payments = payments;
        _allocations = allocRows;
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _formatUgx(double amount) {
    final str = amount.round().toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    return 'UGX ${str.replaceAllMapped(reg, (m) => '${m[1]},')}';
  }

  String _initials(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'T';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  String _paymentModeLabel(String? raw) {
    switch ((raw ?? 'bank_transfer').toLowerCase()) {
      case 'mtn_momo':
        return 'MTN MoMo';
      case 'airtel_money':
        return 'Airtel Money';
      case 'cash':
        return 'Cash Voucher';
      default:
        return 'Bank Transfer';
    }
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

  Widget _dialogShell({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required Widget body,
    required List<Widget> actions,
    Color headerColor = _navy,
    double maxWidth = 480,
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
              color: headerColor,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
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
                            color: Colors.white.withValues(alpha: 0.8),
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

  Future<void> _showPayDialog({
    required String paymentType,
    Map<String, dynamic>? existingPayment,
  }) async {
    if (!_canManagePayroll) return;
    final isAllowance = paymentType == 'allowance';
    final formKey = GlobalKey<FormState>();

    final baseExpected = (_teacher['base_salary'] as num?)?.toDouble() ?? 0.0;
    final allowExpected = (_teacher['allowances'] as num?)?.toDouble() ?? 0.0;
    final deductions =
        ((_teacher['nssf_deduction'] as num?)?.toDouble() ?? 0.0) +
            ((_teacher['paye_deduction'] as num?)?.toDouble() ?? 0.0);
    final netSalaryExpected =
        (baseExpected - deductions) > 0 ? (baseExpected - deductions) : 0.0;

    final monthPays =
        _payments.where((p) => p['payroll_month'] == _selectedMonth).toList();
    final salaryPaidSoFar = monthPays
        .where((p) => (p['payment_type'] ?? 'salary') == 'salary')
        .fold<double>(
          0,
          (s, p) => s + ((p['net_paid'] as num?)?.toDouble() ?? 0.0),
        );
    final allowancePaidSoFar = monthPays
        .where((p) => (p['payment_type'] ?? 'salary') == 'allowance')
        .fold<double>(
          0,
          (s, p) => s + ((p['net_paid'] as num?)?.toDouble() ?? 0.0),
        );

    final remainingForType = isAllowance
        ? ((allowExpected - allowancePaidSoFar) > 0
            ? (allowExpected - allowancePaidSoFar)
            : 0.0)
        : ((netSalaryExpected - salaryPaidSoFar) > 0
            ? (netSalaryExpected - salaryPaidSoFar)
            : 0.0);

    final defaultAmount = existingPayment != null
        ? ((existingPayment['net_paid'] as num?)?.toDouble() ?? 0.0)
        : remainingForType;

    final amountCtrl =
        TextEditingController(text: defaultAmount.toStringAsFixed(0));
    final refCtrl = TextEditingController(
      text: existingPayment?['transaction_reference']?.toString() ?? '',
    );
    final notesCtrl = TextEditingController(
      text: existingPayment?['notes']?.toString() ??
          (isAllowance
              ? 'Monthly Allowance Disbursement'
              : 'Monthly Basic Salary Payment'),
    );

    const allowedMethods = {
      'bank_transfer',
      'mtn_momo',
      'airtel_money',
      'cash',
    };
    final rawMethod = (existingPayment?['payment_method'] ??
            _teacher['payment_method'] ??
            'bank_transfer')
        .toString();
    String method =
        allowedMethods.contains(rawMethod) ? rawMethod : 'bank_transfer';

    final voucherId = existingPayment?['id']?.toString() ?? _uuid.v4();
    final shortTag =
        voucherId.replaceAll('-', '').substring(0, 5).toUpperCase();
    final prefix = isAllowance ? 'ALW' : 'SAL';
    final voucherNo = existingPayment?['voucher_number']?.toString() ??
        '$prefix-${DateTime.now().year}-${(_payments.length + 1).toString().padLeft(4, '0')}-$shortTag';
    bool saving = false;

    try {
      await showDialog(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (context, setDialogState) => _dialogShell(
            context: ctx,
            title: existingPayment == null
                ? (isAllowance ? 'Pay Allowance Separately' : 'Pay Basic Salary')
                : 'Edit ${isAllowance ? 'Allowance' : 'Salary'} Voucher',
            subtitle: '${_teacher['full_name']} • $_selectedMonth',
            icon: Icons.payments_rounded,
            headerColor: isAllowance ? _purple : _navy,
            body: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: isAllowance ? _purpleBg : _tealBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: (isAllowance ? _purple : _teal)
                            .withValues(alpha: 0.3),
                      ),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(
                          'Voucher: $voucherNo',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: _navy,
                          ),
                        ),
                        Text(
                          isAllowance
                              ? 'Remaining: ${_formatUgx(remainingForType)}'
                              : 'Remaining: ${_formatUgx(remainingForType)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isAllowance ? _purple : _teal,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: _inputDeco(
                      isAllowance
                          ? 'Allowance Amount Paid (UGX) *'
                          : 'Salary Amount Paid (UGX) *',
                      icon: Icons.payments_outlined,
                    ),
                    validator: (v) {
                      final val = double.tryParse(v ?? '');
                      if (val == null || val <= 0) {
                        return 'Enter a valid UGX amount';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey('pay_method_$method'),
                    initialValue: method,
                    isExpanded: true,
                    decoration: _inputDeco(
                      'Payment Mode *',
                      icon: Icons.account_balance_wallet_outlined,
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'bank_transfer',
                        child: Text('Bank Transfer'),
                      ),
                      DropdownMenuItem(
                        value: 'mtn_momo',
                        child: Text('MTN Mobile Money'),
                      ),
                      DropdownMenuItem(
                        value: 'airtel_money',
                        child: Text('Airtel Money'),
                      ),
                      DropdownMenuItem(
                        value: 'cash',
                        child: Text('Cash Voucher'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => method = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: refCtrl,
                    decoration: _inputDeco(
                      'Bank / MoMo Transaction Reference',
                      hint: (_teacher['account_details'] ?? '').toString(),
                      icon: Icons.tag_rounded,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: notesCtrl,
                    decoration: _inputDeco(
                      'Particulars / Notes',
                      icon: Icons.notes_rounded,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: isAllowance ? _purple : _teal,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
                icon: saving
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.receipt_long_rounded, size: 17),
                label: Text(
                  isAllowance ? 'Save & Print Allowance' : 'Save & Print Payslip',
                ),
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() => saving = true);
                        try {
                          final prefs = await SharedPreferences.getInstance();
                          final db = await LocalDatabase.instance.database;

                          final record = <String, dynamic>{
                            'id': voucherId,
                            'school_id': _schoolId,
                            'staff_id': _teacher['id'],
                            'term_id': _currentTermId,
                            'payroll_month': _selectedMonth,
                            'payment_type': paymentType,
                            'voucher_number': voucherNo,
                            'base_salary': isAllowance ? 0.0 : baseExpected,
                            'allowances': isAllowance ? allowExpected : 0.0,
                            'deductions': isAllowance ? 0.0 : deductions,
                            'net_paid': double.parse(amountCtrl.text.trim()),
                            'payment_method': method,
                            'transaction_reference': refCtrl.text.trim(),
                            'notes': notesCtrl.text.trim(),
                            'paid_by': existingPayment?['paid_by'] ??
                                prefs.getString('user_name') ??
                                prefs.getString('user_id'),
                            'paid_at': existingPayment?['paid_at'] ??
                                DateTime.now().toIso8601String(),
                            'is_synced': 0,
                            'updated_at': DateTime.now().toIso8601String(),
                          };

                          await db.insert(
                            'staff_payroll',
                            record,
                            conflictAlgorithm: ConflictAlgorithm.replace,
                          );

                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _loadTeacherDetails();
                          widget.onDataChanged?.call();

                          if (!mounted) return;
                          _openVoucherPreview(record);
                        } finally {
                          if (ctx.mounted) setDialogState(() => saving = false);
                        }
                      },
              ),
            ],
          ),
        ),
      );
    } finally {
      amountCtrl.dispose();
      refCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  Future<void> _deleteVoucher(Map<String, dynamic> payment) async {
    if (!_canManagePayroll) return;
    final voucherNo = (payment['voucher_number'] ?? 'voucher').toString();
    final amt = _formatUgx((payment['net_paid'] as num?)?.toDouble() ?? 0.0);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _dialogShell(
        context: ctx,
        title: 'Delete Payroll Voucher?',
        subtitle: 'Balances will recalculate automatically',
        icon: Icons.delete_outline_rounded,
        headerColor: _danger,
        maxWidth: 440,
        body: Text(
          'Permanently delete voucher "$voucherNo" ($amt) for ${_teacher['full_name']}? Deletion will be queued for cloud sync.',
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
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Voucher'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final id = payment['id'].toString();
    final db = await LocalDatabase.instance.database;
    await db.delete('staff_payroll', where: 'id = ?', whereArgs: [id]);
    await LocalDatabase.instance.queueDeletion('staff_payroll', id);
    await _loadTeacherDetails();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Deleted voucher $voucherNo and queued sync removal.'),
        backgroundColor: _navy,
      ),
    );
  }

  Future<Uint8List> _buildPaymentPdf(Map<String, dynamic> record) async {
    final branding = await SchoolBranding.load();
    final pdf = pw.Document();
    final isAllowance = (record['payment_type'] ?? 'salary') == 'allowance';
    final amt = (record['net_paid'] as num?)?.toDouble() ?? 0.0;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            branding.buildPdfHeader(
              documentTitle: isAllowance
                  ? 'OFFICIAL STAFF ALLOWANCE PAYMENT VOUCHER'
                  : 'OFFICIAL STAFF BASIC SALARY PAYSLIP',
              subtitle:
                  'Pay Period: ${record['payroll_month']}  •  Voucher: ${record['voucher_number']}',
            ),
            pw.SizedBox(height: 14),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Staff Name: ${_teacher['full_name']}',
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                      pw.Text(
                        'Staff ID: ${_teacher['staff_no']}',
                        style: const pw.TextStyle(fontSize: 10),
                      ),
                      pw.Text(
                        'Role: ${_teacher['role_title']}',
                        style: const pw.TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'Voucher No: ${record['voucher_number']}',
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 10.5,
                        ),
                      ),
                      pw.Text(
                        'Payment Mode: ${(record['payment_method'] ?? '').toString().toUpperCase()}',
                        style: const pw.TextStyle(fontSize: 9.5),
                      ),
                      pw.Text(
                        'Reference: ${record['transaction_reference'] ?? _teacher['account_details'] ?? '-'}',
                        style: const pw.TextStyle(fontSize: 9.5),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 10,
              ),
              headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromHex(isAllowance ? '#7C3AED' : '#0B2942'),
              ),
              cellStyle: const pw.TextStyle(fontSize: 10),
              headers: ['Payment Category', 'Particulars', 'Amount Disbursed'],
              data: [
                [
                  isAllowance
                      ? 'Staff Allowance (Separate)'
                      : 'Basic Monthly Salary',
                  (record['notes'] ?? '-').toString(),
                  _formatUgx(amt),
                ],
              ],
            ),
            pw.SizedBox(height: 36),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('___________________________'),
                    pw.Text(
                      'Recipient Signature',
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('___________________________'),
                    pw.Text(
                      'Bursar / Headteacher Approval & Stamp',
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                  ],
                ),
              ],
            ),
            pw.Spacer(),
            branding.buildPdfFooter(),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  void _openVoucherPreview(Map<String, dynamic> record) {
    final isPhone = MediaQuery.sizeOf(context).width < 650;
    final safeVoucher = (record['voucher_number'] ?? 'voucher')
        .toString()
        .replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');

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
                          'Voucher — ${_teacher['full_name']} (${record['voucher_number']})',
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
                build: (_) => _buildPaymentPdf(record),
                pdfFileName: '$safeVoucher.pdf',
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
            width: 820,
            height: 680,
            child: content,
          ),
        );
      },
    );
  }

  Widget _buildPhoneHeroCard(List<String> monthOptions) {
    final fullName = (_teacher['full_name'] ?? '-').toString();
    final contract = (_teacher['contract_type'] ?? 'full_time')
        .toString()
        .replaceAll('_', ' ')
        .toUpperCase();
    final selectedVal = monthOptions.contains(_selectedMonth)
        ? _selectedMonth
        : monthOptions.first;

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
                width: 48,
                height: 48,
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
                    fontSize: 17,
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
                      fullName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_teacher['staff_no'] ?? '-'}  •  ${_teacher['role_title'] ?? '-'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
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
                text: contract,
                color: Colors.white,
                bg: Colors.white.withValues(alpha: 0.14),
              ),
              _tag(
                text: _paymentModeLabel(_teacher['payment_method']?.toString()),
                color: const Color(0xFF99F6E4),
                bg: _teal.withValues(alpha: 0.28),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Phone: ${_teacher['phone'] ?? '-'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Account: ${_teacher['account_details'] ?? '-'}',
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
          const SizedBox(height: 10),
          // Statement Month Dropdown inside hero
          DropdownButtonFormField<String>(
            key: ValueKey('td_month_phone_$selectedVal'),
            initialValue: selectedVal,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Statement Month',
              labelStyle: const TextStyle(
                  color: _muted, fontSize: 12, fontWeight: FontWeight.w600),
              prefixIcon:
                  const Icon(Icons.calendar_month_rounded, size: 18, color: _navy),
              filled: true,
              fillColor: Colors.white,
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
            items: monthOptions
                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _selectedMonth = v);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneVoucherCard(Map<String, dynamic> p) {
    final isAllow = (p['payment_type'] ?? 'salary') == 'allowance';
    final voucherNo = (p['voucher_number'] ?? '-').toString();
    final month = (p['payroll_month'] ?? '-').toString();
    final amt = (p['net_paid'] as num?)?.toDouble() ?? 0.0;
    final ref = (p['transaction_reference'] ?? '').toString().trim();
    final modeLabel = _paymentModeLabel(p['payment_method']?.toString());

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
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
                      voucherNo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                    Text(
                      'Month: $month',
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                ),
              ),
              _tag(
                text: isAllow ? 'ALLOWANCE' : 'BASIC SALARY',
                color: isAllow ? _purple : _teal,
                bg: isAllow ? _purpleBg : _tealBg,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                _formatUgx(amt),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: _navy,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  ref.isNotEmpty ? '$modeLabel • $ref' : modeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: _muted),
                ),
              ),
            ],
          ),
          const Divider(height: 16, color: _border),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _navy,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                    padding: const EdgeInsets.symmetric(vertical: 9),
                  ),
                  onPressed: () => _openVoucherPreview(p),
                  icon: const Icon(Icons.print_rounded, size: 16),
                  label: const Text('Voucher PDF',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ),
              if (_canManagePayroll) ...[
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Edit Voucher',
                  style: IconButton.styleFrom(
                    backgroundColor: _tealBg,
                    foregroundColor: _teal,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                  ),
                  onPressed: () => _showPayDialog(
                    paymentType: isAllow ? 'allowance' : 'salary',
                    existingPayment: p,
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Delete Voucher',
                  style: IconButton.styleFrom(
                    backgroundColor: _dangerBg,
                    foregroundColor: _danger,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                  ),
                  onPressed: () => _deleteVoucher(p),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneBottomBar() {
    if (!_canManagePayroll) return const SizedBox.shrink();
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
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _teal,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () => _showPayDialog(paymentType: 'salary'),
                  icon: const Icon(Icons.payments_outlined, size: 17),
                  label: const Text(
                    'Pay Salary',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _purple,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () => _showPayDialog(paymentType: 'allowance'),
                  icon: const Icon(Icons.add_card_rounded, size: 17),
                  label: const Text(
                    'Pay Allowance',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _breakdownCard({
    required String title,
    required double expectedAmount,
    required double paidAmount,
    required double remainingAmount,
    required Color accent,
    required String? buttonLabel,
    required VoidCallback? onPay,
    required bool isMobile,
    required double screenWidth,
  }) {
    final width = isMobile
        ? double.infinity
        : ((screenWidth - 80) / 3).clamp(250.0, 410.0);
    final progress = expectedAmount > 0
        ? (paidAmount / expectedAmount).clamp(0.0, 1.0)
        : (paidAmount > 0 ? 1.0 : 0.0);

    return SizedBox(
      width: width,
      child: Container(
        padding: EdgeInsets.all(isMobile ? 14 : 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.25)),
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
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                color: accent,
              ),
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 5,
                color: accent,
                backgroundColor: accent.withValues(alpha: 0.12),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Expected',
                    style: TextStyle(fontSize: 12.2, color: _muted)),
                Text(
                  _formatUgx(expectedAmount),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.8,
                    color: _navy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Paid So Far',
                    style: TextStyle(fontSize: 12.2, color: _muted)),
                Text(
                  _formatUgx(paidAmount),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.8,
                    color: _teal,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Remaining Balance',
                    style: TextStyle(fontSize: 12.2, color: _muted)),
                Text(
                  _formatUgx(remainingAmount),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.2,
                    color: remainingAmount <= 0 ? _success : _danger,
                  ),
                ),
              ],
            ),
            if (buttonLabel != null && onPay != null && !isMobile) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: onPay,
                  icon: const Icon(Icons.payments_outlined, size: 16),
                  label: Text(buttonLabel),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 650;

    final now = DateTime.now();
    final monthSet = <String>{
      for (int i = 0; i < 12; i++)
        '${now.year}-${(i + 1).toString().padLeft(2, '0')}',
      if (_selectedMonth.trim().isNotEmpty) _selectedMonth.trim(),
      ..._payments
          .map((p) => (p['payroll_month'] ?? '').toString().trim())
          .where((m) => m.isNotEmpty),
    };
    final monthOptions = monthSet.toList()..sort();
    final selectedMonthSafe = monthOptions.contains(_selectedMonth)
        ? _selectedMonth
        : monthOptions.first;

    final baseExpected = (_teacher['base_salary'] as num?)?.toDouble() ?? 0.0;
    final allowExpected = (_teacher['allowances'] as num?)?.toDouble() ?? 0.0;
    final deductions =
        ((_teacher['nssf_deduction'] as num?)?.toDouble() ?? 0.0) +
            ((_teacher['paye_deduction'] as num?)?.toDouble() ?? 0.0);
    final netSalaryExpected =
        (baseExpected - deductions) > 0 ? (baseExpected - deductions) : 0.0;
    final combinedExpected = netSalaryExpected + allowExpected;

    final monthPays =
        _payments.where((p) => p['payroll_month'] == _selectedMonth).toList();
    final salaryPaid = monthPays
        .where((p) => (p['payment_type'] ?? 'salary') == 'salary')
        .fold<double>(
          0,
          (s, p) => s + ((p['net_paid'] as num?)?.toDouble() ?? 0.0),
        );
    final allowancePaid = monthPays
        .where((p) => (p['payment_type'] ?? 'salary') == 'allowance')
        .fold<double>(
          0,
          (s, p) => s + ((p['net_paid'] as num?)?.toDouble() ?? 0.0),
        );
    final combinedPaid = salaryPaid + allowancePaid;

    final salaryRemaining = (netSalaryExpected - salaryPaid) > 0
        ? (netSalaryExpected - salaryPaid)
        : 0.0;
    final allowanceRemaining = (allowExpected - allowancePaid) > 0
        ? (allowExpected - allowancePaid)
        : 0.0;
    final combinedRemaining = (combinedExpected - combinedPaid) > 0
        ? (combinedExpected - combinedPaid)
        : 0.0;

    final fullName = (_teacher['full_name'] ?? '-').toString();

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
                    fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Staff Profile & Payroll',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withValues(alpha: 0.78),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              )
            : Text(
                '$fullName • Teacher Profile & Payroll',
                overflow: TextOverflow.ellipsis,
              ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadTeacherDetails,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      bottomNavigationBar: isMobile ? _buildPhoneBottomBar() : null,
      body: Column(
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
              onRefresh: _loadTeacherDetails,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.all(isMobile ? 12 : 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Teacher Profile Header Card
                    if (isMobile)
                      _buildPhoneHeroCard(monthOptions)
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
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
                        child: Row(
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
                                    fullName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold,
                                      color: _navy,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${_teacher['staff_no']}  •  ${_teacher['role_title']}  •  ${(_teacher['contract_type'] ?? 'full_time').toString().replaceAll('_', ' ').toUpperCase()}',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Phone: ${_teacher['phone'] ?? '-'}  |  Payout: ${(_teacher['payment_method'] ?? '').toString().toUpperCase()} (${_teacher['account_details'] ?? '-'})',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: _muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            SizedBox(
                              width: 210,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey('td_month_desk_$selectedMonthSafe'),
                                initialValue: selectedMonthSafe,
                                isExpanded: true,
                                decoration: _inputDeco('Statement Month'),
                                items: monthOptions
                                    .map((m) => DropdownMenuItem(
                                        value: m, child: Text(m)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setState(() => _selectedMonth = v);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),

                    const SizedBox(height: 14),

                    // 3 Separate Financial Cards: Basic Salary, Separate Allowance, Combined Total
                    Wrap(
                      spacing: 14,
                      runSpacing: 12,
                      children: [
                        _breakdownCard(
                          title: '1. Basic Salary ($_selectedMonth)',
                          expectedAmount: netSalaryExpected,
                          paidAmount: salaryPaid,
                          remainingAmount: salaryRemaining,
                          accent: _teal,
                          buttonLabel:
                              _canManagePayroll ? 'Pay Basic Salary' : null,
                          onPay: _canManagePayroll
                              ? () => _showPayDialog(paymentType: 'salary')
                              : null,
                          isMobile: isMobile,
                          screenWidth: screenWidth,
                        ),
                        _breakdownCard(
                          title: '2. Allowance — Separate ($_selectedMonth)',
                          expectedAmount: allowExpected,
                          paidAmount: allowancePaid,
                          remainingAmount: allowanceRemaining,
                          accent: _purple,
                          buttonLabel:
                              _canManagePayroll ? 'Pay Allowance' : null,
                          onPay: _canManagePayroll
                              ? () => _showPayDialog(paymentType: 'allowance')
                              : null,
                          isMobile: isMobile,
                          screenWidth: screenWidth,
                        ),
                        _breakdownCard(
                          title: '3. Combined Total ($_selectedMonth)',
                          expectedAmount: combinedExpected,
                          paidAmount: combinedPaid,
                          remainingAmount: combinedRemaining,
                          accent: _navy,
                          buttonLabel: null,
                          onPay: null,
                          isMobile: isMobile,
                          screenWidth: screenWidth,
                        ),
                      ],
                    ),

                    if (_allocations.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(isMobile ? 14 : 16),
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
                            const Text(
                              'Allocated Classes & Subjects',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: _navy,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _allocations
                                  .map(
                                    (a) => Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: _surface,
                                        borderRadius: BorderRadius.circular(9),
                                        border: Border.all(color: _border),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.menu_book_rounded,
                                            size: 15,
                                            color: _teal,
                                          ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              '${a['class_name']} — ${a['subject_name']}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: _navy,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 14),

                    // Payment History (Salary & Separate Allowances)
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
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Disbursement History',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: _navy,
                                  ),
                                ),
                              ),
                              _tag(
                                text: '${_payments.length} vouchers',
                                color: _muted,
                                bg: _surface,
                              ),
                            ],
                          ),
                          const Divider(height: 20, color: _border),
                          if (_payments.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Center(
                                child: Text(
                                  'No salary or allowance payments recorded for this teacher yet.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: _muted,
                                  ),
                                ),
                              ),
                            )
                          else if (isMobile)
                            Column(
                              children: _payments
                                  .map(_buildPhoneVoucherCard)
                                  .toList(),
                            )
                          else
                            Scrollbar(
                              controller: _histHorizCtrl,
                              thumbVisibility: true,
                              trackVisibility: true,
                              child: SingleChildScrollView(
                                controller: _histHorizCtrl,
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.only(bottom: 10),
                                child: DataTable(
                                  headingRowColor:
                                      WidgetStateProperty.all(_surface),
                                  columns: const [
                                    DataColumn(
                                      label: Text('Voucher No.',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                    ),
                                    DataColumn(
                                      label: Text('Month',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                    ),
                                    DataColumn(
                                      label: Text('Payment Type',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                    ),
                                    DataColumn(
                                      label: Text('Amount Paid',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                    ),
                                    DataColumn(
                                      label: Text('Mode & Ref',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                    ),
                                    DataColumn(
                                      label: Text('Actions',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                  rows: _payments.map((p) {
                                    final isAllow =
                                        (p['payment_type'] ?? 'salary') ==
                                            'allowance';
                                    return DataRow(
                                      cells: [
                                        DataCell(
                                          Text(
                                            (p['voucher_number'] ?? '-')
                                                .toString(),
                                            style: const TextStyle(
                                                fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                        DataCell(Text(
                                            (p['payroll_month'] ?? '-')
                                                .toString())),
                                        DataCell(
                                          _tag(
                                            text: isAllow
                                                ? 'ALLOWANCE'
                                                : 'BASIC SALARY',
                                            color: isAllow ? _purple : _teal,
                                            bg: isAllow ? _purpleBg : _tealBg,
                                          ),
                                        ),
                                        DataCell(
                                          Text(
                                            _formatUgx(
                                              (p['net_paid'] as num?)
                                                      ?.toDouble() ??
                                                  0.0,
                                            ),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: _navy,
                                            ),
                                          ),
                                        ),
                                        DataCell(
                                          Text(
                                            '${(p['payment_method'] ?? '').toString().toUpperCase()} ${p['transaction_reference'] ?? ''}',
                                          ),
                                        ),
                                        DataCell(
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (_canManagePayroll) ...[
                                                OutlinedButton.icon(
                                                  style: OutlinedButton.styleFrom(
                                                    foregroundColor: _navy,
                                                    side: const BorderSide(
                                                        color: _border),
                                                    shape:
                                                        RoundedRectangleBorder(
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(
                                                                        8)),
                                                  ),
                                                  onPressed: () =>
                                                      _showPayDialog(
                                                    paymentType: isAllow
                                                        ? 'allowance'
                                                        : 'salary',
                                                    existingPayment: p,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.edit_outlined,
                                                    size: 15,
                                                  ),
                                                  label: const Text(
                                                    'Edit',
                                                    style:
                                                        TextStyle(fontSize: 12),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              ElevatedButton.icon(
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: _navy,
                                                  foregroundColor: Colors.white,
                                                  elevation: 0,
                                                  shape: RoundedRectangleBorder(
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8)),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 10,
                                                    vertical: 8,
                                                  ),
                                                ),
                                                onPressed: () =>
                                                    _openVoucherPreview(p),
                                                icon: const Icon(Icons.print,
                                                    size: 15),
                                                label: const Text(
                                                  'Voucher PDF',
                                                  style:
                                                      TextStyle(fontSize: 12),
                                                ),
                                              ),
                                              if (_canManagePayroll) ...[
                                                const SizedBox(width: 4),
                                                IconButton(
                                                  tooltip: 'Delete Voucher',
                                                  icon: const Icon(
                                                    Icons.delete_outline,
                                                    color: _danger,
                                                    size: 19,
                                                  ),
                                                  onPressed: () =>
                                                      _deleteVoucher(p),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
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
        ],
      ),
    );
  }
}