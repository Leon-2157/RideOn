import 'dart:convert';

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
  final String customizationJson;
  final List<String> spiceLevels;
  final List<String> sugarOptions;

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
    this.customizationJson = '',
    this.spiceLevels = const [],
    this.sugarOptions = const [],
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
    final rawCustom = json['customization_json'];
    final customStr = rawCustom == null
        ? ''
        : (rawCustom is String ? rawCustom.trim() : jsonEncode(rawCustom));
    final parsedToppings = Map<String, int>.of(_parseToppings(json['toppings']));
    final spiceLevels = <String>[];
    final sugarOptions = <String>[];

    if (customStr.isNotEmpty && customStr != '{}' && customStr != 'null') {
      try {
        final decoded = jsonDecode(customStr);
        if (decoded is Map) {
          final vg = decoded['variant_group'];
          if (vg is Map) {
            final title = (vg['title'] ?? '').toString().toLowerCase();
            final opts = vg['options'] as List? ?? const [];
            final target = title.contains('gula') ? sugarOptions : spiceLevels;
            for (final o in opts) {
              final lbl = o is Map
                  ? (o['label'] ?? o['name'] ?? '').toString().trim()
                  : o.toString().trim();
              if (lbl.isNotEmpty) target.add(lbl);
            }
          }
          final addons = decoded['addons'] as List? ?? const [];
          if (parsedToppings.isEmpty) {
            for (final a in addons) {
              if (a is Map) {
                final lbl = (a['label'] ?? a['name'] ?? '').toString().trim();
                final p = a['price'] is num
                    ? (a['price'] as num).toInt()
                    : int.tryParse(a['price']?.toString() ?? '') ?? 0;
                if (lbl.isNotEmpty) parsedToppings[lbl] = p < 0 ? 0 : p;
              }
            }
          }
        }
      } catch (_) {}
    }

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
      toppings: parsedToppings,
      customizationJson: customStr,
      spiceLevels: spiceLevels,
      sugarOptions: sugarOptions,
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
        'customization_json': customizationJson,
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
      'spiceLevels': List<String>.of(spiceLevels),
      'sugarOptions': List<String>.of(sugarOptions),
      'customizationJson': customizationJson,
    };
    if (photoUrl.isNotEmpty) {
      map['image'] = photoUrl;
    }
    return map;
  }
}

