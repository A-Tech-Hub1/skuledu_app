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

class ProcurementExpensesScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  const ProcurementExpensesScreen({super.key, this.onDataChanged});

  @override
  State<ProcurementExpensesScreen> createState() =>
      _ProcurementExpensesScreenState();
}

class _ProcurementExpensesScreenState extends State<ProcurementExpensesScreen>
    with SingleTickerProviderStateMixin {
  static const Color _navy = Color(0xFF0B2942);
  static const Color _teal = Color(0xFF00A896);
  static const Color _tealBg = Color(0xFFE6F7F5);
  static const Color _purple = Color(0xFF7C3AED);
  static const Color _amber = Color(0xFFD97706);
  static const Color _success = Color(0xFF047857);
  static const Color _successBg = Color(0xFFECFDF5);
  static const Color _warn = Color(0xFFB45309);
  static const Color _warnBg = Color(0xFFFFFBEB);
  static const Color _danger = Color(0xFFB91C1C);
  static const Color _dangerBg = Color(0xFFFEF2F2);
  static const Color _info = Color(0xFF0369A1);
  static const Color _infoBg = Color(0xFFE0F2FE);
  static const Color _surface = Color(0xFFF8FAFC);
  static const Color _border = Color(0xFFE2E8F0);
  static const Color _muted = Color(0xFF64748B);
  static const Color _pageBg = Color(0xFFF4F7FB);

  final _uuid = const Uuid();
  late final TabController _tabController;

  final ScrollController _lpoVertCtrl = ScrollController();
  final ScrollController _lpoHorizCtrl = ScrollController();
  final ScrollController _expVertCtrl = ScrollController();
  final ScrollController _expHorizCtrl = ScrollController();

  List<Map<String, dynamic>> _allOrders = List.empty();
  List<Map<String, dynamic>> _allExpenditures = List.empty();
  List<Map<String, dynamic>> _allFeePayments = List.empty();
  List<Map<String, dynamic>> _allPayrollPayments = List.empty();

  String _schoolId = 'default_school';
  String _currentTermId = '';
  String _termLabel = 'Current Term';
  String _selectedCategory = 'All';
  bool _showAllTerms = false;
  bool _isLoading = false;
  int _activeTabIndex = 0;

  static const List<String> _categories = [
    'Food & Welfare',
    'Utilities & Water',
    'Academics & Lab',
    'Maintenance & Repairs',
    'Transport & Fuel',
    'Administration & Stationery',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
    _loadData();
  }

  void _onTabChanged() {
    if (!mounted) return;
    if (_activeTabIndex != _tabController.index) {
      setState(() => _activeTabIndex = _tabController.index);
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _lpoVertCtrl.dispose();
    _lpoHorizCtrl.dispose();
    _expVertCtrl.dispose();
    _expHorizCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final db = await LocalDatabase.instance.database;

      final orders = await db.query(
        'procurement_orders',
        orderBy: 'order_date DESC, lpo_number DESC',
      );
      final expenses = await db.query(
        'school_expenditures',
        orderBy: 'spent_at DESC',
      );
      final payments = await db.query('fee_payments');
      final payroll = await db.query('staff_payroll');
      final years = await db.query('academic_years', where: 'is_current = 1');
      final allTerms = await db.query('terms');
      final currentTerms =
          allTerms.where((t) => (t['is_current'] ?? 0) == 1).toList();

      String currentTermId = '';
      String termLabel = 'Current Term';
      if (currentTerms.isNotEmpty) {
        currentTermId = currentTerms.first['id'].toString();
        termLabel = years.isNotEmpty
            ? '${years.first['name']} • ${currentTerms.first['name']}'
            : currentTerms.first['name'].toString();
      } else if (allTerms.isNotEmpty) {
        currentTermId = allTerms.first['id'].toString();
        termLabel = allTerms.first['name'].toString();
      }

      if (!mounted) return;
      setState(() {
        _schoolId = prefs.getString('school_id') ?? 'default_school';
        _currentTermId = currentTermId;
        _termLabel = termLabel;
        _allOrders = orders;
        _allExpenditures = expenses;
        _allFeePayments = payments;
        _allPayrollPayments = payroll;
      });
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _matchesScope(Map<String, dynamic> row) {
    if (_showAllTerms || _currentTermId.isEmpty) return true;
    final rowTerm = (row['term_id'] ?? '').toString().trim();
    return rowTerm == _currentTermId || rowTerm.isEmpty;
  }

  List<Map<String, dynamic>> get _orders =>
      _allOrders.where(_matchesScope).toList();
  List<Map<String, dynamic>> get _expenditures =>
      _allExpenditures.where(_matchesScope).toList();
  List<Map<String, dynamic>> get _feePayments =>
      _allFeePayments.where(_matchesScope).toList();
  List<Map<String, dynamic>> get _payrollPayments =>
      _allPayrollPayments.where(_matchesScope).toList();

  double get _totalFeesCollected => _feePayments.fold<double>(
      0, (s, p) => s + ((p['amount_paid'] as num?)?.toDouble() ?? 0));

  double get _totalPayrollPaid => _payrollPayments.fold<double>(
      0, (s, p) => s + ((p['net_paid'] as num?)?.toDouble() ?? 0));

  String _formatUgx(double amount) {
    final isNeg = amount < 0;
    final str = amount.abs().round().toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    final formatted = str.replaceAllMapped(reg, (m) => '${m[1]},');
    return isNeg ? '-UGX $formatted' : 'UGX $formatted';
  }

  String _paymentMethodLabel(String? raw) {
    switch ((raw ?? 'cash').toLowerCase()) {
      case 'bank_transfer':
        return 'Bank / Cheque';
      case 'mtn_momo':
        return 'MTN MoMo';
      case 'airtel_money':
        return 'Airtel Money';
      default:
        return 'Petty Cash';
    }
  }

  String _shortDate(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return '-';
    return text.contains('T') ? text.split('T').first : text;
  }

  String _safeFileName(String raw) {
    return raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  }

  Future<Uint8List> _buildIncomeExpenditureSummaryPdf() async {
    final branding = await SchoolBranding.load();
    final pdf = pw.Document();

    final scopedExp = _expenditures;
    final scopedFees = _feePayments;
    final scopedPayroll = _payrollPayments;
    final totalFeesCollected = _totalFeesCollected;
    final totalPayrollPaid = _totalPayrollPaid;
    final scopeTitle = _showAllTerms ? 'All Terms (Cumulative)' : _termLabel;

    final Map<String, double> byCategory = {
      for (final c in _categories) c: 0.0
    };
    for (final e in scopedExp) {
      final cat = (e['category'] ?? 'Administration & Stationery').toString();
      final amt = (e['amount'] as num?)?.toDouble() ?? 0.0;
      byCategory[cat] = (byCategory[cat] ?? 0.0) + amt;
    }

    final totalOperatingExp = scopedExp.fold<double>(
      0.0,
      (sum, e) => sum + ((e['amount'] as num?)?.toDouble() ?? 0.0),
    );
    final totalOutflow = totalPayrollPaid + totalOperatingExp;
    final netCashflow = totalFeesCollected - totalOutflow;

    final Map<String, double> feesByMethod = {};
    for (final p in scopedFees) {
      final method = (p['payment_method'] ?? 'cash').toString().toUpperCase();
      final amt = (p['amount_paid'] as num?)?.toDouble() ?? 0.0;
      feesByMethod[method] = (feesByMethod[method] ?? 0.0) + amt;
    }

    final incomeRows = feesByMethod.isEmpty
        ? [
            ['School Fees Collections', '0 Receipts', 'UGX 0'],
          ]
        : feesByMethod.entries.map((entry) {
            final count = scopedFees
                .where((p) =>
                    (p['payment_method'] ?? 'cash').toString().toUpperCase() ==
                    entry.key)
                .length;
            return [
              'School Fees (${entry.key.replaceAll('_', ' ')})',
              '$count Receipt(s)',
              _formatUgx(entry.value),
            ];
          }).toList();

    final expenditureRows = <List<String>>[
      [
        'Staff Salaries & Payroll Disbursements',
        '${scopedPayroll.length} Voucher(s)',
        _formatUgx(totalPayrollPaid),
      ],
      ...byCategory.entries.map((entry) {
        final count = scopedExp
            .where((e) =>
                (e['category'] ?? 'Administration & Stationery').toString() ==
                entry.key)
            .length;
        return [
          entry.key,
          '$count Voucher(s)',
          _formatUgx(entry.value),
        ];
      }),
    ];

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            branding.buildPdfHeader(
              documentTitle: 'FINANCIAL INCOME & EXPENDITURE SUMMARY STATEMENT',
              subtitle:
                  '$scopeTitle  •  Generated on ${DateTime.now().toIso8601String().split('T').first}',
            ),
            pw.SizedBox(height: 14),
            pw.Text(
              '1. REVENUE / INCOME SUMMARY (SCHOOL FEES COLLECTED)',
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10.5,
                color: PdfColor.fromHex('#0B2942'),
              ),
            ),
            pw.SizedBox(height: 5),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9.5,
              ),
              headerDecoration:
                  pw.BoxDecoration(color: PdfColor.fromHex('#00A896')),
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              headers: ['Income Source / Channel', 'Volume', 'Amount Collected'],
              data: [
                ...incomeRows,
                [
                  'TOTAL GROSS INCOME',
                  '${scopedFees.length} Receipt(s)',
                  _formatUgx(totalFeesCollected)
                ],
              ],
            ),
            pw.SizedBox(height: 14),
            pw.Text(
              '2. EXPENDITURE SUMMARY (PAYROLL & OPERATING VOTE HEADS)',
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10.5,
                color: PdfColor.fromHex('#0B2942'),
              ),
            ),
            pw.SizedBox(height: 5),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 9.5,
              ),
              headerDecoration:
                  pw.BoxDecoration(color: PdfColor.fromHex('#0B2942')),
              cellStyle: const pw.TextStyle(fontSize: 9.5),
              cellPadding:
                  const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              headers: ['Expenditure Vote Head', 'Transactions', 'Total Spent'],
              data: [
                ...expenditureRows,
                [
                  'TOTAL EXPENDITURE (PAYROLL + OPERATING)',
                  '${scopedPayroll.length + scopedExp.length} Voucher(s)',
                  _formatUgx(totalOutflow),
                ],
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#F1F5F9'),
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                children: [
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Total Fees Collected:',
                          style: const pw.TextStyle(fontSize: 10)),
                      pw.Text(
                        _formatUgx(totalFeesCollected),
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 10,
                          color: PdfColor.fromHex('#047857'),
                        ),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 4),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Less: Staff Payroll Paid:',
                          style: const pw.TextStyle(fontSize: 10)),
                      pw.Text('- ${_formatUgx(totalPayrollPaid)}',
                          style: const pw.TextStyle(fontSize: 10)),
                    ],
                  ),
                  pw.SizedBox(height: 4),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text('Less: Procurement & Operating Expenses:',
                          style: const pw.TextStyle(fontSize: 10)),
                      pw.Text('- ${_formatUgx(totalOperatingExp)}',
                          style: const pw.TextStyle(fontSize: 10)),
                    ],
                  ),
                  pw.Divider(),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        netCashflow >= 0
                            ? 'NET CASHBOOK SURPLUS / BALANCE:'
                            : 'NET CASHBOOK DEFICIT:',
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 11,
                          color: PdfColor.fromHex('#0B2942'),
                        ),
                      ),
                      pw.Text(
                        _formatUgx(netCashflow.abs()),
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 11.5,
                          color: netCashflow >= 0
                              ? PdfColor.fromHex('#047857')
                              : PdfColor.fromHex('#B91C1C'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.Spacer(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('___________________________'),
                    pw.SizedBox(height: 2),
                    pw.Text('Prepared By (School Bursar)',
                        style: const pw.TextStyle(fontSize: 9)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text('___________________________'),
                    pw.SizedBox(height: 2),
                    pw.Text('Verified By (Headteacher)',
                        style: const pw.TextStyle(fontSize: 9)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('___________________________'),
                    pw.SizedBox(height: 2),
                    pw.Text('Director / Board Chairperson',
                        style: const pw.TextStyle(fontSize: 9)),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            branding.buildPdfFooter(),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  void _openPdfModal({
    required String title,
    required String fileName,
    required Future<Uint8List> Function() builder,
    double desktopWidth = 840,
    double desktopHeight = 700,
  }) {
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(Icons.picture_as_pdf_rounded,
                          color: Colors.white, size: 20),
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
                build: (_) => builder(),
                pdfFileName: _safeFileName(fileName),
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
            width: desktopWidth,
            height: desktopHeight,
            child: content,
          ),
        );
      },
    );
  }

  void _openIncomeExpenditurePdfPreview() {
    _openPdfModal(
      title: 'Financial Income & Expenditure Summary',
      fileName:
          'Income_Expenditure_Summary_${DateTime.now().toIso8601String().split('T').first}.pdf',
      builder: _buildIncomeExpenditureSummaryPdf,
    );
  }

  Future<void> _showLpoDialog({Map<String, dynamic>? existing}) async {
    final isEditing = existing != null;
    final formKey = GlobalKey<FormState>();
    final shortTag = _uuid.v4().replaceAll('-', '').substring(0, 5).toUpperCase();
    final lpoNo = existing?['lpo_number']?.toString() ??
        'LPO-${DateTime.now().year}-${(_allOrders.length + 1).toString().padLeft(4, '0')}-$shortTag';
    final supplierCtrl =
        TextEditingController(text: existing?['supplier_name']?.toString() ?? '');
    final phoneCtrl =
        TextEditingController(text: existing?['supplier_phone']?.toString() ?? '');
    final itemCtrl = TextEditingController(
        text: existing?['item_description']?.toString() ?? '');
    final qtyCtrl = TextEditingController(
      text: existing != null ? (existing['quantity'] ?? 1).toString() : '1',
    );
    final unitCtrl =
        TextEditingController(text: existing?['unit']?.toString() ?? 'Bags / Units');
    final priceCtrl = TextEditingController(
      text: existing != null
          ? ((existing['unit_price'] as num?)?.toStringAsFixed(0) ?? '')
          : '',
    );
    final rawCat = existing?['category']?.toString() ?? _categories.first;
    String category = _categories.contains(rawCat) ? rawCat : _categories.first;
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final stackFields = MediaQuery.sizeOf(context).width < 580;
          final qtyVal = double.tryParse(qtyCtrl.text.trim()) ?? 0;
          final priceVal = double.tryParse(priceCtrl.text.trim()) ?? 0;
          final previewTotal = qtyVal * priceVal;

          return _dialogShell(
            context: ctx,
            title: isEditing ? 'Edit Purchase Order' : 'New Purchase Order (LPO)',
            subtitle: lpoNo,
            icon: Icons.local_shipping_rounded,
            maxWidth: 520,
            body: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey('lpo_cat_$category'),
                    initialValue: category,
                    isExpanded: true,
                    decoration: _inputDeco(
                      'Vote Head / Category *',
                      icon: Icons.category_outlined,
                    ),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDialogState(() => category = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  _responsivePair(
                    stack: stackFields,
                    first: TextFormField(
                      controller: supplierCtrl,
                      decoration: _inputDeco(
                        'Supplier Name *',
                        icon: Icons.storefront_outlined,
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    second: TextFormField(
                      controller: phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: _inputDeco(
                        'Supplier Phone',
                        icon: Icons.phone_outlined,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: itemCtrl,
                    decoration: _inputDeco(
                      'Items / Goods Description *',
                      hint: 'e.g. 20 Bags of Posho & 10 Bags of Beans',
                      icon: Icons.inventory_2_outlined,
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  _responsivePair(
                    stack: false,
                    first: TextFormField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: _inputDeco('Qty *'),
                      onChanged: (_) => setDialogState(() {}),
                      validator: (v) =>
                          ((double.tryParse(v ?? '') ?? 0) <= 0)
                              ? 'Invalid'
                              : null,
                    ),
                    second: TextFormField(
                      controller: unitCtrl,
                      decoration: _inputDeco('Unit', hint: 'Bags / Units'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: priceCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: _inputDeco(
                      'Unit Price (UGX) *',
                      icon: Icons.payments_outlined,
                    ),
                    onChanged: (_) => setDialogState(() {}),
                    validator: (v) =>
                        ((double.tryParse(v ?? '') ?? 0) <= 0)
                            ? 'Required'
                            : null,
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: _tealBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _teal.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        const Text(
                          'Estimated Total:',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: _navy,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          _formatUgx(previewTotal),
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: _teal,
                          ),
                        ),
                      ],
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
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                ),
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() => saving = true);
                        try {
                          final qty =
                              double.tryParse(qtyCtrl.text.trim()) ?? 1.0;
                          final price =
                              double.tryParse(priceCtrl.text.trim()) ?? 0.0;
                          final db = await LocalDatabase.instance.database;

                          await db.insert(
                            'procurement_orders',
                            {
                              'id': existing?['id'] ?? _uuid.v4(),
                              'school_id': existing?['school_id'] ?? _schoolId,
                              'term_id': existing?['term_id'] ?? _currentTermId,
                              'lpo_number': lpoNo,
                              'supplier_name': supplierCtrl.text.trim(),
                              'supplier_phone': phoneCtrl.text.trim(),
                              'category': category,
                              'item_description': itemCtrl.text.trim(),
                              'quantity': qty,
                              'unit': unitCtrl.text.trim(),
                              'unit_price': price,
                              'total_cost': qty * price,
                              'status': existing?['status'] ?? 'approved',
                              'order_date': existing?['order_date'] ??
                                  DateTime.now()
                                      .toIso8601String()
                                      .split('T')
                                      .first,
                              'is_synced': 0,
                              'updated_at': DateTime.now().toIso8601String(),
                            },
                            conflictAlgorithm: ConflictAlgorithm.replace,
                          );

                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _loadData();
                          widget.onDataChanged?.call();

                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(isEditing
                                  ? '$lpoNo updated!'
                                  : '$lpoNo created!'),
                              backgroundColor: _teal,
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
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.save_rounded, size: 17),
                label: Text(isEditing ? 'Update LPO' : 'Save LPO'),
              ),
            ],
          );
        },
      ),
    );

    supplierCtrl.dispose();
    phoneCtrl.dispose();
    itemCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    priceCtrl.dispose();
  }

  Future<void> _deleteLpo(Map<String, dynamic> order) async {
    final lpoNo = (order['lpo_number'] ?? 'LPO').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _dialogShell(
        context: ctx,
        title: 'Delete $lpoNo?',
        subtitle: 'This will remove the LPO and queue deletion for sync',
        icon: Icons.delete_outline_rounded,
        headerColor: _danger,
        maxWidth: 440,
        body: Text(
          'Permanently remove "$lpoNo — ${order['item_description']}" (${_formatUgx((order['total_cost'] as num?)?.toDouble() ?? 0)})?',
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
            child: const Text('Delete LPO'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final db = await LocalDatabase.instance.database;
    final orderId = order['id'].toString();
    await LocalDatabase.instance.queueDeletion('procurement_orders', orderId);
    await db
        .delete('procurement_orders', where: 'id = ?', whereArgs: [orderId]);
    await _loadData();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$lpoNo deleted and queued for cloud sync.'),
        backgroundColor: _danger,
      ),
    );
  }

  Future<void> _showRecordExpenseDialog({
    Map<String, dynamic>? fromLpo,
    Map<String, dynamic>? existingExpense,
  }) async {
    final isEditing = existingExpense != null;
    final formKey = GlobalKey<FormState>();
    final shortTag = _uuid.v4().replaceAll('-', '').substring(0, 5).toUpperCase();
    final voucherNo = existingExpense?['voucher_number']?.toString() ??
        'PV-${DateTime.now().year}-${(_allExpenditures.length + 1).toString().padLeft(4, '0')}-$shortTag';
    final payeeCtrl = TextEditingController(
      text: existingExpense?['payee_name']?.toString() ??
          fromLpo?['supplier_name']?.toString() ??
          '',
    );
    final descCtrl = TextEditingController(
      text: existingExpense?['description']?.toString() ??
          (fromLpo != null
              ? '${fromLpo['item_description']} (${fromLpo['lpo_number']})'
              : ''),
    );
    final amountCtrl = TextEditingController(
      text: existingExpense != null
          ? ((existingExpense['amount'] as num?)?.toStringAsFixed(0) ?? '')
          : (fromLpo != null
              ? ((fromLpo['total_cost'] as num?)?.toStringAsFixed(0) ?? '')
              : ''),
    );
    final refCtrl = TextEditingController(
        text: existingExpense?['reference_no']?.toString() ?? '');
    final rawCat = existingExpense?['category']?.toString() ??
        fromLpo?['category']?.toString() ??
        _categories.first;
    String category = _categories.contains(rawCat) ? rawCat : _categories.first;
    const validModes = ['cash', 'bank_transfer', 'mtn_momo', 'airtel_money'];
    final rawMode = existingExpense?['payment_method']?.toString() ?? 'cash';
    String method = validModes.contains(rawMode) ? rawMode : 'cash';
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final stackFields = MediaQuery.sizeOf(context).width < 580;

          return _dialogShell(
            context: ctx,
            title: isEditing
                ? 'Edit Expenditure Voucher'
                : 'Record Expenditure Voucher',
            subtitle: voucherNo,
            icon: Icons.receipt_long_rounded,
            maxWidth: 500,
            body: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey('exp_cat_$category'),
                    initialValue: category,
                    isExpanded: true,
                    decoration: _inputDeco(
                      'Expense Vote Head *',
                      icon: Icons.category_outlined,
                    ),
                    items: _categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDialogState(() => category = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: payeeCtrl,
                    decoration: _inputDeco(
                      'Payee / Supplier / Staff Name *',
                      icon: Icons.person_outline_rounded,
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descCtrl,
                    decoration: _inputDeco(
                      'Expense Purpose / Particulars *',
                      icon: Icons.description_outlined,
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  _responsivePair(
                    stack: stackFields,
                    first: TextFormField(
                      controller: amountCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: _inputDeco(
                        'Amount Spent (UGX) *',
                        icon: Icons.payments_outlined,
                      ),
                      validator: (v) {
                        final val = double.tryParse(v ?? '');
                        if (val == null || val <= 0) {
                          return 'Enter valid amount';
                        }
                        return null;
                      },
                    ),
                    second: DropdownButtonFormField<String>(
                      key: ValueKey('exp_method_$method'),
                      initialValue: method,
                      isExpanded: true,
                      decoration: _inputDeco('Payment Mode'),
                      items: const [
                        DropdownMenuItem(
                            value: 'cash', child: Text('Petty Cash')),
                        DropdownMenuItem(
                            value: 'bank_transfer',
                            child: Text('Bank / Cheque')),
                        DropdownMenuItem(
                            value: 'mtn_momo', child: Text('MTN MoMo')),
                        DropdownMenuItem(
                            value: 'airtel_money', child: Text('Airtel Money')),
                      ],
                      onChanged: (v) {
                        if (v != null) setDialogState(() => method = v);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: refCtrl,
                    decoration: _inputDeco(
                      'Receipt / Transaction Reference (Optional)',
                      icon: Icons.tag_rounded,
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
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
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
                    isEditing ? 'Update & Print' : 'Save & Print Voucher'),
                onPressed: saving
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        setDialogState(() => saving = true);
                        try {
                          final prefs = await SharedPreferences.getInstance();
                          final db = await LocalDatabase.instance.database;

                          final expRow = <String, dynamic>{
                            'id': existingExpense?['id'] ?? _uuid.v4(),
                            'school_id':
                                existingExpense?['school_id'] ?? _schoolId,
                            'term_id':
                                existingExpense?['term_id'] ?? _currentTermId,
                            'procurement_id':
                                existingExpense?['procurement_id'] ??
                                    fromLpo?['id'],
                            'voucher_number': voucherNo,
                            'category': category,
                            'description': descCtrl.text.trim(),
                            'payee_name': payeeCtrl.text.trim(),
                            'amount': double.parse(amountCtrl.text.trim()),
                            'payment_method': method,
                            'reference_no': refCtrl.text.trim(),
                            'approved_by': existingExpense?['approved_by'] ??
                                prefs.getString('user_id'),
                            'spent_at': existingExpense?['spent_at'] ??
                                DateTime.now().toIso8601String(),
                            'is_synced': 0,
                            'updated_at': DateTime.now().toIso8601String(),
                          };

                          await db.transaction((txn) async {
                            await txn.insert(
                              'school_expenditures',
                              expRow,
                              conflictAlgorithm: ConflictAlgorithm.replace,
                            );
                            if (fromLpo != null) {
                              await txn.update(
                                'procurement_orders',
                                {
                                  'status': 'paid',
                                  'is_synced': 0,
                                  'updated_at':
                                      DateTime.now().toIso8601String(),
                                },
                                where: 'id = ?',
                                whereArgs: [fromLpo['id']],
                              );
                            }
                          });

                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _loadData();
                          widget.onDataChanged?.call();

                          if (!mounted) return;
                          _openVoucherPreview(expRow);
                        } finally {
                          if (ctx.mounted) setDialogState(() => saving = false);
                        }
                      },
              ),
            ],
          );
        },
      ),
    );

    payeeCtrl.dispose();
    descCtrl.dispose();
    amountCtrl.dispose();
    refCtrl.dispose();
  }

  Future<void> _deleteExpense(Map<String, dynamic> exp) async {
    final voucherNo = (exp['voucher_number'] ?? 'Voucher').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _dialogShell(
        context: ctx,
        title: 'Delete $voucherNo?',
        subtitle: 'Linked LPOs (if any) will revert to Approved',
        icon: Icons.delete_outline_rounded,
        headerColor: _danger,
        maxWidth: 440,
        body: Text(
          'Are you sure you want to delete "$voucherNo — ${exp['description']}" (${_formatUgx((exp['amount'] as num?)?.toDouble() ?? 0)})?',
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
    final db = await LocalDatabase.instance.database;
    final expId = exp['id'].toString();
    await LocalDatabase.instance.queueDeletion('school_expenditures', expId);
    await db
        .delete('school_expenditures', where: 'id = ?', whereArgs: [expId]);

    final linkedLpoId = exp['procurement_id']?.toString() ?? '';
    if (linkedLpoId.isNotEmpty) {
      await db.update(
        'procurement_orders',
        {
          'status': 'approved',
          'is_synced': 0,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [linkedLpoId],
      );
    }

    await _loadData();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$voucherNo deleted and queued for cloud sync.'),
        backgroundColor: _danger,
      ),
    );
  }

  Future<Uint8List> _buildVoucherPdf(Map<String, dynamic> exp) async {
    final branding = await SchoolBranding.load();
    final pdf = pw.Document();
    final amt = (exp['amount'] as num?)?.toDouble() ?? 0.0;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            branding.buildPdfHeader(
              documentTitle: 'OFFICIAL SCHOOL EXPENDITURE PAYMENT VOUCHER',
              subtitle:
                  'Voucher No: ${exp['voucher_number']}  •  Vote Head: ${exp['category']}',
            ),
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
                fontSize: 10,
              ),
              headerDecoration:
                  pw.BoxDecoration(color: PdfColor.fromHex('#0B2942')),
              cellStyle: const pw.TextStyle(fontSize: 10),
              headers: [
                'Payee',
                'Description / Particulars',
                'Mode & Ref',
                'Amount Paid'
              ],
              data: [
                [
                  exp['payee_name'].toString(),
                  exp['description'].toString(),
                  '${(exp['payment_method'] ?? '').toString().toUpperCase()} ${exp['reference_no'] ?? ''}',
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
                    pw.Text('Prepared By (School Bursar)',
                        style: const pw.TextStyle(fontSize: 9.5)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.center,
                  children: [
                    pw.Text('___________________________'),
                    pw.Text('Approved By (Headteacher)',
                        style: const pw.TextStyle(fontSize: 9.5)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text('___________________________'),
                    pw.Text('Received By (Payee)',
                        style: const pw.TextStyle(fontSize: 9.5)),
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

  void _openVoucherPreview(Map<String, dynamic> exp) {
    _openPdfModal(
      title: 'Payment Voucher — ${exp['voucher_number']}',
      fileName: '${exp['voucher_number']}.pdf',
      builder: () => _buildVoucherPdf(exp),
      desktopWidth: 780,
      desktopHeight: 640,
    );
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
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
      crossAxisAlignment: CrossAxisAlignment.start,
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
    Color headerColor = _navy,
    double maxWidth = 520,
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

  Widget _bannerMetric(String label, String value, Color accent) {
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
                  decoration:
                      BoxDecoration(color: accent, shape: BoxShape.circle),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneHeader({
    required double totalFeesCollected,
    required double totalExpenses,
    required double totalPayrollPaid,
    required double netCashBalance,
  }) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 10),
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
              const Expanded(
                child: Text(
                  'Procurement & Cashbook',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: _loadData,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.1),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Income & Expenditure PDF',
                onPressed: _openIncomeExpenditurePdfPreview,
                style: IconButton.styleFrom(
                  backgroundColor: _teal.withValues(alpha: 0.35),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _showAllTerms = !_showAllTerms),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: _showAllTerms
                    ? _teal.withValues(alpha: 0.28)
                    : Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _showAllTerms
                      ? const Color(0xFF5EEAD4).withValues(alpha: 0.5)
                      : Colors.white.withValues(alpha: 0.16),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _showAllTerms
                        ? Icons.all_inclusive_rounded
                        : Icons.calendar_today_rounded,
                    size: 12,
                    color: _showAllTerms
                        ? const Color(0xFF99F6E4)
                        : Colors.white,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      _showAllTerms
                          ? 'All Terms (Cumulative) • Tap to filter'
                          : '$_termLabel • Tap for all terms',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _showAllTerms
                            ? const Color(0xFF99F6E4)
                            : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              _bannerMetric(
                'Fees Collected',
                _formatUgx(totalFeesCollected),
                const Color(0xFF34D399),
              ),
              const SizedBox(width: 8),
              _bannerMetric(
                'Expenses',
                _formatUgx(totalExpenses),
                const Color(0xFFFBBF24),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _bannerMetric(
                'Payroll Paid',
                _formatUgx(totalPayrollPaid),
                const Color(0xFFC084FC),
              ),
              const SizedBox(width: 8),
              _bannerMetric(
                'Net Cashbook',
                _formatUgx(netCashBalance),
                netCashBalance >= 0
                    ? const Color(0xFF38BDF8)
                    : const Color(0xFFF87171),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneExpenseCard(Map<String, dynamic> e) {
    final voucherNo = (e['voucher_number'] ?? '-').toString();
    final amount = (e['amount'] as num?)?.toDouble() ?? 0.0;
    final category = (e['category'] ?? '-').toString();
    final payee = (e['payee_name'] ?? '-').toString();
    final description = (e['description'] ?? '-').toString();
    final method = _paymentMethodLabel(e['payment_method']?.toString());
    final refNo = (e['reference_no'] ?? '').toString().trim();
    final dateStr = _shortDate(e['spent_at']?.toString());

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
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
                    const SizedBox(height: 1),
                    Text(
                      dateStr,
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _dangerBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _formatUgx(amount),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: _danger,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _navy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            refNo.isNotEmpty ? 'Payee: $payee • Ref: $refNo' : 'Payee: $payee',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.8, color: _muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _tag(text: category, color: _info, bg: _infoBg),
              _tag(text: method, color: _navy, bg: _surface),
            ],
          ),
          const Divider(height: 16, color: _border),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _navy,
                    side: const BorderSide(color: _border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _openVoucherPreview(e),
                  icon: const Icon(Icons.print_outlined, size: 16),
                  label: const Text('Voucher',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Edit Voucher',
                style: IconButton.styleFrom(
                  backgroundColor: _tealBg,
                  foregroundColor: _teal,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9)),
                ),
                onPressed: () => _showRecordExpenseDialog(existingExpense: e),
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
                onPressed: () => _deleteExpense(e),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneLpoCard(Map<String, dynamic> o) {
    final lpoNo = (o['lpo_number'] ?? '-').toString();
    final isPaid = o['status'] == 'paid';
    final totalCost = (o['total_cost'] as num?)?.toDouble() ?? 0.0;
    final supplier = (o['supplier_name'] ?? '-').toString();
    final phone = (o['supplier_phone'] ?? '').toString().trim();
    final item = (o['item_description'] ?? '-').toString();
    final qty = o['quantity'] ?? 0;
    final unit = (o['unit'] ?? '').toString();
    final category = (o['category'] ?? '').toString();
    final dateStr = _shortDate(o['order_date']?.toString());

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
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
                      lpoNo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      dateStr,
                      style: const TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _tag(
                text: (o['status'] ?? 'approved').toString().toUpperCase(),
                color: isPaid ? _success : _warn,
                bg: isPaid ? _successBg : _warnBg,
                icon: isPaid
                    ? Icons.check_circle_rounded
                    : Icons.schedule_rounded,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _navy,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            phone.isNotEmpty
                ? 'Supplier: $supplier ($phone)'
                : 'Supplier: $supplier',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.8, color: _muted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _tag(text: '$qty $unit'.trim(), color: _navy, bg: _surface),
              if (category.isNotEmpty) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: _tag(text: category, color: _info, bg: _infoBg),
                ),
              ],
              const Spacer(),
              Text(
                _formatUgx(totalCost),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: _navy,
                ),
              ),
            ],
          ),
          const Divider(height: 16, color: _border),
          Row(
            children: [
              Expanded(
                child: isPaid
                    ? Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _successBg,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.verified_rounded,
                                size: 15, color: _success),
                            SizedBox(width: 5),
                            Text(
                              'Vouchered',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _success,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9)),
                          padding: const EdgeInsets.symmetric(vertical: 9),
                        ),
                        onPressed: () => _showRecordExpenseDialog(fromLpo: o),
                        icon: const Icon(Icons.payments_rounded, size: 16),
                        label: const Text('Pay Supplier',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Edit Purchase Order',
                style: IconButton.styleFrom(
                  backgroundColor: _tealBg,
                  foregroundColor: _teal,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9)),
                ),
                onPressed: () => _showLpoDialog(existing: o),
                icon: const Icon(Icons.edit_outlined, size: 18),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Delete Purchase Order',
                style: IconButton.styleFrom(
                  backgroundColor: _dangerBg,
                  foregroundColor: _danger,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9)),
                ),
                onPressed: () => _deleteLpo(o),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneBottomBar() {
    final isExpenseTab = _activeTabIndex == 0;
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
                flex: 3,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isExpenseTab ? _navy : _teal,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: isExpenseTab
                      ? () => _showRecordExpenseDialog()
                      : () => _showLpoDialog(),
                  icon: Icon(
                    isExpenseTab
                        ? Icons.add_circle_outline_rounded
                        : Icons.add_shopping_cart_rounded,
                    size: 18,
                  ),
                  label: Text(
                    isExpenseTab ? 'Record Expense' : 'New Purchase Order',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _navy,
                    side: const BorderSide(color: _border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(11)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _openIncomeExpenditurePdfPreview,
                  icon: const Icon(Icons.picture_as_pdf_rounded, size: 17),
                  label: const Text(
                    'Summary',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpendituresTab(bool isPhone) {
    final scopedExpenditures = _expenditures;
    final filtered = _selectedCategory == 'All'
        ? scopedExpenditures
        : scopedExpenditures
            .where((e) => e['category'] == _selectedCategory)
            .toList();

    if (isPhone) {
      return RefreshIndicator(
        color: _teal,
        onRefresh: _loadData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: DropdownButtonFormField<String>(
                key: ValueKey('exp_filter_phone_$_selectedCategory'),
                initialValue: _selectedCategory,
                isExpanded: true,
                decoration: _inputDeco(
                  'Vote Head Filter',
                  icon: Icons.filter_list_rounded,
                ),
                items: ['All', ..._categories]
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedCategory = v);
                },
              ),
            ),
            const SizedBox(height: 10),
            if (filtered.isEmpty)
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
                child: _emptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'No expenditure vouchers',
                  subtitle: _selectedCategory == 'All'
                      ? 'No school expenditures recorded in this term scope yet.'
                      : 'No vouchers found under "$_selectedCategory".',
                ),
              )
            else
              ...filtered.map(_buildPhoneExpenseCard),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.025), blurRadius: 12),
        ],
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
                width: 240,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('exp_filter_desk_$_selectedCategory'),
                  initialValue: _selectedCategory,
                  isExpanded: true,
                  decoration: _inputDeco('Vote Head Filter'),
                  items: ['All', ..._categories]
                      .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedCategory = v);
                  },
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                onPressed: () => _showRecordExpenseDialog(),
                icon: const Icon(Icons.add_circle_outline, size: 18),
                label: const Text('Record School Expense'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                onPressed: _openIncomeExpenditurePdfPreview,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: const Text('Income & Expenditure Summary PDF'),
              ),
            ],
          ),
          const Divider(height: 22, color: _border),
          Expanded(
            child: filtered.isEmpty
                ? _emptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'No school expenditures yet',
                    subtitle:
                        'No school expenditures recorded in this term scope yet.',
                  )
                : Scrollbar(
                    controller: _expHorizCtrl,
                    thumbVisibility: true,
                    trackVisibility: true,
                    child: SingleChildScrollView(
                      controller: _expHorizCtrl,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Scrollbar(
                        controller: _expVertCtrl,
                        thumbVisibility: true,
                        trackVisibility: true,
                        notificationPredicate: (n) => n.depth == 1,
                        child: SingleChildScrollView(
                          controller: _expVertCtrl,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(_surface),
                            columns: const [
                              DataColumn(
                                  label: Text('Voucher No.',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Vote Head',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Payee',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Particulars',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Amount (UGX)',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Actions',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                            ],
                            rows: filtered.map((e) {
                              return DataRow(cells: [
                                DataCell(Text(
                                    (e['voucher_number'] ?? '-').toString(),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
                                DataCell(
                                    Text((e['category'] ?? '-').toString())),
                                DataCell(
                                    Text((e['payee_name'] ?? '-').toString())),
                                DataCell(
                                    Text((e['description'] ?? '-').toString())),
                                DataCell(Text(
                                  _formatUgx(
                                      (e['amount'] as num?)?.toDouble() ?? 0),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: _danger,
                                  ),
                                )),
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Print Voucher',
                                        icon: const Icon(Icons.print_outlined,
                                            color: _navy),
                                        onPressed: () =>
                                            _openVoucherPreview(e),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit Voucher',
                                        icon: const Icon(Icons.edit_outlined,
                                            color: _teal),
                                        onPressed: () =>
                                            _showRecordExpenseDialog(
                                                existingExpense: e),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete Voucher',
                                        icon: const Icon(Icons.delete_outline,
                                            color: _danger),
                                        onPressed: () => _deleteExpense(e),
                                      ),
                                    ],
                                  ),
                                ),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildProcurementTab(bool isPhone) {
    final scopedOrders = _orders;

    if (isPhone) {
      return RefreshIndicator(
        color: _teal,
        onRefresh: _loadData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
          children: [
            if (scopedOrders.isEmpty)
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _border),
                ),
                child: _emptyState(
                  icon: Icons.local_shipping_outlined,
                  title: 'No purchase orders yet',
                  subtitle:
                      'No procurement orders recorded in this term scope yet.',
                ),
              )
            else
              ...scopedOrders.map(_buildPhoneLpoCard),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.025), blurRadius: 12),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                onPressed: () => _showLpoDialog(),
                icon: const Icon(Icons.add_shopping_cart, size: 18),
                label: const Text('Create Purchase Order (LPO)'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _navy,
                  side: const BorderSide(color: _border),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                onPressed: _openIncomeExpenditurePdfPreview,
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: const Text('Income & Expenditure Summary PDF'),
              ),
            ],
          ),
          const Divider(height: 22, color: _border),
          Expanded(
            child: scopedOrders.isEmpty
                ? _emptyState(
                    icon: Icons.local_shipping_outlined,
                    title: 'No purchase orders yet',
                    subtitle:
                        'No procurement orders recorded in this term scope yet.',
                  )
                : Scrollbar(
                    controller: _lpoHorizCtrl,
                    thumbVisibility: true,
                    trackVisibility: true,
                    child: SingleChildScrollView(
                      controller: _lpoHorizCtrl,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Scrollbar(
                        controller: _lpoVertCtrl,
                        thumbVisibility: true,
                        trackVisibility: true,
                        notificationPredicate: (n) => n.depth == 1,
                        child: SingleChildScrollView(
                          controller: _lpoVertCtrl,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(_surface),
                            columns: const [
                              DataColumn(
                                  label: Text('LPO No.',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Supplier',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Items',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Total Cost',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Status',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                              DataColumn(
                                  label: Text('Actions',
                                      style: TextStyle(
                                          fontWeight: FontWeight.bold))),
                            ],
                            rows: scopedOrders.map((o) {
                              final isPaid = o['status'] == 'paid';
                              return DataRow(cells: [
                                DataCell(Text(
                                    (o['lpo_number'] ?? '-').toString(),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
                                DataCell(Text(
                                    '${o['supplier_name']} (${o['supplier_phone'] ?? '-'})')),
                                DataCell(Text(
                                    '${o['item_description']} (${o['quantity']} ${o['unit']})')),
                                DataCell(Text(
                                  _formatUgx(
                                      (o['total_cost'] as num?)?.toDouble() ??
                                          0),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                )),
                                DataCell(
                                  _tag(
                                    text: (o['status'] ?? 'approved')
                                        .toString()
                                        .toUpperCase(),
                                    color: isPaid ? _success : _warn,
                                    bg: isPaid ? _successBg : _warnBg,
                                  ),
                                ),
                                DataCell(
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isPaid)
                                        const Padding(
                                          padding: EdgeInsets.only(right: 8),
                                          child: Text(
                                            'Vouchered',
                                            style: TextStyle(
                                              color: _success,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        )
                                      else
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(right: 6),
                                          child: ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: _navy,
                                              foregroundColor: Colors.white,
                                              elevation: 0,
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(8)),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 8),
                                            ),
                                            onPressed: () =>
                                                _showRecordExpenseDialog(
                                                    fromLpo: o),
                                            child: const Text('Pay Supplier',
                                                style: TextStyle(fontSize: 12)),
                                          ),
                                        ),
                                      IconButton(
                                        tooltip: 'Edit Purchase Order',
                                        icon: const Icon(Icons.edit_outlined,
                                            color: _teal),
                                        onPressed: () =>
                                            _showLpoDialog(existing: o),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete Purchase Order',
                                        icon: const Icon(Icons.delete_outline,
                                            color: _danger),
                                        onPressed: () => _deleteLpo(o),
                                      ),
                                    ],
                                  ),
                                ),
                              ]);
                            }).toList(),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, IconData icon, Color color,
      double screenWidth) {
    final cardWidth = ((screenWidth - 380) / 4).clamp(185.0, 290.0);
    return SizedBox(
      width: cardWidth,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.025), blurRadius: 12),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    title,
                    style: const TextStyle(fontSize: 11.5, color: _muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 650;

    final totalFeesCollected = _totalFeesCollected;
    final totalPayrollPaid = _totalPayrollPaid;
    final totalExpenses = _expenditures.fold<double>(
      0,
      (s, e) => s + ((e['amount'] as num?)?.toDouble() ?? 0),
    );
    final totalOutflow = totalPayrollPaid + totalExpenses;
    final netCashBalance = totalFeesCollected - totalOutflow;

    if (isPhone) {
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
            _buildPhoneHeader(
              totalFeesCollected: totalFeesCollected,
              totalExpenses: totalExpenses,
              totalPayrollPaid: totalPayrollPaid,
              netCashBalance: netCashBalance,
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12),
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
                dividerColor: Colors.transparent,
                labelStyle:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                tabs: [
                  Tab(text: 'Expenses (${_expenditures.length})'),
                  Tab(text: 'LPOs (${_orders.length})'),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildExpendituresTab(true),
                  _buildProcurementTab(true),
                ],
              ),
            ),
            _buildPhoneBottomBar(),
          ],
        ),
      );
    }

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
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _statCard(
                        'Total Fees Collected',
                        _formatUgx(totalFeesCollected),
                        Icons.trending_up,
                        _teal,
                        screenWidth,
                      ),
                      _statCard(
                        'Procurement & Expenses',
                        _formatUgx(totalExpenses),
                        Icons.shopping_cart_checkout,
                        _amber,
                        screenWidth,
                      ),
                      _statCard(
                        'Staff Payroll Paid',
                        _formatUgx(totalPayrollPaid),
                        Icons.badge_outlined,
                        _purple,
                        screenWidth,
                      ),
                      _statCard(
                        'Net Cashbook Balance',
                        _formatUgx(netCashBalance),
                        Icons.account_balance,
                        netCashBalance >= 0 ? _navy : _danger,
                        screenWidth,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilterChip(
                        avatar: Icon(
                          _showAllTerms
                              ? Icons.all_inclusive
                              : Icons.calendar_today,
                          size: 15,
                          color: _navy,
                        ),
                        label: Text(
                          _showAllTerms
                              ? 'Scope: All Terms (Cumulative)'
                              : 'Scope: $_termLabel',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        selected: _showAllTerms,
                        selectedColor: _tealBg,
                        onSelected: (v) => setState(() => _showAllTerms = v),
                      ),
                      Text(
                        _showAllTerms
                            ? 'Tap chip to restrict Cashbook & PDF to active term only'
                            : 'Tap chip to view all terms combined',
                        style: const TextStyle(fontSize: 11.5, color: _muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _border),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withValues(alpha: 0.025),
                            blurRadius: 10),
                      ],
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
                      labelStyle: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 13.5),
                      tabs: const [
                        Tab(
                            icon: Icon(Icons.receipt_long_rounded, size: 18),
                            text: 'Expenditure & Payment Vouchers'),
                        Tab(
                            icon: Icon(Icons.local_shipping_rounded, size: 18),
                            text: 'Procurement & Purchase Orders (LPO)'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildExpendituresTab(false),
                        _buildProcurementTab(false),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}