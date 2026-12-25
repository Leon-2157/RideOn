import 'order_location.dart';

class ShoppingLocation {
  final String name;
  final double lat;
  final double lng;
  final String notes;

  const ShoppingLocation({
    required this.name,
    required this.lat,
    required this.lng,
    this.notes = '',
  });

  bool get valid =>
      name.trim().isNotEmpty && OrderLocation.validPoint(lat, lng);

  factory ShoppingLocation.fromJson(Map<String, dynamic> json) =>
      ShoppingLocation(
        name: (json['name'] ?? '').toString(),
        lat: (json['lat'] as num?)?.toDouble() ?? 0,
        lng: (json['lng'] as num?)?.toDouble() ?? 0,
        notes: (json['notes'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'lat': lat,
    'lng': lng,
    'notes': notes,
  };
}

class ShoppingReceipt {
  final int locationIndex;
  final int? actualAmount;
  final int? parkingFee;
  final String receiptPhotoUrl;
  final String parkingPhotoUrl;
  final String notes;
  final int? rejectedVersion;
  final int? rejectedTotal;

  const ShoppingReceipt({
    required this.locationIndex,
    this.actualAmount,
    this.parkingFee,
    this.receiptPhotoUrl = '',
    this.parkingPhotoUrl = '',
    this.notes = '',
    this.rejectedVersion,
    this.rejectedTotal,
  });

  factory ShoppingReceipt.fromJson(Map<String, dynamic> json) =>
      ShoppingReceipt(
        locationIndex: json['location_index'] as int? ?? -1,
        actualAmount: json['actual_amount'] as int?,
        parkingFee: json['parking_fee'] as int?,
        receiptPhotoUrl: (json['receipt_photo_url'] ?? '').toString().trim(),
        parkingPhotoUrl: (json['parking_photo_url'] ?? '').toString().trim(),
        notes: (json['notes'] ?? '').toString(),
        rejectedVersion: json['rejected_version'] as int?,
        rejectedTotal: json['rejected_total'] as int?,
      );

  Map<String, dynamic> toJson() => {
    'location_index': locationIndex,
    'actual_amount': actualAmount,
    'parking_fee': parkingFee,
    'receipt_photo_url': receiptPhotoUrl,
    'parking_photo_url': parkingPhotoUrl,
    'notes': notes,
    'rejected_version': ?rejectedVersion,
    'rejected_total': ?rejectedTotal,
  };
}

class CustomerOrderItem {
  final String menuId;
  final String itemName;
  final int unitPrice;
  final int qty;
  final String unit;
  final int? locationIndex;
  final int subtotal;
  final bool hasRecordedSubtotal;
  final String variant;
  final List<String> addons;
  final String notes;

  const CustomerOrderItem({
    this.menuId = '',
    required this.itemName,
    required this.unitPrice,
    required this.qty,
    this.unit = '',
    this.locationIndex,
    this.subtotal = 0,
    this.hasRecordedSubtotal = false,
    this.variant = '',
    this.addons = const [],
    this.notes = '',
  });

  int get effectiveSubtotal =>
      hasRecordedSubtotal || subtotal > 0 ? subtotal : unitPrice * qty;

  factory CustomerOrderItem.fromJson(Map<String, dynamic> j) =>
      CustomerOrderItem(
        menuId: (j['menu_id'] ?? '').toString(),
        itemName: (j['item_name'] ?? j['name'] ?? '').toString(),
        unitPrice: (j['unit_price'] as num?)?.toInt() ?? 0,
        qty: (j['qty'] as num?)?.toInt() ?? 1,
        unit: (j['unit'] ?? '').toString(),
        locationIndex: j['location_index'] as int?,
        subtotal: (j['subtotal'] as num?)?.toInt() ?? 0,
        hasRecordedSubtotal: j['subtotal'] is int,
        variant: (j['variant'] ?? '').toString(),
        addons: List.unmodifiable(
          (j['addons'] as List? ?? const []).whereType<String>(),
        ),
        notes: (j['notes'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'item_name': itemName,
      'unit_price': unitPrice,
      'qty': qty,
      if (unit.isNotEmpty) 'unit': unit,
      'location_index': ?locationIndex,
      'notes': notes,
    };
    if (menuId.isNotEmpty) {
      map.addAll({
        'menu_id': menuId,
        'name': itemName,
        'variant': variant,
        'addons': addons,
      });
    }
    return map;
  }
}

class CustomerPaymentEvidence {
  final String source;
  final int amount;
  final int? uniqueCode;
  final bool simulated;

  const CustomerPaymentEvidence(
    this.source,
    this.amount,
    this.uniqueCode,
    this.simulated,
  );

  static CustomerPaymentEvidence? read(Object? raw) {
    if (raw is! Map ||
        (raw['source'] != 'CASH_RECEIPT' && raw['source'] != 'QRIS_INBOX')) {
      return null;
    }
    final amount = raw['received_amount'];
    if (amount is! int || amount <= 0) return null;
    return CustomerPaymentEvidence(
      raw['source'] as String,
      amount,
      raw['unique_code'] as int?,
      raw['simulated'] == true,
    );
  }
}

class CustomerOrder {
  final String id;
  final String orderCode;
  final int orderVersion;
  final String idempotencyKey;
  final String serviceType;
  final String vehicleType;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final String refundStatus;
  final String paymentOutcome;
  final CustomerPaymentEvidence? paymentEvidence;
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
  final String dropoffAddress;
  final double? pickupLat, pickupLng, dropoffLat, dropoffLng;
  final double distanceKm;
  final int durationMin;
  final int deliveryFee;
  final int itemsSubtotal;
  final int talanganEstAmount;
  final int talanganActualAmount;
  final bool actualReported;
  final int extraStopFee;
  final String? receiptStatus;
  final int? proposedTotal;
  final List<ShoppingLocation> shoppingLocations;
  final List<ShoppingReceipt> receipts;
  final List<ShoppingReceipt> receiptHistory;
  final bool hasCustomerTotal;
  final int parkingFee;
  final String receiptPhotoUrl;
  final String parkingPhotoUrl;
  final int discountAmount;
  final int appServiceFee;
  final int totalCustomerPay;
  final String promoCode;
  final String notes;
  final bool canRate;
  final bool canRateDriver;
  final bool canRateStore;
  final int ratingDriverScore;
  final int ratingStoreScore;
  final String ratingComment;
  final String ratingSource;
  final String completedAt;
  final String createdAt;
  final List<CustomerOrderItem> items;
  final QrisPaymentResult? qris;

  const CustomerOrder({
    required this.id,
    this.orderCode = '',
    this.orderVersion = 0,
    this.idempotencyKey = '',
    required this.serviceType,
    this.vehicleType = 'MOTOR',
    required this.status,
    this.paymentMethod = 'CASH',
    this.paymentStatus = 'UNPAID',
    this.refundStatus = 'belum diketahui',
    this.paymentOutcome = '',
    this.paymentEvidence,
    this.customerId = '',
    this.customerName = '',
    this.driverId = '',
    this.driverName = '',
    this.driverPhone = '',
    this.driverAvatarUrl = '',
    this.driverPlate = '',
    this.driverVehicleBrand = '',
    this.driverRating = 0,
    this.storeId = '',
    this.storeName = '',
    this.pickupAddress = '',
    this.dropoffAddress = '',
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.distanceKm = 0,
    this.durationMin = 0,
    this.deliveryFee = 0,
    this.itemsSubtotal = 0,
    this.talanganEstAmount = 0,
    this.talanganActualAmount = 0,
    this.actualReported = false,
    this.extraStopFee = 0,
    this.receiptStatus,
    this.proposedTotal,
    this.shoppingLocations = const [],
    this.receipts = const [],
    this.receiptHistory = const [],
    this.hasCustomerTotal = true,
    this.parkingFee = 0,
    this.receiptPhotoUrl = '',
    this.parkingPhotoUrl = '',
    this.discountAmount = 0,
    this.appServiceFee = 0,
    this.totalCustomerPay = 0,
    this.promoCode = '',
    this.notes = '',
    this.canRate = false,
    this.canRateDriver = false,
    this.canRateStore = false,
    this.ratingDriverScore = 0,
    this.ratingStoreScore = 0,
    this.ratingComment = '',
    this.ratingSource = '',
    this.completedAt = '',
    this.createdAt = '',
    this.items = const [],
    this.qris,
  });

  // DELIVERED can still be awaiting settlement. Payment state is independent.
  bool get isTerminal => const {
    'TALANGAN_CLAIMED',
    'COMPLETED',
    'CANCELLED',
    'REJECTED',
    'EXPIRED',
    'FAILED',
  }.contains(status.toUpperCase());

  bool get isActive => id.trim().isNotEmpty && status.isNotEmpty && !isTerminal;

  bool get canSubmitDriverRating =>
      status == 'COMPLETED' &&
      canRate &&
      canRateDriver &&
      ratingDriverScore == 0;

  bool get canSubmitStoreRating =>
      status == 'COMPLETED' && canRate && canRateStore && ratingStoreScore == 0;

  static int _ratingScore(Object? value) =>
      value is int && value >= 1 && value <= 5 ? value : 0;

  bool get pendingReceipt => receiptStatus == 'PENDING_APPROVAL';
  bool get rejectedReceipt => receiptStatus == 'REJECTED';

  // Unreadable evidence must block approval, not rejection or help.
  bool get canReviewReceipt =>
      serviceType == 'FLEX_SEND' &&
      isActive &&
      paymentMethod == 'CASH' &&
      paymentStatus == 'UNPAID' &&
      status == 'DRIVER_AT_PICKUP' &&
      (pendingReceipt || rejectedReceipt) &&
      orderVersion > 0 &&
      hasCustomerTotal &&
      totalCustomerPay >= 0 &&
      (proposedTotal ?? -1) >= 0;

  bool get canApproveReceipt {
    if (!canReviewReceipt ||
        !pendingReceipt ||
        !actualReported ||
        shoppingLocations.isEmpty ||
        shoppingLocations.length > 3 ||
        receipts.length != shoppingLocations.length) {
      return false;
    }
    for (final (index, stop) in shoppingLocations.indexed) {
      if (!stop.valid ||
          !items.any((item) => item.locationIndex == index) ||
          receipts[index].locationIndex != index ||
          receipts[index].rejectedVersion != null ||
          (receipts[index].actualAmount ?? -1) < 0 ||
          (receipts[index].parkingFee ?? -1) < 0) {
        return false;
      }
    }
    return items.every(
          (item) =>
              item.locationIndex != null &&
              item.locationIndex! >= 0 &&
              item.locationIndex! < shoppingLocations.length &&
              item.itemName.isNotEmpty &&
              item.unit.isNotEmpty &&
              item.qty > 0,
        ) &&
        receipts.fold<int>(0, (sum, r) => sum + r.actualAmount!) ==
            talanganActualAmount &&
        receipts.fold<int>(0, (sum, r) => sum + r.parkingFee!) == parkingFee;
  }

  bool sameReceiptEvidence(CustomerOrder other) =>
      actualReported == other.actualReported &&
      talanganActualAmount == other.talanganActualAmount &&
      parkingFee == other.parkingFee &&
      receipts.length == other.receipts.length &&
      receipts.indexed.every((entry) {
        final (i, row) = entry;
        final r = other.receipts[i];
        return row.locationIndex == r.locationIndex &&
            row.actualAmount == r.actualAmount &&
            row.parkingFee == r.parkingFee &&
            row.notes == r.notes &&
            row.receiptPhotoUrl == r.receiptPhotoUrl &&
            row.parkingPhotoUrl == r.parkingPhotoUrl;
      });

  bool _validReceiptUpdate(CustomerOrder previous) {
    if (previous.serviceType != 'FLEX_SEND' || previous.receiptStatus == null) {
      return true;
    }
    if (serviceType != 'FLEX_SEND' || receiptStatus == null) return false;
    if (previous.receiptStatus == 'CONFIRMED' ||
        orderVersion == previous.orderVersion) {
      return receiptStatus == previous.receiptStatus &&
          proposedTotal == previous.proposedTotal &&
          totalCustomerPay == previous.totalCustomerPay &&
          sameReceiptEvidence(previous);
    }
    // Polling can skip versions, but a rejection cannot become final in one step.
    if (orderVersion == previous.orderVersion + 1) {
      if (previous.rejectedReceipt && receiptStatus == 'CONFIRMED') {
        return false;
      }
      if (previous.pendingReceipt &&
          (rejectedReceipt || receiptStatus == 'CONFIRMED')) {
        return sameReceiptEvidence(previous) &&
            (rejectedReceipt
                ? totalCustomerPay == previous.totalCustomerPay &&
                      proposedTotal == previous.proposedTotal
                : totalCustomerPay == previous.proposedTotal &&
                      proposedTotal == null);
      }
    }
    return true;
  }

  bool supersedes(CustomerOrder previous) =>
      id == previous.id &&
      orderVersion >= previous.orderVersion &&
      _validReceiptUpdate(previous) &&
      (!previous.isTerminal || status == previous.status) &&
      (orderVersion == 0 ||
          orderVersion > previous.orderVersion ||
          (status == previous.status && driverId == previous.driverId));

  factory CustomerOrder.fromJson(Map<String, dynamic> j) => CustomerOrder(
    id: (j['id'] ?? '').toString(),
    orderCode: (j['order_code'] ?? '').toString(),
    orderVersion: int.tryParse('${j['order_version']}') ?? 0,
    idempotencyKey: (j['idempotency_key'] ?? '').toString(),
    serviceType: (j['service_type'] ?? '').toString(),
    vehicleType: (j['vehicle_type'] ?? '').toString(),
    status: (j['status'] ?? '').toString(),
    paymentMethod: (j['payment_method'] ?? '').toString(),
    refundStatus: switch (j['refund_status']) {
      'REVIEW' => 'memerlukan pemeriksaan',
      'PARTIAL_SIMULATED' =>
        'Sebagian tercatat. Tidak ada dana yang dikembalikan.',
      'SUCCESS_SIMULATED' =>
        'Permintaan selesai. Tidak ada dana yang dikembalikan.',
      'PENDING' => 'menunggu',
      'PROCESSING' => 'diproses',
      'REFUNDED' || 'COMPLETED' => 'tercatat selesai',
      'FAILED' => 'gagal',
      null when j.containsKey('refund_status') => 'tidak tercatat',
      _ => 'belum diketahui',
    },
    paymentStatus: (j['payment_status'] ?? '').toString(),
    paymentOutcome: (j['payment_outcome'] ?? '').toString(),
    paymentEvidence: CustomerPaymentEvidence.read(j['payment_evidence']),
    customerId: (j['customer_id'] ?? '').toString(),
    customerName: (j['customer_name'] ?? '').toString(),
    driverId: (j['driver_id'] ?? '').toString(),
    driverName: (j['driver_name'] ?? '').toString(),
    driverPhone: (j['driver_phone'] ?? '').toString(),
    driverAvatarUrl: (j['driver_avatar_url'] ?? '').toString(),
    driverPlate: (j['driver_vehicle_plate'] ?? j['driver_plate'] ?? '')
        .toString(),
    driverVehicleBrand: (j['driver_vehicle_brand'] ?? '').toString(),
    driverRating: (j['driver_rating'] as num?)?.toDouble() ?? 0,
    storeId: (j['store_id'] ?? '').toString(),
    storeName: (j['store_name'] ?? '').toString(),
    pickupAddress: (j['pickup_address'] ?? '').toString(),
    dropoffAddress: (j['dropoff_address'] ?? j['delivery_address'] ?? '')
        .toString(),
    pickupLat: (j['pickup_lat'] as num?)?.toDouble(),
    pickupLng: (j['pickup_lng'] as num?)?.toDouble(),
    dropoffLat: (j['dropoff_lat'] as num?)?.toDouble(),
    dropoffLng: (j['dropoff_lng'] as num?)?.toDouble(),
    distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0,
    durationMin: (j['duration_min'] as num?)?.toInt() ?? 0,
    deliveryFee: (j['delivery_fee'] as num?)?.toInt() ?? 0,
    itemsSubtotal:
        (j['items_subtotal'] as num?)?.toInt() ??
        (j['subtotal_items'] as num?)?.toInt() ??
        0,
    talanganEstAmount: (j['talangan_est_amount'] as num?)?.toInt() ?? 0,
    talanganActualAmount: (j['talangan_actual_amount'] as num?)?.toInt() ?? 0,
    actualReported:
        j['actual_reported'] == true && j['talangan_actual_amount'] is int,
    extraStopFee: (j['extra_stop_fee'] as num?)?.toInt() ?? 0,
    receiptStatus: j['receipt_status'] as String?,
    proposedTotal: j['proposed_total'] as int?,
    hasCustomerTotal: j['total_customer_pay'] is int,
    shoppingLocations: List.unmodifiable(
      (j['shopping_locations'] as List? ?? const []).map(
        (e) => ShoppingLocation.fromJson(e),
      ),
    ),
    receipts: List.unmodifiable(
      (j['receipts'] as List? ?? const []).map(
        (e) => ShoppingReceipt.fromJson(e),
      ),
    ),
    receiptHistory: List.unmodifiable(
      (j['receipt_history'] as List? ?? const []).map(
        (e) => ShoppingReceipt.fromJson(e),
      ),
    ),
    parkingFee: (j['parking_fee'] as num?)?.toInt() ?? 0,
    receiptPhotoUrl: (j['receipt_photo_url'] ?? '').toString().trim(),
    parkingPhotoUrl: (j['parking_photo_url'] ?? '').toString().trim(),
    discountAmount: (j['discount_amount'] as num?)?.toInt() ?? 0,
    appServiceFee:
        (j['app_service_fee'] as num?)?.toInt() ??
        (j['service_fee'] as num?)?.toInt() ??
        0,
    totalCustomerPay: (j['total_customer_pay'] as num?)?.toInt() ?? 0,
    promoCode: (j['promo_code'] ?? '').toString(),
    notes: (j['notes'] ?? '').toString(),
    canRate: j['can_rate'] == true,
    canRateDriver: j['can_rate_driver'] == true,
    canRateStore: j['can_rate_store'] == true,
    ratingDriverScore: _ratingScore(j['rating_driver_score']),
    ratingStoreScore: _ratingScore(j['rating_store_score']),
    ratingComment: (j['rating_comment'] ?? '').toString(),
    ratingSource: (j['rating_source'] ?? '').toString(),
    completedAt: (j['completed_at'] ?? '').toString(),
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
    'order_version': orderVersion,
    'idempotency_key': idempotencyKey,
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
    'dropoff_address': dropoffAddress,
    'distance_km': distanceKm,
    'duration_min': durationMin,
    'delivery_fee': deliveryFee,
    'items_subtotal': itemsSubtotal,
    'talangan_est_amount': talanganEstAmount,
    'talangan_actual_amount': talanganActualAmount,
    'actual_reported': actualReported,
    'extra_stop_fee': extraStopFee,
    'receipt_status': receiptStatus,
    'proposed_total': proposedTotal,
    'shopping_locations': shoppingLocations.map((s) => s.toJson()).toList(),
    'receipts': receipts.map((r) => r.toJson()).toList(),
    if (receiptHistory.isNotEmpty)
      'receipt_history': receiptHistory.map((r) => r.toJson()).toList(),
    'parking_fee': parkingFee,
    'receipt_photo_url': receiptPhotoUrl,
    'parking_photo_url': parkingPhotoUrl,
    'discount_amount': discountAmount,
    'app_service_fee': appServiceFee,
    if (hasCustomerTotal) 'total_customer_pay': totalCustomerPay,
    if (paymentOutcome.isNotEmpty) 'payment_outcome': paymentOutcome,
    'promo_code': promoCode,
    'notes': notes,
    'can_rate': canRate,
    'can_rate_driver': canRateDriver,
    'can_rate_store': canRateStore,
    'rating_driver_score': ratingDriverScore,
    'rating_store_score': ratingStoreScore,
    'rating_comment': ratingComment,
    'created_at': createdAt,
    'items': items.map((e) => e.toJson()).toList(),
  };
}

class OrderEstimate {
  final String routeSource;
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

  bool get approximate => routeSource == 'approximate';
  bool get eligibleForCheckout =>
      totalCustomerPay > 0 &&
      discountAmount == 0 &&
      !promoApplied &&
      promoCode.isEmpty;

  bool matches(String service, String vehicle) =>
      serviceType == service &&
      vehicleType == vehicle &&
      eligibleForCheckout &&
      (routeSource == 'route' || approximate);

  const OrderEstimate({
    this.routeSource = '',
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
    routeSource: (j['route_source'] ?? '').toString(),
    serviceType: (j['service_type'] ?? '').toString(),
    vehicleType: (j['vehicle_type'] ?? '').toString(),
    distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0,
    durationMin: (j['duration_min'] as num?)?.toInt() ?? 0,
    extraStopFee: (j['extra_stop_fee'] as num?)?.toInt() ?? 0,
    deliveryFee: (j['delivery_fee'] as num?)?.toInt() ?? 0,
    itemsSubtotal: (j['items_subtotal'] as num?)?.toInt() ?? 0,
    talanganEstAmount: (j['talangan_est_amount'] as num?)?.toInt() ?? 0,
    discountAmount: (j['discount_amount'] as num?)?.toInt() ?? 0,
    appServiceFee:
        (j['app_service_fee'] as num?)?.toInt() ??
        (j['service_fee'] as num?)?.toInt() ??
        0,
    // A missing amount is not a server-confirmed free ride.
    totalCustomerPay: j['total_customer_pay'] is int
        ? j['total_customer_pay'] as int
        : -1,
    promoApplied:
        j['promo_applied'] == true ||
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
    this.status = 'PENDING',
    this.expiresAt = '',
  });

  bool get isPaid {
    final up = status.toUpperCase();
    return up == 'PAID' || up == 'SETTLEMENT';
  }

  factory QrisPaymentResult.fromJson(Map<String, dynamic> j) =>
      QrisPaymentResult(
        id: (j['id'] ?? j['tx_id'] ?? '').toString(),
        referenceId: (j['reference_id'] ?? j['tx_id'] ?? j['id'] ?? '')
            .toString(),
        orderId: (j['order_id'] ?? '').toString(),
        purpose: (j['purpose'] ?? 'ORDER_PAYMENT').toString(),
        baseAmount: (j['base_amount'] as num?)?.toInt() ?? 0,
        uniqueCode: (j['unique_code'] as num?)?.toInt() ?? 0,
        payableAmount:
            (j['payable_amount'] as num?)?.toInt() ??
            (j['amount'] as num?)?.toInt() ??
            0,
        qrisPayload: (j['qris_payload'] ?? j['qris_string'] ?? '').toString(),
        qrSvg: (j['qr_svg'] ?? '').toString(),
        qrPngBase64: (j['qr_png_base64'] ?? '').toString(),
        status: (j['status'] ?? 'PENDING').toString(),
        expiresAt: (j['expires_at'] ?? '').toString(),
      );
}

class OrderChatMessage {
  final String id;
  final String orderId;
  final String driverId;
  final String clientMessageId;
  final String senderId;
  final String senderRole;
  final String message;
  final DateTime createdAt;

  OrderChatMessage.fromMap(Map<String, dynamic> json)
    : id = json['id'] as String,
      orderId = json['order_id'] as String,
      driverId = json['driver_id'] as String,
      clientMessageId = json['client_message_id'] as String,
      senderId = json['sender_id'] as String,
      senderRole = json['sender_role'] as String,
      message = json['message'] as String,
      createdAt = DateTime.parse(json['created_at'] as String) {
    if (id.isEmpty ||
        driverId.isEmpty ||
        clientMessageId.isEmpty ||
        senderId.isEmpty ||
        message.trim().isEmpty ||
        !createdAt.isUtc ||
        !const {'CUSTOMER', 'DRIVER'}.contains(senderRole)) {
      throw const FormatException('Pesan tidak valid');
    }
  }

  bool get isFromCustomer => senderRole == 'CUSTOMER';
}

class OrderChatHistory {
  final String orderId;
  final String customerId;
  final String driverId;
  final int version;
  final String status;
  final bool canSend;
  final List<OrderChatMessage> messages;

  OrderChatHistory.fromMap(Map<String, dynamic> json)
    : orderId = json['order_id'] as String,
      customerId = json['customer_id'] as String,
      driverId = json['driver_id'] as String,
      version = json['order_version'] as int,
      status = json['status'] as String,
      canSend = json['can_send'] as bool,
      messages = (json['messages'] as List)
          .map((row) => OrderChatMessage.fromMap(row as Map<String, dynamic>))
          .toList() {
    if (version < 1 ||
        status.isEmpty ||
        (canSend && driverId.isEmpty) ||
        messages.any(
          (m) =>
              m.orderId != orderId ||
              m.driverId != driverId ||
              m.isFromCustomer != (m.senderId == customerId),
        )) {
      throw const FormatException('Riwayat chat tidak valid');
    }
  }
}
