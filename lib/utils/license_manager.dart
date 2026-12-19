import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LicenseState {
  final String status; // active, expiring_soon, expired, suspended
  final String plan;
  final DateTime? expiresAt;
  final int daysRemaining;

  const LicenseState({
    required this.status,
    required this.plan,
    required this.expiresAt,
    required this.daysRemaining,
  });

  bool get isLocked => status == 'expired' || status == 'suspended';
  bool get isExpiringSoon => status == 'expiring_soon';
}

class LicenseManager {
  // Keep this secret private inside your compiled desktop binary
  static const String _signingSecret =
      'SKULEDU_UG_2026_OFFLINE_LICENSE_HMAC_SECRET_KEY';

  static String _computeSignature({
    required String schoolId,
    required String status,
    required String expiresAtIso,
  }) {
    final payload = '$schoolId|$status|$expiresAtIso';
    final hmac = Hmac(sha256, utf8.encode(_signingSecret));
    return hmac.convert(utf8.encode(payload)).toString();
  }

  static String _computeAuxSignature(String label, String value) {
    final hmac = Hmac(sha256, utf8.encode(_signingSecret));
    return hmac.convert(utf8.encode('$label|$value')).toString();
  }

  /// Generates an offline activation code you can send to a school via WhatsApp/SMS
  /// Format: SKL-YYYYMMDD-XXXXXXXX (e.g., SKL-20270430-A1B2C3D4)
  static String generateOfflineActivationCode({
    required String schoolId,
    required String expiryDateYyyyMmDd,
  }) {
    final cleanDate = expiryDateYyyyMmDd.replaceAll('-', '').trim();
    final hmac = Hmac(sha256, utf8.encode(_signingSecret));
    final digest = hmac
        .convert(utf8.encode('${schoolId.trim()}|$cleanDate'))
        .toString()
        .toUpperCase();
    return 'SKL-$cleanDate-${digest.substring(0, 8)}';
  }

