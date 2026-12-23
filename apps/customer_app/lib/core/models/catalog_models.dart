import 'dart:convert';

class MenuCustomizationOption {
  final String label;
  final int price;

  const MenuCustomizationOption({required this.label, this.price = 0});

  factory MenuCustomizationOption.fromJson(Map<String, dynamic> j) =>
      MenuCustomizationOption(
        label: (j['label'] ?? j['name'] ?? '').toString(),
        price: (j['price'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {'label': label, 'price': price};
}

class MenuVariantGroup {
  final String title;
  final bool required;
  final List<MenuCustomizationOption> options;

  const MenuVariantGroup({
    required this.title,
    this.required = true,
    required this.options,
  });

  factory MenuVariantGroup.fromJson(Map<String, dynamic> j) {
    final rawOpts = j['options'] as List? ?? const [];
    final opts = <MenuCustomizationOption>[];
    for (final entry in rawOpts) {
      if (entry is Map) {
        final opt = MenuCustomizationOption.fromJson(
          Map<String, dynamic>.from(entry),
        );
        if (opt.label.trim().isNotEmpty) opts.add(opt);
      } else if (entry is String && entry.trim().isNotEmpty) {
        opts.add(MenuCustomizationOption(label: entry));
      }
    }
    return MenuVariantGroup(
      title: (j['title'] ?? 'Pilihan').toString().trim(),
      required: j['required'] != false,
      options: opts,
    );
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'required': required,
    'options': options.map((e) => e.toJson()).toList(),
  };
}

class MenuCustomization {
  final MenuVariantGroup? variantGroup;
  final List<MenuCustomizationOption> addons;

  const MenuCustomization({this.variantGroup, this.addons = const []});

  bool get hasVariantGroup =>
      variantGroup != null && variantGroup!.options.isNotEmpty;

  bool get hasAddons => addons.isNotEmpty;

  bool get isEmpty => !hasVariantGroup && !hasAddons;

  static MenuCustomization? tryParse(dynamic raw) {
    if (raw == null) return null;
    if (raw is MenuCustomization) return raw;
    Map<String, dynamic>? map;
    if (raw is Map) {
      map = Map<String, dynamic>.from(raw);
    } else if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed == '{}' || trimmed == 'null') return null;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          map = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {
        return null;
      }
    }
    if (map == null || map.isEmpty) return null;

    MenuVariantGroup? variantGroup;
    final rawVg = map['variant_group'];
    if (rawVg is Map) {
      final parsed = MenuVariantGroup.fromJson(
        Map<String, dynamic>.from(rawVg),
      );
      if (parsed.options.isNotEmpty) {
        variantGroup = parsed;
      }
    }

    final rawAddons = map['addons'] as List? ?? const [];
    final addons = <MenuCustomizationOption>[];
    for (final entry in rawAddons) {
      if (entry is Map) {
        final opt = MenuCustomizationOption.fromJson(
          Map<String, dynamic>.from(entry),
        );
        if (opt.label.trim().isNotEmpty) addons.add(opt);
      }
    }

    final result = MenuCustomization(
      variantGroup: variantGroup,
      addons: addons,
    );
    return result.isEmpty ? null : result;
  }

  Map<String, dynamic> toJson() => {
    if (variantGroup != null) 'variant_group': variantGroup!.toJson(),
    'addons': addons.map((e) => e.toJson()).toList(),
  };

  String toJsonString() => jsonEncode(toJson());
}

class MenuImage {
  final String id;
  final String imageUrl;
  final int sortOrder;
  final bool isPrimary;

  const MenuImage({
    required this.id,
    required this.imageUrl,
    required this.sortOrder,
    required this.isPrimary,
  });

