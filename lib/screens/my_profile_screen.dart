import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/media_signature_helper.dart';
import '../utils/school_branding.dart';

class MyProfileScreen extends StatefulWidget {
  final VoidCallback? onProfileUpdated;

  const MyProfileScreen({
    super.key,
    this.onProfileUpdated,
  });

  @override
  State<MyProfileScreen> createState() => _MyProfileScreenState();
}

class _MyProfileScreenState extends State<MyProfileScreen> {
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
  static const _surface = Color(0xFFF8FAFC);
  static const _border = Color(0xFFE2E8F0);
  static const _muted = Color(0xFF64748B);
  static const _pageBg = Color(0xFFF4F7FB);

  final _formKey = GlobalKey<FormState>();
  final _uuid = const Uuid();

  final _nameCtrl = TextEditingController();
  final _roleTitleCtrl = TextEditingController();
  final _departmentCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _qualificationCtrl = TextEditingController();
  final _ninCtrl = TextEditingController();
  final _regNoCtrl = TextEditingController();
  final _emergencyCtrl = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _hasUnsavedChanges = false;
  bool _suppressDirtyListener = false;

  String _schoolId = 'default_school';
  String _userId = '';
  String _userEmail = '';
  String _userRole = 'teacher';
  String _profileId = '';
  String _staffNo = '';
  String _staffCategory = 'teaching';
  String _contractType = 'full_time';
  String _status = 'active';

  String _photoBase64 = '';
  String _signatureBase64 = '';
  String _headteacherSigBase64 = '';

  SchoolBranding? _branding;
  Map<String, dynamic>? _existingProfileRow;
  Map<String, dynamic>? _existingUserRow;

  bool get _canEditStaffMeta => const [
        'admin',
        'school_admin',
        'headteacher',
        'dos',
        'bursar',
      ].contains(_userRole);

  bool get _canEditHeadteacherSignature => const [
        'admin',
        'school_admin',
        'headteacher',
      ].contains(_userRole);

  int get _readinessDoneCount {
    var done = 0;
    if (_photoBase64.isNotEmpty &&
        MediaSignatureHelper.decodeBase64Safe(_photoBase64) != null) {
      done++;
    }
    if (_signatureBase64.isNotEmpty &&
        MediaSignatureHelper.decodeBase64Safe(_signatureBase64) != null) {
      done++;
    }
    if (_phoneCtrl.text.trim().isNotEmpty) done++;
    if (_ninCtrl.text.trim().isNotEmpty ||
        _regNoCtrl.text.trim().isNotEmpty) {
      done++;
    }
    return done;
  }

  @override
  void initState() {
    super.initState();
    for (final c in [
      _nameCtrl,
      _roleTitleCtrl,
      _departmentCtrl,
      _phoneCtrl,
      _qualificationCtrl,
      _ninCtrl,
      _regNoCtrl,
      _emergencyCtrl,
    ]) {
      c.addListener(_refreshPreview);
    }
    _loadProfile();
  }

