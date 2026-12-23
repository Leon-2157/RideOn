import 'dart:async';

import 'package:flutter/material.dart';

import '../models/customer_models.dart';
import '../services/customer_api_service.dart';

class OrderPaymentPanel extends StatefulWidget {
  final CustomerOrder bill;
  final String service;
  final bool prepare;
  final ValueChanged<CustomerOrder>? onContinue;
  final ValueChanged<CustomerOrder>? onBillChanged;
  const OrderPaymentPanel({
    super.key,
    required this.bill,
    required this.service,
    this.prepare = false,
    this.onContinue,
    this.onBillChanged,
  });

  @override
  State<OrderPaymentPanel> createState() => _OrderPaymentPanelState();
}

class _OrderPaymentPanelState extends State<OrderPaymentPanel> {
  final api = CustomerApiService();
  late final generation = api.sessionGeneration;
  late final AppLifecycleListener lifecycle;
  PaymentCheck? result;
  Timer? expiry;
  bool busy = false;
  bool get current =>
      mounted && api.sessionGeneration == generation && api.hasSession;

  @override
  void initState() {
    super.initState();
    api.privateMediaContext.addListener(_sessionChanged);
    lifecycle = AppLifecycleListener(onResume: () => _check());
    _check(prepare: widget.prepare);
  }

  void _sessionChanged() {
    if (!current) setState(() => result = null);
  }

  Future<void> _check({
    bool prepare = false,
    bool advance = false,
    String? replacement,
  }) async {
    if (!current || busy) return;
    final previous = result;
    final bill = widget.bill;
    final service = widget.service;
    bool valid() =>
        current &&
        widget.bill.id == bill.id &&
        widget.bill.orderVersion == bill.orderVersion &&
        widget.bill.totalCustomerPay == bill.totalCustomerPay &&
        widget.service == service;
    expiry?.cancel();
    setState(() {
      busy = true;
      result = null;
    });
    try {
      if (replacement != null) {
        final next = await api.replaceOrderPayment(
          previous!,
          replacement,
          current: valid,
        );
        if (!valid()) return;
        // The parent keys its panel by bill version and will check the new
        // version on mount. Do not race that check for the same order lock.
        if (widget.onBillChanged != null) {
          widget.onBillChanged!(next);
          return;
        }
      }
      final checked = await api.checkOrderPayment(
        bill.id,
        service,
        prepareFor: prepare ? previous?.order ?? bill : null,
        current: valid,
      );
      if (!valid()) return;
      setState(() => result = checked);
      if (replacement == null &&
          checked.order.orderVersion > bill.orderVersion) {
        widget.onBillChanged?.call(checked.order);
      }
      final left = checked.remaining;
      if (left != null) {
        expiry = Timer(left, () {
          if (valid()) {
            setState(() => result = PaymentCheck(checked.order, 'EXPIRED'));
          }
        });
      }
      if (advance && checked.forwarded) widget.onContinue?.call(checked.order);
    } catch (_) {
      if (valid()) setState(() => result = null);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    expiry?.cancel();
    lifecycle.dispose();
    api.privateMediaContext.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!current) return const Text('Sesi pembayaran tidak tersedia.');
    final r = result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Simulasi QA • tidak dapat digunakan untuk pembayaran.'),
        Text(
          r?.message ??
              (busy
                  ? 'Memeriksa tagihan…'
                  : 'Gagal memverifikasi pembayaran. Jangan bayar lagi.'),
        ),
        if (r?.reference != null) ...[
          Text('Referensi simulasi: ${r!.reference}'),
          Text(
            'Nominal dasar: Rp ${r.order.totalCustomerPay} • Kode unik: ${r.uniqueCode}',
          ),
          Text('Total simulasi: Rp ${r.payable}'),
        ],
        TextButton(
          key: const ValueKey('btn_check_qris_status'),
          onPressed: busy ? null : () => _check(),
          child: const Text('Cek status pembayaran'),
        ),
        if (r?.expiredAttemptId != null) ...[
          TextButton(
            onPressed: () => _check(replacement: 'QRIS'),
            child: const Text('Ganti QRIS kedaluwarsa'),
          ),
          if (widget.service == 'RIDE_MOTOR' || widget.service == 'RIDE_MOBIL')
            TextButton(
              onPressed: () => _check(replacement: 'CASH'),
              child: const Text('Ganti ke tunai'),
            ),
        ],
        if (r?.status == 'NOT_AVAILABLE')
          TextButton(
            onPressed: () => _check(prepare: true),
            child: const Text('Siapkan simulasi'),
          ),
        if (r?.forwarded == true && widget.onContinue != null)
          TextButton(
            onPressed: () => _check(advance: true),
            child: const Text('Lanjutkan pesanan'),
          ),
      ],
    );
  }
}
