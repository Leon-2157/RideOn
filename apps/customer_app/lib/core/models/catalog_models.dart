import 'dart:convert';

class MenuCustomizationOption {
  final String label;
  final int price;

  const MenuCustomizationOption({
    required this.label,
    this.price = 0,
  });

  factory MenuCustomizationOption.fromJson(Map<String, dynamic> j) =>
      MenuCustomizationOption(
        label: (j['label'] ?? j['name'] ?? '').toString().trim(),
        price: (j['price'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'label': label,
        'price': price,
      };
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
        if (opt.label.isNotEmpty) opts.add(opt);
      } else if (entry is String && entry.trim().isNotEmpty) {
        opts.add(MenuCustomizationOption(label: entry.trim()));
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

  const MenuCustomization({
    this.variantGroup,
    this.addons = const [],
  });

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
      final parsed = MenuVariantGroup.fromJson(Map<String, dynamic>.from(rawVg));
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
        if (opt.label.isNotEmpty) addons.add(opt);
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

class PublicMenuItem {
  final String id;
  final String storeId;
  final String name;
  final String description;
  final String category;
  final int price;
  final String photoUrl;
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

  const PublicMenuItem({
    required this.id,
    required this.storeId,
    required this.name,
    this.description = '',
    this.category = 'Makanan',
    required this.price,
    this.photoUrl = '',
    this.customizationJson = '',
    this.isAvailable = true,
    this.stock = 100,
    this.storeName = '',
    this.storeAddress = '',
    this.storeLat = 5.2041,
    this.storeLng = 97.0638,
    this.storeIsOpen = true,
    this.ratingAvg = 0.0,
    this.soldCount = 0,
  });

  MenuCustomization? get customization =>
      MenuCustomization.tryParse(customizationJson);

  factory PublicMenuItem.fromJson(Map<String, dynamic> j) {
    final rawCustom = j['customization_json'];
    final customStr = rawCustom == null
        ? ''
        : (rawCustom is String ? rawCustom : jsonEncode(rawCustom));
    return PublicMenuItem(
      id: (j['id'] ?? '').toString(),
      storeId: (j['store_id'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      description: (j['description'] ?? '').toString(),
      category: (j['category'] ?? 'Makanan').toString(),
      price: (j['price'] as num?)?.toInt() ?? 0,
      photoUrl: (j['photo_url'] ?? '').toString(),
      customizationJson: customStr,
      isAvailable: j['is_available'] != false,
      stock: (j['stock'] as num?)?.toInt() ?? 100,
      storeName: (j['store_name'] ?? '').toString(),
      storeAddress: (j['store_address'] ?? '').toString(),
      storeLat: (j['store_lat'] as num?)?.toDouble() ?? 5.2041,
      storeLng: (j['store_lng'] as num?)?.toDouble() ?? 97.0638,
      storeIsOpen: j['store_is_open'] != false,
      ratingAvg: (j['rating_avg'] as num?)?.toDouble() ?? 0.0,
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
        'customization_json':
            customizationJson.isEmpty ? null : customizationJson,
        'is_available': isAvailable,
        'stock': stock,
        'store_name': storeName,
        'store_address': storeAddress,
        'store_lat': storeLat,
        'store_lng': storeLng,
        'store_is_open': storeIsOpen,
        'rating_avg': ratingAvg,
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
  final String avatarUrl;
  final bool isOpen;
  final String openTime;
  final String closeTime;
  final double ratingAvg;
  final List<PublicMenuItem> menus;

  String get profileLogo => logoUrl.isNotEmpty
      ? logoUrl
      : (avatarUrl.isNotEmpty ? avatarUrl : bannerUrl);

  const PublicStore({
    required this.id,
    this.userId = '',
    required this.storeName,
    this.category = 'Kuliner',
    this.description = '',
    this.address = '',
    this.lat = 5.2041,
    this.lng = 97.0638,
    this.bannerUrl = '',
    this.logoUrl = '',
    this.avatarUrl = '',
    this.isOpen = true,
    this.openTime = '08:00',
    this.closeTime = '22:00',
    this.ratingAvg = 0.0,
    this.menus = const [],
  });

  factory PublicStore.fromJson(Map<String, dynamic> j) => PublicStore(
        id: (j['id'] ?? '').toString(),
        userId: (j['user_id'] ?? '').toString(),
        storeName: (j['store_name'] ?? '').toString(),
        category: (j['category'] ?? 'Kuliner').toString(),
        description: (j['description'] ?? '').toString(),
        address: (j['address'] ?? '').toString(),
        lat: (j['lat'] as num?)?.toDouble() ?? 5.2041,
        lng: (j['lng'] as num?)?.toDouble() ?? 97.0638,
        bannerUrl: (j['banner_url'] ?? '').toString(),
        logoUrl: (j['logo_url'] ?? '').toString(),
        avatarUrl: (j['avatar_url'] ?? '').toString(),
        isOpen: j['is_open'] != false,
        openTime: (j['open_time'] ?? '08:00').toString(),
        closeTime: (j['close_time'] ?? '22:00').toString(),
        ratingAvg: (j['rating_avg'] as num?)?.toDouble() ?? 0.0,
        menus: (j['menus'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(PublicMenuItem.fromJson)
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
        'avatar_url': avatarUrl,
        'is_open': isOpen,
        'open_time': openTime,
        'close_time': closeTime,
        'rating_avg': ratingAvg,
        'menus': menus.map((e) => e.toJson()).toList(),
      };
}

class PromotionItem {
  final bool inWindow;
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
    this.inWindow = true,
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
    inWindow: j["in_window"] != false,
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
        isActive: j['is_active'] != false,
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
    'in_window': inWindow,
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
        isBestseller: j['is_bestseller'] != false,
        sortOrder: (j['sort_order'] as num?)?.toInt() ?? 0,
        isActive: j['is_active'] != false,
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
