class OrderPickupStop {
  final String storeId;
  final int stopOrder;
  final String storeName;
  final String address;
  final double lat;
  final double lng;
  final int subtotal;
  final String status;

  const OrderPickupStop({
    required this.storeId,
    required this.stopOrder,
    required this.storeName,
    this.address = '',
    this.lat = 0.0,
    this.lng = 0.0,
    this.subtotal = 0,
    this.status = 'PENDING',
  });

  factory OrderPickupStop.fromJson(Map<String, dynamic> j) => OrderPickupStop(
        storeId: (j['store_id'] ?? '').toString(),
        stopOrder: (j['stop_order'] as num?)?.toInt() ?? 1,
        storeName: (j['store_name'] ?? '').toString(),
        address: (j['address'] ?? '').toString(),
        lat: (j['lat'] as num?)?.toDouble() ?? 0.0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0.0,
        subtotal: (j['subtotal'] as num?)?.toInt() ?? 0,
        status: (j['status'] ?? 'PENDING').toString(),
      );

  Map<String, dynamic> toJson() => {
        'store_id': storeId,
        'stop_order': stopOrder,
        'store_name': storeName,
        'address': address,
        'lat': lat,
        'lng': lng,
        'subtotal': subtotal,
        'status': status,
      };
}

class OrderItem {
  final String name;
  final int qty;
  final int price;

  const OrderItem({
    required this.name,
    required this.qty,
    required this.price,
  });

  factory OrderItem.fromJson(Map<String, dynamic> j) => OrderItem(
        name: (j['item_name'] ?? j['name'] ?? '').toString(),
        qty: (j['qty'] as num?)?.toInt() ??
            (j['quantity'] as num?)?.toInt() ??
            1,
        price: (j['unit_price'] as num?)?.toInt() ??
            (j['price'] as num?)?.toInt() ??
            0,
      );

  Map<String, dynamic> toJson() => {
        'item_name': name,
        'qty': qty,
        'unit_price': price,
      };
}

class OrderModel {
  final String id;
  final String orderCode;
  final String pickupPin;
  final String serviceType;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final String customerName;
  final String customerPhone;
  final String pickupAddress;
  final double pickupLat;
  final double pickupLng;
  final String deliveryAddress;
  final double dropoffLat;
  final double dropoffLng;
  final String storeName;
  final int subtotal;
  final int deliveryFee;
  final int totalPrice;
  final double distanceKm;
  final int driverCommission;
  final int driverNetEarning;
  final int talanganEstAmount;
  final int talanganActualAmount;
  final int parkingFee;
  final String createdAt;
  final String lastBroadcastAt;
  final int reBroadcastCount;
  final List<OrderItem> items;
  final List<OrderPickupStop> pickupStops;

  const OrderModel({
    required this.id,
    this.orderCode = '',
    this.pickupPin = '',
    required this.serviceType,
    required this.status,
    this.paymentMethod = 'CASH',
    this.paymentStatus = 'UNPAID',
    required this.customerName,
    required this.customerPhone,
    required this.pickupAddress,
    this.pickupLat = 0.0,
    this.pickupLng = 0.0,
    required this.deliveryAddress,
    this.dropoffLat = 0.0,
    this.dropoffLng = 0.0,
    required this.storeName,
    required this.subtotal,
    required this.deliveryFee,
    required this.totalPrice,
    required this.distanceKm,
    required this.driverCommission,
    required this.driverNetEarning,
    this.talanganEstAmount = 0,
    this.talanganActualAmount = 0,
    this.parkingFee = 0,
    required this.createdAt,
    this.lastBroadcastAt = '',
    this.reBroadcastCount = 0,
    this.items = const [],
    this.pickupStops = const [],
  });

