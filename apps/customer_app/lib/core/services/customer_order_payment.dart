part of 'customer_api_service.dart';

/// Only values that can be displayed in the non-transferable QA simulator.
/// Provider images, payloads, URLs and merchant data never enter this model.
class PaymentCheck {
  final CustomerOrder order;
  final String status;
  final String? reference;
  final int? uniqueCode;
  final int? payable;
  final Duration? remaining;
  final Object? expiredAttemptId;
  const PaymentCheck(
    this.order,
    this.status, {
    this.reference,
    this.uniqueCode,
    this.payable,
    this.remaining,
    this.expiredAttemptId,
  });

  // Tracking a cash Ride does not imply that its fare has been settled.
  bool get forwarded =>
      ((order.paymentMethod == 'QRIS' && order.paymentStatus == 'PAID') ||
          (order.paymentMethod == 'CASH' &&
              const {
                'RIDE_MOTOR',
                'RIDE_MOBIL',
              }.contains(order.serviceType))) &&
      const {
        'WAITING_STORE_CONFIRM',
        'SEARCHING_DRIVER',
        'DRIVER_ASSIGNED',
        'DRIVER_AT_PICKUP',
        'IN_TRANSIT',
        'DELIVERED',
      }.contains(order.status);

  String get message => switch (status) {
    'ZERO' => 'Total Rp 0. Tidak perlu pembayaran.',
    'PAID' =>
      forwarded
          ? 'Pembayaran tercatat.'
          : 'Pembayaran tercatat; pesanan belum diteruskan. Jangan bayar lagi.',
    'CASH' => 'Metode pembayaran tunai. Status lunas muncul setelah pembayaran dikonfirmasi.',
    'RECEIVED' =>
      'Pembayaran diterima, belum dikonfirmasi lunas. Jangan bayar lagi.',
    'DISABLED' => 'Pembayaran belum tersedia. Cek status di Aktivitas.',
    'PENDING' => 'Menunggu konfirmasi pembayaran.',
    'EXPIRED' => 'Percobaan pembayaran kedaluwarsa.',
    'REVIEW' => 'Pembayaran sedang ditinjau. Jangan bayar lagi.',
    'NOT_AVAILABLE' => 'Belum ada percobaan pembayaran.',
    'ENDED' => 'Pesanan sudah berakhir. Pembatalan bukan bukti refund.',
    _ => 'Status pembayaran belum dapat dipastikan. Jangan bayar lagi.',
  };
}

