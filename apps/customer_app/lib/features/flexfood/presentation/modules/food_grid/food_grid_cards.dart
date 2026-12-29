import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../../core/widgets/rideon_network_image.dart';
import '../../../../home/presentation/modules/pilihan_terlaris/food_card_item.dart';
import '../../../../home/presentation/modules/pilihan_terlaris/food_item_model.dart';

class FoodGridMenuSection extends StatelessWidget {
  final bool isSearching;
  final int selectedTabIndex;
  final List<Map<String, dynamic>> filteredFoods;
  final List<Map<String, dynamic>> trendingFoods;
  final ValueChanged<Map<String, dynamic>> onSelectFood;
  final ValueChanged<String> onToggleFavorite;
  final VoidCallback onShowTop20;

  const FoodGridMenuSection({
    super.key,
    required this.isSearching,
    required this.selectedTabIndex,
    required this.filteredFoods,
    required this.trendingFoods,
    required this.onSelectFood,
    required this.onToggleFavorite,
    required this.onShowTop20,
  });

  FoodItemModel _toFoodItemModel(Map<String, dynamic> food) {
    return FoodItemModel(
      menuId: (food['menuId'] ?? '').toString(),
      storeId: (food['storeId'] ?? '').toString(),
      title: food['title'] as String,
      description:
          food['resto'] as String? ?? (food['desc'] as String? ?? ''),
      price: food['price'] as String,
      imageAsset: food['image'] as String,
      rating: (food['rating'] ?? '4.9').toString(),
      isFavorite: food['fav'] as bool? ?? false,
      storeLat: (food['storeLat'] as num?)?.toDouble() ?? 0,
      storeLng: (food['storeLng'] as num?)?.toDouble() ?? 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  isSearching
                      ? 'Menu Ditemukan (${filteredFoods.length})'
                      : (selectedTabIndex == 1
                          ? 'Daftar Menu Pilihan'
                          : 'Paling Laris Minggu Ini'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
              ),
              if (selectedTabIndex == 0 && !isSearching)
                GestureDetector(
                  onTap: onShowTop20,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDE8FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.emoji_events_rounded,
                          size: 13,
                          color: Color(0xFF6B48FC),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Top 20',
                          style: GoogleFonts.roboto(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        if (selectedTabIndex == 1 || isSearching)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GridView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filteredFoods.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.77,
              ),
              itemBuilder: (context, index) {
                final food = filteredFoods[index];
                return FoodCardItem(
                  item: _toFoodItemModel(food),
                  onTap: () => onSelectFood(food),
                  onFavoriteTap: () =>
                      onToggleFavorite(food['title'] as String),
                );
              },
            ),
          )
        else
          SizedBox(
            height: 176,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              itemCount: trendingFoods.length,
              separatorBuilder: (context, index) => const SizedBox(width: 14),
              itemBuilder: (context, index) {
                final food = trendingFoods[index];
                return FoodCardItem(
                  item: _toFoodItemModel(food),
                  onTap: () => onSelectFood(food),
                  onFavoriteTap: () =>
                      onToggleFavorite(food['title'] as String),
                );
              },
            ),
          ),
      ],
    );
  }
}

class FoodGridRestaurantCard extends StatelessWidget {
  final Map<String, dynamic> resto;
  final VoidCallback onTap;

  const FoodGridRestaurantCard({
    super.key,
    required this.resto,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final distText = (resto['distance'] ?? '').toString().trim();
    final durText = (resto['duration'] ?? '').toString().trim();

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFEAE6FC), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F5FF),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF6B48FC).withValues(alpha: 0.08),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: RideOnNetworkImage(
                          imageUrl:
                              (resto['logo'] ?? resto['image'] ?? '') as String,
                          width: 84,
                          height: 84,
                          fit: BoxFit.cover,
                        ),
                      ),
                      IgnorePointer(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: const Color(0xFFE4DCFF),
                              width: 1.4,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  bottom: -2,
                  right: -2,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: Color(0xFF6B48FC),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.verified_rounded,
                        size: 11,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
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
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF6B48FC),
                          ),
                        ),
                      ),
                      const Spacer(),
                      const Icon(
                        Icons.star_rounded,
                        size: 15,
                        color: Color(0xFFF1C40F),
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
                  const SizedBox(height: 4),
                  Text(
                    resto['name'] as String,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    resto['category'] as String,
                    style: GoogleFonts.roboto(
                      fontSize: 11,
                      color: const Color(0xFF6B6680),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (distText.isNotEmpty) ...[
                        const Icon(
                          Icons.near_me_rounded,
                          size: 12,
                          color: Color(0xFF6B48FC),
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            distText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.roboto(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                        ),
                      ],
                      if (durText.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.access_time_filled_rounded,
                          size: 12,
                          color: Color(0xFF6B6680),
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            durText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.roboto(
                              fontSize: 10.5,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      Flexible(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8F9EE),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              resto['tag'] as String,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.roboto(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF27AE60),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

