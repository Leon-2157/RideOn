part of 'customer_api_service.dart';

extension CustomerApiOrdersExt on CustomerApiService {
  _OrderSession get _orders {
    if (!hasSession) {
      throw CustomerApiException('Masuk untuk mengakses pesanan');
    }
    return _orderSession ??= _OrderSession(this, _generation, _userId!);
  }

  ValueListenable<CustomerOrder?> get activeOrder => _activeOrder;

  CustomerOrder? latestOrder(String orderId) => _orderSession?._latest[orderId];

  Future<CustomerOrder?> recoverActiveOrder() async {
    // Register startup recovery before a submit in the same event turn.
    if (hasSession) return _orders.recover();
    final generation = _generation;
    await getToken();
    _guard(generation);
    return hasSession ? _orders.recover() : null;
  }

  void _attachShopping(
    Map<String, dynamic> body,
    List<ShoppingLocation> stops,
    List<CustomerOrderItem> items,
  ) {
    if (stops.isEmpty ||
        stops.length > 3 ||
        stops.any((s) => !s.valid) ||
        body['vehicle_type'] != 'MOTOR' ||
        body['pickup_lat'] != stops.first.lat ||
        body['pickup_lng'] != stops.first.lng ||
        (body.containsKey('pickup_address') &&
            body['pickup_address'] != stops.first.name) ||
        !OrderLocation.validPoint(body['dropoff_lat'], body['dropoff_lng']) ||
        (body['extra_stops'] ?? 0) != stops.length - 1 ||
        items.any(
          (i) =>
              i.itemName.trim().isEmpty ||
              i.unit.trim().isEmpty ||
              i.menuId.isNotEmpty ||
              i.qty <= 0 ||
              i.unitPrice < 0 ||
              (i.locationIndex ?? -1) < 0 ||
              i.locationIndex! >= stops.length,
        ) ||
        items.map((i) => i.locationIndex).toSet().length != stops.length ||
        items.fold<int>(0, (sum, i) => sum + i.qty * i.unitPrice) !=
            body['talangan_est_amount']) {
      throw CustomerApiException(
        'Periksa lokasi, pin, satuan dan harga belanja.',
      );
    }
    body.addAll({
      'pickup_address': stops.first.name,
      'shopping_locations': stops.map((s) => s.toJson()).toList(),
      'extra_stops': stops.length - 1,
      'items': items.map((i) => i.toJson()).toList(),
    });
  }

  bool canApproveReceipt(CustomerOrder order) {
    final seen = <Uri>{};
    bool proof(int? amount, String url) {
      if (url.isEmpty) return amount == 0;
      final uri = resolvePrivateMediaUri(url);
      return uri != null && seen.add(uri);
    }

    return order.canApproveReceipt &&
        order.receipts.every(
          (r) =>
              proof(r.actualAmount, r.receiptPhotoUrl) &&
              proof(r.parkingFee, r.parkingPhotoUrl),
        );
  }

  Future<CustomerOrder> approveReceipt(CustomerOrder order) =>
      _orders.reviewReceipt(order, _ReceiptAction.approve);

  Future<CustomerOrder> rejectReceipt(CustomerOrder order) =>
      _orders.reviewReceipt(order, _ReceiptAction.reject);

  Future<void> escalateReceipt(CustomerOrder order) async {
    await _orders.reviewReceipt(order, _ReceiptAction.escalate);
  }

  void _checkNewPayment(String service, String method, String? promoCode) {
    if (!CustomerEnvironment.qa) {
      throw CustomerApiException(
        'Pesanan baru belum tersedia. Buka Aktivitas untuk melihat pesanan sebelumnya.',
      );
    }
    if (promoCode != null && promoCode.isNotEmpty) {
      throw CustomerApiException('Promo belum tersedia untuk pesanan baru.');
    }
    final supported = switch (service) {
      'RIDE_MOTOR' || 'RIDE_MOBIL' => method == 'CASH' || method == 'QRIS',
      'FLEX_FOOD' => method == 'QRIS',
      'FLEX_SEND' => method == 'CASH',
      _ => false,
    };
    if (!supported) {
      throw CustomerApiException(
        'Metode pembayaran tidak tersedia untuk layanan ini.',
      );
    }
  }

