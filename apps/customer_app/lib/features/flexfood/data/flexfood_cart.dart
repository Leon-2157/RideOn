import 'dart:math' as math;

class FlexFoodCartItem {
  final String menuId;
  final String storeId;
  final String storeName;
  final double storeLat;
  final double storeLng;
  final String title;
  final String image;
  final int unitPrice;
  int qty;
  final String notes;

  FlexFoodCartItem({
    required this.menuId,
    required this.storeId,
    required this.storeName,
    this.storeLat = 0,
    this.storeLng = 0,
    required this.title,
    this.image = '',
    required this.unitPrice,
    required this.qty,
    this.notes = '',
  });

  int get lineTotal => unitPrice * qty;

  String get mergeKey =>
      '${storeId.trim()}|${menuId.trim()}|${title.trim().toLowerCase()}|$unitPrice|${notes.trim().toLowerCase()}';
}

class FlexFoodCart {
  static const int maxStores = 3;
  static const int extraStoreFeePerStore = 2000;

  final List<FlexFoodCartItem> _items = [];

  List<FlexFoodCartItem> get items => List.unmodifiable(_items);

  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;

  int get totalQty => _items.fold(0, (sum, e) => sum + e.qty);
  int get itemsSubtotal => _items.fold(0, (sum, e) => sum + e.lineTotal);

  List<String> get uniqueStoreIds {
    final seen = <String>{};
    final out = <String>[];
    for (final item in _items) {
      final key = item.storeId.trim().isNotEmpty
          ? item.storeId.trim()
          : item.storeName.trim();
      if (seen.add(key)) out.add(key);
    }
    return out;
  }

  int get storeCount => uniqueStoreIds.length;
  int get extraStoreCount => storeCount > 1 ? storeCount - 1 : 0;
  int get extraStoreFee => extraStoreCount * extraStoreFeePerStore;

  bool containsStore(String storeId, String storeName) {
    final key = storeId.trim().isNotEmpty ? storeId.trim() : storeName.trim();
    return uniqueStoreIds.contains(key);
  }

  bool canAddStore(String storeId, String storeName) {
    if (containsStore(storeId, storeName)) return true;
    return storeCount < maxStores;
  }

  Map<String, List<FlexFoodCartItem>> get groupedByStore {
    final map = <String, List<FlexFoodCartItem>>{};
    for (final item in _items) {
      final key = item.storeId.trim().isNotEmpty
          ? item.storeId.trim()
          : item.storeName.trim();
      map.putIfAbsent(key, () => []).add(item);
    }
    return map;
  }

  /// Returns `false` if adding this item would exceed [maxStores].
  bool addItem(FlexFoodCartItem newItem) {
    if (!canAddStore(newItem.storeId, newItem.storeName)) {
      return false;
    }
    final idx = _items.indexWhere((e) => e.mergeKey == newItem.mergeKey);
    if (idx >= 0) {
      _items[idx].qty += newItem.qty;
    } else {
      _items.add(newItem);
    }
    return true;
  }

  void updateQtyAt(int index, int delta) {
    if (index < 0 || index >= _items.length) return;
    final next = _items[index].qty + delta;
    if (next <= 0) {
      _items.removeAt(index);
    } else {
      _items[index].qty = next;
    }
  }

  void removeAt(int index) {
    if (index < 0 || index >= _items.length) return;
    _items.removeAt(index);
  }

  void clear() {
    _items.clear();
  }

  String get combinedStoreNames {
    final seen = <String>{};
    final names = <String>[];
    for (final item in _items) {
      final n = item.storeName.trim();
      if (n.isNotEmpty && seen.add(n)) names.add(n);
    }
    if (names.isEmpty) return '';
    return names.join(' • ');
  }

  /// Picks the store item farthest from dropoff (fallback: first item).
  FlexFoodCartItem? farthestStoreItem(double dropoffLat, double dropoffLng) {
    if (_items.isEmpty) return null;
    if (dropoffLat == 0 && dropoffLng == 0) return _items.first;
    FlexFoodCartItem best = _items.first;
    double bestDist = -1;
    for (final item in _items) {
      if (item.storeLat == 0 && item.storeLng == 0) continue;
      final d = _haversineKm(item.storeLat, item.storeLng, dropoffLat, dropoffLng);
      if (d > bestDist) {
        bestDist = d;
        best = item;
      }
    }
    return best;
  }

  static double _haversineKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return r * c;
  }
}
