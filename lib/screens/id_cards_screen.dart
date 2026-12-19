import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/local_db.dart';
import '../utils/media_signature_helper.dart';
import '../utils/school_branding.dart';

class IdCardsScreen extends StatefulWidget {
  final bool embedded;
  final bool initialIsStaff;
  final String? initialClassId;

  const IdCardsScreen({
    super.key,
    this.embedded = false,
    this.initialIsStaff = false,
    this.initialClassId,
  });

  @override
  State<IdCardsScreen> createState() => _IdCardsScreenState();
}

class _IdCardsScreenState extends State<IdCardsScreen> {
  // Phase C unified design tokens
  static const _navy = Color(0xFF0B2942);
  static const _staffGreen = Color(0xFF0B3B2E);
  static const _teal = Color(0xFF00A896);
  static const _amber = Color(0xFFD97706);
  static const _success = Color(0xFF047857);
  static const _successBg = Color(0xFFECFDF5);
  static const _warn = Color(0xFFB45309);
  static const _warnBg = Color(0xFFFFFBEB);
  static const _danger = Color(0xFFB91C1C);
  static const _dangerBg = Color(0xFFFEF2F2);
  static const _surface = Color(0xFFF8FAFC);
  static const _border = Color(0xFFE2E8F0);
  static const _muted = Color(0xFF64748B);
  static const _pageBg = Color(0xFFF4F7FB);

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

  List<Map<String, dynamic>> _classes = List.empty();
  List<Map<String, dynamic>> _streams = List.empty();
  List<Map<String, dynamic>> _students = List.empty();
  List<Map<String, dynamic>> _staffMembers = List.empty();

  Map<String, String> _classNamesById = {};
  Map<String, String> _streamNamesById = {};

  late bool _isStaffMode;
  bool _isSinglePreviewMode = true;
  bool _includeBackInSheet = false;
  bool _showMobileFilters = false;
  String _userRole = 'teacher';

  String? _selectedClassId;
  String? _selectedStreamId;
  String _selectedStaffCategory = 'all';
  String _searchQuery = '';
  String _validUntil = 'Dec ${DateTime.now().year}';

  final Set<String> _selectedIds = {};
  String? _focusedId;

  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _validUntilCtrl = TextEditingController();
  final ScrollController _rosterScrollCtrl = ScrollController();
  final ScrollController _singlePreviewScrollCtrl = ScrollController();
  Timer? _validUntilDebounce;
  bool _isLoading = true;

  bool get _canManageHeadteacherSig => const [
        'admin',
        'school_admin',
        'headteacher',
      ].contains(_userRole);

  int get _activeFilterCount {
    var count = 0;
    if (!_isStaffMode) {
      if (_selectedClassId != null) count++;
      if (_selectedStreamId != null) count++;
    } else if (_selectedStaffCategory != 'all') {
      count++;
    }
    if (_includeBackInSheet && !_isSinglePreviewMode) count++;
    return count;
  }

  @override
  void initState() {
    super.initState();
    _isStaffMode = widget.initialIsStaff;
    _selectedClassId = widget.initialClassId;
    _validUntilCtrl.text = _validUntil;
    _loadData();
  }

