import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class GradeBand {
  final double min;
  final double max;
  final String grade;
  final int points;
  final String remark;

  const GradeBand({
    required this.min,
    required this.max,
    required this.grade,
    required this.points,
    required this.remark,
  });

  factory GradeBand.fromJson(Map<String, dynamic> json) => GradeBand(
        min: (json['min'] as num? ?? 0).toDouble(),
        max: (json['max'] as num? ?? 100).toDouble(),
        grade: (json['grade'] ?? 'E').toString(),
        points: (json['points'] as num? ?? 0).toInt(),
        remark: (json['remark'] ?? '').toString(),
      );
}

class SchoolConfigService {
  static const String _configJsonKey = 'cached_school_config_json';
  static const String _configVersionKey = 'cached_school_config_version';

  static Map<String, dynamic> _memoryCache = {};
  static int _cachedVersion = 0;

  static const Map<String, dynamic> _fallbackConfig = {
    'feature_flags': {
      'enable_payroll': true,
      'enable_procurement': true,
      'enable_attendance': true,
      'enable_id_cards': true,
    },
    'term_dates': {
      'academic_year': '2026',
      'current_term': 'Term 1',
      'opens_on': '',
      'closes_on': '',
      'next_term_opens_on': '',
    },
    'grading_scales': {
      'o_level': [
        {'min': 80, 'max': 100, 'grade': 'A', 'points': 1, 'remark': 'Exceptional'},
        {'min': 65, 'max': 79.99, 'grade': 'B', 'points': 2, 'remark': 'Outstanding'},
        {'min': 50, 'max': 64.99, 'grade': 'C', 'points': 3, 'remark': 'Satisfactory'},
        {'min': 35, 'max': 49.99, 'grade': 'D', 'points': 4, 'remark': 'Basic'},
        {'min': 0, 'max': 34.99, 'grade': 'E', 'points': 5, 'remark': 'Elementary'},
      ],
    },
    'fee_vote_heads': [
      {'code': 'TUITION', 'label': 'Tuition Fees', 'mandatory': true},
    ],
    'report_card_template': {
      'primary_color_hex': '#1B4332',
      'show_position_in_class': true,
      'show_aoi_breakdown': true,
      'show_official_stamp': true,
      'headteacher_label': 'Headteacher',
      'footer_note': 'Any alteration invalidates this report card.',
    },
    'receipt_template': {
      'prefix': 'RCT',
      'currency': 'UGX',
      'show_balance_due': true,
      'footer_note': 'Fees once paid are not refundable.',
    },
  };

  static int get cachedVersion => _cachedVersion;

  static Future<void> loadFromLocalCache() async {
    final prefs = await SharedPreferences.getInstance();
    _cachedVersion = prefs.getInt(_configVersionKey) ?? 0;
    final raw = prefs.getString(_configJsonKey);
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _memoryCache = decoded;
        return;
      }
    }
    _memoryCache = Map<String, dynamic>.from(_fallbackConfig);
  }

  /// Called automatically whenever POST /api/v1/sync returns a newer `school_config`.
  static Future<void> saveFromSyncPayload(Map<String, dynamic>? payload) async {
    if (payload == null) return;
    final version = (payload['config_version'] as num? ?? 0).toInt();
    final config = payload['config'];
    if (config is! Map) return;

    final normalized = Map<String, dynamic>.from(config);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_configVersionKey, version);
    await prefs.setString(_configJsonKey, jsonEncode(normalized));
    _cachedVersion = version;
    _memoryCache = normalized;
  }

  static bool isFeatureEnabled(String flag, {bool defaultValue = true}) {
    final flags = _memoryCache['feature_flags'];
    if (flags is Map && flags.containsKey(flag)) {
      return flags[flag] == true;
    }
    return defaultValue;
  }

  static Map<String, dynamic> get termDates {
    final raw = _memoryCache['term_dates'];
    return raw is Map ? Map<String, dynamic>.from(raw) : const {};
  }

  static List<Map<String, dynamic>> get feeVoteHeads {
    final raw = _memoryCache['fee_vote_heads'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  static Map<String, dynamic> get reportCardTemplate {
    final raw = _memoryCache['report_card_template'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return Map<String, dynamic>.from(
      _fallbackConfig['report_card_template'] as Map,
    );
  }

  static Map<String, dynamic> get receiptTemplate {
    final raw = _memoryCache['receipt_template'];
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return Map<String, dynamic>.from(
      _fallbackConfig['receipt_template'] as Map,
    );
  }

  static List<GradeBand> gradingScaleForLevel(String level) {
    final scales = _memoryCache['grading_scales'];
    final source = (scales is Map && scales[level] is List)
        ? scales[level] as List
        : (_fallbackConfig['grading_scales'] as Map)['o_level'] as List;

    return source
        .whereType<Map>()
        .map((m) => GradeBand.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  static GradeBand gradeForScore(double score, {String level = 'o_level'}) {
    final bands = gradingScaleForLevel(level);
    for (final band in bands) {
      if (score >= band.min && score <= band.max) {
        return band;
      }
    }
    return bands.isNotEmpty
        ? bands.last
        : const GradeBand(min: 0, max: 100, grade: 'E', points: 5, remark: '');
  }
}