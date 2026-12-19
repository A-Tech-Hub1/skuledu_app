import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

class MediaSignatureHelper {
  MediaSignatureHelper._();

  static const int maxBase64Chars = 320000;

  static Uint8List? decodeBase64Safe(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty) return null;
    try {
      final commaIdx = value.indexOf(',');
      final payload = (value.startsWith('data:') && commaIdx != -1)
          ? value.substring(commaIdx + 1)
          : value;
      final clean = payload.replaceAll(RegExp(r'\s+'), '');
      if (clean.isEmpty) return null;
      final bytes = base64Decode(clean);
      if (bytes.length < 8) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> pickAndEncodePassportPhotoBase64() async {
    return _pickAndEncodeImage(
      targetWidths: const [280, 200, 150],
      stripLightBackground: false,
    );
  }

  static Future<String?> pickAndEncodeSignatureBase64() async {
    return _pickAndEncodeImage(
      targetWidths: const [380, 260, 180],
      stripLightBackground: true,
    );
  }

    static Future<String?> _pickAndEncodeImage({
    required List<int> targetWidths,
    required bool stripLightBackground,
  }) async {
    final file = await FilePicker.pickFile(
      type: FileType.image,
    );
    if (file == null) return null;

    Uint8List? rawBytes = await file.readAsBytes();
    if (rawBytes.isEmpty &&
        file.path != null &&
        file.path!.trim().isNotEmpty) {
      rawBytes = await File(file.path!).readAsBytes();
    }
    if (rawBytes.isEmpty) return null;

    for (final width in targetWidths) {
      final pngBytes = await _transcodeToPng(
        rawBytes,
        targetWidth: width,
        stripLightBackground: stripLightBackground,
      );
      if (pngBytes == null) continue;
      final encoded = base64Encode(pngBytes);
      if (encoded.length <= maxBase64Chars) {
        return encoded;
      }
    }
    return null;
  }


  static Future<Uint8List?> _transcodeToPng(
    Uint8List inputBytes, {
    required int targetWidth,
    required bool stripLightBackground,
  }) async {
    try {
      final probeCodec = await ui.instantiateImageCodec(inputBytes);
      final probeFrame = await probeCodec.getNextFrame();
      final naturalWidth = probeFrame.image.width;
      probeFrame.image.dispose();
      probeCodec.dispose();

      final chosenWidth = naturalWidth > targetWidth ? targetWidth : naturalWidth;
      final codec = await ui.instantiateImageCodec(
        inputBytes,
        targetWidth: chosenWidth > 0 ? chosenWidth : null,
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;

      Uint8List? outputBytes;
      if (stripLightBackground) {
        outputBytes = await _stripLightPaperBackground(image);
      }
      if (outputBytes == null) {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        outputBytes = byteData?.buffer.asUint8List();
      }

      image.dispose();
      codec.dispose();
      return outputBytes;
    } catch (_) {
      return null;
    }
  }

  /// Converts white/light-gray paper background pixels on scanned signatures
  /// into transparency so ink renders crisply on ID cards.
  static Future<Uint8List?> _stripLightPaperBackground(ui.Image image) async {
    try {
      final rgbaData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (rgbaData == null) return null;

      final pixels = Uint8List.fromList(rgbaData.buffer.asUint8List());
      final width = image.width;
      final height = image.height;
      if (width <= 0 || height <= 0) return null;

      var hasExistingAlpha = false;
      var borderBrightSum = 0;
      var borderSampleCount = 0;

      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final idx = (y * width + x) * 4;
          final a = pixels[idx + 3];
          if (a < 245) {
            hasExistingAlpha = true;
            break;
          }
          if (y == 0 || y == height - 1 || x == 0 || x == width - 1) {
            final lum =
                (pixels[idx] * 299 + pixels[idx + 1] * 587 + pixels[idx + 2] * 114) ~/
                    1000;
            borderBrightSum += lum;
            borderSampleCount++;
          }
        }
        if (hasExistingAlpha) break;
      }

      // Leave already-transparent PNGs untouched; only clean bright paper scans.
      final avgBorderLum =
          borderSampleCount > 0 ? borderBrightSum / borderSampleCount : 0;
      if (hasExistingAlpha || avgBorderLum < 185) {
        return null;
      }

      for (var i = 0; i < pixels.length; i += 4) {
        final r = pixels[i];
        final g = pixels[i + 1];
        final b = pixels[i + 2];
        final maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
        final minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
        final saturation = maxC - minC;
        final lum = (r * 299 + g * 587 + b * 114) ~/ 1000;

        if (lum >= 218 && saturation <= 35) {
          pixels[i + 3] = 0;
        } else if (lum >= 185 && saturation <= 40) {
          final alpha = ((218 - lum) * 255 ~/ 33).clamp(0, 255);
          pixels[i + 3] = alpha;
        }
      }

      final completer = await _decodeRgbaToImage(pixels, width, height);
      final pngData =
          await completer.toByteData(format: ui.ImageByteFormat.png);
      completer.dispose();
      return pngData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image> _decodeRgbaToImage(
    Uint8List rgba,
    int width,
    int height,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    final frame = await codec.getNextFrame();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    return frame.image;
  }

  static Future<String?> showSignaturePadDialog(
    BuildContext context, {
    String title = 'Draw Signature',
    String subtitle = 'Sign cleanly inside the box using mouse, stylus, or finger.',
  }) async {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SignaturePadDialog(
        title: title,
        subtitle: subtitle,
      ),
    );
  }
}

class _SignatureStroke {
  final List<Offset> points;
  final Color color;

