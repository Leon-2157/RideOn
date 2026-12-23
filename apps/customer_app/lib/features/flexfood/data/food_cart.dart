import 'package:flutter/foundation.dart';
import 'package:rideon/core/models/customer_models.dart';

/// Each revision owns its catalog snapshot. Never replace a missing option with
/// the first option (or silently drop a row) when the catalog changes.
class FoodCart {
  final PublicStore store;
  final List<CustomerOrderItem> items;

  FoodCart(this.store, [Iterable<CustomerOrderItem> rows = const []])
    : items = List.unmodifiable(rows);

  int get quantity => items.fold(0, (sum, row) => sum + row.qty);
  int get subtotal =>
      items.fold(0, (sum, row) => sum + row.qty * row.unitPrice);
  int count(String id) => items
      .where((row) => row.menuId == id)
      .fold(0, (sum, row) => sum + row.qty);

  PublicMenuItem? menu(String id) =>
      store.menus.where((m) => m.storeId == store.id && m.id == id).firstOrNull;

  static int? _price(PublicMenuItem menu, CustomerOrderItem row) {
    final custom = menu.customization;
    final group = custom?.variantGroup;
    var price = menu.price;
    if (row.variant.isNotEmpty) {
      final choice = group?.options
          .where((o) => o.label == row.variant)
          .firstOrNull;
      if (choice == null) return null;
      price += choice.price;
    } else if (group?.required == true) {
      return null;
    }
    for (final label in row.addons) {
      final option = custom?.addons.where((o) => o.label == label).firstOrNull;
      if (option == null) return null;
      price += option.price;
    }
    return price;
  }

  String? get problem {
    if (!store.isOpen) return 'Restoran tutup.';
    if (items.isEmpty) return 'Keranjang kosong.';
    for (final row in items) {
      final m = menu(row.menuId);
      if (m == null || !m.canOrder) return '${row.itemName} tidak tersedia.';
      if (count(row.menuId) > m.stock) {
        return 'Stok ${m.name} tersisa ${m.stock}.';
      }
      if (row.qty < 1 ||
          row.itemName != m.name ||
          row.unitPrice <= 0 ||
          _price(m, row) != row.unitPrice) {
        return 'Pilihan ${m.name} berubah. Hapus dan pilih ulang menu.';
      }
    }
    return null;
  }

  FoodCart add(CustomerOrderItem item) {
    final index = items.indexWhere(
      (row) =>
          row.menuId == item.menuId &&
          row.variant == item.variant &&
          listEquals(row.addons, item.addons) &&
          row.notes == item.notes &&
          row.unitPrice == item.unitPrice,
    );
    return index < 0
        ? FoodCart(store, [...items, item])
        : setQuantity(index, items[index].qty + item.qty);
  }

  FoodCart setQuantity(int index, int qty) {
    final rows = items.toList();
    if (qty <= 0) {
      rows.removeAt(index);
    } else {
      rows[index] = _copy(rows[index], qty: qty);
    }
    return FoodCart(store, rows);
  }

  FoodCart refreshed(PublicStore latest) {
    if (store.id != latest.id) throw ArgumentError('Restoran tidak cocok');
    final catalog = FoodCart(latest);
    return FoodCart(
      latest,
      items.map((row) {
        final m = catalog.menu(row.menuId);
        if (m == null) return row;
        return _copy(row, name: m.name, price: _price(m, row));
      }),
    );
  }

  static CustomerOrderItem _copy(
    CustomerOrderItem row, {
    int? qty,
    int? price,
    String? name,
  }) => CustomerOrderItem(
    menuId: row.menuId,
    itemName: name ?? row.itemName,
    unitPrice: price ?? row.unitPrice,
    qty: qty ?? row.qty,
    variant: row.variant,
    addons: row.addons,
    notes: row.notes,
  );
}
