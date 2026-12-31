import 'package:rideon/core/widgets/driver_search_guard.dart';
import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/services/webrtc_call_service.dart';
import 'package:rideon/core/widgets/order_account_guard.dart';
import '../../../chat/presentation/pages/chat_screen.dart';
import '../../../chat/presentation/modules/call/voice_call_overlay.dart';
import '../modules/dialogs/flexride_completion_dialog.dart';
import '../modules/dialogs/flexride_qris_dialog.dart';
import '../modules/header/flexride_header.dart';
import '../modules/location_picker/location_picker_module.dart';
import '../modules/location_picker/map_destination_picker_view.dart';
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
  final double? initialDropoffLat;
  final double? initialDropoffLng;
  final String? initialPromoCode;
  final CustomerOrder? initialActiveOrder;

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
    this.initialDropoffLat,
    this.initialDropoffLng,
    this.initialPromoCode,
    this.initialActiveOrder,
  });

  @override
  State<FlexRideScreen> createState() => _FlexRideScreenState();
}

enum FlexRideState {
  inputLocation,
  pickOnMap,
  vehicleSelect,
  searchingDriver,
  driverFound,
  driverArrived,
  tripStarted,
}

class _FlexRideScreenState extends State<FlexRideScreen> with DriverSearchGuard<FlexRideScreen> {
  late FlexRideState _currentState;
  late String _selectedVehicle;
  late int _selectedVehiclePrice;

  final TextEditingController _pickupController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();
  final TextEditingController _pickupNoteController = TextEditingController();

  String? _activeOrderId;
  String _orderCode = '';
  String _orderStatus = 'CREATED';
  String _driverId = '';
  String _driverName = '';
  String _driverPlate = '';
  String _driverVehicleBrand = '';
  String _driverAvatarUrl = '';
  String _driverRating = '4.9';
  bool _isDestinationArrivedFromServer = false;
  bool _completionDialogShown = false;

  String _paymentMethod = 'tunai';
  String? _selectedBankCode;
  int? _motorEstimate;
  int? _carEstimate;
  double? _estimatedDistanceKm;
  int _motorDiscount = 0;
  int _carDiscount = 0;
  String? _motorPromoMessage;
  String? _carPromoMessage;
  String _appliedPromoCode = '';
  String? _promoFeedbackMessage;
  bool _isEstimatingPromo = false;

  double? _pickupLat;
  double? _pickupLng;
  double? _dropoffLat;
  double? _dropoffLng;
  double? _driverLat;
  double? _driverLng;
  double? _driverHeading;
  String? _trackedDriverId;
  List<LatLng>? _routePoints;
  Timer? _pollTimer;
  StreamSubscription<DatabaseEvent>? _rtdbOrderSub;
  StreamSubscription<DatabaseEvent>? _rtdbDriverSub;
  StreamSubscription<DatabaseEvent>? _rtdbCallSub;

  bool get _isLiveMode =>
      CustomerApiService().hasSession && !CustomerApiService.enableLocalFallback;

  int get _activeDiscountAmount =>
      _selectedVehicle.toLowerCase().contains('mobil')
          ? _carDiscount
          : _motorDiscount;

  String? get _activePromoFeedbackMessage {
    if (_promoFeedbackMessage != null && _promoFeedbackMessage!.isNotEmpty) {
      return _promoFeedbackMessage;
    }
    if (_appliedPromoCode.trim().isEmpty || _activeDiscountAmount > 0) {
      return null;
    }
    return _selectedVehicle.toLowerCase().contains('mobil')
        ? _carPromoMessage
        : _motorPromoMessage;
  }

