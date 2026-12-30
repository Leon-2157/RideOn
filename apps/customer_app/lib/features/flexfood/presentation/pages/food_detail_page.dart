import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';

enum FoodAction { cart, checkout }

class FoodDetailPage extends StatefulWidget {
  const FoodDetailPage({super.key, required this.food});
  final Map<String, dynamic> food;
  @override
  State<FoodDetailPage> createState() => _FoodDetailPageState();
}

class _FoodDetailPageState extends State<FoodDetailPage> {
  static const ink = Color(0xff17152b);
  static const violet = Color(0xff6745f5);
  static const muted = Color(0xff656079);
  static const heading = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w700,
    color: ink,
  );
  static const star = Icon(
    Icons.star_rounded,
    color: Color(0xffffb300),
    size: 22,
  );
  late Future<Map<String, dynamic>> reviews;
  PublicStore? restaurant;
  String field(String key) => widget.food[key]?.toString().trim() ?? '';

  @override
  void initState() {
    super.initState();
    reviews = load();
    final id = field('storeId');
    if (id.isNotEmpty) {
      final api = CustomerApiService();
      restaurant =
          api.cachedStores?.where((s) => s.id == id).firstOrNull ??
          api.getCachedStoreDetail(id);
      if ((restaurant?.profileLogo ?? '').isEmpty &&
          !CustomerApiService.enableLocalFallback) {
        _loadRestaurant(id);
      }
    }
  }

  Future<void> _loadRestaurant(String id) async {
    try {
      final stores = await CustomerApiService().getStores();
      final match = stores.where((s) => s.id == id).firstOrNull;
      if (mounted && match != null && field('storeId') == id) {
        setState(() => restaurant = match);
      }
    } on CustomerApiException {
      // The menu remains usable when the restaurant image is unavailable.
    }
  }

  Future<Map<String, dynamic>> load() async {
    if (field('menuId').isEmpty || CustomerApiService.enableLocalFallback) {
      return {};
    }
    return CustomerApiService().getMenuReviews(field('menuId'));
  }

  Widget reviewSection() {
    return FutureBuilder<Map<String, dynamic>>(
      future: reviews,
      builder: (context, snapshot) {
        final error = snapshot.error;
        if (error is CustomerApiException && error.statusCode == 404) {
          return const Text(
            'Ulasan menu belum tersedia.',
            style: TextStyle(color: muted),
          );
        }
        if (snapshot.hasError) {
          return Row(
            children: [
              const Expanded(
                child: Text(
                  'Ulasan belum dapat dimuat.',
                  style: TextStyle(color: muted),
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  reviews = load();
                }),
                child: const Text('Coba lagi'),
              ),
            ],
          );
        }
        if (!snapshot.hasData) {
          return const LinearProgressIndicator(color: violet);
        }
        final data = snapshot.data!;
        final count = (data['count'] as num?)?.toInt() ?? 0;
        final average = (data['average'] as num?)?.toStringAsFixed(1) ?? '';
        final comments = (data['reviews'] as List? ?? [])
            .whereType<Map>()
            .where((r) => (r['comment'] ?? '').toString().trim().isNotEmpty);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (count > 0) ...[
              Row(
                children: [
                  star,
                  const SizedBox(width: 4),
                  Text(average, style: heading),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Dari $count pesanan dengan menu ini',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            if (comments.isEmpty)
              Text(
                count == 0
                    ? 'Belum ada penilaian atau komentar untuk menu ini.'
                    : 'Belum ada komentar untuk menu ini.',
                style: const TextStyle(color: muted),
              )
            else
              for (final review in comments)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xfff7f6fd),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          star,
                          Text(
                            '${review['score']} / 5',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        review['comment'].toString(),
                        style: const TextStyle(height: 1.45, color: ink),
                      ),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = restaurant?.storeName ?? field('resto');
    final logo = restaurant?.profileLogo ?? '';
    final desc = field('desc');
    final rating =
        restaurant?.ratingAvg ?? double.tryParse(field('rating')) ?? 0;
    final price = field('priceInt').isEmpty
        ? field('price')
        : 'Rp ${field('priceInt').replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]}.')}';
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Detail Menu', style: heading),
        centerTitle: true,
        backgroundColor: Colors.white,
        foregroundColor: ink,
        surfaceTintColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: ColoredBox(
                color: const Color(0xfff6f4ff),
                child: RideOnNetworkImage(
                  imageUrl: field('image'),
                  height: (MediaQuery.sizeOf(context).height * .28).clamp(
                    154.0,
                    300.0,
                  ),
                  width: double.infinity,
                  fit: BoxFit.contain,
                  fallbackIcon: Icons.restaurant_rounded,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              field('title'),
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              price,
              style: const TextStyle(
                fontSize: 19,
                color: violet,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: RideOnNetworkImage(
                    imageUrl: logo,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    fallbackIcon: Icons.storefront_outlined,
                    fallbackIconSize: 23,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    store,
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (rating > 0) ...[
                  star,
                  Text(
                    rating.toStringAsFixed(1),
                    semanticsLabel: 'Rating restoran $rating',
                    style: const TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
            const Divider(height: 34, color: Color(0xffebe9f4)),
            const Text('Deskripsi', style: heading),
            const SizedBox(height: 6),
            Text(
              desc.isEmpty || desc == store
                  ? 'Restoran belum menambahkan deskripsi.'
                  : desc,
              style: const TextStyle(fontSize: 15, height: 1.5, color: muted),
            ),
            const Divider(height: 34, color: Color(0xffebe9f4)),
            const Text('Rating dan komentar', style: heading),
            const SizedBox(height: 10),
            reviewSection(),
          ],
        ),
      ),
      bottomNavigationBar: Material(
        color: Colors.white,
        elevation: 10,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.pop(context, FoodAction.cart),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(56, 52),
                    padding: EdgeInsets.zero,
                    foregroundColor: violet,
                    side: const BorderSide(color: violet),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                  ),
                  child: const Tooltip(
                    message: 'Tambah ke keranjang',
                    child: Icon(Icons.add_shopping_cart_rounded),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () =>
                        Navigator.pop(context, FoodAction.checkout),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      backgroundColor: violet,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    iconAlignment: IconAlignment.end,
                    label: const Text(
                      'Checkout',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
