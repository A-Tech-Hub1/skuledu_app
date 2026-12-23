import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../services/api_sync_service.dart';
import '../services/backup_service.dart';
import '../utils/school_branding.dart';

class SettingsScreen extends StatefulWidget {
  final VoidCallback? onSettingsChanged;
  const SettingsScreen({super.key, this.onSettingsChanged});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with SingleTickerProviderStateMixin {
  static const _navy = Color(0xFF0B2942);
  static const _teal = Color(0xFF00A896);
  static const _purple = Color(0xFF7C3AED);
  static const _success = Color(0xFF047857);
  static const _successBg = Color(0xFFECFDF5);
  static const _danger = Color(0xFFB91C1C);
  static const _dangerBg = Color(0xFFFEF2F2);
  static const _surface = Color(0xFFF8FAFC);
  static const _border = Color(0xFFE2E8F0);
  static const _muted = Color(0xFF64748B);

  final _uuid = const Uuid();
  late final TabController _tabController;

  final ScrollController _profileScrollCtrl = ScrollController();
  final ScrollController _usersVertCtrl = ScrollController();
  final ScrollController _usersHorizCtrl = ScrollController();
  final ScrollController _termsVertCtrl = ScrollController();
  final ScrollController _termsHorizCtrl = ScrollController();
  final ScrollController _examsVertCtrl = ScrollController();
  final ScrollController _examsHorizCtrl = ScrollController();
  final ScrollController _backupScrollCtrl = ScrollController();

  final _nameCtrl = TextEditingController();
  final _mottoCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _unebCtrl = TextEditingController();
  final _logoCtrl = TextEditingController();
  final _termEndCtrl = TextEditingController();
  final _nextTermCtrl = TextEditingController();
  bool _showFeesOnReport = true;
  String _officialStampBase64 = '';

  final _backupDirCtrl = TextEditingController();
  final _restoreFileCtrl = TextEditingController();
  final _serverUrlCtrl = TextEditingController();

  List<Map<String, dynamic>> _users = List.empty();
  Map<String, List<Map<String, String>>> _linkedChildrenByParent = {};
  String _userRoleFilter = 'all';
  List<Map<String, dynamic>> _academicYears = List.empty();
  List<Map<String, dynamic>> _terms = List.empty();
  List<Map<String, dynamic>> _examSets = List.empty();

  String _schoolId = 'default_school';
  String _currentUserId = '';
  String _currentUserEmail = '';
  String _currentUserRole = 'school_admin';

  bool get _isAdmin =>
      _currentUserRole == 'school_admin' || _currentUserRole == 'admin';

  String get _activeTermLabel {
    final activeTerm = _terms.where((t) => (t['is_current'] ?? 0) == 1);
    if (activeTerm.isEmpty) return 'No active term';
    final term = activeTerm.first;
    final yearMatch = _academicYears.where(
      (y) => y['id'].toString() == term['academic_year_id'].toString(),
    );
    final yearText =
        yearMatch.isNotEmpty ? (yearMatch.first['name'] ?? '').toString() : '';
    final termText = (term['name'] ?? '').toString();
    return yearText.isNotEmpty ? '$termText · $yearText' : termText;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _loadAllSettings();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _profileScrollCtrl.dispose();
    _usersVertCtrl.dispose();
    _usersHorizCtrl.dispose();
    _termsVertCtrl.dispose();
    _termsHorizCtrl.dispose();
    _examsVertCtrl.dispose();
    _examsHorizCtrl.dispose();
    _backupScrollCtrl.dispose();
    _nameCtrl.dispose();
    _mottoCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _unebCtrl.dispose();
    _logoCtrl.dispose();
    _termEndCtrl.dispose();
    _nextTermCtrl.dispose();
    _backupDirCtrl.dispose();
    _restoreFileCtrl.dispose();
    _serverUrlCtrl.dispose();
    super.dispose();
  }

  String _hashPassword(String plain) =>
      sha256.convert(utf8.encode(plain.trim())).toString();

  bool _isPngOrJpg(Uint8List bytes) {
    final isPng = bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final isJpg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    return isPng || isJpg;
  }

  Uint8List? _safeDecodeBase64Image(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return null;
    try {
      final bytes = base64Decode(cleaned);
      return _isPngOrJpg(bytes) ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  File? _existingLogoFile() {
    final path = _logoCtrl.text.trim();
    if (path.isEmpty) return null;
    try {
      final f = File(path);
      return f.existsSync() ? f : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _pickLogoFile() async {
    final messenger = ScaffoldMessenger.of(context);
    final pickedFiles = await FilePicker.pickFiles(type: FileType.image);
    if (pickedFiles.isEmpty) return;

    final bytes = await pickedFiles.single.readAsBytes();
    if (!_isPngOrJpg(bytes)) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Please select a PNG or JPG image for the school badge.'),
        backgroundColor: _danger,
      ));
      return;
    }
    if (bytes.length > 5 * 1024 * 1024) {
      messenger.showSnackBar(const SnackBar(
        content: Text('School badge image must be under 5 MB.'),
        backgroundColor: _danger,
      ));
      return;
    }

    final isPng = bytes[0] == 0x89 && bytes[1] == 0x50;
    final dbDir = await getDatabasesPath();
    final brandingDir = Directory(p.join(dbDir, 'branding'));
    if (!await brandingDir.exists()) {
      await brandingDir.create(recursive: true);
    }
    final destFile = File(
      p.join(brandingDir.path, 'school_badge.${isPng ? 'png' : 'jpg'}'),
    );
    await destFile.writeAsBytes(bytes, flush: true);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('school_logo_path', destFile.path);

    if (!mounted) return;
    setState(() => _logoCtrl.text = destFile.path);
    widget.onSettingsChanged?.call();
    messenger.showSnackBar(const SnackBar(
      content: Text('School badge / logo updated!'),
      backgroundColor: _teal,
    ));
  }

  Future<void> _removeLogoFile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('school_logo_path');
    if (!mounted) return;
    setState(() => _logoCtrl.text = '');
    widget.onSettingsChanged?.call();
  }

  Future<void> _pickOfficialStamp() async {
    final messenger = ScaffoldMessenger.of(context);
    final pickedFiles = await FilePicker.pickFiles(type: FileType.image);
    if (pickedFiles.isEmpty) return;

    final bytes = await pickedFiles.single.readAsBytes();
    if (!_isPngOrJpg(bytes)) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Please select a PNG or JPG image for the school stamp.'),
        backgroundColor: _danger,
      ));
      return;
    }
    if (bytes.length > 2 * 1024 * 1024) {
      messenger.showSnackBar(const SnackBar(
        content: Text('Stamp image must be under 2 MB.'),
        backgroundColor: _danger,
      ));
      return;
    }

    final encoded = base64Encode(bytes);
    await SchoolBranding.saveOfficialStamp(encoded);
    widget.onSettingsChanged?.call();
    if (!mounted) return;
    setState(() => _officialStampBase64 = encoded);
    messenger.showSnackBar(const SnackBar(
      content: Text('Official school stamp uploaded!'),
      backgroundColor: _teal,
    ));
  }

  Future<void> _loadAllSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final branding = await SchoolBranding.load();
    final db = await LocalDatabase.instance.database;

    final schoolId = prefs.getString('school_id') ?? 'default_school';
    final userId = prefs.getString('user_id') ?? '';
    final userEmail = (prefs.getString('user_email') ?? '').trim().toLowerCase();
    final role = (prefs.getString('user_role') ?? 'school_admin').toLowerCase();

    final existingUsers = await db.query('staff_users', orderBy: 'full_name ASC');
    if (existingUsers.isEmpty) {
      final adminName = prefs.getString('user_name') ?? 'School Administrator';
      final adminEmail = userEmail.isNotEmpty ? userEmail : 'admin@school.ac.ug';
      await db.insert('staff_users', {
        'id': userId.isNotEmpty ? userId : _uuid.v4(),
        'school_id': schoolId,
        'full_name': adminName,
        'email': adminEmail,
        'password_hash': _hashPassword('password123'),
        'role': 'school_admin',
        'phone': branding.phone,
        'is_active': 1,
        'is_synced': 1,
        'updated_at': DateTime.now().toIso8601String(),
      });
    }

    final users = await db.query('staff_users', orderBy: 'full_name ASC');
    final years = await db.query('academic_years', orderBy: 'name DESC');
    final terms = await db.query('terms', orderBy: 'name ASC');
    final examSets = await db.query('exam_sets');
    final defaultBackupDir = await BackupService.getDefaultBackupDirectory();
    final currentApiUrl = await ApiSyncService.getBaseUrl();

    final linkedByParent = <String, List<Map<String, String>>>{};
    try {
      final hasSchool = schoolId.isNotEmpty;
      final guardianRows = await db.query(
        'student_guardians',
        where: hasSchool ? 'school_id = ?' : null,
        whereArgs: hasSchool ? [schoolId] : null,
      );
      if (guardianRows.isNotEmpty) {
        final classRows = await db.query(
          'classes',
          columns: ['id', 'name'],
          where: hasSchool ? 'school_id = ?' : null,
          whereArgs: hasSchool ? [schoolId] : null,
        );
        final classMap = <String, String>{
          for (final c in classRows)
            (c['id'] ?? '').toString(): (c['name'] ?? '').toString(),
        };
        final studentRows = await db.query(
          'students',
          columns: ['id', 'first_name', 'last_name', 'registration_no', 'current_class_id'],
          where: hasSchool ? 'school_id = ?' : null,
          whereArgs: hasSchool ? [schoolId] : null,
        );
        final studentMap = <String, Map<String, String>>{};
        for (final s in studentRows) {
          final sid = (s['id'] ?? '').toString();
          final fn = (s['first_name'] ?? '').toString().trim();
          final ln = (s['last_name'] ?? '').toString().trim();
          final full = '$fn $ln'.trim();
          final cid = (s['current_class_id'] ?? '').toString();
          studentMap[sid] = {
            'id': sid,
            'name': full.isNotEmpty ? full : 'Unnamed Learner',
            'reg': (s['registration_no'] ?? '').toString().trim(),
            'className': classMap[cid] ?? '',
          };
        }
        for (final g in guardianRows) {
          final pid = (g['parent_user_id'] ?? '').toString().trim().toLowerCase();
          final sid = (g['student_id'] ?? '').toString().trim();
          if (pid.isEmpty || sid.isEmpty) continue;
          final info = studentMap[sid];
          if (info == null) continue;
          final list = linkedByParent.putIfAbsent(pid, () => []);
          if (!list.any((item) => item['id'] == sid)) {
            list.add(info);
          }
        }
        for (final list in linkedByParent.values) {
          list.sort((a, b) => (a['name'] ?? '').compareTo(b['name'] ?? ''));
        }
      }
    } catch (_) {
      // Keep users list usable even if guardian table is empty or unavailable.
    }

    if (!mounted) return;
    setState(() {
      _schoolId = schoolId;
      _currentUserId = userId;
      _currentUserEmail = userEmail;
      _currentUserRole = role;

      _nameCtrl.text = branding.schoolName;
      _mottoCtrl.text = branding.motto;
      _addressCtrl.text = branding.address;
      _phoneCtrl.text = branding.phone;
      _emailCtrl.text = branding.email;
      _unebCtrl.text = branding.unebCenterNo;
      _logoCtrl.text = branding.logoPath;
      _termEndCtrl.text = branding.termEndDate;
      _nextTermCtrl.text = branding.nextTermStartDate;
      _showFeesOnReport = branding.showFeesOnReport;
      _officialStampBase64 = branding.officialStampBase64;

      if (_backupDirCtrl.text.trim().isEmpty) _backupDirCtrl.text = defaultBackupDir;
      if (_serverUrlCtrl.text.trim().isEmpty) _serverUrlCtrl.text = currentApiUrl;

      _users = users;
      _linkedChildrenByParent = linkedByParent;
      _academicYears = years;
      _terms = terms;
      _examSets = examSets;
    });
  }

  // ==================== SHARED HELPERS ====================

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'U';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Color _roleColor(String role) {
    switch (role.toLowerCase()) {
      case 'school_admin':
      case 'admin':
        return _navy;
      case 'headteacher':
        return const Color(0xFF0F766E);
      case 'dos':
        return _purple;
      case 'bursar':
        return _teal;
      case 'parent':
        return const Color(0xFF059669);
      default:
        return const Color(0xFF0369A1);
    }
  }

  List<DropdownMenuItem<String>> get _roleMenuItems => const [
        DropdownMenuItem(
          value: 'school_admin',
          child: Text('School Administrator (Full Control)',
              overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'headteacher',
          child: Text('Headteacher (School Oversight)',
              overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'dos',
          child: Text('Director of Studies (Academics & Reports)',
              overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'bursar',
          child: Text('School Bursar (Fees & Receipts)',
              overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'teacher',
          child: Text('Subject / Class Teacher (Marks Entry)',
              overflow: TextOverflow.ellipsis),
        ),
        DropdownMenuItem(
          value: 'parent',
          child: Text('Parent / Guardian (Child Portal)',
              overflow: TextOverflow.ellipsis),
        ),
      ];

  Widget _tag(String label, Color fg, Color bg, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(IconData icon, String title, String subtitle) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: _muted),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: _navy,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: _muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _responsivePair({
    required bool stack,
    required Widget first,
    required Widget second,
  }) {
    if (stack) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [first, const SizedBox(height: 12), second],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: 12),
        Expanded(child: second),
      ],
    );
  }

  Widget _imageUploadCard({
    required String title,
    required String hint,
    required Widget previewWidget,
    required bool hasImage,
    required String uploadLabel,
    required VoidCallback onUpload,
    required VoidCallback onRemove,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 54,
            padding: const EdgeInsets.all(4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _border),
            ),
            child: previewWidget,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: _navy,
                  ),
                ),
                Text(hint, style: const TextStyle(fontSize: 11, color: _muted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: onUpload,
                      icon: const Icon(Icons.upload_rounded, size: 15),
                      label: Text(uploadLabel, style: const TextStyle(fontSize: 12)),
                    ),
                    if (hasImage)
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: onRemove,
                        child: const Text(
                          'Remove',
                          style: TextStyle(color: _danger, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _dialogShell({
    required BuildContext ctx,
    required String title,
    required IconData icon,
    required Widget body,
    required List<Widget> actions,
    double maxWidth = 440,
    Color headerColor = _navy,
  }) {
    final isPhone = MediaQuery.sizeOf(ctx).width < 650;
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isPhone ? 14 : 28,
        vertical: 20,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: MediaQuery.sizeOf(ctx).height * 0.9,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
              decoration: BoxDecoration(
                color: headerColor,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(18)),
              ),
              child: Row(
                children: [
                  Icon(icon, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: Colors.white70),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(isPhone ? 16 : 20),
                child: body,
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                isPhone ? 14 : 20,
                10,
                isPhone ? 14 : 20,
                isPhone ? 14 : 16,
              ),
              decoration: const BoxDecoration(
                color: _surface,
                border: Border(top: BorderSide(color: _border)),
                borderRadius:
                    BorderRadius.vertical(bottom: Radius.circular(18)),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dualScrollTable({
    required ScrollController horiz,
    required ScrollController vert,
    required DataTable table,
  }) {
    return Scrollbar(
      controller: horiz,
      thumbVisibility: true,
      trackVisibility: true,
      child: SingleChildScrollView(
        controller: horiz,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 14),
        child: Scrollbar(
          controller: vert,
          thumbVisibility: true,
          trackVisibility: true,
          notificationPredicate: (n) => n.depth == 1,
          child: SingleChildScrollView(
            controller: vert,
            scrollDirection: Axis.vertical,
            child: table,
          ),
        ),
      ),
    );
  }

  void _disposeControllersLater(List<TextEditingController> controllers) {
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      for (final c in controllers) {
        c.dispose();
      }
    });
  }

  // ==================== DIALOGS ====================

  Future<void> _showAddUserDialog() async {
    if (!_isAdmin) return;
    final messenger = ScaffoldMessenger.of(context);

    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String selectedRole = 'teacher';
    bool obscurePass = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => _dialogShell(
          ctx: ctx,
          title: 'Create Staff User Account',
          icon: Icons.person_add_alt_1_rounded,
          body: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                const SizedBox(height: 12),
                TextFormField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Login Email / Username *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    final entered = (v ?? '').trim().toLowerCase();
                    if (entered.isEmpty || !entered.contains('@')) {
                      return 'Enter a valid email address';
                    }
                    final exists = _users.any((u) =>
                        (u['email'] ?? '').toString().trim().toLowerCase() ==
                        entered);
                    if (exists) {
                      return 'A staff account with this email already exists';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('add_user_role_$selectedRole'),
                  initialValue: selectedRole,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'System Role *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: _roleMenuItems,
                  onChanged: (v) =>
                      setDialogState(() => selectedRole = v ?? 'teacher'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone Contact',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: passCtrl,
                  obscureText: obscurePass,
                  decoration: InputDecoration(
                    labelText: 'Initial Password *',
                    hintText: 'Minimum 6 characters',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscurePass
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                      ),
                      onPressed: () =>
                          setDialogState(() => obscurePass = !obscurePass),
                    ),
                  ),
                  validator: (v) => (v == null || v.trim().length < 6)
                      ? 'Enter at least 6 characters'
                      : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final db = await LocalDatabase.instance.database;
                await db.insert(
                  'staff_users',
                  {
                    'id': _uuid.v4(),
                    'school_id': _schoolId,
                    'full_name': nameCtrl.text.trim(),
                    'email': emailCtrl.text.trim().toLowerCase(),
                    'password_hash': _hashPassword(passCtrl.text),
                    'role': selectedRole,
                    'phone': phoneCtrl.text.trim(),
                    'is_active': 1,
                    'is_synced': 0,
                    'updated_at': DateTime.now().toIso8601String(),
                  },
                  conflictAlgorithm: ConflictAlgorithm.abort,
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                ApiSyncService.scheduleSyncSoon();
                await _loadAllSettings();
                messenger.showSnackBar(const SnackBar(
                  content: Text('Staff user created successfully!'),
                  backgroundColor: _teal,
                ));
              },
              child: const Text('Create Account'),
            ),
          ],
        ),
      ),
    );

    _disposeControllersLater([nameCtrl, emailCtrl, phoneCtrl, passCtrl]);
  }

  Future<void> _showLinkChildrenDialog(Map<String, dynamic> parentUser) async {
    if (!_isAdmin) return;
    final messenger = ScaffoldMessenger.of(context);
    final db = await LocalDatabase.instance.database;
    final parentId = (parentUser['id'] ?? '').toString();
    final parentName = (parentUser['full_name'] ?? 'Parent').toString();
    if (parentId.isEmpty) return;

    final classes = await db.query('classes', where: 'school_id = ?', whereArgs: [_schoolId]);
    final classNames = <String, String>{
      for (final c in classes) (c['id'] ?? '').toString(): (c['name'] ?? '').toString(),
    };
    final students = await db.query(
      'students',
      columns: ['id', 'first_name', 'last_name', 'registration_no', 'current_class_id', 'section'],
      where: 'school_id = ?',
      whereArgs: [_schoolId],
      orderBy: 'first_name ASC, last_name ASC',
    );
    final existingRows = await db.query(
      'student_guardians',
      where: 'school_id = ? AND user_id = ?',
      whereArgs: [_schoolId, parentId],
    );
    final existingByStudent = <String, String>{
      for (final r in existingRows)
        (r['student_id'] ?? '').toString(): (r['id'] ?? '').toString(),
    };
    final selectedIds = existingByStudent.keys.toSet();
    final searchCtrl = TextEditingController();
    String query = '';

    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final q = query.trim().toLowerCase();
          final filtered = students.where((s) {
            if (q.isEmpty) return true;
            final full = '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.toLowerCase();
            final reg = (s['registration_no'] ?? '').toString().toLowerCase();
            return full.contains(q) || reg.contains(q);
          }).toList();

          return _dialogShell(
            ctx: ctx,
            title: 'Link Children · $parentName',
            icon: Icons.family_restroom_rounded,
            body: SizedBox(
              width: 460,
              height: 390,
              child: Column(
                children: [
                  TextField(
                    controller: searchCtrl,
                    onChanged: (v) => setDialogState(() => query = v),
                    decoration: const InputDecoration(
                      hintText: 'Search student name or reg no...',
                      prefixIcon: Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${selectedIds.length} child(ren) linked',
                      style: const TextStyle(fontSize: 12, color: _muted, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No matching students found.'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, idx) {
                              final s = filtered[idx];
                              final sid = (s['id'] ?? '').toString();
                              final name = '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim();
                              final cls = classNames[(s['current_class_id'] ?? '').toString()] ?? 'Unassigned';
                              final reg = (s['registration_no'] ?? '').toString();
                              final checked = selectedIds.contains(sid);
                              return CheckboxListTile(
                                dense: true,
                                value: checked,
                                activeColor: _teal,
                                title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                                subtitle: Text('$cls • $reg', style: const TextStyle(fontSize: 11.5, color: _muted)),
                                onChanged: (v) {
                                  setDialogState(() {
                                    if (v == true) {
                                      selectedIds.add(sid);
                                    } else {
                                      selectedIds.remove(sid);
                                    }
                                  });
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final now = DateTime.now().toIso8601String();
                  final toRemove = existingByStudent.keys.where((sid) => !selectedIds.contains(sid)).toList();
                  final toAdd = selectedIds.where((sid) => !existingByStudent.containsKey(sid)).toList();
                  await db.transaction((txn) async {
                    for (final sid in toRemove) {
                      final linkId = existingByStudent[sid] ?? '';
                      await txn.delete('student_guardians', where: 'id = ?', whereArgs: [linkId]);
                    }
                    for (final sid in toAdd) {
                      await txn.insert(
                        'student_guardians',
                        {
                          'id': _uuid.v4(),
                          'school_id': _schoolId,
                          'user_id': parentId,
                          'student_id': sid,
                          'relationship': 'Parent / Guardian',
                          'is_synced': 0,
                          'updated_at': now,
                        },
                        conflictAlgorithm: ConflictAlgorithm.replace,
                      );
                    }
                  });
                  for (final sid in toRemove) {
                    final linkId = existingByStudent[sid] ?? '';
                    if (linkId.isNotEmpty) {
                      await LocalDatabase.instance.queueDeletion('student_guardians', linkId);
                    }
                  }
                  ApiSyncService.scheduleSyncSoon();
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  messenger.showSnackBar(SnackBar(
                    content: Text('Updated linked children for $parentName (${selectedIds.length} linked).'),
                    backgroundColor: _teal,
                  ));
                },
                child: const Text('Save Links'),
              ),
            ],
          );
        },
      ),
    );
    _disposeControllersLater([searchCtrl]);
  }

  Future<void> _showEditUserDialog(Map<String, dynamic> user) async {
    if (!_isAdmin) return;
    final messenger = ScaffoldMessenger.of(context);

    final userId = (user['id'] ?? '').toString();
    final originalEmail = (user['email'] ?? '').toString().trim().toLowerCase();
    final isSelf = (userId.isNotEmpty && userId == _currentUserId) ||
        (originalEmail.isNotEmpty && originalEmail == _currentUserEmail);

    final formKey = GlobalKey<FormState>();
    final nameCtrl =
        TextEditingController(text: (user['full_name'] ?? '').toString());
    final emailCtrl = TextEditingController(text: originalEmail);
    final phoneCtrl =
        TextEditingController(text: (user['phone'] ?? '').toString());
    const validRoles = [
      'school_admin',
      'headteacher',
      'dos',
      'bursar',
      'teacher',
      'parent',
    ];
    final currentRole = (user['role'] ?? 'teacher').toString().toLowerCase();
    String selectedRole =
        validRoles.contains(currentRole) ? currentRole : 'teacher';

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => _dialogShell(
          ctx: ctx,
          title: 'Edit User & Role',
          icon: Icons.edit_rounded,
          body: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                const SizedBox(height: 12),
                TextFormField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Login Email / Username *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) {
                    final entered = (v ?? '').trim().toLowerCase();
                    if (entered.isEmpty || !entered.contains('@')) {
                      return 'Enter a valid email address';
                    }
                    final exists = _users.any((u) {
                      if ((u['id'] ?? '').toString() == userId) return false;
                      return (u['email'] ?? '')
                              .toString()
                              .trim()
                              .toLowerCase() ==
                          entered;
                    });
                    if (exists) {
                      return 'Another staff account already uses this email';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('edit_user_role_$selectedRole'),
                  initialValue: selectedRole,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'System Role *',
                    helperText: isSelf
                        ? 'You cannot demote your own admin account.'
                        : null,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: _roleMenuItems,
                  onChanged: isSelf
                      ? null
                      : (v) => setDialogState(
                            () => selectedRole = v ?? selectedRole,
                          ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone Contact',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final newName = nameCtrl.text.trim();
                final newEmail = emailCtrl.text.trim().toLowerCase();
                final newPhone = phoneCtrl.text.trim();
                final finalRole = isSelf ? 'school_admin' : selectedRole;
                final db = await LocalDatabase.instance.database;
                await db.update(
                  'staff_users',
                  {
                    'full_name': newName,
                    'email': newEmail,
                    'role': finalRole,
                    'phone': newPhone,
                    'is_synced': 0,
                    'updated_at': DateTime.now().toIso8601String(),
                  },
                  where: 'id = ?',
                  whereArgs: [userId],
                );
                if (isSelf) {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setString('user_name', newName);
                  await prefs.setString('user_email', newEmail);
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadAllSettings();
                widget.onSettingsChanged?.call();
                messenger.showSnackBar(SnackBar(
                  content: Text(
                    'Updated $newName (${finalRole.replaceAll('_', ' ').toUpperCase()})!',
                  ),
                  backgroundColor: _teal,
                ));
              },
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );

    _disposeControllersLater([nameCtrl, emailCtrl, phoneCtrl]);
  }

  Future<void> _showAdminResetPasswordDialog(Map<String, dynamic> user) async {
    if (!_isAdmin) return;
    final messenger = ScaffoldMessenger.of(context);

    final formKey = GlobalKey<FormState>();
    final newPassCtrl = TextEditingController();
    final confirmPassCtrl = TextEditingController();
    bool obscureNew = true;
    bool obscureConfirm = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => _dialogShell(
          ctx: ctx,
          title: 'Reset Password · ${user['full_name']}',
          icon: Icons.lock_reset_rounded,
          body: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: newPassCtrl,
                  obscureText: obscureNew,
                  decoration: InputDecoration(
                    labelText: 'New Password *',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscureNew
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                      ),
                      onPressed: () =>
                          setDialogState(() => obscureNew = !obscureNew),
                    ),
                  ),
                  validator: (v) => (v == null || v.trim().length < 6)
                      ? 'Minimum 6 characters'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: confirmPassCtrl,
                  obscureText: obscureConfirm,
                  decoration: InputDecoration(
                    labelText: 'Confirm New Password *',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscureConfirm
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                      ),
                      onPressed: () => setDialogState(
                        () => obscureConfirm = !obscureConfirm,
                      ),
                    ),
                  ),
                  validator: (v) =>
                      v != newPassCtrl.text ? 'Passwords do not match' : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: _navy,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.lock_reset_rounded, size: 18),
              label: const Text('Update Password'),
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                final db = await LocalDatabase.instance.database;
                await db.update(
                  'staff_users',
                  {
                    'password_hash': _hashPassword(newPassCtrl.text),
                    'is_synced': 0,
                    'updated_at': DateTime.now().toIso8601String(),
                  },
                  where: 'id = ?',
                  whereArgs: [user['id']],
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                ApiSyncService.scheduleSyncSoon();
                await _loadAllSettings();
                messenger.showSnackBar(SnackBar(
                  content: Text('Password reset for ${user['full_name']}!'),
                  backgroundColor: _teal,
                ));
              },
            ),
          ],
        ),
      ),
    );

    _disposeControllersLater([newPassCtrl, confirmPassCtrl]);
  }

  Future<void> _toggleUserActive(Map<String, dynamic> u, bool isActive) async {
    final db = await LocalDatabase.instance.database;
    await db.update(
      'staff_users',
      {
        'is_active': isActive ? 0 : 1,
        'is_synced': 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [u['id']],
    );
    await _loadAllSettings();
  }

  Future<void> _setActiveTerm(Map<String, dynamic> t) async {
    final db = await LocalDatabase.instance.database;
    await db.transaction((txn) async {
      await txn.update('academic_years', {'is_current': 0});
      await txn.update('terms', {'is_current': 0});
      await txn.update('academic_years', {'is_current': 1},
          where: 'id = ?', whereArgs: [t['academic_year_id']]);
      await txn.update('terms', {'is_current': 1},
          where: 'id = ?', whereArgs: [t['id']]);
    });
    await _loadAllSettings();
    widget.onSettingsChanged?.call();
  }

  Future<void> _showAddTermDialog() async {
    final yearCtrl = TextEditingController(text: '${DateTime.now().year}');
    final termNameCtrl = TextEditingController(text: 'Term 1');
    bool makeActive = true;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => _dialogShell(
          ctx: ctx,
          title: 'Add Academic Year & Term',
          icon: Icons.calendar_month_rounded,
          maxWidth: 400,
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: yearCtrl,
                decoration: const InputDecoration(
                  labelText: 'Academic Year (e.g. 2026)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: termNameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Term Name (e.g. Term 1, Term 2, Term 3)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: _teal,
                title: const Text(
                  'Set as Current Active Term',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                value: makeActive,
                onChanged: (v) => setDialogState(() => makeActive = v ?? true),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                final yearText = yearCtrl.text.trim();
                final termText = termNameCtrl.text.trim();
                if (yearText.isEmpty || termText.isEmpty) return;

                final db = await LocalDatabase.instance.database;
                String yearId;
                final existingYears = await db.query(
                  'academic_years',
                  where: 'name = ?',
                  whereArgs: [yearText],
                );

                await db.transaction((txn) async {
                  if (makeActive) {
                    await txn.update('academic_years', {'is_current': 0});
                    await txn.update('terms', {'is_current': 0});
                  }
                  if (existingYears.isNotEmpty) {
                    yearId = existingYears.first['id'] as String;
                    if (makeActive) {
                      await txn.update('academic_years', {'is_current': 1},
                          where: 'id = ?', whereArgs: [yearId]);
                    }
                  } else {
                    yearId = _uuid.v4();
                    await txn.insert('academic_years', {
                      'id': yearId,
                      'school_id': _schoolId,
                      'name': yearText,
                      'is_current': makeActive ? 1 : 0,
                    });
                  }
                  await txn.insert('terms', {
                    'id': _uuid.v4(),
                    'school_id': _schoolId,
                    'academic_year_id': yearId,
                    'name': termText,
                    'is_current': makeActive ? 1 : 0,
                  });
                });

                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                await _loadAllSettings();
                widget.onSettingsChanged?.call();
              },
              child: const Text('Save Term'),
            ),
          ],
        ),
      ),
    );

    _disposeControllersLater([yearCtrl, termNameCtrl]);
  }

  Future<void> _showAddExamSetDialog() async {
    final activeTerms =
        _terms.where((t) => (t['is_current'] ?? 0) == 1).toList();
    final targetTermId = activeTerms.isNotEmpty
        ? activeTerms.first['id'] as String
        : (_terms.isNotEmpty ? _terms.first['id'] as String : '');

    if (targetTermId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Please create an Academic Year & Term first.'),
      ));
      return;
    }

    final nameCtrl = TextEditingController(text: 'End of Term Assessment');
    await showDialog(
      context: context,
      builder: (ctx) => _dialogShell(
        ctx: ctx,
        title: 'Create Assessment / Exam Set',
        icon: Icons.assignment_add,
        maxWidth: 400,
        body: TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Exam Set Name *',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _teal,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final db = await LocalDatabase.instance.database;
              await db.insert('exam_sets', {
                'id': _uuid.v4(),
                'school_id': _schoolId,
                'term_id': targetTermId,
                'name': nameCtrl.text.trim(),
                'weight_percentage': 100.0,
              });
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              await _loadAllSettings();
              widget.onSettingsChanged?.call();
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );

    _disposeControllersLater([nameCtrl]);
  }

  Future<void> _toggleExamMarksLock(Map<String, dynamic> exam, bool lock) async {
    final examName = (exam['name'] ?? 'Exam Set').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _dialogShell(
        ctx: ctx,
        title: lock ? 'Lock Marks for $examName?' : 'Unlock Marks for $examName?',
        icon: lock ? Icons.lock_rounded : Icons.lock_open_rounded,
        headerColor: lock ? _danger : _success,
        maxWidth: 420,
        body: Text(
          lock
              ? 'Locking prevents teachers from modifying marks in "$examName" until unlocked by an admin.'
              : 'Unlocking allows teachers to resume editing marks in "$examName".',
          style: const TextStyle(fontSize: 13.5, height: 1.45, color: _navy),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: lock ? _danger : _success,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(lock ? 'Lock Marks' : 'Unlock Marks'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final db = await LocalDatabase.instance.database;
    await db.update(
      'marks',
      {
        'is_locked': lock ? 1 : 0,
        'is_synced': 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'exam_set_id = ?',
      whereArgs: [exam['id']],
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(lock
          ? 'All marks locked for $examName.'
          : 'All marks unlocked for $examName.'),
      backgroundColor: lock ? _danger : _teal,
    ));
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    final isPhone = MediaQuery.sizeOf(context).width < 650;
    final pad = isPhone ? 12.0 : 22.0;

    return Padding(
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isPhone) ...[
            _buildPhoneHeaderBanner(),
            const SizedBox(height: 10),
          ],
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 8,
                ),
              ],
            ),
            child: TabBar(
              controller: _tabController,
              isScrollable: !isPhone,
              tabAlignment: isPhone ? TabAlignment.fill : TabAlignment.start,
              labelColor: _navy,
              unselectedLabelColor: _muted,
              indicatorColor: _teal,
              indicatorWeight: 3,
              labelPadding: isPhone
                  ? const EdgeInsets.symmetric(horizontal: 2)
                  : const EdgeInsets.symmetric(horizontal: 16),
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: isPhone ? 10.5 : 13,
              ),
              unselectedLabelStyle: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: isPhone ? 10.5 : 13,
              ),
              tabs: isPhone
                  ? const [
                      Tab(icon: Icon(Icons.business_rounded, size: 18), text: 'School'),
                      Tab(icon: Icon(Icons.manage_accounts_rounded, size: 18), text: 'Users'),
                      Tab(icon: Icon(Icons.calendar_month_rounded, size: 18), text: 'Terms'),
                      Tab(icon: Icon(Icons.lock_clock_rounded, size: 18), text: 'Locks'),
                      Tab(icon: Icon(Icons.backup_rounded, size: 18), text: 'Backup'),
                    ]
                  : const [
                      Tab(
                        icon: Icon(Icons.business_rounded, size: 18),
                        text: 'School Profile & Letterhead',
                      ),
                      Tab(
                        icon: Icon(Icons.manage_accounts_rounded, size: 18),
                        text: 'Users & Passwords',
                      ),
                      Tab(
                        icon: Icon(Icons.calendar_month_rounded, size: 18),
                        text: 'Academic Years & Terms',
                      ),
                      Tab(
                        icon: Icon(Icons.lock_clock_rounded, size: 18),
                        text: 'Exam Sets & Mark Locks',
                      ),
                      Tab(
                        icon: Icon(Icons.backup_rounded, size: 18),
                        text: 'Backup, Server & Restore',
                      ),
                    ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildSchoolProfileTab(isPhone),
                _buildUsersPasswordsTab(isPhone),
                _buildAcademicTermsTab(isPhone),
                _buildExamLocksTab(isPhone),
                _buildBackupRestoreTab(isPhone),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneHeaderBanner() {
    final schoolName = _nameCtrl.text.trim().isEmpty
        ? 'SkulEdu Secondary School'
        : _nameCtrl.text.trim();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_navy, Color(0xFF144266)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.settings_rounded, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  schoolName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$_activeTermLabel · ${_users.length} users',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                    fontSize: 11.2,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              _isAdmin ? 'ADMIN' : _currentUserRole.toUpperCase(),
              style: const TextStyle(
                color: Color(0xFF7FFFD4),
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// TAB 1: White-Label School Ownership, Badge & Official Stamp
  Widget _buildSchoolProfileTab(bool isPhone) {
    final logoFile = _existingLogoFile();
    final stampBytes = _safeDecodeBase64Image(_officialStampBase64);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isPhone ? 14 : 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.025), blurRadius: 10),
        ],
      ),
      child: Scrollbar(
        controller: _profileScrollCtrl,
        thumbVisibility: !isPhone,
        trackVisibility: !isPhone,
        child: SingleChildScrollView(
          controller: _profileScrollCtrl,
          padding: EdgeInsets.only(right: isPhone ? 0 : 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'School Ownership & Letterhead',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _navy,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'Appears automatically on Report Cards, Official Receipts, Fee Statements, ID Cards, and the App Header.',
                  style: TextStyle(fontSize: 12.2, color: _muted),
                ),
                const Divider(height: 22),
                TextField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Official School Name *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _mottoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'School Motto',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _addressCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Postal & Physical Address',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                _responsivePair(
                  stack: isPhone,
                  first: TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone Contact(s)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  second: TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Official Email',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _unebCtrl,
                  decoration: const InputDecoration(
                    labelText: 'UNEB Center No.',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                _responsivePair(
                  stack: isPhone,
                  first: _imageUploadCard(
                    title: 'School Badge / Logo',
                    hint: 'PNG or JPG (max 5 MB)',
                    previewWidget: logoFile != null
                        ? Image.file(logoFile, fit: BoxFit.contain)
                        : const Icon(Icons.school_outlined, color: _muted),
                    hasImage: logoFile != null,
                    uploadLabel: logoFile == null ? 'Choose Badge' : 'Change Badge',
                    onUpload: _pickLogoFile,
                    onRemove: _removeLogoFile,
                  ),
                  second: _imageUploadCard(
                    title: 'Official School Stamp',
                    hint: 'PNG or JPG (max 2 MB)',
                    previewWidget: stampBytes != null
                        ? Image.memory(stampBytes, fit: BoxFit.contain)
                        : const Icon(Icons.verified_outlined, color: _muted),
                    hasImage: stampBytes != null,
                    uploadLabel:
                        stampBytes == null ? 'Upload Stamp' : 'Replace Stamp',
                    onUpload: _pickOfficialStamp,
                    onRemove: () async {
                      await SchoolBranding.saveOfficialStamp('');
                      widget.onSettingsChanged?.call();
                      if (!mounted) return;
                      setState(() => _officialStampBase64 = '');
                    },
                  ),
                ),
                const SizedBox(height: 12),
                _responsivePair(
                  stack: isPhone,
                  first: TextField(
                    controller: _termEndCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Current Term Closing Date',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  second: TextField(
                    controller: _nextTermCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Next Term Opening Date',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _border),
                  ),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeThumbColor: _teal,
                    title: const Text(
                      'Print Fee Balances on Report Cards',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: _navy,
                      ),
                    ),
                    value: _showFeesOnReport,
                    onChanged: (v) => setState(() => _showFeesOnReport = v),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: isPhone ? double.infinity : null,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _navy,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: () async {
                      await SchoolBranding.save(
                        schoolName: _nameCtrl.text.trim().isEmpty
                            ? 'SkulEdu Secondary School'
                            : _nameCtrl.text.trim(),
                        motto: _mottoCtrl.text.trim(),
                        address: _addressCtrl.text.trim(),
                        phone: _phoneCtrl.text.trim(),
                        email: _emailCtrl.text.trim(),
                        unebCenterNo: _unebCtrl.text.trim(),
                        logoPath: _logoCtrl.text.trim(),
                        termEndDate: _termEndCtrl.text.trim(),
                        nextTermStartDate: _nextTermCtrl.text.trim(),
                        showFeesOnReport: _showFeesOnReport,
                      );
                      widget.onSettingsChanged?.call();
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text('School Ownership & Letterhead settings saved!'),
                        backgroundColor: _teal,
                      ));
                    },
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: const Text(
                      'Save School Ownership Settings',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Map<String, String>> _childrenForParent(Map<String, dynamic> u) {
    final pid = (u['id'] ?? '').toString().trim().toLowerCase();
    if (pid.isEmpty) return const [];
    return _linkedChildrenByParent[pid] ?? const [];
  }

  String _formatChildLabel(Map<String, String> c) {
    final name = (c['name'] ?? 'Learner').trim();
    final cls = (c['className'] ?? '').trim();
    return cls.isNotEmpty ? '$name ($cls)' : name;
  }

  Future<void> _showLinkedParentsOverviewDialog() async {
    final parents = _users
        .where((u) => (u['role'] ?? '').toString().toLowerCase() == 'parent')
        .toList();
    final linkedCount = parents.where((p) => _childrenForParent(p).isNotEmpty).length;
    final unlinkedCount = parents.length - linkedCount;

    await showDialog(
      context: context,
      builder: (ctx) => _dialogShell(
        ctx: ctx,
        title: 'Linked Parents ($linkedCount/${parents.length})',
        icon: Icons.family_restroom_rounded,
        body: SizedBox(
          width: 520,
          height: 390,
          child: parents.isEmpty
              ? _emptyState(
                  Icons.family_restroom_outlined,
                  'No parent accounts yet',
                  'Add a user with the Parent role to link learners.',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _tag(
                          '$linkedCount LINKED',
                          const Color(0xFF059669),
                          const Color(0xFFECFDF5),
                        ),
                        if (unlinkedCount > 0)
                          _tag(
                            '$unlinkedCount NOT LINKED',
                            const Color(0xFFB45309),
                            const Color(0xFFFFFBEB),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ListView.separated(
                        itemCount: parents.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final p = parents[i];
                          final children = _childrenForParent(p);
                          final isLinked = children.isNotEmpty;
                          final accent = isLinked
                              ? const Color(0xFF059669)
                              : const Color(0xFFB45309);
                          final tint = isLinked
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFFFFBEB);

                          return Container(
                            padding: const EdgeInsets.all(11),
                            decoration: BoxDecoration(
                              color: tint,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.28),
                              ),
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
                                            (p['full_name'] ?? 'Parent').toString(),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13.5,
                                              color: _navy,
                                            ),
                                          ),
                                          Text(
                                            (p['email'] ?? '-').toString(),
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              color: _muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (_isAdmin)
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor: _navy,
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                        ),
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _showLinkChildrenDialog(p);
                                        },
                                        icon: const Icon(Icons.link_rounded, size: 15),
                                        label: Text(
                                          isLinked ? 'Manage' : 'Link',
                                          style: const TextStyle(fontSize: 11.5),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                if (!isLinked)
                                  Text(
                                    'Not linked to any learner yet',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: accent,
                                    ),
                                  )
                                else
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 5,
                                    children: children.map((c) {
                                      final reg = (c['reg'] ?? '').trim();
                                      final label = reg.isNotEmpty
                                          ? '${_formatChildLabel(c)} • $reg'
                                          : _formatChildLabel(c);
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                            color: accent.withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: Text(
                                          label,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: _navy,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _navy,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _userFilterChip(String value, String label, {bool warn = false}) {
    final selected = _userRoleFilter == value;
    final activeColor = warn ? const Color(0xFFB45309) : _navy;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : activeColor,
        ),
      ),
      selected: selected,
      selectedColor: activeColor,
      backgroundColor: warn ? const Color(0xFFFFFBEB) : _surface,
      side: BorderSide(
        color: selected
            ? activeColor
            : (warn ? const Color(0xFFF59E0B).withValues(alpha: 0.5) : _border),
      ),
      visualDensity: VisualDensity.compact,
      showCheckmark: false,
      onSelected: (_) => setState(() => _userRoleFilter = value),
    );
  }

  /// TAB 2: Admin Staff User Management, Roles & Password Resets
  Widget _buildUsersPasswordsTab(bool isPhone) {
    final parentUsers = _users
        .where((u) => (u['role'] ?? '').toString().toLowerCase() == 'parent')
        .toList();
    final staffOnlyCount = _users.length - parentUsers.length;
    final linkedParentsCount =
        parentUsers.where((u) => _childrenForParent(u).isNotEmpty).length;
    final unlinkedParentsCount = parentUsers.length - linkedParentsCount;

    final filteredUsers = _users.where((u) {
      final isParent = (u['role'] ?? '').toString().toLowerCase() == 'parent';
      switch (_userRoleFilter) {
        case 'staff':
          return !isParent;
        case 'parents':
          return isParent;
        case 'unlinked_parents':
          return isParent && _childrenForParent(u).isEmpty;
        default:
          return true;
      }
    }).toList();

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isPhone ? 12 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.025), blurRadius: 10),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isPhone
                    ? 'Accounts (${_users.length})'
                    : 'Staff & Parent Accounts, System Roles & Access Control',
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: _navy,
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF059669),
                      side: const BorderSide(color: Color(0xFF059669)),
                      visualDensity: isPhone
                          ? VisualDensity.compact
                          : VisualDensity.standard,
                    ),
                    onPressed: _showLinkedParentsOverviewDialog,
                    icon: const Icon(Icons.family_restroom_rounded, size: 17),
                    label: Text(
                      'Linked Parents ($linkedParentsCount/${parentUsers.length})',
                    ),
                  ),
                  if (_isAdmin)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _teal,
                        foregroundColor: Colors.white,
                        visualDensity: isPhone
                            ? VisualDensity.compact
                            : VisualDensity.standard,
                      ),
                      onPressed: _showAddUserDialog,
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
                      label: Text(isPhone ? 'Add User' : 'Add Staff User'),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _userFilterChip('all', 'All (${_users.length})'),
              _userFilterChip('staff', 'Staff ($staffOnlyCount)'),
              _userFilterChip('parents', 'Parents (${parentUsers.length})'),
              if (parentUsers.isNotEmpty)
                _userFilterChip(
                  'unlinked_parents',
                  'Unlinked ($unlinkedParentsCount)',
                  warn: unlinkedParentsCount > 0,
                ),
            ],
          ),
          const Divider(height: 18),
          Expanded(
            child: filteredUsers.isEmpty
                ? _emptyState(
                    Icons.manage_accounts_outlined,
                    'No matching accounts',
                    _userRoleFilter == 'unlinked_parents'
                        ? 'Every parent account is linked to at least one learner.'
                        : 'Create an account or switch the filter above.',
                  )
                : isPhone
                    ? ListView.separated(
                        itemCount: filteredUsers.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, i) => _buildUserMobileCard(filteredUsers[i]),
                      )
                    : _dualScrollTable(
                        horiz: _usersHorizCtrl,
                        vert: _usersVertCtrl,
                        table: DataTable(
                          headingRowColor: WidgetStateProperty.all(_surface),
                          columns: const [
                            DataColumn(
                              label: Text('Full Name',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Email / Login',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Role',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Linked Children',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Status',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Admin Controls',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ],
                          rows: filteredUsers.map((u) {
                            final isActive = (u['is_active'] ?? 1) == 1;
                            final rowId = (u['id'] ?? '').toString();
                            final rowEmail = (u['email'] ?? '')
                                .toString()
                                .trim()
                                .toLowerCase();
                            final isSelf =
                                (rowId.isNotEmpty && rowId == _currentUserId) ||
                                    (rowEmail.isNotEmpty &&
                                        rowEmail == _currentUserEmail);
                            final role = (u['role'] ?? 'teacher').toString();
                            final isParent = role.toLowerCase() == 'parent';
                            final linkedChildren = isParent
                                ? _childrenForParent(u)
                                : const <Map<String, String>>[];

                            return DataRow(cells: [
                              DataCell(Text(
                                isSelf
                                    ? '${u['full_name'] ?? '-'} (You)'
                                    : (u['full_name'] ?? '-').toString(),
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              )),
                              DataCell(Text((u['email'] ?? '-').toString())),
                              DataCell(_tag(
                                role.replaceAll('_', ' ').toUpperCase(),
                                _roleColor(role),
                                _roleColor(role).withValues(alpha: 0.1),
                              )),
                              DataCell(
                                !isParent
                                    ? const Text('—', style: TextStyle(color: _muted))
                                    : linkedChildren.isEmpty
                                        ? _tag(
                                            'NOT LINKED',
                                            const Color(0xFFB45309),
                                            const Color(0xFFFFFBEB),
                                          )
                                        : ConstrainedBox(
                                            constraints: const BoxConstraints(maxWidth: 230),
                                            child: Text(
                                              linkedChildren.map(_formatChildLabel).join(', '),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF059669),
                                              ),
                                            ),
                                          ),
                              ),
                              DataCell(_tag(
                                isActive ? 'ACTIVE' : 'SUSPENDED',
                                isActive ? _success : _danger,
                                isActive ? _successBg : _dangerBg,
                              )),
                              DataCell(
                                _isAdmin
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (isParent) ...[
                                            OutlinedButton.icon(
                                              onPressed: () => _showLinkChildrenDialog(u),
                                              icon: const Icon(Icons.family_restroom_rounded, size: 16),
                                              label: Text(
                                                linkedChildren.isEmpty
                                                    ? 'Link Children'
                                                    : 'Children (${linkedChildren.length})',
                                                style: const TextStyle(fontSize: 12),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                          ],
                                          OutlinedButton.icon(
                                            onPressed: () =>
                                                _showEditUserDialog(u),
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                              size: 16,
                                            ),
                                            label: const Text(
                                              'Edit / Role',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          OutlinedButton.icon(
                                            onPressed: () =>
                                                _showAdminResetPasswordDialog(u),
                                            icon: const Icon(
                                              Icons.lock_reset_rounded,
                                              size: 16,
                                            ),
                                            label: const Text(
                                              'Reset Password',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          TextButton(
                                            onPressed: isSelf
                                                ? null
                                                : () => _toggleUserActive(
                                                      u,
                                                      isActive,
                                                    ),
                                            child: Text(
                                              isSelf
                                                  ? 'Current Admin'
                                                  : (isActive
                                                      ? 'Suspend'
                                                      : 'Activate'),
                                              style: TextStyle(
                                                color: isSelf
                                                    ? Colors.grey
                                                    : (isActive
                                                        ? _danger
                                                        : _success),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : const Text(
                                        'Admin Only',
                                        style: TextStyle(
                                          color: _muted,
                                          fontSize: 12,
                                        ),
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

  Widget _buildUserMobileCard(Map<String, dynamic> u) {
    final isActive = (u['is_active'] ?? 1) == 1;
    final rowId = (u['id'] ?? '').toString();
    final rowEmail = (u['email'] ?? '').toString().trim().toLowerCase();
    final isSelf = (rowId.isNotEmpty && rowId == _currentUserId) ||
        (rowEmail.isNotEmpty && rowEmail == _currentUserEmail);
    final name = (u['full_name'] ?? '-').toString();
    final role = (u['role'] ?? 'teacher').toString();
    final roleColor = _roleColor(role);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isSelf ? _teal.withValues(alpha: 0.45) : _border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: roleColor.withValues(alpha: 0.12),
                child: Text(
                  _initials(name),
                  style: TextStyle(
                    color: roleColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isSelf ? '$name (You)' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w700,
                        color: _navy,
                      ),
                    ),
                    Text(
                      (u['email'] ?? '-').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.8, color: _muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _tag(
                role.replaceAll('_', ' ').toUpperCase(),
                roleColor,
                roleColor.withValues(alpha: 0.1),
              ),
              _tag(
                isActive ? 'ACTIVE' : 'SUSPENDED',
                isActive ? _success : _danger,
                isActive ? _successBg : _dangerBg,
              ),
            ],
          ),
          if (role.toLowerCase() == 'parent') ...[
            const SizedBox(height: 8),
            Builder(builder: (_) {
              final linkedChildren = _childrenForParent(u);
              final isLinked = linkedChildren.isNotEmpty;
              final accent = isLinked
                  ? const Color(0xFF059669)
                  : const Color(0xFFB45309);
              final tint = isLinked
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFFFBEB);
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: accent.withValues(alpha: 0.3)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      isLinked ? Icons.verified_user_outlined : Icons.warning_amber_rounded,
                      size: 15,
                      color: accent,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isLinked
                            ? 'Linked (${linkedChildren.length}): ${linkedChildren.map(_formatChildLabel).join(', ')}'
                            : 'No child linked yet',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
          if (_isAdmin) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _showEditUserDialog(u),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit User & Role'),
              ),
            ),
            if (role.toLowerCase() == 'parent') ...[
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _showLinkChildrenDialog(u),
                  icon: const Icon(Icons.family_restroom_rounded, size: 16),
                  label: Text(
                    _childrenForParent(u).isEmpty
                        ? 'Link Children'
                        : 'Link Children (${_childrenForParent(u).length})',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _showAdminResetPasswordDialog(u),
                    icon: const Icon(Icons.lock_reset_rounded, size: 16),
                    label: const Text('Reset Pass'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: isSelf
                          ? _muted
                          : (isActive ? _danger : _success),
                      side: BorderSide(
                        color: isSelf
                            ? _border
                            : (isActive
                                ? _danger.withValues(alpha: 0.35)
                                : _success.withValues(alpha: 0.35)),
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed:
                        isSelf ? null : () => _toggleUserActive(u, isActive),
                    icon: Icon(
                      isActive
                          ? Icons.pause_circle_outline_rounded
                          : Icons.play_circle_outline_rounded,
                      size: 16,
                    ),
                    label: Text(
                      isSelf
                          ? 'Current Admin'
                          : (isActive ? 'Suspend' : 'Activate'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// TAB 3: Academic Years & Active Term Control
  Widget _buildAcademicTermsTab(bool isPhone) {
    final yearNameById = {
      for (final y in _academicYears)
        y['id'].toString(): (y['name'] ?? '').toString(),
    };

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isPhone ? 12 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.025), blurRadius: 10),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isPhone
                      ? 'Academic Terms (${_terms.length})'
                      : 'Academic Years & Active Term Switcher',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: _navy,
                  ),
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  visualDensity: isPhone
                      ? VisualDensity.compact
                      : VisualDensity.standard,
                ),
                onPressed: _showAddTermDialog,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
                label: Text(isPhone ? 'Add Term' : 'Add Year / Term'),
              ),
            ],
          ),
          const Divider(height: 18),
          Expanded(
            child: _terms.isEmpty
                ? _emptyState(
                    Icons.calendar_today_outlined,
                    'No academic terms yet',
                    'Add an academic year and term to activate billing and marks.',
                  )
                : isPhone
                    ? ListView.separated(
                        itemCount: _terms.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final t = _terms[i];
                          final isCurrent = (t['is_current'] ?? 0) == 1;
                          final yearText =
                              yearNameById[t['academic_year_id'].toString()] ??
                                  '-';
                          return Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? _teal.withValues(alpha: 0.06)
                                  : _surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isCurrent ? _teal : _border,
                                width: isCurrent ? 1.4 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        (t['name'] ?? '-').toString(),
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          color: _navy,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Academic Year $yearText',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: _muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isCurrent)
                                  _tag(
                                    'ACTIVE TERM',
                                    _success,
                                    _successBg,
                                    icon: Icons.check_circle_rounded,
                                  )
                                else
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: _navy,
                                      foregroundColor: Colors.white,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    onPressed: () => _setActiveTerm(t),
                                    child: const Text(
                                      'Set Active',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      )
                    : _dualScrollTable(
                        horiz: _termsHorizCtrl,
                        vert: _termsVertCtrl,
                        table: DataTable(
                          headingRowColor: WidgetStateProperty.all(_surface),
                          columns: const [
                            DataColumn(
                              label: Text('Academic Year',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Term',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Status',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Action',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ],
                          rows: _terms.map((t) {
                            final isCurrent = (t['is_current'] ?? 0) == 1;
                            return DataRow(cells: [
                              DataCell(Text(
                                yearNameById[t['academic_year_id'].toString()] ??
                                    '-',
                              )),
                              DataCell(Text(
                                (t['name'] ?? '-').toString(),
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              )),
                              DataCell(_tag(
                                isCurrent ? 'ACTIVE TERM' : 'INACTIVE',
                                isCurrent ? _success : _muted,
                                isCurrent ? _successBg : _surface,
                              )),
                              DataCell(
                                isCurrent
                                    ? const Text(
                                        'Currently Selected',
                                        style: TextStyle(
                                          color: _teal,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      )
                                    : ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: _navy,
                                          foregroundColor: Colors.white,
                                        ),
                                        onPressed: () => _setActiveTerm(t),
                                        child: const Text(
                                          'Set as Active Term',
                                          style: TextStyle(fontSize: 12),
                                        ),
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

  /// TAB 4: Exam Sets & Mark Locking Control
  Widget _buildExamLocksTab(bool isPhone) {
    final termNameById = {
      for (final t in _terms) t['id'].toString(): (t['name'] ?? '').toString(),
    };

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isPhone ? 12 : 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.025), blurRadius: 10),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isPhone
                      ? 'Exam Sets (${_examSets.length})'
                      : 'Exam Sets & Mark Entry Lock Control',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: _navy,
                  ),
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  visualDensity: isPhone
                      ? VisualDensity.compact
                      : VisualDensity.standard,
                ),
                onPressed: _showAddExamSetDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(isPhone ? 'New Set' : 'New Exam Set'),
              ),
            ],
          ),
          const Divider(height: 18),
          Expanded(
            child: _examSets.isEmpty
                ? _emptyState(
                    Icons.lock_clock_outlined,
                    'No exam sets created yet',
                    'Add an assessment set to manage mark entry locking.',
                  )
                : isPhone
                    ? ListView.separated(
                        itemCount: _examSets.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final e = _examSets[i];
                          final termLabel =
                              termNameById[(e['term_id'] ?? '').toString()] ??
                                  '-';
                          return Container(
                            padding: const EdgeInsets.all(13),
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
                                      child: Text(
                                        (e['name'] ?? '-').toString(),
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: _navy,
                                        ),
                                      ),
                                    ),
                                    _tag(termLabel, _navy, Colors.white),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor: _danger,
                                          side: BorderSide(
                                            color:
                                                _danger.withValues(alpha: 0.35),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () =>
                                            _toggleExamMarksLock(e, true),
                                        icon: const Icon(
                                          Icons.lock_outline_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Lock Marks'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor: _success,
                                          side: BorderSide(
                                            color: _success
                                                .withValues(alpha: 0.35),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        onPressed: () =>
                                            _toggleExamMarksLock(e, false),
                                        icon: const Icon(
                                          Icons.lock_open_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('Unlock Marks'),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      )
                    : _dualScrollTable(
                        horiz: _examsHorizCtrl,
                        vert: _examsVertCtrl,
                        table: DataTable(
                          headingRowColor: WidgetStateProperty.all(_surface),
                          columns: const [
                            DataColumn(
                              label: Text('Assessment / Exam Set',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Term',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                            DataColumn(
                              label: Text('Lock / Unlock Marks',
                                  style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ],
                          rows: _examSets.map((e) {
                            final termLabel =
                                termNameById[(e['term_id'] ?? '').toString()] ??
                                    '-';
                            return DataRow(cells: [
                              DataCell(Text(
                                (e['name'] ?? '-').toString(),
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              )),
                              DataCell(Text(termLabel)),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: _danger,
                                      ),
                                      onPressed: () =>
                                          _toggleExamMarksLock(e, true),
                                      icon: const Icon(
                                        Icons.lock_outline_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Lock Marks',
                                          style: TextStyle(fontSize: 12)),
                                    ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: _success,
                                      ),
                                      onPressed: () =>
                                          _toggleExamMarksLock(e, false),
                                      icon: const Icon(
                                        Icons.lock_open_rounded,
                                        size: 16,
                                      ),
                                      label: const Text('Unlock Marks',
                                          style: TextStyle(fontSize: 12)),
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

  /// TAB 5: Offline SQLite Backup, Cloud Sync Server URL & Disaster Recovery
  Widget _buildBackupRestoreTab(bool isPhone) {
    return Scrollbar(
      controller: _backupScrollCtrl,
      thumbVisibility: !isPhone,
      trackVisibility: !isPhone,
      child: SingleChildScrollView(
        controller: _backupScrollCtrl,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _settingsSectionCard(
                icon: Icons.cloud_sync_rounded,
                iconColor: _navy,
                title: 'Cloud Sync Server Endpoint',
                subtitle:
                    'Configure the Laravel API endpoint (online or school LAN) used to push and pull records.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _serverUrlCtrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Sync API Base URL',
                        hintText: 'https://skuledu-api.onrender.com/api',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: isPhone
                          ? Alignment.center
                          : Alignment.centerLeft,
                      child: SizedBox(
                        width: isPhone ? double.infinity : null,
                        height: 44,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _navy,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () async {
                            final raw = _serverUrlCtrl.text.trim();
                            if (raw.isEmpty ||
                                (!raw.startsWith('http://') &&
                                    !raw.startsWith('https://'))) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Please enter a valid URL starting with http:// or https://',
                                  ),
                                  backgroundColor: _danger,
                                ),
                              );
                              return;
                            }
                            await ApiSyncService.setBaseUrl(raw);
                            final normalized = await ApiSyncService.getBaseUrl();
                            _serverUrlCtrl.text = normalized;
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Sync server updated to: $normalized',
                                ),
                                backgroundColor: _teal,
                              ),
                            );
                          },
                          icon: const Icon(Icons.cloud_done_outlined, size: 18),
                          label: const Text(
                            'Save Sync Server URL',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _settingsSectionCard(
                icon: Icons.download_rounded,
                iconColor: _teal,
                title: 'Export Offline Backup (.db)',
                subtitle:
                    'Save a flushed local snapshot of all learners, marks, fee structures, and receipts to a folder or USB drive.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _backupDirCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Backup Destination Folder Path',
                        hintText: r'C:\SkulEdu_Backups',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: isPhone
                          ? Alignment.center
                          : Alignment.centerLeft,
                      child: SizedBox(
                        width: isPhone ? double.infinity : null,
                        height: 44,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _teal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () async {
                            try {
                              final destPath = await BackupService.exportBackup(
                                customDirectory: _backupDirCtrl.text.trim(),
                              );
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Backup saved to: $destPath'),
                                  backgroundColor: _teal,
                                  duration: const Duration(seconds: 6),
                                ),
                              );
                            } catch (e) {
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Backup failed: $e'),
                                  backgroundColor: _danger,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text(
                            'Export Local Backup (.db)',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _settingsSectionCard(
                icon: Icons.restore_rounded,
                iconColor: _danger,
                borderColor: _danger.withValues(alpha: 0.25),
                bgColor: _dangerBg.withValues(alpha: 0.45),
                title: 'Restore From Backup File',
                subtitle:
                    'Replaces all current offline data on this device with the selected .db backup file.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _restoreFileCtrl,
                      decoration: const InputDecoration(
                        filled: true,
                        fillColor: Colors.white,
                        labelText: 'Full Path to Backup .db File',
                        hintText:
                            r'C:\SkulEdu_Backups\SkulEdu_Backup_20261217_120000.db',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: isPhone
                          ? Alignment.center
                          : Alignment.centerLeft,
                      child: SizedBox(
                        width: isPhone ? double.infinity : null,
                        height: 44,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: _danger,
                            side: BorderSide(
                              color: _danger.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => _dialogShell(
                                ctx: ctx,
                                title: 'Overwrite Live Database?',
                                icon: Icons.warning_amber_rounded,
                                headerColor: _danger,
                                maxWidth: 420,
                                body: const Text(
                                  'Restoring will replace all current offline data on this device with the selected backup file. This cannot be undone. Continue?',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.45,
                                    color: _navy,
                                  ),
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
                                    ),
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('Restore Now'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm != true) return;

                            try {
                              await BackupService.restoreBackup(
                                _restoreFileCtrl.text,
                              );
                              await _loadAllSettings();
                              widget.onSettingsChanged?.call();
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Database restored and reloaded successfully!',
                                  ),
                                  backgroundColor: _teal,
                                ),
                              );
                            } catch (e) {
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Restore error: $e'),
                                  backgroundColor: _danger,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.restore_rounded, size: 18),
                          label: const Text(
                            'Restore From Backup File',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingsSectionCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Widget child,
    Color? borderColor,
    Color? bgColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bgColor ?? Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor ?? _border),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 8),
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
                  color: iconColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(fontSize: 12, color: _muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}