  factory OrderModel.fromJson(Map<String, dynamic> j) {
    final rawItems = j['items'] as List? ?? [];
    final rawStops = j['pickup_stops'] as List? ?? [];
    final store = j['store'] is Map ? j['store'] as Map : null;
    final customer = j['customer'] is Map ? j['customer'] as Map : null;

    final deliveryFee = (j['delivery_fee'] as num?)?.toInt() ?? 0;
    final driverCommission =
        (j['platform_commission_driver'] as num?)?.toInt() ??
            (j['driver_commission'] as num?)?.toInt() ??
            0;
    final rawNet = (j['driver_net_earning'] as num?)?.toInt() ?? 0;
    final computedNet = rawNet > 0
        ? rawNet
        : (deliveryFee > driverCommission
            ? deliveryFee - driverCommission
            : deliveryFee);

    return OrderModel(
      id: (j['id'] ?? '').toString(),
      orderCode: (j['order_code'] ?? '').toString(),
      pickupPin: (j['pickup_pin'] ?? '').toString(),
      serviceType: (j['service_type'] ?? '').toString(),
      status: (j['status'] ?? '').toString(),
      paymentMethod: (j['payment_method'] ?? 'CASH').toString(),
      paymentStatus: (j['payment_status'] ?? 'UNPAID').toString(),
      customerName:
          (j['customer_name'] ?? customer?['name'] ?? '').toString(),
      customerPhone:
          (j['customer_phone'] ?? customer?['phone'] ?? '').toString(),
      pickupAddress: (j['pickup_address'] ?? '').toString(),
      pickupLat: (j['pickup_lat'] as num?)?.toDouble() ?? 0.0,
      pickupLng: (j['pickup_lng'] as num?)?.toDouble() ?? 0.0,
      deliveryAddress:
          (j['dropoff_address'] ?? j['delivery_address'] ?? '').toString(),
      dropoffLat: (j['dropoff_lat'] as num?)?.toDouble() ?? 0.0,
      dropoffLng: (j['dropoff_lng'] as num?)?.toDouble() ?? 0.0,
      storeName: (j['store_name'] ?? store?['name'] ?? '').toString(),
      subtotal: (j['items_subtotal'] as num?)?.toInt() ??
          (j['subtotal_items'] as num?)?.toInt() ??
          (j['subtotal'] as num?)?.toInt() ??
          0,
      deliveryFee: deliveryFee,
      totalPrice: (j['total_customer_pay'] as num?)?.toInt() ??
          (j['total_price'] as num?)?.toInt() ??
          0,
      distanceKm: (j['distance_km'] as num?)?.toDouble() ?? 0.0,
      driverCommission: driverCommission,
      driverNetEarning: computedNet,
      talanganEstAmount: (j['talangan_est_amount'] as num?)?.toInt() ?? 0,
      talanganActualAmount:
          (j['talangan_actual_amount'] as num?)?.toInt() ?? 0,
      parkingFee: (j['parking_fee'] as num?)?.toInt() ?? 0,
      createdAt: (j['created_at'] ?? '').toString(),
      lastBroadcastAt: (j['last_broadcast_at'] ?? '').toString(),
      reBroadcastCount: (j['re_broadcast_count'] as num?)?.toInt() ?? 0,
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(OrderItem.fromJson)
          .toList(),
      pickupStops: rawStops
          .whereType<Map<String, dynamic>>()
          .map(OrderPickupStop.fromJson)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'order_code': orderCode,
        'service_type': serviceType,
        'status': status,
        'payment_method': paymentMethod,
        'payment_status': paymentStatus,
        'customer_name': customerName,
        'customer_phone': customerPhone,
        'pickup_address': pickupAddress,
        'pickup_lat': pickupLat,
        'pickup_lng': pickupLng,
        'dropoff_address': deliveryAddress,
        'dropoff_lat': dropoffLat,
        'dropoff_lng': dropoffLng,
        'store_name': storeName,
        'subtotal_items': subtotal,
        'delivery_fee': deliveryFee,
        'total_customer_pay': totalPrice,
        'distance_km': distanceKm,
        'platform_commission_driver': driverCommission,
        'driver_net_earning': driverNetEarning,
        'talangan_est_amount': talanganEstAmount,
        'talangan_actual_amount': talanganActualAmount,
        'parking_fee': parkingFee,
        'created_at': createdAt,
        'last_broadcast_at': lastBroadcastAt,
        're_broadcast_count': reBroadcastCount,
        'items': items.map((e) => e.toJson()).toList(),
        'pickup_stops': pickupStops.map((e) => e.toJson()).toList(),
      };

  bool get foodPickedUp => const {
    'IN_TRANSIT', 'ON_THE_WAY', 'PICKED_UP', 'DELIVERED',
  }.contains(status.toUpperCase());

  bool get isFlexFood =>
      serviceType == 'FLEX_FOOD' || serviceType == 'FLEXFOOD';
  bool get isFlexRide =>
      serviceType == 'FLEX_RIDE' || serviceType == 'FLEXRIDE';
  bool get isFlexSend =>
      serviceType == 'FLEX_SEND' || serviceType == 'FLEXSEND';
  bool get isCompleted => status == 'COMPLETED' || status == 'COMPLETE';
  bool get isCancelled => status == 'CANCELLED';
  bool get isSearchingDriver => status == 'SEARCHING_DRIVER';
}
