import 'package:flutter/material.dart';

/// Renders a scannable QRIS matrix barcode from `qrSvg` returned by `services/payg`.
class DriverQrisMatrixImage extends StatelessWidget {
  final String qrSvg;
  final double size;

  const DriverQrisMatrixImage({
    super.key,
    required this.qrSvg,
    this.size = 190,
  });

  _ParsedQrSvg? _tryParseSvg() {
    final cleaned = qrSvg.trim();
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

  @override
  Widget build(BuildContext context) {
    final parsed = _tryParseSvg();
    if (parsed == null) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF6F5FB),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFDCD7FF)),
        ),
        child: const Text(
          'QRIS belum tersedia',
          style: TextStyle(fontSize: 12, color: Color(0xFF6B6680)),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCD7FF), width: 1.5),
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _QrSvgMatrixPainter(parsed)),
      ),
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
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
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