  factory MenuImage.fromJson(Map<String, dynamic> j) => MenuImage(
    id: (j['id'] ?? '').toString(),
    imageUrl: switch (j['image_url']) {
      final String url => url.trim(),
      _ => '',
    },
    sortOrder: switch (j['sort_order']) {
      final num order => order.toInt(),
      _ => 0,
    },
    isPrimary: j['is_primary'] == true || j['is_primary'] == 1,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'image_url': imageUrl,
    'sort_order': sortOrder,
    'is_primary': isPrimary,
  };
}

String catalogMenuCategory(String raw) => switch (raw.trim().toLowerCase()) {
  'makanan' || 'makanan utama' => 'Makanan',
  'minuman' => 'Minuman',
  'cemilan' || 'camilan' => 'Cemilan',
  _ => raw.trim(),
};

String catalogRatingLabel(double average, int count) =>
    count > 0 && average >= 1 && average <= 5
    ? '${average.toStringAsFixed(1)} ($count ulasan)'
    : 'Belum ada ulasan';

class PublicMenuItem {
  final String id;
  final String storeId;
  final String name;
  final String description;
  final String category;
  final int price;
  final String photoUrl;
  final String thumbnailUrl;
  final List<MenuImage> images;
  final int? reportedImageCount;
  final String customizationJson;
  final bool isAvailable;
  final int stock;
  final String storeName;
  final String storeAddress;
  final double storeLat;
  final double storeLng;
  final bool storeIsOpen;
  final double ratingAvg;
  final int soldCount;
  final int storeRatingCount;
  final bool availabilityKnown;

  const PublicMenuItem({
    required this.id,
    required this.storeId,
    required this.name,
    this.description = '',
    this.category = 'Makanan',
    required this.price,
    this.photoUrl = '',
    this.thumbnailUrl = '',
    this.images = const [],
    this.reportedImageCount,
    this.customizationJson = '',
    this.isAvailable = true,
    this.stock = 0,
    this.storeName = '',
    this.storeAddress = '',
    this.storeLat = 0,
    this.storeLng = 0,
    this.storeIsOpen = true,
    this.ratingAvg = 0,
    this.soldCount = 0,
    this.storeRatingCount = 0,
    this.availabilityKnown = true,
  });

  bool get canOrder =>
      availabilityKnown &&
      storeIsOpen &&
      isAvailable &&
      stock > 0 &&
      price > 0 &&
      id.trim().isNotEmpty &&
      storeId.trim().isNotEmpty &&
      name.trim().isNotEmpty;

  int get imageCount =>
      reportedImageCount ??
      (images.isNotEmpty ? images.length : (photoUrl.isEmpty ? 0 : 1));

  String get coverImageUrl {
    for (final image in images) {
      if (image.isPrimary) return image.imageUrl;
    }
    return images.isEmpty ? photoUrl : images.first.imageUrl;
  }

  String get cardImageUrl =>
      thumbnailUrl.isEmpty ? coverImageUrl : thumbnailUrl;

  List<String> get galleryImageUrls =>
      images.map((image) => image.imageUrl).toList();

  MenuCustomization? get customization =>
      MenuCustomization.tryParse(customizationJson);

