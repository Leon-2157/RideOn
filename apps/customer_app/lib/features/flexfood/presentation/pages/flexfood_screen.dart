import 'dart:async';
import 'food_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import '../../data/flexfood_cart.dart';
import '../modules/cart/flexfood_cart_sheet.dart';
import '../modules/customization/food_customization_sheet.dart';
import '../modules/food_grid/food_grid_view.dart';
import '../modules/restaurant/restaurant_view.dart';
import '../modules/checkout/checkout_view.dart';
import '../modules/tracking/food_tracking_view.dart';

/// Halaman FlexFood matching Figma designs in figma/HalamanFlexFood.
class FlexFoodScreen extends StatefulWidget {
  final FlexFoodState initialState;
  final Map<String, dynamic>? initialFood;
  final String? initialRestaurantName;
  final String? initialStoreId;
  final String? initialPromoCode;
  final CustomerOrder? initialActiveOrder;
  final bool openCustomizationDirectly;

  const FlexFoodScreen({
    super.key,
    this.initialState = FlexFoodState.grid,
    this.initialFood,
    this.initialRestaurantName,
    this.initialStoreId,
    this.initialPromoCode,
    this.initialActiveOrder,
    this.openCustomizationDirectly = false,
  });

  @override
  State<FlexFoodScreen> createState() => _FlexFoodScreenState();
}

enum FlexFoodState {
  grid,
  restaurant,
  checkout,
  tracking,
}

class _FlexFoodScreenState extends State<FlexFoodScreen> {
  late FlexFoodState _currentState;
  FlexFoodState _previousState = FlexFoodState.grid;

  // Customization & Cart state
  final FlexFoodCart _cart = FlexFoodCart();
  int _cartQuantity = 1;
  int? _spicyLevel;
  bool _extraEgg = false;
  bool _extraCrackers = false;
  int _unitExtraPrice = 0;
  String _customizationSummary = '';
  MenuCustomization? _currentCustomization;
  final TextEditingController _kitchenNotesController =
      TextEditingController();

  String _currentFoodTitle = 'Nasi Goreng Spesial';
  String _currentFoodDesc = 'Nasi goreng + telur mata sapi';
  String _currentFoodImage = '';
  String _currentRestaurantName = 'Banku City Resto & Cafe';
  String? _selectedStoreId;
  String? _selectedMenuId;
  String? _activeOrderId;
  int? _activeOrderTotalOverride;
  int _itemPrice = 10000;

  // Delivery Address & Estimate State
  late String _deliveryLabel;
  late String _deliveryAddress;
  late String _deliveryNotes;
  double _storeLat = 0;
  double _storeLng = 0;
  double _dropoffLat = 0;
  double _dropoffLng = 0;

  int _estimatedDeliveryFee = 8000;
  int _estimatedServiceFee = 2000;
  int _discountAmount = 0;
  double _estimatedDistanceKm = 0;
  List<String> _voucherIds = const [];
  Map<String, int> _storeDiscounts = const {};
  int _estimateVersion = 0;
  String _appliedPromoCode = '';
  String? _promoFeedbackMessage;
  bool _isEstimating = false;