  Future<OrderEstimate> estimateOrder({
    List<ShoppingLocation> shoppingLocations = const [],
    List<CustomerOrderItem> items = const [],
    required String serviceType,
    required String paymentMethod,
    String vehicleType = 'MOTOR',
    String? storeId,
    double pickupLat = 0,
    double pickupLng = 0,
    double dropoffLat = 0,
    double dropoffLng = 0,
    int itemsSubtotal = 0,
    int talanganEstAmount = 0,
    int extraStops = 0,
    String? promoCode,
  }) async {
    _checkNewPayment(serviceType, paymentMethod, promoCode);
    final body = <String, dynamic>{
      'service_type': serviceType,
      'vehicle_type': vehicleType,
      'payment_method': paymentMethod,
      'pickup_lat': pickupLat,
      'pickup_lng': pickupLng,
      'dropoff_lat': dropoffLat,
      'dropoff_lng': dropoffLng,
      'items_subtotal': itemsSubtotal,
      'talangan_est_amount': talanganEstAmount,
      if (storeId != null && storeId.isNotEmpty) 'store_id': storeId,
      if (extraStops > 0) 'extra_stops': extraStops,
    };
    if (serviceType == 'FLEX_SEND') {
      _attachShopping(body, shoppingLocations, items);
    }
    final data = await _requestJson(
      'POST',
      '/v1/orders/estimate',
      body: body,
      requireFinance: true,
    );
    if (data.containsKey('payment_method') &&
        data['payment_method'] != paymentMethod) {
      throw CustomerApiException('Metode pembayaran pada tarif tidak sesuai.');
    }
    if ((data['discount_amount'] ?? 0) != 0 ||
        (data['promo_applied'] ?? false) != false ||
        (data['promo_code'] ?? '') != '' ||
        data['total_customer_pay'] is! int ||
        data['total_customer_pay'] <= 0) {
      throw CustomerApiException(
        'Tarif harus positif dan tanpa promo atau diskon.',
      );
    }
    return OrderEstimate.fromJson(data);
  }

  Future<CustomerOrder> createOrder({
    required String serviceType,
    String vehicleType = 'MOTOR',
    required String paymentMethod,
    String? storeId,
    required String pickupAddress,
    required String dropoffAddress,
    double pickupLat = 0,
    double pickupLng = 0,
    double dropoffLat = 0,
    double dropoffLng = 0,
    int itemsSubtotal = 0,
    int talanganEstAmount = 0,
    int extraStops = 0,
    required int expectedTotal,
    List<ShoppingLocation> shoppingLocations = const [],
    List<CustomerOrderItem> items = const [],
    String? promoCode,
    String? notes,
  }) async {
    if (!hasSession) {
      throw CustomerApiException('Masuk sebelum membuat pesanan');
    }
    _checkNewPayment(serviceType, paymentMethod, promoCode);
    if (expectedTotal <= 0) {
      throw CustomerApiException('Periksa kembali total tagihan pesanan.');
    }
    if (serviceType == 'FLEX_FOOD') {
      final validId = RegExp(r'^[a-zA-Z0-9_-]+$');
      if (!validId.hasMatch(storeId ?? '') ||
          items.isEmpty ||
          items.any(
            (item) =>
                !validId.hasMatch(item.menuId) ||
                item.itemName.trim().isEmpty ||
                item.qty < 1 ||
                item.unitPrice < 1,
          ) ||
          items.fold<int>(0, (sum, item) => sum + item.unitPrice * item.qty) !=
              itemsSubtotal) {
        throw CustomerApiException(
          'Periksa restoran, menu, jumlah dan harga pesanan.',
        );
      }
    }
    final body = <String, dynamic>{
      'service_type': serviceType,
      'vehicle_type': vehicleType,
      'payment_method': paymentMethod,
      'pickup_address': pickupAddress,
      'dropoff_address': dropoffAddress,
      'pickup_lat': pickupLat,
      'pickup_lng': pickupLng,
      'dropoff_lat': dropoffLat,
      'dropoff_lng': dropoffLng,
      'items_subtotal': itemsSubtotal,
      'talangan_est_amount': talanganEstAmount,
      if (extraStops > 0) 'extra_stops': extraStops,
      'expected_total': expectedTotal,
      'items': items.map((e) => e.toJson()).toList(),
    };
    if (_userId != null && _userId!.isNotEmpty) body['customer_id'] = _userId;
    if (storeId != null && storeId.isNotEmpty) body['store_id'] = storeId;
    if (notes != null && notes.isNotEmpty) body['notes'] = notes;

    if (serviceType == 'FLEX_SEND') {
      if (dropoffAddress.trim().isEmpty) {
        throw CustomerApiException(
          'Periksa alamat, tarif dan metode tunai FlexSend.',
        );
      }
      _attachShopping(body, shoppingLocations, items);
    }
    return _orders.create(body);
  }

