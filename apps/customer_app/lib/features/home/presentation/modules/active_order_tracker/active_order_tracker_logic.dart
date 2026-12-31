import 'package:flutter/material.dart';
import 'package:rideon/core/constants/app_assets.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';

extension ActiveOrderTrackerThemeX on BuildContext {
  bool get trackerIsDark => Theme.of(this).brightness == Brightness.dark;
  Color get trackerSurfaceCard =>
      trackerIsDark ? AppColors.surfaceDark : AppColors.white;
  Color get trackerSurfacePill =>
      trackerIsDark ? const Color(0xFF28234B) : const Color(0xFFF2EFFF);
  Color get trackerBorderSubtle =>
      trackerIsDark ? const Color(0xFF393460) : const Color(0xFFE2DCFE);
  Color get trackerTextPrimary =>
      trackerIsDark ? AppColors.white : AppColors.dark;
  Color get trackerTextSecondary =>
      trackerIsDark ? const Color(0xFFB3ADCE) : const Color(0xFF6B6680);
  Color get trackerAccentText =>
      trackerIsDark ? AppColors.secondary : AppColors.primary;
}

class DriverLiveCoordinate {
  final double lat;
  final double lng;
  final double? heading;

  const DriverLiveCoordinate({
    required this.lat,
    required this.lng,
    this.heading,
  });
}

class ActiveOrderTrackerLogic {
  ActiveOrderTrackerLogic._();

  static const Set<String> terminalStatuses = {
    'DELIVERED',
    'COMPLETED',
    'CANCELLED',
    'CANCELED',
    'FAILED',
    'EXPIRED',
    'REJECTED',
  };

  static bool isActiveStatus(String status) {
    final normalized = status.trim().toUpperCase();
    if (normalized.isEmpty) return false;
    return !terminalStatuses.contains(normalized);
  }

  static List<CustomerOrder> filterActiveOrders(List<CustomerOrder> orders) {
    return orders.where((o) => isActiveStatus(o.status)).toList();
  }

  static String serviceLabel(String serviceType) {
    final up = serviceType.trim().toUpperCase();
    if (up == 'FLEX_FOOD') return 'FlexFood';
    if (up == 'FLEX_SEND') return 'FlexSend';
    return 'FlexRide';
  }

  static String serviceWhiteIconAsset(String serviceType) {
    final up = serviceType.trim().toUpperCase();
    if (up == 'FLEX_FOOD') return AppAssets.icFlexFoodWhite;
    if (up == 'FLEX_SEND') return AppAssets.icFlexSendWhite;
    return AppAssets.icFlexRideWhite;
  }

  static String statusBadgeLabel(
    String serviceType,
    String status, {
    required bool hasDriver,
  }) {
    final up = status.trim().toUpperCase();
    final svc = serviceType.trim().toUpperCase();

    switch (up) {
      case 'IN_TRANSIT':
      case 'ON_THE_WAY':
      case 'PICKED_UP':
      case 'TALANGAN_CLAIMED':
        return svc == 'FLEX_FOOD' || svc == 'FLEX_SEND'
            ? 'Sedang mengantar'
            : 'Dalam perjalanan';
      case 'ARRIVED_AT_DROPOFF':
        return 'Tiba di tujuan';
      case 'SHOPPING':
        return 'Sedang berbelanja';
      case 'DRIVER_AT_PICKUP':
      case 'ARRIVED_AT_PICKUP':
        if (svc == 'FLEX_FOOD') return 'Driver di toko';
        if (svc == 'FLEX_SEND') return 'Driver di lokasi';
        return 'Driver di titik jemput';
      case 'DRIVER_ASSIGNED':
        if (svc == 'FLEX_FOOD') return 'Driver menuju toko';
        if (svc == 'FLEX_SEND') return 'Driver menuju lokasi';
        return 'Driver menuju jemput';
      case 'READY_FOR_PICKUP':
        return 'Siap diambil driver';
      case 'STORE_PREPARING':
      case 'COOKING':
      case 'CONFIRMED':
        return hasDriver ? 'Disiapkan toko' : 'Disiapkan & cari driver';
      case 'WAITING_STORE_CONFIRM':
        return 'Menunggu konfirmasi toko';
      case 'SEARCHING_DRIVER':
      case 'CREATED':
      default:
        return hasDriver ? 'Driver menuju lokasi' : 'Mencari driver';
    }
  }

  /// Returns stage 1..3 for the 3-segment progress bar:
  /// 1: Pesanan dibuat / disiapkan / mencari driver
  /// 2: Driver ditugaskan / menjemput / di toko / berbelanja
  /// 3: Sedang diantar ke tujuan
  static int progressStep(String status, {required bool hasDriver}) {
    final up = status.trim().toUpperCase();
    if (const {
      'IN_TRANSIT',
      'ON_THE_WAY',
      'PICKED_UP',
      'TALANGAN_CLAIMED',
      'ARRIVED_AT_DROPOFF',
    }.contains(up)) {
      return 3;
    }
    if (hasDriver ||
        const {
          'DRIVER_ASSIGNED',
          'DRIVER_AT_PICKUP',
          'ARRIVED_AT_PICKUP',
          'SHOPPING',
          'READY_FOR_PICKUP',
        }.contains(up)) {
      return 2;
    }
    return 1;
  }

