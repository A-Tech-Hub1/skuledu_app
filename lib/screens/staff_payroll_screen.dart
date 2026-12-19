import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/media_signature_helper.dart';
import '../utils/school_branding.dart';
import 'id_cards_screen.dart';
import 'teacher_detail_screen.dart';

class StaffPayrollScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  const StaffPayrollScreen({super.key, this.onDataChanged});

  @override
  State<StaffPayrollScreen> createState() => _StaffPayrollScreenState();
}

class _StaffPayrollScreenState extends State<StaffPayrollScreen>
    with SingleTickerProviderStateMixin {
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
  late final TabController _tabController;
  final _searchCtrl = TextEditingController();

  final ScrollController _dirVertCtrl = ScrollController();
  final ScrollController _dirHorizCtrl = ScrollController();
  final ScrollController _payVertCtrl = ScrollController();
  final ScrollController _payHorizCtrl = ScrollController();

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

  List<Map<String, dynamic>> _staffProfiles = List.empty();
  List<Map<String, dynamic>> _payrollRecords = List.empty();
  List<Map<String, dynamic>> _staffUsers = List.empty();

  String _schoolId = 'default_school';
  String _currentTermId = '';
  String _selectedCategoryFilter = 'all';
  bool _showMobileDirFilters = false;
  late String _selectedPayrollMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedPayrollMonth =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _tabController = TabController(length: 2, vsync: this);
    _loadStaffAndPayroll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    _dirVertCtrl.dispose();
    _dirHorizCtrl.dispose();
    _payVertCtrl.dispose();
    _payHorizCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStaffAndPayroll() async {
    final prefs = await SharedPreferences.getInstance();
    final branding = await SchoolBranding.load();
    final db = await LocalDatabase.instance.database;
    final schoolId = (prefs.getString('school_id') ?? '').trim();
    final hasSchool = schoolId.isNotEmpty;

    final profiles = await db.query(
      'staff_profiles',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'full_name ASC',
    );
    final payroll = await db.query(
      'staff_payroll',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'paid_at DESC',
    );
    final users = await db.query(
      'staff_users',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'full_name ASC',
    );
    final allTerms = await db.query(
      'terms',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
    );
    final currentTerms =
        allTerms.where((t) => (t['is_current'] ?? 0) == 1).toList();

    final termId = currentTerms.isNotEmpty
        ? currentTerms.first['id'].toString()
        : (allTerms.isNotEmpty ? allTerms.first['id'].toString() : '');

    if (!mounted) return;
    setState(() {
      _branding = branding;
      _schoolId = schoolId.isNotEmpty ? schoolId : 'default_school';
      _currentTermId = termId;
      _staffProfiles = profiles;
      _payrollRecords = payroll;
      _staffUsers = users;
    });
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

  String _generateNextStaffNo({int offset = 0}) {
    final existingNos = _staffProfiles
        .map((s) => (s['staff_no'] ?? '').toString().trim().toUpperCase())
        .toSet();
    final year = DateTime.now().year;
    int counter = _staffProfiles.length + 1 + offset;
    String candidate = 'STF/$year/${counter.toString().padLeft(3, '0')}';
    while (existingNos.contains(candidate.toUpperCase())) {
      counter++;
      candidate = 'STF/$year/${counter.toString().padLeft(3, '0')}';
    }
    return candidate;
  }

  String _formatUgx(double amount) {
    final str = amount.round().toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    return 'UGX ${str.replaceAllMapped(reg, (m) => '${m[1]},')}';
  }

  String _formatCompactUgx(double amount) {
    final str = amount.round().toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    return str.replaceAllMapped(reg, (m) => '${m[1]},');
  }

  double _computeNetSalaryOnly(Map<String, dynamic> staff) {
    final base = (staff['base_salary'] as num?)?.toDouble() ?? 0.0;
    final nssf = (staff['nssf_deduction'] as num?)?.toDouble() ?? 0.0;
    final paye = (staff['paye_deduction'] as num?)?.toDouble() ?? 0.0;
    final net = base - (nssf + paye);
    return net > 0 ? net : 0.0;
  }

  double _computeTotalPackage(Map<String, dynamic> staff) {
    final allow = (staff['allowances'] as num?)?.toDouble() ?? 0.0;
    return _computeNetSalaryOnly(staff) + allow;
  }

  String _initialsOf(String name) {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'ST';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String _prettyCategory(String raw) {
    switch (raw.toLowerCase()) {
      case 'teaching':
        return 'Teaching';
      case 'administration':
        return 'Admin';
      case 'non_teaching':
        return 'Support';
      default:
        return raw.toUpperCase();
    }
  }

  void _openTeacherDetail(Map<String, dynamic> teacher) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TeacherDetailScreen(
          teacher: teacher,
          initialMonth: _selectedPayrollMonth,
          onDataChanged: () {
            _loadStaffAndPayroll();
            widget.onDataChanged?.call();
          },
        ),
      ),
    ).then((_) => _loadStaffAndPayroll());
  }

  Future<void> _importFromSystemUsers() async {
    final db = await LocalDatabase.instance.database;
    int imported = 0;

    await db.transaction((txn) async {
      for (final u in _staffUsers) {
        final uid = u['id'].toString();
        final email = (u['email'] ?? '').toString().toLowerCase();
        final alreadyExists = _staffProfiles.any(
          (prof) =>
              prof['user_id'] == uid ||
              (email.isNotEmpty &&
                  (prof['email'] ?? '').toString().toLowerCase() == email),
        );
        if (alreadyExists) continue;

        final role = (u['role'] ?? 'teacher').toString().toLowerCase();
        final category = role == 'teacher' ? 'teaching' : 'administration';
        final roleTitle = role == 'dos'
            ? 'Director of Studies'
            : (role == 'bursar'
                ? 'School Bursar'
                : (role == 'headteacher'
                    ? 'Headteacher'
                    : (role == 'school_admin' || role == 'admin'
                        ? 'Administrator'
                        : 'Subject Teacher')));

        await txn.insert('staff_profiles', {
          'id': _uuid.v4(),
          'school_id': (u['school_id'] ?? _schoolId).toString(),
          'user_id': uid,
          'staff_no': _generateNextStaffNo(offset: imported),
          'full_name': u['full_name'] ?? 'Staff Member',
          'staff_category': category,
          'role_title': roleTitle,
          'department': category == 'administration' ? 'Administration' : 'Academics',
          'phone': u['phone'] ?? '',
          'email': email,
          'qualification': '',
          'nin': '',
          'teacher_reg_no': '',
          'emergency_contact': '',
          'photo_base64': '',
          'signature_base64': '',
          'contract_type': 'full_time',
          'base_salary': 0.0,
          'allowances': 0.0,
          'nssf_deduction': 0.0,
          'paye_deduction': 0.0,
          'payment_method': 'bank_transfer',
          'account_details': '',
          'status': 'active',
          'is_synced': 0,
          'updated_at': DateTime.now().toIso8601String(),
        });
        imported++;
      }
    });

    await _loadStaffAndPayroll();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          imported > 0
              ? 'Imported $imported staff members! Click any row or Edit to set their monthly salary.'
              : 'All system users are already in the Staff Directory.',
        ),
        backgroundColor: _teal,
      ),
    );
  }

  Future<void> _deleteStaffProfile(Map<String, dynamic> staff) async {
    final sid = staff['id'].toString();
    final fullName = (staff['full_name'] ?? 'Staff Member').toString();
    final linkedVouchers =
        _payrollRecords.where((r) => r['staff_id'].toString() == sid).length;

    if (linkedVouchers > 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Cannot delete $fullName because $linkedVouchers payroll voucher(s) exist. Edit profile and set Employment Status to "Left / Retired" instead.',
          ),
          backgroundColor: Colors.orange.shade800,
          duration: const Duration(seconds: 5),
        ),
      );
      return;
    }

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
                'Delete Staff Profile?',
                style: TextStyle(fontWeight: FontWeight.bold, color: _navy, fontSize: 16),
              ),
            ),
          ],
        ),
        content: Text(
          'Permanently remove "$fullName" (${staff['staff_no']}) from the Staff Directory?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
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
    await LocalDatabase.instance.queueDeletion('staff_profiles', sid);
    await db.delete('staff_profiles', where: 'id = ?', whereArgs: [sid]);
    await _loadStaffAndPayroll();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$fullName removed from Staff Directory.'),
        backgroundColor: Colors.red.shade700,
      ),
    );
  }

  Future<void> _batchPayUnpaidStaff(
    List<Map<String, dynamic>> activeStaff,
    List<Map<String, dynamic>> monthRecords,
  ) async {
    final unpaid = activeStaff.where((s) {
      final sid = s['id'].toString();
      final salaryPaid = monthRecords
          .where((r) =>
              r['staff_id'].toString() == sid &&
              (r['payment_type'] ?? 'salary') == 'salary')
          .fold<double>(
            0,
            (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0),
          );
      return (_computeNetSalaryOnly(s) - salaryPaid) > 0;
    }).toList();

    if (unpaid.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'All active staff basic salaries are already settled for this month.',
          ),
        ),
      );
      return;
    }

    double totalBatch = 0;
    for (final s in unpaid) {
      final sid = s['id'].toString();
      final salaryPaid = monthRecords
          .where((r) =>
              r['staff_id'].toString() == sid &&
              (r['payment_type'] ?? 'salary') == 'salary')
          .fold<double>(
            0,
            (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0),
          );
      totalBatch += (_computeNetSalaryOnly(s) - salaryPaid);
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          'Batch Salary Run ($_selectedPayrollMonth)',
          style: const TextStyle(fontWeight: FontWeight.bold, color: _navy, fontSize: 16),
        ),
        content: Text(
          'Disburse remaining basic salaries for ${unpaid.length} staff members totaling ${_formatUgx(totalBatch)}? (Allowances remain separate.)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm & Pay'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final prefs = await SharedPreferences.getInstance();
    final db = await LocalDatabase.instance.database;
    final paidBy = prefs.getString('user_id');
    final nowIso = DateTime.now().toIso8601String();
    int seq = _payrollRecords.length;

    await db.transaction((txn) async {
      for (final s in unpaid) {
        final sid = s['id'].toString();
        final salaryPaid = monthRecords
            .where((r) =>
                r['staff_id'].toString() == sid &&
                (r['payment_type'] ?? 'salary') == 'salary')
            .fold<double>(
              0,
              (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0),
            );
        final remSalary = _computeNetSalaryOnly(s) - salaryPaid;
        if (remSalary <= 0) continue;

        seq++;
        final shortTag =
            _uuid.v4().replaceAll('-', '').substring(0, 5).toUpperCase();
        final base = (s['base_salary'] as num?)?.toDouble() ?? 0.0;
        final ded = ((s['nssf_deduction'] as num?)?.toDouble() ?? 0.0) +
            ((s['paye_deduction'] as num?)?.toDouble() ?? 0.0);

        await txn.insert('staff_payroll', {
          'id': _uuid.v4(),
          'school_id': (s['school_id'] ?? _schoolId).toString(),
          'staff_id': sid,
          'term_id': _currentTermId,
          'payroll_month': _selectedPayrollMonth,
          'payment_type': 'salary',
          'voucher_number':
              'SAL-${DateTime.now().year}-${seq.toString().padLeft(4, '0')}-$shortTag',
          'base_salary': base,
          'allowances': 0.0,
          'deductions': ded,
          'net_paid': remSalary,
          'payment_method': (s['payment_method'] ?? 'bank_transfer').toString(),
          'transaction_reference': 'BATCH-$_selectedPayrollMonth',
          'notes': 'Batch monthly basic salary disbursement',
          'paid_by': paidBy,
          'paid_at': nowIso,
          'is_synced': 0,
          'updated_at': nowIso,
        });
      }
    });

    await _loadStaffAndPayroll();
    widget.onDataChanged?.call();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Batch salary run completed for ${unpaid.length} staff members!',
        ),
        backgroundColor: _teal,
      ),
    );
  }

  Future<void> _exportMonthlyPayrollCsv(
    List<Map<String, dynamic>> activeStaff,
    List<Map<String, dynamic>> monthRecords,
  ) async {
    try {
      final exportDir = await _resolveExportDirectory();

      final buffer = StringBuffer();
      buffer.writeln(
        'Staff ID,Full Name,Role,Payment Mode,Account / MoMo No.,Expected Salary (UGX),Salary Paid (UGX),Expected Allowance (UGX),Allowance Paid (UGX),Total Paid (UGX),Remaining Balance (UGX)',
      );

      for (final s in activeStaff) {
        final sid = s['id'].toString();
        final salExp = _computeNetSalaryOnly(s);
        final allowExp = (s['allowances'] as num?)?.toDouble() ?? 0.0;
        final staffPays =
            monthRecords.where((r) => r['staff_id'].toString() == sid).toList();
        final salPaid = staffPays
            .where((r) => (r['payment_type'] ?? 'salary') == 'salary')
            .fold<double>(
              0,
              (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0),
            );
        final allowPaid = staffPays
            .where((r) => (r['payment_type'] ?? 'salary') == 'allowance')
            .fold<double>(
              0,
              (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0),
            );
        final totalPaid = salPaid + allowPaid;
        final totalRem = ((salExp + allowExp) - totalPaid) > 0
            ? ((salExp + allowExp) - totalPaid)
            : 0.0;

        final row = [
          s['staff_no'] ?? '',
          s['full_name'] ?? '',
          s['role_title'] ?? '',
          (s['payment_method'] ?? '').toString().toUpperCase(),
          s['account_details'] ?? '',
          salExp.round(),
          salPaid.round(),
          allowExp.round(),
          allowPaid.round(),
          totalPaid.round(),
          totalRem.round(),
        ].map((v) => '"${v.toString().replaceAll('"', '""')}"').join(',');
        buffer.writeln(row);
      }

      final cleanSchool =
          _branding.schoolName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final filePath =
          p.join(exportDir.path, '${cleanSchool}_Payroll_$_selectedPayrollMonth.csv');
      await File(filePath).writeAsString(buffer.toString());

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Payroll schedule exported to: $filePath'),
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
        SnackBar(content: Text('Export error: $e'), backgroundColor: Colors.red),
      );
    }
  }

  Widget _responsivePair(bool isPhone, Widget first, Widget second) {
    if (isPhone) {
      return Column(
        children: [
          first,
          const SizedBox(height: 12),
          second,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: 10),
        Expanded(child: second),
      ],
    );
  }

  Future<void> _showStaffFormDialog({Map<String, dynamic>? existing}) async {
    final formKey = GlobalKey<FormState>();
    final staffNoCtrl = TextEditingController(
      text: existing?['staff_no']?.toString() ?? _generateNextStaffNo(),
    );
    final nameCtrl =
        TextEditingController(text: existing?['full_name']?.toString() ?? '');
    final roleTitleCtrl = TextEditingController(
      text: existing?['role_title']?.toString() ?? 'Subject Teacher',
    );
    final deptCtrl = TextEditingController(
      text: existing?['department']?.toString() ?? '',
    );
    final phoneCtrl =
        TextEditingController(text: existing?['phone']?.toString() ?? '');
    final emailCtrl =
        TextEditingController(text: existing?['email']?.toString() ?? '');
    final qualCtrl = TextEditingController(
      text: existing?['qualification']?.toString() ?? '',
    );
    final ninCtrl = TextEditingController(
      text: existing?['nin']?.toString() ?? '',
    );
    final regNoCtrl = TextEditingController(
      text: existing?['teacher_reg_no']?.toString() ?? '',
    );
    final emergencyCtrl = TextEditingController(
      text: existing?['emergency_contact']?.toString() ?? '',
    );
    final baseCtrl = TextEditingController(
      text: existing != null
          ? ((existing['base_salary'] as num?)?.toStringAsFixed(0) ?? '0')
          : '',
    );
    final allowCtrl = TextEditingController(
      text: existing != null
          ? ((existing['allowances'] as num?)?.toStringAsFixed(0) ?? '0')
          : '0',
    );
    final nssfCtrl = TextEditingController(
      text: existing != null
          ? ((existing['nssf_deduction'] as num?)?.toStringAsFixed(0) ?? '0')
          : '0',
    );
    final payeCtrl = TextEditingController(
      text: existing != null
          ? ((existing['paye_deduction'] as num?)?.toStringAsFixed(0) ?? '0')
          : '0',
    );
    final accountCtrl = TextEditingController(
      text: existing?['account_details']?.toString() ?? '',
    );

    const validCategories = ['teaching', 'administration', 'non_teaching'];
    const validContracts = ['full_time', 'part_time', 'contract'];
    const validMethods = ['bank_transfer', 'mtn_momo', 'airtel_money', 'cash'];
    const validStatuses = ['active', 'on_leave', 'left'];

    final rawCat = (existing?['staff_category'] ?? 'teaching').toString();
    final rawContract = (existing?['contract_type'] ?? 'full_time').toString();
    final rawMethod = (existing?['payment_method'] ?? 'bank_transfer').toString();
    final rawStatus = (existing?['status'] ?? 'active').toString();

    String category = validCategories.contains(rawCat) ? rawCat : 'teaching';
    String contractType =
        validContracts.contains(rawContract) ? rawContract : 'full_time';
    String paymentMethod =
        validMethods.contains(rawMethod) ? rawMethod : 'bank_transfer';
    String status = validStatuses.contains(rawStatus) ? rawStatus : 'active';
    String photoBase64 = (existing?['photo_base64'] ?? '').toString();
    String signatureBase64 = (existing?['signature_base64'] ?? '').toString();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final size = MediaQuery.sizeOf(context);
          final isPhone = size.width < 650;
          final dialogW = isPhone ? (size.width - 24).clamp(290.0, 560.0) : 580.0;
          final photoBytes = MediaSignatureHelper.decodeBase64Safe(photoBase64);
          final sigBytes =
              MediaSignatureHelper.decodeBase64Safe(signatureBase64);

          final previewBase = double.tryParse(baseCtrl.text.trim()) ?? 0.0;
          final previewAllow = double.tryParse(allowCtrl.text.trim()) ?? 0.0;
          final previewNssf = double.tryParse(nssfCtrl.text.trim()) ?? 0.0;
          final previewPaye = double.tryParse(payeCtrl.text.trim()) ?? 0.0;
          final previewNetSal =
              (previewBase - (previewNssf + previewPaye)).clamp(0.0, double.infinity);
          final previewTotal = previewNetSal + previewAllow;

          Widget photoBox = Column(
            children: [
              Container(
                width: 68,
                height: 82,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: photoBytes != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: Image.memory(photoBytes, fit: BoxFit.cover),
                      )
                    : const Center(
                        child: Icon(
                          Icons.person_outline_rounded,
                          size: 30,
                          color: Colors.grey,
                        ),
                      ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                    ),
                    onPressed: () async {
                      final encoded = await MediaSignatureHelper
                          .pickAndEncodePassportPhotoBase64();
                      if (encoded != null) {
                        setDialogState(() => photoBase64 = encoded);
                      }
                    },
                    child: Text(
                      photoBytes == null ? 'Photo' : 'Change',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                  if (photoBytes != null)
                    IconButton(
                      constraints: const BoxConstraints(),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: Colors.redAccent,
                      ),
                      onPressed: () => setDialogState(() => photoBase64 = ''),
                    ),
                ],
              ),
            ],
          );

          Widget signatureBox = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ID Card Photo & Signature',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                height: 50,
                width: double.infinity,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: sigBytes != null
                    ? Padding(
                        padding: const EdgeInsets.all(4),
                        child: Image.memory(sigBytes, fit: BoxFit.contain),
                      )
                    : Text(
                        'No signature uploaded/drawn',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade500,
                        ),
                      ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: () async {
                      final encoded = await MediaSignatureHelper
                          .showSignaturePadDialog(
                        context,
                        title: 'Capture Staff Signature',
                      );
                      if (encoded != null) {
                        setDialogState(() => signatureBase64 = encoded);
                      }
                    },
                    icon: const Icon(Icons.draw_rounded, size: 14),
                    label: const Text('Draw Sig', style: TextStyle(fontSize: 11.5)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: () async {
                      final encoded = await MediaSignatureHelper
                          .pickAndEncodeSignatureBase64();
                      if (encoded != null) {
                        setDialogState(() => signatureBase64 = encoded);
                      }
                    },
                    icon: const Icon(Icons.upload_rounded, size: 14),
                    label: const Text('Upload Sig', style: TextStyle(fontSize: 11.5)),
                  ),
                  if (sigBytes != null)
                    TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size(0, 30)),
                      onPressed: () => setDialogState(() => signatureBase64 = ''),
                      child: const Text(
                        'Clear',
                        style: TextStyle(fontSize: 11.5, color: Colors.redAccent),
                      ),
                    ),
                ],
              ),
            ],
          );

          return Dialog(
            insetPadding: EdgeInsets.symmetric(horizontal: isPhone ? 12 : 24, vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: dialogW,
                maxHeight: size.height * 0.9,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 10, 10),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: _teal.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.badge_outlined, color: _teal, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                existing == null
                                    ? 'Register Staff Member'
                                    : 'Edit Staff Profile & Salary',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: _navy,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                existing == null
                                    ? 'Profile, ID photo, signature & payroll'
                                    : (existing['staff_no'] ?? '').toString(),
                                style: const TextStyle(fontSize: 11.5, color: _muted),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, color: _muted),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(18),
                      child: Form(
                        key: formKey,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Photo + Personal Signature Card for Staff ID Card
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _border),
                              ),
                              child: isPhone
                                  ? Column(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        photoBox,
                                        const Divider(height: 16),
                                        SizedBox(width: double.infinity, child: signatureBox),
                                      ],
                                    )
                                  : Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        photoBox,
                                        const SizedBox(width: 14),
                                        Expanded(child: signatureBox),
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 14),
                            _responsivePair(
                              isPhone,
                              TextFormField(
                                controller: staffNoCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Staff ID *',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? 'Required' : null,
                              ),
                              TextFormField(
                                controller: nameCtrl,
                                textCapitalization: TextCapitalization.words,
                                decoration: const InputDecoration(
                                  labelText: 'Full Name *',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? 'Required' : null,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              DropdownButtonFormField<String>(
                                key: ValueKey('stf_cat_$category'),
                                initialValue: category,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Staff Category *',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'teaching', child: Text('Teaching Staff')),
                                  DropdownMenuItem(value: 'administration', child: Text('Administration')),
                                  DropdownMenuItem(value: 'non_teaching', child: Text('Support / Non-Teaching')),
                                ],
                                onChanged: (v) => setDialogState(() => category = v!),
                              ),
                              TextFormField(
                                controller: roleTitleCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Role / Subjects Taught *',
                                  hintText: 'e.g. Math & Physics Teacher',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? 'Required' : null,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              TextFormField(
                                controller: deptCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Department (on ID Card)',
                                  hintText: 'e.g. Sciences, Accounts',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                              TextFormField(
                                controller: qualCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Qualification',
                                  hintText: 'e.g. B.Sc. Ed / Diploma',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              TextFormField(
                                controller: ninCtrl,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  labelText: 'National ID (NIN)',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                              TextFormField(
                                controller: regNoCtrl,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(
                                  labelText: 'MoES / Teacher Reg No.',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              TextFormField(
                                controller: phoneCtrl,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                  labelText: 'Phone Number',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                              TextFormField(
                                controller: emailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                decoration: const InputDecoration(
                                  labelText: 'Email Address',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: emergencyCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Emergency / Next-of-Kin (Back of ID)',
                                hintText: 'Name & Phone Number',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              DropdownButtonFormField<String>(
                                key: ValueKey('stf_con_$contractType'),
                                initialValue: contractType,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Contract Type',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'full_time', child: Text('Full-Time')),
                                  DropdownMenuItem(value: 'part_time', child: Text('Part-Time')),
                                  DropdownMenuItem(value: 'contract', child: Text('Fixed Contract')),
                                ],
                                onChanged: (v) => setDialogState(() => contractType = v!),
                              ),
                              DropdownButtonFormField<String>(
                                key: ValueKey('stf_stat_$status'),
                                initialValue: status,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Employment Status',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'active', child: Text('Active')),
                                  DropdownMenuItem(value: 'on_leave', child: Text('On Leave')),
                                  DropdownMenuItem(value: 'left', child: Text('Left / Retired')),
                                ],
                                onChanged: (v) => setDialogState(() => status = v!),
                              ),
                            ),
                            const Divider(height: 24),
                            const Text(
                              'Monthly Salary & Allowance Package (UGX)',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: _navy,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              decoration: BoxDecoration(
                                color: _surface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _border),
                              ),
                              child: Row(
                                children: [
                                  _miniAmountCell('NET SALARY', _formatCompactUgx(previewNetSal), _navy),
                                  _miniAmountCell('ALLOWANCE', _formatCompactUgx(previewAllow), _purple, align: CrossAxisAlignment.center),
                                  _miniAmountCell('TOTAL PKG', _formatCompactUgx(previewTotal), _teal, align: CrossAxisAlignment.end),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              TextFormField(
                                controller: baseCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                onChanged: (_) => setDialogState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Basic Salary (UGX) *',
                                  prefixText: 'UGX ',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                validator: (v) => (double.tryParse(v ?? '') == null)
                                    ? 'Enter amount'
                                    : null,
                              ),
                              TextFormField(
                                controller: allowCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                onChanged: (_) => setDialogState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Monthly Allowance (UGX)',
                                  prefixText: 'UGX ',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              TextFormField(
                                controller: nssfCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                onChanged: (_) => setDialogState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'NSSF Deduction (UGX)',
                                  prefixText: 'UGX ',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                              TextFormField(
                                controller: payeCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                onChanged: (_) => setDialogState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'PAYE / Advance (UGX)',
                                  prefixText: 'UGX ',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _responsivePair(
                              isPhone,
                              DropdownButtonFormField<String>(
                                key: ValueKey('stf_pay_$paymentMethod'),
                                initialValue: paymentMethod,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Salary Payment Mode',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'bank_transfer', child: Text('Bank Transfer')),
                                  DropdownMenuItem(value: 'mtn_momo', child: Text('MTN Mobile Money')),
                                  DropdownMenuItem(value: 'airtel_money', child: Text('Airtel Money')),
                                  DropdownMenuItem(value: 'cash', child: Text('Cash Voucher')),
                                ],
                                onChanged: (v) => setDialogState(() => paymentMethod = v!),
                              ),
                              TextFormField(
                                controller: accountCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Bank A/C or MoMo No.',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _teal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          ),
                          icon: const Icon(Icons.save_outlined, size: 18),
                          label: Text(existing == null ? 'Save Staff' : 'Update'),
                          onPressed: () async {
                            if (!formKey.currentState!.validate()) return;
                            final db = await LocalDatabase.instance.database;
                            final nowIso = DateTime.now().toIso8601String();
                            final cleanName = nameCtrl.text.trim();
                            final cleanPhone = phoneCtrl.text.trim();
                            final linkedUserId =
                                (existing?['user_id'] ?? '').toString().trim();

                            await db.insert(
                              'staff_profiles',
                              {
                                'id': existing?['id'] ?? _uuid.v4(),
                                'school_id': existing?['school_id'] ?? _schoolId,
                                'user_id': existing?['user_id'],
                                'staff_no': staffNoCtrl.text.trim(),
                                'full_name': cleanName,
                                'staff_category': category,
                                'role_title': roleTitleCtrl.text.trim(),
                                'department': deptCtrl.text.trim(),
                                'phone': cleanPhone,
                                'email': emailCtrl.text.trim().toLowerCase(),
                                'qualification': qualCtrl.text.trim(),
                                'nin': ninCtrl.text.trim().toUpperCase(),
                                'teacher_reg_no': regNoCtrl.text.trim().toUpperCase(),
                                'emergency_contact': emergencyCtrl.text.trim(),
                                'photo_base64': photoBase64,
                                'signature_base64': signatureBase64,
                                'contract_type': contractType,
                                'base_salary': double.tryParse(baseCtrl.text.trim()) ?? 0.0,
                                'allowances': double.tryParse(allowCtrl.text.trim()) ?? 0.0,
                                'nssf_deduction': double.tryParse(nssfCtrl.text.trim()) ?? 0.0,
                                'paye_deduction': double.tryParse(payeCtrl.text.trim()) ?? 0.0,
                                'payment_method': paymentMethod,
                                'account_details': accountCtrl.text.trim(),
                                'status': status,
                                'is_synced': 0,
                                'updated_at': nowIso,
                              },
                              conflictAlgorithm: ConflictAlgorithm.replace,
                            );

                            if (linkedUserId.isNotEmpty) {
                              await db.update(
                                'staff_users',
                                {
                                  'full_name': cleanName,
                                  'phone': cleanPhone,
                                  'is_synced': 0,
                                  'updated_at': nowIso,
                                },
                                where: 'id = ?',
                                whereArgs: [linkedUserId],
                              );
                            }

                            if (!ctx.mounted) return;
                            Navigator.pop(ctx);
                            await _loadStaffAndPayroll();
                            widget.onDataChanged?.call();

                            if (!ctx.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  existing == null
                                      ? 'Teacher / Staff registered!'
                                      : 'Teacher / Staff profile updated!',
                                ),
                                backgroundColor: _teal,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    staffNoCtrl.dispose();
    nameCtrl.dispose();
    roleTitleCtrl.dispose();
    deptCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();
    qualCtrl.dispose();
    ninCtrl.dispose();
    regNoCtrl.dispose();
    emergencyCtrl.dispose();
    baseCtrl.dispose();
    allowCtrl.dispose();
    nssfCtrl.dispose();
    payeCtrl.dispose();
    accountCtrl.dispose();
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

  Widget _miniAmountCell(
    String label,
    String amount,
    Color color, {
    CrossAxisAlignment align = CrossAxisAlignment.start,
  }) {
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

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 650;

    final activeStaff =
        _staffProfiles.where((s) => (s['status'] ?? 'active') == 'active').toList();
    double monthlyTotalPackage = 0;
    for (final s in activeStaff) {
      monthlyTotalPackage += _computeTotalPackage(s);
    }

    final monthRecords = _payrollRecords
        .where((r) => r['payroll_month'] == _selectedPayrollMonth)
        .toList();
    final monthPaidTotal = monthRecords.fold<double>(
      0,
      (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0),
    );
    final monthRemaining = (monthlyTotalPackage - monthPaidTotal) > 0
        ? (monthlyTotalPackage - monthPaidTotal)
        : 0.0;
    final paidRatio = monthlyTotalPackage > 0
        ? (monthPaidTotal / monthlyTotalPackage).clamp(0.0, 1.0)
        : 0.0;
    final paidPct = (paidRatio * 100).round();

    return Padding(
      padding: EdgeInsets.fromLTRB(isPhone ? 12 : 22, isPhone ? 10 : 18, isPhone ? 12 : 22, isPhone ? 8 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isPhone)
            _buildMobileSummary(activeStaff.length, monthlyTotalPackage, monthPaidTotal, monthRemaining, paidRatio, paidPct)
          else
            _buildDesktopSummary(activeStaff.length, monthlyTotalPackage, monthPaidTotal, paidRatio, paidPct),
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
              labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: isPhone ? 12.5 : 13.5),
              unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: isPhone ? 12.5 : 13.5),
              tabs: isPhone
                  ? [
                      Tab(
                        icon: const Icon(Icons.people_alt_rounded, size: 17),
                        text: 'Directory (${_staffProfiles.length})',
                        iconMargin: const EdgeInsets.only(bottom: 2),
                      ),
                      Tab(
                        icon: const Icon(Icons.payments_rounded, size: 17),
                        text: 'Payroll ($_selectedPayrollMonth)',
                        iconMargin: const EdgeInsets.only(bottom: 2),
                      ),
                    ]
                  : [
                      Tab(
                        icon: const Icon(Icons.people_alt_rounded, size: 18),
                        text: 'Teachers & Staff Directory (${_staffProfiles.length})',
                      ),
                      const Tab(
                        icon: Icon(Icons.payments_rounded, size: 18),
                        text: 'Monthly Salary & Allowance Ledger',
                      ),
                    ],
            ),
          ),
          SizedBox(height: isPhone ? 10 : 14),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildDirectoryTab(isPhone),
                _buildPayrollTab(isPhone, activeStaff, monthRecords),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileSummary(
    int activeCount,
    double totalPkg,
    double paidTotal,
    double remaining,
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
                  'Payroll • $_selectedPayrollMonth',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _teal.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '$pct% Disbursed',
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
                    Text('Paid This Month', style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.7))),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formatUgx(paidTotal),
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
                    Text('Remaining', style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.7))),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _formatUgx(remaining),
                        style: TextStyle(
                          color: remaining > 0 ? const Color(0xFFFCA5A5) : const Color(0xFF86EFAC),
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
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
            '$activeCount active staff  •  Monthly package: ${_formatUgx(totalPkg)}',
            style: TextStyle(fontSize: 10.5, color: Colors.white.withValues(alpha: 0.72)),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopSummary(
    int activeCount,
    double totalPkg,
    double paidTotal,
    double ratio,
    int pct,
  ) {
    return Row(
      children: [
        Expanded(
          child: _statCard(
            title: 'Active Teachers & Staff',
            value: '$activeCount',
            subtitle: '${_staffProfiles.length} total registered',
            icon: Icons.badge_rounded,
            color: _navy,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _statCard(
            title: 'Total Monthly Package',
            value: _formatUgx(totalPkg),
            subtitle: 'Net salary + allowances',
            icon: Icons.account_balance_wallet,
            color: _purple,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _statCard(
            title: 'Paid ($_selectedPayrollMonth • $pct%)',
            value: _formatUgx(paidTotal),
            icon: Icons.check_circle_outline,
            color: _teal,
            progress: ratio,
          ),
        ),
      ],
    );
  }

  Widget _buildDirectoryTab(bool isPhone) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _staffProfiles.where((s) {
      if (_selectedCategoryFilter != 'all' &&
          s['staff_category'] != _selectedCategoryFilter) {
        return false;
      }
      final name = (s['full_name'] ?? '').toString().toLowerCase();
      final id = (s['staff_no'] ?? '').toString().toLowerCase();
      final role = (s['role_title'] ?? '').toString().toLowerCase();
      return q.isEmpty || name.contains(q) || id.contains(q) || role.contains(q);
    }).toList();

    if (isPhone) {
      final hasFilter = _selectedCategoryFilter != 'all';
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
                          hintText: 'Search name, ID or role...',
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
                        tooltip: 'Filter Department',
                        onPressed: () => setState(() => _showMobileDirFilters = !_showMobileDirFilters),
                        icon: Icon(
                          _showMobileDirFilters ? Icons.filter_alt : Icons.filter_alt_outlined,
                          color: hasFilter ? _teal : _navy,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_showMobileDirFilters || hasFilter) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey('mob_dir_cat_$_selectedCategoryFilter'),
                    initialValue: _selectedCategoryFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Department',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All Staff')),
                      DropdownMenuItem(value: 'teaching', child: Text('Teaching Staff')),
                      DropdownMenuItem(value: 'administration', child: Text('Administration')),
                      DropdownMenuItem(value: 'non_teaching', child: Text('Support Staff')),
                    ],
                    onChanged: (v) => setState(() => _selectedCategoryFilter = v!),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _navy,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const IdCardsScreen(initialIsStaff: true),
                            ),
                          );
                        },
                        icon: const Icon(Icons.badge_outlined, size: 15),
                        label: const Text('ID Cards', style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onPressed: _importFromSystemUsers,
                        icon: const Icon(Icons.sync_alt, size: 15),
                        label: const Text('Import', style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _teal,
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        onPressed: () => _showStaffFormDialog(),
                        icon: const Icon(Icons.person_add_alt_1, size: 15),
                        label: const Text('Add Staff', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              'Showing ${filtered.length} staff member${filtered.length == 1 ? '' : 's'}',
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
                Icons.people_outline,
                'No staff profiles found',
                'Tap "Add Staff" or "Import" to bring in login accounts.',
              ),
            )
          else
            ...filtered.map((s) => _buildMobileStaffCard(s)),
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
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Search teacher / staff name or ID...',
                    prefixIcon: Icon(Icons.search),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 185,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('dir_cat_$_selectedCategoryFilter'),
                  initialValue: _selectedCategoryFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Department',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Staff')),
                    DropdownMenuItem(value: 'teaching', child: Text('Teaching Staff')),
                    DropdownMenuItem(value: 'administration', child: Text('Administration')),
                    DropdownMenuItem(value: 'non_teaching', child: Text('Support Staff')),
                  ],
                  onChanged: (v) => setState(() => _selectedCategoryFilter = v!),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _navy,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const IdCardsScreen(initialIsStaff: true),
                    ),
                  );
                },
                icon: const Icon(Icons.badge_outlined, size: 18),
                label: const Text('Staff ID Cards'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                onPressed: _importFromSystemUsers,
                icon: const Icon(Icons.sync_alt, size: 18),
                label: const Text('Import From Logins'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
                onPressed: () => _showStaffFormDialog(),
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('Add Teacher / Staff'),
              ),
            ],
          ),
          const Divider(height: 22),
          Expanded(
            child: filtered.isEmpty
                ? _emptyState(
                    Icons.people_outline,
                    'No staff profiles added yet',
                    'Click "Add Teacher / Staff" or "Import From Logins".',
                  )
                : Scrollbar(
                    controller: _dirHorizCtrl,
                    thumbVisibility: true,
                    trackVisibility: true,
                    child: SingleChildScrollView(
                      controller: _dirHorizCtrl,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Scrollbar(
                        controller: _dirVertCtrl,
                        thumbVisibility: true,
                        trackVisibility: true,
                        notificationPredicate: (n) => n.depth == 1,
                        child: SingleChildScrollView(
                          controller: _dirVertCtrl,
                          child: DataTable(
                            showCheckboxColumn: false,
                            headingRowColor: WidgetStateProperty.all(_surface),
                            columns: const [
                              DataColumn(label: Text('Staff ID', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Full Name', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Role / Subjects', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Basic Salary', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Allowance', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Total Package', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Actions', style: TextStyle(fontWeight: FontWeight.bold))),
                            ],
                            rows: filtered.map((s) {
                              final sal = _computeNetSalaryOnly(s);
                              final allow = (s['allowances'] as num?)?.toDouble() ?? 0.0;
                              final total = _computeTotalPackage(s);
                              final fullName = (s['full_name'] ?? '-').toString();
                              final photoBytes = MediaSignatureHelper.decodeBase64Safe(
                                s['photo_base64']?.toString(),
                              );
                              final hasSig = MediaSignatureHelper.decodeBase64Safe(
                                    s['signature_base64']?.toString(),
                                  ) !=
                                  null;

                              return DataRow(
                                onSelectChanged: (_) => _openTeacherDetail(s),
                                cells: [
                                  DataCell(Text((s['staff_no'] ?? '-').toString())),
                                  DataCell(
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CircleAvatar(
                                          radius: 14,
                                          backgroundColor: _navy.withValues(alpha: 0.1),
                                          backgroundImage: photoBytes != null ? MemoryImage(photoBytes) : null,
                                          child: photoBytes == null
                                              ? Text(
                                                  _initialsOf(fullName),
                                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: _navy),
                                                )
                                              : null,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          fullName,
                                          style: const TextStyle(fontWeight: FontWeight.bold, color: _navy),
                                        ),
                                        if (hasSig) ...[
                                          const SizedBox(width: 6),
                                          const Tooltip(
                                            message: 'Signature uploaded',
                                            child: Icon(Icons.draw_rounded, size: 14, color: _teal),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  DataCell(
                                    Text('${s['role_title']} (${(s['staff_category'] ?? '').toString().toUpperCase()})'),
                                  ),
                                  DataCell(Text(_formatUgx(sal))),
                                  DataCell(
                                    Text(
                                      _formatUgx(allow),
                                      style: const TextStyle(color: _purple, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      _formatUgx(total),
                                      style: const TextStyle(fontWeight: FontWeight.bold, color: _teal),
                                    ),
                                  ),
                                  DataCell(
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          ),
                                          onPressed: () => _showStaffFormDialog(existing: s),
                                          icon: const Icon(Icons.edit_outlined, size: 15),
                                          label: const Text('Edit', style: TextStyle(fontSize: 12)),
                                        ),
                                        const SizedBox(width: 8),
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: _navy,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                          ),
                                          onPressed: () => _openTeacherDetail(s),
                                          icon: const Icon(Icons.open_in_new, size: 14),
                                          label: const Text('Manage & Pay', style: TextStyle(fontSize: 12)),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete Staff Profile',
                                          icon: Icon(Icons.delete_outline, color: Colors.red.shade700, size: 19),
                                          onPressed: () => _deleteStaffProfile(s),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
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

  Widget _buildMobileStaffCard(Map<String, dynamic> s) {
    final sal = _computeNetSalaryOnly(s);
    final allow = (s['allowances'] as num?)?.toDouble() ?? 0.0;
    final total = _computeTotalPackage(s);
    final fullName = (s['full_name'] ?? '-').toString();
    final staffNo = (s['staff_no'] ?? '-').toString();
    final roleTitle = (s['role_title'] ?? '-').toString();
    final cat = _prettyCategory((s['staff_category'] ?? 'teaching').toString());
    final status = (s['status'] ?? 'active').toString();
    final photoBytes = MediaSignatureHelper.decodeBase64Safe(s['photo_base64']?.toString());
    final hasSig = MediaSignatureHelper.decodeBase64Safe(s['signature_base64']?.toString()) != null;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openTeacherDetail(s),
      child: Container(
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
                CircleAvatar(
                  radius: 21,
                  backgroundColor: _navy.withValues(alpha: 0.1),
                  backgroundImage: photoBytes != null ? MemoryImage(photoBytes) : null,
                  child: photoBytes == null
                      ? Text(
                          _initialsOf(fullName),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: _navy),
                        )
                      : null,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              fullName,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: _navy),
                            ),
                          ),
                          if (hasSig)
                            const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(Icons.draw_rounded, size: 14, color: _teal),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$roleTitle  •  $staffNo',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11.5, color: _muted),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          _tag(cat, _navy, _surface),
                          if (status == 'on_leave')
                            _tag('On Leave', _warn, _warnBg)
                          else if (status == 'left')
                            _tag('Left / Retired', _danger, _dangerBg),
                        ],
                      ),
                    ],
                  ),
                ),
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
                  _miniAmountCell('NET SALARY', _formatCompactUgx(sal), _navy),
                  _miniAmountCell('ALLOWANCE', _formatCompactUgx(allow), _purple, align: CrossAxisAlignment.center),
                  _miniAmountCell('PACKAGE', _formatCompactUgx(total), _teal, align: CrossAxisAlignment.end),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: () => _showStaffFormDialog(existing: s),
                  icon: const Icon(Icons.edit_outlined, size: 15),
                  label: const Text('Edit', style: TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                    onPressed: () => _openTeacherDetail(s),
                    icon: const Icon(Icons.payments_outlined, size: 15),
                    label: const Text('Manage & Pay', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Delete Staff Profile',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _deleteStaffProfile(s),
                  icon: Icon(Icons.delete_outline, color: Colors.red.shade600, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPayrollTab(
    bool isPhone,
    List<Map<String, dynamic>> activeStaff,
    List<Map<String, dynamic>> monthRecords,
  ) {
    final now = DateTime.now();
    final monthSet = <String>{
      for (int i = 0; i < 12; i++)
        '${now.year}-${(i + 1).toString().padLeft(2, '0')}',
      _selectedPayrollMonth,
      for (final r in _payrollRecords)
        if ((r['payroll_month'] ?? '').toString().trim().isNotEmpty)
          r['payroll_month'].toString().trim(),
    };
    final monthOptions = monthSet.toList()..sort();

    final safeMonth = monthOptions.contains(_selectedPayrollMonth)
        ? _selectedPayrollMonth
        : monthOptions.first;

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
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('mob_pay_month_$safeMonth'),
                        initialValue: safeMonth,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Payroll Month',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: monthOptions
                            .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                            .toList(),
                        onChanged: (v) => setState(() => _selectedPayrollMonth = v!),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                      onPressed: activeStaff.isEmpty
                          ? null
                          : () => _exportMonthlyPayrollCsv(activeStaff, monthRecords),
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: const Text('CSV', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: activeStaff.isEmpty
                        ? null
                        : () => _batchPayUnpaidStaff(activeStaff, monthRecords),
                    icon: const Icon(Icons.done_all_rounded, size: 17),
                    label: const Text('Batch Pay Basic Salaries', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (activeStaff.isEmpty)
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: _emptyState(
                Icons.badge_outlined,
                'No active staff yet',
                'Add active teachers/staff in the Directory tab first.',
              ),
            )
          else
            ...activeStaff.map((s) => _buildMobilePayrollCard(s, monthRecords)),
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
            spacing: 14,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('pay_month_$safeMonth'),
                  initialValue: safeMonth,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Payroll Month',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: monthOptions
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedPayrollMonth = v!),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                ),
                onPressed: activeStaff.isEmpty
                    ? null
                    : () => _exportMonthlyPayrollCsv(activeStaff, monthRecords),
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Export Payroll CSV'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                ),
                onPressed: activeStaff.isEmpty
                    ? null
                    : () => _batchPayUnpaidStaff(activeStaff, monthRecords),
                icon: const Icon(Icons.done_all_rounded, size: 18),
                label: const Text('Batch Pay Basic Salaries'),
              ),
            ],
          ),
          const Divider(height: 22),
          Expanded(
            child: activeStaff.isEmpty
                ? _emptyState(
                    Icons.badge_outlined,
                    'No active staff yet',
                    'Add active teachers/staff in the Directory tab first.',
                  )
                : Scrollbar(
                    controller: _payHorizCtrl,
                    thumbVisibility: true,
                    trackVisibility: true,
                    child: SingleChildScrollView(
                      controller: _payHorizCtrl,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Scrollbar(
                        controller: _payVertCtrl,
                        thumbVisibility: true,
                        trackVisibility: true,
                        notificationPredicate: (n) => n.depth == 1,
                        child: SingleChildScrollView(
                          controller: _payVertCtrl,
                          child: DataTable(
                            showCheckboxColumn: false,
                            headingRowColor: WidgetStateProperty.all(_surface),
                            columns: const [
                              DataColumn(label: Text('Teacher / Staff Name', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Salary (Paid / Expected)', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Allowance (Paid / Expected)', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Total Paid', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Remaining Balance', style: TextStyle(fontWeight: FontWeight.bold))),
                              DataColumn(label: Text('Details & Pay', style: TextStyle(fontWeight: FontWeight.bold))),
                            ],
                            rows: activeStaff.map((s) {
                              final sid = s['id'].toString();
                              final salExp = _computeNetSalaryOnly(s);
                              final allowExp = (s['allowances'] as num?)?.toDouble() ?? 0.0;
                              final totalExp = salExp + allowExp;

                              final staffPays = monthRecords
                                  .where((r) => r['staff_id'].toString() == sid)
                                  .toList();
                              final salPaid = staffPays
                                  .where((r) => (r['payment_type'] ?? 'salary') == 'salary')
                                  .fold<double>(0, (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0));
                              final allowPaid = staffPays
                                  .where((r) => (r['payment_type'] ?? 'salary') == 'allowance')
                                  .fold<double>(0, (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0));

                              final totalPaid = salPaid + allowPaid;
                              final remaining = (totalExp - totalPaid) > 0 ? (totalExp - totalPaid) : 0.0;

                              return DataRow(
                                onSelectChanged: (_) => _openTeacherDetail(s),
                                cells: [
                                  DataCell(
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text((s['full_name'] ?? '-').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
                                        Text((s['role_title'] ?? '-').toString(), style: const TextStyle(fontSize: 11, color: _muted)),
                                      ],
                                    ),
                                  ),
                                  DataCell(Text('${_formatUgx(salPaid)} / ${_formatUgx(salExp)}')),
                                  DataCell(
                                    Text(
                                      '${_formatUgx(allowPaid)} / ${_formatUgx(allowExp)}',
                                      style: const TextStyle(color: _purple, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      _formatUgx(totalPaid),
                                      style: const TextStyle(fontWeight: FontWeight.bold, color: _teal),
                                    ),
                                  ),
                                  DataCell(
                                    Text(
                                      _formatUgx(remaining),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: remaining > 0 ? _danger : _success,
                                      ),
                                    ),
                                  ),
                                  DataCell(
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: _navy,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                      ),
                                      onPressed: () => _openTeacherDetail(s),
                                      icon: const Icon(Icons.payments_outlined, size: 15),
                                      label: const Text('Open & Pay', style: TextStyle(fontSize: 12)),
                                    ),
                                  ),
                                ],
                              );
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

  Widget _buildMobilePayrollCard(
    Map<String, dynamic> s,
    List<Map<String, dynamic>> monthRecords,
  ) {
    final sid = s['id'].toString();
    final salExp = _computeNetSalaryOnly(s);
    final allowExp = (s['allowances'] as num?)?.toDouble() ?? 0.0;
    final totalExp = salExp + allowExp;

    final staffPays = monthRecords
        .where((r) => r['staff_id'].toString() == sid)
        .toList();
    final salPaid = staffPays
        .where((r) => (r['payment_type'] ?? 'salary') == 'salary')
        .fold<double>(0, (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0));
    final allowPaid = staffPays
        .where((r) => (r['payment_type'] ?? 'salary') == 'allowance')
        .fold<double>(0, (sum, r) => sum + ((r['net_paid'] as num?)?.toDouble() ?? 0.0));

    final totalPaid = salPaid + allowPaid;
    final remaining = (totalExp - totalPaid) > 0 ? (totalExp - totalPaid) : 0.0;
    final ratio = totalExp > 0 ? (totalPaid / totalExp).clamp(0.0, 1.0) : 0.0;

    final String statusLabel;
    final Color statusFg;
    final Color statusBg;
    if (totalExp <= 0) {
      statusLabel = 'Set Salary';
      statusFg = _warn;
      statusBg = _warnBg;
    } else if (remaining <= 0) {
      statusLabel = 'Settled';
      statusFg = _success;
      statusBg = _successBg;
    } else if (totalPaid > 0) {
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
                      (s['full_name'] ?? '-').toString(),
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: _navy),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (s['role_title'] ?? '-').toString(),
                      style: const TextStyle(fontSize: 11.5, color: _muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _tag(statusLabel, statusFg, statusBg),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 4,
              backgroundColor: _border,
              valueColor: AlwaysStoppedAnimation<Color>(remaining <= 0 && totalExp > 0 ? _success : _teal),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _border),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Salary', style: TextStyle(fontSize: 11.5, color: _muted, fontWeight: FontWeight.w600)),
                    Text(
                      '${_formatCompactUgx(salPaid)} / ${_formatCompactUgx(salExp)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _navy),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Allowance', style: TextStyle(fontSize: 11.5, color: _muted, fontWeight: FontWeight.w600)),
                    Text(
                      '${_formatCompactUgx(allowPaid)} / ${_formatCompactUgx(allowExp)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: _purple),
                    ),
                  ],
                ),
                const Divider(height: 12),
                Row(
                  children: [
                    _miniAmountCell('TOTAL PAID', _formatUgx(totalPaid), _teal),
                    _miniAmountCell('REMAINING', _formatUgx(remaining), remaining > 0 ? _danger : _success, align: CrossAxisAlignment.end),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _navy,
                foregroundColor: Colors.white,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(vertical: 9),
              ),
              onPressed: () => _openTeacherDetail(s),
              icon: const Icon(Icons.payments_outlined, size: 15),
              label: const Text('Open & Pay', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statCard({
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