import 'package:rideon/core/models/customer_models.dart';

/// Model data satu banner promo di Beranda dan halaman detail promo.
class PromoItemModel {
  final String id;
  final String imageAsset;
  final String? title;
  final String? voucherCode;
  final String description;
  final String serviceType;
  final String storeId;
  final String storeName;
  final String discountType;
  final int discountValue;
  final int minOrderAmount;
  final int maxDiscountAmount;
  final int quota;
  final int usedCount;
  final String endAt;

  const PromoItemModel({
    this.id = '',
    required this.imageAsset,
    this.title,
    this.voucherCode,
    this.description = '',
    this.serviceType = 'ALL',
    this.storeId = '',
    this.storeName = '',
    this.discountType = 'FIXED',
    this.discountValue = 0,
    this.minOrderAmount = 0,
    this.maxDiscountAmount = 0,
    this.quota = 0,
    this.usedCount = 0,
    this.endAt = '',
  });

  // Legacy demo uploads show unrelated offers or third-party ads. New uploads
  // have versioned URLs and should be rendered as returned by the API.
  static const _legacyDemoBanners = {
    '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/promo/banku20.jpg',
    '/uploads/promo-RideOn/flexride_hemat.jpg',
    '/uploads/promo-RideOn/flexsend_aman.jpg',
  };

  factory PromoItemModel.fromPromotion(
    PromotionItem p, {
    String fallbackBanner = '',
  }) {
    final bannerUrl = p.bannerUrl.trim();
    final path = Uri.tryParse(bannerUrl)?.path;
    return PromoItemModel(
      id: p.id,
      imageAsset: bannerUrl.isEmpty || _legacyDemoBanners.contains(path)
          ? fallbackBanner
          : bannerUrl,
      title: p.title,
      voucherCode: p.code,
      description: p.description,
      serviceType: p.serviceType,
      storeId: p.storeId,
      storeName: p.storeName,
      discountType: p.discountType,
      discountValue: p.discountValue,
      minOrderAmount: p.minOrderAmount,
      maxDiscountAmount: p.maxDiscountAmount,
      quota: p.quota,
      usedCount: p.usedCount,
      endAt: p.endAt,
    );
  }

  factory PromoItemModel.fromJson(Map<String, dynamic> json) => PromoItemModel(
        id: (json['id'] ?? '').toString(),
        imageAsset:
            (json['banner_url'] ?? json['image_url'] ?? '').toString(),
        title: json['title'] as String?,
        voucherCode:
            (json['code'] ?? json['voucher_code'])?.toString(),
        description: (json['description'] ?? '').toString(),
        serviceType: (json['service_type'] ?? 'ALL').toString().toUpperCase(),
        storeId: (json['store_id'] ?? '').toString(),
        storeName: (json['store_name'] ?? '').toString(),
        discountType: (json['discount_type'] ?? 'FIXED').toString(),
        discountValue: (json['discount_value'] as num?)?.toInt() ?? 0,
        minOrderAmount: (json['min_order_amount'] as num?)?.toInt() ?? 0,
        maxDiscountAmount: (json['max_discount_amount'] as num?)?.toInt() ?? 0,
        quota: (json['quota'] as num?)?.toInt() ?? 0,
        usedCount: (json['used_count'] as num?)?.toInt() ?? 0,
        endAt: (json['end_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'image_url': imageAsset,
        'banner_url': imageAsset,
        'title': title,
        'voucher_code': voucherCode,
        'description': description,
        'service_type': serviceType,
        'store_id': storeId,
        'store_name': storeName,
        'discount_type': discountType,
        'discount_value': discountValue,
        'min_order_amount': minOrderAmount,
        'max_discount_amount': maxDiscountAmount,
        'quota': quota,
        'used_count': usedCount,
        'end_at': endAt,
      };
}