  @override
  void initState() {
    super.initState();
    _currentState = widget.initialState;
    if (!CustomerApiService.enableLocalFallback) {
      // Prevent dummy pre-filled items in live mode before the user selects a menu item.
      _cartQuantity = 0;
      _itemPrice = 0;
      _currentFoodTitle = '';
      _currentFoodDesc = '';
      _currentRestaurantName = '';
      _estimatedDeliveryFee = 0;
    }
    if (widget.initialStoreId != null && widget.initialStoreId!.isNotEmpty) {
      _selectedStoreId = widget.initialStoreId;
    }
    if (widget.initialRestaurantName != null &&
        widget.initialRestaurantName!.isNotEmpty) {
      _currentRestaurantName = widget.initialRestaurantName!;
    }
    if (widget.initialPromoCode != null &&
        widget.initialPromoCode!.trim().isNotEmpty) {
      _appliedPromoCode = widget.initialPromoCode!.trim().toUpperCase();
    }

    if (CustomerApiService.enableLocalFallback) {
      _deliveryLabel = 'Rumah';
      _deliveryAddress = 'Jl. Brawl No. 77';
      _deliveryNotes = 'Pagar hitam depan pos satpam';
    } else {
      _deliveryLabel = 'Alamat Anda';
      _deliveryAddress = 'Belum diatur (tap Ubah untuk pilih lokasi)';
      _deliveryNotes = '-';
      if (widget.initialActiveOrder == null) {
        _loadUserDeliveryAddress();
      }
    }

    if (widget.initialActiveOrder != null) {
      final ord = widget.initialActiveOrder!;
      _currentState = FlexFoodState.tracking;
      _activeOrderId = ord.id;
      _currentRestaurantName =
          ord.storeName.isNotEmpty ? ord.storeName : 'Restoran Mitra';
      _currentFoodTitle = ord.items.isNotEmpty
          ? ord.items.map((i) => '${i.qty}x ${i.itemName}').join(', ')
          : 'Pesanan FlexFood';
      final totalQty = ord.items.fold<int>(0, (sum, item) => sum + item.qty);
      _cartQuantity = totalQty > 0 ? totalQty : 1;
      _activeOrderTotalOverride = ord.totalCustomerPay;
      _deliveryLabel = 'Tujuan Pengantaran';
      if (ord.dropoffAddress.trim().isNotEmpty) {
        _deliveryAddress = ord.dropoffAddress.trim();
      }
      _storeLat = ord.pickupLat;
      _storeLng = ord.pickupLng;
      _dropoffLat = ord.dropoffLat;
      _dropoffLng = ord.dropoffLng;
      return;
    }

    if (widget.initialFood != null) {
      final food = widget.initialFood!;
      _applyFoodSelection(food);
      if (CustomerApiService.enableLocalFallback && _cartQuantity <= 0) {
        _cartQuantity = 1;
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _currentState == FlexFoodState.grid) {
          if (widget.openCustomizationDirectly) {
            _openCustomizationSheet(food: food, checkout: false);
          } else {
            _openFoodDetail(food);
          }
        }
      });
    }
  }

  void _applyFoodSelection(Map<String, dynamic> food) {
    _selectedStoreId = food['storeId']?.toString() ?? _selectedStoreId;
    _selectedMenuId = food['menuId']?.toString() ?? _selectedMenuId;
    _currentFoodTitle = food['title'] as String? ?? _currentFoodTitle;
    _currentFoodDesc = food['desc'] as String? ?? _currentFoodDesc;
    _currentFoodImage = food['image'] as String? ?? _currentFoodImage;
    _currentRestaurantName =
        food['resto'] as String? ?? _currentRestaurantName;
    _itemPrice = food['priceInt'] as int? ??
        (int.tryParse((food['price'] as String? ?? '')
                .replaceAll(RegExp(r'[^0-9]'), '')) ??
            10000);
    _storeLat = (food['storeLat'] as num?)?.toDouble() ?? _storeLat;
    _storeLng = (food['storeLng'] as num?)?.toDouble() ?? _storeLng;
    _currentCustomization =
        MenuCustomization.tryParse(food['customizationJson']);
  }

  Future<void> _loadUserDeliveryAddress() async {
    try {
      final addrs = await OsmNominatimService.loadSavedAddresses();
      if (!mounted) return;
      if (addrs.isNotEmpty) {
        final chosen = addrs.firstWhere(
          (a) => a['is_default'] == true,
          orElse: () => addrs.first,
        );
        final addrText = (chosen['address'] ?? '').toString().trim();
        if (addrText.isNotEmpty) {
          setState(() {
            _deliveryLabel =
                (chosen['label'] ?? 'Rumah').toString().trim().isNotEmpty
                    ? (chosen['label'] ?? 'Rumah').toString().trim()
                    : 'Rumah';
            _deliveryAddress = addrText;
            final n = (chosen['note'] ?? '').toString().trim();
            _deliveryNotes = n.isNotEmpty ? n : '-';
            _dropoffLat = (chosen['lat'] as num?)?.toDouble() ?? 0;
            _dropoffLng = (chosen['lng'] as num?)?.toDouble() ?? 0;
          });
          if (_currentState == FlexFoodState.checkout || _cartQuantity > 0) {
            unawaited(_refreshLiveEstimate());
          }
          return;
        }
      }
      final pos = await OsmNominatimService.requestAndGetUserPosition();
      if (!mounted || pos == null) return;
      final fallbackAddr =
          'Koordinat GPS ${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}';
      setState(() {
        _dropoffLat = pos.latitude;
        _dropoffLng = pos.longitude;
        if (_deliveryAddress.trim().isEmpty ||
            _deliveryAddress.toLowerCase().contains('belum diatur')) {
          _deliveryLabel = 'Lokasi Saat Ini';
          _deliveryAddress = fallbackAddr;
        }
      });
      if (_currentState == FlexFoodState.checkout || _cartQuantity > 0) {
        unawaited(_refreshLiveEstimate());
      }
      final resolvedAddr =
          await OsmNominatimService().reverseGeocode(pos.latitude, pos.longitude);
      if (!mounted) return;
      final cleanResolved = resolvedAddr.trim();
      if (cleanResolved.isNotEmpty &&
          !cleanResolved.toLowerCase().startsWith('titik peta') &&
          _deliveryAddress == fallbackAddr) {
        setState(() => _deliveryAddress = cleanResolved);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _kitchenNotesController.dispose();
    super.dispose();
  }

  int get _subtotalPrice {
    if (_cart.isNotEmpty) return _cart.itemsSubtotal;
    if (!CustomerApiService.enableLocalFallback) return 0;
    return _unitExtraPrice == 0
        ? (_itemPrice * _cartQuantity) +
            (_extraEgg ? 4000 : 0) +
            (_extraCrackers ? 2000 : 0)
        : (_itemPrice + _unitExtraPrice) * _cartQuantity;
  }

  int get _displayCartQty => CustomerApiService.enableLocalFallback
      ? (_cart.isNotEmpty ? _cart.totalQty : _cartQuantity)
      : _cart.totalQty;

  int get _deliveryFee => _estimatedDeliveryFee;
  int get _serviceFee => _estimatedServiceFee;
  int get _totalPrice {
    final gross = _subtotalPrice +
        _deliveryFee +
        _cart.extraStoreFee +
        _serviceFee -
        _discountAmount;
    return gross < 0 ? 0 : gross;
  }

  Future<void> _refreshLiveEstimate({String? overridePromoCode,
    List<String>? vouchers,
  }) async {
    if (CustomerApiService.enableLocalFallback) return;
    final api = CustomerApiService();
    final version = ++_estimateVersion;
    final ids = vouchers ?? _voucherIds;
    final promoToUse = overridePromoCode ?? _appliedPromoCode;
    if (mounted) {
      setState(() {
        _isEstimating = true;
        _promoFeedbackMessage = null;
      });
    }
    try {
      final farthest = _cart.farthestStoreItem(_dropoffLat, _dropoffLng);
      final estStoreId = farthest != null && farthest.storeId.isNotEmpty
          ? farthest.storeId
          : _selectedStoreId;
      final estPickupLat =
          farthest != null && (farthest.storeLat != 0 || farthest.storeLng != 0)
              ? farthest.storeLat
              : _storeLat;
      final estPickupLng =
          farthest != null && (farthest.storeLat != 0 || farthest.storeLng != 0)
              ? farthest.storeLng
              : _storeLng;
      final est = await api.estimateOrder(
        serviceType: 'FLEX_FOOD',
        vehicleType: 'MOTOR',
        storeId: (estStoreId ?? '').isNotEmpty ? estStoreId : null,
        pickupLat: estPickupLat,
        pickupLng: estPickupLng,
        dropoffLat: _dropoffLat,
        dropoffLng: _dropoffLng,
        itemsSubtotal: _subtotalPrice,
        storeVoucherIds: ids,
        items: ids.isEmpty && promoToUse.trim().isEmpty
            ? const []
            : _cart.items
                  .map(
                    (e) => CustomerOrderItem(
                      menuId: e.menuId,
                      storeId: e.storeId,
                      itemName: e.title,
                      unitPrice: e.unitPrice,
                      qty: e.qty,
                    ),
                  )
                  .toList(),
        promoCode: promoToUse.trim().isNotEmpty ? promoToUse.trim() : null,
      );
      if (!mounted || version != _estimateVersion) return;
      setState(() {
        _estimatedDeliveryFee = est.deliveryFee;
        _estimatedServiceFee = est.appServiceFee;
        _estimatedDistanceKm = est.distanceKm;
        _voucherIds = ids;
        _storeDiscounts = est.storeDiscounts;
        _discountAmount = est.discountAmount;
        _appliedPromoCode = est.promoApplied
            ? promoToUse.trim().toUpperCase()
            : '';
        _promoFeedbackMessage = promoToUse.isNotEmpty && !est.promoApplied
            ? 'Voucher aplikasi tidak memenuhi syarat setelah diskon toko.'
            : null;
        _isEstimating = false;
      });
    } catch (e) {
      if (!mounted || version != _estimateVersion) return;
      setState(() {
        _isEstimating = false;
        _voucherIds = const [];
        _storeDiscounts = const {};
        _appliedPromoCode = '';
        _discountAmount = 0;
          _promoFeedbackMessage = ids.isNotEmpty
            ? 'Voucher tidak tersedia. Periksa kembali total dan pilih ulang voucher.'
            : 'Gagal memuat estimasi. Periksa koneksi.';
      });
    }
  }

  Future<void> _openFoodDetail(Map<String, dynamic> food) async {
    final action = await Navigator.of(context).push<FoodAction>(
      MaterialPageRoute(builder: (_) => FoodDetailPage(food: food)),
    );
    if (!mounted || action == null) return;
    _openCustomizationSheet(food: food, checkout: action == FoodAction.checkout);
  }

  void _openCustomizationSheet({Map<String, dynamic>? food, required bool checkout}) {
    if (food != null) {
      _applyFoodSelection(food);
      _cartQuantity = 1;
      _spicyLevel = null;
      _extraEgg = false;
      _extraCrackers = false;
      _unitExtraPrice = 0;
      _customizationSummary = '';
      _kitchenNotesController.clear();
    }

    showFoodCustomizationSheet(
      context: context,
      initialCartQuantity: _cartQuantity > 0 ? _cartQuantity : 1,
      initialSpicyLevel: _spicyLevel,
      initialExtraEgg: _extraEgg,
      initialExtraCrackers: _extraCrackers,
      kitchenNotesController: _kitchenNotesController,
      foodTitle: _currentFoodTitle,
      foodDesc: _currentFoodDesc,
      foodImage: _currentFoodImage,
      foodPrice: _itemPrice,
      customization: _currentCustomization,
      onConfirmDynamic: (selection) {
        final added = _cart.addItem(
          FlexFoodCartItem(
            menuId: _selectedMenuId ?? '',
            storeId: _selectedStoreId ?? '',
            storeName: _currentRestaurantName,
            storeLat: _storeLat,
            storeLng: _storeLng,
            title: _currentFoodTitle,
            image: _currentFoodImage,
            unitPrice: _itemPrice + selection.unitExtraPrice,
            qty: selection.quantity,
            notes: selection.composedNotes,
          ),
        );
        if (!added) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Maksimal 3 toko dalam satu pesanan. Hapus salah satu toko di keranjang dulu.',
              ),
              duration: Duration(seconds: 3),
            ),
          );
          return;
        }
        setState(() {
          _previousState = _currentState;
          _cartQuantity = _cart.totalQty;
          _unitExtraPrice = selection.unitExtraPrice;
          _spicyLevel = (selection.variantIndex ?? 0) + 1;
          _extraEgg = selection.selectedAddons
              .any((e) => e.toLowerCase().contains('telur'));
          _extraCrackers = selection.selectedAddons
              .any((e) => e.toLowerCase().contains('kerupuk'));
          _customizationSummary = selection.composedNotes;
          if (checkout) _currentState = FlexFoodState.checkout;
        });
        _refreshLiveEstimate();
        if (checkout) {
          ScaffoldMessenger.of(context).clearSnackBars();
          return;
        }
        if (_currentState == FlexFoodState.checkout) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 84),
              content: Text(
                'Ditambahkan (${_cart.totalQty} item, ${_cart.storeCount}/3 toko)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              duration: const Duration(seconds: 2),
              action: SnackBarAction(
                label: 'Keranjang',
                onPressed: _openCartSheet,
              ),
            ),
          );
      },
    );
  }

  void _openCartSheet() {
    ScaffoldMessenger.of(context).clearSnackBars();
    showFlexFoodCartSheet(
      context: context,
      cart: _cart,
      onChanged: () {
        setState(() {
          _cartQuantity = _cart.totalQty;
        });
        _refreshLiveEstimate();
      },
      onGoToCheckout: () {
        if (_cart.isEmpty) return;
        ScaffoldMessenger.of(context).clearSnackBars();
        setState(() {
          _previousState = _currentState;
          _currentState = FlexFoodState.checkout;
        });
        _refreshLiveEstimate();
      },
    );
  }

  bool get _canSystemPop =>
      _currentState == FlexFoodState.grid ||
      (_currentState == FlexFoodState.restaurant &&
          widget.initialState == FlexFoodState.restaurant);

  void _handleSystemBack() {
    switch (_currentState) {
      case FlexFoodState.tracking:
        setState(() => _currentState = FlexFoodState.checkout);
        break;
      case FlexFoodState.checkout:
        setState(() {
          _currentState = _previousState == FlexFoodState.checkout
              ? FlexFoodState.grid
              : _previousState;
        });
        break;
      case FlexFoodState.restaurant:
        if (widget.initialState == FlexFoodState.restaurant) {
          Navigator.of(context).maybePop();
        } else {
          setState(() => _currentState = FlexFoodState.grid);
        }
        break;
      case FlexFoodState.grid:
        Navigator.of(context).maybePop();
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _canSystemPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleSystemBack();
      },
      child: _buildCurrentView(context),
    );
  }

  Widget _buildCurrentView(BuildContext context) {
    switch (_currentState) {
      case FlexFoodState.grid:
        return FoodGridView(
          onBack: () => Navigator.of(context).maybePop(),
          cartQuantity: _displayCartQty,
          cartStoreCount: _cart.storeCount,
          cartSubtotal: _subtotalPrice,
          onOpenCart: _openCartSheet,
          onSelectFood: (food) {
            _openFoodDetail(food);
          },
          onSelectResto: () {
            setState(() {
              _currentState = FlexFoodState.restaurant;
            });
          },
          onSelectRestaurantName: (name) {
            setState(() {
              _currentRestaurantName = name;
              _currentState = FlexFoodState.restaurant;
            });
          },
          onSelectRestaurant: (storeId, name) {
            setState(() {
              if (storeId.isNotEmpty) _selectedStoreId = storeId;
              _currentRestaurantName = name;
              _currentState = FlexFoodState.restaurant;
            });
          },
        );

      case FlexFoodState.restaurant:
        return RestaurantView(
          storeId: _selectedStoreId,
          activePromoCode: _appliedPromoCode,
          onBack: () {
            if (widget.initialState == FlexFoodState.restaurant) {
              Navigator.of(context).maybePop();
            } else {
              setState(() => _currentState = FlexFoodState.grid);
            }
          },
          onOpenCustomization: () => _openFoodDetail({
            'title': _currentFoodTitle, 'desc': _currentFoodDesc,
            'resto': _currentRestaurantName, 'priceInt': _itemPrice,
            'image': _currentFoodImage,
          }),
          onSelectMenuItem: (menuMap) {
            _openFoodDetail(menuMap);
          },
          onGoToCheckout: () {
            setState(() {
              _previousState = FlexFoodState.restaurant;
              _currentState = FlexFoodState.checkout;
            });
            _refreshLiveEstimate();
          },
          onOpenCart: _openCartSheet,
          restaurantName: _currentRestaurantName,
          cartQuantity: _displayCartQty,
          cartStoreCount: _cart.storeCount,
          subtotalPrice: _subtotalPrice,
        );

      case FlexFoodState.checkout:
        return CheckoutView(
          storeId: _cart.farthestStoreItem(_dropoffLat, _dropoffLng)?.storeId ??
              _selectedStoreId,
          menuId: _selectedMenuId,
          cartItems: _cart.items,
          extraStoreCount: _cart.extraStoreCount,
          extraStoreFee: _cart.extraStoreFee,
          onOrderCreated: (id) {
            _activeOrderId = id;
          },
          onBack: () => setState(() => _currentState = _previousState),
          onAddMoreItems: () =>
              setState(() => _currentState = FlexFoodState.restaurant),
          onAddFromOtherStore: () =>
              setState(() => _currentState = FlexFoodState.grid),
          onPlaceOrder: () {
            setState(() {
              _currentState = FlexFoodState.tracking;
            });
          },
          restaurantName: _cart.combinedStoreNames.isNotEmpty
              ? _cart.combinedStoreNames
              : _currentRestaurantName,
          foodTitle: _currentFoodTitle,
          deliveryLabel: _deliveryLabel,
          deliveryAddress: _deliveryAddress,
          deliveryNotes: _deliveryNotes,
          onAddressCoordinatesChanged: (lat, lng) {
            setState(() {
              _dropoffLat = lat;
              _dropoffLng = lng;
            });
          },
          onChangeAddress: (label, address, notes) {
            setState(() {
              _deliveryLabel = label;
              _deliveryAddress = address;
              _deliveryNotes = notes;
            });
            _refreshLiveEstimate();
          },
          cartQuantity: _cartQuantity,
          subtotalPrice: _subtotalPrice,
          spicyLevel: _spicyLevel ?? 1,
          extraEgg: _extraEgg,
          kitchenNotes: _kitchenNotesController.text,
          customizationSummary: _customizationSummary,
          deliveryFee: _deliveryFee,
          serviceFee: _serviceFee,
          discountAmount: _discountAmount,
          storeVoucherIds: _voucherIds,
          storeDiscounts: _storeDiscounts,
          onSelectVouchers: (selection) => _refreshLiveEstimate(
            overridePromoCode: selection.code,
            vouchers: selection.ids,
          ),
          promoCode: _appliedPromoCode,
          promoFeedbackMessage: _promoFeedbackMessage,
          isEstimatingPromo: _isEstimating,
          distanceKm: _estimatedDistanceKm,
          pickupLat: _storeLat,
          pickupLng: _storeLng,
          dropoffLat: _dropoffLat,
          dropoffLng: _dropoffLng,
          onApplyPromo: (code) => _refreshLiveEstimate(overridePromoCode: code),
          onRemovePromo: () => _refreshLiveEstimate(overridePromoCode: ''),
          totalPrice: _totalPrice,
        );

      case FlexFoodState.tracking:
        return FoodTrackingView(
          orderId: _activeOrderId,
          onBack: () {
            if (widget.initialActiveOrder != null ||
                (!CustomerApiService.enableLocalFallback &&
                    _activeOrderId != null)) {
              Navigator.of(context).maybePop();
            } else {
              setState(() => _currentState = FlexFoodState.checkout);
            }
          },
          restaurantName: _currentRestaurantName,
          foodTitle: _currentFoodTitle,
          cartQuantity: _cartQuantity,
          totalPrice: _activeOrderTotalOverride ?? _totalPrice,
          deliveryLabel: _deliveryLabel,
          deliveryAddress: _deliveryAddress,
          onFinish: () {
            if (widget.initialActiveOrder != null) {
              Navigator.of(context).maybePop();
              return;
            }
            setState(() {
              _cart.clear();
              _cartQuantity = 0;
              _currentState = FlexFoodState.grid;
            });
          },
        );
    }
  }
}
