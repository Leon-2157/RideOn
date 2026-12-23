/// Model data satu item makanan/minuman di section Pilihan Terlaris.
class FoodItemModel {
  final String menuId;
  final String storeId;
  final String title;
  final String description;
  final String storeName;
  final String category;
  final String price;
  final int priceInt;
  final String imageAsset;
  final List<String> galleryImageUrls;
  final String customizationJson;
  final String rating;
  final bool isFavorite;
  final String favoriteId;
  final int stock;
  final String storeAddress;
  final double storeLat;
  final double storeLng;

  const FoodItemModel({
    this.menuId = '',
    this.storeId = '',
    required this.title,
    required this.description,
    this.storeName = '',
    this.category = 'Makanan',
    required this.price,
    this.priceInt = 0,
    required this.imageAsset,
    this.galleryImageUrls = const [],
    this.customizationJson = '',
    this.rating = '',
    this.isFavorite = false,
    this.favoriteId = '',
    this.stock = 0,
    this.storeAddress = '',
    this.storeLat = 0,
    this.storeLng = 0,
  });

  FoodItemModel copyWith({
    String? menuId,
    String? storeId,
    String? title,
    String? description,
    String? storeName,
    String? category,
    String? price,
    int? priceInt,
    String? imageAsset,
    String? customizationJson,
    String? rating,
    bool? isFavorite,
    String? favoriteId,
    double? storeLat,
    double? storeLng,
  }) {
    return FoodItemModel(
      menuId: menuId ?? this.menuId,
      storeId: storeId ?? this.storeId,
      title: title ?? this.title,
      description: description ?? this.description,
      storeName: storeName ?? this.storeName,
      category: category ?? this.category,
      price: price ?? this.price,
      priceInt: priceInt ?? this.priceInt,
      imageAsset: imageAsset ?? this.imageAsset,
      galleryImageUrls: galleryImageUrls,
      customizationJson: customizationJson ?? this.customizationJson,
      rating: rating ?? this.rating,
      isFavorite: isFavorite ?? this.isFavorite,
      favoriteId: favoriteId ?? this.favoriteId,
      stock: stock,
      storeAddress: storeAddress,
      storeLat: storeLat ?? this.storeLat,
      storeLng: storeLng ?? this.storeLng,
    );
  }

  factory FoodItemModel.fromJson(Map<String, dynamic> json) {
    final priceVal = (json['price'] as num?)?.toInt() ?? 0;
    final formattedPrice =
        (json['formatted_price'] as String?) ??
        'Rp ${priceVal.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.')}';
    return FoodItemModel(
      menuId: (json['id'] ?? json['menu_id'] ?? '').toString(),
      storeId: (json['store_id'] ?? '').toString(),
      title: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      storeName: (json['store_name'] ?? '').toString(),
      category: (json['category'] ?? 'Makanan').toString(),
      price: formattedPrice,
      priceInt: priceVal,
      imageAsset: (json['image_url'] ?? json['photo_url'] ?? '').toString(),
      customizationJson: (json['customization_json'] ?? '').toString(),
      rating: (json['rating'] ?? '').toString(),
      isFavorite: json['is_favorite'] == true,
      favoriteId: (json['favorite_id'] ?? '').toString(),
      stock: (json['stock'] as num?)?.toInt() ?? 0,
      storeAddress: (json['store_address'] ?? '').toString(),
      storeLat: (json['store_lat'] as num?)?.toDouble() ?? 0,
      storeLng: (json['store_lng'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'menu_id': menuId,
    'store_id': storeId,
    'name': title,
    'description': description,
    'store_name': storeName,
    'category': category,
    'price': priceInt,
    'formatted_price': price,
    'image_url': imageAsset,
    'customization_json': customizationJson,
    'rating': rating,
    'is_favorite': isFavorite,
    'stock': stock,
    'store_address': storeAddress,
    'store_lat': storeLat,
    'store_lng': storeLng,
  };
}
