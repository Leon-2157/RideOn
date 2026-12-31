part of 'customer_api_service.dart';

extension CustomerApiOrdersExt on CustomerApiService {
  Future<List<Map<String, dynamic>>> storeVouchers(
    String id, {
    int subtotal = 0,
  }) async {
    if (id.trim().isEmpty) return [];
    final data = await _requestJson(
      'GET',
      '/v1/store-vouchers?store_id=${Uri.encodeQueryComponent(id)}&subtotal=$subtotal',
    );
    return (data['vouchers'] as List).cast<Map<String, dynamic>>();
  }

  Future<OrderEstimate> estimateOrder({
    required String serviceType,
    String vehicleType = 'MOTOR',
    String? storeId,
    double pickupLat = 0,
    double pickupLng = 0,
    double dropoffLat = 0,
    double dropoffLng = 0,
    int itemsSubtotal = 0,
    int talanganEstAmount = 0,
    int extraStops = 0,
    List<String> storeVoucherIds = const [],
    List<CustomerOrderItem> items = const [],
    String? promoCode,
  }) async {
    final body = <String, dynamic>{
      'service_type': serviceType,
      'vehicle_type': vehicleType,
      'pickup_lat': pickupLat,
      'pickup_lng': pickupLng,
      'dropoff_lat': dropoffLat,
      'dropoff_lng': dropoffLng,
      'items_subtotal': itemsSubtotal,
      if (storeVoucherIds.isNotEmpty) 'store_voucher_ids': storeVoucherIds,
      if (items.isNotEmpty) 'items': items.map((e) => e.toJson()).toList(),
      'talangan_est_amount': talanganEstAmount,
      if (storeId != null && storeId.isNotEmpty) 'store_id': storeId,
      if (extraStops > 0) 'extra_stops': extraStops,
    };
    if (promoCode != null && promoCode.isNotEmpty) {
      body['promo_code'] = promoCode;
    }
    final data = await _requestJson('POST', '/v1/orders/estimate', body: body);
    return OrderEstimate.fromJson(data);
  }

  Future<CustomerOrder> createOrder({
    required String serviceType,
    String vehicleType = 'MOTOR',
    String paymentMethod = 'CASH',
    String? bankCode,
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
    List<CustomerOrderItem> items = const [],
    List<String> storeVoucherIds = const [],
    String? promoCode,
    int? expectedDiscount,
    String? notes,
  }) async {
    await getToken();
    final body = <String, dynamic>{
      'service_type': serviceType,
      'vehicle_type': vehicleType,
      'expected_discount': ?expectedDiscount,
      'payment_method': paymentMethod,
      'pickup_address': pickupAddress,
      'dropoff_address': dropoffAddress,
      'pickup_lat': pickupLat,
      'pickup_lng': pickupLng,
      'dropoff_lat': dropoffLat,
      'dropoff_lng': dropoffLng,
      'items_subtotal': itemsSubtotal,
      if (storeVoucherIds.isNotEmpty) 'store_voucher_ids': storeVoucherIds,
      'talangan_est_amount': talanganEstAmount,
      if (extraStops > 0) 'extra_stops': extraStops,
      'items': items.map((e) => e.toJson()).toList(),
    };
    if (_userId != null && _userId!.isNotEmpty) body['customer_id'] = _userId;
    if (storeId != null && storeId.isNotEmpty) body['store_id'] = storeId;
    if (promoCode != null && promoCode.isNotEmpty) {
      body['promo_code'] = promoCode;
    }
    if (bankCode != null && bankCode.trim().isNotEmpty) {
      body['bank_code'] = bankCode.trim().toLowerCase();
    }
    if (notes != null && notes.isNotEmpty) body['notes'] = notes;

    final data = await _requestJson('POST', '/v1/orders', body: body);
    final map = data['order'] is Map
        ? Map<String, dynamic>.from(data['order'] as Map)
        : Map<String, dynamic>.from(data);
    if (map['qris'] == null && data['qris'] != null) {
      map['qris'] = data['qris'];
    }
    return CustomerOrder.fromJson(map);
  }

