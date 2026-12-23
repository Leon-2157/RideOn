import 'package:flutter/material.dart';
import 'package:rideon/core/widgets/order_completion_dialog.dart';

import '../models/flexsend_item_model.dart';

void showFlexSendCompletionDialog(
  BuildContext context, {
  required List<FlexSendLocation> locations,
  required String? orderId,
  required String? orderCode,
  required String? driverName,
  required String? driverPlate,
  // A checkout selection cannot establish the recorded method or payment status.
  String? selectedPaymentMethod,
  required int actualGrandTotal,
  required VoidCallback onFinish,
}) {
  showOrderCompletionDialog(
    context,
    orderId: orderId,
    services: const {'FLEX_SEND'},
    completedTitle: 'Pesanan Selesai!',
    completedSubtitle: 'Belanjaan titipan Anda telah diterima dengan baik.',
    details: (order) {
      final name = order?.driverName ?? driverName ?? '';
      final plate = order?.driverPlate ?? driverPlate ?? '';
      return [
        ('Layanan', 'FlexSend (Titip Belanja)'),
        ('Mitra Driver', plate.isNotEmpty ? '$name ($plate)' : name),
        (
          'Toko Belanja',
          locations.isEmpty
              ? 'Lokasi Belanja'
              : locations.map((e) => e.name).join(', '),
        ),
      ];
    },
    orderCode: orderCode ?? '',
    totalLabel: 'Total Tagihan',
    previewTotal: actualGrandTotal,
    finishKey: const Key('btn_dialog_selesai_flexsend'),
    onFinish: onFinish,
  );
}
