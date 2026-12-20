import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import '../../../chat/presentation/pages/chat_screen.dart';
import '../../../chat/presentation/modules/call/voice_call_overlay.dart';
import '../modules/dialogs/flexride_completion_dialog.dart';
import '../modules/dialogs/flexride_qris_dialog.dart';
import '../modules/header/flexride_header.dart';
import '../modules/location_picker/location_picker_module.dart';
import '../modules/vehicle_selection/vehicle_selection_sheet.dart';
import '../modules/driver_searching/driver_searching_view.dart';
import '../modules/driver_tracking/driver_tracking_sheet.dart';
import '../modules/map/simulated_map_view.dart';
import '../modules/shared/flexride_route_card.dart';

class FlexRideScreen extends StatefulWidget {
  final FlexRideState initialState;
  final String? initialPickup;
  final String? initialDestination;
  final String? initialNote;
  final String? initialVehicle;
  final int? initialVehiclePrice;
  final double? initialPickupLat;
  final double? initialPickupLng;
  final double? initialDestinationLat;
  final double? initialDestinationLng;

  const FlexRideScreen({
    super.key,
    this.initialState = FlexRideState.inputLocation,
    this.initialPickup,
    this.initialDestination,
    this.initialNote,
    this.initialVehicle,
    this.initialVehiclePrice,
    this.initialPickupLat,
    this.initialPickupLng,
    this.initialDestinationLat,
    this.initialDestinationLng,
  });

  @override
  State<FlexRideScreen> createState() => _FlexRideScreenState();
}

enum FlexRideState {
  inputLocation,
  vehicleSelect,
  searchingDriver,
  driverFound,
  driverArrived,
  tripStarted,
}

class _FlexRideScreenState extends State<FlexRideScreen> {
  late FlexRideState _currentState;
  late String _selectedVehicle;
  late int _selectedVehiclePrice;

  final TextEditingController _pickupController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();
  final TextEditingController _pickupNoteController = TextEditingController();

  String? _activeOrderId;
  String _paymentMethod = 'tunai';
  int? _motorEstimate;
  int? _carEstimate;
  double _pickupLat = 5.2041;
  double _pickupLng = 97.0638;
  double _dropoffLat = 5.2015;
  double _dropoffLng = 97.0619;
  double? _driverLat;
  double? _driverLng;
  String? _trackedDriverId;
  List<LatLng>? _routePoints;
  Timer? _pollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbOrderSub;
  StreamSubscription<DatabaseEvent>? _rtdbDriverSub;

  bool get _isLiveMode =>
      CustomerApiService().hasSession && !CustomerApiService.enableLocalFallback;

