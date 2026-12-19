import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';
import '../utils/media_signature_helper.dart';
import '../utils/responsive_ui.dart';
import '../utils/school_branding.dart';
import 'id_cards_screen.dart';
import 'student_detail_screen.dart';

class StudentsScreen extends StatefulWidget {
  final VoidCallback? onDataChanged;
  const StudentsScreen({super.key, this.onDataChanged});

  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _uuid = const Uuid();
  final _searchController = TextEditingController();

  final ScrollController _tableHorizCtrl = ScrollController();
  final ScrollController _tableVertCtrl = ScrollController();

  List<Map<String, dynamic>> _allStudents = List.empty();
  List<Map<String, dynamic>> _filteredStudents = List.empty();
  List<Map<String, dynamic>> _classes = List.empty();
  List<Map<String, dynamic>> _streams = List.empty();
  Map<String, String> _classNames = {};
  Map<String, String> _streamNames = {};

  String? _filterClassId;
  String? _filterStreamId;
  String _filterSection = 'all';
  String _filterStatus = 'active';
  String _userRole = 'school_admin';
  bool _isDemoMode = false;
  bool _showMobileFilters = false;

  bool get _canPromoteClasses =>
      {'school_admin', 'admin', 'dos'}.contains(_userRole) || _isDemoMode;

  bool get _canDeleteStudents =>
      {'school_admin', 'admin'}.contains(_userRole) || _isDemoMode;

