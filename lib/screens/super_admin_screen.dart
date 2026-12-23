import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_sync_service.dart';
import '../services/doh_http_client.dart';
import '../utils/demo_seeder.dart';
import '../utils/license_manager.dart';

// Unified Phase C design tokens
const Color _navy = Color(0xFF0B2942);
const Color _navyDeep = Color(0xFF081F33);
const Color _teal = Color(0xFF00A896);
const Color _tealBg = Color(0xFFE6F7F5);
const Color _purple = Color(0xFF7C3AED);
const Color _purpleDeep = Color(0xFF4C1D95);
const Color _purpleBg = Color(0xFFF3E8FF);
const Color _info = Color(0xFF0369A1);
const Color _infoBg = Color(0xFFE0F2FE);
const Color _success = Color(0xFF047857);
const Color _successBg = Color(0xFFECFDF5);
const Color _warn = Color(0xFFB45309);
const Color _warnBg = Color(0xFFFFFBEB);
const Color _danger = Color(0xFFB91C1C);
const Color _dangerBg = Color(0xFFFEF2F2);
const Color _surface = Color(0xFFF8FAFC);
const Color _border = Color(0xFFE2E8F0);
const Color _muted = Color(0xFF64748B);
const Color _pageBg = Color(0xFFF4F7FB);

class _ReauthRequiredException implements Exception {
  final String message;
  const _ReauthRequiredException([
    this.message = 'Online Creator authentication required.',
  ]);
}

Map<String, dynamic> _decodeJsonResponse(String body, int statusCode) {
  final trimmed = body.trim();
  if (trimmed.isEmpty || trimmed.startsWith('<')) {
    throw Exception(
      'The server is waking up right now (HTTP $statusCode). Wait 15 seconds and try again.',
    );
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw Exception('Unexpected server response (HTTP $statusCode).');
  } on FormatException {
    throw Exception('Server returned an invalid response (HTTP $statusCode).');
  }
}

String _formatLastActive(dynamic raw) {
  final value = (raw ?? '').toString().trim();
  if (value.isEmpty) return 'Never synced';
  final parsed = DateTime.tryParse(value)?.toLocal();
  if (parsed == null) return value.split('T').first;
  final diff = DateTime.now().difference(parsed);
  if (diff.inMinutes < 2) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 30) return '${diff.inDays}d ago';
  return parsed.toIso8601String().split('T').first;
}

class SuperAdminScreen extends StatefulWidget {
  final VoidCallback? onEnterDemo;
  const SuperAdminScreen({super.key, this.onEnterDemo});

  @override
  State<SuperAdminScreen> createState() => _SuperAdminScreenState();
}

class _SuperAdminScreenState extends State<SuperAdminScreen> {
  final _searchCtrl = TextEditingController();
  final ScrollController _vertCtrl = ScrollController();
  final ScrollController _horizCtrl = ScrollController();

