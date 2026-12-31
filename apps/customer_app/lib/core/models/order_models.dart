class CustomerOrderItem {
  final String menuId;
  final String storeId;
  final String itemName;
  final int unitPrice;
  final int qty;
  final int subtotal;
  final String notes;

  const CustomerOrderItem({
    this.menuId = '',
    this.storeId = '',
    required this.itemName,
    required this.unitPrice,
    required this.qty,
    this.subtotal = 0,
    this.notes = '',
  });

  int get effectiveSubtotal => subtotal > 0 ? subtotal : unitPrice * qty;

  factory CustomerOrderItem.fromJson(Map<String, dynamic> j) =>
      CustomerOrderItem(
        menuId: (j['menu_id'] ?? '').toString(),
        storeId: (j['store_id'] ?? '').toString(),
        itemName: (j['item_name'] ?? j['name'] ?? '').toString(),
        unitPrice: (j['unit_price'] as num?)?.toInt() ?? 0,
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        subtotal: (j['subtotal'] as num?)?.toInt() ?? 0,
        notes: (j['notes'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'item_name': itemName,
      'unit_price': unitPrice,
      'qty': qty,
      'notes': notes,
    };
    if (menuId.isNotEmpty) map['menu_id'] = menuId;
    if (storeId.isNotEmpty) map['store_id'] = storeId;
    return map;
  }
}

class CustomerOrder {
  final String id;
  final String orderCode;
  final String serviceType;
  final String vehicleType;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final String customerId;
  final String customerName;
  final String driverId;
  final String driverName;
  final String driverPhone;
  final String driverAvatarUrl;
  final String driverPlate;
  final String driverVehicleBrand;
  final double driverRating;
  final String storeId;
  final String storeName;
  final String pickupAddress;
  final double pickupLat;
  final double pickupLng;
  final String dropoffAddress;
  final double dropoffLat;
  final double dropoffLng;
  final double distanceKm;
  final int durationMin;
  final int deliveryFee;
  final int itemsSubtotal;
  final int talanganEstAmount;
  final int talanganActualAmount;
  final int parkingFee;
  final int discountAmount;
  final int appServiceFee;
  final int totalCustomerPay;
  final String promoCode;
  final String notes;
  final int ratingDriverScore;
  final int ratingStoreScore;
  final String ratingComment;
  final String createdAt;
  final List<CustomerOrderItem> items;
  final QrisPaymentResult? qris;

  const CustomerOrder({
    required this.id,
    this.orderCode = '',
    required this.serviceType,
    this.vehicleType = 'MOTOR',
    required this.status,
    this.paymentMethod = 'CASH',
    this.paymentStatus = 'UNPAID',
    this.customerId = '',
    this.customerName = '',
    this.driverId = '',
    this.driverName = '',
    this.driverPhone = '',
    this.driverAvatarUrl = '',
    this.driverPlate = '',
    this.driverVehicleBrand = '',
    this.driverRating = 5.0,
    this.storeId = '',
    this.storeName = '',
    this.pickupAddress = '',
    this.pickupLat = 0.0,
    this.pickupLng = 0.0,
    this.dropoffAddress = '',
    this.dropoffLat = 0.0,
    this.dropoffLng = 0.0,
    this.distanceKm = 0,
    this.durationMin = 0,
    this.deliveryFee = 0,
    this.itemsSubtotal = 0,
    this.talanganEstAmount = 0,
    this.talanganActualAmount = 0,
    this.parkingFee = 0,
    this.discountAmount = 0,
    this.appServiceFee = 0,
    this.totalCustomerPay = 0,
    this.promoCode = '',
    this.notes = '',
    this.ratingDriverScore = 0,
    this.ratingStoreScore = 0,
    this.ratingComment = '',
    this.createdAt = '',
    this.items = const [],
    this.qris,
  });

  factory CustomerOrder.fromJson(Map<String, dynamic> j) => CustomerOrder(
        id: (j['id'] ?? '').toString(),
        orderCode: (j['order_code'] ?? '').toString(),
        serviceType: (j['service_type'] ?? 'FLEX_FOOD').toString(),
        vehicleType: (j['vehicle_type'] ?? 'MOTOR').toString(),
        status: (j['status'] ?? '').toString(),
        paymentMethod: (j['payment_method'] ?? 'CASH').toString(),
        paymentStatus: (j['payment_status'] ?? 'UNPAID').toString(),
        customerId: (j['customer_id'] ?? '').toString(),
        customerName: (j['customer_name'] ?? '').toString(),
        driverId: (j['driver_id'] ?? '').toString(),
        driverName: (j['driver_name'] ?? '').toString(),
        driverPhone: (j['driver_phone'] ?? '').toString(),
        driverAvatarUrl: (j['driver_avatar_url'] ?? '').toString(),
        driverPlate:
            (j['driver_vehicle_plate'] ?? j['driver_plate'] ?? '').toString(),
        driverVehicleBrand: (j['driver_vehicle_brand'] ?? '').toString(),
        driverRating: (j['driver_rating'] as num?)?.toDouble() ?? 0.0,
        storeId: (j['store_id'] ?? '').toString(),
        storeName: (j['store_name'] ?? '').toString(),
        pickupAddress: (j['pickup_address'] ?? '').toString(),
        pickupLat: (j['pickup_lat'] as num?)?.toDouble() ?? 0.0,
        pickupLng: (j['pickup_lng'] as num?)?.toDouble() ?? 0.0,
        dropoffAddress:
            (j['dropoff_address'] ?? j['delivery_address'] ?? '').toString(),
        dropoffLat: (j['dropoff_lat'] as num?)?.toDouble() ?? 0.0,
        dropoffLng: (j['dropoff_lng'] as num?)?.toDouble() ?? 0.0,
        distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0,
        durationMin: (j['duration_min'] as num?)?.toInt() ?? 0,
        deliveryFee: (j['delivery_fee'] as num?)?.toInt() ?? 0,
        itemsSubtotal: (j['items_subtotal'] as num?)?.toInt() ??
            (j['subtotal_items'] as num?)?.toInt() ??
            0,
        talanganEstAmount: (j['talangan_est_amount'] as num?)?.toInt() ?? 0,
        talanganActualAmount:
            (j['talangan_actual_amount'] as num?)?.toInt() ?? 0,
        parkingFee: (j['parking_fee'] as num?)?.toInt() ?? 0,
        discountAmount: (j['discount_amount'] as num?)?.toInt() ?? 0,
        appServiceFee: (j['app_service_fee'] as num?)?.toInt() ??
            (j['service_fee'] as num?)?.toInt() ??
            0,
        totalCustomerPay: (j['total_customer_pay'] as num?)?.toInt() ?? 0,
        promoCode: (j['promo_code'] ?? '').toString(),
        notes: (j['notes'] ?? '').toString(),
        ratingDriverScore: (j['rating_driver_score'] as num?)?.toInt() ?? 0,
        ratingStoreScore: (j['rating_store_score'] as num?)?.toInt() ?? 0,
        ratingComment: (j['rating_comment'] ?? '').toString(),
        createdAt: (j['created_at'] ?? '').toString(),
        items: (j['items'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(CustomerOrderItem.fromJson)
            .toList(),
        qris: j['qris'] is Map
            ? QrisPaymentResult.fromJson(
                Map<String, dynamic>.from(j['qris'] as Map),
              )
            : null,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'order_code': orderCode,
        'service_type': serviceType,
        'vehicle_type': vehicleType,
        'status': status,
        'payment_method': paymentMethod,
        'payment_status': paymentStatus,
        'customer_id': customerId,
        'customer_name': customerName,
        'driver_id': driverId,
        'driver_name': driverName,
        'driver_phone': driverPhone,
        'driver_avatar_url': driverAvatarUrl,
        'driver_vehicle_plate': driverPlate,
        'driver_vehicle_brand': driverVehicleBrand,
        'driver_rating': driverRating,
        'store_id': storeId,
        'store_name': storeName,
        'pickup_address': pickupAddress,
        'pickup_lat': pickupLat,
        'pickup_lng': pickupLng,
        'dropoff_address': dropoffAddress,
        'dropoff_lat': dropoffLat,
        'dropoff_lng': dropoffLng,
        'distance_km': distanceKm,
        'duration_min': durationMin,
        'delivery_fee': deliveryFee,
        'items_subtotal': itemsSubtotal,
        'talangan_est_amount': talanganEstAmount,
        'talangan_actual_amount': talanganActualAmount,
        'parking_fee': parkingFee,
        'discount_amount': discountAmount,
        'app_service_fee': appServiceFee,
        'total_customer_pay': totalCustomerPay,
        'promo_code': promoCode,
        'notes': notes,
        'rating_driver_score': ratingDriverScore,
        'rating_store_score': ratingStoreScore,
        'rating_comment': ratingComment,
        'created_at': createdAt,
        'items': items.map((e) => e.toJson()).toList(),
      };
}

class OrderEstimate {
  final Map<String, int> storeDiscounts;
  final String serviceType;
  final String vehicleType;
  final double distanceKm;
  final int durationMin;
  final int extraStopFee;
  final int deliveryFee;
  final int itemsSubtotal;
  final int talanganEstAmount;
  final int discountAmount;
  final int appServiceFee;
  final int totalCustomerPay;
  final bool promoApplied;
  final String promoCode;
  final String promoMessage;

  const OrderEstimate({
    this.storeDiscounts = const {},
    required this.serviceType,
    required this.vehicleType,
    this.distanceKm = 0,
    this.durationMin = 0,
    this.extraStopFee = 0,
    this.deliveryFee = 0,
    this.itemsSubtotal = 0,
    this.talanganEstAmount = 0,
    this.discountAmount = 0,
    this.appServiceFee = 0,
    this.totalCustomerPay = 0,
    this.promoApplied = false,
    this.promoCode = '',
    this.promoMessage = '',
  });

  factory OrderEstimate.fromJson(Map<String, dynamic> j) => OrderEstimate(
    storeDiscounts: Map<String, int>.from(j["store_discounts"] ?? {}),
        serviceType: (j['service_type'] ?? 'RIDE_MOTOR').toString(),
        vehicleType: (j['vehicle_type'] ?? 'MOTOR').toString(),
        distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0,
        durationMin: (j['duration_min'] as num?)?.toInt() ?? 0,
        extraStopFee: (j['extra_stop_fee'] as num?)?.toInt() ?? 0,
        deliveryFee: (j['delivery_fee'] as num?)?.toInt() ?? 0,
        itemsSubtotal: (j['items_subtotal'] as num?)?.toInt() ?? 0,
        talanganEstAmount: (j['talangan_est_amount'] as num?)?.toInt() ?? 0,
        discountAmount: (j['discount_amount'] as num?)?.toInt() ?? 0,
        appServiceFee: (j['app_service_fee'] as num?)?.toInt() ??
            (j['service_fee'] as num?)?.toInt() ??
            0,
        totalCustomerPay: (j['total_customer_pay'] as num?)?.toInt() ?? 0,
        promoApplied: j['promo_applied'] as bool? ??
            ((j['discount_amount'] as num?)?.toInt() ?? 0) > 0,
        promoCode: (j['promo_code'] ?? '').toString(),
        promoMessage: (j['promo_message'] ?? '').toString(),
      );
}

class QrisPaymentResult {
  final String id;
  final String referenceId;
  final String orderId;
  final String purpose;
  final int baseAmount;
  final int uniqueCode;
  final int payableAmount;
  final String qrisPayload;
  final String qrSvg;
  final String qrPngBase64;
  final String paymentGateway;
  final bool isSandbox;
  final String snapToken;
  final String snapRedirectUrl;
  final String vaBank;
  final String vaNumber;
  final String billerCode;
  final String status;
  final String expiresAt;

  const QrisPaymentResult({
    required this.id,
    required this.referenceId,
    this.orderId = '',
    this.purpose = 'ORDER_PAYMENT',
    this.baseAmount = 0,
    this.uniqueCode = 0,
    this.payableAmount = 0,
    this.qrisPayload = '',
    this.qrSvg = '',
    this.qrPngBase64 = '',
    this.paymentGateway = 'qris_static',
    this.isSandbox = false,
    this.snapToken = '',
    this.snapRedirectUrl = '',
    this.vaBank = '',
    this.vaNumber = '',
    this.billerCode = '',
    this.status = 'PENDING',
    this.expiresAt = '',
  });

  bool get hasMidtransSnap => snapRedirectUrl.trim().isNotEmpty;
  bool get hasVirtualAccount => vaNumber.trim().isNotEmpty;

  bool get isPaid {
    final up = status.toUpperCase();
    return up == 'PAID' || up == 'SETTLEMENT';
  }

  factory QrisPaymentResult.fromJson(Map<String, dynamic> j) =>
      QrisPaymentResult(
        id: (j['id'] ?? j['tx_id'] ?? '').toString(),
        referenceId:
            (j['reference_id'] ?? j['tx_id'] ?? j['id'] ?? '').toString(),
        orderId: (j['order_id'] ?? '').toString(),
        purpose: (j['purpose'] ?? 'ORDER_PAYMENT').toString(),
        baseAmount: (j['base_amount'] as num?)?.toInt() ?? 0,
        uniqueCode: (j['unique_code'] as num?)?.toInt() ?? 0,
        payableAmount: (j['payable_amount'] as num?)?.toInt() ??
            (j['amount'] as num?)?.toInt() ??
            0,
        qrisPayload: (j['qris_payload'] ?? j['qris_string'] ?? '').toString(),
        qrSvg: (j['qr_svg'] ?? '').toString(),
        qrPngBase64: (j['qr_png_base64'] ?? '').toString(),
        paymentGateway: (j['payment_gateway'] ?? 'qris_static').toString(),
        isSandbox: j['is_sandbox'] == true ||
            (j['payment_gateway'] ?? '').toString().toLowerCase() ==
                'midtrans_sandbox',
        snapToken: (j['snap_token'] ?? '').toString(),
        snapRedirectUrl: (j['snap_redirect_url'] ?? '').toString(),
        vaBank: (j['va_bank'] ?? '').toString(),
        vaNumber: (j['va_number'] ?? '').toString(),
        billerCode: (j['biller_code'] ?? '').toString(),
        status: (j['status'] ?? 'PENDING').toString(),
        expiresAt: (j['expires_at'] ?? '').toString(),
      );
}

class OrderChatMessage {
  final String id;
  final String orderId;
  final String senderId;
  final String senderRole;
  final String senderName;
  final String message;
  final String createdAt;
  final bool isRead;

  const OrderChatMessage({
    this.id = '',
    this.orderId = '',
    this.senderId = '',
    required this.senderRole,
    this.senderName = '',
    required this.message,
    this.createdAt = '',
    this.isRead = false,
  });

  bool get isFromCustomer => senderRole.toUpperCase() == 'CUSTOMER';

  factory OrderChatMessage.fromMap(Map<String, dynamic> j) {
    var created = (j['created_at'] ?? '').toString();
    if (created.isEmpty && j['timestamp'] is int) {
      created = DateTime.fromMillisecondsSinceEpoch(j['timestamp'] as int)
          .toIso8601String();
    }
    return OrderChatMessage(
      id: (j['id'] ?? '').toString(),
      orderId: (j['order_id'] ?? '').toString(),
      senderId: (j['sender_id'] ?? '').toString(),
      senderRole: (j['sender_role'] ?? 'CUSTOMER').toString(),
      senderName: (j['sender_name'] ?? '').toString(),
      message: (j['message'] ?? j['text'] ?? '').toString(),
      createdAt: created,
      isRead: j['is_read'] == true || j['is_read'] == 1,
    );
  }
}
