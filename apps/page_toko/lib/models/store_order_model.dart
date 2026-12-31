import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

class StoreOrderItem {
  final String id;
  final String itemName;
  final int qty;
  final int unitPrice;
  final int subtotal;
  final String notes;

  const StoreOrderItem({
    required this.id,
    required this.itemName,
    required this.qty,
    required this.unitPrice,
    required this.subtotal,
    this.notes = '',
  });

  factory StoreOrderItem.fromJson(Map<String, dynamic> json) {
    return StoreOrderItem(
      id: (json['id'] ?? '').toString(),
      itemName: (json['item_name'] ?? json['name'] ?? '').toString(),
      qty: (json['qty'] as num?)?.toInt() ?? 1,
      unitPrice: (json['unit_price'] as num?)?.toInt() ?? 0,
      subtotal: (json['subtotal'] as num?)?.toInt() ?? 0,
      notes: (json['notes'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'item_name': itemName,
        'qty': qty,
        'unit_price': unitPrice,
        'subtotal': subtotal,
        'notes': notes,
      };
}

class StoreOrderModel {
  final String id;
  final String orderCode;
  final String serviceType;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final String customerName;
  final String customerPhone;
  final Map<String, dynamic>? driverLocation;
  final String driverId;
  final String driverUserId;
  final String driverName;
  final String driverVehiclePlate;
  final double? dropoffLat, dropoffLng;
  final String dropoffAddress;
  final int storeDiscount;
  final int itemsSubtotal;
  final int deliveryFee;
  final int totalCustomerPay;
  final int platformCommissionStore;
  final String cancelReason;
  final String searchingStartedAt;
  final String createdAt;
  final List<StoreOrderItem> items;

  const StoreOrderModel({
    required this.id,
    required this.orderCode,
    required this.serviceType,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.customerName,
    required this.customerPhone,
    this.driverLocation,
    this.driverId = '',
    this.driverUserId = '',
    required this.driverName,
    this.driverVehiclePlate = '',
    this.dropoffLat,
    this.dropoffLng,
    required this.dropoffAddress,
    this.storeDiscount=0,
    required this.itemsSubtotal,
    required this.deliveryFee,
    required this.totalCustomerPay,
    required this.platformCommissionStore,
    this.cancelReason = '',
    this.searchingStartedAt = '',
    required this.createdAt,
    required this.items,
  });

  String get tabBucket {
    switch (status.toUpperCase()) {
      case 'CREATED':
      case 'WAITING_STORE_CONFIRM':
        return 'baru';
      case 'COMPLETED':
        return 'selesai';
      case 'CANCELLED':
        return 'batal';
      default:
        return 'diproses';
    }
  }

  factory StoreOrderModel.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return StoreOrderModel(
      id: (json['id'] ?? '').toString(),
      orderCode: (json['order_code'] ?? json['id'] ?? '').toString(),
      serviceType: (json['service_type'] ?? 'FLEX_FOOD').toString(),
      status: (json['status'] ?? 'WAITING_STORE_CONFIRM').toString(),
      paymentMethod: (json['payment_method'] ?? 'CASH').toString(),
      paymentStatus: (json['payment_status'] ?? 'UNPAID').toString(),
      customerName: (json['customer_name'] ?? 'Pelanggan RideOn').toString(),
      customerPhone: (json['customer_phone'] ?? '').toString(),
      driverLocation: json['driver_location'] as Map<String, dynamic>?,
      driverId: (json['driver_id'] ?? '').toString(),
      driverUserId: (json['driver_user_id'] ?? '').toString(),
      driverName: (json['driver_name'] ?? '').toString(),
      driverVehiclePlate: (json['driver_vehicle_plate'] ?? '').toString(),
      dropoffLat: (json['dropoff_lat'] as num?)?.toDouble(),
      dropoffLng: (json['dropoff_lng'] as num?)?.toDouble(),
      dropoffAddress: (json['dropoff_address'] ?? '').toString(),
      storeDiscount:(json["store_discount"] as num?)?.toInt()??0,
      itemsSubtotal: ((json['store_items_subtotal'] as num?)?.toInt() ?? 0) > 0
          ? (json['store_items_subtotal'] as num).toInt()
          : (json['items_subtotal'] as num?)?.toInt() ?? 0,
      deliveryFee: (json['delivery_fee'] as num?)?.toInt() ?? 0,
      totalCustomerPay: (json['total_customer_pay'] as num?)?.toInt() ?? 0,
      platformCommissionStore: (json['platform_commission_store'] as num?)?.toInt() ?? 0,
      cancelReason: (json['cancel_reason'] ?? '').toString(),
      searchingStartedAt: (json['searching_started_at'] ?? '').toString(),
      createdAt: (json['created_at'] ?? '').toString(),
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(StoreOrderItem.fromJson)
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
        if (driverLocation != null) 'driver_location': driverLocation,
        'driver_id': driverId,
        'driver_user_id': driverUserId,
        'driver_name': driverName,
        'driver_vehicle_plate': driverVehiclePlate,
        'dropoff_lat': dropoffLat,
        'dropoff_lng': dropoffLng,
        'dropoff_address': dropoffAddress,
        'store_discount':storeDiscount,
        'items_subtotal': itemsSubtotal,
        'delivery_fee': deliveryFee,
        'total_customer_pay': totalCustomerPay,
        'platform_commission_store': platformCommissionStore,
        'cancel_reason': cancelReason,
        'searching_started_at': searchingStartedAt,
        'created_at': createdAt,
        'items': items.map((e) => e.toJson()).toList(),
      };

  static String _fmtRp(int amount) {
    return 'Rp ${amount.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.')}';
  }

  Map<String, dynamic> toScreenMap() {
    final tab = tabBucket;
    final itemsSummary = items.isNotEmpty
        ? items.map((i) => '${i.qty}× ${i.itemName}').join(', ')
        : 'Pesanan $orderCode';
    final itemDetails = items
        .map((i) => <String, dynamic>{
              'name': '${i.qty}× ${i.itemName}',
              'price': _fmtRp(i.subtotal > 0 ? i.subtotal : i.unitPrice * i.qty),
              'basePrice': _fmtRp(i.unitPrice),
              'tags': i.notes.isNotEmpty ? [i.notes] : ['Menu Toko'],
            })
        .toList();

    String statusLabel = 'Perlu Konfirmasi';
    Color statusColor = const Color(0xFFC2410C);
    Color statusBg = const Color(0xFFFFEDD5);
    String driverNote = 'Menunggu konfirmasi toko';

    if (tab == 'diproses') {
      final upper = status.toUpperCase();
      if (upper == 'DRIVER_ASSIGNED') {
        statusLabel = 'Kurir Menuju Toko';
      } else if (upper == 'DRIVER_AT_PICKUP') {
        statusLabel = 'Kurir di Toko';
      } else if (upper == 'IN_TRANSIT') {
        statusLabel = 'Dalam Pengantaran';
      } else if (upper == 'SEARCHING_DRIVER') {
        statusLabel = driverName.isNotEmpty ? 'Kurir Menuju Toko' : 'Mencari Kurir';
      } else if (upper == 'COOKING' || upper == 'PREPARING' || upper == 'CONFIRMED' || upper == 'STORE_PREPARING') {
        statusLabel = 'Sedang Disiapkan';
      } else {
        statusLabel = 'Siap Diambil';
      }
      statusColor = AppColors.primary;
      statusBg = AppColors.primarySoft;
      driverNote = driverName.isNotEmpty
          ? 'Kurir: $driverName'
          : 'Pesanan Siap — Sedang Mencari Kurir Terdekat';
    } else if (tab == 'selesai') {
      statusLabel = 'Pesanan Selesai';
      statusColor = AppColors.success;
      statusBg = AppColors.successLight;
      driverNote = 'Pesanan selesai diantar';
    } else if (tab == 'batal') {
      statusLabel = 'Dibatalkan';
      statusColor = AppColors.danger;
      statusBg = AppColors.dangerLight;
      if (cancelReason.isNotEmpty) {
        driverNote = cancelReason;
      } else if (paymentStatus.toUpperCase() == 'REFUNDED') {
        driverNote = 'Dibatalkan • Dana QRIS dikembalikan ke saldo pelanggan';
      } else {
        driverNote = 'Pesanan dibatalkan';
      }
    }

    final displayAmount = itemsSubtotal > 0 ? itemsSubtotal-storeDiscount : totalCustomerPay;
    final map = <String, dynamic>{
      'id': orderCode.isNotEmpty ? orderCode : id,
      'apiId': id,
      'serviceType': serviceType,
      'trackingCheckedAt': DateTime.now().millisecondsSinceEpoch,
      'dropoffLat': dropoffLat,
      'dropoffLng': dropoffLng,
      if (driverLocation != null) 'driverLocation': driverLocation,
      'rawStatus': status,
      'tab': tab,
      'status': statusLabel,
      'statusColor': statusColor,
      'statusBg': statusBg,
      'items': itemsSummary,
      'itemDetails': itemDetails,
      'price': _fmtRp(displayAmount),
      'driverStatus': driverNote,
      'customerName': customerName,
      'buyerNote': items.map((e) => e.notes).where((n) => n.isNotEmpty).join('; '),
      'payment': paymentMethod == 'QRIS' ? 'QRIS ($paymentStatus)' : 'Tunai / COD',
      'paymentStatus': paymentStatus,
      'cancelReason': cancelReason,
      'searchingStartedAt': searchingStartedAt,
    };
    if (driverName.isNotEmpty) {
      map['driverName'] = driverName;
    }
    if (driverId.isNotEmpty) {
      map['driverId'] = driverId;
    }
    if (driverUserId.isNotEmpty) {
      map['driverUserId'] = driverUserId;
    }
    if (driverVehiclePlate.isNotEmpty) {
      map['driverPlat'] = driverVehiclePlate;
    }
    return map;
  }
}

