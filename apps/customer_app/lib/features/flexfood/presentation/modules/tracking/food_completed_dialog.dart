import 'package:flutter/material.dart';
import 'package:rideon/core/widgets/order_completion_dialog.dart';

void showFoodOrderCompletedDialog(
  BuildContext context, {
  required String restaurantName,
  required String menuSummary,
  required String driverName,
  required String driverPlate,
  required String deliveryLabel,
  required String deliveryAddress,
  required String orderCode,
  required int totalPrice,
  required String? orderId,
  required VoidCallback onFinish,
}) {
  showOrderCompletionDialog(
    context,
    orderId: orderId,
    services: const {'FLEX_FOOD'},
    completedTitle: 'Pesanan Selesai!',
    completedSubtitle: 'Makanan telah sampai dan diterima dengan baik.',
    details: (order) {
      final name = order?.driverName ?? driverName;
      final plate = order?.driverPlate ?? driverPlate;
      return [
        ('Restoran', order?.storeName ?? restaurantName),
        ('Menu', menuSummary),
        ('Driver', plate.isNotEmpty ? '$name ($plate)' : name),
        ('Alamat', '$deliveryLabel ($deliveryAddress)'),
      ];
    },
    orderCode: orderCode,
    orderCodeLabel: 'Nomor Orderan',
    totalLabel: 'Total Pembayaran',
    previewTotal: totalPrice,
    onFinish: onFinish,
  );
}