  static String driverPrimaryText(CustomerOrder order) {
    final dName = order.driverName.trim();
    if (dName.isNotEmpty) return dName;
    final up = order.status.trim().toUpperCase();
    if (up == 'WAITING_STORE_CONFIRM' ||
        up == 'STORE_PREPARING' ||
        up == 'COOKING') {
      return order.storeName.trim().isNotEmpty
          ? order.storeName.trim()
          : 'Menunggu mitra driver';
    }
    return 'Mencari mitra driver';
  }

  static String orderSecondaryText(CustomerOrder order) {
    final vehicleParts = <String>[
      if (order.driverVehicleBrand.trim().isNotEmpty)
        order.driverVehicleBrand.trim(),
      if (order.driverPlate.trim().isNotEmpty) order.driverPlate.trim(),
    ];
    final svc = order.serviceType.trim().toUpperCase();

    String contextPart = '';
    if (svc == 'FLEX_FOOD') {
      final qty = order.items.fold<int>(0, (sum, i) => sum + i.qty);
      if (order.storeName.trim().isNotEmpty && qty > 0) {
        contextPart = '${order.storeName.trim()} ($qty item)';
      } else if (order.storeName.trim().isNotEmpty) {
        contextPart = order.storeName.trim();
      } else if (order.dropoffAddress.trim().isNotEmpty) {
        contextPart = order.dropoffAddress.trim();
      }
    } else if (order.dropoffAddress.trim().isNotEmpty) {
      contextPart = 'Tujuan: ${order.dropoffAddress.trim()}';
    } else if (order.pickupAddress.trim().isNotEmpty) {
      contextPart = order.pickupAddress.trim();
    }

    if (vehicleParts.isNotEmpty) {
      final vehicleInfo = vehicleParts.join(' • ');
      if (contextPart.isNotEmpty) {
        return '$vehicleInfo • $contextPart';
      }
      return vehicleInfo;
    }
    if (contextPart.isNotEmpty) return contextPart;
    return order.orderCode.trim().isNotEmpty
        ? 'Kode ${order.orderCode.trim()}'
        : 'Pesanan sedang diproses';
  }

  static CustomerOrder mergeRealtimePatch(
    CustomerOrder base,
    Map<dynamic, dynamic> raw,
  ) {
    final status = (raw['status'] ?? '').toString().trim();
    final dId = (raw['driver_id'] ?? '').toString().trim();
    final dName = (raw['driver_name'] ?? '').toString().trim();
    final dPlate =
        (raw['driver_plate'] ?? raw['driver_vehicle_plate'] ?? '')
            .toString()
            .trim();
    final dBrand = (raw['driver_vehicle_brand'] ?? '').toString().trim();
    final dAvatar = (raw['driver_avatar_url'] ?? '').toString().trim();

    return CustomerOrder(
      id: base.id,
      orderCode: base.orderCode,
      serviceType: base.serviceType,
      vehicleType: base.vehicleType,
      status: status.isNotEmpty ? status : base.status,
      paymentMethod: base.paymentMethod,
      paymentStatus: base.paymentStatus,
      customerId: base.customerId,
      customerName: base.customerName,
      driverId: dId.isNotEmpty ? dId : base.driverId,
      driverName: dName.isNotEmpty ? dName : base.driverName,
      driverPhone: base.driverPhone,
      driverAvatarUrl: dAvatar.isNotEmpty ? dAvatar : base.driverAvatarUrl,
      driverPlate: dPlate.isNotEmpty ? dPlate : base.driverPlate,
      driverVehicleBrand:
          dBrand.isNotEmpty ? dBrand : base.driverVehicleBrand,
      driverRating: base.driverRating,
      storeId: base.storeId,
      storeName: base.storeName,
      pickupAddress: base.pickupAddress,
      pickupLat: base.pickupLat,
      pickupLng: base.pickupLng,
      dropoffAddress: base.dropoffAddress,
      dropoffLat: base.dropoffLat,
      dropoffLng: base.dropoffLng,
      distanceKm: base.distanceKm,
      durationMin: base.durationMin,
      deliveryFee: base.deliveryFee,
      itemsSubtotal: base.itemsSubtotal,
      talanganEstAmount: base.talanganEstAmount,
      talanganActualAmount: base.talanganActualAmount,
      parkingFee: base.parkingFee,
      discountAmount: base.discountAmount,
      appServiceFee: base.appServiceFee,
      totalCustomerPay: base.totalCustomerPay,
      promoCode: base.promoCode,
      notes: base.notes,
      ratingDriverScore: base.ratingDriverScore,
      ratingStoreScore: base.ratingStoreScore,
      ratingComment: base.ratingComment,
      createdAt: base.createdAt,
      items: base.items,
      qris: base.qris,
    );
  }
}