  void _refreshPreview() {
    if (mounted && !_isLoading && !_suppressDirtyListener) {
      setState(() {
        _hasUnsavedChanges = true;
      });
    }
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _roleTitleCtrl,
      _departmentCtrl,
      _phoneCtrl,
      _qualificationCtrl,
      _ninCtrl,
      _regNoCtrl,
      _emergencyCtrl,
    ]) {
      c.removeListener(_refreshPreview);
      c.dispose();
    }
    super.dispose();
  }

  String _defaultRoleTitle(String role) {
    switch (role.toLowerCase()) {
      case 'headteacher':
        return 'Headteacher';
      case 'dos':
        return 'Director of Studies';
      case 'bursar':
        return 'School Bursar';
      case 'school_admin':
      case 'admin':
        return 'School Administrator';
      default:
        return 'Subject Teacher';
    }
  }

  String _defaultCategory(String role) {
    if (role == 'bursar' || role == 'school_admin' || role == 'admin') {
      return 'administrative';
    }
    return 'teaching';
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    _suppressDirtyListener = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final db = await LocalDatabase.instance.database;
      final branding = await SchoolBranding.load();

      _schoolId = (prefs.getString('school_id') ?? 'default_school').trim();
      _userId = (prefs.getString('user_id') ?? '').trim();
      _userEmail = (prefs.getString('user_email') ?? '').trim().toLowerCase();
      _userRole = (prefs.getString('user_role') ?? 'teacher').trim().toLowerCase();
      final sessionName = (prefs.getString('user_name') ?? '').trim();

      Map<String, dynamic>? userRow;
      if (_userId.isNotEmpty) {
        final byId = await db.query(
          'staff_users',
          where: 'id = ? AND school_id = ?',
          whereArgs: [_userId, _schoolId],
          limit: 1,
        );
        if (byId.isNotEmpty) userRow = byId.first;
      }
      if (userRow == null && _userEmail.isNotEmpty) {
        final byEmail = await db.query(
          'staff_users',
          where: 'LOWER(email) = ? AND school_id = ?',
          whereArgs: [_userEmail, _schoolId],
          limit: 1,
        );
        if (byEmail.isNotEmpty) {
          userRow = byEmail.first;
          if (_userId.isEmpty) {
            _userId = (userRow['id'] ?? '').toString();
          }
        }
      }

      Map<String, dynamic>? profileRow;
      if (_userId.isNotEmpty) {
        final byUserId = await db.query(
          'staff_profiles',
          where: 'user_id = ? AND school_id = ?',
          whereArgs: [_userId, _schoolId],
          limit: 1,
        );
        if (byUserId.isNotEmpty) profileRow = byUserId.first;
      }
      if (profileRow == null && _userEmail.isNotEmpty) {
        final byEmail = await db.query(
          'staff_profiles',
          where: 'LOWER(email) = ? AND school_id = ?',
          whereArgs: [_userEmail, _schoolId],
          limit: 1,
        );
        if (byEmail.isNotEmpty) profileRow = byEmail.first;
      }

      String staffNo = (profileRow?['staff_no'] ?? '').toString().trim();
      if (staffNo.isEmpty) {
        final countRes = await db.rawQuery(
          'SELECT COUNT(*) FROM staff_profiles WHERE school_id = ?',
          [_schoolId],
        );
        final nextSeq = (Sqflite.firstIntValue(countRes) ?? 0) + 1;
        staffNo =
            'STF/${DateTime.now().year}/${nextSeq.toString().padLeft(3, '0')}';
      }

      _existingUserRow = userRow;
      _existingProfileRow = profileRow;
      _branding = branding;
      _headteacherSigBase64 = branding.headteacherSignatureBase64;

      _profileId = (profileRow?['id'] ?? '').toString().trim().isNotEmpty
          ? profileRow!['id'].toString()
          : _uuid.v4();
      _staffNo = staffNo;
      _staffCategory =
          (profileRow?['staff_category'] ?? _defaultCategory(_userRole))
              .toString();
      _contractType = (profileRow?['contract_type'] ?? 'full_time').toString();
      _status = (profileRow?['status'] ?? 'active').toString();

      _nameCtrl.text = (profileRow?['full_name'] ??
              userRow?['full_name'] ??
              (sessionName.isNotEmpty ? sessionName : 'Staff Member'))
          .toString();
      _roleTitleCtrl.text =
          (profileRow?['role_title'] ?? _defaultRoleTitle(_userRole))
              .toString();
      _departmentCtrl.text = (profileRow?['department'] ?? '').toString();
      _phoneCtrl.text =
          (profileRow?['phone'] ?? userRow?['phone'] ?? '').toString();
      _qualificationCtrl.text =
          (profileRow?['qualification'] ?? '').toString();
      _ninCtrl.text = (profileRow?['nin'] ?? '').toString();
      _regNoCtrl.text = (profileRow?['teacher_reg_no'] ?? '').toString();
      _emergencyCtrl.text =
          (profileRow?['emergency_contact'] ?? '').toString();
      _photoBase64 = (profileRow?['photo_base64'] ?? '').toString();
      _signatureBase64 = (profileRow?['signature_base64'] ?? '').toString();
      _hasUnsavedChanges = false;
    } finally {
      _suppressDirtyListener = false;
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _pickPhoto() async {
    final encoded = await MediaSignatureHelper.pickAndEncodePassportPhotoBase64();
    if (!mounted || encoded == null) return;
    setState(() {
      _photoBase64 = encoded;
      _hasUnsavedChanges = true;
    });
    _showSnack('Passport photo ready. Tap "Save Profile & Signature" to persist.');
  }

  Future<void> _pickSignatureUpload() async {
    final encoded = await MediaSignatureHelper.pickAndEncodeSignatureBase64();
    if (!mounted || encoded == null) return;
    setState(() {
      _signatureBase64 = encoded;
      _hasUnsavedChanges = true;
    });
    _showSnack('Signature uploaded. Tap "Save Profile & Signature" to persist.');
  }

  Future<void> _drawSignature() async {
    final encoded = await MediaSignatureHelper.showSignaturePadDialog(
      context,
      title: 'Draw Personal Signature',
      subtitle:
          'This signature prints on your Staff ID card and matches your official staff profile.',
    );
    if (!mounted || encoded == null) return;
    setState(() {
      _signatureBase64 = encoded;
      _hasUnsavedChanges = true;
    });
    _showSnack('Signature captured. Tap "Save Profile & Signature" to persist.');
  }
  Future<void> _updateHeadteacherSignature({required bool draw}) async {
    final String? encoded;
    if (draw) {
      final picker = MediaSignatureHelper.showSignaturePadDialog(
        context,
        title: 'Headteacher / Issuing Authority Signature',
        subtitle:
            'This issuing authority signature appears on all Student & Staff ID cards.',
      );
      encoded = await picker;
    } else {
      encoded = await MediaSignatureHelper.pickAndEncodeSignatureBase64();
    }
    if (!mounted || encoded == null) return;
    await SchoolBranding.saveHeadteacherSignature(encoded);
    final updatedBranding = await SchoolBranding.load();
    if (!mounted) return;
    setState(() {
      _headteacherSigBase64 = encoded!;
      _branding = updatedBranding;
    });
    _showSnack('Headteacher / Issuing Authority signature saved for ID cards.');
  }

  Future<void> _saveProfile() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      final db = await LocalDatabase.instance.database;
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().toIso8601String();

      final fullName = _nameCtrl.text.trim();
      final phone = _phoneCtrl.text.trim();
      final roleTitle = _roleTitleCtrl.text.trim().isEmpty
          ? _defaultRoleTitle(_userRole)
          : _roleTitleCtrl.text.trim();

      final profileData = <String, dynamic>{
        'id': _profileId,
        'school_id': _schoolId,
        'user_id': _userId.isNotEmpty
            ? _userId
            : _existingProfileRow?['user_id']?.toString(),
        'staff_no': _staffNo,
        'full_name': fullName,
        'staff_category':
            _existingProfileRow?['staff_category'] ?? _staffCategory,
        'role_title': _canEditStaffMeta
            ? roleTitle
            : (_existingProfileRow?['role_title'] ?? roleTitle),
        'department': _departmentCtrl.text.trim(),
        'phone': phone,
        'email': _userEmail.isNotEmpty
            ? _userEmail
            : (_existingProfileRow?['email'] ?? ''),
        'qualification': _qualificationCtrl.text.trim(),
        'nin': _ninCtrl.text.trim().toUpperCase(),
        'teacher_reg_no': _regNoCtrl.text.trim().toUpperCase(),
        'emergency_contact': _emergencyCtrl.text.trim(),
        'photo_base64': _photoBase64,
        'signature_base64': _signatureBase64,
        'contract_type':
            _existingProfileRow?['contract_type'] ?? _contractType,
        'base_salary': _existingProfileRow?['base_salary'] ?? 0.0,
        'allowances': _existingProfileRow?['allowances'] ?? 0.0,
        'nssf_deduction': _existingProfileRow?['nssf_deduction'] ?? 0.0,
        'paye_deduction': _existingProfileRow?['paye_deduction'] ?? 0.0,
        'payment_method':
            _existingProfileRow?['payment_method'] ?? 'bank_transfer',
        'account_details': _existingProfileRow?['account_details'],
        'status': _existingProfileRow?['status'] ?? _status,
        'is_synced': 0,
        'updated_at': now,
      };

      await db.insert(
        'staff_profiles',
        profileData,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

      if (_existingUserRow != null) {
        await db.update(
          'staff_users',
          {
            'full_name': fullName,
            'phone': phone,
            'is_synced': 0,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [_existingUserRow!['id']],
        );
      }

      await prefs.setString('user_name', fullName);
      widget.onProfileUpdated?.call();

      if (mounted) {
        setState(() {
          _existingProfileRow = profileData;
          _hasUnsavedChanges = false;
        });
        _showSnack(
          'Profile & signature saved! Your ID card now reflects these exact details.',
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Failed to save profile: $e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? _danger : _teal,
      ),
    );
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'ST';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _openIdCardPreviewModal() async {
    await showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          backgroundColor: _pageBg,
          appBar: AppBar(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            title: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'My Staff ID Preview',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                Text(
                  'CR80 Ugandan Standard · Front & Back',
                  style: TextStyle(fontSize: 11.5, color: Colors.white70),
                ),
              ],
            ),
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(ctx),
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: _buildLiveIdPreviewCard(inModal: true),
              ),
            ),
          ),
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
        const SizedBox(width: 12),
        Expanded(child: second),
      ],
    );
  }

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
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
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

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isPhone = width < 650;
        final isWide = width >= 980;
        final formColumn = _buildProfileFormCard(isPhone: isPhone);

        if (isPhone) {
          return Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPhoneHeroBanner(),
                      if (_hasUnsavedChanges) ...[
                        const SizedBox(height: 10),
                        _buildUnsavedBanner(),
                      ],
                      const SizedBox(height: 12),
                      formColumn,
                    ],
                  ),
                ),
              ),
              _buildStickyPhoneSaveBar(),
            ],
          );
        }

        final previewColumn = _buildLiveIdPreviewCard();
        return SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildDesktopHeaderBanner(showPreviewButton: !isWide),
              if (_hasUnsavedChanges) ...[
                const SizedBox(height: 12),
                _buildUnsavedBanner(),
              ],
              const SizedBox(height: 18),
              if (isWide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: formColumn),
                    const SizedBox(width: 20),
                    Expanded(flex: 5, child: previewColumn),
                  ],
                )
              else ...[
                formColumn,
                const SizedBox(height: 20),
                previewColumn,
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildUnsavedBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: _warnBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _amber.withValues(alpha: 0.35)),
      ),
      child: const Row(
        children: [
          Icon(Icons.edit_note_rounded, size: 18, color: _warn),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'You have unsaved changes. Save to update your Staff ID card.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _warn,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneHeroBanner() {
    final photoBytes = MediaSignatureHelper.decodeBase64Safe(_photoBase64);
    final displayName =
        _nameCtrl.text.trim().isEmpty ? 'Staff Member' : _nameCtrl.text.trim();
    final roleTitle = _roleTitleCtrl.text.trim().isEmpty
        ? _defaultRoleTitle(_userRole)
        : _roleTitleCtrl.text.trim();
    final done = _readinessDoneCount;
    final pct = done / 4;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_navy, Color(0xFF144266)],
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
              CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                backgroundImage:
                    photoBytes != null ? MemoryImage(photoBytes) : null,
                child: photoBytes == null
                    ? Text(
                        _initials(displayName),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$roleTitle · $_staffNo',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 11.8,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: _navy,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                onPressed: _openIdCardPreviewModal,
                icon: const Icon(Icons.credit_card_rounded, size: 15),
                label: const Text(
                  'ID Card',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ID Card Readiness',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$done of 4 complete',
                style: const TextStyle(
                  color: Color(0xFF7FFFD4),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 6,
              backgroundColor: Colors.white.withValues(alpha: 0.16),
              valueColor: const AlwaysStoppedAnimation<Color>(_teal),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStickyPhoneSaveBar() {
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _navy,
                  side: const BorderSide(color: _border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _openIdCardPreviewModal,
                icon: const Icon(Icons.visibility_rounded, size: 17),
                label: const Text(
                  'Preview',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _hasUnsavedChanges ? _teal : _navy,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _isSaving ? null : _saveProfile,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded, size: 18),
                  label: Text(
                    _isSaving ? 'Saving...' : 'Save Profile & Sig',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopHeaderBanner({bool showPreviewButton = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_navy, Color(0xFF144266)],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.badge_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'My Staff Profile & Official ID Signature',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Unified with Staff ID Cards — all details, passport photo, and signature below appear identically on your printed ID card.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
          if (showPreviewButton) ...[
            const SizedBox(width: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.4)),
              ),
              onPressed: _openIdCardPreviewModal,
              icon: const Icon(Icons.credit_card_rounded, size: 16),
              label: const Text('Preview ID'),
            ),
          ],
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  _staffNo,
                  style: const TextStyle(
                    color: Color(0xFF7FFFD4),
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                Text(
                  _userRole.toUpperCase(),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.8),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileFormCard({required bool isPhone}) {
    final photoBytes = MediaSignatureHelper.decodeBase64Safe(_photoBase64);
    final sigBytes = MediaSignatureHelper.decodeBase64Safe(_signatureBase64);
    final htSigBytes =
        MediaSignatureHelper.decodeBase64Safe(_headteacherSigBase64);

    return Card(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _border),
      ),
      child: Padding(
        padding: EdgeInsets.all(isPhone ? 14 : 20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '1. Passport Photo & Signature',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _navy,
                      ),
                    ),
                  ),
                  _tag(
                    photoBytes != null ? 'Photo OK' : 'Missing',
                    photoBytes != null ? _success : _warn,
                    photoBytes != null ? _successBg : _warnBg,
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Photo Row (Compact on phone)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: isPhone ? 86 : 112,
                    height: isPhone ? 104 : 132,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: photoBytes != null ? _teal : _border,
                        width: photoBytes != null ? 1.5 : 1,
                      ),
                    ),
                    child: photoBytes != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(11),
                            child: Image.memory(
                              photoBytes,
                              fit: BoxFit.cover,
                            ),
                          )
                        : Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CircleAvatar(
                                radius: isPhone ? 20 : 24,
                                backgroundColor: _navy.withValues(alpha: 0.1),
                                child: Text(
                                  _initials(_nameCtrl.text),
                                  style: TextStyle(
                                    color: _navy,
                                    fontSize: isPhone ? 13 : 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              const Text(
                                'No Photo',
                                style: TextStyle(fontSize: 10.5, color: _muted),
                              ),
                            ],
                          ),
                  ),
                  SizedBox(width: isPhone ? 12 : 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Official Passport Photo',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: _navy,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Clear headshot on a plain background. Auto-compressed for fast sync.',
                          style: TextStyle(fontSize: 11.5, color: _muted),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _navy,
                                foregroundColor: Colors.white,
                                visualDensity: isPhone
                                    ? VisualDensity.compact
                                    : VisualDensity.standard,
                              ),
                              onPressed: _pickPhoto,
                              icon: const Icon(Icons.upload_rounded, size: 16),
                              label: Text(
                                photoBytes == null ? 'Upload' : 'Change',
                              ),
                            ),
                            if (photoBytes != null)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: _danger,
                                  side: BorderSide(
                                    color: _danger.withValues(alpha: 0.3),
                                  ),
                                  visualDensity: isPhone
                                      ? VisualDensity.compact
                                      : VisualDensity.standard,
                                ),
                                onPressed: () => setState(() {
                                  _photoBase64 = '';
                                  _hasUnsavedChanges = true;
                                }),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 16,
                                ),
                                label: const Text('Remove'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Signature Card
              Container(
                padding: EdgeInsets.all(isPhone ? 12 : 14),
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
                        const Icon(Icons.draw_rounded, size: 18, color: _navy),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            "Bearer's Signature (On ID Card)",
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: _navy,
                            ),
                          ),
                        ),
                        if (sigBytes != null)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => setState(() {
                              _signatureBase64 = '';
                              _hasUnsavedChanges = true;
                            }),
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: _danger,
                            ),
                            label: const Text(
                              'Clear',
                              style: TextStyle(color: _danger, fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 76,
                      width: double.infinity,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: sigBytes != null
                          ? Padding(
                              padding: const EdgeInsets.all(6),
                              child: Image.memory(
                                sigBytes,
                                fit: BoxFit.contain,
                              ),
                            )
                          : const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                'No signature saved yet — draw on screen or upload PNG/JPG',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: _muted,
                                  fontStyle: FontStyle.italic,
                                ),
                              ),
                            ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _teal,
                            foregroundColor: Colors.white,
                            visualDensity: isPhone
                                ? VisualDensity.compact
                                : VisualDensity.standard,
                          ),
                          onPressed: _drawSignature,
                          icon: const Icon(Icons.gesture_rounded, size: 16),
                          label: const Text('Draw Signature'),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: isPhone
                                ? VisualDensity.compact
                                : VisualDensity.standard,
                          ),
                          onPressed: _pickSignatureUpload,
                          icon: const Icon(Icons.image_outlined, size: 16),
                          label: const Text('Upload Image'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              const Text(
                '2. Staff Identity & Contact Particulars',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 12),

              _responsivePair(
                stack: isPhone,
                first: TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name (as printed on ID) *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                second: TextFormField(
                  controller: _roleTitleCtrl,
                  enabled: _canEditStaffMeta,
                  decoration: InputDecoration(
                    labelText: 'Designation / Title',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    helperText: _canEditStaffMeta
                        ? null
                        : 'Managed by Administration / HR',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _responsivePair(
                stack: isPhone,
                first: TextFormField(
                  controller: _departmentCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Department (e.g. Sciences)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                second: TextFormField(
                  controller: _qualificationCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Qualification (e.g. B.Ed)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _responsivePair(
                stack: isPhone,
                first: TextFormField(
                  controller: _ninCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'National ID (NIN)',
                    hintText: 'CM9000000000XX',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                second: TextFormField(
                  controller: _regNoCtrl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'MoES / Teacher Reg No.',
                    hintText: 'GT/2020/1234',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _responsivePair(
                stack: isPhone,
                first: TextFormField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Personal Phone Number',
                    hintText: '+256 7XX XXX XXX',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                second: TextFormField(
                  controller: _emergencyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Emergency / Next of Kin',
                    hintText: 'Name & Tel (Back of ID)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),

              if (_canEditHeadteacherSignature) ...[
                const SizedBox(height: 18),
                Container(
                  padding: EdgeInsets.all(isPhone ? 12 : 14),
                  decoration: BoxDecoration(
                    color: _warnBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _amber.withValues(alpha: 0.32)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.verified_user_rounded,
                            color: _amber,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Headteacher Issuing Signature',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                color: _navy,
                              ),
                            ),
                          ),
                          _tag(
                            htSigBytes == null ? 'Not Set' : 'Active',
                            htSigBytes == null ? _warn : _success,
                            htSigBytes == null ? Colors.white : _successBg,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        htSigBytes == null
                            ? 'Printed at bottom-right of all Student & Staff ID cards.'
                            : 'Configured — active on all Student & Staff ID cards.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () =>
                                _updateHeadteacherSignature(draw: true),
                            icon: const Icon(Icons.draw_rounded, size: 15),
                            label: const Text('Draw'),
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () =>
                                _updateHeadteacherSignature(draw: false),
                            icon: const Icon(Icons.upload_rounded, size: 15),
                            label: const Text('Upload'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              if (!isPhone) ...[
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _hasUnsavedChanges ? _teal : _navy,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _isSaving ? null : _saveProfile,
                    icon: _isSaving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_rounded),
                    label: Text(
                      _isSaving
                          ? 'Saving Profile...'
                          : 'Save Profile & Signature',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLiveIdPreviewCard({bool inModal = false}) {
    final branding = _branding;
    final schoolName = branding?.schoolName ?? 'SkulEdu Secondary School';
    final motto = branding?.motto ?? '';
    final address = branding?.address ?? '';
    final schoolPhone = branding?.phone ?? '';
    final logoBytes = branding?.loadLogoBytes();
    final photoBytes = MediaSignatureHelper.decodeBase64Safe(_photoBase64);
    final sigBytes = MediaSignatureHelper.decodeBase64Safe(_signatureBase64);
    final htSigBytes =
        MediaSignatureHelper.decodeBase64Safe(_headteacherSigBase64);

    final fullName =
        _nameCtrl.text.trim().isEmpty ? 'Staff Member' : _nameCtrl.text.trim();
    final roleTitle = _roleTitleCtrl.text.trim().isEmpty
        ? _defaultRoleTitle(_userRole)
        : _roleTitleCtrl.text.trim();
    final dept = _departmentCtrl.text.trim();
    final nin = _ninCtrl.text.trim();
    final regNo = _regNoCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final emergency = _emergencyCtrl.text.trim();
    final qual = _qualificationCtrl.text.trim();
    final validYear = DateTime.now().year + 1;

    final inner = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!inModal) ...[
          Row(
            children: [
              const Icon(Icons.credit_card_rounded, color: _navy, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Live Ugandan Staff ID Preview',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: _navy,
                  ),
                ),
              ),
              _tag(
                'CR80',
                _teal,
                _teal.withValues(alpha: 0.12),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        const Text(
          'FRONT SIDE',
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
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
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
                      color: _staffGreen,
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
                                : const Icon(
                                    Icons.school_rounded,
                                    size: 20,
                                    color: _staffGreen,
                                  ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  schoolName.toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                if (motto.isNotEmpty)
                                  Text(
                                    '"$motto"',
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
                              color: _amber,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: const Text(
                              'STAFF ID',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(height: 3, color: _amber),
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
                                      color: const Color(0xFFEAF3EF),
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                        color: _staffGreen,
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
                                              _initials(fullName),
                                              style: const TextStyle(
                                                fontSize: 24,
                                                fontWeight: FontWeight.w900,
                                                color: _staffGreen,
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
                                        _previewField('Staff No', _staffNo),
                                        _previewField(
                                          'Role',
                                          dept.isNotEmpty
                                              ? '$roleTitle | $dept'
                                              : roleTitle,
                                        ),
                                        if (nin.isNotEmpty)
                                          _previewField('NIN', nin),
                                        if (regNo.isNotEmpty)
                                          _previewField('MoES Reg', regNo),
                                        if (phone.isNotEmpty)
                                          _previewField('Tel', phone),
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
                                  child: _signatureBox(
                                    label: "Holder's Signature",
                                    bytes: sigBytes,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: _signatureBox(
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
                            'Valid Until: Dec $validYear',
                            style: const TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: _navy,
                            ),
                          ),
                          Text(
                            _status.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w800,
                              color: _staffGreen,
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
          'BACK SIDE',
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
                      color: _staffGreen,
                      alignment: Alignment.center,
                      child: const Text(
                        'OFFICIAL STAFF IDENTIFICATION - PROPERTY NOTICE',
                        style: TextStyle(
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
                              'This identity card remains the property of $schoolName. If found, please return immediately to ${address.isNotEmpty ? address : "the School Administration"}${schoolPhone.isNotEmpty ? " or call $schoolPhone" : ""}.',
                              style: TextStyle(
                                fontSize: 9.5,
                                height: 1.4,
                                color: Colors.grey.shade800,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _previewField(
                              'Emergency / Next of Kin',
                              emergency.isNotEmpty
                                  ? emergency
                                  : (phone.isNotEmpty ? phone : 'Not set'),
                            ),
                            if (qual.isNotEmpty)
                              _previewField('Qualification', qual),
                            if (_userEmail.isNotEmpty)
                              _previewField('Email', _userEmail),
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
                                      'Issued: ${DateTime.now().year}',
                                      style: TextStyle(
                                        fontSize: 8,
                                        color: Colors.grey.shade700,
                                      ),
                                    ),
                                    Text(
                                      'Card Ref: $_staffNo',
                                      style: const TextStyle(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                        color: _navy,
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

    if (inModal) return inner;

    return Card(
      elevation: 0,
      color: Colors.white,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: inner,
      ),
    );
  }

  Widget _previewField(String label, String value) {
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

  Widget _signatureBox({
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
}