  Future<List<OrderChatMessage>> getOrderMessages(String orderId) async {
    final data = await _requestJson('GET', '/v1/orders/$orderId/messages');
    final list = data['messages'] as List? ?? const [];
    return list
        .whereType<Map>()
        .map((e) => OrderChatMessage.fromMap(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<OrderChatMessage> sendOrderMessage({
    required String orderId,
    required String message,
    String? senderName,
  }) async {
    await getToken();
    final name = (senderName != null && senderName.trim().isNotEmpty)
        ? senderName.trim()
        : (_userName ?? 'Customer');
    final data = await _requestJson(
      'POST',
      '/v1/orders/$orderId/messages',
      body: {
        'sender_id': _userId ?? '',
        'sender_role': 'CUSTOMER',
        'sender_name': name,
        'message': message.trim(),
      },
    );
    final rawMsg = data['message'] is Map
        ? Map<String, dynamic>.from(data['message'] as Map)
        : data;
    return OrderChatMessage.fromMap({
      'id': rawMsg['id'] ?? '',
      'order_id': orderId,
      'sender_id': _userId ?? '',
      'sender_role': 'CUSTOMER',
      'sender_name': name,
      'message': rawMsg['message'] ?? message.trim(),
      'created_at': rawMsg['created_at'] ?? DateTime.now().toIso8601String(),
    });
  }

  Future<List<CustomerOrder>> getMyOrders() async {
    await getToken();
    if (!hasSession) return const [];
    final uid = _userId ?? '';
    final path =
        uid.isNotEmpty ? '/v1/orders?customer_id=$uid' : '/v1/orders';
    final data = await _requestJson('GET', path);
    final raw = data['orders'] as List? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(CustomerOrder.fromJson)
        .toList();
  }

  Future<CustomerOrder> getOrder(String orderId) async {
    final data = await _requestJson('GET', '/v1/orders/$orderId');
    final map = data['order'] as Map<String, dynamic>? ?? data;
    return CustomerOrder.fromJson(map);
  }

  Future<void> cancelOrder(
    String orderId, {
    String reason = 'Dibatalkan oleh pelanggan',
    bool onlyIfUnassigned = false,
  }) async {
    await getToken();
    await _requestJson(
      'PATCH',
      '/v1/orders/$orderId/status',
      body: {
        'status': 'CANCELLED',
        'cancel_reason': reason,
        if (onlyIfUnassigned) 'only_if_unassigned': true,
      },
    );
  }

  Future<void> completeOrder(String orderId) async {
    await getToken();
    await _requestJson('POST', '/v1/orders/$orderId/complete');
  }

  Future<void> sendCallRing(
    String orderId, {
    String action = 'RING',
  }) async {
    if (!hasSession || orderId.isEmpty) return;
    try {
      await _requestJson(
        'POST',
        '/v1/orders/$orderId/call-ring',
        body: {'action': action},
      );
    } catch (_) {}
  }

  Future<void> submitRating(
    String orderId, {
    int? driverScore,
    int? storeScore,
    String comment = '',
    String publicFoodReview = '',
  }) async {
    await getToken();
    final body = <String, dynamic>{'comment': comment};
    if (_userId != null && _userId!.isNotEmpty) body['customer_id'] = _userId;
    if (publicFoodReview.trim().isNotEmpty) {
      body['public_food_review'] = publicFoodReview.trim();
    }
    if (driverScore != null) body['driver_score'] = driverScore;
    if (storeScore != null) body['store_score'] = storeScore;
    await _requestJson('POST', '/v1/orders/$orderId/rating', body: body);
  }

  Future<QrisPaymentResult> generateOrderQris({
    required String orderId,
    required int baseAmount,
    String channel = 'QRIS',
    String? bankCode,
  }) async {
    await getToken();
    final body = <String, dynamic>{
      'purpose': 'ORDER_PAYMENT',
      'channel': channel,
      'order_id': orderId,
      'base_amount': baseAmount,
      'amount': baseAmount,
    };
    if (bankCode != null && bankCode.trim().isNotEmpty) {
      body['bank_code'] = bankCode.trim().toLowerCase();
    }
    if (_userId != null && _userId!.isNotEmpty) body['user_id'] = _userId;
    final data = await _requestJson('POST', '/pay/qris/generate', body: body);
    return QrisPaymentResult.fromJson(data);
  }

  Future<Map<String, dynamic>> payOrderWithWallet({
    required String orderId,
    required int amount,
  }) async {
    await getToken();
    return _requestJson(
      'POST',
      '/v1/orders/$orderId/pay-wallet',
      body: {'amount': amount},
    );
  }

  Future<QrisPaymentResult> getQrisStatus(String referenceId) async {
    final data = await _requestJson('GET', '/pay/qris/$referenceId/status');
    return QrisPaymentResult.fromJson(data);
  }

  Future<Map<String, dynamic>> getCustomerWallet() async {
    await getToken();
    final uid = _userId ?? '';
    if (uid.isEmpty) {
      return {'balance': 0, 'transactions': const []};
    }
    return _requestJson('GET', '/v1/wallets/CUSTOMER/$uid');
  }

  Future<QrisPaymentResult> generateCustomerTopUpQris({
    required int baseAmount,
    String channel = 'QRIS',
    String? bankCode,
  }) async {
    await getToken();
    final body = <String, dynamic>{
      'purpose': 'CUSTOMER_TOPUP',
      'channel': channel,
      'base_amount': baseAmount,
      'amount': baseAmount,
    };
    if (bankCode != null && bankCode.trim().isNotEmpty) {
      body['bank_code'] = bankCode.trim().toLowerCase();
    }
    if (_userId != null && _userId!.isNotEmpty) body['user_id'] = _userId;
    final data = await _requestJson('POST', '/pay/qris/generate', body: body);
    return QrisPaymentResult.fromJson(data);
  }

  Future<Map<String, dynamic>> requestCustomerWithdrawal({
    required int amount,
    required String bankName,
    required String accountNumber,
    required String accountHolder,
  }) async {
    await getToken();
    final uid = _userId ?? '';
    return _requestJson(
      'POST',
      '/v1/withdrawals',
      body: {
        'owner_type': 'CUSTOMER',
        'owner_id': uid,
        'requester_user_id': uid,
        'amount': amount,
        'bank_name': bankName,
        'bank_account_number': accountNumber,
        'bank_account_holder': accountHolder,
      },
    );
  }

  Future<String> aiChat({
    required String sessionId,
    required String message,
    String? systemPrompt,
  }) async {
    final body = <String, dynamic>{
      'session_id': sessionId,
      'app_role': 'CUSTOMER',
      'message': message,
    };
    if (_userId != null && _userId!.isNotEmpty) body['user_id'] = _userId;
    if (systemPrompt != null && systemPrompt.isNotEmpty) {
      body['system_prompt'] = systemPrompt;
    }
    final data = await _requestJson('POST', '/ai/chat', body: body);
    return (data['reply'] ?? data['message'] ?? data['content'] ?? '')
        .toString();
  }

  Future<Map<String, dynamic>> createSupportTicket({
    String? orderId,
    required String subject,
    required String bodyText,
  }) {
    final body = <String, dynamic>{
      'channel': 'IN_APP',
      'subject': subject,
      'body': bodyText,
    };
    if (_userId != null && _userId!.isNotEmpty) body['user_id'] = _userId;
    if (orderId != null && orderId.isNotEmpty) body['order_id'] = orderId;
    return _requestJson('POST', '/v1/support-tickets', body: body);
  }
}
