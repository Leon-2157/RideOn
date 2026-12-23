import 'package:flutter/material.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/order_completion_dialog.dart';

void showFlexRideCompletionDialog(
  BuildContext context, {
  required String? activeOrderId,
  required String orderCode,
  required String driverName,
  required String driverPlate,
  required String selectedVehicle,
  required int selectedVehiclePrice,
  required bool isLiveMode,
  required VoidCallback onCompleted,
}) {
  showOrderCompletionDialog(
    context,
    orderId: activeOrderId,
    services: const {'RIDE_MOTOR', 'RIDE_MOBIL'},
    completedTitle: 'Perjalanan Selesai!',
    details: (order) => [
      ('Driver', order?.driverName ?? driverName),
      ('Jenis Kendaraan', selectedVehicle),
      ('Nomor Kendaraan', order?.driverPlate ?? driverPlate),
      ('Nama Customer', CustomerApiService().cachedUserName ?? 'Pelanggan'),
    ],
    orderCode: orderCode,
    orderCodeLabel: 'Nomor Orderan',
    totalLabel: 'Biaya Orderan',
    previewTotal: selectedVehiclePrice,
    live: isLiveMode,
    onFinish: onCompleted,
  );
}
