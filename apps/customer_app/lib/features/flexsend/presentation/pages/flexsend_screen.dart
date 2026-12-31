import 'package:rideon/core/widgets/driver_search_guard.dart';
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/core/widgets/order_account_guard.dart';
import 'package:rideon/features/chat/presentation/modules/call/voice_call_overlay.dart';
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
  final CustomerOrder? initialActiveOrder;
  final OsmNominatimService? nominatimService;
  final Future<LatLng?> Function()? userPositionLoader;
  final Future<String?> Function(double lat, double lng)? reverseGeocoder;

  const FlexSendScreen({
    super.key,
    this.initialEmpty = true,
    this.initialPromoCode,
    this.initialActiveOrder,
    this.nominatimService,
    this.userPositionLoader,
    this.reverseGeocoder,
  });

  @override
  State<FlexSendScreen> createState() => _FlexSendScreenState();
}

class _FlexSendScreenState extends State<FlexSendScreen>
    with SingleTickerProviderStateMixin, DriverSearchGuard<FlexSendScreen> {
  FlexSendState _currentState = FlexSendState.form;
  final List<FlexSendLocation> _locations = [];

  late AnimationController _radarController;
  Timer? _searchTimer;
  Timer? _pollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbSub;
  StreamSubscription<DatabaseEvent>? _rtdbDriverSub;
  StreamSubscription<DatabaseEvent>? _rtdbCallSub;
  bool _showingIncomingCall = false;

  String? _activeOrderId;
  String _orderCode = '';
  String _orderStatus = 'CREATED';
  String _driverId = '';
  String _trackedDriverId = '';
  double? _pickupLat;
  double? _pickupLng;
  double? _driverLat;
  double? _driverLng;
  double? _driverHeading;
  String _driverName = '';
  String _driverPlate = '';
  String _driverVehicleBrand = '';
  String _driverAvatarUrl = '';
  String _driverRating = '';
  int? _talanganActualAmount;
  int? _parkingFee;

  int? _liveDeliveryFee;
  int? _liveExtraStopFee;
  int _liveAppServiceFee = 0;
  int _discountAmount = 0;
  String _appliedPromoCode = '';
  String? _promoFeedbackMessage;
  bool _isEstimatingPromo = false;
  int _estimateGeneration = 0;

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
    if (widget.initialPromoCode != null &&
        widget.initialPromoCode!.trim().isNotEmpty) {
      _appliedPromoCode = widget.initialPromoCode!.trim().toUpperCase();
    }

    if (CustomerApiService.enableLocalFallback) {
      _dropoffAddress = 'Alamat Pengantaran';
    }

    if (widget.initialActiveOrder != null) {
      final ord = widget.initialActiveOrder!;
      _activeOrderId = ord.id;
      _orderCode = ord.orderCode.isNotEmpty ? ord.orderCode : ord.id;
      _orderStatus = ord.status;
      _dropoffAddress = ord.dropoffAddress;
      _dropoffLat = ord.dropoffLat;
      _dropoffLng = ord.dropoffLng;
      _dropoffManuallySelected = ord.dropoffAddress.trim().isNotEmpty;
      if (ord.pickupLat != 0 || ord.pickupLng != 0) {
        _pickupLat = ord.pickupLat;
        _pickupLng = ord.pickupLng;
      }
      _driverId = ord.driverId;
      _driverName = ord.driverName;
      _driverPlate = ord.driverPlate;
      _driverVehicleBrand = ord.driverVehicleBrand;
      _driverAvatarUrl = ord.driverAvatarUrl;
      if (ord.driverRating > 0) {
        _driverRating = ord.driverRating.toStringAsFixed(1);
      }
      if (ord.talanganActualAmount > 0) {
        _talanganActualAmount = ord.talanganActualAmount;
      }
      _parkingFee = ord.parkingFee;
      _liveDeliveryFee = ord.deliveryFee;
      _liveAppServiceFee = ord.appServiceFee;
      _discountAmount = ord.discountAmount;
      if (ord.items.isNotEmpty) {
        _locations.add(
          FlexSendLocation(
            name: ord.pickupAddress.isNotEmpty
                ? ord.pickupAddress
                : 'Lokasi Belanja',
            address: ord.pickupAddress,
            lat: ord.pickupLat != 0 ? ord.pickupLat : null,
            lng: ord.pickupLng != 0 ? ord.pickupLng : null,
            items: ord.items
                .map(
                  (it) => FlexSendItem(
                    name: it.itemName,
                    qty: it.qty,
                    price: it.unitPrice,
                    notes: it.notes,
                  ),
                )
                .toList(),
          ),
        );
      }
      _currentState = FlexSendState.searching;
      _applyFlexSendStatus(ord.status);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _subscribeFlexSendOrder(ord.id);
        if (ord.driverId.isNotEmpty) {
          _subscribeDriverLocation(ord.driverId);
        }
      });
      return;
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
    _rtdbDriverSub?.cancel();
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

  Future<void> _refreshLiveEstimate({String? overridePromoCode}) async {
    if (CustomerApiService.enableLocalFallback) return;
    final gen = ++_estimateGeneration;
    if (_locations.isEmpty) {
      setState(() {
        _liveDeliveryFee = null;
        _liveExtraStopFee = null;
        _liveAppServiceFee = 0;
        _discountAmount = 0;
      });
      return;
    }

    final promoToUse = overridePromoCode ?? _appliedPromoCode;
    if (mounted) {
      setState(() {
        _isEstimatingPromo = true;
        _promoFeedbackMessage = null;
      });
    }
    try {
      final extraStops = _locations.length > 1 ? _locations.length - 1 : 0;
      final pickupLat = _locations.first.lat ?? 0;
      final pickupLng = _locations.first.lng ?? 0;
      final est = await CustomerApiService().estimateOrder(
        serviceType: 'FLEX_SEND',
        vehicleType: 'MOTOR',
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: _dropoffLat,
        dropoffLng: _dropoffLng,
        extraStops: extraStops,
        talanganEstAmount: _totalTalangan,
        promoCode: promoToUse.trim().isNotEmpty ? promoToUse.trim() : null,
      );
      if (!mounted || gen != _estimateGeneration) return;
      setState(() {
        _liveDeliveryFee = est.deliveryFee;
        _liveExtraStopFee = est.extraStopFee;
        _liveAppServiceFee = est.appServiceFee;
        if (promoToUse.trim().isNotEmpty) {
          if (est.promoApplied || est.discountAmount > 0) {
            _appliedPromoCode = est.promoCode.isNotEmpty
                ? est.promoCode
                : promoToUse.trim().toUpperCase();
            _discountAmount = est.discountAmount;
            _promoFeedbackMessage = null;
          } else {
            _appliedPromoCode = promoToUse.trim().toUpperCase();
            _discountAmount = 0;
            _promoFeedbackMessage = est.promoMessage.isNotEmpty
                ? est.promoMessage
                : 'Kode promo tidak berlaku untuk layanan FlexSend.';
          }
        } else {
          _appliedPromoCode = '';
          _discountAmount = 0;
          _promoFeedbackMessage = null;
        }
        _isEstimatingPromo = false;
      });
    } catch (_) {
      if (!mounted || gen != _estimateGeneration) return;
      setState(() {
        _isEstimatingPromo = false;
        if (promoToUse.trim().isNotEmpty) {
          _discountAmount = 0;
          _promoFeedbackMessage = 'Gagal memvalidasi kode promo.';
        }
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

    final api = CustomerApiService();
    if (!api.hasSession) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Silakan masuk ke akun terlebih dahulu untuk memesan FlexSend.'),
        ),
      );
      return;
    }
    final ready = await ensureAccountReadyForOrder(context);
    if (!ready || !mounted) return;

    if (_isDropoffAddressUnset && _dropoffLat == 0 && _dropoffLng == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Harap pilih alamat pengantaran terlebih dahulu.'),
          backgroundColor: Color(0xFF6B48FC),
        ),
      );
      _openDropoffPicker();
      return;
    }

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

    final pickupText = _locations.isNotEmpty
        ? _locations.map((e) => e.name).join(' -> ')
        : 'Lokasi Belanja';
    final items = _locations
        .expand((loc) => loc.items.map(
              (it) => CustomerOrderItem(
                itemName: '${it.name} (${loc.name})',
                unitPrice: it.price > 0 ? it.price : 0,
                qty: it.qty > 0 ? it.qty : 1,
                notes: it.notes ?? '',
              ),
            ))
        .toList();
    try {
      final extraStops = _locations.length > 1 ? _locations.length - 1 : 0;
      final pickupLat = _locations.isNotEmpty ? (_locations.first.lat ?? 0) : 0.0;
      final pickupLng = _locations.isNotEmpty ? (_locations.first.lng ?? 0) : 0.0;
      final resolvedDropoffAddress = !_isDropoffAddressUnset
          ? _dropoffAddress.trim()
          : 'Lokasi Saat Ini (${_dropoffLat.toStringAsFixed(4)}, ${_dropoffLng.toStringAsFixed(4)})';
      final order = await api.createOrder(
        serviceType: 'FLEX_SEND',
        vehicleType: 'MOTOR',
        paymentMethod: 'CASH',
        pickupAddress: pickupText,
        dropoffAddress: resolvedDropoffAddress,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropoffLat: _dropoffLat,
        dropoffLng: _dropoffLng,
        talanganEstAmount: _totalTalangan,
        extraStops: extraStops,
        promoCode: _appliedPromoCode.trim().isNotEmpty
            ? _appliedPromoCode.trim().toUpperCase()
            : null,
        items: items,
      );
      _activeOrderId = order.id;
      _orderCode = order.orderCode.isNotEmpty ? order.orderCode : order.id;
      _orderStatus = order.status;
      _subscribeFlexSendOrder(order.id);
    } catch (e) {
      if (mounted) {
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
    _rtdbCallSub?.cancel();
    _rtdbCallSub = WebRtcCallService.listenIncomingCalls(
      orderId: orderId,
      localRole: 'CUSTOMER',
      onIncomingCall: (_) async {
        if (!mounted || _showingIncomingCall) return;
        _showingIncomingCall = true;
        try {
          await VoiceCallOverlay.showIncomingCallDialog(
            context,
            orderId: orderId,
            callerLabel: _driverName.isNotEmpty ? _driverName : 'Mitra Driver',
          );
        } finally {
          _showingIncomingCall = false;
        }
      },
    );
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
        if (dId.isNotEmpty) {
          _subscribeDriverLocation(dId);
        }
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
        if (order.pickupLat != 0 || order.pickupLng != 0) {
          _pickupLat = order.pickupLat;
          _pickupLng = order.pickupLng;
        }
        if (order.dropoffLat != 0 || order.dropoffLng != 0) {
          _dropoffLat = order.dropoffLat;
          _dropoffLng = order.dropoffLng;
        }
        _applyFlexSendStatus(order.status);
      });
      if (order.driverId.isNotEmpty) {
        _subscribeDriverLocation(order.driverId);
      }
    } catch (_) {}
  }

  void _subscribeDriverLocation(String driverId) {
    if (Firebase.apps.isEmpty ||
        driverId.isEmpty ||
        _trackedDriverId == driverId) {
      return;
    }
    _trackedDriverId = driverId;
    _rtdbDriverSub?.cancel();
    _rtdbDriverSub = FirebaseDatabase.instance
        .ref('driver_locations/$driverId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        final heading = (raw['heading'] as num?)?.toDouble();
        if (lat != null && lng != null) {
          setState(() {
            _driverLat = lat;
            _driverLng = lng;
            if (heading != null && heading.isFinite) {
              _driverHeading = heading;
            }
          });
        }
      }
    }, onError: (_) {});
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
    _rtdbDriverSub?.cancel();
    _rtdbCallSub?.cancel();
  }

  @override
  bool get isSearching => _currentState == FlexSendState.searching;

  @override
  String? get searchOrderId => _activeOrderId;

  @override
  void onSearchCancelled() {
    _stopLiveSubscriptions();
    _radarController.stop();
    _activeOrderId = null;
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
    return guardBack(FlexSendStateViewBuilder(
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
      activeOrderId: _activeOrderId,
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
      pickupLat: _pickupLat ??
          (_locations.isNotEmpty ? _locations.first.lat : null),
      pickupLng: _pickupLng ??
          (_locations.isNotEmpty ? _locations.first.lng : null),
      dropoffLat: _dropoffLat != 0 ? _dropoffLat : null,
      dropoffLng: _dropoffLng != 0 ? _dropoffLng : null,
      driverLat: _driverLat,
      driverLng: _driverLng,
      driverHeading: _driverHeading,
      onAddLocation: _openPlacePicker,
      onDeleteLocation: (index) {
        setState(() => _locations.removeAt(index));
        _refreshLiveEstimate();
      },
      onAddItem: _openAddItemSheet,
      onStartSearching: _startSearching,
      onApplyPromo: (code) => _refreshLiveEstimate(overridePromoCode: code),
      onRemovePromo: () => _refreshLiveEstimate(overridePromoCode: ''),
      onEditDropoffAddress: _openDropoffPicker,
      onCancelSearching: confirmCancellation,
      onStopAndBackToForm: () {
        _stopLiveSubscriptions();
        _radarController.stop();
        if (widget.initialActiveOrder != null ||
            (!CustomerApiService.enableLocalFallback &&
                _activeOrderId != null)) {
          Navigator.of(context).maybePop();
        } else {
          setState(() => _currentState = FlexSendState.form);
        }
      },
      onTransitionState: (next) {
        _searchTimer?.cancel();
        _radarController.stop();
        setState(() => _currentState = next);
      },
    ));
  }
}