  Future<OrderChatHistory> getOrderChat(String orderId) async {
    if (!hasSession) throw CustomerApiException('Masuk untuk mengakses chat');
    final owner = _userId;
    final data = await _requestJson(
      'GET',
      '/v1/orders/${Uri.encodeComponent(orderId)}/messages',
    );
    final history = OrderChatHistory.fromMap(data);
    if (history.orderId != orderId || history.customerId != owner) {
      throw CustomerApiException('Riwayat chat bukan milik sesi ini');
    }
    return history;
  }

  Future<List<OrderChatMessage>> getOrderMessages(String orderId) async =>
      (await getOrderChat(orderId)).messages;

  Future<OrderChatMessage> sendOrderMessage({
    required String orderId,
    required String driverId,
    required String clientMessageId,
    required String message,
  }) async {
    if (!hasSession) throw CustomerApiException('Masuk untuk mengakses chat');
    final owner = _userId;
    final text = message.trim();
    final data = await _requestJson(
      'POST',
      '/v1/orders/${Uri.encodeComponent(orderId)}/messages',
      body: {
        'client_message_id': clientMessageId,
        'driver_id': driverId,
        'message': text,
      },
    );
    final saved = OrderChatMessage.fromMap(
      data['message'] as Map<String, dynamic>,
    );
    if (saved.orderId != orderId ||
        saved.driverId != driverId ||
        saved.clientMessageId != clientMessageId ||
        saved.senderId != owner ||
        !saved.isFromCustomer ||
        saved.message != text) {
      throw CustomerApiException('Pesan belum terkonfirmasi');
    }
    return saved;
  }

  Future<List<CustomerOrder>> getMyOrders() async {
    final generation = _generation;
    await getToken();
    _guard(generation);
    if (!hasSession) return const [];
    return _orders.list();
  }

  Future<CustomerOrder> getOrder(String orderId) async {
    final generation = _generation;
    await getToken();
    _guard(generation);
    return _orders.detail(orderId);
  }

  Future<void> cancelOrder(
    String orderId, {
    String reason = 'Dibatalkan oleh pelanggan',
  }) async {
    final generation = _generation;
    await getToken();
    _guard(generation);
    await _orders.cancel(orderId, reason);
  }

  Future<
    ({int driverScore, int storeScore, bool canRateDriver, bool canRateStore})
  >
  submitRating(
    String orderId, {
    int? driverScore,
    int? storeScore,
    String comment = '',
    CustomerOrder? expectedOrder,
    bool Function()? current,
  }) async {
    final generation = _generation;
    final owner = _userId;
    void guard() {
      _guard(generation);
      if (!hasSession ||
          _userId != owner ||
          CustomerApiService.enableLocalFallback ||
          current?.call() == false) {
        throw CustomerApiException(
          'Sesi atau pesanan tidak tersedia untuk rating',
        );
      }
    }

    guard();
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(orderId) ||
        (driverScore == null && storeScore == null) ||
        [driverScore, storeScore].whereType<int>().any((s) => s < 1 || s > 5)) {
      throw CustomerApiException(
        'Pilih nilai antara 1 dan 5 untuk mengirim rating',
      );
    }

    final order = await _orders.detail(orderId, requireFresh: true);
    guard();
    if (order.id != orderId ||
        order.customerId != owner ||
        order.status != 'COMPLETED') {
      throw CustomerApiException('Pesanan ini belum dapat dinilai');
    }
    if (expectedOrder != null &&
        (expectedOrder.id != orderId ||
            expectedOrder.customerId != owner ||
            expectedOrder.status != 'COMPLETED' ||
            expectedOrder.serviceType != order.serviceType ||
            expectedOrder.orderVersion > order.orderVersion ||
            (driverScore != null && expectedOrder.driverId != order.driverId) ||
            (storeScore != null && expectedOrder.storeId != order.storeId))) {
      throw CustomerApiException(
        'Detail pesanan berubah. Periksa kembali rating',
      );
    }

