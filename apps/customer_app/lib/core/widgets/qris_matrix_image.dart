import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';

/// Renders a real, scannable QRIS matrix barcode from `qr_png_base64` (preferred)
/// or `qr_svg` returned by `services/payg`, with a universal "Download QRIS" button.
class QrisMatrixImage extends StatefulWidget {
  final String qrPngBase64;
  final String qrSvg;
  final double size;
  final bool showDownloadButton;

  const QrisMatrixImage({
    super.key,
    this.qrPngBase64 = '',
    this.qrSvg = '',
    this.size = 210,
    this.showDownloadButton = true,
  });

  @override
  State<QrisMatrixImage> createState() => _QrisMatrixImageState();
}

class _QrisMatrixImageState extends State<QrisMatrixImage> {
  static const MethodChannel _mediaChannel =
      MethodChannel('com.rideon.customer/media');
  final GlobalKey _qrBoundaryKey = GlobalKey();
  bool _isSaving = false;

  Uint8List? _tryDecodePng() {
    final cleaned = widget.qrPngBase64.trim();
    if (cleaned.isEmpty) return null;
    try {
      final raw = cleaned.contains(',') ? cleaned.split(',').last : cleaned;
      final bytes = base64Decode(raw);
      return bytes.isNotEmpty ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  _ParsedQrSvg? _tryParseSvg() {
    final cleaned = widget.qrSvg.trim();
    if (cleaned.isEmpty) return null;
    final viewBoxMatch =
        RegExp(r'viewBox="0 0 (\d+) (\d+)"').firstMatch(cleaned);
    final gridSize = int.tryParse(viewBoxMatch?.group(1) ?? '') ?? 0;
    if (gridSize <= 0) return null;

    final pathMatch = RegExp(r'd="([^"]+)"').firstMatch(cleaned);
    final pathData = pathMatch?.group(1) ?? '';
    if (pathData.isEmpty) return null;

    final cells = <Offset>[];
    for (final m in RegExp(r'M(\d+)\s+(\d+)').allMatches(pathData)) {
      final x = double.tryParse(m.group(1) ?? '');
      final y = double.tryParse(m.group(2) ?? '');
      if (x != null && y != null) {
        cells.add(Offset(x, y));
      }
    }
    if (cells.isEmpty) return null;
    return _ParsedQrSvg(gridSize: gridSize, cells: cells);
  }

  Future<Uint8List?> _captureQrPngBytes(Uint8List? directPngBytes) async {
    try {
      final boundary = _qrBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 3.0);
        final byteData =
            await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          return byteData.buffer.asUint8List();
        }
      }
    } catch (_) {}
    return directPngBytes;
  }

  Future<void> _downloadQris(Uint8List? directPngBytes) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final pngBytes = await _captureQrPngBytes(directPngBytes);
      if (pngBytes == null || pngBytes.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kode QRIS belum siap diunduh.')),
        );
        return;
      }

      final fileName =
          'RideOn_QRIS_${DateTime.now().millisecondsSinceEpoch}.png';
      bool savedToGallery = false;

      if (Platform.isAndroid) {
        try {
          final res = await _mediaChannel.invokeMethod<bool>(
            'savePngToGallery',
            {'bytes': pngBytes, 'fileName': fileName},
          );
          savedToGallery = res == true;
        } on MissingPluginException {
          savedToGallery = false;
        }
      }

      if (!savedToGallery) {
        final dir = await getApplicationDocumentsDirectory();
        final outFile = File('${dir.path}/$fileName');
        await outFile.writeAsBytes(pngBytes, flush: true);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savedToGallery
                ? 'QRIS berhasil disimpan ke Galeri (Pictures/RideOn)!'
                : 'QRIS berhasil disimpan!',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengunduh QRIS: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pngBytes = _tryDecodePng();
    final parsedSvg = pngBytes == null ? _tryParseSvg() : null;
    final hasQrData = pngBytes != null || parsedSvg != null;

    Widget content;
    if (pngBytes != null) {
      content = Image.memory(
        pngBytes,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.none,
      );
    } else if (parsedSvg != null) {
      content = CustomPaint(
        size: Size.square(widget.size),
        painter: _QrSvgMatrixPainter(parsedSvg),
      );
    } else {
      content = SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Color(0xFF6B48FC),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Menyiapkan kode QRIS dari server pembayaran...',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.roboto(
                    fontSize: 12,
                    color: const Color(0xFF6B6880),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          key: _qrBoundaryKey,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFDCD7FF), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6B48FC).withValues(alpha: 0.08),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: content,
          ),
        ),
        if (widget.showDownloadButton && hasQrData) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            key: const ValueKey('btn_download_qris'),
            onPressed: _isSaving ? null : () => _downloadQris(pngBytes),
            icon: _isSaving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_rounded, size: 16),
            label: Text(
              _isSaving ? 'Menyimpan...' : 'Download QRIS',
              style: GoogleFonts.roboto(
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ParsedQrSvg {
  final int gridSize;
  final List<Offset> cells;

  const _ParsedQrSvg({required this.gridSize, required this.cells});
}

class _QrSvgMatrixPainter extends CustomPainter {
  final _ParsedQrSvg data;

  const _QrSvgMatrixPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bgPaint);

    final modulePaint = Paint()..color = const Color(0xFF111111);
    final cellW = size.width / data.gridSize;
    final cellH = size.height / data.gridSize;

    for (final cell in data.cells) {
      canvas.drawRect(
        Rect.fromLTWH(
          cell.dx * cellW,
          cell.dy * cellH,
          cellW + 0.25,
          cellH + 0.25,
        ),
        modulePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _QrSvgMatrixPainter oldDelegate) =>
      oldDelegate.data.gridSize != data.gridSize ||
      oldDelegate.data.cells.length != data.cells.length;
}
