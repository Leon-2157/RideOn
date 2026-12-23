import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/features/pengaturan/presentation/modules/atur_posisi_foto/profile_crop.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image viewport;
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('profil_test_');
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xffff0000), ui.BlendMode.src);
    canvas.drawRect(
      const ui.Rect.fromLTWH(20, 20, 280, 280),
      ui.Paint()..color = const ui.Color(0xff00ff00),
    );
    final picture = recorder.endRecording();
    viewport = await picture.toImage(320, 320);
    picture.dispose();
  });
  tearDown(() async {
    viewport.dispose();
    await temp.delete(recursive: true);
  });

  test(
    'Hasil PNG tidak memuat penanda merah di tepi atau sudut di luar avatar',
    () async {
      final file = await saveProfileCrop(
        viewport,
        inset: 24,
        directory: () async => temp,
      );
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final crop = (await codec.getNextFrame()).image;
      addTearDown(codec.dispose);
      addTearDown(crop.dispose);
      expect(crop.width, 272);
      expect(crop.height, 272);
      final rgba = (await crop.toByteData())!;
      expect(rgba.getUint32(0), 0);
      expect(rgba.getUint32((136 * 272 + 136) * 4), 0x00ff00ff);
      for (var i = 0; i < rgba.lengthInBytes; i += 4) {
        if (rgba.getUint8(i) != 0) fail('Penanda merah ikut tersimpan');
      }
    },
  );

  test(
    'Bingkai tidak valid dan penyimpanan gagal tidak menghasilkan berkas',
    () async {
      await expectLater(
        saveProfileCrop(viewport, inset: 160),
        throwsArgumentError,
      );
      await expectLater(
        saveProfileCrop(
          viewport,
          inset: 24,
          directory: () async => Directory('${temp.path}/missing'),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(temp.listSync(), isEmpty);
    },
  );
}