  bool _isLoading = true;
  bool _isLaunchingDemo = false;
  bool _needsReauth = false;
  String? _errorMsg;
  String _statusFilter = 'all';
  List<Map<String, dynamic>> _schools = [];
  Map<String, dynamic> _summary = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _fetchClientSchools(allowInteractiveReauth: false);
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _vertCtrl.dispose();
    _horizCtrl.dispose();
    super.dispose();
  }

  Future<String> _getValidCreatorToken({
    bool forceRefresh = false,
    bool allowInteractiveReauth = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user_plain_cache');
    final token = (prefs.getString('auth_token') ?? '').trim();

    if (!forceRefresh &&
        token.isNotEmpty &&
        token != 'offline_local_token' &&
        !token.startsWith('offline_session_')) {
      return token;
    }

    if (!allowInteractiveReauth) {
      throw const _ReauthRequiredException();
    }

    if (!mounted) {
      throw Exception('Super Admin screen is no longer mounted.');
    }

    final savedEmail = (prefs.getString('user_email') ?? '').trim();
    final freshToken = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CreatorReauthDialog(initialEmail: savedEmail),
    );

    if (freshToken == null || freshToken.trim().isEmpty) {
      throw const _ReauthRequiredException(
        'Creator re-authentication cancelled.',
      );
    }

    return freshToken.trim();
  }

  Future<void> _fetchClientSchools({
    bool allowInteractiveReauth = false,
  }) async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _needsReauth = false;
      _errorMsg = null;
    });

    try {
      final baseUrl = await ApiSyncService.getBaseUrl();
      var token = await _getValidCreatorToken(
        allowInteractiveReauth: allowInteractiveReauth,
      );

      var res = await DohHttpClient.get(
        Uri.parse('$baseUrl/super-admin/schools'),
        headers: {
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
        timeout: const Duration(seconds: 30),
      );

      if (res.statusCode == 401) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('auth_token');
        if (!allowInteractiveReauth) {
          throw const _ReauthRequiredException(
            'Your Creator session expired. Tap Authenticate Online to sign in.',
          );
        }
        token = await _getValidCreatorToken(
          forceRefresh: true,
          allowInteractiveReauth: true,
        );
        res = await DohHttpClient.get(
          Uri.parse('$baseUrl/super-admin/schools'),
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          timeout: const Duration(seconds: 30),
        );
      }

      final data = _decodeJsonResponse(res.body, res.statusCode);
      if (res.statusCode != 200) {
        throw Exception(
          data['message'] ?? 'Failed to load schools (${res.statusCode})',
        );
      }

      if (!mounted) return;
      setState(() {
        _schools = List<Map<String, dynamic>>.from(
          (data['schools'] is List ? data['schools'] : const []),
        );
        _summary = Map<String, dynamic>.from(
          (data['summary'] is Map ? data['summary'] : const {}),
        );
        _needsReauth = false;
        _isLoading = false;
      });
    } on _ReauthRequiredException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _needsReauth = true;
        _errorMsg = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _needsReauth = false;
        _errorMsg = DohHttpClient.friendlyErrorMessage(e);
      });
    }
  }

  Future<void> _launchPitchDemo() async {
    if (_isLaunchingDemo) return;
    setState(() => _isLaunchingDemo = true);
    try {
      await DemoSeeder.enterPitchDemoMode();
      if (!mounted) return;
      widget.onEnterDemo?.call();
    } finally {
      if (mounted) setState(() => _isLaunchingDemo = false);
    }
  }

  Future<void> _showOnboardSchoolDialog() async {
    final messenger = ScaffoldMessenger.of(context);
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _OnboardSchoolDialog(
        getToken: ({bool forceRefresh = false}) => _getValidCreatorToken(
          forceRefresh: forceRefresh,
          allowInteractiveReauth: true,
        ),
      ),
    );

    if (created == true && mounted) {
      await _fetchClientSchools(allowInteractiveReauth: true);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Client school onboarded and ready to sign in!'),
          backgroundColor: _teal,
        ),
      );
    }
  }

  Future<void> _showManageSchoolDialog(Map<String, dynamic> school) async {
    final messenger = ScaffoldMessenger.of(context);
    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ManageSchoolDialog(
        school: school,
        getToken: ({bool forceRefresh = false}) => _getValidCreatorToken(
          forceRefresh: forceRefresh,
          allowInteractiveReauth: true,
        ),
      ),
    );

    if (updated == true && mounted) {
      await _fetchClientSchools(allowInteractiveReauth: true);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('School license & settings updated!'),
          backgroundColor: _teal,
        ),
      );
    }
  }

  List<Map<String, dynamic>> get _filteredSchools {
    final q = _searchCtrl.text.trim().toLowerCase();
    return _schools.where((s) {
      final st = (s['subscription_status'] ?? 'active').toString().toLowerCase();
      if (_statusFilter == 'suspended') {
        if (st != 'suspended' && st != 'expired') return false;
      } else if (_statusFilter != 'all' && st != _statusFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final name = (s['name'] ?? '').toString().toLowerCase();
      final center = (s['uneb_center'] ?? '').toString().toLowerCase();
      final addr = (s['address'] ?? '').toString().toLowerCase();
      final email = (s['admin_email'] ?? '').toString().toLowerCase();
      final phone = (s['phone'] ?? '').toString().toLowerCase();
      return name.contains(q) ||
          center.contains(q) ||
          addr.contains(q) ||
          email.contains(q) ||
          phone.contains(q);
    }).toList();
  }

  int get _trialCount {
    final fromSummary = _summary['trial_schools'];
    if (fromSummary != null) return int.tryParse('$fromSummary') ?? 0;
    return _schools
        .where(
          (s) =>
              (s['subscription_status'] ?? '').toString().toLowerCase() ==
              'trial',
        )
        .length;
  }

  int get _graceCount {
    final fromSummary = _summary['grace_schools'];
    if (fromSummary != null) return int.tryParse('$fromSummary') ?? 0;
    return _schools
        .where(
          (s) =>
              (s['subscription_status'] ?? '').toString().toLowerCase() ==
              'grace_period',
        )
        .length;
  }

  int get _activeCount {
    final fromSummary = _summary['active_schools'];
    if (fromSummary != null) return int.tryParse('$fromSummary') ?? 0;
    return _schools
        .where(
          (s) =>
              (s['subscription_status'] ?? 'active').toString().toLowerCase() ==
              'active',
        )
        .length;
  }

  int get _suspendedCount {
    final fromSummary = _summary['suspended_schools'];
    if (fromSummary != null) return int.tryParse('$fromSummary') ?? 0;
    return _schools.where((s) {
      final st = (s['subscription_status'] ?? '').toString().toLowerCase();
      return st == 'suspended' || st == 'expired';
    }).length;
  }

  int get _totalSchoolsCount {
    final fromSummary = _summary['total_schools'];
    if (fromSummary != null) {
      return int.tryParse('$fromSummary') ?? _schools.length;
    }
    return _schools.length;
  }

  int get _totalStudentsCount {
    final fromSummary = _summary['total_students'];
    if (fromSummary != null) return int.tryParse('$fromSummary') ?? 0;
    return _schools.fold<int>(
      0,
      (sum, s) => sum + (int.tryParse('${s['active_students'] ?? 0}') ?? 0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isPhone = screenWidth < 650;
    final filtered = _filteredSchools;

    return Container(
      color: _pageBg,
      child: isPhone
          ? _buildPhoneLayout(filtered)
          : _buildDesktopLayout(filtered, screenWidth),
    );
  }

  // ---------------------------------------------------------------------------
  // Phone-first layout (< 650px): compact navy summary + cards + sticky footer
  // ---------------------------------------------------------------------------
  Widget _buildPhoneLayout(List<Map<String, dynamic>> filtered) {
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            color: _teal,
            onRefresh: () => _fetchClientSchools(allowInteractiveReauth: true),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
              children: [
                _buildPhoneHeroCard(),
                const SizedBox(height: 12),
                _buildPhoneSearchAndFilters(),
                const SizedBox(height: 12),
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CircularProgressIndicator(color: _teal)),
                  )
                else if (_needsReauth)
                  _buildReauthStateCard()
                else if (_errorMsg != null)
                  _buildErrorStateCard()
                else if (filtered.isEmpty)
                  _buildEmptySchoolsCard()
                else ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, left: 2, right: 2),
                    child: Row(
                      children: [
                        Text(
                          '${filtered.length} school${filtered.length == 1 ? '' : 's'}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _muted,
                          ),
                        ),
                        if (_statusFilter != 'all' ||
                            _searchCtrl.text.trim().isNotEmpty) ...[
                          const Spacer(),
                          GestureDetector(
                            onTap: () => setState(() {
                              _statusFilter = 'all';
                              _searchCtrl.clear();
                            }),
                            child: const Text(
                              'Clear filters',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _teal,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  for (final school in filtered) ...[
                    _buildSchoolMobileCard(school),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),
          ),
        ),
        _buildPhoneStickyBottomBar(),
      ],
    );
  }

  Widget _buildPhoneHeroCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_navy, _purpleDeep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: _navy.withValues(alpha: 0.16),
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
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.admin_panel_settings_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Creator Control Plane',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 1),
                    Text(
                      'Zero client data mode • License & fleet control',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh schools',
                onPressed: _isLoading
                    ? null
                    : () => _fetchClientSchools(allowInteractiveReauth: true),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.14),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(38, 38),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _heroMetricTile(
                  'Client Schools',
                  '$_totalSchoolsCount',
                  Icons.apartment_rounded,
                  Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _heroMetricTile(
                  'Active',
                  '$_activeCount',
                  Icons.verified_rounded,
                  const Color(0xFF5EEAD4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _heroMetricTile(
                  'Suspended',
                  '$_suspendedCount',
                  Icons.block_rounded,
                  const Color(0xFFFCA5A5),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _heroMetricTile(
                  'Total Learners',
                  '$_totalStudentsCount',
                  Icons.groups_rounded,
                  const Color(0xFFD8B4FE),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroMetricTile(
    String label,
    String value,
    IconData icon,
    Color accent,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    color: accent,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneSearchAndFilters() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search school, district, UNEB no, or email...',
            hintStyle: const TextStyle(fontSize: 13, color: _muted),
            prefixIcon: const Icon(Icons.search_rounded, size: 20, color: _muted),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {});
                    },
                  )
                : null,
            filled: true,
            fillColor: Colors.white,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: _teal, width: 1.4),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip('all', 'All (${_schools.length})'),
              const SizedBox(width: 6),
              _filterChip('active', 'Active ($_activeCount)'),
              const SizedBox(width: 6),
              _filterChip('trial', 'Trial ($_trialCount)'),
              const SizedBox(width: 6),
              _filterChip('grace_period', 'Grace ($_graceCount)'),
              const SizedBox(width: 6),
              _filterChip('suspended', 'Suspended ($_suspendedCount)'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _filterChip(String value, String label) {
    final selected = _statusFilter == value;
    Color activeBg = _navy;
    if (value == 'active') activeBg = _success;
    if (value == 'trial') activeBg = _info;
    if (value == 'grace_period') activeBg = _warn;
    if (value == 'suspended') activeBg = _danger;

    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : _navy,
        ),
      ),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selectedColor: activeBg,
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? activeBg : _border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      onSelected: (_) => setState(() => _statusFilter = value),
    );
  }

  Widget _buildSchoolMobileCard(Map<String, dynamic> s) {
    final name = (s['name'] ?? '-').toString();
    final address = (s['address'] ?? 'Uganda').toString();
    final uneb = (s['uneb_center'] ?? '-').toString();
    final adminEmail = (s['admin_email'] ?? '-').toString();
    final phone = (s['phone'] ?? '-').toString();
    final students = s['active_students'] ?? 0;
    final maxStudents = s['max_students'] ?? 1000;
    final staff = s['active_staff'] ?? 0;
    final plan = (s['subscription_plan'] ?? 'termly').toString().toUpperCase();
    final exp = (s['license_expires_at'] ?? '-').toString().split('T').first;
    final status = (s['subscription_status'] ?? 'active').toString().toLowerCase();
    final lastActive = _formatLastActive(s['last_active_at']);
    final meta = _statusMeta(status);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showManageSchoolDialog(s),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: meta.bg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.school_rounded,
                        color: meta.fg,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: _navy,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$address • UNEB: $uneb',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: _muted,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _tag(meta.label, meta.bg, meta.fg),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: _surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.alternate_email_rounded,
                            size: 13.5,
                            color: _muted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              adminEmail,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _navy,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.phone_outlined,
                            size: 13.5,
                            color: _muted,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '$phone • Active: $lastActive',
                              style: const TextStyle(
                                fontSize: 12,
                                color: _muted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _tag('$students / $maxStudents Learners', _infoBg, _info),
                    _tag('$staff Staff', _purpleBg, _purple),
                    _tag('$plan • Exp $exp', _tealBg, _success),
                  ],
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: _border),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _teal,
                          side: const BorderSide(color: _border),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: exp == '-' || exp.isEmpty
                            ? null
                            : () {
                                final code =
                                    LicenseManager.generateOfflineActivationCode(
                                  schoolId: s['id'].toString(),
                                  expiryDateYyyyMmDd: exp,
                                );
                                Clipboard.setData(ClipboardData(text: code));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content:
                                        Text('Offline key copied for $name'),
                                    backgroundColor: _navy,
                                  ),
                                );
                              },
                        icon: const Icon(Icons.key_rounded, size: 16),
                        label: const Text(
                          'Copy Key',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => _showManageSchoolDialog(s),
                        icon: const Icon(Icons.tune_rounded, size: 16),
                        label: const Text(
                          'Manage',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneStickyBottomBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: _border)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _teal,
                  side: const BorderSide(color: _teal, width: 1.2),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _isLaunchingDemo ? null : _launchPitchDemo,
                icon: _isLaunchingDemo
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          color: _teal,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.slideshow_rounded, size: 18),
                label: Text(
                  _isLaunchingDemo ? 'Preparing...' : 'Pitch Demo',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                onPressed: _showOnboardSchoolDialog,
                icon: const Icon(Icons.add_business_rounded, size: 18),
                label: const Text(
                  'Onboard School',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Desktop layout (>= 650px): full gradient banner, 4 KPIs, dual-scroll table
  // ---------------------------------------------------------------------------
  Widget _buildDesktopLayout(
    List<Map<String, dynamic>> filtered,
    double screenWidth,
  ) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [_navy, _purpleDeep],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: _navy.withValues(alpha: 0.14),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.admin_panel_settings_rounded,
                    color: Colors.white,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Platform Creator Control Plane (Zero Client Data Mode)',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Client school student, mark, and financial records are strictly isolated. Use the Pitch Demo System for live sales presentations.',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _teal,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  onPressed: _isLaunchingDemo ? null : _launchPitchDemo,
                  icon: _isLaunchingDemo
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.slideshow_rounded, size: 20),
                  label: Text(
                    _isLaunchingDemo
                        ? 'Preparing Demo...'
                        : 'Launch Pitch Demo System',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _desktopKpiCard(
                'Total Client Schools',
                '$_totalSchoolsCount',
                Icons.apartment_rounded,
                _navy,
                screenWidth,
              ),
              _desktopKpiCard(
                'Active Licenses',
                '$_activeCount',
                Icons.verified_rounded,
                _teal,
                screenWidth,
              ),
              _desktopKpiCard(
                'Suspended Schools',
                '$_suspendedCount',
                Icons.block_rounded,
                _danger,
                screenWidth,
              ),
              _desktopKpiCard(
                'Total Learners',
                '$_totalStudentsCount',
                Icons.groups_rounded,
                _purple,
                screenWidth,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _border),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.025),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 240,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: _inputDeco(
                            label: '',
                            hint: 'Search school, district, UNEB...',
                            prefixIcon: Icons.search_rounded,
                            suffix: _searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                          ),
                        ),
                      ),
                      _filterChip('all', 'All (${_schools.length})'),
                      _filterChip('active', 'Active ($_activeCount)'),
                      _filterChip('trial', 'Trial ($_trialCount)'),
                      _filterChip('grace_period', 'Grace ($_graceCount)'),
                      _filterChip('suspended', 'Suspended ($_suspendedCount)'),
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
                        onPressed: () =>
                            _fetchClientSchools(allowInteractiveReauth: true),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('Refresh'),
                      ),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _navy,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: _showOnboardSchoolDialog,
                        icon: const Icon(Icons.add_business_rounded, size: 17),
                        label: const Text(
                          'Onboard School',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20, color: _border),
                  Expanded(
                    child: _isLoading
                        ? const Center(
                            child: CircularProgressIndicator(color: _teal),
                          )
                        : _needsReauth
                            ? _buildReauthStateCard()
                            : _errorMsg != null
                                ? _buildErrorStateCard()
                                : filtered.isEmpty
                                    ? _buildEmptySchoolsCard()
                                    : Scrollbar(
                                        controller: _horizCtrl,
                                        thumbVisibility: true,
                                        trackVisibility: true,
                                        child: SingleChildScrollView(
                                          controller: _horizCtrl,
                                          scrollDirection: Axis.horizontal,
                                          padding: const EdgeInsets.only(
                                            bottom: 14,
                                          ),
                                          child: Scrollbar(
                                            controller: _vertCtrl,
                                            thumbVisibility: true,
                                            trackVisibility: true,
                                            notificationPredicate: (n) =>
                                                n.depth == 1,
                                            child: SingleChildScrollView(
                                              controller: _vertCtrl,
                                              child: DataTable(
                                                headingRowColor:
                                                    WidgetStateProperty.all(
                                                  _surface,
                                                ),
                                                dataRowMinHeight: 58,
                                                dataRowMaxHeight: 70,
                                                columns: const [
                                                  DataColumn(
                                                    label: Text(
                                                      'School Name',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _navy,
                                                      ),
                                                    ),
                                                  ),
                                                  DataColumn(
                                                    label: Text(
                                                      'Admin Login & Phone',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _navy,
                                                      ),
                                                    ),
                                                  ),
                                                  DataColumn(
                                                    label: Text(
                                                      'Enrollment & Staff',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _navy,
                                                      ),
                                                    ),
                                                  ),
                                                  DataColumn(
                                                    label: Text(
                                                      'Last Active',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _navy,
                                                      ),
                                                    ),
                                                  ),
                                                  DataColumn(
                                                    label: Text(
                                                      'Plan & Expiry',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _navy,
                                                      ),
                                                    ),
                                                  ),
                                                  DataColumn(
                                                    label: Text(
                                                      'Status',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _navy,
                                                      ),
                                                    ),
                                                  ),
                                                  DataColumn(
                                                    label: Text(
                                                      'Control',
                                                      style: TextStyle(
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: _navy,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                                rows: filtered.map((s) {
                                                  final st = (s['subscription_status'] ??
                                                          'active')
                                                      .toString()
                                                      .toLowerCase();
                                                  final meta = _statusMeta(st);
                                                  return DataRow(
                                                    cells: [
                                                      DataCell(
                                                        Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .center,
                                                          children: [
                                                            Text(
                                                              (s['name'] ?? '-')
                                                                  .toString(),
                                                              style:
                                                                  const TextStyle(
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w800,
                                                                color: _navy,
                                                              ),
                                                            ),
                                                            Text(
                                                              '${s['address'] ?? 'Uganda'} • UNEB: ${s['uneb_center'] ?? '-'}',
                                                              style:
                                                                  const TextStyle(
                                                                fontSize: 11.5,
                                                                color: _muted,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      DataCell(
                                                        Text(
                                                          '${s['admin_email'] ?? '-'}\n${s['phone'] ?? '-'}',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 12,
                                                            color: _navy,
                                                          ),
                                                        ),
                                                      ),
                                                      DataCell(
                                                        Text(
                                                          '${s['active_students'] ?? 0} / ${s['max_students'] ?? 1000} Students\n${s['active_staff'] ?? 0} Staff',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 12,
                                                            color: _navy,
                                                          ),
                                                        ),
                                                      ),
                                                      DataCell(
                                                        Text(
                                                          _formatLastActive(
                                                            s['last_active_at'],
                                                          ),
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 12,
                                                            color: _muted,
                                                          ),
                                                        ),
                                                      ),
                                                      DataCell(
                                                        Text(
                                                          '${(s['subscription_plan'] ?? 'termly').toString().toUpperCase()}\nExp: ${(s['license_expires_at'] ?? '-').toString().split('T').first}',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 12,
                                                            color: _navy,
                                                          ),
                                                        ),
                                                      ),
                                                      DataCell(
                                                        _tag(
                                                          meta.label,
                                                          meta.bg,
                                                          meta.fg,
                                                        ),
                                                      ),
                                                      DataCell(
                                                        ElevatedButton.icon(
                                                          style: ElevatedButton
                                                              .styleFrom(
                                                            backgroundColor:
                                                                _navy,
                                                            foregroundColor:
                                                                Colors.white,
                                                            elevation: 0,
                                                            padding:
                                                                const EdgeInsets
                                                                    .symmetric(
                                                              horizontal: 12,
                                                              vertical: 8,
                                                            ),
                                                            shape:
                                                                RoundedRectangleBorder(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                9,
                                                              ),
                                                            ),
                                                          ),
                                                          onPressed: () =>
                                                              _showManageSchoolDialog(
                                                            s,
                                                          ),
                                                          icon: const Icon(
                                                            Icons.tune_rounded,
                                                            size: 15,
                                                          ),
                                                          label: const Text(
                                                            'Manage / Key',
                                                            style: TextStyle(
                                                              fontSize: 12,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _desktopKpiCard(
    String title,
    String value,
    IconData icon,
    Color color,
    double screenWidth,
  ) {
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
              color: Colors.black.withValues(alpha: 0.025),
              blurRadius: 10,
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: color, size: 21),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: _muted,
                      fontWeight: FontWeight.w500,
                    ),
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

  // ---------------------------------------------------------------------------
  // State cards (re-auth, error, empty) — scrollable to prevent overflow
  // ---------------------------------------------------------------------------
  Widget _buildReauthStateCard() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: _infoBg,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.lock_clock_rounded,
                  size: 26,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Creator Session Required',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _navy,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _errorMsg ??
                    'Creator online session required to manage client schools.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12.5, color: _muted),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _teal,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () =>
                    _fetchClientSchools(allowInteractiveReauth: true),
                icon: const Icon(Icons.login_rounded, size: 17),
                label: const Text(
                  'Authenticate Online',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorStateCard() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: _dangerBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _danger.withValues(alpha: 0.25)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 28,
                color: _danger,
              ),
              const SizedBox(height: 8),
              Text(
                _errorMsg ?? 'Could not load client schools.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _danger,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _danger,
                  side: const BorderSide(color: _danger),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () =>
                    _fetchClientSchools(allowInteractiveReauth: true),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptySchoolsCard() {
    final hasFilter =
        _statusFilter != 'all' || _searchCtrl.text.trim().isNotEmpty;
    return _emptyState(
      icon: hasFilter ? Icons.search_off_rounded : Icons.apartment_rounded,
      title: hasFilter
          ? 'No schools match your filter'
          : 'No client schools onboarded yet',
      subtitle: hasFilter
          ? 'Try clearing the search query or switching status filter.'
          : 'Tap "Onboard School" to create your first client school and admin login.',
      actionLabel: hasFilter ? 'Clear Filters' : 'Onboard School',
      onAction: hasFilter
          ? () => setState(() {
                _statusFilter = 'all';
                _searchCtrl.clear();
              })
          : _showOnboardSchoolDialog,
    );
  }
}

// =============================================================================
// Creator Re-Authentication Dialog
// =============================================================================
class _CreatorReauthDialog extends StatefulWidget {
  final String initialEmail;
  const _CreatorReauthDialog({required this.initialEmail});

  @override
  State<_CreatorReauthDialog> createState() => _CreatorReauthDialogState();
}

class _CreatorReauthDialogState extends State<_CreatorReauthDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailCtrl;
  final _passCtrl = TextEditingController();
  bool _isSubmitting = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;
    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    try {
      final baseUrl = await ApiSyncService.getBaseUrl();
      final email = _emailCtrl.text.trim().toLowerCase();
      final res = await DohHttpClient.post(
        Uri.parse('$baseUrl/login'),
        headers: const {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'email': email,
          'password': _passCtrl.text,
        }),
        timeout: const Duration(seconds: 30),
      );

      final data = _decodeJsonResponse(res.body, res.statusCode);
      if (res.statusCode != 200 || data['token'] == null) {
        throw Exception(
          data['message'] ?? 'Authentication failed (${res.statusCode})',
        );
      }

      final role =
          (data['user']?['role'] ?? '').toString().trim().toLowerCase();
      if (role != 'super_admin') {
        throw Exception('This account does not have Super Admin privileges.');
      }

      final token = data['token'].toString().trim();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('user_plain_cache');
      await prefs.setString('auth_token', token);
      await prefs.setString('user_email', email);

      if (!mounted) return;
      Navigator.pop(context, token);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = DohHttpClient.friendlyErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _dialogShell(
      context: context,
      maxWidth: 420,
      icon: Icons.admin_panel_settings_rounded,
      title: 'Creator Re-Authentication',
      subtitle: 'Connect securely to the SkulEdu control server',
      accentColor: _navy,
      body: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_error != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _dangerBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: _danger.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        color: _danger,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: _danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _emailCtrl,
                autofillHints: const [AutofillHints.email],
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                decoration: _inputDeco(
                  label: 'Creator Email *',
                  hint: 'creator@skuledu.com',
                  prefixIcon: Icons.alternate_email_rounded,
                ),
                validator: (v) => (v == null || !v.contains('@'))
                    ? 'Valid email required'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passCtrl,
                obscureText: _obscure,
                autofillHints: const [AutofillHints.password],
                onFieldSubmitted: (_) => _isSubmitting ? null : _submit(),
                decoration: _inputDeco(
                  label: 'Password *',
                  prefixIcon: Icons.lock_outline_rounded,
                  suffix: IconButton(
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                      color: _muted,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Password required' : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.pop(context, null),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: _isSubmitting ? null : _submit,
          icon: _isSubmitting
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Icon(Icons.login_rounded, size: 17),
          label: Text(
            _isSubmitting ? 'Signing In...' : 'Authenticate',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Onboard New Client School Dialog
// =============================================================================
class _OnboardSchoolDialog extends StatefulWidget {
  final Future<String> Function({bool forceRefresh}) getToken;
  const _OnboardSchoolDialog({required this.getToken});

  @override
  State<_OnboardSchoolDialog> createState() => _OnboardSchoolDialogState();
}

class _OnboardSchoolDialogState extends State<_OnboardSchoolDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _unebCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _maxStudentsCtrl = TextEditingController(text: '1000');
  final _adminNameCtrl = TextEditingController();
  final _adminEmailCtrl = TextEditingController();
  final _adminPassCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  String _schoolType = 'secondary';
  String _plan = 'termly';
  DateTime _expiryDate = DateTime.now().add(const Duration(days: 120));
  bool _isSaving = false;
  bool _obscurePass = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    _phoneCtrl.dispose();
    _unebCtrl.dispose();
    _contactCtrl.dispose();
    _maxStudentsCtrl.dispose();
    _adminNameCtrl.dispose();
    _adminEmailCtrl.dispose();
    _adminPassCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);

    try {
      final baseUrl = await ApiSyncService.getBaseUrl();
      var token = await widget.getToken();
      final maxStudents = int.tryParse(_maxStudentsCtrl.text.trim()) ?? 1000;
      final payload = jsonEncode({
        'name': _nameCtrl.text.trim(),
        'school_type': _schoolType,
        'address': _addressCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'uneb_center': _unebCtrl.text.trim(),
        'contact_person': _contactCtrl.text.trim(),
        'subscription_plan': _plan,
        'max_students': maxStudents,
        'license_expires_at': _expiryDate.toIso8601String().split('T').first,
        'billing_notes': _notesCtrl.text.trim(),
        'admin_name': _adminNameCtrl.text.trim(),
        'admin_email': _adminEmailCtrl.text.trim().toLowerCase(),
        'admin_password': _adminPassCtrl.text.trim(),
      });

      var res = await DohHttpClient.post(
        Uri.parse('$baseUrl/super-admin/schools'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: payload,
        timeout: const Duration(seconds: 30),
      );

      if (res.statusCode == 401) {
        token = await widget.getToken(forceRefresh: true);
        res = await DohHttpClient.post(
          Uri.parse('$baseUrl/super-admin/schools'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: payload,
          timeout: const Duration(seconds: 30),
        );
      }

      final data = _decodeJsonResponse(res.body, res.statusCode);
      if (res.statusCode != 201 && res.statusCode != 200) {
        throw Exception(data['message'] ?? 'Error onboarding school');
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(DohHttpClient.friendlyErrorMessage(e)),
          backgroundColor: _danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final formattedExp = _expiryDate.toIso8601String().split('T').first;
    return _dialogShell(
      context: context,
      maxWidth: 540,
      icon: Icons.add_business_rounded,
      title: 'Onboard New Client School',
      subtitle: 'Create school tenant, license term & main admin login',
      accentColor: _teal,
      body: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sectionLabel('School Identity', Icons.school_outlined),
            const SizedBox(height: 8),
            TextFormField(
              controller: _nameCtrl,
              decoration: _inputDeco(
                label: 'School Official Name *',
                hint: 'e.g. St. Marys College',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 10),
            _responsivePair(
              first: DropdownButtonFormField<String>(
                key: ValueKey(_schoolType),
                initialValue: _schoolType,
                isExpanded: true,
                decoration: _inputDeco(label: 'School Type'),
                items: const [
                  DropdownMenuItem(value: 'secondary', child: Text('Secondary')),
                  DropdownMenuItem(value: 'primary', child: Text('Primary')),
                  DropdownMenuItem(value: 'combined', child: Text('Combined')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _schoolType = v);
                },
              ),
              second: TextFormField(
                controller: _maxStudentsCtrl,
                keyboardType: TextInputType.number,
                decoration: _inputDeco(
                  label: 'Learner Capacity',
                  hint: 'e.g. 1000',
                ),
                validator: (v) {
                  final n = int.tryParse((v ?? '').trim());
                  if (n == null || n < 50) return 'Min 50 learners';
                  return null;
                },
              ),
            ),
            const SizedBox(height: 10),
            _responsivePair(
              first: TextFormField(
                controller: _addressCtrl,
                decoration: _inputDeco(
                  label: 'District / Location',
                  hint: 'e.g. Mbarara, Uganda',
                ),
              ),
              second: TextFormField(
                controller: _unebCtrl,
                decoration: _inputDeco(
                  label: 'UNEB Center No.',
                  hint: 'e.g. U0012',
                ),
              ),
            ),
            const SizedBox(height: 10),
            _responsivePair(
              first: TextFormField(
                controller: _contactCtrl,
                decoration: _inputDeco(
                  label: 'Director / Headteacher Name',
                ),
              ),
              second: TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: _inputDeco(
                  label: 'School Phone',
                  hint: '+256 7...',
                ),
              ),
            ),
            const SizedBox(height: 16),
            _sectionLabel(
              'Subscription & License Terms',
              Icons.verified_user_outlined,
            ),
            const SizedBox(height: 8),
            _responsivePair(
              first: DropdownButtonFormField<String>(
                key: ValueKey(_plan),
                initialValue: _plan,
                isExpanded: true,
                decoration: _inputDeco(label: 'Billing Plan'),
                items: const [
                  DropdownMenuItem(
                    value: 'termly',
                    child: Text('Termly License (120 Days)'),
                  ),
                  DropdownMenuItem(
                    value: 'annual',
                    child: Text('Annual License (365 Days)'),
                  ),
                  DropdownMenuItem(
                    value: 'lifetime',
                    child: Text('Lifetime Purchase'),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _plan = v;
                    if (_plan == 'termly') {
                      _expiryDate =
                          DateTime.now().add(const Duration(days: 120));
                    } else if (_plan == 'annual') {
                      _expiryDate =
                          DateTime.now().add(const Duration(days: 365));
                    } else {
                      _expiryDate = DateTime(2099, 12, 31);
                    }
                  });
                },
              ),
              second: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _navy,
                  side: const BorderSide(color: _border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.event_available_rounded, size: 18),
                label: Text(
                  'Expires: $formattedExp',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _expiryDate,
                    firstDate: DateTime.now(),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null && mounted) {
                    setState(() => _expiryDate = picked);
                  }
                },
              ),
            ),
            const SizedBox(height: 16),
            _sectionLabel(
              'School Main Admin Login Credentials',
              Icons.manage_accounts_outlined,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _adminNameCtrl,
              decoration: _inputDeco(label: 'Admin Full Name *'),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 10),
            _responsivePair(
              first: TextFormField(
                controller: _adminEmailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: _inputDeco(label: 'Admin Email *'),
                validator: (v) => (v == null || !v.contains('@'))
                    ? 'Valid email required'
                    : null,
              ),
              second: TextFormField(
                controller: _adminPassCtrl,
                obscureText: _obscurePass,
                decoration: _inputDeco(
                  label: 'Initial Password *',
                  hint: 'Min 8 chars, letter + number',
                  suffix: IconButton(
                    icon: Icon(
                      _obscurePass
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                      color: _muted,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePass = !_obscurePass),
                  ),
                ),
                validator: (v) {
                  final val = v?.trim() ?? '';
                  if (val.length < 8) return 'Min 8 characters';
                  if (!RegExp(r'[A-Za-z]').hasMatch(val) ||
                      !RegExp(r'[0-9]').hasMatch(val)) {
                    return 'Include letter & number';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 2,
              decoration: _inputDeco(
                label: 'Billing / Payment Reference Notes (Optional)',
                hint: 'e.g. Paid via Mobile Money Ref #...',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: _teal,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          icon: _isSaving
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Icon(Icons.add_business_rounded, size: 17),
          label: Text(
            _isSaving ? 'Creating...' : 'Create Client School',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          onPressed: _isSaving ? null : _save,
        ),
      ],
    );
  }
}

// =============================================================================
// Manage School License & Offline Activation Key Dialog
// =============================================================================
class _ManageSchoolDialog extends StatefulWidget {
  final Map<String, dynamic> school;
  final Future<String> Function({bool forceRefresh}) getToken;
  const _ManageSchoolDialog({
    required this.school,
    required this.getToken,
  });

  @override
  State<_ManageSchoolDialog> createState() => _ManageSchoolDialogState();
}

class _ManageSchoolDialogState extends State<_ManageSchoolDialog> {
  late String _status;
  late String _plan;
  late DateTime _expiryDate;
  late final TextEditingController _maxStudentsCtrl;
  late final TextEditingController _notesCtrl;
  final _resetPassCtrl = TextEditingController();
  bool _isSaving = false;
  bool _obscurePass = true;

  @override
  void initState() {
    super.initState();
    final rawStatus =
        (widget.school['subscription_status'] ?? 'active').toString().toLowerCase();
    _status = ['active', 'trial', 'grace_period', 'expired', 'suspended']
            .contains(rawStatus)
        ? rawStatus
        : 'active';

    final rawPlan =
        (widget.school['subscription_plan'] ?? 'termly').toString().toLowerCase();
    _plan = ['termly', 'annual', 'lifetime'].contains(rawPlan)
        ? rawPlan
        : 'termly';

    final rawExp =
        (widget.school['license_expires_at'] ?? '').toString().split('T').first;
    _expiryDate =
        DateTime.tryParse(rawExp) ?? DateTime.now().add(const Duration(days: 120));
    _maxStudentsCtrl = TextEditingController(
      text: (widget.school['max_students'] ?? 1000).toString(),
    );
    _notesCtrl = TextEditingController(
      text: (widget.school['billing_notes'] ?? '').toString(),
    );
  }

  @override
  void dispose() {
    _maxStudentsCtrl.dispose();
    _notesCtrl.dispose();
    _resetPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveChanges() async {
    if (_isSaving) return;
    final messenger = ScaffoldMessenger.of(context);
    final newPass = _resetPassCtrl.text.trim();
    if (newPass.isNotEmpty &&
        (newPass.length < 8 ||
            !RegExp(r'[A-Za-z]').hasMatch(newPass) ||
            !RegExp(r'[0-9]').hasMatch(newPass))) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'New admin password must be at least 8 characters with a letter and a number.',
          ),
          backgroundColor: _warn,
        ),
      );
      return;
    }

    final maxStudents = int.tryParse(_maxStudentsCtrl.text.trim());
    if (maxStudents == null || maxStudents < 50) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Learner capacity must be at least 50.'),
          backgroundColor: _warn,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final baseUrl = await ApiSyncService.getBaseUrl();
      var token = await widget.getToken();
      final formattedExp = _expiryDate.toIso8601String().split('T').first;
      final payload = jsonEncode({
        'subscription_status': _status,
        'subscription_plan': _plan,
        'license_expires_at': formattedExp,
        'max_students': maxStudents,
        'billing_notes': _notesCtrl.text.trim(),
        if (newPass.isNotEmpty) 'new_admin_password': newPass,
      });

      var res = await DohHttpClient.put(
        Uri.parse('$baseUrl/super-admin/schools/${widget.school['id']}'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: payload,
        timeout: const Duration(seconds: 30),
      );

      if (res.statusCode == 401) {
        token = await widget.getToken(forceRefresh: true);
        res = await DohHttpClient.put(
          Uri.parse('$baseUrl/super-admin/schools/${widget.school['id']}'),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: payload,
          timeout: const Duration(seconds: 30),
        );
      }

      if (res.statusCode != 200) {
        final data = _decodeJsonResponse(res.body, res.statusCode);
        throw Exception(data['message'] ?? 'Update failed (${res.statusCode})');
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _isSaving = false);
      messenger.showSnackBar(
        SnackBar(
          content: Text(DohHttpClient.friendlyErrorMessage(e)),
          backgroundColor: _danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final formattedExp = _expiryDate.toIso8601String().split('T').first;
    final offlineCode = LicenseManager.generateOfflineActivationCode(
      schoolId: widget.school['id'].toString(),
      expiryDateYyyyMmDd: formattedExp,
    );
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final meta = _statusMeta(_status);

    return _dialogShell(
      context: context,
      maxWidth: 520,
      icon: Icons.tune_rounded,
      title: 'Control School',
      subtitle: (widget.school['name'] ?? '-').toString(),
      accentColor: meta.fg == _success ? _navy : meta.fg,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _responsivePair(
            first: DropdownButtonFormField<String>(
              key: ValueKey(_status),
              initialValue: _status,
              isExpanded: true,
              decoration: _inputDeco(label: 'Access Status'),
              items: const [
                DropdownMenuItem(
                  value: 'active',
                  child: Text('ACTIVE (Full Access)'),
                ),
                DropdownMenuItem(
                  value: 'trial',
                  child: Text('TRIAL (Evaluation)'),
                ),
                DropdownMenuItem(
                  value: 'grace_period',
                  child: Text('GRACE PERIOD (Warning)'),
                ),
                DropdownMenuItem(
                  value: 'suspended',
                  child: Text('SUSPENDED (Locked Out)'),
                ),
                DropdownMenuItem(
                  value: 'expired',
                  child: Text('EXPIRED (Locked Out)'),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _status = v);
              },
            ),
            second: DropdownButtonFormField<String>(
              key: ValueKey(_plan),
              initialValue: _plan,
              isExpanded: true,
              decoration: _inputDeco(label: 'Plan'),
              items: const [
                DropdownMenuItem(value: 'termly', child: Text('Termly')),
                DropdownMenuItem(value: 'annual', child: Text('Annual')),
                DropdownMenuItem(value: 'lifetime', child: Text('Lifetime')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _plan = v);
              },
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _navy,
                  side: const BorderSide(color: _border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.calendar_month_rounded, size: 17),
                label: Text(
                  'Expiry: $formattedExp',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _expiryDate,
                    firstDate: DateTime(2024),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null && mounted) {
                    setState(() => _expiryDate = picked);
                  }
                },
              ),
              ActionChip(
                label: const Text(
                  '+1 Term (120d)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _success,
                  ),
                ),
                backgroundColor: _successBg,
                side: BorderSide(color: _success.withValues(alpha: 0.25)),
                onPressed: () => setState(() {
                  final base =
                      _expiryDate.isBefore(today) ? today : _expiryDate;
                  _expiryDate = base.add(const Duration(days: 120));
                  _status = 'active';
                }),
              ),
              ActionChip(
                label: const Text(
                  '+1 Year (365d)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _info,
                  ),
                ),
                backgroundColor: _infoBg,
                side: BorderSide(color: _info.withValues(alpha: 0.25)),
                onPressed: () => setState(() {
                  final base =
                      _expiryDate.isBefore(today) ? today : _expiryDate;
                  _expiryDate = base.add(const Duration(days: 365));
                  _status = 'active';
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _maxStudentsCtrl,
            keyboardType: TextInputType.number,
            decoration: _inputDeco(
              label: 'Learner Capacity (max students)',
              hint: 'Min 50',
              prefixIcon: Icons.groups_outlined,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _tealBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _teal.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Offline Renewal Key (SMS / WhatsApp)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _success,
                        ),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        offlineCode,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: _navyDeep,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Copy Offline Activation Code',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: _teal,
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 19),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: offlineCode));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Offline activation key copied!'),
                        backgroundColor: _navy,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _resetPassCtrl,
            obscureText: _obscurePass,
            decoration: _inputDeco(
              label: 'Reset School Admin Password (Optional)',
              hint: 'Revokes old logins (min 8 chars)',
              prefixIcon: Icons.lock_reset_rounded,
              suffix: IconButton(
                icon: Icon(
                  _obscurePass
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                  color: _muted,
                ),
                onPressed: () =>
                    setState(() => _obscurePass = !_obscurePass),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _notesCtrl,
            maxLines: 2,
            decoration: _inputDeco(
              label: 'Billing / Payment Notes',
              prefixIcon: Icons.receipt_long_outlined,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: _navy,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: _isSaving ? null : _saveChanges,
          icon: _isSaving
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Icon(Icons.save_rounded, size: 17),
          label: Text(
            _isSaving ? 'Saving...' : 'Save Changes',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Self-contained Phase C UI helpers
// =============================================================================
class _StatusMeta {
  final String label;
  final Color bg;
  final Color fg;
  const _StatusMeta(this.label, this.bg, this.fg);
}

_StatusMeta _statusMeta(String rawStatus) {
  switch (rawStatus.toLowerCase()) {
    case 'suspended':
      return const _StatusMeta('SUSPENDED', _dangerBg, _danger);
    case 'grace_period':
      return const _StatusMeta('GRACE PERIOD', _warnBg, _warn);
    case 'trial':
      return const _StatusMeta('TRIAL', _infoBg, _info);
    case 'expired':
      return const _StatusMeta('EXPIRED', _dangerBg, _danger);
    default:
      return const _StatusMeta('ACTIVE', _successBg, _success);
  }
}

Widget _tag(String text, Color bg, Color fg) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        color: fg,
        letterSpacing: 0.2,
      ),
    ),
  );
}

Widget _sectionLabel(String text, IconData icon) {
  return Row(
    children: [
      Icon(icon, size: 15, color: _teal),
      const SizedBox(width: 6),
      Text(
        text,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w800,
          color: _navy,
        ),
      ),
    ],
  );
}

InputDecoration _inputDeco({
  required String label,
  String? hint,
  IconData? prefixIcon,
  Widget? suffix,
}) {
  return InputDecoration(
    labelText: label.isEmpty ? null : label,
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 12.5, color: _muted),
    prefixIcon: prefixIcon != null
        ? Icon(prefixIcon, size: 18, color: _muted)
        : null,
    suffixIcon: suffix,
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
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
      borderSide: const BorderSide(color: _teal, width: 1.4),
    ),
  );
}

Widget _responsivePair({required Widget first, required Widget second}) {
  return LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 430) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            first,
            const SizedBox(height: 10),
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
    },
  );
}

Widget _dialogShell({
  required BuildContext context,
  required double maxWidth,
  required IconData icon,
  required String title,
  required String subtitle,
  required Color accentColor,
  required Widget body,
  required List<Widget> actions,
}) {
  final mq = MediaQuery.sizeOf(context);
  final inset = mq.width < 520 ? 12.0 : 24.0;
  return Dialog(
    insetPadding: EdgeInsets.symmetric(horizontal: inset, vertical: 18),
    backgroundColor: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: maxWidth,
        maxHeight: mq.height * 0.9,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 15, 16, 15),
            decoration: BoxDecoration(color: accentColor),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11.5,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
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

Widget _emptyState({
  required IconData icon,
  required String title,
  required String subtitle,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  return Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 380),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: _surface,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 26, color: _muted),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: _navy,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: _muted),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 12),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _navy,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: onAction,
                child: Text(actionLabel),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}