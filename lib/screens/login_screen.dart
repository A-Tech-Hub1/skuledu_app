import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../database/local_db.dart';
import '../services/api_sync_service.dart';
import '../services/doh_http_client.dart';
import 'main_shell.dart';
import 'onboarding_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _syncService = ApiSyncService();

  bool _obscurePassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  static const Color _navy = Color(0xFF0B2942);
  static const Color _navyDeep = Color(0xFF071E32);
  static const Color _teal = Color(0xFF00A896);

  @override
  void initState() {
    super.initState();
    _prefillLastEmail();
  }

  Future<void> _prefillLastEmail() async {
    final prefs = await SharedPreferences.getInstance();
    final lastEmail = prefs.getString('user_email') ?? '';
    if (lastEmail.isNotEmpty && mounted) {
      setState(() => _emailCtrl.text = lastEmail);
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _openOnboarding() async {
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const OnboardingScreen()),
    );
  }

  Future<void> _copySupport(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied: $text'),
        backgroundColor: _teal,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _cacheLocalStaffUser({
    required Map<String, dynamic> loginData,
    required SharedPreferences prefs,
    required String email,
    required String passHash,
  }) async {
    final userObj = loginData['user'];
    if (userObj is! Map) return;
    final role = (userObj['role'] ?? 'teacher').toString().toLowerCase();
    if (role == 'super_admin') return;

    final db = await LocalDatabase.instance.database;
    final schoolId = (loginData['school']?['id'] ??
            prefs.getString('school_id') ??
            'local_school_01')
        .toString();

    await db.rawInsert('''
      INSERT OR REPLACE INTO staff_users
      (id, school_id, full_name, email, password_hash, role, phone, is_active, is_synced, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, 1, 1, ?)
    ''', [
      userObj['id'].toString(),
      schoolId,
      (userObj['full_name'] ?? 'Staff User').toString(),
      email,
      passHash,
      role,
      userObj['phone']?.toString(),
      DateTime.now().toUtc().toIso8601String(),
    ]);
  }

  Future<void> _completeOfflineLogin({
    required SharedPreferences prefs,
    required Map<String, dynamic> staff,
    required String email,
  }) async {
    final staffId = staff['id'].toString();
    final existingToken = (prefs.getString('auth_token') ?? '').trim();
    final existingUserId = (prefs.getString('user_id') ?? '').trim();
    final keepExistingOnlineToken = existingToken.isNotEmpty &&
        existingToken != 'offline_local_token' &&
        !existingToken.startsWith('offline_session_') &&
        existingUserId == staffId;

    await prefs.setBool('is_pitch_demo_mode', false);
    if (!keepExistingOnlineToken) {
      await prefs.setString('auth_token', 'offline_local_token');
    }
    await prefs.setString('user_id', staffId);
    await prefs.setString('user_name', staff['full_name'].toString());
    await prefs.setString('user_email', email);
    await prefs.remove('user_plain_cache');
    await prefs.setString(
      'user_role',
      (staff['role'] ?? 'teacher').toString().toLowerCase(),
    );
    await prefs.setString('school_id', staff['school_id'].toString());
  }

  /// Runs after entering MainShell using the in-memory password (never stored to disk).
  /// Silently upgrades `offline_local_token` to a real Sanctum token when internet is available
  /// and kicks off an immediate sync.
  static Future<void> _upgradeSessionInBackground({
    required String email,
    required String password,
    required String passHash,
  }) async {
    final service = ApiSyncService();
    try {
      final loginData = await service
          .login(email, password)
          .timeout(const Duration(seconds: 45));

      final userObj = loginData['user'];
      if (userObj is Map) {
        final role = (userObj['role'] ?? 'teacher').toString().toLowerCase();
        if (role != 'super_admin') {
          final prefs = await SharedPreferences.getInstance();
          final db = await LocalDatabase.instance.database;
          final schoolId = (loginData['school']?['id'] ??
                  prefs.getString('school_id') ??
                  'local_school_01')
              .toString();
          await db.rawInsert('''
            INSERT OR REPLACE INTO staff_users
            (id, school_id, full_name, email, password_hash, role, phone, is_active, is_synced, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, 1, 1, ?)
          ''', [
            userObj['id'].toString(),
            schoolId,
            (userObj['full_name'] ?? 'Staff User').toString(),
            email,
            passHash,
            role,
            userObj['phone']?.toString(),
            DateTime.now().toUtc().toIso8601String(),
          ]);
        }
      }

      // Now we have a real Sanctum token — push local changes & pull updates.
      await service.syncAll();
    } catch (_) {
      // Remain smoothly in offline mode; user can tap Sync Now later to reconnect.
    }
  }

  bool _looksLikeConnectivityError(String rawMsg) {
    final lower = rawMsg.toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('clientexception') ||
        lower.contains('timeoutexception') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('connection closed') ||
        lower.contains('network is unreachable') ||
        lower.contains('failed host lookup') ||
        lower.contains('handshakeexception') ||
        lower.contains('unknown host') ||
        lower.contains('could not translate host name') ||
        lower.contains('no such host') ||
        lower.contains('errno = 11001') ||
        lower.contains('formatexception') ||
        lower.contains('<!doctype') ||
        lower.contains('502') ||
        lower.contains('503') ||
        lower.contains('504') ||
        lower.contains('sqlstate[08006]') ||
        lower.contains('no internet') ||
        lower.contains('cannot reach') ||
        lower.contains('could not reach') ||
        lower.contains('unable to reach') ||
        lower.contains('could not connect') ||
        lower.contains('cannot connect') ||
        lower.contains('waking up') ||
        lower.contains('timed out') ||
        lower.contains('took too long');
  }

  Future<void> _handleSignIn() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final email = _emailCtrl.text.trim().toLowerCase();
    final password = _passwordCtrl.text.trim();
    final passHash = sha256.convert(utf8.encode(password)).toString();

    try {
      final prefs = await SharedPreferences.getInstance();
      final db = await LocalDatabase.instance.database;

      // 1. OFFLINE-FIRST: Check cached local staff account first for instant sign-in.
      final staffRows = await db.query(
        'staff_users',
        where: 'LOWER(email) = ?',
        whereArgs: [email],
        limit: 1,
      );

      if (staffRows.isNotEmpty) {
        final staff = staffRows.first;
        final isActive = (staff['is_active'] ?? 1) == 1;
        final storedHash = (staff['password_hash'] ?? '').toString();

        if (storedHash.isNotEmpty && storedHash == passHash) {
          if (!isActive) {
            setState(
              () => _errorMessage =
                  'Your account has been deactivated. Contact School Admin.',
            );
            return;
          }

          await _completeOfflineLogin(
            prefs: prefs,
            staff: staff,
            email: email,
          );

          // Upgrade session & sync silently in the background (zero plaintext storage).
          unawaited(
            _upgradeSessionInBackground(
              email: email,
              password: password,
              passHash: passHash,
            ),
          );

          if (!mounted) return;
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(builder: (_) => const MainShell()),
          );
          return;
        }
      }

      // 2. ONLINE LOGIN: First time on this device, OR local password hash changed/missing.
      try {
        final loginData = await _syncService
            .login(email, password)
            .timeout(const Duration(seconds: 55));

        await _cacheLocalStaffUser(
          loginData: loginData,
          prefs: prefs,
          email: email,
          passHash: passHash,
        );

        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const MainShell()),
        );
        return;
      } catch (onlineError) {
        final rawMsg = onlineError.toString().replaceAll('Exception: ', '');
        final isNetworkError = _looksLikeConnectivityError(rawMsg);

        if (isNetworkError && staffRows.isNotEmpty) {
          setState(
            () => _errorMessage =
                'Incorrect password for cached offline account "$email".',
          );
          return;
        }

        if (isNetworkError) {
          final friendly = DohHttpClient.friendlyErrorMessage(onlineError);
          final lowerFriendly = friendly.toLowerCase();
          final lowerRaw = rawMsg.toLowerCase();
          if (lowerRaw.contains('<!doctype') ||
              lowerRaw.contains('formatexception') ||
              lowerRaw.contains('502') ||
              lowerRaw.contains('503') ||
              lowerFriendly.contains('waking up')) {
            setState(() => _errorMessage = friendly);
          } else {
            setState(
              () => _errorMessage =
                  '$friendly\nThis account ("$email") is not saved on this device yet. Connect to the internet once to sign in and enable offline access.',
            );
          }
        } else {
          setState(
            () => _errorMessage =
                DohHttpClient.friendlyErrorMessage(onlineError),
          );
        }
      }
    } catch (e) {
      setState(
        () => _errorMessage = DohHttpClient.friendlyErrorMessage(e),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _buildLogo({double size = 64, double radius = 16}) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: _navy.withValues(alpha: 0.10),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Image.asset(
        'assets/images/skuledu_logo.png',
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [_navy, _teal],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(radius * 0.65),
          ),
          child: Icon(
            Icons.school_rounded,
            color: Colors.white,
            size: size * 0.5,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner() {
    if (_errorMessage == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              Icons.error_outline_rounded,
              color: Colors.red.shade700,
              size: 18,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _errorMessage!,
              style: TextStyle(
                color: Colors.red.shade900,
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormFields({required bool isMobile}) {
    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Welcome back',
              textAlign: isMobile ? TextAlign.left : TextAlign.center,
              style: TextStyle(
                fontSize: isMobile ? 24 : 28,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0F172A),
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              'Sign in to continue to your school workspace',
              textAlign: isMobile ? TextAlign.left : TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                color: Color(0xFF64748B),
              ),
            ),
            SizedBox(height: isMobile ? 22 : 28),
            _buildErrorBanner(),
            const Text(
              'Email address',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              style: const TextStyle(
                fontSize: 14.5,
                color: Color(0xFF0F172A),
              ),
              decoration: const InputDecoration(
                hintText: 'name@school.ac.ug',
                prefixIcon: Icon(
                  Icons.mail_outline_rounded,
                  size: 19,
                  color: Color(0xFF64748B),
                ),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              ),
              validator: (v) =>
                  (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
            ),
            const SizedBox(height: 16),
            const Text(
              'Password',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _passwordCtrl,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              style: const TextStyle(
                fontSize: 14.5,
                color: Color(0xFF0F172A),
              ),
              onFieldSubmitted: (_) => _isLoading ? null : _handleSignIn(),
              decoration: InputDecoration(
                hintText: 'Enter your password',
                prefixIcon: const Icon(
                  Icons.lock_outline_rounded,
                  size: 19,
                  color: Color(0xFF64748B),
                ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 19,
                    color: const Color(0xFF64748B),
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              validator: (v) =>
                  (v == null || v.isEmpty) ? 'Enter your password' : null,
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _isLoading ? null : _handleSignIn,
                child: _isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.2,
                        ),
                      )
                    : const Text(
                        'Sign In',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 6,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () =>
                        _copySupport('adminskuledu@gmail.com', 'Support email'),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.email_outlined,
                          size: 13.5,
                          color: _teal,
                        ),
                        SizedBox(width: 5),
                        Text(
                          'adminskuledu@gmail.com',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _copySupport('+256 794421622', 'Support phone'),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.phone_outlined,
                          size: 13.5,
                          color: _teal,
                        ),
                        SizedBox(width: 5),
                        Text(
                          '+256 794421622',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    final screenH = MediaQuery.of(context).size.height;
    final compact = screenH < 660;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F7FB),
        body: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            children: [
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [_navyDeep, _navy, Color(0xFF0E4A5C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.only(
                    bottomLeft: Radius.circular(28),
                    bottomRight: Radius.circular(28),
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      compact ? 10 : 14,
                      16,
                      compact ? 22 : 30,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildLogo(size: compact ? 42 : 48, radius: 13),
                                const SizedBox(width: 12),
                                const Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'SkulEdu',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    Text(
                                      'School Management',
                                      style: TextStyle(
                                        color: Color(0xFF99F6E4),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.14),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              onPressed: _openOnboarding,
                              icon: const Icon(
                                Icons.play_circle_outline_rounded,
                                size: 16,
                              ),
                              label: const Text(
                                'Intro',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: compact ? 16 : 22),
                        const Text(
                          'Smarter learning, organized.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Works seamlessly online & offline on your phone.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  compact ? 14 : 20,
                  16,
                  24,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Container(
                    padding: EdgeInsets.all(compact ? 18 : 22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      boxShadow: [
                        BoxShadow(
                          color: _navy.withValues(alpha: 0.05),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: _buildFormFields(isMobile: true),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Text(
                  'SkulEdu Systems • Uganda',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.grey.shade500,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopLayout() {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Row(
        children: [
          Expanded(
            flex: 5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(
                  'assets/images/onboarding_3.jpg',
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: [_navyDeep, _navy, Color(0xFF0E4A5C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        _navyDeep.withValues(alpha: 0.88),
                        _navy.withValues(alpha: 0.84),
                        const Color(0xFF0E4A5C).withValues(alpha: 0.86),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(48),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          _buildLogo(size: 56, radius: 16),
                          const SizedBox(width: 14),
                          const Text(
                            'SkulEdu',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: _teal.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _teal.withValues(alpha: 0.50),
                              ),
                            ),
                            child: const Text(
                              'SCHOOL MANAGEMENT SUITE',
                              style: TextStyle(
                                color: Color(0xFF5EEAD4),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          const Text(
                            'Smarter School\nOperations.',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 42,
                              fontWeight: FontWeight.w800,
                              height: 1.13,
                              letterSpacing: -0.6,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Academics, Attendance, ID Cards, Bursar & Payroll in one offline-ready workspace.',
                            style: TextStyle(
                              color: Color(0xFFE2E8F0),
                              fontSize: 15.5,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                      const Text(
                        'SkulEdu Systems • Uganda',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 5,
            child: Stack(
              children: [
                Positioned(
                  top: 22,
                  right: 26,
                  child: TextButton.icon(
                    onPressed: _openOnboarding,
                    icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
                    label: const Text('Replay Intro'),
                  ),
                ),
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 48,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 390),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _buildLogo(size: 86, radius: 22),
                          const SizedBox(height: 22),
                          _buildFormFields(isMobile: false),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    return isDesktop ? _buildDesktopLayout() : _buildMobileLayout(context);
  }
}