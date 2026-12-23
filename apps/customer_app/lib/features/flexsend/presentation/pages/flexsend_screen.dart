import 'dart:async';

import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/widgets/order_pin_sheet.dart';
import 'package:rideon/core/widgets/driver_tracking_position.dart';
import 'package:rideon/core/widgets/confirm_estimate.dart';

import '../modules/receipt/send_bill.dart';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/features/flexride/presentation/modules/shared/order_flow.dart';

import '../../data/flexsend_fallback_data.dart';
import '../modules/form/add_item_sheet.dart';
import '../modules/form/place_picker_bottom_sheet.dart';
import '../modules/models/flexsend_item_model.dart';
import '../modules/tracking/flexsend_state_views.dart';

export '../modules/models/flexsend_item_model.dart';
export '../modules/tracking/flexsend_state_views.dart' show FlexSendState;

class FlexSendScreen extends StatefulWidget {
  final bool initialEmpty;
  final String? initialPromoCode;
  final String? initialDropoffAddress, initialDropoffLabel, initialDropoffNotes;
  final double? initialDropoffLat, initialDropoffLng;
  final CustomerOrder? resumedOrder;
  final OsmNominatimService? nominatimService;
  final Future<LatLng?> Function()? userPositionLoader;
  final Future<String?> Function(double lat, double lng)? reverseGeocoder;

  const FlexSendScreen({
    super.key,
    this.initialEmpty = true,
    this.initialPromoCode,
    this.initialDropoffAddress,
    this.initialDropoffLabel,
    this.initialDropoffLat,
    this.initialDropoffLng,
    this.initialDropoffNotes,
    this.resumedOrder,
    this.nominatimService,
    this.userPositionLoader,
    this.reverseGeocoder,
  });

  @override
  State<FlexSendScreen> createState() => _FlexSendScreenState();
}

