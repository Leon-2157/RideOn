import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/order_payment_panel.dart';

Future<CustomerOrder?> showFlexRideQrisPaymentDialog(
  BuildContext context, {
  required CustomerOrder bill,
  required String service,
  bool prepare = false,
}) {
  return showDialog<CustomerOrder>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Pembayaran FlexRide'),
      content: SingleChildScrollView(
        child: OrderPaymentPanel(
          bill: bill,
          service: service,
          prepare: prepare,
          onContinue: (order) => Navigator.pop(dialog, order),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Tutup'),
        ),
      ],
    ),
  );
}
