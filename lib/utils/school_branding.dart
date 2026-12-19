import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

class SchoolBranding {
  final String schoolName;
  final String motto;
  final String address;
  final String phone;
  final String email;
  final String unebCenterNo;
  final String logoPath;
  final String termEndDate;
  final String nextTermStartDate;
  final bool showFeesOnReport;
  final String headteacherSignatureBase64;
  final String officialStampBase64;

  const SchoolBranding({
    required this.schoolName,
    required this.motto,
    required this.address,
    required this.phone,
    required this.email,
    required this.unebCenterNo,
    required this.logoPath,
    required this.termEndDate,
    required this.nextTermStartDate,
    required this.showFeesOnReport,
    this.headteacherSignatureBase64 = '',
    this.officialStampBase64 = '',
  });

  static String _nonEmptyOr(String? raw, String fallback) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isNotEmpty ? trimmed : fallback;
  }

  static Future<SchoolBranding> load() async {
    final prefs = await SharedPreferences.getInstance();
    return SchoolBranding(
      schoolName: _nonEmptyOr(
        prefs.getString('school_name'),
        'SkulEdu Secondary School',
      ),
      motto: prefs.getString('school_motto')?.trim() ?? '',
      address: prefs.getString('school_address')?.trim() ?? '',
      phone: prefs.getString('school_phone')?.trim() ?? '',
      email: prefs.getString('school_email')?.trim() ?? '',
      unebCenterNo: prefs.getString('school_uneb_center')?.trim() ?? '',
      logoPath: prefs.getString('school_logo_path')?.trim() ?? '',
      termEndDate: _nonEmptyOr(prefs.getString('term_end_date'), 'TBD'),
      nextTermStartDate: _nonEmptyOr(
        prefs.getString('next_term_start_date'),
        'TBD',
      ),
      showFeesOnReport: prefs.getBool('show_fees_on_report') ?? true,
      headteacherSignatureBase64:
          prefs.getString('headteacher_signature_base64')?.trim() ?? '',
      officialStampBase64:
          prefs.getString('official_school_stamp_base64')?.trim() ?? '',
    );
  }

  static Future<void> save({
    required String schoolName,
    String motto = '',
    String address = '',
    String phone = '',
    String email = '',
    String unebCenterNo = '',
    String logoPath = '',
    String termEndDate = '',
    String nextTermStartDate = '',
    bool showFeesOnReport = true,
    String? headteacherSignatureBase64,
    String? officialStampBase64,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final safeName = _nonEmptyOr(schoolName, 'SkulEdu Secondary School');
    await prefs.setString('school_name', safeName);
    await prefs.setString('school_motto', motto.trim());
    await prefs.setString('school_address', address.trim());
    await prefs.setString('school_phone', phone.trim());
    await prefs.setString('school_email', email.trim());
    await prefs.setString('school_uneb_center', unebCenterNo.trim());
    await prefs.setString('school_logo_path', logoPath.trim());
    await prefs.setString(
      'term_end_date',
      termEndDate.trim().isEmpty ? 'TBD' : termEndDate.trim(),
    );
    await prefs.setString(
      'next_term_start_date',
      nextTermStartDate.trim().isEmpty ? 'TBD' : nextTermStartDate.trim(),
    );
    await prefs.setBool('show_fees_on_report', showFeesOnReport);
    if (headteacherSignatureBase64 != null) {
      await prefs.setString(
        'headteacher_signature_base64',
        headteacherSignatureBase64.trim(),
      );
    }
    if (officialStampBase64 != null) {
      await prefs.setString(
        'official_school_stamp_base64',
        officialStampBase64.trim(),
      );
    }
  }

  static Future<void> saveHeadteacherSignature(String base64Value) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = base64Value.trim();
    if (trimmed.isEmpty) {
      await prefs.remove('headteacher_signature_base64');
    } else {
      await prefs.setString('headteacher_signature_base64', trimmed);
    }
  }

  static Future<void> saveOfficialStamp(String base64Value) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = base64Value.trim();
    if (trimmed.isEmpty) {
      await prefs.remove('official_school_stamp_base64');
    } else {
      await prefs.setString('official_school_stamp_base64', trimmed);
    }
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('school_name');
    await prefs.remove('school_motto');
    await prefs.remove('school_address');
    await prefs.remove('school_phone');
    await prefs.remove('school_email');
    await prefs.remove('school_uneb_center');
    await prefs.remove('school_logo_path');
    await prefs.remove('term_end_date');
    await prefs.remove('next_term_start_date');
    await prefs.remove('show_fees_on_report');
    await prefs.remove('headteacher_signature_base64');
    await prefs.remove('official_school_stamp_base64');
  }

  bool _isSupportedRasterImage(Uint8List bytes) {
    if (bytes.length < 4) return false;
    // PNG: 89 50 4E 47
    final isPng = bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    // JPEG: FF D8 FF
    final isJpeg = bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    return isPng || isJpeg;
  }

  Uint8List? _decodeSupportedBase64(String rawInput) {
    final raw = rawInput.trim();
    if (raw.isEmpty) return null;
    try {
      final commaIdx = raw.indexOf(',');
      final cleanB64 = (raw.startsWith('data:') && commaIdx != -1)
          ? raw.substring(commaIdx + 1)
          : raw;
      final bytes = base64Decode(cleanB64.replaceAll(RegExp(r'\s+'), ''));
      if (!_isSupportedRasterImage(bytes)) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Loads school logo bytes safely from local disk if configured and valid
  Uint8List? loadLogoBytes() {
    if (logoPath.isEmpty) return null;
    try {
      final file = File(logoPath);
      if (!file.existsSync()) return null;
      final length = file.lengthSync();
      if (length <= 0 || length > 5 * 1024 * 1024) return null;
      final bytes = file.readAsBytesSync();
      if (!_isSupportedRasterImage(bytes)) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Loads issuing authority / Headteacher signature bytes safely from base64
  Uint8List? loadHeadteacherSignatureBytes() {
    return _decodeSupportedBase64(headteacherSignatureBase64);
  }

  /// Loads Official School Stamp bytes safely from base64
  Uint8List? loadOfficialStampBytes() {
    return _decodeSupportedBase64(officialStampBase64);
  }

  /// Official Institutional Letterhead with optional School Crest/Logo
  pw.Widget buildPdfHeader({
    required String documentTitle,
    String? subtitle,
  }) {
    final logoBytes = loadLogoBytes();
    pw.MemoryImage? logoImage;
    if (logoBytes != null) {
      try {
        logoImage = pw.MemoryImage(logoBytes);
      } catch (_) {
        logoImage = null;
      }
    }

    final hasLogo = logoImage != null;
    final align = hasLogo ? pw.TextAlign.left : pw.TextAlign.center;
    final contactParts = [
      if (address.isNotEmpty) address,
      if (phone.isNotEmpty) 'Tel: $phone',
      if (email.isNotEmpty) email,
      if (unebCenterNo.isNotEmpty) 'UNEB Center: $unebCenterNo',
    ];

    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 14),
      decoration: pw.BoxDecoration(
        color: PdfColor.fromHex('#0B2942'),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        children: [
          if (hasLogo) ...[
            pw.Container(
              width: 52,
              height: 52,
              padding: const pw.EdgeInsets.all(3),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Image(logoImage, fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(width: 12),
          ],
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: hasLogo
                  ? pw.CrossAxisAlignment.start
                  : pw.CrossAxisAlignment.center,
              children: [
                pw.Text(
                  schoolName.toUpperCase(),
                  textAlign: align,
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (motto.isNotEmpty) ...[
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    '"$motto"',
                    textAlign: align,
                    style: pw.TextStyle(
                      color: PdfColors.grey300,
                      fontSize: 8.5,
                      fontStyle: pw.FontStyle.italic,
                    ),
                  ),
                ],
                if (contactParts.isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(
                    contactParts.join('  |  '),
                    textAlign: align,
                    style: const pw.TextStyle(
                      color: PdfColors.grey200,
                      fontSize: 7.8,
                    ),
                  ),
                ],
                pw.SizedBox(height: 4),
                pw.Text(
                  documentTitle.toUpperCase(),
                  textAlign: align,
                  style: pw.TextStyle(
                    color: PdfColor.fromHex('#7FFFD4'),
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    subtitle,
                    textAlign: align,
                    style: const pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 9,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Widget buildPdfFooter() {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          'Official Academic Record - $schoolName',
          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
        ),
        pw.Text(
          'Not valid without official school stamp',
          style: pw.TextStyle(
            fontSize: 7.5,
            color: PdfColors.grey600,
            fontStyle: pw.FontStyle.italic,
          ),
        ),
      ],
    );
  }
}
