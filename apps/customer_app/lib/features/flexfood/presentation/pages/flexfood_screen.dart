import 'dart:async';

import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/features/flexride/presentation/modules/shared/order_flow.dart';

import '../../data/food_cart.dart';
import '../modules/checkout/checkout_view.dart';
import '../modules/customization/food_customization_sheet.dart';
import '../modules/food_grid/food_grid_view.dart';
import '../modules/restaurant/restaurant_view.dart';
import '../modules/tracking/food_tracking_view.dart';

class FlexFoodScreen extends StatefulWidget {
  final FlexFoodState initialState;
  final Map<String, dynamic>? initialFood;
  final String? initialRestaurantName;
  final String? initialStoreId;
  final String? initialPromoCode;
  final int initialCatalogTab;
  final String? initialMenuCategory;

  const FlexFoodScreen({
    super.key,
    this.initialState = FlexFoodState.grid,
    this.initialFood,
    this.initialRestaurantName,
    this.initialStoreId,
    this.initialPromoCode,
    this.initialCatalogTab = 0,
    this.initialMenuCategory,
  });

  @override
  State<FlexFoodScreen> createState() => _FlexFoodScreenState();
}

enum FlexFoodState { grid, restaurant, checkout, tracking }

class _FlexFoodScreenState extends State<FlexFoodScreen> {
  final _session = OrderSession();
  final _demo = CustomerApiService.enableLocalFallback;
  late FlexFoodState _currentState;
  FlexFoodState _previousState = FlexFoodState.grid;
  String? _browsingId;
  String _browsingName = '';
  PublicStore? _detail;
  FoodCart? _cart;
  CustomerOrder? _order;
  String? _orderAddress;
  OrderLocation? _location;
  OrderEstimate? _estimate;
  int _quoteGeneration = 0;

  String? _feedback;
  String? _conflict;
  int? _rejectedTotal;
  bool _loading = false;

  bool get _editable => mounted && _session.current && _order == null;
  String get _address =>
      _location?.address ??
      (_demo
          ? 'Jl. Brawl No. 77'
          : 'Belum diatur (tap Ubah untuk pilih lokasi)');
  String get _label => _location?.label ?? (_demo ? 'Rumah' : 'Alamat Anda');
  int get _deliveryFee => _estimate?.deliveryFee ?? (_demo ? 8000 : 0);
  int get _serviceFee => _estimate?.appServiceFee ?? (_demo ? 2000 : 0);
  int get _total =>
      (_cart?.subtotal ?? 0) +
      _deliveryFee +
      _serviceFee -
      (_estimate?.discountAmount ?? 0);