extension CustomerOrderPayment on CustomerApiService {
  Future<PaymentCheck> checkOrderPayment(
    String id,
    String service, {
    CustomerOrder? prepareFor,
    required bool Function() current,
  }) async {
    final session = _orders;
    final invalid = CustomerApiException(
      'Tagihan tidak dapat diverifikasi. Periksa kembali di Aktivitas.',
    );
    if (!CustomerEnvironment.qa ||
        !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) ||
        !const {'FLEX_FOOD', 'RIDE_MOTOR', 'RIDE_MOBIL'}.contains(service) ||
        !current() ||
        !session._mutating.add(id)) {
      throw invalid;
    }
    try {
      final order = await session.detail(id, requireFresh: true);
      void guard() {
        session._guard();
        final latest = session._latest[id];
        if (!current() ||
            latest == null ||
            _OrderSession._paymentSnapshot(latest) !=
                _OrderSession._paymentSnapshot(order)) {
          throw invalid;
        }
      }

      guard();
      if (order.customerId != session.owner ||
          order.orderCode.trim().isEmpty ||
          order.serviceType != service ||
          order.orderVersion <= 0 ||
          order.status.isEmpty ||
          order.paymentStatus.isEmpty ||
          !order.hasCustomerTotal ||
          order.totalCustomerPay < 0) {
        throw invalid;
      }
      if (order.totalCustomerPay == 0) {
        return PaymentCheck(
          order,
          order.paymentOutcome == 'ZERO_DUE' ? 'ZERO' : 'UNKNOWN',
        );
      }
      if (order.isTerminal) return PaymentCheck(order, 'ENDED');
      if (order.paymentMethod == 'CASH' && service != 'FLEX_FOOD') {
        return PaymentCheck(order, 'CASH');
      }
      if (order.paymentMethod != 'QRIS') throw invalid;
      if (const {'RECEIVED', 'REVIEW'}.contains(order.paymentStatus)) {
        return PaymentCheck(order, order.paymentStatus);
      }
      final eligible =
          order.status == 'CREATED' &&
          const {'UNPAID', 'PENDING'}.contains(order.paymentStatus);
      final path = '/v1/orders/$id/payment';
      final clock = Stopwatch()..start();
      var finance = false;
      var data = await _requestJson(
        'GET',
        path,
        onFinance: (ok) => finance = ok,
      );
      guard();
      Map<String, dynamic> payload() {
        final raw = data['payment'];
        if (raw is Map<String, dynamic>) return raw;
        if (raw == null && data['status'] is String) return data;
        throw invalid;
      }

      var p = payload();
      final identity = {
        'order_id': id,
        'order_code': order.orderCode,
        'user_id': session.owner,
        'service_type': service,
        'order_version': order.orderVersion,
        'payment_method': 'QRIS',
        'environment': CustomerEnvironment.name,
        'base_amount': order.totalCustomerPay,
      };
      void validateProvided() {
        if (identity.entries.any(
              (e) => p.containsKey(e.key) && p[e.key] != e.value,
            ) ||
            p.containsKey('simulated') && p['simulated'] != true) {
          throw invalid;
        }
      }

      validateProvided();
      final bill = (id, order.orderVersion);
      if (p['status'] == 'NOT_AVAILABLE') {
        if (p['id'] != null ||
            p['reference_id'] != null ||
            session._attempts.containsKey(bill)) {
          throw invalid;
        }
        if (eligible && !finance) return PaymentCheck(order, 'DISABLED');
        if (!eligible || prepareFor == null) {
          return PaymentCheck(order, eligible ? 'NOT_AVAILABLE' : 'UNKNOWN');
        }
        if (prepareFor.id != id ||
            prepareFor.orderVersion != order.orderVersion ||
            !prepareFor.hasCustomerTotal ||
            prepareFor.totalCustomerPay != order.totalCustomerPay ||
            (prepareFor.orderCode.isNotEmpty &&
                prepareFor.orderCode != order.orderCode)) {
          throw invalid;
        }
        clock.reset();
        data = await _requestJson(
          'POST',
          path,
          requireFinance: true,
          beforeSend: guard,
          body: {
            'order_version': order.orderVersion,
            'base_amount': order.totalCustomerPay,
            // One intent per immutable bill, including after restart or a lost response.
            'idempotency_key':
                'qa:$id:${order.orderVersion}:${order.totalCustomerPay}',
          },
        );
        guard();
        p = payload();
        validateProvided();
      }
      Future<PaymentCheck> reconcilePaid() async {
        // Settlement can commit between reading the order and its payment.
        // A payment response alone never authorizes advancing the order.
        try {
          final latest = await session.detail(id, requireFresh: true);
          if (!current()) throw invalid;
          if (latest.orderVersion > order.orderVersion &&
              latest.customerId == session.owner &&
              latest.orderCode == order.orderCode &&
              latest.serviceType == service &&
              latest.paymentMethod == 'QRIS' &&
              latest.hasCustomerTotal &&
              latest.totalCustomerPay == order.totalCustomerPay &&
              latest.paymentStatus == 'PAID') {
            return PaymentCheck(latest, latest.isTerminal ? 'ENDED' : 'PAID');
          }
        } catch (_) {
          session._guard();
          if (!current()) throw invalid;
        }
        return PaymentCheck(order, 'REVIEW');
      }

      final status = p['status'];
      if (const {
            'UNKNOWN',
            'REVIEW',
            'RECEIVED',
            'EXPIRED',
            'PAID',
            'ENDED',
          }.contains(status) &&
          p['id'] == null &&
          p['reference_id'] == null) {
        if (status == 'PAID' && order.paymentStatus != 'PAID') {
          return await reconcilePaid();
        }
        return PaymentCheck(order, status as String);
      }
      final attempt = p['id'];
      final ref = p['reference_id'];
      final unique = p['unique_code'];
      final payable = p['payable_amount'];
      DateTime? utc(Object? value) =>
          value is String && RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)
          ? DateTime.tryParse(value)?.toUtc()
          : null;
      final server = utc(p['server_time']);
      final expires = utc(p['expires_at']);
      if (identity.entries.any((e) => p[e.key] != e.value) ||
          p['order_version'] is! int ||
          p['base_amount'] is! int ||
          p['simulated'] != true ||
          !(attempt is String && attempt.trim().isNotEmpty ||
              attempt is int && attempt > 0) ||
          ref is! String ||
          ref.trim().isEmpty ||
          unique is! int ||
          unique < 0 ||
          payable is! int ||
          payable < order.totalCustomerPay ||
          payable - order.totalCustomerPay != unique ||
          server == null ||
          expires == null) {
        throw invalid;
      }
      final signature = (attempt, ref, unique, payable, expires);
      if (session._attempts.putIfAbsent(bill, () => signature) != signature) {
        throw invalid;
      }
      // A local countdown can hide an old reference, but only the server can
      // declare an identified attempt unchargeable.
      if (status == 'EXPIRED' &&
          (eligible ||
              (order.status == 'CREATED' &&
                  order.paymentStatus == 'EXPIRED'))) {
        return PaymentCheck(
          order,
          finance ? 'EXPIRED' : 'DISABLED',
          expiredAttemptId: finance ? attempt : null,
        );
      }
      if (status == 'PAID' && order.paymentStatus != 'PAID') {
        return await reconcilePaid();
      }
      final left = expires.difference(server) - clock.elapsed;
      if (status != 'PENDING' || !eligible || left <= Duration.zero) {
        return PaymentCheck(
          order,
          status == 'PENDING' && left <= Duration.zero
              ? 'EXPIRED'
              : const {'PAID', 'REVIEW', 'RECEIVED', 'EXPIRED'}.contains(status)
              ? status as String
              : 'UNKNOWN',
        );
      }
      return PaymentCheck(
        order,
        'PENDING',
        reference: ref,
        uniqueCode: unique,
        payable: payable,
        remaining: left,
      );
    } finally {
      session._mutating.remove(id);
    }
  }

  Future<CustomerOrder> replaceOrderPayment(
    PaymentCheck expired,
    String paymentMethod, {
    required bool Function() current,
  }) async {
    final session = _orders;
    final bill = expired.order;
    final id = bill.id;
    final attempt = expired.expiredAttemptId;
    final uncertain = CustomerApiException(
      'Perubahan belum terkonfirmasi. Cek status pesanan ini. Jangan bayar lagi.',
    );
    _checkNewPayment(bill.serviceType, paymentMethod, null);
    if (expired.status != 'EXPIRED' ||
        attempt == null ||
        bill.paymentMethod != 'QRIS' ||
        bill.customerId != session.owner ||
        !bill.hasCustomerTotal ||
        bill.totalCustomerPay <= 0) {
      throw uncertain;
    }
    // Recheck after the user chooses: a late receipt or a new version wins.
    final fresh = await checkOrderPayment(
      id,
      bill.serviceType,
      current: current,
    );
    void guard() {
      session._guard();
      if (!current() ||
          !identical(session._latest[id], fresh.order) ||
          fresh.expiredAttemptId != attempt ||
          fresh.order.orderCode != bill.orderCode ||
          fresh.order.orderVersion != bill.orderVersion ||
          fresh.order.totalCustomerPay != bill.totalCustomerPay) {
        throw uncertain;
      }
    }

    guard();
    if (!session._mutating.add(id)) throw uncertain;
    try {
      int? acknowledgedVersion;
      try {
        final ack = await _requestJson(
          'POST',
          '/v1/orders/$id/payment-replacement',
          requireFinance: true,
          expectedStatus: 200,
          beforeSend: guard,
          body: {
            'order_version': bill.orderVersion,
            'base_amount': bill.totalCustomerPay,
            'attempt_id': attempt,
            'payment_method': paymentMethod,
          },
        );
        final version = ack['order_version'];
        if (ack['order_id'] == id &&
            ack['payment_method'] == paymentMethod &&
            version is int &&
            version > bill.orderVersion &&
            ack['status'] is String &&
            (ack['status'] as String).isNotEmpty) {
          acknowledgedVersion = version;
        }
      } on CustomerApiException {
        session._guard();
      }
      // A lost/malformed acknowledgement or 409/503 may follow a commit.
      // Only a fresh read of the original ID can establish the new bill.
      final next = await session.detail(id, requireFresh: true);
      if (!current() ||
          next.customerId != session.owner ||
          next.serviceType != bill.serviceType ||
          next.orderCode != bill.orderCode ||
          next.orderVersion < (acknowledgedVersion ?? bill.orderVersion + 1) ||
          !next.hasCustomerTotal ||
          next.totalCustomerPay != bill.totalCustomerPay ||
          next.paymentMethod != paymentMethod ||
          next.status.isEmpty) {
        throw uncertain;
      }
      return next;
    } finally {
      session._mutating.remove(id);
    }
  }
}
