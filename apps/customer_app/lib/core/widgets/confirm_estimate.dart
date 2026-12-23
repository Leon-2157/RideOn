import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';

Future<bool> confirmApproximateFare(
  BuildContext context,
  OrderEstimate estimate,
) async {
  if (!estimate.approximate) return true;
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Konfirmasi tarif perkiraan'),
          content: Text(
            'Rute jalan tidak tersedia. Jarak dihitung dengan pendekatan. Lanjutkan dengan total Rp ${estimate.totalCustomerPay}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Kembali'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Setujui tarif'),
            ),
          ],
        ),
      ) ??
      false;
}