  @override
  void initState() {
    super.initState();
    _currentState = widget.initialState == FlexFoodState.restaurant
        ? FlexFoodState.restaurant
        : FlexFoodState.grid;
    _browsingId = widget.initialStoreId;
    _browsingName = widget.initialRestaurantName ?? '';

    if (!_demo) _loadUserDeliveryAddress();
    final food = widget.initialFood;
    if (food != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_editable) _openCustomizationSheet(food);
      });
    }
  }

  void _selectLocation(OrderLocation choice) {
    if (!_editable) return;
    setState(() => _location = choice);
    _refreshLiveEstimate();
  }

  Future<void> _loadUserDeliveryAddress() async {
    try {
      final addrs = await OsmNominatimService.loadSavedAddresses();
      if (!_editable || addrs.isEmpty || _location != null) return;
      final chosen = addrs.firstWhere(
        (a) => a['is_default'] == true,
        orElse: () => addrs.first,
      );
      final choice = OrderLocation.select(
        label: (chosen['label'] ?? '').toString(),
        address: (chosen['address'] ?? '').toString(),
        lat: (chosen['lat'] as num?)?.toDouble(),
        lng: (chosen['lng'] as num?)?.toDouble(),
        notes: (chosen['note'] ?? '').toString(),
        source: PinSource.saved,
      );
      if (choice != null) _selectLocation(choice);
    } catch (_) {
      // The address picker remains available if saved addresses cannot load.
    }
  }

  Future<void> _refreshLiveEstimate({bool reloadCatalog = false}) async {
    if (_demo ||
        !_editable ||
        _cart == null ||
        _currentState != FlexFoodState.checkout) {
      return;
    }
    final generation = ++_quoteGeneration;
    bool current() =>
        _editable &&
        generation == _quoteGeneration &&
        _currentState == FlexFoodState.checkout;
    final api = CustomerApiService();
    setState(() {
      _estimate = null;
      _loading = true;
      _feedback = null;
    });
    try {
      if (reloadCatalog) {
        final store = await api.getStoreDetail(_cart!.store.id);
        if (!current()) return;
        if (store.id != _cart!.store.id || store.storeName.trim().isEmpty) {
          throw CustomerApiException('Detail restoran tidak sesuai.');
        }
        _cart = _cart!.refreshed(store);
        _conflict = null;
      }
      final cart = _cart!;
      if (_conflict != null || cart.problem != null) return;
      final store = cart.store;
      if (!OrderLocation.validPoint(store.lat, store.lng)) {
        _conflict = 'Pin restoran belum tersedia.';
        return;
      }
      final destination = _location;
      if (destination == null || !destination.matches(_address)) return;
      final est = await api.estimateOrder(
        serviceType: 'FLEX_FOOD',
        vehicleType: 'MOTOR',
        storeId: store.id,
        pickupLat: store.lat,
        pickupLng: store.lng,
        dropoffLat: destination.pin.latitude,
        dropoffLng: destination.pin.longitude,
        itemsSubtotal: cart.subtotal,
        paymentMethod: 'QRIS',
      );
      if (!current()) return;
      if (!est.matches('FLEX_FOOD', 'MOTOR') ||
          est.itemsSubtotal != cart.subtotal ||
          est.totalCustomerPay !=
              cart.subtotal +
                  est.deliveryFee +
                  est.appServiceFee -
                  est.discountAmount) {
        throw CustomerApiException(
          'Tarif tidak tersedia. Periksa pin dan coba lagi.',
        );
      }
      _estimate = est;
    } catch (error) {
      if (!current()) return;
      final reason = error is CustomerApiException
          ? error.message
          : 'Periksa koneksi dan coba lagi.';
      if (reloadCatalog ||
          error is CustomerApiException && error.statusCode == 409) {
        _conflict = reason;
      } else {
        _feedback = reason;
      }
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _openCustomizationSheet(Map<String, dynamic> food) {
    if (!_editable) return;
    final storeId = _demo
        ? food['resto'].toString()
        : (food['storeId'] ?? '').toString();
    final menuId = _demo
        ? food['title'].toString()
        : (food['menuId'] ?? '').toString();
    if (!_demo &&
        (!OrderSession.validId(storeId) || !OrderSession.validId(menuId))) {
      _showMessage('Identitas restoran atau menu tidak valid.');
      return;
    }
    final detail = food['store'] as PublicStore?;
    final previous = _cart;
    final sameStore = previous?.store.id == storeId;
    final menu = detail == null
        ? PublicMenuItem.fromJson({
            'id': menuId,
            'store_id': storeId,
            'name': food['title'],
            'price': food['priceInt'] is int ? food['priceInt'] : 0,
            'is_available': food['isAvailable'] ?? true,
            'store_is_open': food['storeIsOpen'] ?? true,
            'stock': _demo ? 99 : food['stock'],
            'customization_json': food['customizationJson'],
          })
        : FoodCart(detail).menu(menuId);
    if (menu == null ||
        !menu.canOrder ||
        detail?.isOpen == false ||
        detail != null && detail.id != storeId) {
      _showMessage('Restoran tutup atau menu tidak tersedia.');
      return;
    }
    final remaining = menu.stock - (sameStore ? previous!.count(menuId) : 0);
    if (remaining <= 0) {
      _showMessage('Stok ${menu.name} hanya ${menu.stock}.');
      return;
    }
    final store =
        detail ??
        PublicStore(
          id: storeId,
          storeName: (food['resto'] ?? '').toString(),
          address: (food['storeAddress'] ?? '').toString(),
          lat: (food['storeLat'] as num?)?.toDouble() ?? 0,
          lng: (food['storeLng'] as num?)?.toDouble() ?? 0,
          menus: [
            if (sameStore)
              ...previous!.store.menus.where((m) => m.id != menuId),
            menu,
          ],
        );
    showFoodCustomizationSheet(
      context: context,
      initialCartQuantity: 1,
      maxQuantity: remaining,
      foodTitle: menu.name,
      foodDesc: (food['desc'] ?? '').toString(),
      foodImage: (food['image'] ?? '').toString(),
      galleryImageUrls:
          (food['galleryImageUrls'] as List?)?.whereType<String>().toList() ??
          const [],
      foodPrice: menu.price,
      customization: menu.customization,
      onConfirmDynamic: (selection) async {
        if (!_editable || previous != _cart) return;
        if (previous != null && !sameStore) {
          final replace = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('Ganti restoran?'),
              content: Text(
                'Keranjang ${previous.store.storeName} akan diganti dengan pesanan dari ${store.storeName}.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const Text('Batal'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Ganti restoran'),
                ),
              ],
            ),
          );
          if (replace != true || !_editable || previous != _cart) return;
          _conflict = null;
          _rejectedTotal = null;
        }
        final base = sameStore ? previous!.refreshed(store) : FoodCart(store);
        _checkout(
          base.add(
            CustomerOrderItem(
              menuId: menu.id,
              itemName: menu.name,
              qty: selection.quantity,
              unitPrice: menu.price + selection.unitExtraPrice,
              variant: selection.selectedVariantLabel ?? '',
              addons: List.unmodifiable(selection.selectedAddons),
              notes: selection.kitchenNotes,
            ),
          ),
        );
      },
    );
  }

  void _checkout(FoodCart cart) {
    if (!_editable) return;
    setState(() {
      _previousState = _currentState;
      _cart = cart;
      _currentState = FlexFoodState.checkout;
    });
    _refreshLiveEstimate();
  }

  void _quantity(int index, int qty) {
    if (!_editable) return;
    final cart = _cart!;
    final row = cart.items[index];
    final next = cart.setQuantity(index, qty);
    if (qty > row.qty &&
        next.count(row.menuId) > (cart.menu(row.menuId)?.stock ?? 0)) {
      _showMessage('Stok ${row.itemName} tidak cukup.');
      return;
    }
    if (next.items.isEmpty) {
      _cart = null;
      _conflict = null;
      _rejectedTotal = null;
      _browse(cart.store.id, cart.store.storeName);
      return;
    }
    setState(() => _cart = next);
    _refreshLiveEstimate();
  }

  void _browse(String id, String name) {
    if (!_editable) return;
    setState(() {
      _detail = null;
      _browsingId = _demo ? name : id;
      _browsingName = name;
      _currentState = FlexFoodState.restaurant;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cart = _cart;
    switch (_currentState) {
      case FlexFoodState.grid:
        return FoodGridView(
          initialTabIndex: widget.initialCatalogTab,
          initialMenuCategory: widget.initialMenuCategory,
          onBack: () => Navigator.of(context).maybePop(),
          onSelectFood: _openCustomizationSheet,
          onSelectRestaurant: _browse,
          onOpenCart: cart == null ? null : () => _checkout(cart),
        );
      case FlexFoodState.restaurant:
        final here = cart?.store.id == _browsingId ? cart : null;
        return RestaurantView(
          storeId: _browsingId,

          onBack: () {
            if (widget.initialState == FlexFoodState.restaurant) {
              Navigator.of(context).maybePop();
            } else {
              setState(() => _currentState = FlexFoodState.grid);
            }
          },
          onOpenCustomization: () => _openCustomizationSheet({
            'storeId': _browsingId,
            'resto': _browsingName,
            'menuId': 'demo',
            'title': 'Nasi Goreng Spesial',
            'priceInt': 10000,
          }),
          onSelectMenuItem: _openCustomizationSheet,
          onStoreLoaded: (store) => _detail = store,
          onGoToCheckout: () {
            if (here != null) {
              _checkout(_detail == null ? here : here.refreshed(_detail!));
            }
          },
          restaurantName: _browsingName,
          cartQuantity: here?.quantity ?? 0,
          subtotalPrice: here?.subtotal ?? 0,
        );
      case FlexFoodState.checkout:
        final store = cart!.store;
        return CheckoutView(
          cart: cart,
          cartQuantity: cart.quantity,
          storeId: store.id,
          restaurantName: store.storeName,
          onOrderSnapshot: (order) {
            if (_session.accepts(order) &&
                (_order == null || _order!.id == order.id)) {
              _order = order;
              _rejectedTotal = null;
              if (order.dropoffAddress.trim().isNotEmpty) {
                _orderAddress = order.dropoffAddress;
              }
            }
          },
          onOrderCancelled: () {
            _order = null;
            _orderAddress = null;
            _refreshLiveEstimate(reloadCatalog: true);
          },
          onBack: () => setState(() => _currentState = _previousState),
          onAddMoreItems: () => _browse(store.id, store.storeName),
          onQuantity: _quantity,
          conflict: _conflict,
          rejectedTotal: _rejectedTotal,
          onConflict: (reason) {
            if (!_editable) return;
            setState(() {
              _quoteGeneration++;
              _rejectedTotal = _total;
              _estimate = null;
              _conflict = reason;
            });
          },
          onReload: () => _refreshLiveEstimate(reloadCatalog: true),
          onPlaceOrder: () {
            if (!_demo &&
                (!_session.signedIn || !OrderSession.validId(_order?.id))) {
              return;
            }
            setState(() => _currentState = FlexFoodState.tracking);
          },
          deliveryLabel: _label,
          deliveryAddress: _address,
          deliveryNotes:
              _location?.notes ??
              (_demo ? 'Pagar hitam depan pos satpam' : '-'),
          location: _location,
          onLocation: _selectLocation,
          estimate: _estimate,
          subtotalPrice: cart.subtotal,
          deliveryFee: _deliveryFee,
          serviceFee: _serviceFee,
          discountAmount: _estimate?.discountAmount ?? 0,
          promoFeedbackMessage: _feedback,
          isEstimatingPromo: _loading,
          distanceKm: _estimate?.distanceKm ?? 0,
          pickupLat: store.lat,
          pickupLng: store.lng,
          dropoffLat: _location?.pin.latitude ?? 0,
          dropoffLng: _location?.pin.longitude ?? 0,
          totalPrice: _total,
        );
      case FlexFoodState.tracking:
        final order = _order;
        return FoodTrackingView(
          orderId: order?.id,
          onBack: () => Navigator.of(context).maybePop(),
          restaurantName: cart!.store.storeName,
          items: order != null && order.items.isNotEmpty
              ? order.items
              : cart.items,
          cartQuantity: cart.quantity,
          totalPrice: order?.totalCustomerPay ?? _total,
          deliveryLabel: _label,
          deliveryAddress: _orderAddress ?? _address,
          onFinish: () {
            setState(() {
              _order = null;
              _orderAddress = null;
              _cart = null;
              _currentState = FlexFoodState.grid;
            });
          },
        );
    }
  }
}
