import 'package:flutter/material.dart';

import '../services/order_tracking_state.dart';

class DriverTrackingPosition extends StatelessWidget {
  const DriverTrackingPosition({super.key, required this.tracking});

  final OrderTrackingState tracking;

  @override
  Widget build(BuildContext context) {
    final fix = tracking.fix;
    final time = fix == null
        ? null
        : TimeOfDay.fromDateTime(fix.observedAt.toLocal());
    return Align(
      alignment: const Alignment(0, -0.43),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Text(
            fix != null
                ? 'GPS driver: ${fix.lat.toStringAsFixed(5)}, ${fix.lng.toStringAsFixed(5)}\nPembaruan ${time!.format(context)}'
                : tracking.unreachable
                ? 'Koneksi pelacakan terputus. Memeriksa ulang…'
                : tracking.expired
                ? 'Lokasi GPS driver kedaluwarsa.'
                : tracking.assigned
                ? 'Lokasi GPS driver belum tersedia.'
                : 'Progres mengikuti status pesanan.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
