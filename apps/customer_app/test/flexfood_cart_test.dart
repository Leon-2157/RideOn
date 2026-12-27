import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/features/flexfood/data/flexfood_cart.dart';

void main() {
  group('FlexFoodCart', () {
    test('merges identical items and computes subtotals', () {
      final cart = FlexFoodCart();
      expect(
        cart.addItem(FlexFoodCartItem(
          menuId: 'm1',
          storeId: 's1',
          storeName: 'Toko A',
          title: 'Es Teh',
          unitPrice: 5000,
          qty: 2,
          notes: 'Less sugar',
        )),
        isTrue,
      );
      expect(
        cart.addItem(FlexFoodCartItem(
          menuId: 'm1',
          storeId: 's1',
          storeName: 'Toko A',
          title: 'Es Teh',
          unitPrice: 5000,
          qty: 1,
          notes: 'Less sugar',
        )),
        isTrue,
      );
      expect(cart.items.length, 1);
      expect(cart.totalQty, 3);
      expect(cart.itemsSubtotal, 15000);
      expect(cart.extraStoreFee, 0);
    });

    test('allows up to 3 stores and blocks 4th store', () {
      final cart = FlexFoodCart();
      for (int i = 1; i <= 3; i++) {
        expect(
          cart.addItem(FlexFoodCartItem(
            menuId: 'm$i',
            storeId: 's$i',
            storeName: 'Toko $i',
            title: 'Menu $i',
            unitPrice: 10000,
            qty: 1,
          )),
          isTrue,
        );
      }
      expect(cart.storeCount, 3);
      expect(cart.extraStoreCount, 2);
      expect(cart.extraStoreFee, 4000);

      // 4th store blocked
      expect(
        cart.addItem(FlexFoodCartItem(
          menuId: 'm4',
          storeId: 's4',
          storeName: 'Toko 4',
          title: 'Menu 4',
          unitPrice: 10000,
          qty: 1,
        )),
        isFalse,
      );
      expect(cart.storeCount, 3);
    });

    test('picks farthest store from dropoff', () {
      final cart = FlexFoodCart();
      cart.addItem(FlexFoodCartItem(
        menuId: 'm1',
        storeId: 's-near',
        storeName: 'Toko Dekat',
        storeLat: 5.18,
        storeLng: 97.14,
        title: 'Menu Near',
        unitPrice: 10000,
        qty: 1,
      ));
      cart.addItem(FlexFoodCartItem(
        menuId: 'm2',
        storeId: 's-far',
        storeName: 'Toko Jauh',
        storeLat: 5.25,
        storeLng: 97.20,
        title: 'Menu Far',
        unitPrice: 12000,
        qty: 1,
      ));
      final farthest = cart.farthestStoreItem(5.17, 97.13);
      expect(farthest?.storeId, 's-far');
    });
  });
}