  @override
  void initState() {
    super.initState();
    _currentState = widget.initialState;
    _selectedVehicle = widget.initialVehicle ?? 'Flex Motor';
    _selectedVehiclePrice = widget.initialVehiclePrice ?? 14000;
    _pickupLat = widget.initialPickupLat;
    _pickupLng = widget.initialPickupLng;
    _dropoffLat = widget.initialDropoffLat;
    _dropoffLng = widget.initialDropoffLng;
    if (widget.initialPromoCode != null &&
        widget.initialPromoCode!.trim().isNotEmpty) {
      _appliedPromoCode = widget.initialPromoCode!.trim().toUpperCase();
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
    if (widget.initialActiveOrder != null) {
      final ord = widget.initialActiveOrder!;
      _activeOrderId = ord.id;
      _orderCode = ord.orderCode.isNotEmpty ? ord.orderCode : ord.id;
      _orderStatus = ord.status;
      if (ord.pickupAddress.isNotEmpty) {
        _pickupController.text = ord.pickupAddress;
      }
      if (ord.dropoffAddress.isNotEmpty) {
        _destinationController.text = ord.dropoffAddress;
      }
      if (ord.notes.isNotEmpty) {
        _pickupNoteController.text = ord.notes;
      }
      if (ord.pickupLat != 0 || ord.pickupLng != 0) {
        _pickupLat = ord.pickupLat;
        _pickupLng = ord.pickupLng;
      }
      if (ord.dropoffLat != 0 || ord.dropoffLng != 0) {
        _dropoffLat = ord.dropoffLat;
        _dropoffLng = ord.dropoffLng;
      }
      _selectedVehicle = ord.vehicleType.toUpperCase().contains('MOBIL') ||
              ord.serviceType.toUpperCase().contains('MOBIL')
          ? 'Flex Mobil'
          : 'Flex Motor';
      if (ord.totalCustomerPay > 0) {
        _selectedVehiclePrice = ord.totalCustomerPay;
      }
      _driverId = ord.driverId;
      _driverName = ord.driverName;
      _driverPlate = ord.driverPlate;
      _driverVehicleBrand = ord.driverVehicleBrand;
      _driverAvatarUrl = ord.driverAvatarUrl;
      if (ord.driverRating > 0) {
        _driverRating = ord.driverRating.toStringAsFixed(1);
      }
      final up = ord.status.toUpperCase();
      if (up == 'DRIVER_ASSIGNED') {
        _currentState = FlexRideState.driverFound;
      } else if (up == 'DRIVER_AT_PICKUP' || up == 'ARRIVED_AT_PICKUP') {
        _currentState = FlexRideState.driverArrived;
      } else if (up == 'IN_TRANSIT' || up == 'ON_THE_WAY' || up == 'PICKED_UP') {
        _currentState = FlexRideState.tripStarted;
      } else {
        _currentState = FlexRideState.searchingDriver;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _subscribeOrderUpdates(ord.id);
        if (ord.driverId.isNotEmpty) {
          _subscribeDriverLocation(ord.driverId);
        }
      });
      return;
    }
    if (_currentState == FlexRideState.vehicleSelect &&
        !CustomerApiService.enableLocalFallback) {
      _prepareVehicleEstimatesAndRoute();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _rtdbOrderSub?.cancel();
    _rtdbDriverSub?.cancel();
    _rtdbCallSub?.cancel();
    _pickupController.dispose();
    _destinationController.dispose();
    _pickupNoteController.dispose();
    super.dispose();
  }

  Future<(double, double)> _resolvePickupLatLng() async {
    if (_pickupLat != null &&
        _pickupLng != null &&
        (_pickupLat != 0 || _pickupLng != 0)) {
      return (_pickupLat!, _pickupLng!);
    }
    final pos = await OsmNominatimService.requestAndGetUserPosition();
    if (pos != null) {
      _pickupLat = pos.latitude;
      _pickupLng = pos.longitude;
      return (pos.latitude, pos.longitude);
    }
    return (_pickupLat ?? 0.0, _pickupLng ?? 0.0);
  }

  Future<void> _prepareVehicleEstimatesAndRoute({
    String? overridePromoCode,
  }) async {
    if (CustomerApiService.enableLocalFallback) return;
    final api = CustomerApiService();
    final promoToUse = overridePromoCode ?? _appliedPromoCode;
    if (mounted) {
      setState(() {
        _isEstimatingPromo = true;
        _promoFeedbackMessage = null;
      });
    }
    final (pLat, pLng) = await _resolvePickupLatLng();
    final dLat = _dropoffLat ?? pLat;
    final dLng = _dropoffLng ?? pLng;

    try {
      final results = await Future.wait([
        api.estimateOrder(
          serviceType: 'RIDE_MOTOR',
          vehicleType: 'MOTOR',
          pickupLat: pLat,
          pickupLng: pLng,
          dropoffLat: dLat,
          dropoffLng: dLng,
          promoCode: promoToUse.trim().isNotEmpty ? promoToUse.trim() : null,
        ),
        api.estimateOrder(
          serviceType: 'RIDE_MOBIL',
          vehicleType: 'MOBIL',
          pickupLat: pLat,
          pickupLng: pLng,
          dropoffLat: dLat,
          dropoffLng: dLng,
          promoCode: promoToUse.trim().isNotEmpty ? promoToUse.trim() : null,
        ),
      ]);
      if (mounted) {
        final motorRes = results[0];
        final carRes = results[1];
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
      final apiPayMethod = switch (_paymentMethod) {
        'qris' => 'QRIS',
        'bank_transfer' => 'BANK_TRANSFER',
        'dompet' => 'WALLET',
        _ => 'CASH',
      };
      final order = await api.createOrder(
        serviceType: isCar ? 'RIDE_MOBIL' : 'RIDE_MOTOR',
        vehicleType: isCar ? 'MOBIL' : 'MOTOR',
        paymentMethod: apiPayMethod,
        bankCode: apiPayMethod == 'BANK_TRANSFER' ? _selectedBankCode : null,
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

      if ((_paymentMethod == 'qris' || _paymentMethod == 'bank_transfer') &&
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

  @override
  bool get isSearching => _currentState == FlexRideState.searchingDriver;

  @override
  String? get searchOrderId => _activeOrderId;

  @override
  void onSearchCancelled() {
    _pollTimer?.cancel();
    _rtdbOrderSub?.cancel();
    _rtdbDriverSub?.cancel();
    _rtdbCallSub?.cancel();
    _activeOrderId = null;
    _trackedDriverId = null;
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

  void _openChatWithDriver() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ChatScreen(
          showBackButton: true,
          initialShowDetail: true,
          orderId: _activeOrderId,
          driverId: _driverId.isNotEmpty ? _driverId : null,
          driverName: _driverName.isNotEmpty ? _driverName : null,
          driverAvatarUrl:
              _driverAvatarUrl.isNotEmpty ? _driverAvatarUrl : null,
          driverVehicleInfo: _driverPlate.isNotEmpty
              ? '$_driverVehicleBrand • $_driverPlate'
              : _driverVehicleBrand,
          orderStatus: _orderStatus,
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
        return VoiceCallOverlay(
          orderId: _activeOrderId,
          peerName: _driverName.isNotEmpty ? '$_driverName (Driver)' : null,
          peerAvatarUrl:
              _driverAvatarUrl.isNotEmpty ? _driverAvatarUrl : null,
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
    if (isSearching) {
      confirmCancellation();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.initialActiveOrder != null ||
        (_isLiveMode &&
            _activeOrderId != null &&
            const {
              FlexRideState.driverFound,
              FlexRideState.driverArrived,
              FlexRideState.tripStarted,
            }.contains(_currentState))) {
      Navigator.of(context).maybePop();
      return;
    }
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
    return PopScope(
      canPop: _currentState == FlexRideState.inputLocation && !isSearching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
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
    ));
  }

  Widget _buildCurrentView() {
    switch (_currentState) {
      case FlexRideState.inputLocation:
        return LocationPickerModule(
          pickupController: _pickupController,
          destinationController: _destinationController,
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
            FocusManager.instance.primaryFocus?.unfocus();
            setState(() => _currentState = FlexRideState.pickOnMap);
          },
          onProceedToVehicles: () {
            setState(() => _currentState = FlexRideState.vehicleSelect);
            _prepareVehicleEstimatesAndRoute();
          },
        );

      case FlexRideState.pickOnMap:
        final initLat = (_dropoffLat != null && _dropoffLat != 0)
            ? _dropoffLat!
            : ((_pickupLat != null && _pickupLat != 0) ? _pickupLat! : 5.1801);
        final initLng = (_dropoffLng != null && _dropoffLng != 0)
            ? _dropoffLng!
            : ((_pickupLng != null && _pickupLng != 0) ? _pickupLng! : 97.1507);
        return MapDestinationPickerView(
          initialLat: initLat,
          initialLng: initLng,
          initialAddress: _destinationController.text.trim(),
          onCancel: () {
            setState(() => _currentState = FlexRideState.inputLocation);
          },
          onConfirmDestination: (lat, lng, address) {
            setState(() {
              _dropoffLat = lat;
              _dropoffLng = lng;
              _destinationController.text = address;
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
              pickupLat: _pickupLat,
              pickupLng: _pickupLng,
              dropoffLat: _dropoffLat,
              dropoffLng: _dropoffLng,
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
              promoCode: _appliedPromoCode,
              discountAmount: _activeDiscountAmount,
              promoFeedbackMessage: _activePromoFeedbackMessage,
              isEstimatingPromo: _isEstimatingPromo,
              onApplyPromo: (code) =>
                  _prepareVehicleEstimatesAndRoute(overridePromoCode: code),
              onRemovePromo: () =>
                  _prepareVehicleEstimatesAndRoute(overridePromoCode: ''),
              onSelectPaymentMethod: (m) => _paymentMethod = m,
              onSelectBankCode: (b) => _selectedBankCode = b,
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
              pickupLat: _pickupLat,
              pickupLng: _pickupLng,
              dropoffLat: _dropoffLat,
              dropoffLng: _dropoffLng,
              routePoints: _routePoints,
            ),
            DriverSearchingView(
              vehicleName: _selectedVehicle,
              vehiclePrice: _selectedVehiclePrice,
              pickupAddress: searchPickup,
              destination: searchDest,
              distanceKm: _resolvedDistanceKm,
              onCancel: confirmCancellation,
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
              pickupLat: _pickupLat,
              pickupLng: _pickupLng,
              dropoffLat: _dropoffLat,
              dropoffLng: _dropoffLng,
              routePoints: _routePoints,
              driverLat: _driverLat,
              driverLng: _driverLng,
              driverHeading: _driverHeading,
              driverLabel: _driverName.isNotEmpty ? _driverName : null,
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
