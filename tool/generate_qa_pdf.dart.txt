import 'dart:io';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

Future<void> main() async {
  final pdf = pw.Document();
  final navy = PdfColor.fromHex('#0B2942');
  final teal = PdfColor.fromHex('#00A896');
  final slate = PdfColor.fromHex('#0F172A');
  final muted = PdfColor.fromHex('#64748B');
  final lightBg = PdfColor.fromHex('#F1F5F9');

  pw.Widget sectionHeader(String title) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(top: 14, bottom: 8),
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: pw.BoxDecoration(
        color: lightBg,
        border: pw.Border(left: pw.BorderSide(color: navy, width: 3.5)),
      ),
      child: pw.Text(
        title,
        style: pw.TextStyle(
          color: navy,
          fontSize: 12,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  pw.Widget subHeading(String title) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(top: 8, bottom: 4),
      child: pw.Text(
        title,
        style: pw.TextStyle(
          color: teal,
          fontSize: 10.5,
          fontWeight: pw.FontWeight.bold,
        ),
      ),
    );
  }

  pw.Widget bullet(String lead, String body, {bool isCheck = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(left: 6, bottom: 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 18,
            child: pw.Text(
              isCheck ? '[ ]' : '*',
              style: pw.TextStyle(
                color: isCheck ? navy : teal,
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
          pw.Expanded(
            child: pw.RichText(
              text: pw.TextSpan(
                style: pw.TextStyle(color: slate, fontSize: 9.5, lineSpacing: 1.5),
                children: [
                  pw.TextSpan(
                    text: '$lead: ',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                  ),
                  pw.TextSpan(text: body),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget codeBox(String line) {
    return pw.Container(
      width: double.infinity,
      margin: const pw.EdgeInsets.only(left: 8, right: 8, bottom: 5),
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: pw.BoxDecoration(
        color: PdfColor.fromHex('#F8FAFC'),
        border: pw.Border.all(color: PdfColor.fromHex('#CBD5E1')),
        borderRadius: pw.BorderRadius.circular(4),
      ),
      child: pw.Text(
        line,
        style: pw.TextStyle(
          font: pw.Font.courier(),
          fontSize: 9,
          color: navy,
        ),
      ),
    );
  }

  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 36),
      footer: (context) => pw.Container(
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: PdfColor.fromHex('#CBD5E1'), width: 0.5),
          ),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              'SkulEdu Offline-First School Management Suite -- QA & Implementation Reference',
              style: pw.TextStyle(fontSize: 8, color: muted),
            ),
            pw.Text(
              'Page ${context.pageNumber} of ${context.pagesCount}',
              style: pw.TextStyle(
                fontSize: 8,
                color: navy,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      build: (context) => [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(16),
          decoration: pw.BoxDecoration(
            color: navy,
            borderRadius: pw.BorderRadius.circular(6),
            border: pw.Border(bottom: pw.BorderSide(color: teal, width: 4)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'SKULEDU APP',
                style: pw.TextStyle(
                  color: PdfColor.fromHex('#5EEAD4'),
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Implementation Summary & QA Testing Guide',
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                'Complete Audit Hardening (36 Files + Flutter Analyze Fixes) | Uganda NCDC CBC & Laravel Sync',
                style: pw.TextStyle(
                  color: PdfColor.fromHex('#CBD5E1'),
                  fontSize: 9.5,
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
        pw.Text(
          'This guide summarizes all security, multi-tenancy, offline sync, RBAC, academic, finance, licensing, and build fixes applied across your Laravel backend and Flutter client, followed by a step-by-step QA checklist.',
          style: pw.TextStyle(fontSize: 9.5, color: slate),
        ),

        sectionHeader('PART 1 -- SUMMARY OF IMPLEMENTED CHANGES'),

        subHeading('1. Security, Authentication & Multi-Tenancy Isolation'),
        bullet('Plaintext Cache Removed', 'Removed all reads/writes of user_plain_cache across main.dart, login_screen.dart, api_sync_service.dart, main_shell.dart, and super_admin_screen.dart. Startup scrubs legacy cached passwords.'),
        bullet('Strict Session Verification', 'main.dart requires both non-empty auth_token and user_role before entering MainShell.'),
        bullet('Server-Authoritative Tenant Isolation', 'SyncController derives school_id strictly from the authenticated user. Client queries scope by school_id and clear local SQLite tables when switching schools.'),
        bullet('Configurable Server API URL', 'Replaced hardcoded localhost URLs with ApiSyncService.getBaseUrl() / setBaseUrl() and --dart-define=SKULEDU_API_URL on LoginScreen, SettingsScreen, and SuperAdminScreen.'),
        bullet('Creator Super-Admin Hardening', 'SuperAdminController & SuperAdminScreen enforce password strength, creator re-authentication before destructive actions, and fix +1 Term / +1 Year extensions on expired licenses.'),

        subHeading('2. Offline-First Sync Engine, Tombstones & SQLite Integrity'),
        bullet('Deletion Tombstones', 'Added LocalDatabase.queueDeletion(table, id) and sync_deletions handling across SyncController, ApiSyncService, students_screen, classes_subjects_screen, fees_screen, procurement_expenses_screen, staff_payroll_screen, teacher_detail_screen, and notifications_panel.'),
        bullet('Server-to-Client Deletions', 'ApiSyncService applies soft-deleted records (deleted_at != null) and deletion tombstones during pull so deleted items never reappear.'),
        bullet('Concurrency-Safe Sync Marking', 'Push marks only exact pushed record IDs as is_synced = 1 and removes only pushed sync_deletions IDs inside a DB transaction.'),
        bullet('Database Performance & Migrations', 'Added synchronous LocalDatabase.ensureInitialized(), WAL flush on closeAndReset(), SQLite indexes, and Laravel migrations (create_school_notifications_table & add_sync_hardening_columns).'),

        subHeading('3. Role-Based Access Control (RBAC) & Navigation'),
        bullet('Route & Tab Guards', 'main_shell.dart enforces role access per screen (admin/headteacher, bursar, director_of_studies, teacher, super_admin).'),
        bullet('Action-Level Guards', 'Student delete restricted to Admin roles; payroll voucher actions guarded by finance/admin permissions; mark-locking enforced.'),

        subHeading('4. Academics, Uganda NCDC CBC Grading & Report Cards'),
        bullet('Accurate CBC Weighting', 'Standardized AoI (20%) + EOT converted out of 80 (eot_80 = (eot / 100) * 80) -> Total 100% with A-E grading across marks_entry_screen, report_cards_screen, learner_report_detail_screen, and student_detail_screen.'),
        bullet('Term Scoping & History', 'Marks, exam sets, and student report views scope to the active term, with an "All Terms History" toggle on student_detail_screen.'),
        bullet('Atomic Batch Promotion', 'students_screen runs class promotions inside DB transactions with RBAC checks and collision-safe temporary registration numbers.'),

        subHeading('5. Bursar Finance, Payroll, Procurement & Exports'),
        bullet('Term-Scoped Fee Ledgers', 'fees_screen and student_detail_screen calculate fee structures, bursaries, deductions, + Must-Pay Charge, and payments against the active term.'),
        bullet('Payroll & Procurement Safety', 'teacher_detail_screen uses UUID-suffixed SAL/ALW voucher numbers, historical months, sanitized voucher PDF names, and guarded voucher deletes + tombstones.'),
        bullet('Safe CSV & Backups', 'students_screen exports CSV to Documents/SkulEdu_Exports with formula-injection neutralization (=, +, -, @). backup_service guards against path traversal.'),

        subHeading('6. Licensing, Demo Mode, Notifications & Branding'),
        bullet('Tamper-Resistant Licensing', 'license_manager.dart uses HMAC-SHA256 signatures, signed anti-clock-rollback guard (lic_last_seen_at), signed 14-day trial window, cross-school license rejection, calendar checks on offline codes, and grace_period/expired states.'),
        bullet('Notifications & Demo Mode', 'notifications_panel sets is_synced = 0 & updated_at on reads, aligns the 10-table unsynced badge counter, and scopes marks alerts by active term. demo_seeder runs atomically with timestamp-scoped deletion cleanup.'),
        bullet('Validated Branding PDFs', 'school_branding.dart removes fabricated Mbarara defaults, checks PNG/JPEG magic bytes + <= 5 MB size with safe pw.MemoryImage fallback, and adds SchoolBranding.clear().'),

        subHeading('7. Build & Flutter Analyze Fixes'),
        bullet('Resolved Compile Errors', 'Removed await on synchronous ensureInitialized() in main.dart, restored getBaseUrl()/setBaseUrl()/defaultBaseUrl in api_sync_service.dart, updated login_screen.dart to match, and updated test/widget_test.dart to test SkulEduApp.'),

        sectionHeader('PART 2 -- PRE-FLIGHT COMMANDS'),
        codeBox('php artisan migrate'),
        codeBox('php artisan serve --host=127.0.0.1 --port=8080'),
        codeBox('flutter analyze'),
        codeBox('flutter run -d windows'),

        sectionHeader('PART 3 -- STEP-BY-STEP QA TESTING CHECKLIST'),

        subHeading('Test Suite 1: Login, Server URL & Offline Mode'),
        bullet('Custom Server URL', 'On LoginScreen, click Server URL, save a URL, reopen, and Reset Default. Confirm persistence after restart.', isCheck: true),
        bullet('Online Sign-In', 'Sign in online with valid credentials. Confirm school branding loads, user_plain_cache stays absent, and restart keeps session active.', isCheck: true),
        bullet('Offline Staff Login', 'Stop Laravel, sign out, and sign back in with the same email/password to verify local SHA-256 login.', isCheck: true),
        bullet('Deactivated Account Block', 'Deactivate a staff account via Admin, sync, and verify offline login is rejected.', isCheck: true),

        subHeading('Test Suite 2: RBAC & Multi-School Isolation'),
        bullet('Teacher Role', 'Confirm only allowed academic screens appear and Bursar/Payroll/Admin actions are blocked.', isCheck: true),
        bullet('Bursar Role', 'Confirm Fees, Payroll, and Procurement & Expenses work while Super Admin / restricted Admin controls remain blocked.', isCheck: true),
        bullet('School Switch Isolation', 'Log out of School A and sign in online to School B. Confirm zero student, fee, or logo leakage.', isCheck: true),

        subHeading('Test Suite 3: Academics, CBC Marks & Report Cards'),
        bullet('AoI + EOT Calculation', 'Enter AoI (/3) and EOT (/100) in Marks Entry. Confirm EOT converts to /80 ((eot/100)*80), Total = AoI + EOT/80, and Grade A-E updates.', isCheck: true),
        bullet('Report Card PDFs', 'Generate single and batch class report PDFs. Verify real school letterhead (never fake Mbarara default) and accurate scores.', isCheck: true),
        bullet('Batch Promotion', 'Promote learners to the next class in Students screen and verify persistence after restart and sync.', isCheck: true),

        subHeading('Test Suite 4: Fees, Payroll, Procurement & Exports'),
        bullet('Term-Scoped Balances', 'Record a fee payment and + Must-Pay Charge. Toggle "All Terms History" in Student Detail to compare active-term vs all-terms totals.', isCheck: true),
        bullet('Payroll Vouchers', 'Issue salary & allowance in Teacher Detail / Staff Payroll. Confirm unique SAL/ALW voucher numbers, print PDF, delete a test voucher, and sync.', isCheck: true),
        bullet('CSV & Backups', 'Export students CSV (test a name starting with =CMD to verify neutralization) and inspect Documents/SkulEdu_Exports. Create & verify a DB backup in Settings.', isCheck: true),

        subHeading('Test Suite 5: Sync, Deletion Tombstones, Notifications & Demo Mode'),
        bullet('Deletion Tombstones', 'Delete a student, expenditure, notification, and fee structure item offline, click Sync, restart/re-pull, and confirm they stay deleted.', isCheck: true),
        bullet('Notification Read Sync', 'Mark a notice read, check the unsynced counter increments, sync, and verify read state persists.', isCheck: true),
        bullet('Pitch Demo Mode', 'Enter Pitch Demo Mode, browse sample data, exit Demo Mode, and confirm real school records and pending sync queue remain untouched.', isCheck: true),

        subHeading('Test Suite 6: Licensing, Clock Rollback & Super Admin'),
        bullet('Offline Activation Code', 'In Super Admin, generate an offline SKL-YYYYMMDD-XXXXXXXX code, apply it on that school, and confirm expiry updates.', isCheck: true),
        bullet('Expired Extension Fix', 'Click +1 Term or +1 Year on an expired school in Super Admin and confirm new expiry extends forward from today.', isCheck: true),
        bullet('Clock Rollback Guard', 'Set your PC clock backward by 30 days and reopen the app to verify LicenseManager flags clock tampering instead of adding free days.', isCheck: true),
      ],
    ),
  );

  final outFile = File('SkulEdu_Implementation_and_Testing_Guide.pdf');
  await outFile.writeAsBytes(await pdf.save());
  stdout.writeln('Generated PDF: ${outFile.absolute.path}');
}