  @override
  void initState() {
    super.initState();
    _currentState = widget.initialState;
    _selectedVehicle = widget.initialVehicle ?? 'Flex Motor';
    _selectedVehiclePrice = widget.initialVehiclePrice ?? 14000;
    if (widget.initialPickupLat != null && widget.initialPickupLng != null) {
      _pickupLat = widget.initialPickupLat!;
      _pickupLng = widget.initialPickupLng!;
    }
    if (widget.initialDestinationLat != null &&
        widget.initialDestinationLng != null) {
      _dropoffLat = widget.initialDestinationLat!;
      _dropoffLng = widget.initialDestinationLng!;
    }

    if (widget.initialPickup != null) {
      _pickupController.text = widget.initialPickup!;
    }
    if (widget.initialDestination != null) {
      _destinationController.text = widget.initialDestination!;
    }
    if (widget.initialNote != null) {
      _pickupNoteController.text = widget.initialNote!;
    }
    if (_currentState == FlexRideState.vehicleSelect && _isLiveMode) {
      _prepareVehicleEstimatesAndRoute();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _rtdbOrderSub?.cancel();
    _rtdbDriverSub?.cancel();
    _pickupController.dispose();
    _destinationController.dispose();
    _pickupNoteController.dispose();
    super.dispose();
  }

  Future<void> _resolveCoordinatesIfNeeded() async {
    if (widget.initialPickupLat == null &&
        _pickupController.text.trim().isNotEmpty &&
        _pickupLat == 5.2041 &&
        _pickupLng == 97.0638) {
      try {
        final gps = await OsmNominatimService.tryGetKnownUserPosition();
        if (gps != null) {
          _pickupLat = gps.latitude;
          _pickupLng = gps.longitude;
        }
      } catch (_) {}
    }
    if (widget.initialDestinationLat == null &&
        _destinationController.text.trim().isNotEmpty &&
        _dropoffLat == 5.2015 &&
        _dropoffLng == 97.0619) {
      try {
        final places = await OsmNominatimService.instance.searchPlaces(
          _destinationController.text.trim(),
          nearLat: _pickupLat,
          nearLng: _pickupLng,
          limit: 1,
        );
        if (places.isNotEmpty) {
          _dropoffLat = places.first.lat;
          _dropoffLng = places.first.lng;
        }
      } catch (_) {}
    }
  }

  Future<void> _prepareVehicleEstimatesAndRoute() async {
    if (!_isLiveMode) return;
    await _resolveCoordinatesIfNeeded();
    final api = CustomerApiService();
    try {
      final results = await Future.wait([
        api.estimateOrder(
          serviceType: 'RIDE_MOTOR',
          vehicleType: 'MOTOR',
          pickupLat: _pickupLat,
          pickupLng: _pickupLng,
          dropoffLat: _dropoffLat,
          dropoffLng: _dropoffLng,
        ),
        api.estimateOrder(
          serviceType: 'RIDE_MOBIL',
          vehicleType: 'MOBIL',
          pickupLat: _pickupLat,
          pickupLng: _pickupLng,
          dropoffLat: _dropoffLat,
          dropoffLng: _dropoffLng,
        ),
      ]);
      if (mounted) {
        setState(() {
          _motorEstimate = results[0].totalCustomerPay > 0
              ? results[0].totalCustomerPay
              : 14000;
          _carEstimate = results[1].totalCustomerPay > 0
              ? results[1].totalCustomerPay
              : 30000;
          if (_selectedVehicle == 'Flex Motor') {
            _selectedVehiclePrice = _motorEstimate!;
          } else {
            _selectedVehiclePrice = _carEstimate!;
          }
        });
      }
    } catch (_) {}

    try {
      final res = await http
          .get(
            Uri.parse(
              'https://router.project-osrm.org/route/v1/driving/$_pickupLng,$_pickupLat;$_dropoffLng,$_dropoffLat?overview=full&geometries=geojson',
            ),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = decoded['routes'] as List? ?? [];
        if (routes.isNotEmpty) {
          final coords =
              ((routes.first as Map)['geometry'] as Map)['coordinates']
                  as List? ??
                  [];
          final pts = coords
              .whereType<List>()
              .where((c) => c.length >= 2)
              .map(
                (c) => LatLng(
                  (c[1] as num).toDouble(),
                  (c[0] as num).toDouble(),
                ),
              )
              .toList();
          if (pts.isNotEmpty && mounted) {
            setState(() => _routePoints = pts);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _startSearch() async {
    setState(() {
      _currentState = FlexRideState.searchingDriver;
    });

    if (_isLiveMode) {
      await _resolveCoordinatesIfNeeded();
      final api = CustomerApiService();
      final isCar = _selectedVehicle.toLowerCase().contains('mobil');
      final pickupText = _pickupController.text.trim().isNotEmpty
          ? _pickupController.text.trim()
          : 'Titik Jemput Kamu (Lhokseumawe)';
      final destText = _destinationController.text.trim().isNotEmpty
          ? _destinationController.text.trim()
          : 'Kota Krukuh';
      try {
        final order = await api.createOrder(
          serviceType: isCar ? 'RIDE_MOBIL' : 'RIDE_MOTOR',
          vehicleType: isCar ? 'MOBIL' : 'MOTOR',
          paymentMethod: _paymentMethod == 'qris' ? 'QRIS' : 'CASH',
          pickupAddress: pickupText,
          dropoffAddress: destText,
          pickupLat: _pickupLat,
          pickupLng: _pickupLng,
          dropoffLat: _dropoffLat,
          dropoffLng: _dropoffLng,
          notes: _pickupNoteController.text.trim(),
        );
        _activeOrderId = order.id;
        if (_paymentMethod == 'qris') {
          final qris = order.qris ??
              await api.generateOrderQris(
                orderId: order.id,
                baseAmount: order.totalCustomerPay > 0
                    ? order.totalCustomerPay
                    : _selectedVehiclePrice,
              );
          if (!qris.isPaid && mounted) {
            final paid = await _showRideQrisPaymentDialog(order.id, qris);
            if (paid != true) {
              if (mounted) {
                setState(() => _currentState = FlexRideState.vehicleSelect);
              }
              return;
            }
          }
        }
        _subscribeOrderUpdates(order.id);
        return;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Gagal membuat order FlexRide: $e')),
          );
          setState(() => _currentState = FlexRideState.vehicleSelect);
        }
        return;
      }
    }

    // Auto-advance matching Figma prototype
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && _currentState == FlexRideState.searchingDriver) {
        setState(() {
          _motorEstimate =
              (motorRes.totalCustomerPay > 0 || motorRes.discountAmount > 0)
                  ? motorRes.totalCustomerPay
                  : 14000;
          _carEstimate =
              (carRes.totalCustomerPay > 0 || carRes.discountAmount > 0)
                  ? carRes.totalCustomerPay
                  : 30000;
          if (motorRes.distanceKm > 0) {
            _estimatedDistanceKm = motorRes.distanceKm;
          } else if (carRes.distanceKm > 0) {
            _estimatedDistanceKm = carRes.distanceKm;
          }
          if (promoToUse.trim().isNotEmpty) {
            _appliedPromoCode = motorRes.promoCode.isNotEmpty
                ? motorRes.promoCode
                : (carRes.promoCode.isNotEmpty
                    ? carRes.promoCode
                    : promoToUse.trim().toUpperCase());
            _motorDiscount = motorRes.discountAmount;
            _carDiscount = carRes.discountAmount;
            _motorPromoMessage = motorRes.discountAmount > 0
                ? null
                : (motorRes.promoMessage.isNotEmpty
                    ? motorRes.promoMessage
                    : 'Kode promo tidak berlaku untuk layanan FlexRide.');
            _carPromoMessage = carRes.discountAmount > 0
                ? null
                : (carRes.promoMessage.isNotEmpty
                    ? carRes.promoMessage
                    : 'Kode promo tidak berlaku untuk layanan FlexRide.');
            _promoFeedbackMessage = null;
          } else {
            _appliedPromoCode = '';
            _motorDiscount = 0;
            _carDiscount = 0;
            _motorPromoMessage = null;
            _carPromoMessage = null;
            _promoFeedbackMessage = null;
          }
          _selectedVehiclePrice = _selectedVehicle == 'Flex Motor'
              ? _motorEstimate!
              : _carEstimate!;
          _isEstimatingPromo = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isEstimatingPromo = false;
          if (promoToUse.trim().isNotEmpty) {
            _motorDiscount = 0;
            _carDiscount = 0;
            _promoFeedbackMessage = 'Gagal memvalidasi kode promo.';
          }
        });
      }
    }

    if ((pLat == 0 && pLng == 0) || (dLat == 0 && dLng == 0)) return;
    try {
      final res = await http
          .get(
            Uri.parse(
              'https://router.project-osrm.org/route/v1/driving/$pLng,$pLat;$dLng,$dLat?overview=full&geometries=geojson',
            ),
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = decoded['routes'] as List? ?? [];
        if (routes.isNotEmpty) {
          final coords =
              ((routes.first as Map)['geometry'] as Map)['coordinates']
                      as List? ??
                  [];
          final pts = coords
              .whereType<List>()
              .where((c) => c.length >= 2)
              .map(
                (c) => LatLng(
                  (c[1] as num).toDouble(),
                  (c[0] as num).toDouble(),
                ),
              )
              .toList();
          if (pts.isNotEmpty && mounted) {
            setState(() => _routePoints = pts);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _startSearch() async {
    if (CustomerApiService.enableLocalFallback) {
      setState(() => _currentState = FlexRideState.searchingDriver);
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted && _currentState == FlexRideState.searchingDriver) {
          setState(() => _currentState = FlexRideState.driverFound);
          Future.delayed(const Duration(seconds: 3), () {
            if (mounted && _currentState == FlexRideState.driverFound) {
              setState(() => _currentState = FlexRideState.driverArrived);
            }
          });
        }
      });
      return;
    }

    final api = CustomerApiService();
    if (!api.hasSession) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Silakan masuk ke akun terlebih dahulu untuk memesan FlexRide.'),
        ),
      );
      return;
    }
    final ready = await ensureAccountReadyForOrder(context);
    if (!ready || !mounted) return;

    final isCar = _selectedVehicle.toLowerCase().contains('mobil');
    final pickupText = _pickupController.text.trim().isNotEmpty
        ? _pickupController.text.trim()
        : 'Titik Jemput Kamu';
    final destText = _destinationController.text.trim().isNotEmpty
        ? _destinationController.text.trim()
        : 'Tujuan Pengantaran';
    final (pLat, pLng) = await _resolvePickupLatLng();
    final dLat = _dropoffLat ?? pLat;
    final dLng = _dropoffLng ?? pLng;

    try {
      final order = await api.createOrder(
        serviceType: isCar ? 'RIDE_MOBIL' : 'RIDE_MOTOR',
        vehicleType: isCar ? 'MOBIL' : 'MOTOR',
        paymentMethod: _paymentMethod == 'qris' ? 'QRIS' : 'CASH',
        pickupAddress: pickupText,
        dropoffAddress: destText,
        pickupLat: pLat,
        pickupLng: pLng,
        dropoffLat: dLat,
        dropoffLng: dLng,
        promoCode: _appliedPromoCode.trim().isNotEmpty
            ? _appliedPromoCode.trim().toUpperCase()
            : null,
        notes: _pickupNoteController.text.trim(),
      );
      _activeOrderId = order.id;
      _orderCode = order.orderCode.isNotEmpty ? order.orderCode : order.id;
      _orderStatus = order.status;
      if (order.totalCustomerPay > 0) {
        _selectedVehiclePrice = order.totalCustomerPay;
      }

      if (_paymentMethod == 'qris' &&
          order.paymentStatus.toUpperCase() != 'PAID') {
        final qris = order.qris;
        if (qris == null) {
          throw CustomerApiException('Payload QRIS tidak tersedia dari server.');
        }
        if (!mounted) return;
        final paid = await showFlexRideQrisPaymentDialog(
          context,
          orderId: order.id,
          initialQris: qris,
        );
        if (!mounted || !paid) return;
      }

      if (!mounted) return;
      setState(() => _currentState = FlexRideState.searchingDriver);
      _subscribeOrderUpdates(order.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal membuat order FlexRide: $e')),
        );
        setState(() => _currentState = FlexRideState.vehicleSelect);
      }
    }
  }