class _FlexSendScreenState extends State<FlexSendScreen>
    with SingleTickerProviderStateMixin, OrderFlow<FlexSendScreen> {
  FlexSendState _currentState = FlexSendState.form;
  final List<FlexSendLocation> _locations = [];

  late AnimationController _radarController;
  Timer? _searchTimer;

  String _orderCode = '';
  String _orderStatus = 'CREATED';
  String _driverId = '';
  String _driverName = '';
  String _driverPlate = '';
  String _driverVehicleBrand = '';
  String _driverAvatarUrl = '';
  String _driverRating = '';
  int? _talanganActualAmount;
  int? _parkingFee;
  String _receiptPhotoUrl = '';
  String _parkingPhotoUrl = '';

  int? _liveDeliveryFee;
  int? _liveExtraStopFee;
  int _liveAppServiceFee = 0;
  int _discountAmount = 0;
  String _appliedPromoCode = '';
  String? _promoFeedbackMessage;
  bool _isEstimatingPromo = false;
  int _estimateGeneration = 0;
  OrderEstimate? _quote;
  CustomerOrder? _snapshot;
  OrderLocation? _delivery;
  List<ShoppingLocation> get _stops => [
    for (final l in _locations)
      ShoppingLocation(
        name: l.name,
        lat: l.lat ?? 0,
        lng: l.lng ?? 0,
        notes: l.notes,
      ),
  ];
  List<CustomerOrderItem> get _items => [
    for (final (index, l) in _locations.indexed)
      for (final item in l.items)
        CustomerOrderItem(
          itemName: item.name,
          qty: item.qty,
          unitPrice: item.price,
          unit: item.unit,
          notes: item.notes ?? '',
          locationIndex: index,
        ),
  ];
  bool get _validPins =>
      _locations.isNotEmpty &&
      _locations.every((l) => l.point?.matches(l.name) == true) &&
      _delivery?.matches(_dropoffAddress) == true;

  String _dropoffAddress = '';
  double _dropoffLat = 0;
  double _dropoffLng = 0;
  bool _dropoffManuallySelected = false;

  bool get _isDropoffAddressUnset {
    final trimmed = _dropoffAddress.trim();
    return trimmed.isEmpty ||
        trimmed.toLowerCase() == 'alamat pengantaran' ||
        trimmed.toLowerCase().contains('belum diatur');
  }

  @override
  void initState() {
    super.initState();
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    final resumed = widget.resumedOrder;
    if (resumed != null &&
        orderSession.accepts(resumed) &&
        resumed.isActive &&
        resumed.serviceType == 'FLEX_SEND') {
      activeOrderId = resumed.id;
      _dropoffAddress = resumed.dropoffAddress;
      _currentState = FlexSendState.searching;
      _locations.addAll([
        for (final (i, stop) in resumed.shoppingLocations.indexed)
          FlexSendLocation(
            name: stop.name,
            address: stop.name,
            lat: stop.lat,
            lng: stop.lng,
            notes: stop.notes,
            items: [
              for (final line in resumed.items.where(
                (line) => line.locationIndex == i,
              ))
                FlexSendItem(
                  name: line.itemName,
                  price: line.unitPrice,
                  qty: line.qty,
                  unit: line.unit,
                  notes: line.notes,
                ),
            ],
          ),
      ]);
      if (resumed.status == 'SEARCHING_DRIVER') _radarController.repeat();
      applyOrderSnapshot(resumed);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (watching(resumed.id, orderGeneration)) watchLiveOrder(resumed.id);
      });
      return;
    }

    if (CustomerApiService.enableLocalFallback) {
      _dropoffAddress = 'Alamat Pengantaran';
    }

    if (CustomerApiService.enableLocalFallback && !widget.initialEmpty) {
      _locations.addAll(FlexSendFallbackData.initialLocations());
    } else if (!CustomerApiService.enableLocalFallback) {
      final address = widget.initialDropoffAddress?.trim() ?? '';
      if (address.isEmpty) {
        _loadUserDeliveryAddress();
      } else {
        _dropoffManuallySelected = true;
        _dropoffAddress = address;
        _delivery = OrderLocation.select(
          label: widget.initialDropoffLabel ?? 'Alamat tersimpan',
          address: address,
          lat: widget.initialDropoffLat,
          lng: widget.initialDropoffLng,
          notes: widget.initialDropoffNotes ?? '',
          source: PinSource.saved,
        );
        _dropoffLat = _delivery?.pin.latitude ?? 0;
        _dropoffLng = _delivery?.pin.longitude ?? 0;
      }
    }
  }

  Future<void> _loadUserDeliveryAddress() async {
    try {
      final addrs = await OsmNominatimService.loadSavedAddresses();
      if (!orderScreenActive || _dropoffManuallySelected) return;
      final validAddrs = addrs
          .where((a) => (a['address'] ?? '').toString().trim().isNotEmpty)
          .toList();
      if (validAddrs.isNotEmpty) {
        final chosen = validAddrs.firstWhere(
          (a) => a['is_default'] == true,
          orElse: () => validAddrs.first,
        );
        final addr = (chosen['address'] ?? '').toString().trim();
        setState(() {
          _dropoffAddress = addr;
          _dropoffLat = (chosen['lat'] as num?)?.toDouble() ?? 0;
          _dropoffLng = (chosen['lng'] as num?)?.toDouble() ?? 0;
          _delivery = OrderLocation.select(
            label: (chosen['label'] ?? '').toString(),
            address: addr,
            lat: _dropoffLat,
            lng: _dropoffLng,
            source: PinSource.saved,
            notes: (chosen['note'] ?? '').toString(),
          );
        });
        if (_locations.isNotEmpty) unawaited(_refreshLiveEstimate());
        return;
      }
      final pos = widget.userPositionLoader != null
          ? await widget.userPositionLoader!()
          : null;
      if (!orderScreenActive || pos == null || _dropoffManuallySelected) return;
      String detectedAddress =
          'Lokasi Saat Ini (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})';
      try {
        if (widget.reverseGeocoder != null) {
          final customAddr =
              (await widget.reverseGeocoder!(pos.latitude, pos.longitude) ?? '')
                  .trim();
          if (customAddr.isNotEmpty) detectedAddress = customAddr;
        }
      } catch (_) {}
      if (!orderScreenActive || _dropoffManuallySelected) return;
      setState(() {
        _dropoffAddress = detectedAddress;
        _dropoffLat = pos.latitude;
        _dropoffLng = pos.longitude;
        _delivery = OrderLocation.select(
          label: 'GPS',
          address: detectedAddress,
          lat: pos.latitude,
          lng: pos.longitude,
          source: PinSource.gps,
          updatedAt: DateTime.now(),
        );
      });
      if (_locations.isNotEmpty) unawaited(_refreshLiveEstimate());
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    stopOrderTracking();
    _radarController.dispose();
    super.dispose();
  }

  int get _totalTalangan =>
      _locations.fold(0, (sum, loc) => sum + loc.subtotal);

  int get _baseOngkir {
    if (_locations.isEmpty) return 0;
    if (!CustomerApiService.enableLocalFallback) {
      if (_liveDeliveryFee == null) return 0;
      final computedBase = _liveDeliveryFee! - _extraStopFee;
      return computedBase > 0 ? computedBase : _liveDeliveryFee!;
    }
    return 12000;
  }

  int get _extraStopFee {
    if (_locations.length <= 1) return 0;
    if (!CustomerApiService.enableLocalFallback) return _liveExtraStopFee ?? 0;
    return (_locations.length - 1) * 2000;
  }

  int get _totalItemsCount =>
      _locations.fold(0, (sum, loc) => sum + loc.items.length);

  int get _itemQuotaFee =>
      CustomerApiService.enableLocalFallback && _totalItemsCount >= 4
      ? 1000
      : 0;

  int get _totalOngkir {
    if (_locations.isEmpty) return 0;
    if (!CustomerApiService.enableLocalFallback && _liveDeliveryFee != null) {
      final net = _liveDeliveryFee! + _liveAppServiceFee - _discountAmount;
      return net < 0 ? 0 : net;
    }
    final net = _baseOngkir + _extraStopFee + _itemQuotaFee - _discountAmount;
    return net < 0 ? 0 : net;
  }

  int get _totalBayar =>
      _quote?.totalCustomerPay ?? (_totalTalangan + _totalOngkir);

  Future<void> _refreshLiveEstimate() async {
    if (CustomerApiService.enableLocalFallback ||
        !mounted ||
        activeOrderId != null) {
      return;
    }
    final gen = ++_estimateGeneration;
    setState(() {
      _quote = null;
      _liveDeliveryFee = null;
      _liveExtraStopFee = null;
      _liveAppServiceFee = 0;
      _discountAmount = 0;
      _appliedPromoCode = '';
      _promoFeedbackMessage = null;
      _isEstimatingPromo =
          _validPins && _locations.every((l) => l.items.isNotEmpty);
    });
    if (!_isEstimatingPromo) return;
    try {
      final extraStops = _locations.length > 1 ? _locations.length - 1 : 0;
      final pickupLat = _locations.first.lat ?? 0;
      final pickupLng = _locations.first.lng ?? 0;
      final est = await CustomerApiService().estimateOrder(
        shoppingLocations: _stops,
        items: _items,
        serviceType: 'FLEX_SEND',
        vehicleType: 'MOTOR',
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: _dropoffLat,
        dropoffLng: _dropoffLng,
        extraStops: extraStops,
        talanganEstAmount: _totalTalangan,
        paymentMethod: 'CASH',
      );
      if (!orderScreenActive ||
          gen != _estimateGeneration ||
          activeOrderId != null) {
        return;
      }
      setState(() {
        if (!_validPins ||
            !est.matches('FLEX_SEND', 'MOTOR') ||
            est.talanganEstAmount != _totalTalangan ||
            est.deliveryFee < est.extraStopFee) {
          _isEstimatingPromo = false;
          return;
        }
        _quote = est;
        _liveDeliveryFee = est.deliveryFee;
        _liveExtraStopFee = est.extraStopFee;
        _liveAppServiceFee = est.appServiceFee;
        _isEstimatingPromo = false;
      });
    } catch (error) {
      if (!orderScreenActive ||
          gen != _estimateGeneration ||
          activeOrderId != null) {
        return;
      }
      setState(() {
        _isEstimatingPromo = false;
        _promoFeedbackMessage = error is CustomerApiException
            ? error.message
            : 'Tarif tidak tersedia. Periksa koneksi.';
      });
    }
  }

  Future<void> _startSearching() async {
    if (CustomerApiService.enableLocalFallback) {
      setState(() {
        _currentState = FlexSendState.searching;
        _radarController.repeat();
      });
      _searchTimer?.cancel();
      _searchTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted && _currentState == FlexSendState.searching) {
          _radarController.stop();
          setState(() => _currentState = FlexSendState.driverFound);
        }
      });
      return;
    }

    if (activeOrderId != null || _currentState != FlexSendState.form) return;
    await submitOrder(_createSend);
  }

  Future<void> _createSend() async {
    final api = CustomerApiService();

    if (_isDropoffAddressUnset || _delivery?.matches(_dropoffAddress) != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Harap pilih alamat pengantaran terlebih dahulu.'),
          backgroundColor: Color(0xFF6B48FC),
        ),
      );
      _openDropoffPicker();
      return;
    }

    final quote = _quote;
    if (!_validPins || quote == null) {
      await _refreshLiveEstimate();
      showOrderMessage(
        _quote == null
            ? 'Periksa setiap pin, barang dan koneksi.'
            : 'Periksa tarif lalu ketuk pesan kembali.',
      );
      return;
    }
    if (!await confirmApproximateFare(context, quote) ||
        !orderScreenActive ||
        !_validPins ||
        quote != _quote) {
      return;
    }
    final stops = _stops;
    final CustomerOrder order;
    try {
      order = await api.createOrder(
        serviceType: 'FLEX_SEND',
        pickupAddress: stops.first.name,
        pickupLat: stops.first.lat,
        pickupLng: stops.first.lng,
        dropoffAddress: _dropoffAddress,
        dropoffLat: _dropoffLat,
        dropoffLng: _dropoffLng,
        shoppingLocations: stops,
        items: _items,
        extraStops: stops.length - 1,
        talanganEstAmount: _totalTalangan,
        expectedTotal: quote.totalCustomerPay,
        notes: _delivery?.notes,
        paymentMethod: 'CASH',
      );
    } on CustomerApiException catch (e) {
      if (const {409, 503}.contains(e.statusCode) && orderScreenActive) {
        await _refreshLiveEstimate();
        showOrderMessage('Periksa perubahan tarif atau pesanan di Aktivitas.');
        return;
      }
      rethrow;
    }
    if (!bindOrder(order)) return;
    _orderCode = order.orderCode.isNotEmpty ? order.orderCode : order.id;
    _currentState = FlexSendState.searching;
    _radarController.repeat();
    applyOrderSnapshot(order);
    watchLiveOrder(order.id);
  }

  @override
  void applyOrderSnapshot(CustomerOrder order) {
    setState(() {
      _orderStatus = order.status;
      if (order.orderCode.isNotEmpty) _orderCode = order.orderCode;
      _driverId = order.driverId;
      _driverName = order.driverName;
      _driverPlate = order.driverPlate;
      _driverVehicleBrand = order.driverVehicleBrand;
      _driverAvatarUrl = order.driverAvatarUrl;
      _driverRating = order.driverRating > 0
          ? order.driverRating.toStringAsFixed(1)
          : '—';
      _snapshot = order;
      _liveDeliveryFee = order.deliveryFee;
      _liveExtraStopFee = order.extraStopFee;
      _liveAppServiceFee = order.appServiceFee;
      _discountAmount = order.discountAmount;
      _appliedPromoCode = order.promoCode;
      if (order.actualReported) {
        _talanganActualAmount = order.talanganActualAmount;
      }
      if (order.parkingFee >= 0) _parkingFee = order.parkingFee;
      _receiptPhotoUrl = order.receiptPhotoUrl;
      _parkingPhotoUrl = order.parkingPhotoUrl;
      _applyFlexSendStatus(order.status);
    });
  }

  void _applyFlexSendStatus(String status) {
    final up = status.toUpperCase();
    _orderStatus = up;

    if (up == 'SEARCHING_DRIVER') {
      if (!_radarController.isAnimating) _radarController.repeat();
      _currentState = FlexSendState.searching;
      return;
    }
    if (_snapshot?.pendingReceipt == true ||
        _snapshot?.rejectedReceipt == true ||
        up == 'TALANGAN_CLAIMED') {
      _currentState = FlexSendState.receipt;
      return;
    }
    if (_currentState == FlexSendState.receipt && up != 'IN_TRANSIT') return;

    if (up == 'DRIVER_ASSIGNED') {
      _radarController.stop();
      _currentState = FlexSendState.driverFound;
    } else if (up == 'SHOPPING' || up == 'DRIVER_AT_PICKUP') {
      _radarController.stop();
      _currentState = FlexSendState.shopping;
    } else if (up == 'TALANGAN_CLAIMED' ||
        up == 'IN_TRANSIT' ||
        up == 'ON_THE_WAY' ||
        up == 'PICKED_UP') {
      _radarController.stop();
      _currentState = FlexSendState.delivering;
    } else if (up == 'DELIVERED' ||
        up == 'ARRIVED_AT_DROPOFF' ||
        up == 'COMPLETED') {
      _radarController.stop();
      _currentState = FlexSendState.arrived;
    }
  }

  void _stopLiveSubscriptions() {
    _searchTimer?.cancel();
    stopOrderTracking();
  }

  void _cancelSearching() {
    if (CustomerApiService.enableLocalFallback) {
      onOrderCancelled();
      return;
    }
    cancelActiveOrder('Pelanggan membatalkan pencarian driver FlexSend');
  }

  @override
  void onOrderCancelled() {
    _stopLiveSubscriptions();
    _radarController.stop();
    clearOrder();
    setState(() {
      _orderCode = _driverId = _driverName = _driverPlate = '';
      _driverVehicleBrand = _driverAvatarUrl = _driverRating = '';
      _orderStatus = 'CREATED';
      _snapshot = null;
      _talanganActualAmount = _parkingFee = null;
      _receiptPhotoUrl = _parkingPhotoUrl = '';
      _currentState = FlexSendState.form;
    });
    _refreshLiveEstimate();
    showOrderMessage('Pesanan FlexSend dibatalkan.');
  }

  void _openDropoffPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return PlacePickerBottomSheet(
          locationIndex: 1,
          title: 'Pilih Alamat Pengantaran',
          subtitle: 'Pilih alamat tersimpan atau cari lewat OpenStreetMap',
          searchHint: 'Ketik alamat pengantaran, jalan, perumahan...',
          liveSearchGuide: 'Ketik minimal 2 huruf nama jalan, perumahan, atau gedung untuk mencari alamat pengantaran lewat OpenStreetMap.',
          showStoreSuggestions: false,
          initialLat: _dropoffLat != 0 ? _dropoffLat : null,
          initialLng: _dropoffLng != 0 ? _dropoffLng : null,
          nominatimService: widget.nominatimService,
          onConfirmPin: (address, gps) =>
              _applySelectedDropoff(address, address, null, null, gps),
          onPlaceSelected: (name, address) =>
              _applySelectedDropoff(name, address, null, null),
          onPlaceSelectedWithCoords: (name, address, lat, lng) =>
              _applySelectedDropoff(name, address, lat, lng),
        );
      },
    );
  }

  void _applySelectedDropoff(
    String name,
    String address,
    double? lat,
    double? lng, [
    OrderLocation? initial,
  ]) async {
    final trimmedAddr = address.trim();
    final resolvedAddress =
        trimmedAddr.isNotEmpty && trimmedAddr != 'Lokasi ditentukan pengguna'
        ? trimmedAddr
        : name.trim();
    final chosen = OrderLocation.select(
      label: name,
      address: resolvedAddress,
      lat: lat,
      lng: lng,
      source: PinSource.search,
    );
    final point =
        chosen ??
        await showOrderPinSheet(
          context,
          title: 'Konfirmasi alamat',
          address: resolvedAddress,
          initial: initial,
          delivery: true,
        );
    if (!mounted ||
        !orderScreenActive ||
        point == null ||
        orderBusy ||
        activeOrderId != null) {
      return;
    }
    _delivery = point;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _dropoffManuallySelected = true;
      _dropoffAddress = point.address;
      _dropoffLat = point.pin.latitude;
      _dropoffLng = point.pin.longitude;
    });
    if (_locations.isNotEmpty) unawaited(_refreshLiveEstimate());
  }

  Future<void> _addStop(
    String name,
    String address,
    double? lat,
    double? lng, [
    OrderLocation? initial,
  ]) async {
    if (CustomerApiService.enableLocalFallback) {
      setState(
        () => _locations.add(
          FlexSendLocation(name: name, address: address, lat: lat, lng: lng),
        ),
      );
      return;
    }
    final text = [
      name,
      if (address != name && address != 'Lokasi ditentukan pengguna') address,
    ].where((s) => s.trim().isNotEmpty).join(', ');
    final choice = await showOrderPinSheet(
      context,
      title: 'Konfirmasi lokasi belanja',
      address: text,
      shopping: true,
      initial:
          initial ??
          OrderLocation.select(
            label: name,
            address: text,
            lat: lat,
            lng: lng,
            source: PinSource.search,
          ),
    );
    if (!orderScreenActive ||
        choice == null ||
        activeOrderId != null ||
        orderBusy ||
        _locations.length >= 3) {
      return;
    }
    setState(
      () => _locations.add(
        FlexSendLocation(
          name: choice.address,
          address: choice.address,
          lat: choice.pin.latitude,
          lng: choice.pin.longitude,
          notes: choice.notes,
          point: choice,
        ),
      ),
    );
    _refreshLiveEstimate();
  }

  void _openPlacePicker() {
    if (_locations.length >= 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lokasi singgah belanja maksimal 3 tempat'),
          backgroundColor: Color(0xFF6B48FC),
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return PlacePickerBottomSheet(
          locationIndex: _locations.length + 1,
          initialLat: _dropoffLat != 0 ? _dropoffLat : null,
          initialLng: _dropoffLng != 0 ? _dropoffLng : null,
          nominatimService: widget.nominatimService,
          onPlaceSelected: (name, address) =>
              _addStop(name, address, null, null),
          onConfirmPin: (address, gps) =>
              _addStop(address, address, null, null, gps),
          onPlaceSelectedWithCoords: _addStop,
        );
      },
    );
  }

  void _openAddItemSheet(int locationIndex) {
    if (locationIndex < 0 || locationIndex >= _locations.length) return;
    showAddItemSheet(
      context: context,
      locationIndex: locationIndex + 1,
      onSaveItem: (newItem) {
        setState(() => _locations[locationIndex].items.add(newItem));
        _refreshLiveEstimate();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!orderSession.current && activeOrderId != null) {
      return Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: const Center(child: Text('Sesi pesanan berakhir.')),
      );
    }
    final snapshot = _snapshot;
    if (_currentState == FlexSendState.receipt &&
        snapshot != null &&
        !CustomerApiService.enableLocalFallback) {
      return Scaffold(
        appBar: AppBar(title: const Text('Rincian FlexSend')),
        body: ListView(
          children: [
            SendBill(order: snapshot, refresh: () => refreshOrder(snapshot.id)),
          ],
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        FlexSendStateViewBuilder(
          quoteReady: CustomerApiService.enableLocalFallback || _quote != null,
          currentState: _currentState,
          radarController: _radarController,
          locations: _locations,
          baseOngkir: _baseOngkir,
          extraStopFee: _extraStopFee,
          itemQuotaFee: _itemQuotaFee,
          appServiceFee: _liveAppServiceFee,
          discountAmount: _discountAmount,
          appliedPromoCode: _appliedPromoCode,
          promoFeedbackMessage: _promoFeedbackMessage,
          isEstimatingPromo: _isEstimatingPromo,
          totalOngkir: _totalOngkir,
          totalTalangan: _totalTalangan,
          totalBayar: _totalBayar,
          dropoffAddress: _dropoffAddress,
          activeOrderId: activeOrderId,
          orderCode: _orderCode,
          driverId: _driverId,
          driverName: _driverName,
          driverPlate: _driverPlate,
          driverVehicleBrand: _driverVehicleBrand,
          driverRating: _driverRating,
          driverAvatarUrl: _driverAvatarUrl,
          orderStatus: _orderStatus,
          talanganActualAmount: _talanganActualAmount,
          parkingFee: _parkingFee,
          pickupLat: snapshot?.pickupLat,
          pickupLng: snapshot?.pickupLng,
          dropoffLat: snapshot?.dropoffLat,
          dropoffLng: snapshot?.dropoffLng,
          driverLat: tracking.fix?.lat,
          driverLng: tracking.fix?.lng,
          durationMin: snapshot?.durationMin ?? 0,
          receiptPhotoUrl: _receiptPhotoUrl,
          parkingPhotoUrl: _parkingPhotoUrl,
          onAddLocation: _openPlacePicker,
          onDeleteLocation: (index) {
            setState(() => _locations.removeAt(index));
            _refreshLiveEstimate();
          },
          onAddItem: _openAddItemSheet,
          onStartSearching: _startSearching,
          onRetryQuote: _refreshLiveEstimate,
          onEditDropoffAddress: _openDropoffPicker,
          onCancelSearching: _cancelSearching,
          onLeaveTracking: () => Navigator.of(context).maybePop(),
          onTransitionState: (next) {
            if (!CustomerApiService.enableLocalFallback &&
                next != FlexSendState.receipt) {
              return;
            }
            _searchTimer?.cancel();
            _radarController.stop();
            setState(() => _currentState = next);
            final orderId = activeOrderId;
            if (next == FlexSendState.receipt && orderId != null) {
              unawaited(refreshOrder(orderId));
            }
          },
        ),
        if (!CustomerApiService.enableLocalFallback &&
            const {
              FlexSendState.searching,
              FlexSendState.driverFound,
              FlexSendState.shopping,
              FlexSendState.delivering,
            }.contains(_currentState))
          IgnorePointer(child: DriverTrackingPosition(tracking: tracking)),
        if (orderBusy && _currentState == FlexSendState.form)
          const AbsorbPointer(child: Center(child: CircularProgressIndicator()))
        else if (orderBusy)
          const SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: LinearProgressIndicator(),
            ),
          ),
      ],
    );
  }
}
