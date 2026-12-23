import 'package:flutter/material.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/widgets/order_pin_sheet.dart';

Future<void> showCheckoutChangeAddressSheet(
  BuildContext context, {
  required String initialLabel,
  OrderLocation? initial,
  ValueChanged<OrderLocation>? onLocation,
  required Function(double lat, double lng)? onAddressCoordinatesChanged,
  required Function(String label, String address, String notes)?
  onChangeAddress,
}) async {
  final choice = await showOrderPinSheet(
    context,
    title: 'Konfirmasi alamat dan pin',
    address: initial?.address ?? '',
    initial: initial,
    delivery: true,
  );
  if (!context.mounted || choice == null || !choice.matches(choice.address)) {
    return;
  }
  if (onLocation != null) {
    onLocation(choice);
    return;
  }
  onAddressCoordinatesChanged?.call(choice.pin.latitude, choice.pin.longitude);
  onChangeAddress?.call(choice.label, choice.address, choice.notes);
}