  void _cancelSearchingRide() {
    _pollTimer?.cancel();
    _rtdbOrderSub?.cancel();
    _rtdbDriverSub?.cancel();
    _rtdbCallSub?.cancel();
    final orderToCancel = _activeOrderId;
    _activeOrderId = null;
    _trackedDriverId = null;
    if (_isLiveMode &&
        orderToCancel != null &&
        orderToCancel.isNotEmpty &&
        CustomerApiService().hasSession) {
      unawaited(
        CustomerApiService()
            .cancelOrder(
              orderToCancel,
              reason: 'Pelanggan membatalkan pencarian driver FlexRide',
            )
            .catchError((_) {}),
      );
    }
    setState(() => _currentState = FlexRideState.vehicleSelect);
  }

  void _subscribeOrderUpdates(String orderId) {
    _completionDialogShown = false;
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _pollRideOrder(orderId),
    );
    _pollRideOrder(orderId);
    _rtdbCallSub?.cancel();
    _rtdbCallSub = WebRtcCallService.listenIncomingCalls(
      orderId: orderId,
      localRole: 'CUSTOMER',
      onIncomingCall: (_) {
        if (!mounted) return;
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogCtx) => AlertDialog(
            title: const Text('Panggilan Suara Masuk'),
            content: const Text('Driver Anda memanggil melalui aplikasi.'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(dialogCtx).pop();
                  WebRtcCallService.rejectCall(orderId);
                },
                child: const Text('Tolak'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.of(dialogCtx).pop();
                  showGeneralDialog(
                    context: context,
                    barrierDismissible: true,
                    barrierLabel: 'VoiceCall',
                    barrierColor: Colors.black.withValues(alpha: 0.35),
                    pageBuilder: (_, _, _) => VoiceCallOverlay(
                      orderId: orderId,
                      isIncoming: true,
                      peerName: _driverName.isNotEmpty
                          ? '$_driverName (Driver)'
                          : 'Mitra Driver RideOn',
                      peerAvatarUrl:
                          _driverAvatarUrl.isNotEmpty ? _driverAvatarUrl : null,
                    ),
                  );
                },
                child: const Text('Terima'),
              ),
            ],
          ),
        );
      },
    );
    if (Firebase.apps.isEmpty) return;
    _rtdbOrderSub?.cancel();
    _rtdbOrderSub = FirebaseDatabase.instance
        .ref('live_orders/$orderId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final status = (raw['status'] ?? '').toString();
        final driverId = (raw['driver_id'] ?? '').toString();
        final dName = (raw['driver_name'] ?? '').toString();
        final dPlate = (raw['driver_plate'] ?? '').toString();
        final dVehicle = (raw['driver_vehicle_brand'] ?? '').toString();
        final dAvatar = (raw['driver_avatar_url'] ?? '').toString();
        final prevDriverId = _driverId;
        setState(() {
          if (driverId.isNotEmpty) _driverId = driverId;
          if (dName.isNotEmpty) _driverName = dName;
          if (dPlate.isNotEmpty) _driverPlate = dPlate;
          if (dVehicle.isNotEmpty) _driverVehicleBrand = dVehicle;
          if (dAvatar.isNotEmpty) _driverAvatarUrl = dAvatar;
        });
        if (driverId.isNotEmpty) {
          _subscribeDriverLocation(driverId);
          if ((driverId != prevDriverId || _driverName.isEmpty) &&
              dName.isEmpty) {
            unawaited(_pollRideOrder(orderId));
          }
        }
        if (status.isNotEmpty) _applyRideStatus(status);
      }
    }, onError: (_) {});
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
        if (lat != null && lng != null) {
          setState(() {
            _driverLat = lat;
            _driverLng = lng;
          });
        }
      }
    }, onError: (_) {});
  }

  Future<void> _pollRideOrder(String orderId) async {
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
        if (order.totalCustomerPay > 0) {
          _selectedVehiclePrice = order.totalCustomerPay;
        }
      });
      if (order.driverId.isNotEmpty) _subscribeDriverLocation(order.driverId);
      _applyRideStatus(order.status);
    } catch (_) {}
  }

  void _applyRideStatus(String status) {
    final up = status.toUpperCase();
    _orderStatus = up;
    FlexRideState next = _currentState;
    if (up == 'DRIVER_ASSIGNED') {
      next = FlexRideState.driverFound;
    } else if (up == 'DRIVER_AT_PICKUP' || up == 'ARRIVED_AT_PICKUP') {
      next = FlexRideState.driverArrived;
    } else if (up == 'IN_TRANSIT' || up == 'ON_THE_WAY' || up == 'PICKED_UP') {
      next = FlexRideState.tripStarted;
    } else if (up == 'DELIVERED' || up == 'COMPLETED') {
      _pollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      if (mounted) {
        setState(() {
          _isDestinationArrivedFromServer = true;
          _currentState = FlexRideState.tripStarted;
        });
        if (!_completionDialogShown) {
          _completionDialogShown = true;
          _showCompletionDialog();
        }
      }
      return;
    } else if (up == 'CANCELLED') {
      _pollTimer?.cancel();
      _rtdbOrderSub?.cancel();
      if (mounted) {
        setState(() => _currentState = FlexRideState.vehicleSelect);
      }
      return;
    }
    if (next != _currentState && mounted) {
      setState(() => _currentState = next);
    }
  }

  void _subscribeOrderUpdates(String orderId) {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _pollRideOrder(orderId),
    );
    _pollRideOrder(orderId);
    if (Firebase.apps.isEmpty) return;
    _rtdbOrderSub?.cancel();
    _rtdbOrderSub = FirebaseDatabase.instance
        .ref('live_orders/$orderId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final status = (raw['status'] ?? '').toString();
        final driverId = (raw['driver_id'] ?? '').toString();
        if (driverId.isNotEmpty) _subscribeDriverLocation(driverId);
        if (status.isNotEmpty) _applyRideStatus(status);
      }
    }, onError: (_) {});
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
        if (lat != null && lng != null) {
          setState(() {
            _driverLat = lat;
            _driverLng = lng;
          });
        }
      }
    }, onError: (_) {});
  }

  Future<void> _pollRideOrder(String orderId) async {
    try {
      final order = await CustomerApiService().getOrder(orderId);
      if (!mounted) return;
      if (order.driverId.isNotEmpty) _subscribeDriverLocation(order.driverId);
      _applyRideStatus(order.status);
    } catch (_) {}
  }

  Future<bool?> _showRideQrisPaymentDialog(
    String orderId,
    QrisPaymentResult initialQris,
  ) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        var qris = initialQris;
        var checking = false;
        Timer? pollTimer;
        StreamSubscription<DatabaseEvent>? rtdbSub;

        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> checkStatus() async {
              if (checking) return;
              setDialogState(() => checking = true);
              try {
                final updated =
                    await CustomerApiService().getQrisStatus(qris.referenceId);
                if (!ctx.mounted) return;
                setDialogState(() {
                  qris = updated;
                  checking = false;
                });
                if (updated.isPaid) {
                  pollTimer?.cancel();
                  await rtdbSub?.cancel();
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                }
              } catch (_) {
                if (ctx.mounted) setDialogState(() => checking = false);
              }
            }

            pollTimer ??= Timer.periodic(
              const Duration(seconds: 4),
              (_) => checkStatus(),
            );
            if (rtdbSub == null && Firebase.apps.isNotEmpty) {
              rtdbSub = FirebaseDatabase.instance
                  .ref('live_orders/$orderId')
                  .onValue
                  .listen((event) {
                final raw = event.snapshot.value;
                if (raw is Map && ctx.mounted) {
                  final ps = (raw['payment_status'] ?? '')
                      .toString()
                      .toUpperCase();
                  if (ps == 'PAID' || ps == 'SETTLEMENT') {
                    pollTimer?.cancel();
                    rtdbSub?.cancel();
                    Navigator.of(ctx).pop(true);
                  }
                }
              }, onError: (_) {});
            }

            return AlertDialog(
              title: Text(
                'Pembayaran QRIS FlexRide',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Total Bayar: Rp ${qris.payableAmount} (termasuk kode unik ${qris.uniqueCode})',
                    style: GoogleFonts.roboto(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Ref: ${qris.referenceId}',
                    style: GoogleFonts.roboto(fontSize: 12),
                  ),
                  if (qris.qrisPayload.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF6F4FF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              qris.qrisPayload,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: qris.qrisPayload),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    'Order baru akan dikirim ke driver setelah QRIS terkonfirmasi lunas.',
                    style: GoogleFonts.roboto(
                      fontSize: 11.5,
                      color: const Color(0xFF6B6680),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    pollTimer?.cancel();
                    rtdbSub?.cancel();
                    Navigator.of(ctx).pop(false);
                  },
                  child: const Text('Batal'),
                ),
                ElevatedButton(
                  onPressed: checking ? null : checkStatus,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF17152B),
                    foregroundColor: Colors.white,
                  ),
                  child: Text(checking ? 'Mengecek...' : 'Cek Status Bayar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _applyRideStatus(String status) {
    final up = status.toUpperCase();
    FlexRideState next = _currentState;
    if (up == 'DRIVER_ASSIGNED') {
      next = FlexRideState.driverFound;
    } else if (up == 'DRIVER_AT_PICKUP' || up == 'ARRIVED_AT_PICKUP') {
      next = FlexRideState.driverArrived;
    } else if (up == 'IN_TRANSIT' ||
        up == 'DELIVERED' ||
        up == 'ON_THE_WAY' ||
        up == 'PICKED_UP') {
      next = FlexRideState.tripStarted;
    } else if (up == 'COMPLETED') {
      _pollTimer?.cancel();
      if (mounted) _showCompletionDialog();
      return;
    }
    if (next != _currentState && mounted) {
      setState(() => _currentState = next);
    }
  }

  void _openChatWithDriver() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ChatScreen(
          showBackButton: true,
          initialShowDetail: true,
          orderId: _activeOrderId,
        ),
      ),
    );
  }

  void _openCallWithDriver() {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'VoiceCall',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (dialogContext, anim1, anim2) {
        return VoiceCallOverlay(orderId: _activeOrderId);
      },
    );
  }

  void _showCompletionDialog() {
    int givenRating = 0;

    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'SelesaikanOrderan',
      barrierColor: Colors.black.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (dialogContext, anim1, anim2) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final bool hasRated = givenRating > 0;

            return Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 28),
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.15),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Green check circle
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F9EE),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF6CE19B),
                            width: 2,
                          ),
                        ),
                        child: const Center(
                          child: Icon(
                            Icons.check_rounded,
                            color: Color(0xFF27AE60),
                            size: 34,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Title
                      Text(
                        'Selesaikan Orderan',
                        style: GoogleFonts.poppins(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Order Details Card
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9F8FD),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFFE8E5F5),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildDetailRow('Driver', 'Fikri Haikal'),
                            const SizedBox(height: 8),
                            _buildDetailRow('Jenis Kendaraan', _selectedVehicle),
                            const SizedBox(height: 8),
                            _buildDetailRow('Nomor Kendaraan', 'BG 4563 R'),
                            const SizedBox(height: 8),
                            _buildDetailRow('Nama Customer', 'Muhammad Taufiq'),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: Divider(
                                height: 1,
                                color: Color(0xFFECEAF5),
                              ),
                            ),
                            // Nomor Orderan (teks diperbesar & dibuat bold)
                            Center(
                              child: Column(
                                children: [
                                  Text(
                                    'Nomor Orderan',
                                    style: GoogleFonts.roboto(
                                      fontSize: 11,
                                      color: const Color(0xFF6B6680),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'ORD-982184-FLX',
                                    style: GoogleFonts.poppins(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                      color: const Color(0xFF17152B),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Biaya Orderan',
                                    style: GoogleFonts.roboto(
                                      fontSize: 11,
                                      color: const Color(0xFF6B6680),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Rp ${_selectedVehiclePrice == 14000 ? '14.000' : '30.000'}',
                                    style: GoogleFonts.poppins(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: const Color(0xFF6B48FC),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Bintang Penilaian Driver
                      Text(
                        'Beri Nilai Driver',
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(5, (index) {
                          final starIndex = index + 1;
                          final isFilled = starIndex <= givenRating;
                          return GestureDetector(
                            onTap: () {
                              setDialogState(() {
                                givenRating = starIndex;
                              });
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(
                                isFilled
                                    ? Icons.star_rounded
                                    : Icons.star_border_rounded,
                                size: 32,
                                color: isFilled
                                    ? const Color(0xFFF1C40F)
                                    : const Color(0xFFC7BCFE),
                              ),
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 18),

                      // Button Selesai (hanya aktif jika user sudah memberikan bintang)
                      GestureDetector(
                        onTap: hasRated
                            ? () async {
                                final nav = Navigator.of(context);
                                final oid = _activeOrderId ?? '';
                                if (oid.isNotEmpty && _isLiveMode) {
                                  try {
                                    await CustomerApiService().submitRating(
                                      oid,
                                      driverScore: givenRating,
                                    );
                                  } catch (_) {}
                                }
                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                }
                                if (mounted) {
                                  nav.popUntil((route) => route.isFirst);
                                }
                              }
                            : null,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          height: 46,
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: hasRated
                                ? const Color(0xFF17152B)
                                : const Color(0xFFC4C2CF),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: hasRated
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.15),
                                      blurRadius: 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Center(
                            child: Text(
                              'Selesai',
                              style: GoogleFonts.roboto(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: hasRated
                                    ? Colors.white
                                    : const Color(0xFF7E7B8E),
                              ),
                            ),
                          ),
                        ),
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

  void _showCompletionDialog() {
    showFlexRideCompletionDialog(
      context,
      activeOrderId: _activeOrderId,
      orderCode: _orderCode,
      driverName: _driverName,
      driverPlate: _driverPlate,
      selectedVehicle: _selectedVehicle,
      selectedVehiclePrice: _selectedVehiclePrice,
      isLiveMode: _isLiveMode,
      onCompleted: () {
        if (mounted) {
          Navigator.of(context).popUntil((route) => route.isFirst);
        }
      },
    );
  }

  void _handleBack() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_currentState != FlexRideState.inputLocation) {
      setState(() => _currentState = FlexRideState.inputLocation);
    } else {
      Navigator.of(context).pop();
    }
  }

  double? get _resolvedDistanceKm {
    if (_estimatedDistanceKm != null && _estimatedDistanceKm! > 0) {
      return _estimatedDistanceKm;
    }
    return FlexRideRouteCard.computeFallbackDistanceKm(
      pickupLat: _pickupLat,
      pickupLng: _pickupLng,
      dropoffLat: _dropoffLat,
      dropoffLng: _dropoffLng,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isMapState = _currentState != FlexRideState.inputLocation;
    return Scaffold(
      backgroundColor: Colors.white,
      body: isMapState
          ? Stack(
              children: [
                Positioned.fill(child: _buildCurrentView()),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: FlexRideHeader(onBack: _handleBack),
                ),
              ],
            )
          : Column(
              children: [
                FlexRideHeader(onBack: _handleBack),
                Expanded(child: _buildCurrentView()),
              ],
            ),
    );
  }

  Widget _buildCurrentView() {
    switch (_currentState) {
      case FlexRideState.inputLocation:
        return LocationPickerModule(
          pickupController: _pickupController,
          destinationController: _destinationController,
          onCoordinatesPicked: (lat, lng, isPickup) {
            if (isPickup) {
              _pickupLat = lat;
              _pickupLng = lng;
            } else {
              _dropoffLat = lat;
              _dropoffLng = lng;
            }
          },
          onSelectSavedAddress: (addr) {
            setState(() => _pickupController.text = addr);
          },
          onPlaceCoordinatesSelected: ({
            bool isPickup = true,
            required String address,
            double? lat,
            double? lng,
          }) {
            if (lat != null && lng != null) {
              if (isPickup) {
                _pickupLat = lat;
                _pickupLng = lng;
              } else {
                _dropoffLat = lat;
                _dropoffLng = lng;
              }
            }
          },
          onPickViaMap: () {
            setState(() {
              _currentState = FlexRideState.vehicleSelect;
            });
            _prepareVehicleEstimatesAndRoute();
          },
          onProceedToVehicles: () {
            setState(() {
              _currentState = FlexRideState.vehicleSelect;
            });
            _prepareVehicleEstimatesAndRoute();
          },
        );

      case FlexRideState.vehicleSelect:
        final pickupText = _pickupController.text.isNotEmpty
            ? _pickupController.text
            : 'Titik Jemput Kamu';
        final destText = _destinationController.text.isNotEmpty
            ? _destinationController.text
            : 'Tujuan Pengantaran';
        return Stack(
          children: [
            SimulatedMapView(
              showRoute: true,
              useLiveOsm: _isLiveMode,
              routePoints: _routePoints,
            ),
            VehicleSelectionSheet(
              pickupText: pickupText,
              destinationText: destText,
              distanceKm: _resolvedDistanceKm,
              selectedVehicle: _selectedVehicle,
              selectedVehiclePrice: _selectedVehiclePrice,
              pickupNoteController: _pickupNoteController,
              motorEstimate: _motorEstimate,
              carEstimate: _carEstimate,
              onSelectPaymentMethod: (m) => _paymentMethod = m,
              onSelectVehicle: (vehicle, price) {
                setState(() {
                  _selectedVehicle = vehicle;
                  _selectedVehiclePrice = price;
                });
              },
              onOrder: _startSearch,
            ),
          ],
        );

      case FlexRideState.searchingDriver:
        final searchPickup = _pickupController.text.trim().isNotEmpty
            ? _pickupController.text.trim()
            : 'lokasi penjemputanmu';
        final searchDest = _destinationController.text.trim().isNotEmpty
            ? _destinationController.text.trim()
            : 'Tujuan Anda';
        return Stack(
          children: [
            SimulatedMapView(
              showRoute: true,
              useLiveOsm: _isLiveMode,
              routePoints: _routePoints,
            ),
            DriverSearchingView(
              vehicleName: _selectedVehicle,
              vehiclePrice: _selectedVehiclePrice,
              pickupAddress: searchPickup,
              destination: searchDest,
              distanceKm: _resolvedDistanceKm,
              onCancel: _cancelSearchingRide,
            ),
          ],
        );

      case FlexRideState.driverFound:
      case FlexRideState.driverArrived:
      case FlexRideState.tripStarted:
        final bool isArrived = _currentState == FlexRideState.driverArrived;
        final bool isTripStarted = _currentState == FlexRideState.tripStarted;

        return Stack(
          children: [
            SimulatedMapView(
              showRoute: true,
              showDriver: true,
              isArrived: isArrived,
              useLiveOsm: _isLiveMode,
              routePoints: _routePoints,
              driverLat: _driverLat,
              driverLng: _driverLng,
            ),
            DriverTrackingSheet(
              isArrived: isArrived,
              isTripStarted: isTripStarted,
              isDestinationArrived: _isDestinationArrivedFromServer,
              driverName: _driverName.isNotEmpty ? _driverName : null,
              driverPlate: _driverPlate.isNotEmpty ? _driverPlate : null,
              driverVehicleBrand:
                  _driverVehicleBrand.isNotEmpty ? _driverVehicleBrand : null,
              driverRating: _driverRating,
              driverAvatarUrl:
                  _driverAvatarUrl.isNotEmpty ? _driverAvatarUrl : null,
              pickupAddress: _pickupController.text.trim().isNotEmpty
                  ? _pickupController.text.trim()
                  : null,
              destinationAddress: _destinationController.text.trim().isNotEmpty
                  ? _destinationController.text.trim()
                  : null,
              distanceKm: _resolvedDistanceKm,
              pickupNote: _pickupNoteController.text.trim(),
              onChatWithDriver: _openChatWithDriver,
              onCallWithDriver: _openCallWithDriver,
              onMetDriver: () {
                setState(() => _currentState = FlexRideState.tripStarted);
              },
              onCompleteOrder: _showCompletionDialog,
            ),
          ],
        );
    }
  }
}
