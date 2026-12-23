import 'dart:io';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

/// Only the rendered viewport is accepted, never the picker's original file.
Future<File> saveProfileCrop(
  ui.Image viewport, {
  required double inset,
  Future<Directory> Function() directory = getTemporaryDirectory,
}) async {
  final size = viewport.width - 2 * inset;
  if (viewport.height != viewport.width || inset <= 0 || size <= 0) {
    throw ArgumentError('Bingkai foto tidak valid');
  }
  final output = size.clamp(256, 512).round();
  final target = ui.Rect.fromLTWH(0, 0, output.toDouble(), output.toDouble());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  // The dimmed corners outside the avatar circle are not part of the preview.
  canvas.clipPath(ui.Path()..addOval(target));
  canvas.drawImageRect(
    viewport,
    ui.Rect.fromLTWH(inset, inset, size, size),
    target,
    ui.Paint()..filterQuality = ui.FilterQuality.high,
  );
  final picture = recorder.endRecording();
  ui.Image? crop;
  try {
    crop = await picture.toImage(output, output);
    final data = await crop.toByteData(format: ui.ImageByteFormat.png);
    if (data == null || data.lengthInBytes == 0) {
      throw StateError('Konversi foto gagal');
    }
    final dir = await directory();
    final file = File(
      '${dir.path}/cropped_profile_${DateTime.now().microsecondsSinceEpoch}.png',
    );
    return await file.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
  } finally {
    crop?.dispose();
    picture.dispose();
  }
}
