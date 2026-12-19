import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../database/local_db.dart';

class DemoSeeder {
  static const _uuid = Uuid();
  static const String demoSchoolId = 'demo_pitch_school_001';
  static const String _demoStartedAtKey = 'demo_started_at';

  static const List<String> _demoTables = [
    'academic_years',
    'terms',
    'classes',
    'subjects',
    'exam_sets',
    'students',
    'marks',
    'fee_structures',
    'fee_payments',
    'staff_users',
    'teacher_subject_allocations',
    'staff_profiles',
    'staff_payroll',
    'procurement_orders',
    'school_expenditures',
    'school_notifications',
  ];

  static Future<bool> isDemoMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('is_pitch_demo_mode') ?? false;
  }

  /// Removes ONLY sample rows belonging to `demo_pitch_school_001`
  /// Never touches real client school rows locally or in the cloud
  static Future<void> _deleteOnlyDemoRows({String? demoStartedAt}) async {
    final db = await LocalDatabase.instance.database;
    await db.transaction((txn) async {
      for (final table in _demoTables) {
        await txn.delete(
          table,
          where: 'school_id = ?',
          whereArgs: [demoSchoolId],
        );
      }

      if (demoStartedAt != null && demoStartedAt.isNotEmpty) {
        await txn.delete(
          'sync_deletions',
          where: 'deleted_at >= ?',
          whereArgs: [demoStartedAt],
        );
      } else {
        // Fallback: clear sync_deletions only if no real school records exist locally
        final realStudents = await txn.rawQuery(
          'SELECT COUNT(*) AS cnt FROM students WHERE school_id != ?',
          [demoSchoolId],
        );
        final realCount = (realStudents.first['cnt'] as int?) ?? 0;
        if (realCount == 0) {
          await txn.delete('sync_deletions');
        }
      }
    });
  }

  /// Launches a realistic Ugandan secondary school demo locally without touching the cloud server
  static Future<void> enterPitchDemoMode() async {
    final prefs = await SharedPreferences.getInstance();
    final prevDemoStartedAt = prefs.getString(_demoStartedAtKey);
    await _deleteOnlyDemoRows(demoStartedAt: prevDemoStartedAt);

    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final yearId = _uuid.v4();
    final termId = _uuid.v4();
    final aoiExamId = _uuid.v4();
    final eotExamId = _uuid.v4();

    await prefs.setBool('is_pitch_demo_mode', true);
    await prefs.setString(_demoStartedAtKey, nowIso);
    await prefs.setString('school_id', demoSchoolId);
    await prefs.setString('school_name', 'Nile Valley Model SS (Demo)');
    await prefs.setString(
      'school_motto',
      'Excellence Through Discipline & Innovation',
    );
    await prefs.setString(
      'school_address',
      'Plot 14, Mbarara–Isingiro Road, Uganda',
    );
    await prefs.setString('school_phone', '+256 772 000 111');
    await prefs.setString('school_email', 'info@nilevalley-demo.ac.ug');
    await prefs.setString('school_uneb_center', 'U0842/001');

    final db = await LocalDatabase.instance.database;

    await db.transaction((txn) async {
      // 1. Academic Year & Term
      await txn.insert('academic_years', {
        'id': yearId,
        'school_id': demoSchoolId,
        'name': '2026',
        'is_current': 1,
      });
      await txn.insert('terms', {
        'id': termId,
        'school_id': demoSchoolId,
        'academic_year_id': yearId,
        'name': 'Term 1',
        'is_current': 1,
      });

      // 2. Classes (O-Level & A-Level)
      final s1Id = _uuid.v4();
      final s2Id = _uuid.v4();
      final s3Id = _uuid.v4();
      final s4Id = _uuid.v4();
      final s5Id = _uuid.v4();

      for (final c in [
        {'id': s1Id, 'name': 'S.1 East', 'level': 'O-Level', 'sort': 1},
        {'id': s2Id, 'name': 'S.2 East', 'level': 'O-Level', 'sort': 2},
        {'id': s3Id, 'name': 'S.3 Science', 'level': 'O-Level', 'sort': 3},
        {'id': s4Id, 'name': 'S.4 Candidate', 'level': 'O-Level', 'sort': 4},
        {'id': s5Id, 'name': 'S.5 Sciences', 'level': 'A-Level', 'sort': 5},
      ]) {
        await txn.insert('classes', {
          'id': c['id'],
          'school_id': demoSchoolId,
          'name': c['name'],
          'level': c['level'],
          'sort_order': c['sort'],
        });
      }

      // 3. Subjects
      final mathId = _uuid.v4();
      final engId = _uuid.v4();
      final phyId = _uuid.v4();
      final bioId = _uuid.v4();
      final histId = _uuid.v4();

      for (final sub in [
        {'id': mathId, 'name': 'Mathematics', 'code': 'MTC', 'level': 'O-Level'},
        {
          'id': engId,
          'name': 'English Language',
          'code': 'ENG',
          'level': 'O-Level',
        },
        {'id': phyId, 'name': 'Physics', 'code': 'PHY', 'level': 'O-Level'},
        {'id': bioId, 'name': 'Biology', 'code': 'BIO', 'level': 'O-Level'},
        {
          'id': histId,
          'name': 'History & Political Ed.',
          'code': 'HIS',
          'level': 'O-Level',
        },
      ]) {
        await txn.insert('subjects', {
          'id': sub['id'],
          'school_id': demoSchoolId,
          'name': sub['name'],
          'code': sub['code'],
          'level': sub['level'],
        });
      }

      // 4. Exam Sets
      await txn.insert('exam_sets', {
        'id': aoiExamId,
        'school_id': demoSchoolId,
        'term_id': termId,
        'name': 'Activities of Integration (AoI)',
        'weight_percentage': 20.0,
      });
      await txn.insert('exam_sets', {
        'id': eotExamId,
        'school_id': demoSchoolId,
        'term_id': termId,
        'name': 'End of Term Examinations',
        'weight_percentage': 80.0,
      });

      // 5. Fee Structures for S.1 East
      for (final fs in [
        {'sec': 'day', 'head': 'Tuition Fees', 'amt': 350000.0},
        {'sec': 'day', 'head': 'Lunch & Welfare', 'amt': 100000.0},
        {'sec': 'boarding', 'head': 'Tuition Fees', 'amt': 350000.0},
        {'sec': 'boarding', 'head': 'Boarding & Meals', 'amt': 420000.0},
      ]) {
        await txn.insert('fee_structures', {
          'id': _uuid.v4(),
          'school_id': demoSchoolId,
          'term_id': termId,
          'class_id': s1Id,
          'section': fs['sec'],
          'vote_head': fs['head'],
          'amount': fs['amt'],
        });
      }

      // 6. Sample Learners + CBC Marks + Fee Payments
      final sampleStudents = [
        {
          'reg': 'NVH/2026/001',
          'fn': 'Ainomugisha',
          'ln': 'Brenda',
          'gen': 'female',
          'sec': 'boarding',
          'gName': 'Mr. Tumusiime Godfrey',
          'gPhone': '+256772410221',
          'paid': 650000.0,
          'baseAoi': 2.7,
          'baseEot': 78.0,
        },
        {
          'reg': 'NVH/2026/002',
          'fn': 'Mugisha',
          'ln': 'Brian',
          'gen': 'male',
          'sec': 'day',
          'gName': 'Mrs. Kyomugisha Grace',
          'gPhone': '+256701889312',
          'paid': 450000.0,
          'baseAoi': 2.4,
          'baseEot': 68.0,
        },
        {
          'reg': 'NVH/2026/003',
          'fn': 'Ninsiima',
          'ln': 'Patience',
          'gen': 'female',
          'sec': 'boarding',
          'gName': 'Mr. Nuwagaba Charles',
          'gPhone': '+256782550190',
          'paid': 770000.0,
          'baseAoi': 2.9,
          'baseEot': 84.0,
        },
        {
          'reg': 'NVH/2026/004',
          'fn': 'Tumwebaze',
          'ln': 'Innocent',
          'gen': 'male',
          'sec': 'day',
          'gName': 'Mr. Byaruhanga Peter',
          'gPhone': '+256752301994',
          'paid': 300000.0,
          'baseAoi': 2.1,
          'baseEot': 59.0,
        },
      ];

      final subjectIds = [mathId, engId, phyId, bioId, histId];
      int rcptSeq = 1;
      for (final st in sampleStudents) {
        final sid = _uuid.v4();
        await txn.insert('students', {
          'id': sid,
          'school_id': demoSchoolId,
          'registration_no': st['reg'],
          'first_name': st['fn'],
          'last_name': st['ln'],
          'gender': st['gen'],
          'current_class_id': s1Id,
          'section': st['sec'],
          'bursary_percentage': 0.0,
          'fee_deduction_amount': 0.0,
          'guardian_name': st['gName'],
          'guardian_phone': st['gPhone'],
          'status': 'active',
          'is_synced': 1,
          'updated_at': nowIso,
        });

        await txn.insert('fee_payments', {
          'id': _uuid.v4(),
          'school_id': demoSchoolId,
          'student_id': sid,
          'term_id': termId,
          'receipt_number': 'RCP-2026-${rcptSeq.toString().padLeft(4, '0')}',
          'amount_paid': st['paid'],
          'payment_method': 'bank_transfer',
          'transaction_reference': 'STANBIC-SLIP-88$rcptSeq',
          'received_by': 'Demo Bursar',
          'paid_at': nowIso,
          'is_synced': 1,
        });
        rcptSeq++;

        final baseAoi = st['baseAoi'] as double;
        final baseEot = st['baseEot'] as double;

        for (int i = 0; i < subjectIds.length; i++) {
          final aoi1 = (baseAoi - (i * 0.05)).clamp(0.9, 3.0);
          final aoi2 = (baseAoi + (i.isEven ? 0.1 : -0.1)).clamp(0.9, 3.0);
          final aoi3 = baseAoi.clamp(0.9, 3.0);
          final eot = (baseEot + ((2 - i) * 2.5)).clamp(0.0, 100.0);

          final aoiAvg = (aoi1 + aoi2 + aoi3) / 3.0;
          final aoiOutOf20 = (aoiAvg / 3.0) * 20.0;
          final eotOutOf80 = (eot / 100.0) * 80.0;
          final totalScore =
              double.parse((aoiOutOf20 + eotOutOf80).toStringAsFixed(2));

          String grade = 'E';
          String comment = 'Needs additional remedial support.';
          if (totalScore >= 80) {
            grade = 'A';
            comment = 'Exceptional mastery of CBC competencies.';
          } else if (totalScore >= 70) {
            grade = 'B';
            comment = 'Very good competency demonstrated.';
          } else if (totalScore >= 60) {
            grade = 'C';
            comment = 'Satisfactory progress across assessments.';
          } else if (totalScore >= 50) {
            grade = 'D';
            comment = 'Fair performance; revise core concepts.';
          }

          await txn.insert('marks', {
            'id': _uuid.v4(),
            'school_id': demoSchoolId,
            'student_id': sid,
            'subject_id': subjectIds[i],
            'exam_set_id': eotExamId,
            'term_id': termId,
            'aoi_1': double.parse(aoi1.toStringAsFixed(2)),
            'aoi_2': double.parse(aoi2.toStringAsFixed(2)),
            'aoi_3': double.parse(aoi3.toStringAsFixed(2)),
            'eot_score': double.parse(eot.toStringAsFixed(2)),
            'score': totalScore,
            'grade': grade,
            'teacher_comment': comment,
            'entered_by': 'Mr. Kato Samuel',
            'is_locked': 0,
            'is_synced': 1,
            'updated_at': nowIso,
          });
        }
      }

      // 7. Sample Teachers & Payroll
      final teacher1Id = _uuid.v4();
      await txn.insert('staff_profiles', {
        'id': teacher1Id,
        'school_id': demoSchoolId,
        'staff_no': 'STF/2026/001',
        'full_name': 'Mr. Kato Samuel',
        'staff_category': 'teaching',
        'role_title': 'Mathematics & Physics Teacher',
        'phone': '+256772900112',
        'email': 'kato@nilevalley-demo.ac.ug',
        'qualification': 'B.Sc. Education',
        'contract_type': 'full_time',
        'base_salary': 850000.0,
        'allowances': 150000.0,
        'nssf_deduction': 42500.0,
        'paye_deduction': 0.0,
        'payment_method': 'bank_transfer',
        'account_details': 'Centenary Bank 3100492011',
        'status': 'active',
        'is_synced': 1,
        'updated_at': nowIso,
      });

      final monthStr = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      await txn.insert('staff_payroll', {
        'id': _uuid.v4(),
        'school_id': demoSchoolId,
        'staff_id': teacher1Id,
        'term_id': termId,
        'payroll_month': monthStr,
        'payment_type': 'salary',
        'voucher_number': 'SAL-2026-0001-DEMO1',
        'base_salary': 850000.0,
        'allowances': 0.0,
        'deductions': 42500.0,
        'net_paid': 807500.0,
        'payment_method': 'bank_transfer',
        'transaction_reference': 'EFT-99012',
        'notes': 'Monthly basic salary',
        'paid_by': 'Demo Bursar',
        'paid_at': nowIso,
        'is_synced': 1,
        'updated_at': nowIso,
      });

      // 8. Sample Procurement & Expenditure
      await txn.insert('procurement_orders', {
        'id': _uuid.v4(),
        'school_id': demoSchoolId,
        'term_id': termId,
        'lpo_number': 'LPO-2026-0001-DEMO1',
        'supplier_name': 'Ankole Millers & Grain Ltd',
        'supplier_phone': '+256772611009',
        'category': 'Food & Welfare',
        'item_description': 'Super Grade Posho (100kg Bags)',
        'quantity': 15.0,
        'unit': 'Bags',
        'unit_price': 180000.0,
        'total_cost': 2700000.0,
        'status': 'approved',
        'order_date': nowIso.split('T').first,
        'is_synced': 1,
        'updated_at': nowIso,
      });

      await txn.insert('school_expenditures', {
        'id': _uuid.v4(),
        'school_id': demoSchoolId,
        'term_id': termId,
        'voucher_number': 'PV-2026-0001-DEMO1',
        'category': 'Utilities & Water',
        'description': 'UMEME Pre-paid Electricity Yaka Token',
        'payee_name': 'UMEME Uganda Ltd',
        'amount': 450000.0,
        'payment_method': 'mtn_momo',
        'reference_no': 'YAKA-44910293',
        'approved_by': 'Demo Head Teacher',
        'spent_at': nowIso,
        'is_synced': 1,
        'updated_at': nowIso,
      });

      // 9. Sample School Notifications & Deadlines
      await txn.insert('school_notifications', {
        'id': _uuid.v4(),
        'school_id': demoSchoolId,
        'title': 'Term 1 AoI & EoT Marks Submission Deadline',
        'message':
            'All subject teachers should finalize AoI 1–3 and End of Term scores before Friday 5:00 PM for report card verification.',
        'category': 'deadline',
        'target_role': 'all',
        'due_date': now.add(const Duration(days: 5)).toIso8601String().split('T').first,
        'created_by_name': 'Director of Studies',
        'created_by_role': 'dos',
        'read_by_users': '',
        'is_synced': 1,
        'created_at': nowIso,
        'updated_at': nowIso,
      });

      await txn.insert('school_notifications', {
        'id': _uuid.v4(),
        'school_id': demoSchoolId,
        'title': 'Mid-Term Fees Clearance & Bank Slip Verification',
        'message':
            'Parents paying via Stanbic or MTN MoMo should present deposit slips at the Bursar office for official receipting.',
        'category': 'finance',
        'target_role': 'all',
        'due_date': now.add(const Duration(days: 10)).toIso8601String().split('T').first,
        'created_by_name': 'School Bursar',
        'created_by_role': 'bursar',
        'read_by_users': '',
        'is_synced': 1,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
    });
  }

  /// Exits Pitch Demo Mode and removes ONLY demo rows so client school data is untouched
  static Future<void> exitPitchDemoMode() async {
    final prefs = await SharedPreferences.getInstance();
    final demoStartedAt = prefs.getString(_demoStartedAtKey);
    await _deleteOnlyDemoRows(demoStartedAt: demoStartedAt);
    await prefs.setBool('is_pitch_demo_mode', false);
    await prefs.remove(_demoStartedAtKey);
    await prefs.remove('school_id');
    await prefs.setString('school_name', 'SkulEdu Platform HQ');
    await prefs.remove('school_motto');
    await prefs.remove('school_address');
    await prefs.remove('school_phone');
    await prefs.remove('school_email');
    await prefs.remove('school_uneb_center');
  }
}