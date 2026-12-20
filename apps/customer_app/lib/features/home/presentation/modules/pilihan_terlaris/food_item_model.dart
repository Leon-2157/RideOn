/// Model data satu item makanan/minuman di section Pilihan Terlaris.
class FoodItemModel {
  final String? id;
  final String title;
  final String description;
  final String storeName;
  final String category;
  final String price;
  final int priceInt;
  final String imageAsset;
  final String customizationJson;
  final String rating;
  final bool isFavorite;
  final String favoriteId;
  final double storeLat;
  final double storeLng;

  const FoodItemModel({
    this.id,
    required this.title,
    required this.description,
    this.storeName = '',
    this.category = 'Makanan',
    required this.price,
    this.priceInt = 0,
    required this.imageAsset,
    this.customizationJson = '',
    this.rating = '4.9',
    this.isFavorite = false,
    this.favoriteId = '',
    this.storeLat = 0,
    this.storeLng = 0,
  });

  FoodItemModel copyWith({
    String? id,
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
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      storeName: storeName ?? this.storeName,
      category: category ?? this.category,
      price: price ?? this.price,
      priceInt: priceInt ?? this.priceInt,
      imageAsset: imageAsset ?? this.imageAsset,
      customizationJson: customizationJson ?? this.customizationJson,
      rating: rating ?? this.rating,
      isFavorite: isFavorite ?? this.isFavorite,
      favoriteId: favoriteId ?? this.favoriteId,
      storeLat: storeLat ?? this.storeLat,
      storeLng: storeLng ?? this.storeLng,
    );
  }

  /// Factory untuk integrasi REST API:
  factory FoodItemModel.fromJson(Map<String, dynamic> json) => FoodItemModel(
        id: json['id'] as String?,
        title: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        price: json['formatted_price'] as String? ?? '',
        imageAsset: json['image_url'] as String? ?? '',
        rating: json['rating'] as String? ?? '4.9',
        isFavorite: json['is_favorite'] as bool? ?? false,
      );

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
        'store_lat': storeLat,
        'store_lng': storeLng,
      };
}
