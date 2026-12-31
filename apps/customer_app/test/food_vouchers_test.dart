import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/widgets/food_vouchers.dart';

void main() {
  const cart = {'s': (name: 'Warung', subtotal: 100000)};
  const offer = {
    'id': 'a',
    'store_id': 's',
    'percentage': true,
    'amount': 20,
    'cap': 20000,
    'minimum': 50000,
  };
  const promo = PromotionItem(
    id: 'p',
    code: 'APP10',
    title: 'Aplikasi',
    discountType: 'PERCENTAGE',
    discountValue: 10,
    minOrderAmount: 75000,
  );
  test('potongan aplikasi memakai sisa belanja setelah voucher toko', () {
    final pick = bestFoodVouchers(cart, [offer], [promo]);
    expect(pick.ids, ['a']);
    expect(pick.code, 'APP10');
    expect(appSaving(promo, 100000 - storeSaving(offer, 100000)), 8000);
  });
  test('minimum aplikasi dapat membuat promo tunggal paling hemat', () {
    const single = PromotionItem(
      id: 'b',
      code: 'HEMAT25',
      title: 'Hemat',
      discountValue: 25000,
      minOrderAmount: 90000,
    );
    final pick = bestFoodVouchers(cart, [offer], [single]);
    expect(pick.ids, isEmpty);
    expect(pick.code, 'HEMAT25');
  });
  test('pilih satu voucher per toko dengan subtotal masing-masing', () {
    final pick = bestFoodVouchers(
      {...cart, 't': (name: 'Kopi', subtotal: 20000)},
      [
        offer,
        {...offer, 'id': 'c', 'amount': 10},
        {...offer, 'id': 'b', 'store_id': 't', 'minimum': 0},
      ],
      [],
    );
    expect(pick.ids, ['a', 'b']);
    expect(storeSaving(offer, 49999), 0);
  });
}
