import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';

part 'food_photo_gallery.dart';

class FoodCustomizationSelection {
  final int quantity;
  final int unitExtraPrice;
  final int totalPrice;
  final int? variantIndex;
  final String? selectedVariantTitle;
  final String? selectedVariantLabel;
  final List<String> selectedAddons;
  final String kitchenNotes;
  final String composedNotes;

  const FoodCustomizationSelection({
    required this.quantity,
    required this.unitExtraPrice,
    required this.totalPrice,
    this.variantIndex,
    this.selectedVariantTitle,
    this.selectedVariantLabel,
    this.selectedAddons = const [],
    this.kitchenNotes = '',
    this.composedNotes = '',
  });
}

MenuCustomization _fallbackFoodCustomization() => const MenuCustomization(
  variantGroup: MenuVariantGroup(
    title: 'Tingkat Kepedasan',
    required: true,
    options: [
      MenuCustomizationOption(label: 'Level 1 (Tidak Pedas)', price: 0),
      MenuCustomizationOption(label: 'Level 2 (Pedas Sedang)', price: 0),
      MenuCustomizationOption(label: 'Level 3 (Pedas Banget)', price: 0),
    ],
  ),
  addons: [
    MenuCustomizationOption(label: 'Tambah Telur Dadar', price: 4000),
    MenuCustomizationOption(label: 'Ekstra Kerupuk Kaleng', price: 2000),
  ],
);

String _formatRp(int amount) {
  return 'Rp ${amount.toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]}.')}';
}