  int get _activeFilterCount {
    var count = 0;
    if (_filterClassId != null) count++;
    if (_filterStreamId != null) count++;
    if (_filterSection != 'all') count++;
    if (_filterStatus != 'active') count++;
    return count;
  }

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tableHorizCtrl.dispose();
    _tableVertCtrl.dispose();
    super.dispose();
  }

  String _initialsOf(String fullName) {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'ST';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final db = await LocalDatabase.instance.database;
    final schoolId = (prefs.getString('school_id') ?? '').trim();
    final hasSchool = schoolId.isNotEmpty;

    final classes = await db.query(
      'classes',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'sort_order ASC',
    );
    final classMap = <String, String>{};
    for (final c in classes) {
      classMap[c['id'].toString()] = (c['name'] ?? '').toString();
    }

    final streams = await db.query(
      'streams',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'name ASC',
    );
    final streamMap = <String, String>{};
    for (final st in streams) {
      streamMap[st['id'].toString()] = (st['name'] ?? '').toString();
    }

    final students = await db.query(
      'students',
      where: hasSchool ? 'school_id = ?' : null,
      whereArgs: hasSchool ? [schoolId] : null,
      orderBy: 'last_name ASC, first_name ASC',
    );

    if (!mounted) return;
    setState(() {
      _userRole =
          (prefs.getString('user_role') ?? 'school_admin').toLowerCase();
      _isDemoMode = prefs.getBool('is_pitch_demo_mode') ?? false;
      _classes = classes;
      _streams = streams;
      _classNames = classMap;
      _streamNames = streamMap;
      _allStudents = students;
      if (_filterClassId != null &&
          !classes.any((c) => c['id'].toString() == _filterClassId)) {
        _filterClassId = null;
      }
      if (_filterStreamId != null &&
          !streams.any((st) => st['id'].toString() == _filterStreamId)) {
        _filterStreamId = null;
      }
    });

    _applyFilters();
  }

  void _applyFilters() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      _filteredStudents = _allStudents.where((s) {
        final matchesClass =
            _filterClassId == null || s['current_class_id'] == _filterClassId;
        final matchesStream = _filterStreamId == null ||
            s['current_stream_id']?.toString() == _filterStreamId;
        final section = (s['section'] ?? 'day').toString().toLowerCase();
        final matchesSection =
            _filterSection == 'all' || section == _filterSection;
        final status = (s['status'] ?? 'active').toString().toLowerCase();
        final matchesStatus =
            _filterStatus == 'all' || status == _filterStatus;

        final fullName =
            '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.toLowerCase();
        final regNo = (s['registration_no'] ?? '').toString().toLowerCase();
        final phone = (s['guardian_phone'] ?? '').toString().toLowerCase();
        final matchesSearch = query.isEmpty ||
            fullName.contains(query) ||
            regNo.contains(query) ||
            phone.contains(query);

        return matchesClass &&
            matchesStream &&
            matchesSection &&
            matchesStatus &&
            matchesSearch;
      }).toList();
    });
  }

  String? _validatePhoneNumber(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Guardian phone number is required';
    }
    final cleaned = value.trim().replaceAll(' ', '');
    final ugPhoneRegex = RegExp(r'^(?:\+256|0)7\d{8}$');
    if (!ugPhoneRegex.hasMatch(cleaned)) {
      return 'Enter a valid Ugandan phone (e.g. 0772123456 or +256772123456)';
    }
    return null;
  }

  String _generateTempRegNo(String schoolName) {
    final prefix = schoolName
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w.substring(0, 1).toUpperCase())
        .join();
    final safePrefix = prefix.isEmpty ? 'SKL' : prefix;
    final year = DateTime.now().year;
    final existingRegs = _allStudents
        .map((s) => (s['registration_no'] ?? '').toString().trim().toLowerCase())
        .toSet();

    int nextNum = _allStudents.length + 1;
    String candidate =
        '$safePrefix/$year/${nextNum.toString().padLeft(3, '0')}';
    while (existingRegs.contains(candidate.toLowerCase())) {
      nextNum++;
      candidate = '$safePrefix/$year/${nextNum.toString().padLeft(3, '0')}';
    }
    return candidate;
  }

  Future<Directory> _resolveExportDirectory() async {
    final home =
        Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      final docsDir = Directory(p.join(home, 'Documents', 'SkulEdu_Exports'));
      if (!await docsDir.exists()) {
        await docsDir.create(recursive: true);
      }
      return docsDir;
    }
    final dbPath = await getDatabasesPath();
    final fallbackDir = Directory(p.join(dbPath, 'SkulEdu_Exports'));
    if (!await fallbackDir.exists()) {
      await fallbackDir.create(recursive: true);
    }
    return fallbackDir;
  }

  String _csvCell(dynamic value) {
    var text = (value ?? '').toString();
    if (text.isNotEmpty && RegExp(r'^[=+\-@\t\r]').hasMatch(text)) {
      text = "'$text";
    }
    return '"${text.replaceAll('"', '""')}"';
  }

  Future<void> _exportFilteredRosterCsv() async {
    if (_filteredStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No learners in the current list to export.'),
        ),
      );
      return;
    }

    try {
      final branding = await SchoolBranding.load();
      final exportDir = await _resolveExportDirectory();

      final buffer = StringBuffer();
      buffer.writeln(
        'LIN / Reg No,First Name,Last Name,Class,Stream,Gender,Section,Guardian Name,Guardian Phone,Status',
      );

      for (final s in _filteredStudents) {
        final className = _classNames[s['current_class_id']] ?? '-';
        final streamName =
            _streamNames[s['current_stream_id']?.toString() ?? ''] ?? '';
        final row = [
          s['registration_no'] ?? '',
          s['first_name'] ?? '',
          s['last_name'] ?? '',
          className,
          streamName,
          (s['gender'] ?? '').toString().toUpperCase(),
          (s['section'] ?? 'day').toString().toUpperCase(),
          s['guardian_name'] ?? '',
          s['guardian_phone'] ?? '',
          (s['status'] ?? 'active').toString().toUpperCase(),
        ].map(_csvCell).join(',');
        buffer.writeln(row);
      }

      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final cleanSchool =
          branding.schoolName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
      final filePath =
          p.join(exportDir.path, '${cleanSchool}_Learners_$stamp.csv');
      await File(filePath).writeAsString(buffer.toString());

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Exported ${_filteredStudents.length} learners to: $filePath',
          ),
          backgroundColor: SkulColors.teal,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Copy Path',
            textColor: Colors.white,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: filePath));
            },
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// Register New Student (Manual LIN Input) or Edit Existing Learner
  Future<void> _showStudentFormDialog({
    Map<String, dynamic>? existingStudent,
  }) async {
    final isEditing = existingStudent != null;
    final prefs = await SharedPreferences.getInstance();
    final schoolName = prefs.getString('school_name') ?? 'SKL';

    final formKey = GlobalKey<FormState>();
    final linCtrl = TextEditingController(
      text: isEditing
          ? (existingStudent['registration_no'] ?? '').toString()
          : '',
    );
    final firstNameCtrl = TextEditingController(
      text: isEditing ? (existingStudent['first_name'] ?? '').toString() : '',
    );
    final lastNameCtrl = TextEditingController(
      text: isEditing ? (existingStudent['last_name'] ?? '').toString() : '',
    );
    final guardianNameCtrl = TextEditingController(
      text: isEditing ? (existingStudent['guardian_name'] ?? '').toString() : '',
    );
    final guardianPhoneCtrl = TextEditingController(
      text:
          isEditing ? (existingStudent['guardian_phone'] ?? '').toString() : '',
    );

    final rawGender = isEditing
        ? (existingStudent['gender'] ?? 'female').toString().toLowerCase()
        : 'female';
    String selectedGender =
        const {'female', 'male'}.contains(rawGender) ? rawGender : 'female';

    final rawSection = isEditing
        ? (existingStudent['section'] ?? 'day').toString().toLowerCase()
        : 'day';
    String selectedSection =
        const {'day', 'boarding'}.contains(rawSection) ? rawSection : 'day';

    final rawStatus = isEditing
        ? (existingStudent['status'] ?? 'active').toString().toLowerCase()
        : 'active';
    String selectedStatus =
        const {'active', 'completed', 'transferred'}.contains(rawStatus)
            ? rawStatus
            : 'active';

    String? selectedClassId = isEditing
        ? existingStudent['current_class_id']?.toString()
        : (_classes.isNotEmpty ? _classes.first['id'].toString() : null);

    String? selectedStreamId = isEditing
        ? existingStudent['current_stream_id']?.toString()
        : null;

    String photoBase64 = isEditing
        ? (existingStudent['photo_base64'] ?? '').toString()
        : '';
    String signatureBase64 = isEditing
        ? (existingStudent['signature_base64'] ?? '').toString()
        : '';

    if (!mounted) {
      linCtrl.dispose();
      firstNameCtrl.dispose();
      lastNameCtrl.dispose();
      guardianNameCtrl.dispose();
      guardianPhoneCtrl.dispose();
      return;
    }

    try {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final classStreams = _streams
                  .where((st) => st['class_id']?.toString() == selectedClassId)
                  .toList();
              final safeStreamId = (selectedStreamId != null &&
                      classStreams
                          .any((st) => st['id'].toString() == selectedStreamId))
                  ? selectedStreamId
                  : null;
              final photoBytes =
                  MediaSignatureHelper.decodeBase64Safe(photoBase64);
              final sigBytes =
                  MediaSignatureHelper.decodeBase64Safe(signatureBase64);

              return AlertDialog(
                title: Row(
                  children: [
                    Icon(
                      isEditing
                          ? Icons.edit_note_rounded
                          : Icons.person_add_alt_1_rounded,
                      color: SkulColors.navy,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isEditing ? 'Edit Student' : 'Register Student',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: SkulColors.navy,
                        ),
                      ),
                    ),
                  ],
                ),
                content: SkulDialogBody(
                  desktopWidth: 560,
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Phone-safe Photo & Optional Signature card
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: SkulColors.surfaceMuted,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: SkulColors.border),
                          ),
                          child: LayoutBuilder(
                            builder: (_, box) {
                              final narrow = box.maxWidth < 380;
                              final photoBlock = Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 68,
                                    height: 82,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(8),
                                      border:
                                          Border.all(color: SkulColors.border),
                                    ),
                                    child: photoBytes != null
                                        ? ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            child: Image.memory(
                                              photoBytes,
                                              fit: BoxFit.cover,
                                            ),
                                          )
                                        : const Center(
                                            child: Icon(
                                              Icons.person_outline_rounded,
                                              size: 30,
                                              color: Colors.grey,
                                            ),
                                          ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                          ),
                                          minimumSize: const Size(0, 28),
                                        ),
                                        onPressed: () async {
                                          final encoded =
                                              await MediaSignatureHelper
                                                  .pickAndEncodePassportPhotoBase64();
                                          if (encoded != null) {
                                            setDialogState(
                                              () => photoBase64 = encoded,
                                            );
                                          }
                                        },
                                        child: Text(
                                          photoBytes == null
                                              ? 'Add Photo'
                                              : 'Change',
                                          style:
                                              const TextStyle(fontSize: 11.5),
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
                                          onPressed: () => setDialogState(
                                            () => photoBase64 = '',
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              );

                              final sigBlock = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'ID Photo & Optional Signature',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                      color: SkulColors.navy,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    height: 48,
                                    width: double.infinity,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(8),
                                      border:
                                          Border.all(color: SkulColors.border),
                                    ),
                                    child: sigBytes != null
                                        ? Padding(
                                            padding: const EdgeInsets.all(4),
                                            child: Image.memory(
                                              sigBytes,
                                              fit: BoxFit.contain,
                                            ),
                                          )
                                        : Text(
                                            'Optional signature for ID card',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Colors.grey.shade500,
                                            ),
                                          ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          minimumSize: const Size(0, 32),
                                        ),
                                        onPressed: () async {
                                          final encoded =
                                              await MediaSignatureHelper
                                                  .showSignaturePadDialog(
                                            context,
                                            title: 'Learner Signature',
                                          );
                                          if (encoded != null) {
                                            setDialogState(
                                              () => signatureBase64 = encoded,
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.draw_rounded,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'Draw',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          minimumSize: const Size(0, 32),
                                        ),
                                        onPressed: () async {
                                          final encoded =
                                              await MediaSignatureHelper
                                                  .pickAndEncodeSignatureBase64();
                                          if (encoded != null) {
                                            setDialogState(
                                              () => signatureBase64 = encoded,
                                            );
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.upload_rounded,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'Upload',
                                          style: TextStyle(fontSize: 11.5),
                                        ),
                                      ),
                                      if (sigBytes != null)
                                        TextButton(
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(0, 32),
                                          ),
                                          onPressed: () => setDialogState(
                                            () => signatureBase64 = '',
                                          ),
                                          child: const Text(
                                            'Clear',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: Colors.redAccent,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              );

                              if (narrow) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Center(child: photoBlock),
                                    const SizedBox(height: 10),
                                    sigBlock,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  photoBlock,
                                  const SizedBox(width: 14),
                                  Expanded(child: sigBlock),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: linCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: InputDecoration(
                            labelText: 'LIN / Reg Number *',
                            hintText: 'e.g. 202400123456',
                            prefixIcon: const Icon(
                              Icons.badge_outlined,
                              color: SkulColors.navy,
                              size: 19,
                            ),
                            suffixIcon: Tooltip(
                              message: 'Generate temporary Reg No.',
                              child: IconButton(
                                icon: const Icon(
                                  Icons.auto_fix_high,
                                  size: 18,
                                  color: SkulColors.teal,
                                ),
                                onPressed: () {
                                  setDialogState(() {
                                    linCtrl.text =
                                        _generateTempRegNo(schoolName);
                                  });
                                },
                              ),
                            ),
                          ),
                          validator: (v) {
                            final entered = (v ?? '').trim();
                            if (entered.isEmpty) {
                              return 'Please type the student\'s LIN';
                            }
                            final duplicate = _allStudents.any((s) {
                              if (isEditing &&
                                  s['id'] == existingStudent['id']) {
                                return false;
                              }
                              return (s['registration_no'] ?? '')
                                      .toString()
                                      .trim()
                                      .toLowerCase() ==
                                  entered.toLowerCase();
                            });
                            if (duplicate) {
                              return 'Another learner already uses this LIN';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        ResponsiveFieldRow(
                          breakpoint: 420,
                          children: [
                            TextFormField(
                              controller: firstNameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'First Name *',
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'First name is required'
                                  : null,
                            ),
                            TextFormField(
                              controller: lastNameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Surname / Last Name *',
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Surname is required'
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ResponsiveFieldRow(
                          breakpoint: 420,
                          children: [
                            DropdownButtonFormField<String>(
                              key: ValueKey('stu_gen_$selectedGender'),
                              initialValue: selectedGender,
                              isExpanded: true,
                              decoration:
                                  const InputDecoration(labelText: 'Gender *'),
                              items: const [
                                DropdownMenuItem(
                                  value: 'female',
                                  child: Text('Female'),
                                ),
                                DropdownMenuItem(
                                  value: 'male',
                                  child: Text('Male'),
                                ),
                              ],
                              onChanged: (v) =>
                                  setDialogState(() => selectedGender = v!),
                              validator: (v) =>
                                  v == null ? 'Select gender' : null,
                            ),
                            DropdownButtonFormField<String>(
                              key: ValueKey('stu_sec_$selectedSection'),
                              initialValue: selectedSection,
                              isExpanded: true,
                              decoration:
                                  const InputDecoration(labelText: 'Section *'),
                              items: const [
                                DropdownMenuItem(
                                  value: 'day',
                                  child: Text('Day Scholar'),
                                ),
                                DropdownMenuItem(
                                  value: 'boarding',
                                  child: Text('Boarding'),
                                ),
                              ],
                              onChanged: (v) =>
                                  setDialogState(() => selectedSection = v!),
                              validator: (v) =>
                                  v == null ? 'Select section' : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ResponsiveFieldRow(
                          breakpoint: 460,
                          children: [
                            DropdownButtonFormField<String>(
                              key: ValueKey('stu_cls_$selectedClassId'),
                              initialValue: _classes.any(
                                (c) => c['id'].toString() == selectedClassId,
                              )
                                  ? selectedClassId
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Assign Class *',
                              ),
                              items: _classes
                                  .map(
                                    (c) => DropdownMenuItem(
                                      value: c['id'].toString(),
                                      child: Text(
                                        (c['name'] ?? '').toString(),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setDialogState(() {
                                selectedClassId = v;
                                selectedStreamId = null;
                              }),
                              validator: (v) =>
                                  v == null ? 'Please assign a class' : null,
                            ),
                            if (classStreams.isNotEmpty)
                              DropdownButtonFormField<String?>(
                                key: ValueKey(
                                  'stu_stream_${selectedClassId}_$safeStreamId',
                                ),
                                initialValue: safeStreamId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Stream (Optional)',
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: null,
                                    child: Text(
                                      'No Stream',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ...classStreams.map(
                                    (st) => DropdownMenuItem(
                                      value: st['id'].toString(),
                                      child: Text(
                                        (st['name'] ?? '').toString(),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) =>
                                    setDialogState(() => selectedStreamId = v),
                              ),
                            if (isEditing)
                              DropdownButtonFormField<String>(
                                key: ValueKey('stu_status_$selectedStatus'),
                                initialValue: selectedStatus,
                                isExpanded: true,
                                decoration:
                                    const InputDecoration(labelText: 'Status'),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'active',
                                    child: Text(
                                      'Active',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'completed',
                                    child: Text(
                                      'Completed',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'transferred',
                                    child: Text(
                                      'Left / Transferred',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                onChanged: (v) =>
                                    setDialogState(() => selectedStatus = v!),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ResponsiveFieldRow(
                          breakpoint: 420,
                          children: [
                            TextFormField(
                              controller: guardianNameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Parent / Guardian Name *',
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Guardian name is required'
                                  : null,
                            ),
                            TextFormField(
                              controller: guardianPhoneCtrl,
                              keyboardType: TextInputType.phone,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9+]'),
                                ),
                                LengthLimitingTextInputFormatter(13),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Guardian Phone *',
                                hintText: '0772123456',
                              ),
                              validator: _validatePhoneNumber,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '* Type the official Uganda MoES LIN above, or tap the wand icon for a temporary school Reg No.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: SkulColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: SkulColors.teal,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.check, size: 18),
                    label: Text(isEditing ? 'Update' : 'Save Student'),
                    onPressed: () async {
                      if (!formKey.currentState!.validate()) {
                        return;
                      }

                      final schoolId =
                          prefs.getString('school_id') ?? 'default_school';
                      final db = await LocalDatabase.instance.database;

                      final payload = <String, dynamic>{
                        'id': isEditing ? existingStudent['id'] : _uuid.v4(),
                        'school_id': isEditing
                            ? (existingStudent['school_id'] ?? schoolId)
                            : schoolId,
                        'registration_no': linCtrl.text.trim(),
                        'first_name': firstNameCtrl.text.trim(),
                        'last_name': lastNameCtrl.text.trim(),
                        'gender': selectedGender,
                        'current_class_id': selectedClassId,
                        'current_stream_id': safeStreamId,
                        'section': selectedSection,
                        'guardian_name': guardianNameCtrl.text.trim(),
                        'guardian_phone':
                            guardianPhoneCtrl.text.trim().replaceAll(' ', ''),
                        'status': selectedStatus,
                        'photo_base64': photoBase64,
                        'signature_base64': signatureBase64,
                        'is_synced': 0,
                        'updated_at': DateTime.now().toIso8601String(),
                      };

                      if (isEditing) {
                        await db.update(
                          'students',
                          payload,
                          where: 'id = ?',
                          whereArgs: [existingStudent['id']],
                        );
                      } else {
                        await db.insert(
                          'students',
                          payload,
                          conflictAlgorithm: ConflictAlgorithm.replace,
                        );
                      }

                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      await _loadData();
                      widget.onDataChanged?.call();

                      if (!ctx.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isEditing
                                ? 'Updated ${payload['first_name']} ${payload['last_name']}!'
                                : 'Student registered with LIN ${payload['registration_no']}!',
                          ),
                          backgroundColor: SkulColors.teal,
                        ),
                      );
                    },
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      linCtrl.dispose();
      firstNameCtrl.dispose();
      lastNameCtrl.dispose();
      guardianNameCtrl.dispose();
      guardianPhoneCtrl.dispose();
    }
  }

  Future<void> _deleteStudent(Map<String, dynamic> student) async {
    if (!_canDeleteStudents) return;
    final id = student['id'].toString();
    final fullName =
        '${student['first_name'] ?? ''} ${student['last_name'] ?? ''}'.trim();
    final regNo = (student['registration_no'] ?? '-').toString();

    final db = await LocalDatabase.instance.database;
    final marksCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM marks WHERE student_id = ?',
            [id],
          ),
        ) ??
        0;
    final paymentsCount = Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM fee_payments WHERE student_id = ?',
            [id],
          ),
        ) ??
        0;

    if (!mounted) return;
    if (marksCount > 0 || paymentsCount > 0) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Cannot Delete Learner With History'),
          content: Text(
            '$fullName ($regNo) has $marksCount mark record(s) and $paymentsCount fee receipt(s). '
            'To preserve audit trails, edit this learner and set Status to "Left / Transferred" instead.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: SkulColors.teal,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _showStudentFormDialog(existingStudent: student);
              },
              child: const Text('Edit Status'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Learner?'),
        content: Text(
          'Permanently delete "$fullName" (LIN: $regNo)? This removes the learner locally and on cloud sync.',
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

    await db.delete('students', where: 'id = ?', whereArgs: [id]);
    await LocalDatabase.instance.queueDeletion('students', id);
    await _loadData();
    widget.onDataChanged?.call();

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Deleted $fullName ($regNo) and queued sync removal.'),
        backgroundColor: SkulColors.navy,
      ),
    );
  }

  /// Batch Class Promotion Dialog (responsive on phones & desktop)
  Future<void> _showBatchPromoteDialog() async {
    if (!_canPromoteClasses) return;
    if (_classes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Please create classes first before promoting learners.'),
        ),
      );
      return;
    }

    String fromClassId = (_filterClassId != null &&
            _classes.any((c) => c['id'].toString() == _filterClassId))
        ? _filterClassId!
        : _classes.first['id'].toString();
    final initialFromIdx =
        _classes.indexWhere((c) => c['id'].toString() == fromClassId);
    String? toClassId =
        (initialFromIdx >= 0 && initialFromIdx + 1 < _classes.length)
            ? _classes[initialFromIdx + 1]['id'].toString()
            : '__GRADUATE__';
    bool markUncheckedAsLeft = false;

    List<Map<String, dynamic>> getActiveInClass(String classId) {
      return _allStudents.where((s) {
        final status = (s['status'] ?? 'active').toString().toLowerCase();
        return s['current_class_id'] == classId && status == 'active';
      }).toList();
    }

    List<Map<String, dynamic>> classRoster = getActiveInClass(fromClassId);
    final selectedIds = <String>{
      for (final s in classRoster) s['id'].toString(),
    };
    final dialogScrollCtrl = ScrollController();

    try {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (context, setDialogState) {
            void onSourceClassChanged(String newFromId) {
              final idx =
                  _classes.indexWhere((c) => c['id'].toString() == newFromId);
              String nextTarget = '__GRADUATE__';
              if (idx >= 0 && idx + 1 < _classes.length) {
                nextTarget = _classes[idx + 1]['id'].toString();
              }
              final roster = getActiveInClass(newFromId);
              setDialogState(() {
                fromClassId = newFromId;
                toClassId = nextTarget;
                classRoster = roster;
                selectedIds
                  ..clear()
                  ..addAll(roster.map((s) => s['id'].toString()));
              });
            }

            final validTargetIds = {
              ..._classes
                  .where((c) => c['id'].toString() != fromClassId)
                  .map((c) => c['id'].toString()),
              '__GRADUATE__',
            };
            final safeToClassId =
                validTargetIds.contains(toClassId) ? toClassId : '__GRADUATE__';
            final dialogH =
                (MediaQuery.of(context).size.height * 0.65).clamp(320.0, 480.0);

            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.trending_up_rounded, color: SkulColors.navy),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Promote Class',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: SkulColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: SkulResponsive.dialogWidth(context, desktopMax: 580),
                height: dialogH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Uncheck learners who left or are repeating before promoting.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: SkulColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    ResponsiveFieldRow(
                      breakpoint: 440,
                      runSpacing: 10,
                      children: [
                        DropdownButtonFormField<String>(
                          key: ValueKey('prom_from_$fromClassId'),
                          initialValue: fromClassId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'From Class *',
                          ),
                          items: _classes
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c['id'].toString(),
                                  child: Text(
                                    (c['name'] ?? '').toString(),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) onSourceClassChanged(v);
                          },
                        ),
                        DropdownButtonFormField<String>(
                          key: ValueKey('prom_to_$safeToClassId'),
                          initialValue: safeToClassId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Promote To *',
                          ),
                          items: [
                            ..._classes
                                .where(
                                  (c) => c['id'].toString() != fromClassId,
                                )
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c['id'].toString(),
                                    child: Text(
                                      (c['name'] ?? '').toString(),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                            const DropdownMenuItem(
                              value: '__GRADUATE__',
                              child: Text(
                                'Completed / Graduated',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          onChanged: (v) => setDialogState(() => toClassId = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${selectedIds.length} of ${classRoster.length} selected',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            color: SkulColors.navy,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () => setDialogState(() {
                                selectedIds.addAll(
                                  classRoster.map((s) => s['id'].toString()),
                                );
                              }),
                              child: const Text('All'),
                            ),
                            TextButton(
                              onPressed: () =>
                                  setDialogState(() => selectedIds.clear()),
                              child: const Text('None'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const Divider(height: 6),
                    Expanded(
                      child: classRoster.isEmpty
                          ? const Center(
                              child: Text(
                                'No active learners in this class.',
                              ),
                            )
                          : Scrollbar(
                              controller: dialogScrollCtrl,
                              child: ListView.separated(
                                controller: dialogScrollCtrl,
                                itemCount: classRoster.length,
                                separatorBuilder: (_, _) =>
                                    const Divider(height: 1),
                                itemBuilder: (context, idx) {
                                  final student = classRoster[idx];
                                  final sid = student['id'].toString();
                                  final isChecked = selectedIds.contains(sid);
                                  final stName = _streamNames[
                                      student['current_stream_id']
                                              ?.toString() ??
                                          ''];

                                  return CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    value: isChecked,
                                    activeColor: SkulColors.teal,
                                    title: Text(
                                      '${student['first_name']} ${student['last_name']}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        decoration: isChecked
                                            ? null
                                            : TextDecoration.lineThrough,
                                        color: isChecked
                                            ? SkulColors.navy
                                            : Colors.grey,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${student['registration_no']}${stName != null && stName.isNotEmpty ? ' • $stName' : ''}',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    onChanged: (val) {
                                      setDialogState(() {
                                        if (val == true) {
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
                    ),
                    const SizedBox(height: 4),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: markUncheckedAsLeft,
                      title: const Text(
                        'Mark unchecked as "Left / Transferred"',
                        style: TextStyle(fontSize: 12),
                      ),
                      onChanged: (v) => setDialogState(
                        () => markUncheckedAsLeft = v ?? false,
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
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: SkulColors.navy,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.check_circle_outline, size: 17),
                  label: Text('Promote (${selectedIds.length})'),
                  onPressed: selectedIds.isEmpty || safeToClassId == null
                      ? null
                      : () async {
                          final db = await LocalDatabase.instance.database;
                          final nowIso = DateTime.now().toIso8601String();
                          final isGraduating =
                              safeToClassId == '__GRADUATE__';

                          final targetStreamsByName = <String, String>{};
                          if (!isGraduating) {
                            for (final st in _streams) {
                              if (st['class_id']?.toString() == safeToClassId) {
                                final key = (st['name'] ?? '')
                                    .toString()
                                    .trim()
                                    .toLowerCase();
                                if (key.isNotEmpty) {
                                  targetStreamsByName[key] =
                                      st['id'].toString();
                                }
                              }
                            }
                          }

                          await db.transaction((txn) async {
                            for (final s in classRoster) {
                              final sid = s['id'].toString();
                              if (selectedIds.contains(sid)) {
                                String? nextStreamId;
                                if (!isGraduating) {
                                  final oldStreamId =
                                      s['current_stream_id']?.toString() ?? '';
                                  final oldStreamName =
                                      (_streamNames[oldStreamId] ?? '')
                                          .trim()
                                          .toLowerCase();
                                  if (oldStreamName.isNotEmpty) {
                                    nextStreamId =
                                        targetStreamsByName[oldStreamName];
                                  }
                                }

                                await txn.update(
                                  'students',
                                  {
                                    if (!isGraduating)
                                      'current_class_id': safeToClassId,
                                    if (!isGraduating)
                                      'current_stream_id': nextStreamId,
                                    if (isGraduating) 'status': 'completed',
                                    'is_synced': 0,
                                    'updated_at': nowIso,
                                  },
                                  where: 'id = ?',
                                  whereArgs: [sid],
                                );
                              } else if (markUncheckedAsLeft) {
                                await txn.update(
                                  'students',
                                  {
                                    'status': 'transferred',
                                    'is_synced': 0,
                                    'updated_at': nowIso,
                                  },
                                  where: 'id = ?',
                                  whereArgs: [sid],
                                );
                              }
                            }
                          });

                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          await _loadData();
                          widget.onDataChanged?.call();

                          if (!ctx.mounted) return;
                          final targetLabel = isGraduating
                              ? 'Completed / Graduated'
                              : (_classNames[safeToClassId] ?? 'Next Class');
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Promoted ${selectedIds.length} learners to $targetLabel!',
                              ),
                              backgroundColor: SkulColors.teal,
                            ),
                          );
                        },
                ),
              ],
            );
          },
        ),
      );
    } finally {
      dialogScrollCtrl.dispose();
    }
  }

  void _openStudentDetail(Map<String, dynamic> student) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudentDetailScreen(student: student),
      ),
    ).then((_) {
      if (mounted) {
        _loadData();
        widget.onDataChanged?.call();
      }
    });
  }

  Widget _buildMobileStudentCard(Map<String, dynamic> s) {
    final className = _classNames[s['current_class_id']] ?? '-';
    final streamName = _streamNames[s['current_stream_id']?.toString() ?? ''];
    final classStreamLabel = (streamName != null && streamName.isNotEmpty)
        ? '$className • $streamName'
        : className;
    final status = (s['status'] ?? 'active').toString().toLowerCase();
    final isBoarding = (s['section'] ?? 'day').toString().toLowerCase() ==
        'boarding';
    final fullName =
        '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'.trim();
    final regNo = (s['registration_no'] ?? '-').toString();
    final guardianPhone = (s['guardian_phone'] ?? '-').toString();
    final photoBytes =
        MediaSignatureHelper.decodeBase64Safe(s['photo_base64']?.toString());
    final hasSig = MediaSignatureHelper.decodeBase64Safe(
          s['signature_base64']?.toString(),
        ) !=
        null;

    final statusColor = status == 'active'
        ? SkulColors.success
        : (status == 'completed' ? SkulColors.teal : SkulColors.danger);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openStudentDetail(s),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: SkulColors.border),
          boxShadow: [
            BoxShadow(
              color: SkulColors.navy.withValues(alpha: 0.025),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: SkulColors.navy.withValues(alpha: 0.10),
                  backgroundImage:
                      photoBytes != null ? MemoryImage(photoBytes) : null,
                  child: photoBytes == null
                      ? Text(
                          _initialsOf(fullName),
                          style: const TextStyle(
                            color: SkulColors.navy,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      : null,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              fullName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: SkulColors.navy,
                              ),
                            ),
                          ),
                          if (hasSig)
                            const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(
                                Icons.draw_rounded,
                                size: 14,
                                color: SkulColors.teal,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$classStreamLabel  •  LIN: $regNo',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: SkulColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(height: 1, color: SkulColors.border),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SkulStatusTag(
                        text: isBoarding ? 'BOARDING' : 'DAY',
                        color: isBoarding
                            ? const Color(0xFF7C3AED)
                            : const Color(0xFF1D4ED8),
                      ),
                      SkulStatusTag(
                        text: status.toUpperCase(),
                        color: statusColor,
                      ),
                      Text(
                        guardianPhone,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: SkulColors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.edit_outlined,
                    size: 19,
                    color: SkulColors.teal,
                  ),
                  onPressed: () => _showStudentFormDialog(existingStudent: s),
                ),
                if (_canDeleteStudents)
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.delete_outline,
                      size: 19,
                      color: Colors.redAccent,
                    ),
                    onPressed: () => _deleteStudent(s),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterDropdowns({
    required String? safeFilterClassId,
    required List<Map<String, dynamic>> availableStreams,
    required String? safeFilterStreamId,
  }) {
    return ResponsiveFieldRow(
      breakpoint: 720,
      runSpacing: 10,
      children: [
        DropdownButtonFormField<String?>(
          key: ValueKey('roster_cls_$safeFilterClassId'),
          initialValue: safeFilterClassId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Class'),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('All Classes', overflow: TextOverflow.ellipsis),
            ),
            ..._classes.map(
              (c) => DropdownMenuItem(
                value: c['id'].toString(),
                child: Text(
                  (c['name'] ?? '').toString(),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
          onChanged: (val) {
            setState(() {
              _filterClassId = val;
              _filterStreamId = null;
            });
            _applyFilters();
          },
        ),
        if (availableStreams.isNotEmpty)
          DropdownButtonFormField<String?>(
            key: ValueKey('roster_stream_$safeFilterStreamId'),
            initialValue: safeFilterStreamId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Stream'),
            items: [
              const DropdownMenuItem(
                value: null,
                child: Text('All Streams', overflow: TextOverflow.ellipsis),
              ),
              ...availableStreams.map(
                (st) => DropdownMenuItem(
                  value: st['id'].toString(),
                  child: Text(
                    safeFilterClassId == null
                        ? '${_classNames[st['class_id']] ?? ''} • ${st['name']}'
                        : (st['name'] ?? '').toString(),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
            onChanged: (val) {
              setState(() => _filterStreamId = val);
              _applyFilters();
            },
          ),
        DropdownButtonFormField<String>(
          key: ValueKey('roster_sec_$_filterSection'),
          initialValue: _filterSection,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Section'),
          items: const [
            DropdownMenuItem(value: 'all', child: Text('All Sections')),
            DropdownMenuItem(value: 'day', child: Text('Day')),
            DropdownMenuItem(value: 'boarding', child: Text('Boarding')),
          ],
          onChanged: (val) {
            setState(() => _filterSection = val ?? 'all');
            _applyFilters();
          },
        ),
        DropdownButtonFormField<String>(
          key: ValueKey('roster_status_$_filterStatus'),
          initialValue: _filterStatus,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Status'),
          items: const [
            DropdownMenuItem(value: 'active', child: Text('Active Only')),
            DropdownMenuItem(value: 'completed', child: Text('Completed')),
            DropdownMenuItem(
              value: 'transferred',
              child: Text('Left / Transferred'),
            ),
            DropdownMenuItem(value: 'all', child: Text('All Statuses')),
          ],
          onChanged: (val) {
            setState(() => _filterStatus = val ?? 'active');
            _applyFilters();
          },
        ),
      ],
    );
  }

  Widget _buildStatsGrid(bool isPhone) {
    final activeCount = _allStudents
        .where(
          (s) => (s['status'] ?? 'active').toString().toLowerCase() == 'active',
        )
        .length;
    final dayCount = _allStudents
        .where(
          (s) =>
              (s['status'] ?? 'active').toString().toLowerCase() == 'active' &&
              (s['section'] ?? 'day').toString().toLowerCase() == 'day',
        )
        .length;
    final boardingCount = _allStudents
        .where(
          (s) =>
              (s['status'] ?? 'active').toString().toLowerCase() == 'active' &&
              (s['section'] ?? 'day').toString().toLowerCase() == 'boarding',
        )
        .length;
    final offlineCount = _allStudents.where((s) => s['is_synced'] != 1).length;

    final tiles = [
      SkulKpiTile(
        label: 'Active',
        value: '$activeCount',
        icon: Icons.groups_rounded,
        color: SkulColors.navy,
      ),
      SkulKpiTile(
        label: 'Day Scholars',
        value: '$dayCount',
        icon: Icons.wb_sunny_outlined,
        color: const Color(0xFF1D4ED8),
      ),
      SkulKpiTile(
        label: 'Boarding',
        value: '$boardingCount',
        icon: Icons.hotel_outlined,
        color: const Color(0xFF7C3AED),
      ),
      SkulKpiTile(
        label: 'Unsynced',
        value: '$offlineCount',
        icon: Icons.cloud_upload_outlined,
        color: offlineCount > 0 ? SkulColors.warning : SkulColors.success,
      ),
    ];

    return LayoutBuilder(
      builder: (_, box) {
        final cols = box.maxWidth >= 780 ? 4 : 2;
        final gap = isPhone ? 10.0 : 12.0;
        final w = (box.maxWidth - (gap * (cols - 1))) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: tiles.map((t) => SizedBox(width: w, child: t)).toList(),
        );
      },
    );
  }

  Widget _buildActionsRow(String? safeFilterClassId, {required bool isPhone}) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (_canPromoteClasses)
          OutlinedButton.icon(
            onPressed: _showBatchPromoteDialog,
            icon: const Icon(Icons.trending_up_rounded, size: 17),
            label: Text(isPhone ? 'Promote' : 'Promote Class'),
          ),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => IdCardsScreen(
                  initialIsStaff: false,
                  initialClassId: safeFilterClassId,
                ),
              ),
            );
          },
          icon: const Icon(Icons.badge_outlined, size: 17),
          label: Text(isPhone ? 'ID Cards' : 'Print ID Cards'),
        ),
        OutlinedButton.icon(
          onPressed: _exportFilteredRosterCsv,
          icon: const Icon(Icons.download_rounded, size: 17),
          label: Text(isPhone ? 'CSV' : 'Export CSV'),
        ),
        if (!isPhone)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: SkulColors.teal,
              foregroundColor: Colors.white,
            ),
            onPressed: () => _showStudentFormDialog(),
            icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
            label: const Text('Register Student'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPhone = SkulResponsive.isPhone(context);

    final safeFilterClassId = _classes.any(
      (c) => c['id'].toString() == _filterClassId,
    )
        ? _filterClassId
        : null;

    final availableStreams = _streams.where((st) {
      if (safeFilterClassId == null) return true;
      return st['class_id']?.toString() == safeFilterClassId;
    }).toList();
    final safeFilterStreamId = (_filterStreamId != null &&
            availableStreams
                .any((st) => st['id'].toString() == _filterStreamId))
        ? _filterStreamId
        : null;

    // Phone layout: clean single ListView + FAB (never squeezes list height to zero!)
    if (isPhone) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: FloatingActionButton.extended(
          backgroundColor: SkulColors.teal,
          foregroundColor: Colors.white,
          onPressed: () => _showStudentFormDialog(),
          icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
          label: const Text(
            'Add Student',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
          children: [
            _buildStatsGrid(true),
            const SizedBox(height: 12),
            SkulSectionCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          onChanged: (_) => _applyFilters(),
                          decoration: InputDecoration(
                            hintText: 'Search name, LIN or phone...',
                            prefixIcon: const Icon(Icons.search, size: 20),
                            suffixIcon: _searchController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () {
                                      _searchController.clear();
                                      _applyFilters();
                                    },
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor:
                              _showMobileFilters || _activeFilterCount > 0
                                  ? SkulColors.tealSoft
                                  : Colors.white,
                          foregroundColor: SkulColors.navy,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                        ),
                        onPressed: () => setState(
                          () => _showMobileFilters = !_showMobileFilters,
                        ),
                        icon: const Icon(Icons.tune_rounded, size: 18),
                        label: Text(
                          _activeFilterCount > 0
                              ? 'Filter ($_activeFilterCount)'
                              : 'Filter',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                  if (_showMobileFilters) ...[
                    const SizedBox(height: 12),
                    _buildFilterDropdowns(
                      safeFilterClassId: safeFilterClassId,
                      availableStreams: availableStreams,
                      safeFilterStreamId: safeFilterStreamId,
                    ),
                    if (_activeFilterCount > 0) ...[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () {
                            setState(() {
                              _filterClassId = null;
                              _filterStreamId = null;
                              _filterSection = 'all';
                              _filterStatus = 'active';
                            });
                            _applyFilters();
                          },
                          child: const Text('Reset Filters'),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 10),
                  _buildActionsRow(safeFilterClassId, isPhone: true),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Text(
                'Learners (${_filteredStudents.length})',
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: SkulColors.navy,
                ),
              ),
            ),
            const SizedBox(height: 6),
            if (_filteredStudents.isEmpty)
              const SkulSectionCard(
                child: SkulEmptyState(
                  icon: Icons.person_search_rounded,
                  title: 'No matching students',
                  message:
                      'Try clearing your filters or tap "Add Student" below.',
                ),
              )
            else
              ..._filteredStudents.map(_buildMobileStudentCard),
          ],
        ),
      );
    }

    // Desktop / Tablet layout: crisp stats + filter bar + full DataTable
    return Padding(
      padding: SkulResponsive.pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStatsGrid(false),
          const SizedBox(height: 14),
          SkulSectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 260,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (_) => _applyFilters(),
                        decoration: const InputDecoration(
                          hintText: 'Search name, LIN, or phone...',
                          prefixIcon: Icon(Icons.search, size: 19),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _buildActionsRow(
                          safeFilterClassId,
                          isPhone: false,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildFilterDropdowns(
                  safeFilterClassId: safeFilterClassId,
                  availableStreams: availableStreams,
                  safeFilterStreamId: safeFilterStreamId,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: SkulSectionCard(
              title: 'Learners Directory (${_filteredStudents.length})',
              subtitle:
                  'Click any learner row to open full academic & fees profile.',
              icon: Icons.groups_rounded,
              child: Expanded(
                child: _filteredStudents.isEmpty
                    ? const SkulEmptyState(
                        icon: Icons.person_search_rounded,
                        title: 'No matching students',
                        message:
                            'Try adjusting your search/filters or register a new learner.',
                      )
                    : Scrollbar(
                        controller: _tableHorizCtrl,
                        child: SingleChildScrollView(
                          controller: _tableHorizCtrl,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Scrollbar(
                            controller: _tableVertCtrl,
                            notificationPredicate: (n) => n.depth == 1,
                            child: SingleChildScrollView(
                              controller: _tableVertCtrl,
                              child: DataTable(
                                showCheckboxColumn: false,
                                columns: const [
                                  DataColumn(label: Text('LIN / Reg No')),
                                  DataColumn(label: Text('Full Name')),
                                  DataColumn(label: Text('Class / Stream')),
                                  DataColumn(label: Text('Gender')),
                                  DataColumn(label: Text('Section')),
                                  DataColumn(label: Text('Status')),
                                  DataColumn(label: Text('Guardian Contact')),
                                  DataColumn(label: Text('Actions')),
                                ],
                                rows: _filteredStudents.map((s) {
                                  final className =
                                      _classNames[s['current_class_id']] ?? '-';
                                  final streamName = _streamNames[
                                      s['current_stream_id']?.toString() ?? ''];
                                  final classStreamLabel =
                                      (streamName != null &&
                                              streamName.isNotEmpty)
                                          ? '$className ($streamName)'
                                          : className;
                                  final status = (s['status'] ?? 'active')
                                      .toString()
                                      .toLowerCase();
                                  final isBoarding = s['section'] == 'boarding';
                                  final fullName =
                                      '${s['first_name'] ?? ''} ${s['last_name'] ?? ''}'
                                          .trim();
                                  final photoBytes =
                                      MediaSignatureHelper.decodeBase64Safe(
                                    s['photo_base64']?.toString(),
                                  );
                                  final hasSig =
                                      MediaSignatureHelper.decodeBase64Safe(
                                            s['signature_base64']?.toString(),
                                          ) !=
                                          null;

                                  return DataRow(
                                    onSelectChanged: (_) =>
                                        _openStudentDetail(s),
                                    cells: [
                                      DataCell(
                                        Text(
                                          s['registration_no'] ?? '-',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            CircleAvatar(
                                              radius: 14,
                                              backgroundColor: SkulColors.navy
                                                  .withValues(alpha: 0.1),
                                              backgroundImage: photoBytes != null
                                                  ? MemoryImage(photoBytes)
                                                  : null,
                                              child: photoBytes == null
                                                  ? Text(
                                                      _initialsOf(fullName),
                                                      style: const TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: SkulColors.navy,
                                                      ),
                                                    )
                                                  : null,
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              fullName,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                                color: SkulColors.navy,
                                              ),
                                            ),
                                            if (hasSig) ...[
                                              const SizedBox(width: 5),
                                              const Tooltip(
                                                message:
                                                    'Learner signature saved',
                                                child: Icon(
                                                  Icons.draw_rounded,
                                                  size: 13,
                                                  color: SkulColors.teal,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          classStreamLabel,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          (s['gender'] ?? '')
                                              .toString()
                                              .toUpperCase(),
                                        ),
                                      ),
                                      DataCell(
                                        SkulStatusTag(
                                          text: (s['section'] ?? 'day')
                                              .toString()
                                              .toUpperCase(),
                                          color: isBoarding
                                              ? const Color(0xFF7C3AED)
                                              : const Color(0xFF1D4ED8),
                                        ),
                                      ),
                                      DataCell(
                                        SkulStatusTag(
                                          text: status.toUpperCase(),
                                          color: status == 'active'
                                              ? SkulColors.success
                                              : (status == 'completed'
                                                  ? SkulColors.teal
                                                  : SkulColors.danger),
                                        ),
                                      ),
                                      DataCell(
                                        Text(
                                          '${s['guardian_name'] ?? '-'} (${s['guardian_phone'] ?? '-'})',
                                        ),
                                      ),
                                      DataCell(
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: 'View Full Profile',
                                              icon: const Icon(
                                                Icons.visibility_outlined,
                                                size: 19,
                                                color: SkulColors.navy,
                                              ),
                                              onPressed: () =>
                                                  _openStudentDetail(s),
                                            ),
                                            IconButton(
                                              tooltip: 'Edit Learner',
                                              icon: const Icon(
                                                Icons.edit_outlined,
                                                size: 19,
                                                color: SkulColors.teal,
                                              ),
                                              onPressed: () =>
                                                  _showStudentFormDialog(
                                                existingStudent: s,
                                              ),
                                            ),
                                            if (_canDeleteStudents)
                                              IconButton(
                                                tooltip: 'Delete Learner',
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 19,
                                                  color: Colors.red,
                                                ),
                                                onPressed: () =>
                                                    _deleteStudent(s),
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
            ),
          ),
        ],
      ),
    );
  }
}