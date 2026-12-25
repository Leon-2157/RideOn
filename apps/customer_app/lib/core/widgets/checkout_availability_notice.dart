import 'package:flutter/material.dart';

import '../models/checkout_availability.dart';
import '../services/customer_api_service.dart';

/// A status check, not a quote. The API still checks the selected method,
/// stock, and price again at each estimate and order submission.
class CheckoutAvailabilityNotice extends StatefulWidget {
  const CheckoutAvailabilityNotice({super.key, this.service});

  final CheckoutService? service;

  @override
  State<CheckoutAvailabilityNotice> createState() =>
      _CheckoutAvailabilityNoticeState();
}

class _CheckoutAvailabilityNoticeState extends State<CheckoutAvailabilityNotice>
    with WidgetsBindingObserver {
  Future<CheckoutAvailability?>? _check;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check = _load();
  }

  Future<CheckoutAvailability?>? _load() =>
      CustomerApiService.enableLocalFallback
      ? null
      : CustomerApiService().checkoutAvailability();

  void _retry() {
    final next = _load();
    setState(() {
      _check = next;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _retry();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_check == null) return const SizedBox.shrink();
    return FutureBuilder<CheckoutAvailability?>(
      future: _check,
      builder: (context, snapshot) {
        final done = snapshot.connectionState == ConnectionState.done;
        final availability = done && !snapshot.hasError ? snapshot.data : null;
        final service = widget.service;
        final services = service == null ? CheckoutService.values : [service];
        final available = availability == null
            ? <CheckoutService>[]
            : services
                  .where((s) => availability.methodsFor(s).isNotEmpty)
                  .toList();
        final String title;
        if (!done) {
          title = 'Memeriksa ketersediaan pesanan…';
        } else if (snapshot.hasError) {
          title = 'Status pesanan tidak dapat diperiksa';
        } else if (availability == null) {
          title = 'Pesanan baru belum dapat dibuat';
        } else if (available.isEmpty) {
          title = service == null
              ? 'Pesanan baru belum tersedia'
              : 'Pesanan baru ${service.label} belum tersedia';
        } else if (service != null) {
          final methods = availability.methodsFor(service);
          final labels = [
            if (methods.contains('CASH')) 'Tunai',
            if (methods.contains('QRIS')) 'QRIS',
          ];
          title = 'Metode pembayaran ${service.label}: ${labels.join(' / ')}';
        } else if (available.length != services.length) {
          final closed = services.where((s) => !available.contains(s));
          title =
              'Pesanan baru belum tersedia: ${closed.map((s) => s.label).join(', ')}';
        } else {
          return const SizedBox.shrink();
        }

        final canRetry =
            done &&
            (snapshot.hasError ||
                availability != null && available.length < services.length);
        final theme = Theme.of(context);
        return Semantics(
          liveRegion: true,
          container: true,
          child: Container(
            key: const Key('checkout_availability_notice'),
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: theme.textTheme.labelLarge),
                if (done && available.isEmpty)
                  const Text(
                    'Katalog tetap bisa dilihat. Buka Aktivitas untuk pesanan sebelumnya.',
                  ),
                if (canRetry)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('retry_checkout_availability'),
                      onPressed: _retry,
                      child: const Text('Cek ulang status pesanan'),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