    // A lost acknowledgement may have left these exact scores on the server.
    // Reconcile them without rewriting a saved score or an unselected target.
    final driver = driverScore == order.ratingDriverScore ? null : driverScore;
    final store = storeScore == order.ratingStoreScore ? null : storeScore;
    if ((driver != null && !order.canSubmitDriverRating) ||
        (store != null && !order.canSubmitStoreRating)) {
      throw CustomerApiException('Pilihan rating tidak lagi tersedia');
    }
    if (driver == null && store == null) {
      if (comment.isNotEmpty && comment != order.ratingComment) {
        throw CustomerApiException('Ulasan pesanan sudah tersimpan');
      }
      return (
        driverScore: order.ratingDriverScore,
        storeScore: order.ratingStoreScore,
        canRateDriver: order.canSubmitDriverRating,
        canRateStore: order.canSubmitStoreRating,
      );
    }

    final saved = await _requestJson(
      'POST',
      '/v1/orders/$orderId/rating',
      body: {
        'driver_score': ?driver,
        'store_score': ?store,
        if (comment.isNotEmpty) 'comment': comment,
      },
    );
    guard();
    if (saved['saved'] != true ||
        saved['order_id'] != orderId ||
        !saved.containsKey('rating_driver_score') ||
        !saved.containsKey('rating_store_score') ||
        saved['rating_driver_score'] !=
            (driverScore ??
                (order.ratingDriverScore > 0
                    ? order.ratingDriverScore
                    : null)) ||
        saved['rating_store_score'] !=
            (storeScore ??
                (order.ratingStoreScore > 0 ? order.ratingStoreScore : null))) {
      throw CustomerApiException('Rating belum terkonfirmasi');
    }
    return (
      driverScore: driverScore ?? order.ratingDriverScore,
      storeScore: storeScore ?? order.ratingStoreScore,
      canRateDriver:
          saved['can_rate'] == true && saved['can_rate_driver'] == true,
      canRateStore:
          saved['can_rate'] == true && saved['can_rate_store'] == true,
    );
  }

  Future<String> aiChat({
    required String sessionId,
    required String message,
  }) async {
    if (!hasSession) {
      throw CustomerApiException('Masuk untuk mengakses bantuan');
    }
    final data = await _requestJson(
      'POST',
      '/ai/chat',
      body: {
        'session_id': sessionId,
        'app_role': 'CUSTOMER',
        'real_only': true,
        'message': message,
      },
    );
    final reply = data['reply'];
    if (data['origin'] != 'PROVIDER' ||
        data['simulated'] != false ||
        reply is! String ||
        reply.trim().isEmpty) {
      throw CustomerApiException('Asisten AI tidak tersedia');
    }
    return reply.trim();
  }

  Future<Map<String, dynamic>> createSupportTicket({
    String? orderId,
    required String subject,
    required String bodyText,
  }) async {
    final data = await _ticketRequest(
      'POST',
      body: {
        'subject': subject,
        'body': bodyText,
        if (orderId != null && orderId.isNotEmpty) 'order_id': orderId,
      },
    );
    if (data['id'] is! String || (data['id'] as String).trim().isEmpty) {
      throw CustomerApiException('Nomor tiket belum dikonfirmasi');
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> getSupportTickets() async {
    final data = await _ticketRequest('GET');
    final rows = data['support_tickets'];
    if (rows is! List) throw CustomerApiException('Daftar tiket tidak valid');
    final tickets = rows.cast<Map<String, dynamic>>().toList();
    if (tickets.any(
      (row) =>
          row['user_id'] != cachedUserId ||
          row['channel'] != 'IN_APP' ||
          (row['sender_contact'] != null && row['sender_contact'] != '') ||
          row['id'] is! String ||
          row['body'] is! String ||
          row['status'] is! String ||
          row['admin_reply'] is! String,
    )) {
      throw CustomerApiException('Data tiket tidak valid');
    }
    return tickets;
  }

  Future<Map<String, dynamic>> _ticketRequest(
    String method, {
    Map<String, dynamic>? body,
  }) async {
    if (!hasSession) throw CustomerApiException('Masuk untuk mengakses tiket');
    return _requestJson(method, '/v1/support-tickets', body: body);
  }
}