void showFoodCustomizationSheet({
  required BuildContext context,
  required int initialCartQuantity,
  int? initialSpicyLevel,
  bool initialExtraEgg = false,
  bool initialExtraCrackers = false,
  TextEditingController? kitchenNotesController,
  int? maxQuantity,
  String foodTitle = 'Menu Pilihan',
  String foodDesc = '',
  String foodImage = '',
  List<String> galleryImageUrls = const [],
  int foodPrice = 0,
  MenuCustomization? customization,
  Function({
    required int quantity,
    required int spicyLevel,
    required bool extraEgg,
    required bool extraCrackers,
  })?
  onConfirmOrder,
  ValueChanged<FoodCustomizationSelection>? onConfirmDynamic,
}) {
  final MenuCustomization? effectiveCustomization =
      customization ??
      (CustomerApiService.enableLocalFallback
          ? _fallbackFoodCustomization()
          : null);

  final variantGroup = effectiveCustomization?.variantGroup;
  final addons = effectiveCustomization?.addons ?? const [];

  int cartQuantity = initialCartQuantity < 1 ? 1 : initialCartQuantity;
  int? selectedVariantIdx =
      (initialSpicyLevel != null &&
          variantGroup != null &&
          initialSpicyLevel >= 1 &&
          initialSpicyLevel <= variantGroup.options.length)
      ? initialSpicyLevel - 1
      : null;
  final Set<int> selectedAddonIndices = {};
  if (CustomerApiService.enableLocalFallback && customization == null) {
    if (initialExtraEgg && addons.isNotEmpty) selectedAddonIndices.add(0);
    if (initialExtraCrackers && addons.length > 1) selectedAddonIndices.add(1);
  }

  String draftNotes = kitchenNotesController?.text ?? '';
  final int itemPrice = foodPrice;
  final images = galleryImageUrls
      .map((url) => url.trim())
      .where((url) => url.isNotEmpty)
      .take(5)
      .toList();
  if (images.isEmpty && foodImage.trim().isNotEmpty) {
    images.add(foodImage.trim());
  }

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setSheetState) {
          final int variantPrice =
              (variantGroup != null &&
                  selectedVariantIdx != null &&
                  selectedVariantIdx! < variantGroup.options.length)
              ? variantGroup.options[selectedVariantIdx!].price
              : 0;
          int addonsUnitPrice = 0;
          for (final idx in selectedAddonIndices) {
            if (idx >= 0 && idx < addons.length) {
              addonsUnitPrice += addons[idx].price;
            }
          }
          final int unitExtra = variantPrice + addonsUnitPrice;
          final int calculatedTotal = (itemPrice + unitExtra) * cartQuantity;

          final bool requiresVariant =
              variantGroup != null &&
              variantGroup.options.isNotEmpty &&
              variantGroup.required;
          final bool isFormValid =
              !requiresVariant || selectedVariantIdx != null;

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.88,
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 48,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.divider,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (images.length > 1) ...[
                      _FoodPhotoGallery(images: images),
                      const SizedBox(height: 12),
                    ],
                    // Header Item info
                    Row(
                      children: [
                        if (images.length < 2) ...[
                          _FoodPhotoGallery(images: images),
                          const SizedBox(width: 14),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                foodTitle,
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              if (foodDesc.trim().isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  foodDesc,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.roboto(
                                    fontSize: 11,
                                    color: const Color(0xFF6B6680),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 4),
                              Text(
                                _formatRp(itemPrice),
                                style: GoogleFonts.poppins(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Divider(height: 1, color: Color(0xFFE2DCFE)),
                    const SizedBox(height: 14),

                    // Dynamic Variant Group from DB customization_json
                    if (variantGroup != null &&
                        variantGroup.options.isNotEmpty) ...[
                      Row(
                        children: [
                          Text(
                            '${variantGroup.title} ',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          Text(
                            variantGroup.required
                                ? '(Wajib pilih 1)'
                                : '(Opsional)',
                            style: GoogleFonts.roboto(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: variantGroup.required
                                  ? const Color(0xFFE83535)
                                  : const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (int i = 0; i < variantGroup.options.length; i++)
                        _VariantOptionTile(
                          title: variantGroup.options[i].label,
                          extraPriceLabel: variantGroup.options[i].price > 0
                              ? '+${_formatRp(variantGroup.options[i].price)}'
                              : null,
                          isSelected: selectedVariantIdx == i,
                          onTap: () =>
                              setSheetState(() => selectedVariantIdx = i),
                        ),
                      const SizedBox(height: 14),
                      const Divider(height: 1, color: Color(0xFFE2DCFE)),
                      const SizedBox(height: 14),
                    ],

                    // Dynamic Addons / Topping from DB customization_json
                    if (addons.isNotEmpty) ...[
                      Row(
                        children: [
                          Text(
                            'Tambahan Topping ',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          Text(
                            '(Opsional)',
                            style: GoogleFonts.roboto(
                              fontSize: 10.5,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (int i = 0; i < addons.length; i++)
                        _ToppingCheckboxTile(
                          title: addons[i].label,
                          price: addons[i].price > 0
                              ? '+${_formatRp(addons[i].price)}'
                              : 'Gratis',
                          isSelected: selectedAddonIndices.contains(i),
                          onChanged: (val) => setSheetState(() {
                            if (val == true) {
                              selectedAddonIndices.add(i);
                            } else {
                              selectedAddonIndices.remove(i);
                            }
                          }),
                        ),
                      const SizedBox(height: 14),
                      const Divider(height: 1, color: Color(0xFFE2DCFE)),
                      const SizedBox(height: 14),
                    ],

                    // Catatan Khusus untuk Dapur
                    Text(
                      'Catatan Khusus untuk Dapur',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF7F7FA),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2DCFE)),
                      ),
                      child: TextFormField(
                        initialValue: draftNotes,
                        onChanged: (value) => draftNotes = value,
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          color: const Color(0xFF17152B),
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Masukan request khusus anda ....',
                          hintStyle: GoogleFonts.roboto(
                            fontSize: 12,
                            color: const Color(0xFFA6A3B3),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Counter & Confirmation Button
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1EEFF),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2DCFE)),
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove, size: 18),
                                onPressed: () {
                                  if (cartQuantity > 1) {
                                    setSheetState(() => cartQuantity--);
                                  }
                                },
                              ),
                              Text(
                                '$cartQuantity',
                                style: GoogleFonts.poppins(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF17152B),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.add,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                                tooltip: maxQuantity == null ? null : 'Maksimal $maxQuantity',
                                onPressed: maxQuantity == null || cartQuantity < maxQuantity
                                    ? () => setSheetState(() => cartQuantity++)
                                    : null,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: isFormValid
                                ? () {
                                    final selectedVariantLabel =
                                        (variantGroup != null &&
                                            selectedVariantIdx != null &&
                                            selectedVariantIdx! <
                                                variantGroup.options.length)
                                        ? variantGroup
                                              .options[selectedVariantIdx!]
                                              .label
                                        : null;
                                    final selectedAddonsLabels = <String>[
                                      for (final idx
                                          in selectedAddonIndices.toList()
                                            ..sort())
                                        if (idx >= 0 && idx < addons.length)
                                          addons[idx].label,
                                    ];
                                    final noteRaw = draftNotes.trim();
                                    kitchenNotesController?.text = noteRaw;
                                    final noteParts = <String>[
                                      if (variantGroup != null &&
                                          selectedVariantLabel != null)
                                        '${variantGroup.title}: $selectedVariantLabel',
                                      ...selectedAddonsLabels,
                                      if (noteRaw.isNotEmpty) noteRaw,
                                    ];
                                    final selection =
                                        FoodCustomizationSelection(
                                          quantity: cartQuantity,
                                          unitExtraPrice: unitExtra,
                                          totalPrice: calculatedTotal,
                                          variantIndex: selectedVariantIdx,
                                          selectedVariantTitle:
                                              variantGroup?.title,
                                          selectedVariantLabel:
                                              selectedVariantLabel,
                                          selectedAddons: selectedAddonsLabels,
                                          kitchenNotes: noteRaw,
                                          composedNotes: noteParts.join(' • '),
                                        );
                                    Navigator.of(context).pop();
                                    onConfirmDynamic?.call(selection);
                                    onConfirmOrder?.call(
                                      quantity: cartQuantity,
                                      spicyLevel: (selectedVariantIdx ?? 0) + 1,
                                      extraEgg: selectedAddonIndices.contains(
                                        0,
                                      ),
                                      extraCrackers: selectedAddonIndices
                                          .contains(1),
                                    );
                                  }
                                : null,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1B1832),
                              disabledBackgroundColor: const Color(0xFFE2E0EA),
                              foregroundColor: Colors.white,
                              disabledForegroundColor: const Color(0xFF8E8A9E),
                              elevation: isFormValid ? 2 : 0,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              isFormValid
                                  ? 'Konfirmasi Pesanan ${_formatRp(calculatedTotal)}'
                                  : 'Pilih ${variantGroup.title}',
                              style: GoogleFonts.roboto(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _VariantOptionTile extends StatelessWidget {
  final String title;
  final String? extraPriceLabel;
  final bool isSelected;
  final VoidCallback onTap;

  const _VariantOptionTile({
    required this.title,
    this.extraPriceLabel,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? AppColors.primary : const Color(0xFFC6BCFF),
                border: Border.all(
                  color: isSelected
                      ? AppColors.primary
                      : const Color(0xFFC6BCFF),
                  width: 2,
                ),
              ),
              child: isSelected
                  ? const Center(
                      child: Icon(Icons.circle, size: 8, color: Colors.white),
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.roboto(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400,
                  color: isSelected
                      ? AppColors.primary
                      : const Color(0xFF17152B),
                ),
              ),
            ),
            if (extraPriceLabel != null)
              Text(
                extraPriceLabel!,
                style: GoogleFonts.roboto(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ToppingCheckboxTile extends StatelessWidget {
  final String title;
  final String price;
  final bool isSelected;
  final ValueChanged<bool?> onChanged;

  const _ToppingCheckboxTile({
    required this.title,
    required this.price,
    required this.isSelected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!isSelected),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4.0),
        child: Row(
          children: [
            Checkbox(
              value: isSelected,
              activeColor: AppColors.primary,
              onChanged: onChanged,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title,
                style: GoogleFonts.roboto(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected
                      ? AppColors.primary
                      : const Color(0xFF17152B),
                ),
              ),
            ),
            Text(
              price,
              style: GoogleFonts.roboto(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
