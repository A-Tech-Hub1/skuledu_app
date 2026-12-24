import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class LocalDatabase {
  static final LocalDatabase instance = LocalDatabase._init();
  static Database? _database;
  static Future<Database>? _openingFuture;
  static bool _ffiInitialized = false;
  static bool _desktopPathConfigured = false;

  LocalDatabase._init();

  void ensureInitialized() {
    if (_ffiInitialized) return;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      _ffiInitialized = true;
    }
  }

  String? _resolveDesktopDbDir() {
    if (Platform.isWindows) {
      final base =
          Platform.environment['LOCALAPPDATA'] ?? Platform.environment['APPDATA'];
      if (base != null && base.trim().isNotEmpty) {
        return join(base.trim(), 'SkulEdu', 'databases');
      }
    } else if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return join(
          home.trim(),
          'Library',
          'Application Support',
          'SkulEdu',
          'databases',
        );
      }
    } else if (Platform.isLinux) {
      final xdg = Platform.environment['XDG_DATA_HOME'];
      if (xdg != null && xdg.trim().isNotEmpty) {
        return join(xdg.trim(), 'SkulEdu', 'databases');
      }
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return join(home.trim(), '.local', 'share', 'SkulEdu', 'databases');
      }
    }
    return null;
  }

  Future<void> _ensureDesktopDatabasePath() async {
    ensureInitialized();
    if (_desktopPathConfigured) return;
    final fixedDir = _resolveDesktopDbDir();
    if (fixedDir != null) {
      await Directory(fixedDir).create(recursive: true);
      await databaseFactory.setDatabasesPath(fixedDir);
      _desktopPathConfigured = true;
    }
  }

  Future<String> getDatabaseFilePath() async {
    await _ensureDesktopDatabasePath();
    final dbPath = await getDatabasesPath();
    return join(dbPath, 'skuledu_offline.db');
  }

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) return _database!;
    _openingFuture ??= _initDB('skuledu_offline.db');
    try {
      _database = await _openingFuture!;
      return _database!;
    } finally {
      _openingFuture = null;
    }
  }

  Future<void> checkpointWal() async {
    if (_database == null || !_database!.isOpen) return;
    try {
      await _database!.rawQuery('PRAGMA wal_checkpoint(TRUNCATE);');
    } catch (_) {
      // Safe no-op when journal_mode is DELETE or DB is read-only
    }
  }

  Future<void> closeAndReset() async {
    if (_database != null && _database!.isOpen) {
      await checkpointWal();
      await _database!.close();
    }
    _database = null;
    _openingFuture = null;
  }

  Future<Database> _initDB(String filePath) async {
    await _ensureDesktopDatabasePath();
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 16,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA busy_timeout = 5000;');
      },
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
      onOpen: (db) async {
        await _createTimetableTables(db);
        await _createStudentGuardiansTable(db);
      },
    );
  }

  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    final exists = cols.any(
      (c) => (c['name'] ?? '').toString().toLowerCase() == column.toLowerCase(),
    );
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE academic_years (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        name TEXT NOT NULL,
        is_current INTEGER DEFAULT 0,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE terms (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        academic_year_id TEXT NOT NULL,
        name TEXT NOT NULL,
        is_current INTEGER DEFAULT 0,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE classes (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        name TEXT NOT NULL,
        level TEXT NOT NULL,
        sort_order INTEGER DEFAULT 1,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE subjects (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        name TEXT NOT NULL,
        code TEXT,
        level TEXT NOT NULL,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE exam_sets (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        term_id TEXT NOT NULL,
        name TEXT NOT NULL,
        weight_percentage REAL DEFAULT 100.0,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE students (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        registration_no TEXT NOT NULL,
        first_name TEXT NOT NULL,
        last_name TEXT NOT NULL,
        gender TEXT NOT NULL,
        current_class_id TEXT,
        current_stream_id TEXT,
        section TEXT DEFAULT 'day',
        bursary_percentage REAL DEFAULT 0.0,
        fee_deduction_amount REAL DEFAULT 0.0,
        guardian_name TEXT NOT NULL,
        guardian_phone TEXT NOT NULL,
        status TEXT DEFAULT 'active',
        photo_base64 TEXT,
        signature_base64 TEXT,
        is_synced INTEGER DEFAULT 1,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE marks (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        subject_id TEXT NOT NULL,
        exam_set_id TEXT NOT NULL,
        term_id TEXT NOT NULL,
        aoi_1 REAL,
        aoi_2 REAL,
        aoi_3 REAL,
        eot_score REAL,
        score REAL NOT NULL,
        grade TEXT,
        teacher_comment TEXT,
        entered_by TEXT,
        is_locked INTEGER DEFAULT 0,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT,
        UNIQUE(student_id, subject_id, exam_set_id)
      )
    ''');

    await _createFeeTables(db);
    await _createStaffUsersTable(db);
    await _createAllocationsTable(db);
    await _createStaffFinanceTables(db);
    await _createSyncDeletionsTable(db);
    await _createNotificationsTable(db);
    await _createStreamsGradingAttendanceTables(db);
    await _createStudentGuardiansTable(db);
    await _createIndices(db);
    await _createSyncTriggers(db);
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createFeeTables(db);
    }
    if (oldVersion < 3) {
      await _addColumnIfMissing(
        db,
        'students',
        'bursary_percentage',
        'REAL DEFAULT 0.0',
      );
      await _addColumnIfMissing(
        db,
        'students',
        'fee_deduction_amount',
        'REAL DEFAULT 0.0',
      );
    }
    if (oldVersion < 4) {
      await _addColumnIfMissing(db, 'marks', 'aoi_1', 'REAL');
      await _addColumnIfMissing(db, 'marks', 'aoi_2', 'REAL');
      await _addColumnIfMissing(db, 'marks', 'aoi_3', 'REAL');
      await _addColumnIfMissing(db, 'marks', 'eot_score', 'REAL');
    }
    if (oldVersion < 5) {
      await _createStaffUsersTable(db);
    }
    if (oldVersion < 6) {
      await _createAllocationsTable(db);
    }
    if (oldVersion < 7) {
      await _createStaffFinanceTables(db);
    }
    if (oldVersion < 8) {
      await _addColumnIfMissing(
        db,
        'staff_payroll',
        'payment_type',
        "TEXT DEFAULT 'salary'",
      );
    }
    if (oldVersion < 9) {
      await _createSyncDeletionsTable(db);
    }
    if (oldVersion < 10) {
      await _createNotificationsTable(db);
    }
    if (oldVersion < 11) {
      await _createIndices(db);
    }
    if (oldVersion < 12) {
      await _addColumnIfMissing(db, 'students', 'current_stream_id', 'TEXT');
      await _createStreamsGradingAttendanceTables(db);
      await _createIndices(db);
    }
    if (oldVersion < 13) {
      await _addColumnIfMissing(db, 'students', 'photo_base64', 'TEXT');
      await _addColumnIfMissing(db, 'students', 'signature_base64', 'TEXT');

      await _addColumnIfMissing(db, 'staff_profiles', 'department', 'TEXT');
      await _addColumnIfMissing(db, 'staff_profiles', 'nin', 'TEXT');
      await _addColumnIfMissing(db, 'staff_profiles', 'teacher_reg_no', 'TEXT');
      await _addColumnIfMissing(
        db,
        'staff_profiles',
        'emergency_contact',
        'TEXT',
      );
      await _addColumnIfMissing(db, 'staff_profiles', 'photo_base64', 'TEXT');
      await _addColumnIfMissing(
        db,
        'staff_profiles',
        'signature_base64',
        'TEXT',
      );

      await _createIndices(db);
    }
    if (oldVersion < 14) {
      for (final table in const [
        'academic_years',
        'terms',
        'classes',
        'subjects',
        'exam_sets',
        'fee_structures',
      ]) {
        await _addColumnIfMissing(db, table, 'is_synced', 'INTEGER DEFAULT 0');
        await _addColumnIfMissing(db, table, 'updated_at', 'TEXT');
      }
      await _addColumnIfMissing(db, 'fee_payments', 'updated_at', 'TEXT');

      await _createIndices(db);
      await _createSyncTriggers(db);
    }
    if (oldVersion < 15) {
      await _createTimetableTables(db);
      await _createIndices(db);
    }
    if (oldVersion < 16) {
      await _createStudentGuardiansTable(db);
    }
  }

  Future<void> _createTimetableTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS timetable_periods (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        label TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 1,
        start_time TEXT NOT NULL,
        end_time TEXT NOT NULL,
        is_break INTEGER NOT NULL DEFAULT 0,
        break_label TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS timetable_entries (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        term_id TEXT NOT NULL,
        class_id TEXT NOT NULL,
        stream_id TEXT,
        subject_id TEXT NOT NULL,
        teacher_id TEXT,
        period_id TEXT NOT NULL,
        day_of_week INTEGER NOT NULL,
        room TEXT,
        notes TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('CREATE INDEX IF NOT EXISTS idx_tt_periods_school ON timetable_periods (school_id, sort_order)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_tt_entries_school_term ON timetable_entries (school_id, term_id, day_of_week)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_tt_entries_teacher ON timetable_entries (school_id, term_id, teacher_id, day_of_week, period_id)');
  }

  Future<void> _createSyncTriggers(Database db) async {
    const setupTables = [
      'academic_years',
      'terms',
      'classes',
      'subjects',
      'exam_sets',
      'fee_structures',
    ];

    for (final table in setupTables) {
      // Stamp UTC updated_at on local inserts that omit updated_at
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS trg_${table}_updated_at_insert
        AFTER INSERT ON $table
        WHEN NEW.updated_at IS NULL OR TRIM(NEW.updated_at) = ''
        BEGIN
          UPDATE $table
          SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
          WHERE id = NEW.id;
        END
      ''');

      // Mark row unsynced and stamp UTC updated_at when edited via db.update()
      // without explicitly flipping is_synced. Does NOT fire on pull() replace.
      await db.execute('''
        CREATE TRIGGER IF NOT EXISTS trg_${table}_dirty_update
        AFTER UPDATE ON $table
        WHEN OLD.is_synced = 1 AND NEW.is_synced = 1
        BEGIN
          UPDATE $table
          SET is_synced = 0,
              updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
          WHERE id = NEW.id;
        END
      ''');
    }

    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_fee_payments_updated_at_insert
      AFTER INSERT ON fee_payments
      WHEN NEW.updated_at IS NULL OR TRIM(NEW.updated_at) = ''
      BEGIN
        UPDATE fee_payments
        SET updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
        WHERE id = NEW.id;
      END
    ''');
  }

  Future<void> _createStreamsGradingAttendanceTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS streams (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        class_id TEXT NOT NULL,
        name TEXT NOT NULL,
        class_teacher_id TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS grading_scales (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        level TEXT NOT NULL DEFAULT 'o_level',
        min_score REAL NOT NULL,
        max_score REAL NOT NULL,
        grade_label TEXT NOT NULL,
        points INTEGER,
        remark TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS student_attendance (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        class_id TEXT NOT NULL,
        stream_id TEXT,
        term_id TEXT,
        attendance_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'present',
        remarks TEXT,
        recorded_by TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT,
        UNIQUE(student_id, attendance_date)
      )
    ''');
  }

  Future<void> _createIndices(Database db) async {
    final statements = [
      'CREATE INDEX IF NOT EXISTS idx_academic_years_synced ON academic_years (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_terms_synced ON terms (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_classes_synced ON classes (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_subjects_synced ON subjects (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_exam_sets_synced ON exam_sets (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_fee_structures_synced ON fee_structures (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_students_class_status ON students (current_class_id, status)',
      'CREATE INDEX IF NOT EXISTS idx_students_stream ON students (current_stream_id)',
      'CREATE INDEX IF NOT EXISTS idx_students_synced ON students (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_streams_class ON streams (class_id)',
      'CREATE INDEX IF NOT EXISTS idx_streams_synced ON streams (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_grading_scales_level ON grading_scales (level, min_score)',
      'CREATE INDEX IF NOT EXISTS idx_grading_scales_synced ON grading_scales (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_attendance_class_date ON student_attendance (class_id, attendance_date)',
      'CREATE INDEX IF NOT EXISTS idx_attendance_student_term ON student_attendance (student_id, term_id)',
      'CREATE INDEX IF NOT EXISTS idx_attendance_synced ON student_attendance (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_marks_lookup ON marks (subject_id, exam_set_id)',
      'CREATE INDEX IF NOT EXISTS idx_marks_student_term ON marks (student_id, term_id)',
      'CREATE INDEX IF NOT EXISTS idx_marks_synced ON marks (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_fee_structures_term_class ON fee_structures (term_id, class_id)',
      'CREATE INDEX IF NOT EXISTS idx_fee_payments_student_term ON fee_payments (student_id, term_id)',
      'CREATE INDEX IF NOT EXISTS idx_fee_payments_synced ON fee_payments (is_synced)',
      'CREATE INDEX IF NOT EXISTS idx_staff_profiles_user ON staff_profiles (user_id)',
      'CREATE INDEX IF NOT EXISTS idx_staff_payroll_term ON staff_payroll (term_id)',
      'CREATE INDEX IF NOT EXISTS idx_procurement_term ON procurement_orders (term_id)',
      'CREATE INDEX IF NOT EXISTS idx_expenditures_term ON school_expenditures (term_id)',
      'CREATE INDEX IF NOT EXISTS idx_notifications_school_updated ON school_notifications (school_id, updated_at)',
      'CREATE INDEX IF NOT EXISTS idx_sync_deletions_lookup ON sync_deletions (table_name, record_id)',
    ];

    for (final sql in statements) {
      await db.execute(sql);
    }
  }

  Future<void> _createFeeTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fee_structures (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        term_id TEXT NOT NULL,
        class_id TEXT NOT NULL,
        section TEXT NOT NULL,
        vote_head TEXT NOT NULL,
        amount REAL NOT NULL,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS fee_payments (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        term_id TEXT NOT NULL,
        receipt_number TEXT NOT NULL,
        amount_paid REAL NOT NULL,
        payment_method TEXT NOT NULL,
        transaction_reference TEXT,
        received_by TEXT,
        paid_at TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');
  }

  Future<void> _createStaffUsersTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS staff_users (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        full_name TEXT NOT NULL,
        email TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        role TEXT NOT NULL,
        phone TEXT,
        is_active INTEGER DEFAULT 1,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');
  }

  Future<void> _createAllocationsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS teacher_subject_allocations (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        teacher_id TEXT NOT NULL,
        class_id TEXT NOT NULL,
        subject_id TEXT NOT NULL,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT,
        UNIQUE(class_id, subject_id)
      )
    ''');
  }

  Future<void> _createStaffFinanceTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS staff_profiles (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        user_id TEXT,
        staff_no TEXT NOT NULL,
        full_name TEXT NOT NULL,
        staff_category TEXT DEFAULT 'teaching',
        role_title TEXT DEFAULT 'Teacher',
        department TEXT,
        phone TEXT,
        email TEXT,
        qualification TEXT,
        nin TEXT,
        teacher_reg_no TEXT,
        emergency_contact TEXT,
        photo_base64 TEXT,
        signature_base64 TEXT,
        contract_type TEXT DEFAULT 'full_time',
        base_salary REAL DEFAULT 0.0,
        allowances REAL DEFAULT 0.0,
        nssf_deduction REAL DEFAULT 0.0,
        paye_deduction REAL DEFAULT 0.0,
        payment_method TEXT DEFAULT 'bank_transfer',
        account_details TEXT,
        status TEXT DEFAULT 'active',
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS staff_payroll (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        staff_id TEXT NOT NULL,
        term_id TEXT,
        payroll_month TEXT NOT NULL,
        payment_type TEXT DEFAULT 'salary',
        voucher_number TEXT NOT NULL,
        base_salary REAL DEFAULT 0.0,
        allowances REAL DEFAULT 0.0,
        deductions REAL DEFAULT 0.0,
        net_paid REAL DEFAULT 0.0,
        payment_method TEXT DEFAULT 'cash',
        transaction_reference TEXT,
        notes TEXT,
        paid_by TEXT,
        paid_at TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS procurement_orders (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        term_id TEXT,
        lpo_number TEXT NOT NULL,
        supplier_name TEXT NOT NULL,
        supplier_phone TEXT,
        category TEXT DEFAULT 'Food & Welfare',
        item_description TEXT NOT NULL,
        quantity REAL DEFAULT 1.0,
        unit TEXT DEFAULT 'Units',
        unit_price REAL DEFAULT 0.0,
        total_cost REAL DEFAULT 0.0,
        status TEXT DEFAULT 'pending',
        order_date TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS school_expenditures (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        term_id TEXT,
        procurement_id TEXT,
        voucher_number TEXT NOT NULL,
        category TEXT NOT NULL,
        description TEXT NOT NULL,
        payee_name TEXT NOT NULL,
        amount REAL DEFAULT 0.0,
        payment_method TEXT DEFAULT 'cash',
        reference_no TEXT,
        approved_by TEXT,
        spent_at TEXT,
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT
      )
    ''');
  }

  Future<void> _createSyncDeletionsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_deletions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        table_name TEXT NOT NULL,
        record_id TEXT NOT NULL,
        deleted_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> queueDeletion(String tableName, String recordId) async {
    final cleanTable = tableName.trim();
    final cleanId = recordId.trim();
    if (cleanTable.isEmpty || cleanId.isEmpty) return;

    final db = await instance.database;
    final existing = await db.query(
      'sync_deletions',
      columns: ['id'],
      where: 'table_name = ? AND record_id = ?',
      whereArgs: [cleanTable, cleanId],
      limit: 1,
    );
    if (existing.isEmpty) {
      await db.insert('sync_deletions', {
        'table_name': cleanTable,
        'record_id': cleanId,
        'deleted_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  Future<void> _createNotificationsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS school_notifications (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        title TEXT NOT NULL,
        message TEXT NOT NULL,
        category TEXT DEFAULT 'general',
        target_role TEXT DEFAULT 'all',
        due_date TEXT,
        created_by_name TEXT,
        created_by_role TEXT,
        read_by_users TEXT DEFAULT '',
        is_synced INTEGER DEFAULT 0,
        created_at TEXT,
        updated_at TEXT
      )
    ''');
  }

  Future<void> _createStudentGuardiansTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS student_guardians (
        id TEXT PRIMARY KEY,
        school_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        student_id TEXT NOT NULL,
        relationship TEXT DEFAULT 'Parent / Guardian',
        is_synced INTEGER DEFAULT 0,
        updated_at TEXT,
        UNIQUE(user_id, student_id)
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_student_guardians_user ON student_guardians (user_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_student_guardians_student ON student_guardians (student_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_student_guardians_synced ON student_guardians (is_synced)');
  }

  Future<void> clearAllTables() async {
    final db = await instance.database;
    await db.transaction((txn) async {
      for (final table in const [
        'academic_years',
        'terms',
        'classes',
        'streams',
        'subjects',
        'exam_sets',
        'grading_scales',
        'students',
        'marks',
        'student_attendance',
        'fee_structures',
        'fee_payments',
        'staff_users',
        'teacher_subject_allocations',
        'staff_profiles',
        'staff_payroll',
        'procurement_orders',
        'school_expenditures',
        'school_notifications',
        'student_guardians',
        'sync_deletions',
      ]) {
        await txn.delete(table);
      }
    });
  }
}