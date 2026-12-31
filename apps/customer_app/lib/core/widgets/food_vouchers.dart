import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show mapEquals;

import '../services/customer_api_service.dart';
import '../models/customer_models.dart';
import 'voucher_banner.dart';

class RestaurantVouchers extends StatefulWidget {
  const RestaurantVouchers(this.storeId, {super.key});
  final String storeId;
  @override
  State<RestaurantVouchers> createState() => _RestaurantVouchersState();
}

class _RestaurantVouchersState extends State<RestaurantVouchers> {
  late Future<List<VoucherData>> vouchers = CustomerApiService().storeVouchers(
    widget.storeId,
  );
  @override
  void didUpdateWidget(RestaurantVouchers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId != widget.storeId) {
      vouchers = CustomerApiService().storeVouchers(widget.storeId);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: vouchers,
    builder: (context, snapshot) {
      final entries = snapshot.data;
      if (entries == null ||
          entries.isEmpty ||
          snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: VoucherSlides(
          key: ValueKey(widget.storeId),
          entries,
          resolve: CustomerApiService().resolveUrl,
          onTap: (v) => showModalBottomSheet<void>(
            context: context,
            builder: (_) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    VoucherBanner(v, resolve: CustomerApiService().resolveUrl),
                    const SizedBox(height: 12),
                    const Text(
                      'Berlaku untuk semua makanan dan minuman toko ini. Pilih voucher saat checkout selama anggaran tersedia.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

typedef VoucherSelection = ({List<String> ids, String code});
typedef VoucherCart = Map<String, ({String name, int subtotal})>;

int storeSaving(VoucherData v, int subtotal) {
  if (subtotal < v['minimum']) return 0;
  final int amount = v['amount'];
  if (v['percentage'] == true) {
    return (subtotal * amount ~/ 100).clamp(0, v['cap'] as int).toInt();
  }
  return amount.clamp(0, subtotal).toInt();
}

int appSaving(PromotionItem promo, int subtotal) {
  if (subtotal < promo.minOrderAmount) return 0;
  var n = promo.discountType == 'PERCENTAGE'
      ? subtotal * promo.discountValue ~/ 100
      : promo.discountValue;
  if (promo.maxDiscountAmount > 0 && n > promo.maxDiscountAmount) {
    n = promo.maxDiscountAmount;
  }
  return n.clamp(0, subtotal).toInt();
}

// One choice per store, plus the option to skip each store to preserve an app minimum.
VoucherSelection bestFoodVouchers(
  VoucherCart cart,
  List<VoucherData> offers,
  List<PromotionItem> promos,
) {
  int best = 0;
  VoucherSelection result = (ids: <String>[], code: '');
  final total = cart.values.fold<int>(0, (sum, item) => sum + item.subtotal);
  final stores = cart.keys.toList();
  void visit(int i, List<String> ids, int saved) {
    if (i < stores.length) {
      visit(i + 1, ids, saved);
      final sid = stores[i];
      final byAmount = <int, String>{};
      for (final v in offers.where((v) => v['store_id'] == sid)) {
        final cut = storeSaving(v, cart[sid]!.subtotal);
        if (cut > 0) byAmount[cut] = v['id'] as String;
      }
      for (final entry in byAmount.entries) {
        visit(i + 1, [...ids, entry.value], saved + entry.key);
      }
      return;
    }
    if (saved > best) {
      best = saved;
      result = (ids: ids, code: '');
    }
    for (final promo in promos) {
      final discount = appSaving(promo, total - saved);
      if (saved + discount > best) {
        best = saved + discount;
        result = (ids: ids, code: promo.code);
      }
    }
  }

  visit(0, [], 0);
  return result;
}

class FoodVouchers extends StatefulWidget {
  const FoodVouchers({
    super.key,
    required this.cart,
    required this.selected,
    required this.apply,
  });
  final VoucherCart cart;
  final VoucherSelection selected;
  final ValueChanged<VoucherSelection> apply;
  @override
  State<FoodVouchers> createState() => _FoodVouchersState();
}

class _FoodVouchersState extends State<FoodVouchers> {
  List<VoucherData> offers = [];
  List<PromotionItem> promos = [];
  bool failed = false;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(FoodVouchers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!mapEquals(oldWidget.cart, widget.cart) ||
        (oldWidget.selected.ids.isNotEmpty && widget.selected.ids.isEmpty)) {
      offers = [];
      promos = [];
      load();
    }
  }

  Future<void> load() async {
    final request = ++generation;
    final api = CustomerApiService();
    try {
      final results = await Future.wait(
        widget.cart.entries.map(
          (e) => api.storeVouchers(e.key, subtotal: e.value.subtotal),
        ),
      );
      if (!mounted || generation != request) return;
      setState(() {
        offers = results.expand((e) => e).toList();
        failed = false;
      });
      if (offers.isEmpty) return;
      final all = await api.getPromotions();
      if (!mounted || generation != request) return;
      setState(
        () => promos = all
            .where(
              (p) =>
                  p.inWindow &&
                  p.isActive &&
                  (p.quota == 0 || p.usedCount < p.quota) &&
                  ['ALL', 'FLEX_FOOD', ''].contains(p.serviceType) &&
                  (p.storeId.isEmpty || widget.cart.containsKey(p.storeId)),
            )
            .toList(),
      );
    } catch (_) {
      if (mounted && generation == request) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (offers.isEmpty && widget.selected.ids.isEmpty && !failed) {
      return const SizedBox.shrink();
    }
    final best = bestFoodVouchers(widget.cart, offers, promos);
    final selected = widget.selected.ids;
    final together = best.ids.isNotEmpty && best.code.isNotEmpty;
    final chosen =
        selected.length == best.ids.length &&
        selected.toSet().containsAll(best.ids) &&
        widget.selected.code == best.code;
    final cut = offers
        .where((v) => best.ids.contains(v['id']))
        .fold<int>(
          0,
          (sum, v) =>
              sum + storeSaving(v, widget.cart[v['store_id']]!.subtotal),
        );
    final total = widget.cart.values.fold<int>(0, (sum, e) => sum + e.subtotal);
    final saving =
        cut +
        promos
            .where((p) => p.code == best.code)
            .fold<int>(0, (n, p) => appSaving(p, total - cut));
    return Container(
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x806b48fc)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Voucher Toko',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (selected.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      widget.apply((ids: [], code: widget.selected.code)),
                  child: const Text('Hapus voucher toko'),
                ),
            ],
          ),
          if (failed)
            TextButton(
              onPressed: load,
              child: const Text('Muat ulang voucher'),
            ),
          for (final sid in widget.cart.keys)
            if (offers.any((v) => v['store_id'] == sid)) ...[
              Text(widget.cart[sid]!.name),
              const SizedBox(height: 6),
              VoucherSlides(
                key: ValueKey(sid),
                offers.where((v) => v['store_id'] == sid).toList(),
                resolve: CustomerApiService().resolveUrl,
                onTap: (v) {
                  final ids = [
                    for (final id in selected)
                      if (!offers.any(
                        (o) => o['id'] == id && o['store_id'] == sid,
                      ))
                        id,
                  ];
                  if (!selected.contains(v['id'])) {
                    if (storeSaving(v, widget.cart[sid]!.subtotal) <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Minimum belanja belum terpenuhi'),
                        ),
                      );
                      return;
                    }
                    ids.add(v['id']);
                  }
                  widget.apply((ids: ids, code: widget.selected.code));
                },
              ),
              for (final v in offers.where(
                (v) => v['store_id'] == sid && selected.contains(v['id']),
              ))
                Text('✓ ${v['title']} dipakai'),
            ],
          if (saving > 0) ...[
            const SizedBox(height: 8),
            if (best.ids.isEmpty &&
                offers.any(
                  (v) => promos.any(
                    (p) =>
                        p.code == best.code &&
                        total -
                                storeSaving(
                                  v,
                                  widget.cart[v['store_id']]!.subtotal,
                                ) <
                            p.minOrderAmount,
                  ),
                ))
              const Text(
                'Voucher aplikasi saja lebih hemat karena minimum belanja diperiksa setelah potongan toko.',
              ),
            if (cut > 0) Text('Potongan toko −${voucherRp(cut)}'),
            if (saving > cut)
              Text('Potongan aplikasi −${voucherRp(saving - cut)}'),
            Text(
              'Hemat ${voucherRp(saving)}${best.code.isEmpty ? '' : ' • ${best.code}'}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xff5532e9),
              ),
            ),
            if (!chosen)
              TextButton(
                onPressed: () => widget.apply(best),
                child: Text(
                  together
                      ? 'Pakai keduanya'
                      : best.ids.isEmpty
                      ? 'Pakai voucher aplikasi'
                      : 'Pakai voucher toko',
                ),
              ),
          ],
        ],
      ),
    );
  }
}
