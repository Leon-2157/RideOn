import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> selectShoppingStop(WidgetTester tester, int index) async {
  await tester.tap(find.byKey(const Key('btn_picker_use_map_pin')));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextField, 'Nama dan alamat lokasi belanja'),
    'Lokasi QA $index',
  );
  await tester.enterText(
    find.widgetWithText(TextField, 'Lintang'),
    '5.1$index',
  );
  await tester.enterText(find.widgetWithText(TextField, 'Bujur'), '97.1');
  await tester.enterText(
    find.widgetWithText(TextField, 'Catatan lokasi'),
    'Pintu $index',
  );
  await tester.ensureVisible(find.text('Konfirmasi pin'));
  await tester.tap(find.text('Konfirmasi pin'));
  await tester.pumpAndSettle();
}
