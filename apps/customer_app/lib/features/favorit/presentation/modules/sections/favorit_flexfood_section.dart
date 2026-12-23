import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/flexfood/presentation/pages/flexfood_screen.dart';

import '../favorite_card/favorite_card_widget.dart';

class FavoritEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? ctaLabel;
  final VoidCallback? onCtaTap;

  const FavoritEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.ctaLabel,
    this.onCtaTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(4, 14, 4, 12),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: const Color(0xFFF8F6FF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5DEFF)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              color: Color(0xFFEDE8FF),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: const Color(0xFF6B48FC), size: 26),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF17152B),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.roboto(
              fontSize: 11.5,
              color: const Color(0xFF6B6680),
              height: 1.4,
            ),
          ),
          if (ctaLabel != null && onCtaTap != null) ...[
            const SizedBox(height: 14),
            GestureDetector(
              onTap: onCtaTap,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF6B48FC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  ctaLabel!,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class FavoritFlexFoodSection extends StatelessWidget {
  final int selectedFoodSubFilter;
  final bool isLoadingLive;
  final List<Map<String, dynamic>> favoriteFoodItems;
  final List<Map<String, dynamic>> favoriteDrinkItems;
  final List<Map<String, dynamic>> favoriteSnackItems;
  final List<Map<String, dynamic>> favoriteRestaurants;
  final ValueChanged<int> onSelectSubFilter;
  final ValueChanged<int> onToggleFoodFavorite;
  final ValueChanged<int> onToggleDrinkFavorite;
  final ValueChanged<int>? onToggleSnackFavorite;
  final ValueChanged<int> onToggleRestoFavorite;
  final VoidCallback onRefreshLive;

  const FavoritFlexFoodSection({
    super.key,
    required this.selectedFoodSubFilter,
    required this.isLoadingLive,
    required this.favoriteFoodItems,
    required this.favoriteDrinkItems,
    this.favoriteSnackItems = const [],
    required this.favoriteRestaurants,
    required this.onSelectSubFilter,
    required this.onToggleFoodFavorite,
    required this.onToggleDrinkFavorite,
    this.onToggleSnackFavorite,
    required this.onToggleRestoFavorite,
    required this.onRefreshLive,
  });

  Future<void> _openFlexFood(
    BuildContext context, {
    FlexFoodState initialState = FlexFoodState.grid,
    Map<String, dynamic>? initialFood,
    int initialCatalogTab = 0,
    String? initialMenuCategory,
    String? initialStoreId,
    String? initialRestaurantName,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FlexFoodScreen(
          initialState: initialState,
          initialCatalogTab: initialCatalogTab,
          initialMenuCategory: initialMenuCategory,
          initialFood: initialFood,
          initialStoreId: initialStoreId,
          initialRestaurantName: initialRestaurantName,
        ),
      ),
    );
    onRefreshLive();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildSubFilterChip(
                label: 'Makanan',
                icon: Icons.lunch_dining_rounded,
                isSelected: selectedFoodSubFilter == 0,
                onTap: () => onSelectSubFilter(0),
              ),
              _buildSubFilterChip(
                label: 'Minuman',
                icon: Icons.local_drink_rounded,
                isSelected: selectedFoodSubFilter == 1,
                onTap: () => onSelectSubFilter(1),
              ),
              _buildSubFilterChip(
                label: 'Cemilan',
                icon: Icons.bakery_dining_rounded,
                isSelected: selectedFoodSubFilter == 2,
                onTap: () => onSelectSubFilter(2),
              ),
              _buildSubFilterChip(
                label: 'Restoran',
                icon: Icons.storefront_rounded,
                isSelected: selectedFoodSubFilter == 3,
                onTap: () => onSelectSubFilter(3),
              ),
            ],
          ),
        ),
        if (isLoadingLive &&
            favoriteFoodItems.isEmpty &&
            favoriteDrinkItems.isEmpty &&
            favoriteSnackItems.isEmpty &&
            favoriteRestaurants.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: CircularProgressIndicator(color: Color(0xFF6B48FC)),
            ),
          )
        else if (selectedFoodSubFilter == 0 && favoriteFoodItems.isEmpty)
          FavoritEmptyState(
            icon: Icons.lunch_dining_rounded,
            title: 'Belum ada makanan favorit',
            subtitle: 'Tap ikon hati pada menu makanan di FlexFood atau Beranda untuk menyimpannya di sini.',
            ctaLabel: 'Jelajahi FlexFood',
            onCtaTap: () => _openFlexFood(context),
          )
        else if (selectedFoodSubFilter == 1 && favoriteDrinkItems.isEmpty)
          FavoritEmptyState(
            icon: Icons.local_cafe_rounded,
            title: 'Belum ada minuman favorit',
            subtitle: 'Simpan kopi atau minuman favoritmu dari katalog FlexFood agar mudah dipesan lagi.',
            ctaLabel: 'Cari Minuman',
            onCtaTap: () => _openFlexFood(
              context,
              initialCatalogTab: 1,
              initialMenuCategory: 'Minuman',
            ),
          )
        else if (selectedFoodSubFilter == 2 && favoriteSnackItems.isEmpty)
          FavoritEmptyState(
            icon: Icons.bakery_dining_rounded,
            title: 'Belum ada cemilan favorit',
            subtitle: 'Tap ikon hati pada menu cemilan di FlexFood atau Beranda untuk menyimpannya di sini.',
            ctaLabel: 'Cari Cemilan',
            onCtaTap: () => _openFlexFood(
              context,
              initialCatalogTab: 1,
              initialMenuCategory: 'Cemilan',
            ),
          )
        else if (selectedFoodSubFilter == 3 && favoriteRestaurants.isEmpty)
          FavoritEmptyState(
            icon: Icons.storefront_rounded,
            title: 'Belum ada restoran favorit',
            subtitle: 'Tap ikon hati di halaman restoran FlexFood untuk menambahkan restoran langgananmu.',
            ctaLabel: 'Lihat Restoran',
            onCtaTap: () => _openFlexFood(context, initialCatalogTab: 2),
          )
        else
          Column(
            children: [
              if (selectedFoodSubFilter == 0)
                _buildMenuGrid(
                  context,
                  items: favoriteFoodItems,
                  onToggleFavorite: onToggleFoodFavorite,
                )
              else if (selectedFoodSubFilter == 1)
                _buildMenuGrid(
                  context,
                  items: favoriteDrinkItems,
                  onToggleFavorite: onToggleDrinkFavorite,
                )
              else if (selectedFoodSubFilter == 2)
                _buildMenuGrid(
                  context,
                  items: favoriteSnackItems,
                  onToggleFavorite: onToggleSnackFavorite ?? (_) {},
                )
              else
                _buildRestaurantList(context),
            ],
          ),
      ],
    );
  }

  Widget _buildMenuGrid(
    BuildContext context, {
    required List<Map<String, dynamic>> items,
    required ValueChanged<int> onToggleFavorite,
  }) {
    return GridView.builder(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 9,
        mainAxisSpacing: 10,
        childAspectRatio: 119 / 152,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return FavoriteCardWidget(
          item: item,
          onFavoriteTap: () => onToggleFavorite(index),
          onTap: () {
            if (item['missing'] == true) return;
            if (item['unavailable'] == true) {
              _openFlexFood(
                context,
                initialState: FlexFoodState.restaurant,
                initialStoreId: item['storeId'] as String?,
                initialRestaurantName: item['resto'] as String?,
              );
            } else {
              _openFlexFood(context, initialFood: item);
            }
          },
        );
      },
    );
  }

  Widget _buildRestaurantList(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: favoriteRestaurants.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final resto = favoriteRestaurants[index];
        final bool isFav = resto['isFav'] == true;
        final distText = (resto['distance'] ?? '').toString().trim();
        final durText = (resto['duration'] ?? '').toString().trim();

        return GestureDetector(
          onTap: resto['missing'] == true
              ? null
              : () => _openFlexFood(
                  context,
                  initialState: FlexFoodState.restaurant,
                  initialStoreId: resto['storeId'] as String?,
                  initialRestaurantName: resto['name'] as String,
                ),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE8E5F5), width: 1),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: RideOnNetworkImage(
                        imageUrl: resto['image'] as String? ?? '',
                        width: 60,
                        height: 60,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 13,
                          color: Color(0xFFFFB300),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          resto['rating'] as String,
                          style: GoogleFonts.roboto(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE8FF),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          resto['badge'] as String,
                          style: GoogleFonts.roboto(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        resto['name'] as String,
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        resto['category'] as String,
                        style: GoogleFonts.roboto(
                          fontSize: 10.5,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                      if (distText.isNotEmpty || durText.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(
                              Icons.near_me_rounded,
                              size: 11,
                              color: Color(0xFF6B48FC),
                            ),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                durText.isNotEmpty
                                    ? '$distText • $durText'
                                    : distText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.roboto(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF6B6680),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                    isFav
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isFav
                        ? const Color(0xFF6B48FC)
                        : const Color(0xFFA6A3B3),
                    size: 22,
                  ),
                  onPressed: () => onToggleRestoFavorite(index),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSubFilterChip({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF6B48FC) : const Color(0xFFF2EFFF),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF6B48FC)
                : const Color(0xFFDDD5FE),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: isSelected ? Colors.white : const Color(0xFF6B48FC),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: GoogleFonts.poppins(
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : const Color(0xFF17152B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
