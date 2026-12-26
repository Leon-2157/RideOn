class StoreMenuModel {
  final String id;
  final String storeId;
  final String name;
  final String description;
  final String category;
  final int price;
  final String photoUrl;
  final bool isAvailable;
  final int stock;
  final Map<String, int> toppings;

  const StoreMenuModel({
    required this.id,
    required this.storeId,
    required this.name,
    required this.description,
    required this.category,
    required this.price,
    required this.photoUrl,
    required this.isAvailable,
    this.stock = 100,
    this.toppings = const {},
  });

  static Map<String, int> _parseToppings(dynamic raw) {
    if (raw is! Map) return const {};
    final out = <String, int>{};
    raw.forEach((key, value) {
      final name = key.toString().trim();
      if (name.isEmpty) return;
      final price = value is num
          ? value.toInt()
          : int.tryParse(value?.toString() ?? '') ?? 0;
      out[name] = price < 0 ? 0 : price;
    });
    return out;
  }

  factory StoreMenuModel.fromJson(Map<String, dynamic> json) {
    return StoreMenuModel(
      id: (json['id'] ?? '').toString(),
      storeId: (json['store_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? json['desc'] ?? '').toString(),
      category: (json['category'] ?? 'Makanan Utama').toString(),
      price: (json['price'] as num?)?.toInt() ?? 0,
      photoUrl: (json['photo_url'] ?? json['image'] ?? '').toString(),
      isAvailable: json['is_available'] == null
          ? (json['isAvailable'] != false)
          : (json['is_available'] == true || json['is_available'] == 1),
      stock: (json['stock'] as num?)?.toInt() ?? 100,
      toppings: _parseToppings(json['toppings']),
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
        'is_available': isAvailable,
        'stock': stock,
        'toppings': toppings,
      };

  Map<String, dynamic> toScreenMap() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'category': category,
      'desc': description,
      'price': price,
      'isAvailable': isAvailable,
      'toppings': Map<String, int>.of(toppings),
    };
    if (photoUrl.isNotEmpty) {
      map['image'] = photoUrl;
    }
    return map;
  }
}