  factory PublicMenuItem.fromJson(Map<String, dynamic> j) {
    final rawCustom = j['customization_json'];
    final customStr = rawCustom == null
        ? ''
        : (rawCustom is String ? rawCustom : jsonEncode(rawCustom));
    final rawImages = j['images'];
    final images = rawImages is List
        ? rawImages
              .whereType<Map<String, dynamic>>()
              .map(MenuImage.fromJson)
              .where((image) => image.imageUrl.isNotEmpty)
              .toList()
        : <MenuImage>[];
    images.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return PublicMenuItem(
      id: (j['id'] ?? '').toString(),
      storeId: (j['store_id'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      description: (j['description'] ?? '').toString(),
      category: catalogMenuCategory((j['category'] ?? '').toString()),
      price: j['price'] is int ? j['price'] as int : 0,
      photoUrl: (j['photo_url'] ?? '').toString().trim(),
      thumbnailUrl: (j['thumbnail_url'] ?? '').toString().trim(),
      images: List.unmodifiable(images.take(5)),
      reportedImageCount: (j['image_count'] as num?)?.toInt(),
      customizationJson: customStr,
      isAvailable: j['is_available'] == true,
      stock: j['stock'] is int ? j['stock'] as int : 0,
      storeName: (j['store_name'] ?? '').toString(),
      storeAddress: (j['store_address'] ?? '').toString(),
      storeLat: (j['store_lat'] as num?)?.toDouble() ?? 0,
      storeLng: (j['store_lng'] as num?)?.toDouble() ?? 0,
      storeIsOpen: j['store_is_open'] == true,
      ratingAvg: (j['store_rating_avg'] as num?)?.toDouble() ?? 0,
      storeRatingCount: (j['store_rating_count'] as num?)?.toInt() ?? 0,
      availabilityKnown:
          j['is_available'] is bool &&
          j['stock'] is int &&
          j['store_is_open'] is bool,
      soldCount: (j['sold_count'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'store_id': storeId,
    'name': name,
    'description': description,
    'category': category,
    'price': price,
    'photo_url': photoUrl,
    if (thumbnailUrl.isNotEmpty) 'thumbnail_url': thumbnailUrl,
    'images': images.map((image) => image.toJson()).toList(),
    'image_count': imageCount,
    'customization_json': customizationJson.isEmpty ? null : customizationJson,
    'is_available': isAvailable,
    'stock': stock,
    'store_name': storeName,
    'store_address': storeAddress,
    'store_lat': storeLat,
    'store_lng': storeLng,
    'store_is_open': storeIsOpen,
    'store_rating_avg': ratingAvg,
    'store_rating_count': storeRatingCount,
    'sold_count': soldCount,
  };
}

class PublicStore {
  final String id;
  final String userId;
  final String storeName;
  final String category;
  final String description;
  final String address;
  final double lat;
  final double lng;
  final String bannerUrl;
  final String logoUrl;
  final bool isOpen;
  final String openTime;
  final String closeTime;
  final double ratingAvg;
  final int ratingCount;
  final bool statusKnown;
  String get ratingLabel => catalogRatingLabel(ratingAvg, ratingCount);
  String get statusLabel => !statusKnown
      ? 'Status belum tersedia'
      : isOpen
      ? 'Buka'
      : 'Tutup';
  final List<PublicMenuItem> menus;

  const PublicStore({
    required this.id,
    this.userId = '',
    required this.storeName,
    this.category = 'Kuliner',
    this.description = '',
    this.address = '',
    this.lat = 0,
    this.lng = 0,
    this.bannerUrl = '',
    this.logoUrl = '',
    this.isOpen = true,
    this.openTime = '08:00',
    this.closeTime = '22:00',
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.statusKnown = true,
    this.menus = const [],
  });

  factory PublicStore.fromJson(Map<String, dynamic> j) => PublicStore(
    id: (j['id'] ?? '').toString(),
    userId: (j['user_id'] ?? '').toString(),
    storeName: (j['store_name'] ?? '').toString(),
    category: (j['category'] ?? '').toString(),
    description: (j['description'] ?? '').toString(),
    address: (j['address'] ?? '').toString(),
    lat: (j['lat'] as num?)?.toDouble() ?? 0,
    lng: (j['lng'] as num?)?.toDouble() ?? 0,
    bannerUrl: (j['banner_url'] ?? '').toString(),
    logoUrl: (j['logo_url'] ?? '').toString(),
    isOpen: j['is_open'] == true,
    openTime: (j['open_time'] ?? '').toString(),
    closeTime: (j['close_time'] ?? '').toString(),
    ratingAvg: (j['rating_avg'] as num?)?.toDouble() ?? 0,
    ratingCount: (j['rating_count'] as num?)?.toInt() ?? 0,
    statusKnown: j['is_open'] is bool,
    menus: (j['menus'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(
          (menu) => PublicMenuItem.fromJson({
            ...menu,
            'store_is_open': j['is_open'] is bool
                ? j['is_open'] == true &&
                      (menu['store_is_open'] == null ||
                          menu['store_is_open'] == true)
                : null,
          }),
        )
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'store_name': storeName,
    'category': category,
    'description': description,
    'address': address,
    'lat': lat,
    'lng': lng,
    'banner_url': bannerUrl,
    'logo_url': logoUrl,
    'is_open': isOpen,
    'open_time': openTime,
    'close_time': closeTime,
    'rating_avg': ratingAvg,
    'rating_count': ratingCount,
    'menus': menus.map((e) => e.toJson()).toList(),
  };
}

class PromotionItem {
  final String id;
  final String code;
  final String title;
  final String description;
  final String serviceType;
  final String storeId;
  final String storeName;
  final String bannerUrl;
  final String discountType;
  final int discountValue;
  final int minOrderAmount;
  final int maxDiscountAmount;
  final int quota;
  final int usedCount;
  final bool isActive;
  final String startAt;
  final String endAt;

  const PromotionItem({
    required this.id,
    required this.code,
    required this.title,
    this.description = '',
    this.serviceType = 'ALL',
    this.storeId = '',
    this.storeName = '',
    this.bannerUrl = '',
    this.discountType = 'FIXED',
    this.discountValue = 0,
    this.minOrderAmount = 0,
    this.maxDiscountAmount = 0,
    this.quota = 0,
    this.usedCount = 0,
    this.isActive = true,
    this.startAt = '',
    this.endAt = '',
  });

  bool get hasStoreTarget => storeId.trim().isNotEmpty;

  factory PromotionItem.fromJson(Map<String, dynamic> j) => PromotionItem(
    id: (j['id'] ?? '').toString(),
    code: (j['code'] ?? '').toString(),
    title: (j['title'] ?? '').toString(),
    description: (j['description'] ?? '').toString(),
    serviceType: (j['service_type'] ?? 'ALL').toString().toUpperCase(),
    storeId: (j['store_id'] ?? '').toString(),
    storeName: (j['store_name'] ?? '').toString(),
    bannerUrl: (j['banner_url'] ?? '').toString(),
    discountType: (j['discount_type'] ?? 'FIXED').toString(),
    discountValue: (j['discount_value'] as num?)?.toInt() ?? 0,
    minOrderAmount: (j['min_order_amount'] as num?)?.toInt() ?? 0,
    maxDiscountAmount: (j['max_discount_amount'] as num?)?.toInt() ?? 0,
    quota: (j['quota'] as num?)?.toInt() ?? 0,
    usedCount: (j['used_count'] as num?)?.toInt() ?? 0,
    isActive: j['is_active'] == true,
    startAt: (j['start_at'] ?? '').toString(),
    endAt: (j['end_at'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'code': code,
    'title': title,
    'description': description,
    'service_type': serviceType,
    'store_id': storeId.isEmpty ? null : storeId,
    'store_name': storeName,
    'banner_url': bannerUrl,
    'discount_type': discountType,
    'discount_value': discountValue,
    'min_order_amount': minOrderAmount,
    'max_discount_amount': maxDiscountAmount,
    'quota': quota,
    'used_count': usedCount,
    'is_active': isActive,
    'start_at': startAt,
    'end_at': endAt,
  };
}

class TourismDestination {
  final String id;
  final String title;
  final String subtitle;
  final String locationLabel;
  final String description;
  final String imageUrl;
  final double lat;
  final double lng;
  final bool isBestseller;
  final int sortOrder;
  final bool isActive;

  const TourismDestination({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.locationLabel = '',
    this.description = '',
    this.imageUrl = '',
    this.lat = 0,
    this.lng = 0,
    this.isBestseller = true,
    this.sortOrder = 0,
    this.isActive = true,
  });

  factory TourismDestination.fromJson(Map<String, dynamic> j) =>
      TourismDestination(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        subtitle: (j['subtitle'] ?? '').toString(),
        locationLabel: (j['location_label'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        imageUrl: (j['image_url'] ?? '').toString(),
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lng: (j['lng'] as num?)?.toDouble() ?? 0,
        isBestseller: j['is_bestseller'] == true,
        sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
        isActive: j['is_active'] == true,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'location_label': locationLabel,
    'description': description,
    'image_url': imageUrl,
    'lat': lat,
    'lng': lng,
    'is_bestseller': isBestseller,
    'sort_order': sortOrder,
    'is_active': isActive,
  };
}

class UserFavorite {
  final String id;
  final String userId;
  final String targetType;
  final String storeId;
  final String menuId;
  final String createdAt;

  const UserFavorite({
    required this.id,
    required this.userId,
    required this.targetType,
    this.storeId = '',
    this.menuId = '',
    this.createdAt = '',
  });

  factory UserFavorite.fromJson(Map<String, dynamic> j) => UserFavorite(
    id: (j['id'] ?? '').toString(),
    userId: (j['user_id'] ?? '').toString(),
    targetType: (j['target_type'] ?? 'MENU').toString(),
    storeId: (j['store_id'] ?? '').toString(),
    menuId: (j['menu_id'] ?? '').toString(),
    createdAt: (j['created_at'] ?? '').toString(),
  );
}