  const _SignatureStroke({
    required this.points,
    required this.color,
  });
}

class _SignaturePadDialog extends StatefulWidget {
  final String title;
  final String subtitle;

  const _SignaturePadDialog({
    required this.title,
    required this.subtitle,
  });

  @override
  State<_SignaturePadDialog> createState() => _SignaturePadDialogState();
}

class _SignaturePadDialogState extends State<_SignaturePadDialog> {
  final List<_SignatureStroke> _strokes = [];
  Color _penColor = const Color(0xFF0B2942);
  bool _saving = false;

  static const double _canvasWidth = 480;
  static const double _canvasHeight = 200;

  void _startStroke(Offset localPosition) {
    final clamped = Offset(
      localPosition.dx.clamp(0.0, _canvasWidth),
      localPosition.dy.clamp(0.0, _canvasHeight),
    );
    setState(() {
      _strokes.add(_SignatureStroke(points: [clamped], color: _penColor));
    });
  }

  void _extendStroke(Offset localPosition) {
    if (_strokes.isEmpty) return;
    final clamped = Offset(
      localPosition.dx.clamp(0.0, _canvasWidth),
      localPosition.dy.clamp(0.0, _canvasHeight),
    );
    setState(() {
      _strokes.last.points.add(clamped);
    });
  }

  Future<void> _exportAndClose() async {
    if (_strokes.isEmpty) return;
    setState(() => _saving = true);
    try {
      const exportWidth = 560;
      const exportHeight = 234;
      final scaleX = exportWidth / _canvasWidth;
      final scaleY = exportHeight / _canvasHeight;

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        const ui.Rect.fromLTWH(0, 0, 560, 234),
      );

      for (final stroke in _strokes) {
        final paint = ui.Paint()
          ..color = ui.Color(stroke.color.toARGB32())
          ..strokeWidth = 3.8
          ..strokeCap = ui.StrokeCap.round
          ..strokeJoin = ui.StrokeJoin.round
          ..style = ui.PaintingStyle.stroke;

        if (stroke.points.length == 1) {
          final p = Offset(
            stroke.points.first.dx * scaleX,
            stroke.points.first.dy * scaleY,
          );
          canvas.drawPoints(
            ui.PointMode.points,
            [p],
            paint..strokeWidth = 4.5,
          );
        } else {
          final path = ui.Path();
          path.moveTo(
            stroke.points.first.dx * scaleX,
            stroke.points.first.dy * scaleY,
          );
          for (var i = 1; i < stroke.points.length; i++) {
            final p = stroke.points[i];
            path.lineTo(p.dx * scaleX, p.dy * scaleY);
          }
          canvas.drawPath(path, paint);
        }
      }

      final picture = recorder.endRecording();
      final img = await picture.toImage(exportWidth, exportHeight);
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      picture.dispose();

      final bytes = byteData?.buffer.asUint8List();
      if (bytes == null || bytes.isEmpty) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      final encoded = base64Encode(bytes);
      if (mounted) {
        Navigator.pop(context, encoded);
      }
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const Icon(Icons.draw_rounded, color: Color(0xFF0B2942)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: _canvasWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.subtitle,
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Text(
                  'Ink:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
                _InkSwatch(
                  label: 'Navy',
                  color: const Color(0xFF0B2942),
                  selected: _penColor == const Color(0xFF0B2942),
                  onTap: () =>
                      setState(() => _penColor = const Color(0xFF0B2942)),
                ),
                const SizedBox(width: 8),
                _InkSwatch(
                  label: 'Black',
                  color: const Color(0xFF111827),
                  selected: _penColor == const Color(0xFF111827),
                  onTap: () =>
                      setState(() => _penColor = const Color(0xFF111827)),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _strokes.isEmpty || _saving
                      ? null
                      : () => setState(() => _strokes.removeLast()),
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: const Text('Undo'),
                ),
                TextButton.icon(
                  onPressed: _strokes.isEmpty || _saving
                      ? null
                      : () => setState(() => _strokes.clear()),
                  icon: const Icon(Icons.delete_sweep_rounded, size: 16),
                  label: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              width: _canvasWidth,
              height: _canvasHeight,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade400, width: 1.4),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Stack(
                  children: [
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 42,
                      child: Column(
                        children: [
                          Container(
                            height: 1,
                            color: Colors.grey.shade300,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Sign above this line',
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.grey.shade500,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (details) =>
                          _startStroke(details.localPosition),
                      onPanUpdate: (details) =>
                          _extendStroke(details.localPosition),
                      child: CustomPaint(
                        size: const Size(_canvasWidth, _canvasHeight),
                        painter: _SignatureCanvasPainter(strokes: _strokes),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0B2942),
            foregroundColor: Colors.white,
          ),
          onPressed: _strokes.isEmpty || _saving ? null : _exportAndClose,
          icon: _saving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_rounded, size: 18),
          label: Text(_saving ? 'Saving...' : 'Use Signature'),
        ),
      ],
    );
  }
}

class _InkSwatch extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _InkSwatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.12)
              : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignatureCanvasPainter extends CustomPainter {
  final List<_SignatureStroke> strokes;

  const _SignatureCanvasPainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (stroke.points.length == 1) {
        canvas.drawPoints(
          ui.PointMode.points,
          stroke.points,
          paint..strokeWidth = 4.0,
        );
      } else {
        final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
        for (var i = 1; i < stroke.points.length; i++) {
          path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SignatureCanvasPainter oldDelegate) => true;
}