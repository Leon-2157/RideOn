import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import '../modules/form/add_item_sheet.dart';
import '../modules/form/place_picker_bottom_sheet.dart';
import '../modules/models/flexsend_item_model.dart';
import '../modules/tracking/flexsend_state_views.dart';

export '../modules/models/flexsend_item_model.dart';
export '../modules/tracking/flexsend_state_views.dart' show FlexSendState;

class FlexSendScreen extends StatefulWidget {
  final bool initialEmpty;
  final String? initialPromoCode;
  final OsmNominatimService? nominatimService;
  final Future<LatLng?> Function()? userPositionLoader;
  final Future<String?> Function(double lat, double lng)? reverseGeocoder;

  const FlexSendScreen({
    super.key,
    this.initialEmpty = true,
    this.initialPromoCode,
    this.nominatimService,
    this.userPositionLoader,
    this.reverseGeocoder,
  });

  @override
  State<FlexSendScreen> createState() => _FlexSendScreenState();
}

class _FlexSendScreenState extends State<FlexSendScreen>
    with SingleTickerProviderStateMixin {
  FlexSendState _currentState = FlexSendState.form;
  final List<FlexSendLocation> _locations = [];

  late AnimationController _radarController;
  Timer? _searchTimer;
  Timer? _pollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbSub;
  String? _activeOrderId;
  int? _talanganActualAmount;
  int? _parkingFee;

  bool get _isLiveMode =>
      CustomerApiService().hasSession && !CustomerApiService.enableLocalFallback;

  @override
  void initState() {
    super.initState();
    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    if (widget.initialPromoCode != null &&
        widget.initialPromoCode!.trim().isNotEmpty) {
      _appliedPromoCode = widget.initialPromoCode!.trim().toUpperCase();
    }

    if (CustomerApiService.enableLocalFallback) {
      _dropoffAddress = 'Alamat Pengantaran';
    }

    if (CustomerApiService.enableLocalFallback && !widget.initialEmpty) {
      _locations.addAll(FlexSendFallbackData.initialLocations());
    } else if (!CustomerApiService.enableLocalFallback) {
      _loadUserDeliveryAddress();
    }
  }

  Future<void> _loadUserDeliveryAddress() async {
    try {
      final addrs = await OsmNominatimService.loadSavedAddresses();
      if (!mounted || _dropoffManuallySelected) return;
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
        });
        if (_locations.isNotEmpty) unawaited(_refreshLiveEstimate());
        return;
      }
      final pos = widget.userPositionLoader != null
          ? await widget.userPositionLoader!()
          : await OsmNominatimService.requestAndGetUserPosition();
      if (!mounted || pos == null || _dropoffManuallySelected) return;
      String detectedAddress =
          'Lokasi Saat Ini (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})';
      try {
        if (widget.reverseGeocoder != null) {
          final customAddr =
              (await widget.reverseGeocoder!(pos.latitude, pos.longitude) ?? '')
                  .trim();
          if (customAddr.isNotEmpty) detectedAddress = customAddr;
        } else {
          final placemarks = await Geocoding().placemarkFromCoordinates(
            pos.latitude,
            pos.longitude,
          );
          if (placemarks.isNotEmpty) {
            final p = placemarks.first;
            final street = (p.street ?? '').trim();
            final subLocality = (p.subLocality ?? '').trim();
            final locality = (p.locality ?? '').trim();
            final subAdmin = (p.subAdministrativeArea ?? '').trim();
            final parts = <String>[
              if (street.isNotEmpty && !street.contains('+')) street,
              if (subLocality.isNotEmpty) subLocality,
              if (locality.isNotEmpty) locality,
              if (subAdmin.isNotEmpty) subAdmin,
            ];
            final joined = parts.toSet().join(', ').trim();
            if (joined.isNotEmpty) detectedAddress = joined;
          }
        }
      } catch (_) {}
      if (!mounted || _dropoffManuallySelected) return;
      setState(() {
        _dropoffAddress = detectedAddress;
        _dropoffLat = pos.latitude;
        _dropoffLng = pos.longitude;
      });
      if (_locations.isNotEmpty) unawaited(_refreshLiveEstimate());
    } catch (_) {}
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _pollTimer?.cancel();
    _rtdbSub?.cancel();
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

  int get _totalBayar => _totalTalangan + _totalOngkir;

  Future<void> _startSearching() async {
    setState(() {
      _activeOrderId = null;
      _orderCode = '';
      _orderStatus = 'CREATED';
      _driverId = '';
      _driverName = '';
      _driverPlate = '';
      _driverVehicleBrand = '';
      _driverAvatarUrl = '';
      _driverRating = '';
      _talanganActualAmount = null;
      _parkingFee = null;
      _currentState = FlexSendState.searching;
      _radarController.repeat();
    });

    if (_isLiveMode) {
      final api = CustomerApiService();
      final pickupText = _locations.isNotEmpty
          ? _locations.map((e) => e.name).join(' -> ')
          : 'Pasar Inpres Lhokseumawe';
      final items = _locations
          .expand((loc) => loc.items.map(
                (it) => CustomerOrderItem(
                  itemName: '${it.name} (${loc.name})',
                  unitPrice: it.price > 0 ? it.price : 10000,
                  qty: it.qty > 0 ? it.qty : 1,
                  notes: it.notes ?? '',
                ),
              ))
          .toList();
      try {
        final order = await api.createOrder(
          serviceType: 'FLEX_SEND',
          vehicleType: 'MOTOR',
          paymentMethod: 'CASH',
          pickupAddress: pickupText,
          dropoffAddress: 'Alamat Customer (Lhokseumawe)',
          talanganEstAmount: _totalTalangan,
          extraStops: _locations.length > 1 ? _locations.length - 1 : 0,
          items: items,
        );
        _activeOrderId = order.id;
        _subscribeFlexSendOrder(order.id);
        return;
      } catch (e) {
        if (mounted) {
          _radarController.stop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal membuat order FlexSend: $e')),
          );
          setState(() => _currentState = FlexSendState.form);
        }
        return;
      }
    }

    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted && _currentState == FlexSendState.searching) {
        _radarController.stop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membuat order FlexSend: $e')),
        );
        setState(() => _currentState = FlexSendState.form);
      }
    }
  }

  void _subscribeFlexSendOrder(String orderId) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _fetchFlexSendSnapshot(orderId),
    );
    _fetchFlexSendSnapshot(orderId);
    if (Firebase.apps.isEmpty) return;
    _rtdbSub?.cancel();
    _rtdbSub = FirebaseDatabase.instance
        .ref('live_orders/$orderId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final status = (raw['status'] ?? '').toString();
        final talangan = (raw['talangan_actual_amount'] as num?)?.toInt();
        final parking = (raw['parking_fee'] as num?)?.toInt();
        final dId = (raw['driver_id'] ?? '').toString();
        final dName = (raw['driver_name'] ?? '').toString();
        final dPlate = (raw['driver_plate'] ?? '').toString();
        final dVehicle = (raw['driver_vehicle_brand'] ?? '').toString();
        final dAvatar = (raw['driver_avatar_url'] ?? '').toString();
        final prevDriverId = _driverId;
        setState(() {
          if (talangan != null && talangan > 0) {
            _talanganActualAmount = talangan;
          }
          if (parking != null && parking >= 0) _parkingFee = parking;
          if (dId.isNotEmpty) _driverId = dId;
          if (dName.isNotEmpty) _driverName = dName;
          if (dPlate.isNotEmpty) _driverPlate = dPlate;
          if (dVehicle.isNotEmpty) _driverVehicleBrand = dVehicle;
          if (dAvatar.isNotEmpty) _driverAvatarUrl = dAvatar;
          if (status.isNotEmpty) _applyFlexSendStatus(status);
        });
        if (dId.isNotEmpty &&
            (dId != prevDriverId || _driverName.isEmpty) &&
            dName.isEmpty) {
          unawaited(_fetchFlexSendSnapshot(orderId));
        }
      }
    }, onError: (_) {});
  }

  Future<void> _fetchFlexSendSnapshot(String orderId) async {
    try {
      final order = await CustomerApiService().getOrder(orderId);
      if (!mounted) return;
      setState(() {
        _orderStatus = order.status;
        if (order.orderCode.isNotEmpty) _orderCode = order.orderCode;
        if (order.driverId.isNotEmpty) _driverId = order.driverId;
        if (order.driverName.isNotEmpty) _driverName = order.driverName;
        if (order.driverPlate.isNotEmpty) _driverPlate = order.driverPlate;
        if (order.driverVehicleBrand.isNotEmpty) {
          _driverVehicleBrand = order.driverVehicleBrand;
        }
        if (order.driverAvatarUrl.isNotEmpty) {
          _driverAvatarUrl = order.driverAvatarUrl;
        }
        if (order.driverRating > 0) {
          _driverRating = order.driverRating.toStringAsFixed(1);
        }
        if (order.talanganActualAmount > 0) {
          _talanganActualAmount = order.talanganActualAmount;
        }
        if (order.parkingFee >= 0) _parkingFee = order.parkingFee;
        _applyFlexSendStatus(order.status);
      });
    } catch (_) {}
  }

  void _applyFlexSendStatus(String status) {
    final up = status.toUpperCase();
    _orderStatus = up;
    if (up == 'CANCELLED') {
      _stopLiveSubscriptions();
      _radarController.stop();
      _activeOrderId = null;
      _currentState = FlexSendState.form;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pesanan FlexSend dibatalkan.')),
        );
      }
      return;
    }
    if (_currentState == FlexSendState.receipt) return;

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
    _pollTimer?.cancel();
    _rtdbSub?.cancel();
  }

  void _subscribeFlexSendOrder(String orderId) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _fetchFlexSendSnapshot(orderId),
    );
    _fetchFlexSendSnapshot(orderId);
    if (Firebase.apps.isEmpty) return;
    _rtdbSub?.cancel();
    _rtdbSub = FirebaseDatabase.instance
        .ref('live_orders/$orderId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final status = (raw['status'] ?? '').toString();
        final talangan = (raw['talangan_actual_amount'] as num?)?.toInt();
        final parking = (raw['parking_fee'] as num?)?.toInt();
        setState(() {
          if (talangan != null && talangan > 0) {
            _talanganActualAmount = talangan;
          }
          if (parking != null && parking >= 0) _parkingFee = parking;
          if (status.isNotEmpty) _applyFlexSendStatus(status);
        });
      }
    }, onError: (_) {});
  }

  Future<void> _fetchFlexSendSnapshot(String orderId) async {
    try {
      final order = await CustomerApiService().getOrder(orderId);
      if (!mounted) return;
      setState(() {
        if (order.talanganActualAmount > 0) {
          _talanganActualAmount = order.talanganActualAmount;
        }
        if (order.parkingFee >= 0) _parkingFee = order.parkingFee;
        _applyFlexSendStatus(order.status);
      });
    } catch (_) {}
  }

  void _applyFlexSendStatus(String status) {
    final up = status.toUpperCase();
    if (up == 'DRIVER_ASSIGNED') {
      _radarController.stop();
      _currentState = FlexSendState.driverFound;
    } else if (up == 'DRIVER_AT_PICKUP' || up == 'SHOPPING') {
      _radarController.stop();
      _currentState = FlexSendState.shopping;
    } else if (up == 'IN_TRANSIT' || up == 'ON_THE_WAY' || up == 'PICKED_UP') {
      _radarController.stop();
      _currentState = FlexSendState.delivering;
    } else if (up == 'DELIVERED' || up == 'ARRIVED_AT_DROPOFF' || up == 'COMPLETED') {
      _radarController.stop();
      _currentState = FlexSendState.arrived;
    }
  }

  void _cancelSearching() {
    _stopLiveSubscriptions();
    _radarController.stop();
    final orderToCancel = _activeOrderId;
    _activeOrderId = null;
    if (!CustomerApiService.enableLocalFallback &&
        orderToCancel != null &&
        orderToCancel.isNotEmpty &&
        CustomerApiService().hasSession) {
      unawaited(
        CustomerApiService()
            .cancelOrder(
              orderToCancel,
              reason: 'Pelanggan membatalkan pencarian driver FlexSend',
            )
            .catchError((_) {}),
      );
    }
    setState(() => _currentState = FlexSendState.form);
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
          liveSearchGuide:
              'Ketik minimal 2 huruf nama jalan, perumahan, atau gedung untuk mencari alamat pengantaran lewat OpenStreetMap.',
          showStoreSuggestions: false,
          initialLat: _dropoffLat != 0 ? _dropoffLat : null,
          initialLng: _dropoffLng != 0 ? _dropoffLng : null,
          nominatimService: widget.nominatimService,
          onPlaceSelected: (name, address) =>
              _applySelectedDropoff(name, address, null, null),
          onPlaceSelectedWithCoords: (name, address, lat, lng) =>
              _applySelectedDropoff(name, address, lat, lng),
        );
      },
    );
  }

  void _applySelectedDropoff(
      String name, String address, double? lat, double? lng) {
    final trimmedAddr = address.trim();
    final resolvedAddress =
        trimmedAddr.isNotEmpty && trimmedAddr != 'Lokasi ditentukan pengguna'
            ? trimmedAddr
            : name.trim();
    if (resolvedAddress.isEmpty) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _dropoffManuallySelected = true;
      _dropoffAddress = resolvedAddress;
      _dropoffLat = lat ?? 0;
      _dropoffLng = lng ?? 0;
    });
    if (_locations.isNotEmpty) unawaited(_refreshLiveEstimate());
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
          onPlaceSelected: (name, address) {
            setState(() => _locations
                .add(FlexSendLocation(name: name, address: address)));
            _refreshLiveEstimate();
          },
          onPlaceSelectedWithCoords: (name, address, lat, lng) {
            setState(() => _locations.add(FlexSendLocation(
                  name: name,
                  address: address,
                  lat: lat,
                  lng: lng,
                )));
            _refreshLiveEstimate();
          },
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
    switch (_currentState) {
      case FlexSendState.form:
        return ShoppingFormView(
          onBack: () => Navigator.of(context).maybePop(),
          locations: _locations,
          onAddLocation: _openPlacePicker,
          onDeleteLocation: (index) {
            setState(() {
              _locations.removeAt(index);
            });
          },
          onAddItem: _openAddItemSheet,
          onStartSearching: _startSearching,
          baseOngkir: _baseOngkir,
          extraStopFee: _extraStopFee,
          itemQuotaFee: _itemQuotaFee,
          totalOngkir: _totalOngkir,
          totalTalangan: _totalTalangan,
          totalBayar: _totalBayar,
        );

      case FlexSendState.searching:
        return FlexSendSearchingView(
          radarController: _radarController,
          locations: _locations,
          totalBayar: _totalBayar,
          onCancel: _cancelSearching,
          onDriverFound: () {
            _searchTimer?.cancel();
            _radarController.stop();
            setState(() => _currentState = FlexSendState.driverFound);
          },
        );

      case FlexSendState.driverFound:
        return DriverFoundView(
          onBack: () {
            _searchTimer?.cancel();
            _radarController.stop();
            setState(() => _currentState = FlexSendState.form);
          },
          onProceed: () {
            setState(() {
              _currentState = FlexSendState.shopping;
            });
          },
        );

      case FlexSendState.shopping:
        return ShoppingProgressView(
          locations: _locations,
          onBack: () {
            _searchTimer?.cancel();
            _radarController.stop();
            setState(() => _currentState = FlexSendState.form);
          },
          onAdvanceToDelivering: () {
            setState(() => _currentState = FlexSendState.delivering);
          },
        );

      case FlexSendState.delivering:
        return DeliveringProgressView(
          locations: _locations,
          onBack: () {
            _searchTimer?.cancel();
            _radarController.stop();
            setState(() => _currentState = FlexSendState.form);
          },
          onAdvanceToArrived: () {
            setState(() => _currentState = FlexSendState.arrived);
          },
        );

      case FlexSendState.arrived:
        return DriverArrivedView(
          locations: _locations,
          onBack: () {
            setState(() => _currentState = FlexSendState.delivering);
          },
          onSeeReceipt: () {
            setState(() => _currentState = FlexSendState.receipt);
          },
        );

      case FlexSendState.receipt:
        return ShoppingReceiptView(
          locations: _locations,
          baseOngkir: _baseOngkir,
          extraStopFee: _extraStopFee,
          itemQuotaFee: _itemQuotaFee,
          totalOngkir: _totalOngkir,
          totalTalangan: _totalTalangan,
          totalBayar: _totalBayar,
          orderId: _activeOrderId,
          talanganActualOverride: _talanganActualAmount,
          parkingFeeOverride: _parkingFee,
          onFinish: () => Navigator.of(context).maybePop(),
        );
    }
  }
}