  @override
  void dispose() {
    _validUntilDebounce?.cancel();
    _searchCtrl.dispose();
    _validUntilCtrl.dispose();
    _rosterScrollCtrl.dispose();
    _singlePreviewScrollCtrl.dispose();
    super.dispose();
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

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final prefs = await SharedPreferences.getInstance();
    final branding = await SchoolBranding.load();
    final db = await LocalDatabase.instance.database;
    final schoolId = (prefs.getString('school_id') ?? '').trim();
    final role = (prefs.getString('user_role') ?? 'teacher').trim().toLowerCase();
    final hasSchool = schoolId.isNotEmpty;

    final classes = await db.query(
      'classes',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'sort_order ASC, name ASC',
    );
    final streams = await db.query(
      'streams',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'name ASC',
    );
    final rawStudents = await db.query(
      'students',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'last_name ASC, first_name ASC',
    );
    final activeStudents = rawStudents
        .where((s) =>
            (s['status'] ?? 'active').toString().toLowerCase() == 'active')
        .toList();

    final rawProfiles = await db.query(
      'staff_profiles',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'full_name ASC',
    );
    final rawUsers = await db.query(
      'staff_users',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'full_name ASC',
    );

    final activeProfiles = rawProfiles
        .where((p) =>
            (p['status'] ?? 'active').toString().toLowerCase() == 'active')
        .toList();
    final coveredUserIds = activeProfiles
        .map((p) => (p['user_id'] ?? '').toString().trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final coveredEmails = activeProfiles
        .map((p) => (p['email'] ?? '').toString().trim().toLowerCase())
        .where((em) => em.isNotEmpty)
        .toSet();

    final combinedStaff = <Map<String, dynamic>>[...activeProfiles];
    for (final u in rawUsers) {
      if ((u['is_active'] ?? 1) != 1) continue;
      final uid = (u['id'] ?? '').toString().trim();
      final email = (u['email'] ?? '').toString().trim().toLowerCase();
      if (coveredUserIds.contains(uid) ||
          (email.isNotEmpty && coveredEmails.contains(email))) {
        continue;
      }
      final rawRole = (u['role'] ?? 'teacher').toString().toLowerCase();
      final category = (rawRole == 'school_admin' ||
              rawRole == 'admin' ||
              rawRole == 'headteacher' ||
              rawRole == 'dos' ||
              rawRole == 'bursar')
          ? 'administration'
          : 'teaching';
      combinedStaff.add({
        'id': 'user_$uid',
        'user_id': uid,
        'staff_no':
            'STF-${uid.length >= 4 ? uid.substring(0, 4).toUpperCase() : '01'}',
        'full_name': (u['full_name'] ?? 'Staff Member').toString(),
        'staff_category': category,
        'role_title': rawRole.replaceAll('_', ' ').toUpperCase(),
        'department': category == 'administration' ? 'Administration' : 'Teaching',
        'phone': (u['phone'] ?? '').toString(),
        'email': (u['email'] ?? '').toString(),
      });
    }

    final years = await db.query(
      'academic_years',
      where: hasSchool ? 'school_id = ? AND is_current = 1' : 'is_current = 1',
      whereArgs: hasSchool ? [schoolId] : null,
    );
    final activeYearText = years.isNotEmpty
        ? (years.first['name'] ?? '').toString().trim()
        : '';
    final defaultValid = activeYearText.isNotEmpty
        ? 'Dec $activeYearText'
        : 'Dec ${DateTime.now().year}';

    final classMap = {
      for (final c in classes) c['id'].toString(): (c['name'] ?? '').toString(),
    };
    final streamMap = {
      for (final st in streams)
        st['id'].toString(): (st['name'] ?? '').toString(),
    };

    String? resolvedClassId = _selectedClassId;
    if (resolvedClassId != null && !classMap.containsKey(resolvedClassId)) {
      resolvedClassId = null;
    }

    if (!mounted) return;
    setState(() {
      _userRole = role;
      _branding = branding;
      _classes = classes;
      _streams = streams;
      _students = activeStudents;
      _staffMembers = combinedStaff;
      _classNamesById = classMap;
      _streamNamesById = streamMap;
      _selectedClassId = resolvedClassId;
      if (_validUntilCtrl.text.trim().isEmpty ||
          _validUntil == 'Dec ${DateTime.now().year}') {
        _validUntil = defaultValid;
        _validUntilCtrl.text = defaultValid;
      }

      if (_selectedIds.isEmpty) {
        if (_isStaffMode) {
          for (final st in combinedStaff.take(8)) {
            _selectedIds.add(st['id'].toString());
          }
        } else {
          final initialList = resolvedClassId != null
              ? activeStudents
                  .where((s) => s['current_class_id'] == resolvedClassId)
                  .take(8)
              : activeStudents.take(8);
          for (final s in initialList) {
            _selectedIds.add(s['id'].toString());
          }
        }
      }

      _syncFocusedSelection();
      _isLoading = false;
    });
  }

  void _syncFocusedSelection() {
    final visible = _isStaffMode ? _filteredStaff : _filteredStudents;
    final currentSource = _isStaffMode ? _staffMembers : _students;
    if (_focusedId != null &&
        currentSource.any((e) => e['id'].toString() == _focusedId)) {
      return;
    }
    if (_selectedIds.isNotEmpty) {
      final firstSelected = currentSource.firstWhere(
        (e) => _selectedIds.contains(e['id'].toString()),
        orElse: () => <String, dynamic>{},
      );
      if (firstSelected.isNotEmpty) {
        _focusedId = firstSelected['id'].toString();
        return;
      }
    }
    _focusedId = visible.isNotEmpty ? visible.first['id'].toString() : null;
  }

  List<Map<String, dynamic>> get _filteredStudents {
    final q = _searchQuery.trim().toLowerCase();
    return _students.where((s) {
      if (_selectedClassId != null &&
          s['current_class_id']?.toString() != _selectedClassId) {
        return false;
      }
      if (_selectedStreamId != null &&
          s['current_stream_id']?.toString() != _selectedStreamId) {
        return false;
      }
      if (q.isEmpty) return true;
      final fullName = '${s['first_name']} ${s['last_name']}'.toLowerCase();
      final regNo = (s['registration_no'] ?? '').toString().toLowerCase();
      return fullName.contains(q) || regNo.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredStaff {
    final q = _searchQuery.trim().toLowerCase();
    return _staffMembers.where((st) {
      if (_selectedStaffCategory != 'all' &&
          (st['staff_category'] ?? '').toString().toLowerCase() !=
              _selectedStaffCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      final name = (st['full_name'] ?? '').toString().toLowerCase();
      final staffNo = (st['staff_no'] ?? '').toString().toLowerCase();
      final role = (st['role_title'] ?? '').toString().toLowerCase();
      final dept = (st['department'] ?? '').toString().toLowerCase();
      return name.contains(q) ||
          staffNo.contains(q) ||
          role.contains(q) ||
          dept.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> get _selectedRecords {
    if (_isStaffMode) {
      return _staffMembers
          .where((st) => _selectedIds.contains(st['id'].toString()))
          .toList();
    }
    return _students
        .where((s) => _selectedIds.contains(s['id'].toString()))
        .toList();
  }

  Map<String, dynamic>? get _focusedRecord {
    final visible = _isStaffMode ? _filteredStaff : _filteredStudents;
    final all = _isStaffMode ? _staffMembers : _students;
    if (_focusedId != null) {
      for (final item in all) {
        if (item['id'].toString() == _focusedId) return item;
      }
    }
    if (_selectedRecords.isNotEmpty) return _selectedRecords.first;
    if (visible.isNotEmpty) return visible.first;
    return null;
  }

  bool _hasValidMedia(dynamic value) {
    final bytes = MediaSignatureHelper.decodeBase64Safe(value?.toString());
    return bytes != null && bytes.isNotEmpty;
  }

  int _countWithPhoto(List<Map<String, dynamic>> list) {
    return list.where((item) => _hasValidMedia(item['photo_base64'])).length;
  }

  void _switchMode(bool isStaff) {
    if (_isStaffMode == isStaff) return;
    setState(() {
      _isStaffMode = isStaff;
      _searchCtrl.clear();
      _searchQuery = '';
      _selectedIds.clear();
      _focusedId = null;
      final source = isStaff ? _filteredStaff : _filteredStudents;
      for (final item in source.take(8)) {
        _selectedIds.add(item['id'].toString());
      }
      _syncFocusedSelection();
    });
  }

  void _selectVisible() {
    final visible = _isStaffMode ? _filteredStaff : _filteredStudents;
    setState(() {
      for (final item in visible) {
        _selectedIds.add(item['id'].toString());
      }
      _syncFocusedSelection();
    });
  }

  void _clearSelection() {
    setState(() => _selectedIds.clear());
  }

  String _initialsOf(String fullName) {
    final parts =
        fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return 'ID';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  pw.MemoryImage? _safePdfMemoryImage(Uint8List? bytes) {
    if (bytes == null || bytes.isEmpty) return null;
    try {
      return pw.MemoryImage(bytes);
    } catch (_) {
      return null;
    }
  }

  Widget _tag(String label, Color fg, Color bg, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionTile({
    required IconData icon,
    required Color color,
    required Color bgColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 11.5, color: _muted),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: color, size: 20),
          ],
        ),
      ),
    );
  }

  Future<void> _openHeadteacherSignaturePicker() async {
    final hasExisting = _branding.headteacherSignatureBase64.isNotEmpty;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final isPhone = MediaQuery.sizeOf(ctx).width < 650;
        return Dialog(
          backgroundColor: Colors.white,
          insetPadding: EdgeInsets.symmetric(
            horizontal: isPhone ? 16 : 32,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                  decoration: const BoxDecoration(
                    color: _navy,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(18),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.draw_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Headteacher Signature',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, color: Colors.white70),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Set the issuing authority signature printed beside "Headteacher" on all Student and Staff ID cards.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: _muted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      _actionTile(
                        icon: Icons.draw_rounded,
                        color: _navy,
                        bgColor: const Color(0xFFF1F5F9),
                        title: 'Draw Signature',
                        subtitle: 'Sign directly on screen with finger or stylus',
                        onTap: () => Navigator.pop(ctx, 'draw'),
                      ),
                      const SizedBox(height: 10),
                      _actionTile(
                        icon: Icons.upload_rounded,
                        color: _teal,
                        bgColor: _successBg,
                        title: 'Upload Image',
                        subtitle: 'Use a clean PNG/JPG signature scan',
                        onTap: () => Navigator.pop(ctx, 'upload'),
                      ),
                      if (hasExisting) ...[
                        const SizedBox(height: 10),
                        _actionTile(
                          icon: Icons.delete_outline_rounded,
                          color: _danger,
                          bgColor: _dangerBg,
                          title: 'Remove Signature',
                          subtitle: 'Clear the current issuing signature',
                          onTap: () => Navigator.pop(ctx, 'clear'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;

    String? nextSig;
    if (action == 'clear') {
      nextSig = '';
    } else if (action == 'draw') {
      nextSig = await MediaSignatureHelper.showSignaturePadDialog(
        context,
        title: 'Headteacher / Issuing Authority Signature',
        subtitle:
            'This signature appears beside "Headteacher" on all Student and Staff ID cards.',
      );
    } else if (action == 'upload') {
      nextSig = await MediaSignatureHelper.pickAndEncodeSignatureBase64();
    }

    if (!mounted || nextSig == null) return;
    await SchoolBranding.saveHeadteacherSignature(nextSig);
    final updatedBranding = await SchoolBranding.load();
    if (!mounted) return;
    setState(() => _branding = updatedBranding);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          nextSig.isEmpty
              ? 'Headteacher signature cleared.'
              : 'Headteacher signature updated on all ID cards.',
        ),
        backgroundColor: _teal,
      ),
    );
  }

  pw.Widget _buildPdfCardFront(
    Map<String, dynamic> record, {
    required pw.MemoryImage? logoImage,
    required pw.MemoryImage? htSigImage,
    required double cardW,
    required double cardH,
  }) {
    final isStaff = _isStaffMode;
    final navy = PdfColor.fromHex('#0B2942');
    final teal = PdfColor.fromHex('#00A896');
    final amber = PdfColor.fromHex('#D97706');
    final slateBg = PdfColor.fromHex('#F8FAFC');
    final mintBg = PdfColor.fromHex('#E6F7F5');
    final amberBg = PdfColor.fromHex('#FEF3C7');
    final headerBg = isStaff ? PdfColor.fromHex('#0B3B2E') : navy;

    final fullName = _sanitizePdfText(
      isStaff
          ? (record['full_name'] ?? 'Staff Member').toString()
          : '${record['first_name'] ?? ''} ${record['last_name'] ?? ''}'.trim(),
    );
    final idCode = _sanitizePdfText(
      isStaff
          ? (record['staff_no'] ?? '-').toString()
          : (record['registration_no'] ?? '-').toString(),
    );

    final className = isStaff
        ? ''
        : _sanitizePdfText(
            _classNamesById[record['current_class_id']?.toString() ?? ''] ??
                'Unassigned',
          );
    final streamName = isStaff
        ? ''
        : _sanitizePdfText(
            _streamNamesById[record['current_stream_id']?.toString() ?? ''] ??
                '',
          );
    final classStreamText =
        streamName.isNotEmpty ? '$className - $streamName' : className;
    final sectionText = isStaff
        ? ''
        : ((record['section'] ?? 'day').toString().toLowerCase() == 'boarding'
            ? 'Boarding'
            : 'Day');

    final guardianName = isStaff
        ? ''
        : _sanitizePdfText((record['guardian_name'] ?? '').toString().trim());
    final contactPhone = _sanitizePdfText(
      isStaff
          ? (record['phone'] ?? '').toString().trim()
          : (record['guardian_phone'] ?? '').toString().trim(),
    );

    final staffRole = isStaff
        ? _sanitizePdfText((record['role_title'] ?? 'Staff').toString().trim())
        : '';
    final rawDept =
        isStaff ? (record['department'] ?? '').toString().trim() : '';
    final staffDept = isStaff
        ? _sanitizePdfText(
            rawDept.isNotEmpty
                ? rawDept
                : (record['staff_category'] ?? 'Teaching')
                    .toString()
                    .replaceAll('_', ' '),
          )
        : '';
    final nin =
        isStaff ? _sanitizePdfText((record['nin'] ?? '').toString().trim()) : '';
    final regNo = isStaff
        ? _sanitizePdfText((record['teacher_reg_no'] ?? '').toString().trim())
        : '';

    final photoImage = _safePdfMemoryImage(
      MediaSignatureHelper.decodeBase64Safe(record['photo_base64']?.toString()),
    );
    final holderSigImage = _safePdfMemoryImage(
      MediaSignatureHelper.decodeBase64Safe(
        record['signature_base64']?.toString(),
      ),
    );

    final qrData = isStaff
        ? 'SKULEDU|STAFF|$idCode|$fullName|$staffRole|$nin'
        : 'SKULEDU|STUDENT|$idCode|$fullName|$classStreamText';

    return pw.Container(
      width: cardW,
      height: cardH,
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(color: PdfColors.grey400, width: 0.6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // Header Banner
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
            decoration: pw.BoxDecoration(
              color: headerBg,
              borderRadius: const pw.BorderRadius.only(
                topLeft: pw.Radius.circular(4.5),
                topRight: pw.Radius.circular(4.5),
              ),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (logoImage != null) ...[
                  pw.Container(
                    width: 19,
                    height: 19,
                    padding: const pw.EdgeInsets.all(1.5),
                    decoration: pw.BoxDecoration(
                      color: PdfColors.white,
                      borderRadius: pw.BorderRadius.circular(3),
                    ),
                    child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                  ),
                  pw.SizedBox(width: 5),
                ],
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        _sanitizePdfText(_branding.schoolName.toUpperCase()),
                        maxLines: 1,
                        overflow: pw.TextOverflow.clip,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontSize: 7.0,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                      if (_branding.motto.isNotEmpty)
                        pw.Text(
                          '"${_sanitizePdfText(_branding.motto)}"',
                          maxLines: 1,
                          overflow: pw.TextOverflow.clip,
                          style: pw.TextStyle(
                            color: PdfColors.grey300,
                            fontSize: 5.0,
                            fontStyle: pw.FontStyle.italic,
                          ),
                        ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 4),
                pw.Container(
                  padding: const pw.EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: pw.BoxDecoration(
                    color: isStaff ? amber : teal,
                    borderRadius: pw.BorderRadius.circular(3),
                  ),
                  child: pw.Text(
                    isStaff ? 'STAFF ID' : 'LEARNER ID',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 5.3,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),

          pw.Container(height: 1.8, color: isStaff ? amber : teal),

          // Body + Dual Signature Strip
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(7, 5, 7, 3),
              child: pw.Column(
                children: [
                  pw.Expanded(
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        // Passport Photo Box
                        pw.Container(
                          width: 36,
                          height: 44,
                          decoration: pw.BoxDecoration(
                            color: slateBg,
                            borderRadius: pw.BorderRadius.circular(4),
                            border: pw.Border.all(
                              color: headerBg,
                              width: 0.8,
                            ),
                          ),
                          child: photoImage != null
                              ? pw.ClipRRect(
                                  horizontalRadius: 3.5,
                                  verticalRadius: 3.5,
                                  child: pw.Image(
                                    photoImage,
                                    fit: pw.BoxFit.cover,
                                  ),
                                )
                              : pw.Column(
                                  mainAxisAlignment: pw.MainAxisAlignment.center,
                                  children: [
                                    pw.Text(
                                      _initialsOf(fullName),
                                      style: pw.TextStyle(
                                        color: headerBg,
                                        fontSize: 12,
                                        fontWeight: pw.FontWeight.bold,
                                      ),
                                    ),
                                    pw.SizedBox(height: 2),
                                    pw.Text(
                                      isStaff ? 'STAFF' : 'LEARNER',
                                      style: const pw.TextStyle(
                                        color: PdfColors.grey600,
                                        fontSize: 4.3,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        pw.SizedBox(width: 6),

                        // Identity Particulars
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                fullName.toUpperCase(),
                                maxLines: 1,
                                overflow: pw.TextOverflow.clip,
                                style: pw.TextStyle(
                                  color: navy,
                                  fontSize: 7.7,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.SizedBox(height: 1.8),
                              pw.Container(
                                padding: const pw.EdgeInsets.symmetric(
                                  horizontal: 3.5,
                                  vertical: 1.2,
                                ),
                                decoration: pw.BoxDecoration(
                                  color: isStaff ? amberBg : mintBg,
                                  borderRadius: pw.BorderRadius.circular(2.5),
                                ),
                                child: pw.Text(
                                  isStaff ? 'NO: $idCode' : 'REG: $idCode',
                                  maxLines: 1,
                                  style: pw.TextStyle(
                                    color: isStaff
                                        ? PdfColor.fromHex('#92400E')
                                        : PdfColor.fromHex('#0F766E'),
                                    fontSize: 5.7,
                                    fontWeight: pw.FontWeight.bold,
                                  ),
                                ),
                              ),
                              pw.SizedBox(height: 2.2),
                              if (!isStaff) ...[
                                pw.Text(
                                  'Class: $classStreamText ($sectionText)',
                                  maxLines: 1,
                                  style: pw.TextStyle(
                                    fontSize: 5.8,
                                    fontWeight: pw.FontWeight.bold,
                                    color: PdfColors.grey800,
                                  ),
                                ),
                                if (guardianName.isNotEmpty)
                                  pw.Text(
                                    'Parent: $guardianName',
                                    maxLines: 1,
                                    style: const pw.TextStyle(
                                      fontSize: 5.4,
                                      color: PdfColors.grey700,
                                    ),
                                  ),
                                if (contactPhone.isNotEmpty)
                                  pw.Text(
                                    'Tel: $contactPhone',
                                    maxLines: 1,
                                    style: const pw.TextStyle(
                                      fontSize: 5.4,
                                      color: PdfColors.grey700,
                                    ),
                                  ),
                              ] else ...[
                                pw.Text(
                                  'Role: $staffRole',
                                  maxLines: 1,
                                  style: pw.TextStyle(
                                    fontSize: 5.8,
                                    fontWeight: pw.FontWeight.bold,
                                    color: PdfColors.grey800,
                                  ),
                                ),
                                pw.Text(
                                  'Dept: $staffDept',
                                  maxLines: 1,
                                  style: const pw.TextStyle(
                                    fontSize: 5.3,
                                    color: PdfColors.grey700,
                                  ),
                                ),
                                if (nin.isNotEmpty)
                                  pw.Text(
                                    'NIN: $nin',
                                    maxLines: 1,
                                    style: const pw.TextStyle(
                                      fontSize: 5.2,
                                      color: PdfColors.grey700,
                                    ),
                                  )
                                else if (regNo.isNotEmpty)
                                  pw.Text(
                                    'MoES Reg: $regNo',
                                    maxLines: 1,
                                    style: const pw.TextStyle(
                                      fontSize: 5.2,
                                      color: PdfColors.grey700,
                                    ),
                                  ),
                                if (contactPhone.isNotEmpty)
                                  pw.Text(
                                    'Tel: $contactPhone',
                                    maxLines: 1,
                                    style: const pw.TextStyle(
                                      fontSize: 5.2,
                                      color: PdfColors.grey700,
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                        pw.SizedBox(width: 4),

                        // Scannable QR Code
                        pw.Container(
                          padding: const pw.EdgeInsets.all(1.5),
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(
                              color: PdfColors.grey300,
                              width: 0.4,
                            ),
                            borderRadius: pw.BorderRadius.circular(3),
                          ),
                          child: pw.BarcodeWidget(
                            barcode: pw.Barcode.qrCode(),
                            data: qrData,
                            width: 28,
                            height: 28,
                            color: navy,
                            drawText: false,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Dual Signatures Strip (Holder + Headteacher)
                  pw.SizedBox(height: 2),
                  pw.Row(
                    children: [
                      pw.Expanded(
                        child: pw.Column(
                          children: [
                            pw.Container(
                              height: 14,
                              alignment: pw.Alignment.center,
                              child: holderSigImage != null
                                  ? pw.Image(
                                      holderSigImage,
                                      fit: pw.BoxFit.contain,
                                    )
                                  : pw.SizedBox(),
                            ),
                            pw.Container(height: 0.5, color: PdfColors.grey500),
                            pw.SizedBox(height: 1),
                            pw.Text(
                              "Holder's Signature",
                              style: const pw.TextStyle(
                                fontSize: 4.6,
                                color: PdfColors.grey700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      pw.SizedBox(width: 12),
                      pw.Expanded(
                        child: pw.Column(
                          children: [
                            pw.Container(
                              height: 14,
                              alignment: pw.Alignment.center,
                              child: htSigImage != null
                                  ? pw.Image(
                                      htSigImage,
                                      fit: pw.BoxFit.contain,
                                    )
                                  : pw.SizedBox(),
                            ),
                            pw.Container(height: 0.5, color: PdfColors.grey500),
                            pw.SizedBox(height: 1),
                            pw.Text(
                              'Headteacher',
                              style: const pw.TextStyle(
                                fontSize: 4.6,
                                color: PdfColors.grey700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          pw.Container(height: 0.5, color: PdfColors.grey300),

          // Footer Strip
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: pw.BoxDecoration(
              color: slateBg,
              borderRadius: const pw.BorderRadius.only(
                bottomLeft: pw.Radius.circular(4.5),
                bottomRight: pw.Radius.circular(4.5),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Valid Until: ${_sanitizePdfText(_validUntil)}',
                  style: pw.TextStyle(
                    fontSize: 5.3,
                    fontWeight: pw.FontWeight.bold,
                    color: navy,
                  ),
                ),
                pw.Text(
                  _sanitizePdfText(
                    _branding.phone.isNotEmpty
                        ? 'School Tel: ${_branding.phone}'
                        : _branding.address,
                  ),
                  maxLines: 1,
                  style: const pw.TextStyle(
                    fontSize: 5.0,
                    color: PdfColors.grey700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget _buildPdfCardBack(
    Map<String, dynamic> record, {
    required double cardW,
    required double cardH,
  }) {
    final isStaff = _isStaffMode;
    final navy = PdfColor.fromHex('#0B2942');
    final headerBg = isStaff ? PdfColor.fromHex('#0B3B2E') : navy;
    final slateBg = PdfColor.fromHex('#F8FAFC');

    final idCode = _sanitizePdfText(
      isStaff
          ? (record['staff_no'] ?? '-').toString()
          : (record['registration_no'] ?? '-').toString(),
    );
    final emergency = _sanitizePdfText(
      isStaff
          ? (record['emergency_contact'] ??
                  record['phone'] ??
                  'Contact School Office')
              .toString()
              .trim()
          : '${(record['guardian_name'] ?? '').toString().trim()} ${(record['guardian_phone'] ?? '').toString().trim()}'
              .trim(),
    );
    final extraLine = isStaff
        ? _sanitizePdfText(
            [
              if ((record['teacher_reg_no'] ?? '').toString().trim().isNotEmpty)
                'MoES Reg: ${(record['teacher_reg_no'] ?? '').toString().trim()}',
              if ((record['qualification'] ?? '').toString().trim().isNotEmpty)
                'Qual: ${(record['qualification'] ?? '').toString().trim()}',
              if ((record['email'] ?? '').toString().trim().isNotEmpty)
                'Email: ${(record['email'] ?? '').toString().trim()}',
            ].join('  |  '),
          )
        : _sanitizePdfText(
            'Gender: ${(record['gender'] ?? '-').toString()}  |  Status: Active Learner',
          );

    final schoolName = _sanitizePdfText(_branding.schoolName);
    final schoolAddr = _sanitizePdfText(
      _branding.address.isNotEmpty ? _branding.address : 'the School Office',
    );
    final schoolTel = _sanitizePdfText(_branding.phone);

    return pw.Container(
      width: cardW,
      height: cardH,
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(color: PdfColors.grey400, width: 0.6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
            decoration: pw.BoxDecoration(
              color: headerBg,
              borderRadius: const pw.BorderRadius.only(
                topLeft: pw.Radius.circular(4.5),
                topRight: pw.Radius.circular(4.5),
              ),
            ),
            child: pw.Text(
              isStaff
                  ? 'OFFICIAL STAFF IDENTITY CARD - PROPERTY NOTICE'
                  : 'OFFICIAL LEARNER IDENTITY CARD - PROPERTY NOTICE',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                color: PdfColors.white,
                fontSize: 5.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.Padding(
              padding: const pw.EdgeInsets.all(7),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'This identity card remains the official property of $schoolName. If found, please return immediately to $schoolAddr${schoolTel.isNotEmpty ? " or call $schoolTel" : ""}.',
                    style: const pw.TextStyle(
                      fontSize: 5.8,
                      color: PdfColors.grey800,
                    ),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Text(
                    'Emergency / Next of Kin: ${emergency.isNotEmpty ? emergency : "School Office"}',
                    maxLines: 2,
                    style: pw.TextStyle(
                      fontSize: 5.8,
                      fontWeight: pw.FontWeight.bold,
                      color: navy,
                    ),
                  ),
                  if (extraLine.isNotEmpty) ...[
                    pw.SizedBox(height: 2.5),
                    pw.Text(
                      extraLine,
                      maxLines: 2,
                      style: const pw.TextStyle(
                        fontSize: 5.2,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                  pw.Spacer(),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Container(
                        width: 78,
                        height: 24,
                        alignment: pw.Alignment.center,
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(
                            color: PdfColors.grey400,
                            width: 0.6,
                          ),
                          borderRadius: pw.BorderRadius.circular(3),
                        ),
                        child: pw.Text(
                          'OFFICIAL SCHOOL STAMP',
                          style: const pw.TextStyle(
                            fontSize: 4.6,
                            color: PdfColors.grey600,
                          ),
                        ),
                      ),
                      pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text(
                            'Ref: $idCode',
                            style: pw.TextStyle(
                              fontSize: 5.4,
                              fontWeight: pw.FontWeight.bold,
                              color: navy,
                            ),
                          ),
                          if (_branding.unebCenterNo.isNotEmpty)
                            pw.Text(
                              'Center: ${_sanitizePdfText(_branding.unebCenterNo)}',
                              style: const pw.TextStyle(
                                fontSize: 5.0,
                                color: PdfColors.grey700,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          pw.Container(height: 0.5, color: PdfColors.grey300),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
            decoration: pw.BoxDecoration(
              color: slateBg,
              borderRadius: const pw.BorderRadius.only(
                bottomLeft: pw.Radius.circular(4.5),
                bottomRight: pw.Radius.circular(4.5),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Misuse is punishable under school rules',
                  style: const pw.TextStyle(
                    fontSize: 4.8,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.Text(
                  'Issued: ${DateTime.now().year}',
                  style: pw.TextStyle(
                    fontSize: 4.8,
                    fontWeight: pw.FontWeight.bold,
                    color: navy,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<Uint8List> _buildIdCardsPdf(PdfPageFormat format) async {
    final doc = pw.Document();
    final logoImage = _safePdfMemoryImage(_branding.loadLogoBytes());
    final htSigImage =
        _safePdfMemoryImage(_branding.loadHeadteacherSignatureBytes());
    final selected = _selectedRecords;

    const double cardW = 85.6 * PdfPageFormat.mm;
    const double cardH = 54.0 * PdfPageFormat.mm;
    const double gapX = 6.0 * PdfPageFormat.mm;
    const double gapY = 6.0 * PdfPageFormat.mm;
    const int cardsPerPage = 8;
    final navy = PdfColor.fromHex('#0B2942');

    if (selected.isEmpty) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Center(
            child: pw.Text(
              'Select at least one learner or staff member to generate ID cards.',
              style: const pw.TextStyle(fontSize: 13),
            ),
          ),
        ),
      );
      return doc.save();
    }

    for (int offset = 0; offset < selected.length; offset += cardsPerPage) {
      final pageSlice = selected.sublist(
        offset,
        offset + cardsPerPage > selected.length
            ? selected.length
            : offset + cardsPerPage,
      );

      final frontRows = <pw.Widget>[];
      for (int i = 0; i < pageSlice.length; i += 2) {
        final leftCard = _buildPdfCardFront(
          pageSlice[i],
          logoImage: logoImage,
          htSigImage: htSigImage,
          cardW: cardW,
          cardH: cardH,
        );
        final rightCard = (i + 1 < pageSlice.length)
            ? _buildPdfCardFront(
                pageSlice[i + 1],
                logoImage: logoImage,
                htSigImage: htSigImage,
                cardW: cardW,
                cardH: cardH,
              )
            : pw.SizedBox(width: cardW, height: cardH);

        frontRows.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: gapY),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                leftCard,
                pw.SizedBox(width: gapX),
                rightCard,
              ],
            ),
          ),
        );
      }

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.symmetric(
            horizontal: 10 * PdfPageFormat.mm,
            vertical: 12 * PdfPageFormat.mm,
          ),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      _sanitizePdfText(
                        '${_branding.schoolName} - ${_isStaffMode ? 'Staff' : 'Learner'} ID Cards (FRONT)',
                      ),
                      style: pw.TextStyle(
                        fontSize: 8.5,
                        fontWeight: pw.FontWeight.bold,
                        color: navy,
                      ),
                    ),
                    pw.Text(
                      'Cut along outer card borders | ${pageSlice.length} card(s) on this page',
                      style: const pw.TextStyle(
                        fontSize: 7.5,
                        color: PdfColors.grey600,
                      ),
                    ),
                  ],
                ),
              ),
              ...frontRows,
            ],
          ),
        ),
      );

      if (_includeBackInSheet) {
        final backRows = <pw.Widget>[];
        for (int i = 0; i < pageSlice.length; i += 2) {
          // Flip left & right columns so back aligns under front on duplex A4 flips
          final leftBack = (i + 1 < pageSlice.length)
              ? _buildPdfCardBack(
                  pageSlice[i + 1],
                  cardW: cardW,
                  cardH: cardH,
                )
              : pw.SizedBox(width: cardW, height: cardH);
          final rightBack = _buildPdfCardBack(
            pageSlice[i],
            cardW: cardW,
            cardH: cardH,
          );

          backRows.add(
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: gapY),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  leftBack,
                  pw.SizedBox(width: gapX),
                  rightBack,
                ],
              ),
            ),
          );
        }

        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.symmetric(
              horizontal: 10 * PdfPageFormat.mm,
              vertical: 12 * PdfPageFormat.mm,
            ),
            build: (_) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 8),
                  child: pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Text(
                        _sanitizePdfText(
                          '${_branding.schoolName} - ${_isStaffMode ? 'Staff' : 'Learner'} ID Cards (BACK - Mirrored for Duplex)',
                        ),
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: navy,
                        ),
                      ),
                      pw.Text(
                        'Duplex Back Sheet | ${pageSlice.length} card(s)',
                        style: const pw.TextStyle(
                          fontSize: 7.5,
                          color: PdfColors.grey600,
                        ),
                      ),
                    ],
                  ),
                ),
                ...backRows,
              ],
            ),
          ),
        );
      }
    }

    return doc.save();
  }

  Future<Uint8List> _buildSingleCardPdf(
    Map<String, dynamic> record,
    PdfPageFormat format,
  ) async {
    final doc = pw.Document();
    final logoImage = _safePdfMemoryImage(_branding.loadLogoBytes());
    final htSigImage =
        _safePdfMemoryImage(_branding.loadHeadteacherSignatureBytes());

    const double cardW = 85.6 * PdfPageFormat.mm;
    const double cardH = 54.0 * PdfPageFormat.mm;
    final navy = PdfColor.fromHex('#0B2942');

    final holderName = _sanitizePdfText(
      _isStaffMode
          ? (record['full_name'] ?? 'Staff').toString()
          : '${record['first_name'] ?? ''} ${record['last_name'] ?? ''}'.trim(),
    );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(18 * PdfPageFormat.mm),
        build: (_) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              _sanitizePdfText('${_branding.schoolName} - Official ID Card'),
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                color: navy,
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              'Holder: $holderName (CR80 Standard Size: 85.6mm x 54mm)',
              style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 18),
            pw.Text(
              'FRONT SIDE',
              style: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: navy,
              ),
            ),
            pw.SizedBox(height: 6),
            _buildPdfCardFront(
              record,
              logoImage: logoImage,
              htSigImage: htSigImage,
              cardW: cardW,
              cardH: cardH,
            ),
            pw.SizedBox(height: 18),
            pw.Text(
              'BACK SIDE',
              style: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: navy,
              ),
            ),
            pw.SizedBox(height: 6),
            _buildPdfCardBack(
              record,
              cardW: cardW,
              cardH: cardH,
            ),
          ],
        ),
      ),
    );

    return doc.save();
  }

  Future<void> _openSingleCardPrintModal(Map<String, dynamic> record) async {
    final name = _isStaffMode
        ? (record['full_name'] ?? 'Staff').toString()
        : '${record['first_name'] ?? ''} ${record['last_name'] ?? ''}'.trim();
    await showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            title: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(ctx),
            ),
          ),
          body: PdfPreview(
            allowPrinting: true,
            allowSharing: true,
            canChangePageFormat: false,
            canChangeOrientation: false,
            initialPageFormat: PdfPageFormat.a4,
            pdfFileName:
                'SkulEdu_ID_${name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf',
            build: (format) => _buildSingleCardPdf(record, format),
          ),
        ),
      ),
    );
  }

  Future<void> _openLiveCardInspectModal(Map<String, dynamic> initialRecord) async {
    final visible = _isStaffMode ? _filteredStaff : _filteredStudents;
    final navSource = _selectedRecords.any(
            (e) => e['id'].toString() == initialRecord['id'].toString())
        ? _selectedRecords
        : (visible.isNotEmpty ? visible : [initialRecord]);
    var currentIndex = navSource.indexWhere(
      (e) => e['id'].toString() == initialRecord['id'].toString(),
    );
    if (currentIndex < 0) currentIndex = 0;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final active = navSource[currentIndex];
          final name = _isStaffMode
              ? (active['full_name'] ?? 'Staff').toString()
              : '${active['first_name'] ?? ''} ${active['last_name'] ?? ''}'
                  .trim();
          return Dialog.fullscreen(
            child: Scaffold(
              backgroundColor: _pageBg,
              appBar: AppBar(
                backgroundColor: _navy,
                foregroundColor: Colors.white,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Card ${currentIndex + 1} of ${navSource.length} · CR80 Preview',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                leading: IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
              body: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 16, 14, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: _buildCardPreviewColumn(active),
                  ),
                ),
              ),
              bottomNavigationBar: Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: _border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        IconButton.outlined(
                          tooltip: 'Previous',
                          onPressed: navSource.length > 1
                              ? () {
                                  final next =
                                      (currentIndex - 1 + navSource.length) %
                                          navSource.length;
                                  setModalState(() => currentIndex = next);
                                  setState(() => _focusedId =
                                      navSource[next]['id'].toString());
                                }
                              : null,
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        const SizedBox(width: 6),
                        IconButton.outlined(
                          tooltip: 'Next',
                          onPressed: navSource.length > 1
                              ? () {
                                  final next =
                                      (currentIndex + 1) % navSource.length;
                                  setModalState(() => currentIndex = next);
                                  setState(() => _focusedId =
                                      navSource[next]['id'].toString());
                                }
                              : null,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _navy,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openSingleCardPrintModal(active);
                            },
                            icon: const Icon(Icons.print_rounded, size: 18),
                            label: const Text(
                              'Print Single PDF',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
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
  }

  Future<void> _openMobilePreviewModal() async {
    if (_isSinglePreviewMode) {
      final focused = _focusedRecord;
      if (focused == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Select a learner or staff member first.'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      await _openLiveCardInspectModal(focused);
      return;
    }

    if (_selectedIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select at least one card from the list first.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    await showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            title: Text(
              'ID Card Sheet (${_selectedRecords.length})',
              style: const TextStyle(fontSize: 16),
            ),
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(ctx),
            ),
          ),
          body: PdfPreview(
            allowPrinting: true,
            allowSharing: true,
            canChangePageFormat: false,
            canChangeOrientation: false,
            initialPageFormat: PdfPageFormat.a4,
            pdfFileName: _isStaffMode
                ? 'SkulEdu_Staff_ID_Cards.pdf'
                : 'SkulEdu_Student_ID_Cards.pdf',
            build: _buildIdCardsPdf,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWideSplit = screenWidth >= 980;
    final isPhone = screenWidth < 650;

    final classStreams = _streams
        .where((st) =>
            _selectedClassId == null ||
            st['class_id']?.toString() == _selectedClassId)
        .toList();
    final safeStreamId = (_selectedStreamId != null &&
            classStreams.any((st) => st['id'].toString() == _selectedStreamId))
        ? _selectedStreamId
        : null;

    final visibleItems = _isStaffMode ? _filteredStaff : _filteredStudents;
    final selectedCount = _selectedRecords.length;
    final previewKey = ValueKey(
      '${_isStaffMode}_${_includeBackInSheet}_${_selectedIds.join(",")}_${_validUntil}_${_branding.headteacherSignatureBase64.length}',
    );

    final bodyContent = isPhone
        ? _buildPhoneLayout(
            visibleItems: visibleItems,
            classStreams: classStreams,
            safeStreamId: safeStreamId,
            selectedCount: selectedCount,
          )
        : _buildDesktopLayout(
            isWideSplit: isWideSplit,
            visibleItems: visibleItems,
            classStreams: classStreams,
            safeStreamId: safeStreamId,
            selectedCount: selectedCount,
            previewKey: previewKey,
          );

    if (widget.embedded) {
      return bodyContent;
    }

    return Scaffold(
      backgroundColor: _pageBg,
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Text('ID Cards Studio'),
      ),
      body: bodyContent,
    );
  }

  Widget _buildPhoneLayout({
    required List<Map<String, dynamic>> visibleItems,
    required List<Map<String, dynamic>> classStreams,
    required String? safeStreamId,
    required int selectedCount,
  }) {
    final totalActive = _isStaffMode ? _staffMembers.length : _students.length;
    final withPhoto = _countWithPhoto(visibleItems);
    final sheets = selectedCount == 0 ? 0 : ((selectedCount + 7) ~/ 8);
    final hasHtSig = _branding.headteacherSignatureBase64.isNotEmpty;

    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            color: _teal,
            onRefresh: _loadData,
            child: ListView(
              controller: _rosterScrollCtrl,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
              children: [
                // Compact Navy Studio Summary Banner
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: _isStaffMode
                          ? const [_staffGreen, Color(0xFF135D4A)]
                          : const [_navy, Color(0xFF143D5F)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: _navy.withValues(alpha: 0.14),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              _isStaffMode
                                  ? Icons.badge_rounded
                                  : Icons.credit_card_rounded,
                              color: Colors.white,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isStaffMode
                                      ? 'Staff ID Studio'
                                      : 'Learner ID Studio',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  'CR80 · $withPhoto/${visibleItems.length} with photo · ${sheets}p A4',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_canManageHeadteacherSig)
                            IconButton(
                              tooltip: hasHtSig
                                  ? 'Headteacher signature ready'
                                  : 'Set Headteacher signature',
                              style: IconButton.styleFrom(
                                backgroundColor: hasHtSig
                                    ? _teal.withValues(alpha: 0.35)
                                    : Colors.white.withValues(alpha: 0.14),
                              ),
                              onPressed: _openHeadteacherSignaturePicker,
                              icon: Icon(
                                hasHtSig
                                    ? Icons.verified_rounded
                                    : Icons.draw_rounded,
                                color: Colors.white,
                                size: 19,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Crisp 2-Segment Mode Switcher
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: _modeSegment(
                                label: 'Learners (${_students.length})',
                                icon: Icons.school_rounded,
                                selected: !_isStaffMode,
                                onTap: () => _switchMode(false),
                              ),
                            ),
                            Expanded(
                              child: _modeSegment(
                                label: 'Staff (${_staffMembers.length})',
                                icon: Icons.badge_rounded,
                                selected: _isStaffMode,
                                onTap: () => _switchMode(true),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          _bannerStat('Total', '$totalActive'),
                          const SizedBox(width: 8),
                          _bannerStat('Selected', '$selectedCount'),
                          const SizedBox(width: 8),
                          _bannerStat('Valid', _validUntil),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // Inline Search + Collapsible Filter Toggle
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        decoration: InputDecoration(
                          hintText: _isStaffMode
                              ? 'Search staff or Staff No...'
                              : 'Search learner or Reg No...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 19),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: _border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(color: _border),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(
                        () => _showMobileFilters = !_showMobileFilters,
                      ),
                      child: Container(
                        height: 46,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: _showMobileFilters || _activeFilterCount > 0
                              ? _navy
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _showMobileFilters || _activeFilterCount > 0
                                ? _navy
                                : _border,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 18,
                              color:
                                  _showMobileFilters || _activeFilterCount > 0
                                      ? Colors.white
                                      : _navy,
                            ),
                            if (_activeFilterCount > 0) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: _teal,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$_activeFilterCount',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // Expandable Filters & Print Options Card
                if (_showMobileFilters) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!_isStaffMode) ...[
                          DropdownButtonFormField<String?>(
                            key: ValueKey('m_id_cls_$_selectedClassId'),
                            initialValue: _selectedClassId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Class',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: null,
                                child: Text('All Classes'),
                              ),
                              ..._classes.map((c) => DropdownMenuItem(
                                    value: c['id'].toString(),
                                    child: Text(
                                      (c['name'] ?? '').toString(),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  )),
                            ],
                            onChanged: (val) => setState(() {
                              _selectedClassId = val;
                              _selectedStreamId = null;
                            }),
                          ),
                          if (classStreams.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String?>(
                              key: ValueKey('m_id_stream_$safeStreamId'),
                              initialValue: safeStreamId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Stream',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: null,
                                  child: Text('All Streams'),
                                ),
                                ...classStreams.map((st) => DropdownMenuItem(
                                      value: st['id'].toString(),
                                      child: Text(
                                        (st['name'] ?? '').toString(),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    )),
                              ],
                              onChanged: (val) =>
                                  setState(() => _selectedStreamId = val),
                            ),
                          ],
                        ] else ...[
                          DropdownButtonFormField<String>(
                            key: ValueKey('m_id_cat_$_selectedStaffCategory'),
                            initialValue: _selectedStaffCategory,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Department / Category',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'all',
                                child: Text('All Staff'),
                              ),
                              DropdownMenuItem(
                                value: 'teaching',
                                child: Text('Teaching Staff'),
                              ),
                              DropdownMenuItem(
                                value: 'administration',
                                child: Text('Administration'),
                              ),
                              DropdownMenuItem(
                                value: 'non_teaching',
                                child: Text('Non-Teaching / Support'),
                              ),
                            ],
                            onChanged: (val) => setState(
                              () => _selectedStaffCategory = val ?? 'all',
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        TextField(
                          controller: _validUntilCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Valid Until',
                            hintText: 'Dec 2026',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (val) {
                            _validUntilDebounce?.cancel();
                            _validUntilDebounce = Timer(
                              const Duration(milliseconds: 350),
                              () {
                                if (!mounted) return;
                                setState(() {
                                  _validUntil = val.trim().isEmpty
                                      ? 'Dec ${DateTime.now().year}'
                                      : val.trim();
                                });
                              },
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('Single Card'),
                              selected: _isSinglePreviewMode,
                              selectedColor: _navy.withValues(alpha: 0.14),
                              onSelected: (_) =>
                                  setState(() => _isSinglePreviewMode = true),
                            ),
                            ChoiceChip(
                              label: Text('2×4 Sheet ($selectedCount)'),
                              selected: !_isSinglePreviewMode,
                              selectedColor: _navy.withValues(alpha: 0.14),
                              onSelected: (_) =>
                                  setState(() => _isSinglePreviewMode = false),
                            ),
                            if (!_isSinglePreviewMode)
                              FilterChip(
                                label: const Text('Duplex Backs'),
                                selected: _includeBackInSheet,
                                selectedColor: _amber.withValues(alpha: 0.18),
                                onSelected: (v) =>
                                    setState(() => _includeBackInSheet = v),
                              ),
                          ],
                        ),
                        if (_canManageHeadteacherSig) ...[
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _openHeadteacherSignaturePicker,
                            icon: Icon(
                              hasHtSig
                                  ? Icons.verified_rounded
                                  : Icons.draw_outlined,
                              size: 16,
                              color: hasHtSig ? _teal : _navy,
                            ),
                            label: Text(
                              hasHtSig
                                  ? 'Headteacher Sig Ready (Tap to Edit)'
                                  : 'Set Headteacher Signature',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 12),

                // Quick Print Mode Pill Strip & Count
                Row(
                  children: [
                    Text(
                      _isStaffMode
                          ? 'Staff (${visibleItems.length})'
                          : 'Learners (${visibleItems.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(
                        () => _isSinglePreviewMode = !_isSinglePreviewMode,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _isSinglePreviewMode
                                  ? Icons.crop_landscape_rounded
                                  : Icons.grid_view_rounded,
                              size: 15,
                              color: _teal,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _isSinglePreviewMode
                                  ? 'Mode: Single'
                                  : 'Mode: 2×4 Sheet',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _teal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                // Content List
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (visibleItems.isEmpty)
                  _buildEmptyState()
                else
                  ...visibleItems.map((item) => _buildMobileRosterCard(item)),
              ],
            ),
          ),
        ),

        // Sticky Safe-Area Action Bar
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  TextButton.icon(
                    onPressed: visibleItems.isEmpty
                        ? null
                        : (selectedCount >= visibleItems.length &&
                                visibleItems.isNotEmpty
                            ? _clearSelection
                            : _selectVisible),
                    icon: Icon(
                      selectedCount >= visibleItems.length &&
                              visibleItems.isNotEmpty
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                      size: 18,
                    ),
                    label: Text(
                      selectedCount >= visibleItems.length &&
                              visibleItems.isNotEmpty
                          ? 'Clear'
                          : 'All',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _navy,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                      onPressed: _openMobilePreviewModal,
                      icon: Icon(
                        _isSinglePreviewMode
                            ? Icons.visibility_rounded
                            : Icons.print_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _isSinglePreviewMode
                            ? 'Preview Card'
                            : 'Print Sheet ($selectedCount)',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _modeSegment({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: selected ? _navy : Colors.white.withValues(alpha: 0.85),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color:
                      selected ? _navy : Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bannerStat(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: Colors.white.withValues(alpha: 0.72),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileRosterCard(Map<String, dynamic> item) {
    final id = item['id'].toString();
    final checked = _selectedIds.contains(id);
    final isFocused = _focusedId == id;

    final title = _isStaffMode
        ? (item['full_name'] ?? 'Staff').toString()
        : '${item['first_name'] ?? ''} ${item['last_name'] ?? ''}'.trim();
    final code = _isStaffMode
        ? (item['staff_no'] ?? '-').toString()
        : (item['registration_no'] ?? '-').toString();

    final className = _isStaffMode
        ? ''
        : (_classNamesById[item['current_class_id']?.toString() ?? ''] ?? '-');
    final streamName = _isStaffMode
        ? ''
        : (_streamNamesById[item['current_stream_id']?.toString() ?? ''] ?? '');
    final metaLine = _isStaffMode
        ? '$code · ${(item['role_title'] ?? 'Staff').toString()}'
        : '$code · $className${streamName.isNotEmpty ? ' ($streamName)' : ''}';

    final photoBytes = MediaSignatureHelper.decodeBase64Safe(
      item['photo_base64']?.toString(),
    );
    final hasPhoto = photoBytes != null && photoBytes.isNotEmpty;
    final hasSig = _hasValidMedia(item['signature_base64']);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isFocused ? _teal.withValues(alpha: 0.05) : Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: isFocused
              ? _teal
              : (checked ? _navy.withValues(alpha: 0.25) : _border),
          width: isFocused ? 1.4 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () {
          setState(() => _focusedId = id);
          _openLiveCardInspectModal(item);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 8, 10),
          child: Row(
            children: [
              Checkbox(
                value: checked,
                activeColor: _teal,
                visualDensity: VisualDensity.compact,
                onChanged: (v) {
                  setState(() {
                    if (v == true) {
                      _selectedIds.add(id);
                      _focusedId = id;
                    } else {
                      _selectedIds.remove(id);
                    }
                  });
                },
              ),
              CircleAvatar(
                radius: 21,
                backgroundColor:
                    (_isStaffMode ? _staffGreen : _navy).withValues(alpha: 0.1),
                backgroundImage: hasPhoto ? MemoryImage(photoBytes) : null,
                foregroundColor: _isStaffMode ? _staffGreen : _navy,
                child: !hasPhoto
                    ? Text(
                        _initialsOf(title),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w700,
                        color: _navy,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: _muted),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        _tag(
                          hasPhoto ? 'Photo' : 'No photo',
                          hasPhoto ? _success : _warn,
                          hasPhoto ? _successBg : _warnBg,
                          icon: hasPhoto
                              ? Icons.check_circle_outline_rounded
                              : Icons.photo_camera_outlined,
                        ),
                        _tag(
                          hasSig ? 'Sig' : 'No sig',
                          hasSig ? _teal : _muted,
                          hasSig ? _teal.withValues(alpha: 0.1) : _surface,
                          icon: Icons.draw_rounded,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Inspect ID Card',
                onPressed: () {
                  setState(() {
                    _focusedId = id;
                    _isSinglePreviewMode = true;
                  });
                  _openLiveCardInspectModal(item);
                },
                icon: Icon(
                  Icons.visibility_rounded,
                  size: 20,
                  color: isFocused ? _teal : _muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
      ),
      child: Column(
        children: [
          const Icon(Icons.badge_outlined, size: 42, color: _muted),
          const SizedBox(height: 10),
          Text(
            _isStaffMode
                ? 'No active staff members match this filter.'
                : 'No active learners match this filter.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: _navy,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Try clearing the search query or switching class/department.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: _muted),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout({
    required bool isWideSplit,
    required List<Map<String, dynamic>> visibleItems,
    required List<Map<String, dynamic>> classStreams,
    required String? safeStreamId,
    required int selectedCount,
    required ValueKey<String> previewKey,
  }) {
    final withPhoto = _countWithPhoto(visibleItems);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Controls Bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 10,
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      avatar: const Icon(Icons.school_rounded, size: 17),
                      label: Text('Learner IDs (${_students.length})'),
                      selected: !_isStaffMode,
                      selectedColor: _teal.withValues(alpha: 0.16),
                      onSelected: (_) => _switchMode(false),
                    ),
                    ChoiceChip(
                      avatar: const Icon(Icons.badge_rounded, size: 17),
                      label: Text('Staff IDs (${_staffMembers.length})'),
                      selected: _isStaffMode,
                      selectedColor: _teal.withValues(alpha: 0.16),
                      onSelected: (_) => _switchMode(true),
                    ),
                    Container(
                      height: 24,
                      width: 1,
                      color: Colors.grey.shade300,
                    ),
                    ChoiceChip(
                      avatar: const Icon(Icons.crop_landscape_rounded, size: 16),
                      label: const Text('Single Card View'),
                      selected: _isSinglePreviewMode,
                      selectedColor: _navy.withValues(alpha: 0.14),
                      onSelected: (_) =>
                          setState(() => _isSinglePreviewMode = true),
                    ),
                    ChoiceChip(
                      avatar: const Icon(Icons.grid_view_rounded, size: 16),
                      label: Text('2x4 A4 Sheet ($selectedCount)'),
                      selected: !_isSinglePreviewMode,
                      selectedColor: _navy.withValues(alpha: 0.14),
                      onSelected: (_) =>
                          setState(() => _isSinglePreviewMode = false),
                    ),
                    if (!_isSinglePreviewMode)
                      FilterChip(
                        label: const Text('Include Backs (Duplex)'),
                        selected: _includeBackInSheet,
                        selectedColor: _amber.withValues(alpha: 0.18),
                        onSelected: (v) =>
                            setState(() => _includeBackInSheet = v),
                      ),
                    SizedBox(
                      width: 150,
                      child: TextField(
                        controller: _validUntilCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Valid Until',
                          hintText: 'Dec 2026',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (val) {
                          _validUntilDebounce?.cancel();
                          _validUntilDebounce = Timer(
                            const Duration(milliseconds: 350),
                            () {
                              if (!mounted) return;
                              setState(() {
                                _validUntil = val.trim().isEmpty
                                    ? 'Dec ${DateTime.now().year}'
                                    : val.trim();
                              });
                            },
                          );
                        },
                      ),
                    ),
                    if (_canManageHeadteacherSig)
                      OutlinedButton.icon(
                        onPressed: _openHeadteacherSignaturePicker,
                        icon: Icon(
                          _branding.headteacherSignatureBase64.isEmpty
                              ? Icons.draw_outlined
                              : Icons.verified_rounded,
                          size: 16,
                          color: _branding.headteacherSignatureBase64.isEmpty
                              ? _navy
                              : _teal,
                        ),
                        label: Text(
                          _branding.headteacherSignatureBase64.isEmpty
                              ? 'Set Headteacher Sig'
                              : 'Headteacher Sig Ready',
                        ),
                      ),
                    IconButton(
                      tooltip: 'Reload fresh profiles & signatures',
                      onPressed: _loadData,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    if (!isWideSplit)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                        onPressed: _openMobilePreviewModal,
                        icon: Icon(
                          _isSinglePreviewMode
                              ? Icons.visibility_rounded
                              : Icons.print_rounded,
                          size: 18,
                        ),
                        label: Text(
                          _isSinglePreviewMode
                              ? 'Preview Single Card'
                              : 'Print Sheet ($selectedCount)',
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!_isStaffMode) ...[
                      SizedBox(
                        width: 175,
                        child: DropdownButtonFormField<String?>(
                          key: ValueKey('id_cls_$_selectedClassId'),
                          initialValue: _selectedClassId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Class',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text(
                                'All Classes',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ..._classes.map((c) => DropdownMenuItem(
                                  value: c['id'].toString(),
                                  child: Text(
                                    (c['name'] ?? '').toString(),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                )),
                          ],
                          onChanged: (val) => setState(() {
                            _selectedClassId = val;
                            _selectedStreamId = null;
                          }),
                        ),
                      ),
                      if (classStreams.isNotEmpty)
                        SizedBox(
                          width: 165,
                          child: DropdownButtonFormField<String?>(
                            key: ValueKey('id_stream_$safeStreamId'),
                            initialValue: safeStreamId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Stream',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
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
                            onChanged: (val) =>
                                setState(() => _selectedStreamId = val),
                          ),
                        ),
                    ] else
                      SizedBox(
                        width: 200,
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('id_cat_$_selectedStaffCategory'),
                          initialValue: _selectedStaffCategory,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Department / Category',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'all',
                              child: Text(
                                'All Staff',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'teaching',
                              child: Text(
                                'Teaching Staff',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'administration',
                              child: Text(
                                'Administration',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            DropdownMenuItem(
                              value: 'non_teaching',
                              child: Text(
                                'Non-Teaching / Support',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          onChanged: (val) => setState(
                            () => _selectedStaffCategory = val ?? 'all',
                          ),
                        ),
                      ),
                    SizedBox(
                      width: 230,
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _searchQuery = v),
                        decoration: InputDecoration(
                          hintText: _isStaffMode
                              ? 'Search staff name or Staff No...'
                              : 'Search learner name or Reg No...',
                          prefixIcon: const Icon(Icons.search, size: 18),
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: visibleItems.isEmpty ? null : _selectVisible,
                      icon: const Icon(Icons.select_all_rounded, size: 17),
                      label: Text('Select Visible (${visibleItems.length})'),
                    ),
                    TextButton(
                      onPressed: _selectedIds.isEmpty ? null : _clearSelection,
                      child: const Text('Clear'),
                    ),
                    _tag(
                      '$withPhoto/${visibleItems.length} photos ready',
                      withPhoto == visibleItems.length && visibleItems.isNotEmpty
                          ? _success
                          : _warn,
                      withPhoto == visibleItems.length && visibleItems.isNotEmpty
                          ? _successBg
                          : _warnBg,
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Main Content
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : isWideSplit
                    ? Row(
                        children: [
                          Expanded(
                            flex: 5,
                            child: _buildRosterCard(visibleItems),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 6,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: _border),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        Colors.black.withValues(alpha: 0.025),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: _isSinglePreviewMode
                                  ? _buildSingleCardLivePanel(visibleItems)
                                  : (selectedCount == 0
                                      ? const Center(
                                          child: Padding(
                                            padding: EdgeInsets.all(24),
                                            child: Text(
                                              'Check one or more learners or staff on the left to preview printable 2x4 CR80 sheets.',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(color: _muted),
                                            ),
                                          ),
                                        )
                                      : PdfPreview(
                                          key: previewKey,
                                          allowPrinting: true,
                                          allowSharing: true,
                                          canChangePageFormat: false,
                                          canChangeOrientation: false,
                                          initialPageFormat: PdfPageFormat.a4,
                                          pdfFileName: _isStaffMode
                                              ? 'SkulEdu_Staff_ID_Cards.pdf'
                                              : 'SkulEdu_Student_ID_Cards.pdf',
                                          build: _buildIdCardsPdf,
                                        )),
                            ),
                          ),
                        ],
                      )
                    : _buildRosterCard(visibleItems),
          ),
        ],
      ),
    );
  }

  Widget _buildSingleCardLivePanel(List<Map<String, dynamic>> visibleItems) {
    final navSource =
        _selectedRecords.isNotEmpty ? _selectedRecords : visibleItems;
    final focused = _focusedRecord;

    if (focused == null || navSource.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Select a learner or staff member from the roster to preview their Front & Back ID card.',
            textAlign: TextAlign.center,
            style: TextStyle(color: _muted),
          ),
        ),
      );
    }

    var currentIndex = navSource.indexWhere(
      (e) => e['id'].toString() == focused['id'].toString(),
    );
    if (currentIndex < 0) currentIndex = 0;

    return Column(
      children: [
        // Sub-header bar with Prev/Next + Single Print action
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: const BoxDecoration(
            color: _surface,
            border: Border(bottom: BorderSide(color: _border)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Previous Card',
                    visualDensity: VisualDensity.compact,
                    onPressed: navSource.length > 1
                        ? () {
                            final prevIdx =
                                (currentIndex - 1 + navSource.length) %
                                    navSource.length;
                            setState(() => _focusedId =
                                navSource[prevIdx]['id'].toString());
                          }
                        : null,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text(
                    'Card ${currentIndex + 1} of ${navSource.length}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: _navy,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next Card',
                    visualDensity: VisualDensity.compact,
                    onPressed: navSource.length > 1
                        ? () {
                            final nextIdx =
                                (currentIndex + 1) % navSource.length;
                            setState(() => _focusedId =
                                navSource[nextIdx]['id'].toString());
                          }
                        : null,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => _openSingleCardPrintModal(focused),
                icon: const Icon(Icons.print_rounded, size: 17),
                label: const Text('Print Single Card'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Scrollbar(
            controller: _singlePreviewScrollCtrl,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _singlePreviewScrollCtrl,
              padding: const EdgeInsets.all(20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: _buildCardPreviewColumn(focused),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Scaled CR80 Front + Back column — renders cleanly at any width (280px–560px)
  Widget _buildCardPreviewColumn(Map<String, dynamic> focused) {
    final photoBytes = MediaSignatureHelper.decodeBase64Safe(
      focused['photo_base64']?.toString(),
    );
    final holderSigBytes = MediaSignatureHelper.decodeBase64Safe(
      focused['signature_base64']?.toString(),
    );
    final htSigBytes = _branding.loadHeadteacherSignatureBytes();
    final logoBytes = _branding.loadLogoBytes();

    final isStaff = _isStaffMode;
    final fullName = isStaff
        ? (focused['full_name'] ?? 'Staff Member').toString()
        : '${focused['first_name'] ?? ''} ${focused['last_name'] ?? ''}'.trim();
    final idCode = isStaff
        ? (focused['staff_no'] ?? '-').toString()
        : (focused['registration_no'] ?? '-').toString();
    final roleOrClass = isStaff
        ? (focused['role_title'] ?? 'Staff').toString()
        : (_classNamesById[focused['current_class_id']?.toString() ?? ''] ??
            'Unassigned');
    final streamName = isStaff
        ? ''
        : (_streamNamesById[focused['current_stream_id']?.toString() ?? ''] ??
            '');
    final classStreamText =
        streamName.isNotEmpty ? '$roleOrClass - $streamName' : roleOrClass;
    final dept = isStaff
        ? ((focused['department'] ?? '').toString().trim().isNotEmpty
            ? focused['department'].toString().trim()
            : (focused['staff_category'] ?? 'Teaching')
                .toString()
                .replaceAll('_', ' '))
        : ((focused['section'] ?? 'day').toString().toLowerCase() == 'boarding'
            ? 'Boarding Section'
            : 'Day Section');
    final nin = (focused['nin'] ?? '').toString().trim();
    final regNo = (focused['teacher_reg_no'] ?? '').toString().trim();
    final phone = isStaff
        ? (focused['phone'] ?? '').toString().trim()
        : (focused['guardian_phone'] ?? '').toString().trim();
    final guardian = (focused['guardian_name'] ?? '').toString().trim();
    final emergency = isStaff
        ? ((focused['emergency_contact'] ?? '').toString().trim().isNotEmpty
            ? focused['emergency_contact'].toString().trim()
            : phone)
        : '$guardian ${phone.isNotEmpty ? "($phone)" : ""}'.trim();
    final qual = (focused['qualification'] ?? '').toString().trim();
    final email = (focused['email'] ?? '').toString().trim();

    final headerColor = isStaff ? _staffGreen : _navy;
    final accentColor = isStaff ? _amber : _teal;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (photoBytes == null || holderSigBytes == null || htSigBytes == null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _warnBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _amber.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 18, color: _amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    [
                      if (photoBytes == null) 'Passport photo missing',
                      if (holderSigBytes == null) 'Holder signature missing',
                      if (htSigBytes == null) 'Headteacher signature not set',
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),

        const Text(
          'FRONT SIDE (CR80 STANDARD)',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: _muted,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        AspectRatio(
          aspectRatio: 85.6 / 53.98,
          child: FittedBox(
            fit: BoxFit.contain,
            child: Container(
              width: 420,
              height: 265,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade300, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.07),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Column(
                  children: [
                    Container(
                      height: 50,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      color: headerColor,
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: logoBytes != null
                                ? Image.memory(logoBytes, fit: BoxFit.contain)
                                : Icon(
                                    Icons.school_rounded,
                                    color: headerColor,
                                    size: 20,
                                  ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _branding.schoolName.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                if (_branding.motto.isNotEmpty)
                                  Text(
                                    '"${_branding.motto}"',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.8),
                                      fontSize: 8.5,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              isStaff ? 'STAFF ID' : 'LEARNER ID',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(height: 3, color: accentColor),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                        child: Column(
                          children: [
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 78,
                                    height: 94,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: headerColor,
                                        width: 1.3,
                                      ),
                                    ),
                                    child: photoBytes != null
                                        ? ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            child: Image.memory(
                                              photoBytes,
                                              fit: BoxFit.cover,
                                            ),
                                          )
                                        : Center(
                                            child: Text(
                                              _initialsOf(fullName),
                                              style: TextStyle(
                                                fontSize: 24,
                                                fontWeight: FontWeight.w900,
                                                color: headerColor,
                                              ),
                                            ),
                                          ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          fullName.toUpperCase(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w900,
                                            color: _navy,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        _previewLine(
                                          isStaff ? 'Staff No' : 'Reg No',
                                          idCode,
                                        ),
                                        _previewLine(
                                          isStaff ? 'Role' : 'Class',
                                          isStaff
                                              ? '$roleOrClass | $dept'
                                              : '$classStreamText ($dept)',
                                        ),
                                        if (!isStaff && guardian.isNotEmpty)
                                          _previewLine('Parent', guardian),
                                        if (isStaff && nin.isNotEmpty)
                                          _previewLine('NIN', nin),
                                        if (isStaff && regNo.isNotEmpty)
                                          _previewLine('MoES Reg', regNo),
                                        if (phone.isNotEmpty)
                                          _previewLine('Tel', phone),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.qr_code_2_rounded,
                                    size: 46,
                                    color: _navy.withValues(alpha: 0.85),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Expanded(
                                  child: _sigPreviewSlot(
                                    label: "Holder's Signature",
                                    bytes: holderSigBytes,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: _sigPreviewSlot(
                                    label: 'Headteacher',
                                    bytes: htSigBytes,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      height: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      color: const Color(0xFFF1F5F9),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Valid Until: $_validUntil',
                            style: const TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: _navy,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              _branding.phone.isNotEmpty
                                  ? 'School Tel: ${_branding.phone}'
                                  : _branding.address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8,
                                color: Colors.grey.shade700,
                                fontWeight: FontWeight.w600,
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
        ),

        const SizedBox(height: 18),
        const Text(
          'BACK SIDE (RETURN NOTICE & VERIFICATION)',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: _muted,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 6),
        AspectRatio(
          aspectRatio: 85.6 / 53.98,
          child: FittedBox(
            fit: BoxFit.contain,
            child: Container(
              width: 420,
              height: 265,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade300, width: 1.2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 22,
                      color: headerColor,
                      alignment: Alignment.center,
                      child: Text(
                        isStaff
                            ? 'OFFICIAL STAFF IDENTITY CARD - PROPERTY NOTICE'
                            : 'OFFICIAL LEARNER IDENTITY CARD - PROPERTY NOTICE',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'This card remains the official property of ${_branding.schoolName}. If found, please return immediately to ${_branding.address.isNotEmpty ? _branding.address : "the School Administration"}${_branding.phone.isNotEmpty ? " or call ${_branding.phone}" : ""}.',
                              style: TextStyle(
                                fontSize: 9.5,
                                height: 1.4,
                                color: Colors.grey.shade800,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _previewLine(
                              'Emergency / Next of Kin',
                              emergency.isNotEmpty
                                  ? emergency
                                  : 'Contact School Administration',
                            ),
                            if (isStaff && qual.isNotEmpty)
                              _previewLine('Qualification', qual),
                            if (isStaff && email.isNotEmpty)
                              _previewLine('Email', email),
                            const Spacer(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Container(
                                  width: 124,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: Colors.grey.shade400,
                                    ),
                                  ),
                                  child: Text(
                                    'OFFICIAL SCHOOL STAMP',
                                    style: TextStyle(
                                      fontSize: 7.5,
                                      color: Colors.grey.shade500,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      'Ref: $idCode',
                                      style: const TextStyle(
                                        fontSize: 8.8,
                                        fontWeight: FontWeight.w800,
                                        color: _navy,
                                      ),
                                    ),
                                    if (_branding.unebCenterNo.isNotEmpty)
                                      Text(
                                        'UNEB: ${_branding.unebCenterNo}',
                                        style: TextStyle(
                                          fontSize: 8,
                                          color: Colors.grey.shade700,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      color: const Color(0xFFF1F5F9),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Misuse is punishable under school rules',
                            style: TextStyle(
                              fontSize: 7.5,
                              color: Colors.grey.shade700,
                            ),
                          ),
                          Text(
                            'Issued: ${DateTime.now().year}',
                            style: const TextStyle(
                              fontSize: 7.5,
                              fontWeight: FontWeight.w800,
                              color: _navy,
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
        ),
      ],
    );
  }

  Widget _previewLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 1.5),
      child: RichText(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          style: const TextStyle(fontSize: 9.2, color: Color(0xFF1E293B)),
          children: [
            TextSpan(
              text: '$label: ',
              style: TextStyle(
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sigPreviewSlot({
    required String label,
    required Uint8List? bytes,
  }) {
    return Column(
      children: [
        SizedBox(
          height: 24,
          child: bytes != null
              ? Image.memory(bytes, fit: BoxFit.contain)
              : Align(
                  alignment: Alignment.bottomCenter,
                  child: Text(
                    'No signature',
                    style: TextStyle(
                      fontSize: 7.2,
                      color: Colors.grey.shade400,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
        ),
        Container(height: 0.9, color: Colors.grey.shade500),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 7.5,
            color: Colors.grey.shade700,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildRosterCard(List<Map<String, dynamic>> visibleItems) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _isStaffMode
                    ? 'Staff Roster (${visibleItems.length})'
                    : 'Learner Roster (${visibleItems.length})',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: _navy,
                ),
              ),
              Text(
                '${_selectedRecords.length} selected for sheet',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _muted,
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          Expanded(
            child: visibleItems.isEmpty
                ? Center(
                    child: Text(
                      _isStaffMode
                          ? 'No active staff members match this filter.'
                          : 'No active learners match this filter.',
                      style: const TextStyle(color: _muted),
                    ),
                  )
                : Scrollbar(
                    controller: _rosterScrollCtrl,
                    thumbVisibility: true,
                    trackVisibility: true,
                    child: ListView.separated(
                      controller: _rosterScrollCtrl,
                      padding: const EdgeInsets.only(right: 6),
                      itemCount: visibleItems.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final item = visibleItems[i];
                        final id = item['id'].toString();
                        final checked = _selectedIds.contains(id);
                        final isFocused = _focusedId == id;

                        final title = _isStaffMode
                            ? (item['full_name'] ?? 'Staff').toString()
                            : '${item['first_name'] ?? ''} ${item['last_name'] ?? ''}'
                                .trim();
                        final code = _isStaffMode
                            ? (item['staff_no'] ?? '-').toString()
                            : (item['registration_no'] ?? '-').toString();

                        final className = _isStaffMode
                            ? ''
                            : (_classNamesById[
                                    item['current_class_id']?.toString() ?? ''] ??
                                '-');
                        final streamName = _isStaffMode
                            ? ''
                            : (_streamNamesById[
                                    item['current_stream_id']?.toString() ??
                                        ''] ??
                                '');

                        final photoBytes = MediaSignatureHelper.decodeBase64Safe(
                          item['photo_base64']?.toString(),
                        );
                        final hasSig = _hasValidMedia(item['signature_base64']);

                        final subtitle = _isStaffMode
                            ? '$code | ${item['role_title'] ?? 'Staff'} | ${(item['phone'] ?? '').toString()}'
                            : '$code | $className${streamName.isNotEmpty ? ' ($streamName)' : ''} | ${(item['guardian_phone'] ?? '').toString()}';

                        return Container(
                          color: isFocused
                              ? _teal.withValues(alpha: 0.08)
                              : Colors.transparent,
                          child: ListTile(
                            dense: true,
                            onTap: () {
                              setState(() => _focusedId = id);
                            },
                            leading: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Checkbox(
                                  value: checked,
                                  activeColor: _teal,
                                  onChanged: (v) {
                                    setState(() {
                                      if (v == true) {
                                        _selectedIds.add(id);
                                        _focusedId = id;
                                      } else {
                                        _selectedIds.remove(id);
                                      }
                                    });
                                  },
                                ),
                                CircleAvatar(
                                  radius: 17,
                                  backgroundColor:
                                      _navy.withValues(alpha: 0.1),
                                  backgroundImage: photoBytes != null
                                      ? MemoryImage(photoBytes)
                                      : null,
                                  foregroundColor: _navy,
                                  child: photoBytes == null
                                      ? Text(
                                          _initialsOf(title),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      : null,
                                ),
                              ],
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                                if (hasSig)
                                  const Tooltip(
                                    message: 'Personal signature saved',
                                    child: Icon(
                                      Icons.draw_rounded,
                                      size: 14,
                                      color: _teal,
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            trailing: IconButton(
                              tooltip: 'Inspect Single Card',
                              icon: Icon(
                                Icons.visibility_rounded,
                                size: 18,
                                color: isFocused ? _teal : Colors.grey.shade500,
                              ),
                              onPressed: () {
                                setState(() {
                                  _focusedId = id;
                                  _isSinglePreviewMode = true;
                                });
                                if (MediaQuery.sizeOf(context).width < 980) {
                                  _openLiveCardInspectModal(item);
                                }
                              },
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}