  /// Validates and applies an offline activation code entered by a school admin
  static Future<bool> activateWithOfflineCode({
    required String schoolId,
    required String rawCode,
  }) async {
    final cleanSchoolId = schoolId.trim();
    if (cleanSchoolId.isEmpty) return false;

    final code = rawCode.trim().toUpperCase();
    final parts = code.split('-');
    if (parts.length != 3 ||
        parts[0] != 'SKL' ||
        parts[1].length != 8 ||
        int.tryParse(parts[1]) == null) {
      return false;
    }

    final cleanDate = parts[1];
    final expectedCode = generateOfflineActivationCode(
      schoolId: cleanSchoolId,
      expiryDateYyyyMmDd: cleanDate,
    );
    if (code != expectedCode) {
      return false;
    }

    final year = int.tryParse(cleanDate.substring(0, 4));
    final month = int.tryParse(cleanDate.substring(4, 6));
    final day = int.tryParse(cleanDate.substring(6, 8));
    if (year == null || month == null || day == null) return false;

    final formattedDate =
        '${cleanDate.substring(0, 4)}-${cleanDate.substring(4, 6)}-${cleanDate.substring(6, 8)}';
    final parsed = DateTime.tryParse(formattedDate);
    if (parsed == null ||
        parsed.year != year ||
        parsed.month != month ||
        parsed.day != day) {
      return false;
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final expDay = DateTime(parsed.year, parsed.month, parsed.day);
    if (expDay.isBefore(today)) {
      return false;
    }

    await saveLicenseFromServer(
      schoolId: cleanSchoolId,
      status: 'active',
      plan: 'offline_activated',
      expiresAt: formattedDate,
    );
    return true;
  }

  static Future<void> saveLicenseFromServer({
    required String schoolId,
    required String status,
    required String plan,
    required String expiresAt,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanSchoolId = schoolId.trim();
    final cleanStatus = status.trim().toLowerCase();
    final cleanDate = expiresAt.trim().split('T').first;
    final sig = _computeSignature(
      schoolId: cleanSchoolId,
      status: cleanStatus,
      expiresAtIso: cleanDate,
    );

    final nowIso = DateTime.now().toIso8601String();
    final lastSeenSig = _computeAuxSignature('seen|$cleanSchoolId', nowIso);

    await prefs.setString('lic_school_id', cleanSchoolId);
    await prefs.setString('lic_status', cleanStatus);
    await prefs.setString('lic_plan', plan.trim());
    await prefs.setString('lic_expires_at', cleanDate);
    await prefs.setString('lic_signature', sig);
    await prefs.setString('lic_last_seen_at', nowIso);
    await prefs.setString('lic_last_seen_sig', lastSeenSig);
  }

  static Future<void> clearLicenseState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('lic_school_id');
    await prefs.remove('lic_status');
    await prefs.remove('lic_plan');
    await prefs.remove('lic_expires_at');
    await prefs.remove('lic_signature');
    await prefs.remove('lic_last_seen_at');
    await prefs.remove('lic_last_seen_sig');
    await prefs.remove('lic_trial_started_at');
    await prefs.remove('lic_trial_sig');
  }

  static Future<LicenseState> evaluateCurrentLicense() async {
    final prefs = await SharedPreferences.getInstance();
    final role = (prefs.getString('user_role') ?? '').toLowerCase();

    // Platform Creator (super_admin) is never locked out
    if (role == 'super_admin') {
      return const LicenseState(
        status: 'active',
        plan: 'creator',
        expiresAt: null,
        daysRemaining: 9999,
      );
    }

    final schoolId = (prefs.getString('school_id') ?? '').trim();
    final licSchoolId = (prefs.getString('lic_school_id') ?? '').trim();
    final storedStatus = (prefs.getString('lic_status') ?? 'active').trim();
    final storedPlan = (prefs.getString('lic_plan') ?? 'termly').trim();
    final storedExpiry = (prefs.getString('lic_expires_at') ?? '').trim();
    final storedSig = (prefs.getString('lic_signature') ?? '').trim();

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // Monotonic clock-rollback check (allows 24h drift for timezone/DST changes)
    final effectiveSchoolKey = licSchoolId.isNotEmpty ? licSchoolId : schoolId;
    final lastSeenRaw = (prefs.getString('lic_last_seen_at') ?? '').trim();
    final lastSeenSig = (prefs.getString('lic_last_seen_sig') ?? '').trim();

    if (lastSeenRaw.isNotEmpty) {
      final expectedSeenSig =
          _computeAuxSignature('seen|$effectiveSchoolKey', lastSeenRaw);
      final parsedSeen = DateTime.tryParse(lastSeenRaw);
      if (lastSeenSig != expectedSeenSig || parsedSeen == null) {
        return const LicenseState(
          status: 'suspended',
          plan: 'tampered',
          expiresAt: null,
          daysRemaining: 0,
        );
      }
      if (now.isBefore(parsedSeen.subtract(const Duration(hours: 24)))) {
        return LicenseState(
          status: 'expired',
          plan: 'clock_rollback',
          expiresAt: DateTime.tryParse(storedExpiry),
          daysRemaining: 0,
        );
      }
      if (now.isAfter(parsedSeen)) {
        final nowIso = now.toIso8601String();
        await prefs.setString('lic_last_seen_at', nowIso);
        await prefs.setString(
          'lic_last_seen_sig',
          _computeAuxSignature('seen|$effectiveSchoolKey', nowIso),
        );
      }
    } else if (effectiveSchoolKey.isNotEmpty) {
      final nowIso = now.toIso8601String();
      await prefs.setString('lic_last_seen_at', nowIso);
      await prefs.setString(
        'lic_last_seen_sig',
        _computeAuxSignature('seen|$effectiveSchoolKey', nowIso),
      );
    }

    // First-time local setup before initial sync: enforce signed 14-day trial window
    if (storedExpiry.isEmpty) {
      final trialStartRaw =
          (prefs.getString('lic_trial_started_at') ?? '').trim();
      final trialSig = (prefs.getString('lic_trial_sig') ?? '').trim();

      DateTime trialStart;
      if (trialStartRaw.isEmpty) {
        trialStart = today;
        final startIso = trialStart.toIso8601String().split('T').first;
        await prefs.setString('lic_trial_started_at', startIso);
        await prefs.setString(
          'lic_trial_sig',
          _computeAuxSignature('trial|$effectiveSchoolKey', startIso),
        );
      } else {
        final expectedTrialSig =
            _computeAuxSignature('trial|$effectiveSchoolKey', trialStartRaw);
        final parsedTrial = DateTime.tryParse(trialStartRaw);
        if (trialSig != expectedTrialSig || parsedTrial == null) {
          return const LicenseState(
            status: 'suspended',
            plan: 'tampered',
            expiresAt: null,
            daysRemaining: 0,
          );
        }
        trialStart =
            DateTime(parsedTrial.year, parsedTrial.month, parsedTrial.day);
      }

      final trialEnd = trialStart.add(const Duration(days: 14));
      final daysLeft = trialEnd.difference(today).inDays;
      if (daysLeft < 0) {
        return LicenseState(
          status: 'expired',
          plan: 'trial',
          expiresAt: trialEnd,
          daysRemaining: daysLeft,
        );
      }
      return LicenseState(
        status: daysLeft <= 3 ? 'expiring_soon' : 'active',
        plan: 'trial',
        expiresAt: trialEnd,
        daysRemaining: daysLeft,
      );
    }

    // Reject cross-school license transplant
    if (schoolId.isNotEmpty &&
        licSchoolId.isNotEmpty &&
        schoolId != licSchoolId) {
      return const LicenseState(
        status: 'suspended',
        plan: 'tampered',
        expiresAt: null,
        daysRemaining: 0,
      );
    }

    // Verify HMAC signature to prevent manual local tampering
    final expectedSig = _computeSignature(
      schoolId: effectiveSchoolKey,
      status: storedStatus,
      expiresAtIso: storedExpiry,
    );
    if (storedSig != expectedSig) {
      return const LicenseState(
        status: 'suspended',
        plan: 'tampered',
        expiresAt: null,
        daysRemaining: 0,
      );
    }

    if (storedStatus == 'suspended') {
      return LicenseState(
        status: 'suspended',
        plan: storedPlan,
        expiresAt: DateTime.tryParse(storedExpiry),
        daysRemaining: 0,
      );
    }

    if (storedStatus == 'expired') {
      return LicenseState(
        status: 'expired',
        plan: storedPlan,
        expiresAt: DateTime.tryParse(storedExpiry),
        daysRemaining: -1,
      );
    }

    final expiryDate = DateTime.tryParse(storedExpiry);
    if (expiryDate == null) {
      return const LicenseState(
        status: 'suspended',
        plan: 'tampered',
        expiresAt: null,
        daysRemaining: 0,
      );
    }

    final expDay = DateTime(expiryDate.year, expiryDate.month, expiryDate.day);
    final daysLeft = expDay.difference(today).inDays;

    if (daysLeft < 0) {
      return LicenseState(
        status: 'expired',
        plan: storedPlan,
        expiresAt: expDay,
        daysRemaining: daysLeft,
      );
    }

    if (storedStatus == 'grace_period' || daysLeft <= 14) {
      return LicenseState(
        status: 'expiring_soon',
        plan: storedPlan,
        expiresAt: expDay,
        daysRemaining: daysLeft,
      );
    }

    return LicenseState(
      status: 'active',
      plan: storedPlan,
      expiresAt: expDay,
      daysRemaining: daysLeft,
    );
  }
}