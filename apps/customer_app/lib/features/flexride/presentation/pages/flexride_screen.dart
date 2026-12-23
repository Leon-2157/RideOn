import 'dart:async';

import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/widgets/confirm_estimate.dart';
import 'package:rideon/core/widgets/driver_tracking_position.dart';

import 'package:flutter/material.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/models/customer_models.dart';

import '../modules/shared/order_flow.dart';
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
  final CustomerOrder? resumedOrder;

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
    this.resumedOrder,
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

class _FlexRideScreenState extends State<FlexRideScreen>
    with OrderFlow<FlexRideScreen> {
  late FlexRideState _currentState;
  late String _selectedVehicle;
  int _orderedFare = 0;
  double? _orderedDistance;
  CustomerOrder? _trackingOrder;

  final TextEditingController _pickupController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();
  final TextEditingController _pickupNoteController = TextEditingController();

  String _orderCode = '';
  String _orderStatus = 'CREATED';
  String _driverId = '';
  String _driverName = '';
  String _driverPlate = '';
  String _driverVehicleBrand = '';
  String _driverAvatarUrl = '';
  String _driverRating = '—';
  bool _isDestinationArrivedFromServer = false;
  bool _completionDialogShown = false;

  String _paymentMethod = 'tunai';
  OrderEstimate? _motor;
  OrderEstimate? _car;
  int _estimateGeneration = 0;
  bool _estimating = false;
  String get _paymentCode => _paymentMethod == 'qris' ? 'QRIS' : 'CASH';
  OrderLocation? _pickup;
  OrderLocation? _destination;
  Timer? _gpsExpiry;
  double? get _pickupLat => _pickup?.pin.latitude;
  double? get _pickupLng => _pickup?.pin.longitude;
  double? get _dropoffLat => _destination?.pin.latitude;
  double? get _dropoffLng => _destination?.pin.longitude;
  bool get _pinsReady =>
      _pickup?.matches(_pickupController.text) == true &&
      _destination?.matches(_destinationController.text) == true &&
      _pickup!.pin != _destination!.pin;
  bool get _isCar => _selectedVehicle == "Flex Mobil";
  OrderEstimate? get _quote => _isCar ? _car : _motor;
  int? get _selectedFare => CustomerApiService.enableLocalFallback
      ? widget.initialVehiclePrice ?? (_isCar ? 30000 : 14000)
      : _quote?.totalCustomerPay;
  double? get _resolvedDistanceKm => _orderedDistance ?? _quote?.distanceKm;

  bool get _isLiveMode =>
      CustomerApiService().hasSession &&
      !CustomerApiService.enableLocalFallback;

  @override
  void initState() {
    super.initState();
    _currentState =
        !CustomerApiService.enableLocalFallback &&
            widget.initialState != FlexRideState.vehicleSelect
        ? FlexRideState.inputLocation
        : widget.initialState;
    _selectedVehicle = widget.initialVehicle == "Flex Mobil"
        ? "Flex Mobil"
        : "Flex Motor";
    _pickup = OrderLocation.select(
      label: "Jemput",
      address: widget.initialPickup ?? "",
      lat: widget.initialPickupLat,
      lng: widget.initialPickupLng,
      source: PinSource.destination,
    );
    _destination = OrderLocation.select(
      label: "Tujuan",
      address: widget.initialDestination ?? "",
      lat: widget.initialDropoffLat,
      lng: widget.initialDropoffLng,
      source: PinSource.destination,
    );

    if (widget.initialPickup != null) {
      _pickupController.text = widget.initialPickup!;
    }
    if (widget.initialDestination != null) {
      _destinationController.text = widget.initialDestination!;
    }
    if (widget.initialNote != null) {
      _pickupNoteController.text = widget.initialNote!;
    }
    _pickupController.addListener(_invalidateEditedPins);
    _destinationController.addListener(_invalidateEditedPins);
    final resumed = widget.resumedOrder;
    if (resumed != null &&
        orderSession.accepts(resumed) &&
        resumed.isActive &&
        const {'RIDE_MOTOR', 'RIDE_MOBIL'}.contains(resumed.serviceType) &&
        resumed.status != 'CREATED') {
      activeOrderId = resumed.id;
      _currentState = FlexRideState.searchingDriver;
      _selectedVehicle = resumed.serviceType == 'RIDE_MOBIL'
          ? 'Flex Mobil'
          : 'Flex Motor';
      _pickupController.text = resumed.pickupAddress;
      _destinationController.text = resumed.dropoffAddress;
      _pickupNoteController.text = resumed.notes;
      _pickup = OrderLocation.select(
        label: 'Jemput',
        address: resumed.pickupAddress,
        lat: resumed.pickupLat,
        lng: resumed.pickupLng,
        source: PinSource.destination,
      );
      _destination = OrderLocation.select(
        label: 'Tujuan',
        address: resumed.dropoffAddress,
        lat: resumed.dropoffLat,
        lng: resumed.dropoffLng,
        source: PinSource.destination,
      );
      _paymentMethod = resumed.paymentMethod == 'QRIS' ? 'qris' : 'tunai';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (watching(resumed.id, orderGeneration)) {
          watchLiveOrder(resumed.id);
          applyOrderSnapshot(resumed);
        }
      });
      return;
    }
    if (_currentState == FlexRideState.vehicleSelect &&
        !CustomerApiService.enableLocalFallback) {
      if (_pinsReady) {
        _loadFares();
      } else {
        _currentState = FlexRideState.inputLocation;
      }
    }
  }

  @override
  void dispose() {
    _stopTracking();
    _gpsExpiry?.cancel();
    _pickupController.dispose();
    _destinationController.dispose();
    _pickupNoteController.dispose();
    super.dispose();
  }

  void _invalidateEditedPins() {
    if (activeOrderId != null) return;
    final clearPickup =
        _pickup != null && !_pickup!.matches(_pickupController.text);
    final clearDestination =
        _destination != null &&
        !_destination!.matches(_destinationController.text);
    if (!clearPickup && !clearDestination) return;
    setState(() {
      if (clearPickup) _pickup = null;
      if (clearDestination) _destination = null;
      _clearFares();
      _currentState = FlexRideState.inputLocation;
    });
  }

  void _selectPin(bool pickup, OrderLocation? selection) {
    if (!orderSession.current || _currentState != FlexRideState.inputLocation) {
      return;
    }
    setState(() {
      if (pickup) {
        _pickup = selection;
      } else {
        _destination = selection;
      }
      _clearFares();
    });
    _gpsExpiry?.cancel();
    for (final point in [_pickup, _destination]) {
      if (point?.source != PinSource.gps) continue;
      final remaining = point!.updatedAt
          .add(OrderLocation.maxGpsAge)
          .difference(DateTime.now());
      _gpsExpiry = Timer(
        remaining + const Duration(milliseconds: 1),
        _invalidateEditedPins,
      );
      break;
    }
  }

  void _clearFares() {
    _estimateGeneration++;
    _motor = _car = null;
    _estimating = false;
  }

  void _proceed() {
    if (!CustomerApiService.enableLocalFallback && !_pinsReady) {
      showOrderMessage("Konfirmasi pin jemput dan tujuan yang berbeda.");
      return;
    }
    setState(() => _currentState = FlexRideState.vehicleSelect);
    _loadFares();
  }

  Future<void> _loadFares() async {
    if (CustomerApiService.enableLocalFallback ||
        !_pinsReady ||
        orderBusy ||
        !orderSession.current ||
        activeOrderId != null ||
        _currentState != FlexRideState.vehicleSelect) {
      return;
    }
    final generation = ++_estimateGeneration;
    final method = _paymentCode;
    setState(() {
      _estimating = true;
      _motor = _car = null;
    });
    Future<OrderEstimate?> estimate(String vehicle) async {
      final service = "RIDE_$vehicle";
      try {
        final result = await CustomerApiService().estimateOrder(
          serviceType: service,
          vehicleType: vehicle,
          pickupLat: _pickupLat!,
          pickupLng: _pickupLng!,
          dropoffLat: _dropoffLat!,
          dropoffLng: _dropoffLng!,
          paymentMethod: method,
        );
        return result.matches(service, vehicle) ? result : null;
      } catch (_) {
        return null;
      }
    }

    final quotes = await Future.wait([estimate("MOTOR"), estimate("MOBIL")]);
    if (!mounted ||
        generation != _estimateGeneration ||
        !orderSession.current ||
        !_pinsReady) {
      return;
    }
    setState(() {
      _motor = quotes.first;
      _car = quotes.last;
      _estimating = false;
    });
  }

  Future<void> _startSearch() async {
    if (CustomerApiService.enableLocalFallback) {
      if (_paymentMethod == 'qris') return;
      _orderedFare = _selectedFare!;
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

    if (activeOrderId != null || _currentState != FlexRideState.vehicleSelect) {
      return;
    }
    final fare = _quote;
    if (fare == null || _estimating || !_pinsReady) return;
    await submitOrder(() => _createRide(fare));
  }

  Future<void> _createRide(OrderEstimate fare) async {
    if (!identical(fare, _quote) || !_pinsReady) return;
    if (!await confirmApproximateFare(context, fare) ||
        !orderScreenActive ||
        !orderSession.signedIn ||
        !identical(fare, _quote) ||
        !_pinsReady) {
      return;
    }
    final CustomerOrder order;
    try {
      order = await CustomerApiService().createOrder(
        serviceType: fare.serviceType,
        vehicleType: fare.vehicleType,
        paymentMethod: _paymentCode,
        pickupAddress: _pickup!.address,
        dropoffAddress: _destination!.address,
        pickupLat: _pickupLat!,
        pickupLng: _pickupLng!,
        dropoffLat: _dropoffLat!,
        dropoffLng: _dropoffLng!,
        expectedTotal: fare.totalCustomerPay,
        notes: _pickupNoteController.text.trim(),
      );
    } on CustomerApiException catch (e) {
      if (orderScreenActive && const {409, 422, 503}.contains(e.statusCode)) {
        setState(_clearFares);
        showOrderMessage(
          "Periksa Aktivitas dan muat ulang tarif sebelum memesan lagi.",
        );
        return;
      }
      rethrow;
    }
    if (!mounted || !bindOrder(order)) return;
    final generation = orderGeneration;
    _orderCode = order.orderCode.isNotEmpty ? order.orderCode : order.id;
    _orderStatus = order.status;
    _orderedFare = order.totalCustomerPay;

    if (_paymentMethod == 'qris') {
      final checked = await showFlexRideQrisPaymentDialog(
        context,
        bill: order,
        service: fare.serviceType,
        prepare: true,
      );
      if (!mounted || !watching(order.id, generation)) return;
      if (checked == null) {
        Navigator.of(context).maybePop();
      } else {
        applyOrderSnapshot(checked);
      }
      return;
    }
    _startTracking(order.id);
    applyOrderSnapshot(order);
  }

  void _startTracking(String id) {
    setState(() => _currentState = FlexRideState.searchingDriver);
    _completionDialogShown = false;
    watchLiveOrder(id);
  }

  void _stopTracking() {
    orderGeneration++;
    stopOrderTracking();
  }

  void _cancelSearchingRide() {
    if (CustomerApiService.enableLocalFallback) {
      onOrderCancelled();
      return;
    }
    cancelActiveOrder('Pelanggan membatalkan pencarian driver FlexRide');
  }

  @override
  void onOrderCancelled() {
    _stopTracking();
    clearOrder();
    setState(() {
      _driverId = _driverName = _driverPlate = _driverVehicleBrand =
          _driverAvatarUrl = '';
      _driverRating = '—';
      _trackingOrder = null;
      _currentState = FlexRideState.vehicleSelect;
    });
    showOrderMessage('Pesanan FlexRide dibatalkan.');
  }

  @override
  void applyOrderSnapshot(CustomerOrder order) {
    if (order.id != activeOrderId || !orderSession.accepts(order)) return;
    if (_currentState == FlexRideState.vehicleSelect) {
      if (order.status == 'CREATED' ||
          (_paymentMethod == 'qris' &&
              (order.customerId != CustomerApiService().cachedUserId ||
                  !PaymentCheck(order, '').forwarded))) {
        showOrderMessage('Menunggu pembayaran QRIS.');
        return;
      }
      if (order.paymentMethod == 'CASH' && _paymentMethod == 'qris') {
        _paymentMethod = 'tunai';
        _clearFares(); // A cancelled replacement must not reuse the QRIS quote.
      }
      _startTracking(order.id);
    }
    setState(() {
      _trackingOrder = order;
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
      _orderedFare = order.totalCustomerPay;
      _orderedDistance = order.distanceKm;
    });
    _applyRideStatus(order.status);
  }

  void _applyRideStatus(String status) {
    final up = status.toUpperCase();
    _orderStatus = up;
    FlexRideState next = _currentState;
    if (up == 'SEARCHING_DRIVER') {
      next = FlexRideState.searchingDriver;
    } else if (up == 'DRIVER_ASSIGNED') {
      next = FlexRideState.driverFound;
    } else if (up == 'DRIVER_AT_PICKUP' || up == 'ARRIVED_AT_PICKUP') {
      next = FlexRideState.driverArrived;
    } else if (up == 'IN_TRANSIT' || up == 'ON_THE_WAY' || up == 'PICKED_UP') {
      next = FlexRideState.tripStarted;
    } else if (up == 'DELIVERED' || up == 'COMPLETED') {
      if (up == 'COMPLETED') _stopTracking();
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
          orderId: activeOrderId,
          driverId: _driverId.isNotEmpty ? _driverId : null,
          driverName: _driverName.isNotEmpty ? _driverName : null,
          driverAvatarUrl: _driverAvatarUrl.isNotEmpty
              ? _driverAvatarUrl
              : null,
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
          orderId: activeOrderId,
          peerName: _driverName.isNotEmpty ? '$_driverName (Driver)' : null,
          peerAvatarUrl: _driverAvatarUrl.isNotEmpty ? _driverAvatarUrl : null,
        );
      },
    );
  }

  void _showCompletionDialog() {
    showFlexRideCompletionDialog(
      context,
      activeOrderId: activeOrderId,
      orderCode: _orderCode,
      driverName: _driverName,
      driverPlate: _driverPlate,
      selectedVehicle: _selectedVehicle,
      selectedVehiclePrice: _orderedFare,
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
    if (_currentState == FlexRideState.vehicleSelect &&
        activeOrderId == null &&
        !orderBusy) {
      setState(() {
        _clearFares();
        _currentState = FlexRideState.inputLocation;
      });
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!orderSession.current && activeOrderId != null) {
      return Scaffold(
        appBar: AppBar(leading: const BackButton()),
        body: const Center(child: Text('Sesi pesanan berakhir.')),
      );
    }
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
          pickup: _pickup,
          destination: _destination,
          onPinSelected: _selectPin,
          onSelectSavedAddress: (address) => _pickupController.text = address,
          onPlaceCoordinatesSelected:
              ({
                bool isPickup = true,
                required String address,
                double? lat,
                double? lng,
              }) {
                _selectPin(
                  isPickup,
                  OrderLocation.select(
                    label: isPickup ? "Jemput" : "Tujuan",
                    address: address,
                    lat: lat,
                    lng: lng,
                    source: PinSource.search,
                  ),
                );
              },
          onProceedToVehicles: _proceed,
        );

      case FlexRideState.vehicleSelect:
        final pendingId = activeOrderId;
        if (pendingId != null) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Menunggu pembayaran QRIS • $_orderCode'),
                TextButton(
                  onPressed: orderBusy ? null : () => refreshOrder(pendingId),
                  child: const Text('Cek ulang'),
                ),
                TextButton(
                  onPressed: orderBusy ? null : _cancelSearchingRide,
                  child: const Text('Batalkan pesanan'),
                ),
              ],
            ),
          );
        }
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
            ),
            VehicleSelectionSheet(
              pickupText: pickupText,
              destinationText: destText,
              distanceKm: _resolvedDistanceKm,
              selectedVehicle: _selectedVehicle,
              selectedVehiclePrice: _selectedFare,
              pickupNoteController: _pickupNoteController,
              motorEstimate: CustomerApiService.enableLocalFallback
                  ? 14000
                  : _motor?.totalCustomerPay,
              carEstimate: CustomerApiService.enableLocalFallback
                  ? 30000
                  : _car?.totalCustomerPay,
              approximate: _quote?.approximate ?? false,
              durationMin: _quote?.durationMin ?? 0,
              onRetry: _loadFares,
              isEstimatingPromo: _estimating,
              paymentMethod: _paymentMethod,
              onSelectPaymentMethod: (method) {
                if (orderBusy ||
                    method == _paymentMethod ||
                    !const {'tunai', 'qris'}.contains(method)) {
                  return;
                }
                setState(() {
                  _paymentMethod = method;
                  _clearFares();
                });
                _loadFares();
              },
              onSelectVehicle: (vehicle, _) {
                if (!orderBusy) setState(() => _selectedVehicle = vehicle);
              },
              onOrder: _startSearch,
            ),
            if (orderBusy)
              const Positioned.fill(
                child: AbsorbPointer(
                  child: Center(child: CircularProgressIndicator()),
                ),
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
              showMapTiles: false,
              pickupLat: _trackingOrder?.pickupLat,
              pickupLng: _trackingOrder?.pickupLng,
              dropoffLat: _trackingOrder?.dropoffLat,
              dropoffLng: _trackingOrder?.dropoffLng,
            ),
            DriverSearchingView(
              vehicleName: _selectedVehicle,
              vehiclePrice: _orderedFare,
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
              showMapTiles: false,
              pickupLat: _trackingOrder?.pickupLat,
              pickupLng: _trackingOrder?.pickupLng,
              dropoffLat: _trackingOrder?.dropoffLat,
              dropoffLng: _trackingOrder?.dropoffLng,
              driverLat: tracking.fix?.lat,
              driverLng: tracking.fix?.lng,
              driverLabel: _driverName.isNotEmpty ? _driverName : null,
            ),
            if (_isLiveMode && !_isDestinationArrivedFromServer)
              DriverTrackingPosition(tracking: tracking),
            DriverTrackingSheet(
              isArrived: isArrived,
              isTripStarted: isTripStarted,
              isDestinationArrived: _isDestinationArrivedFromServer,
              driverName: _driverName.isNotEmpty ? _driverName : null,
              driverPlate: _driverPlate.isNotEmpty ? _driverPlate : null,
              driverVehicleBrand: _driverVehicleBrand.isNotEmpty
                  ? _driverVehicleBrand
                  : null,
              driverRating: _driverRating,
              driverAvatarUrl: _driverAvatarUrl.isNotEmpty
                  ? _driverAvatarUrl
                  : null,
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
                final id = activeOrderId;
                if (id != null) {
                  showOrderMessage("Menunggu driver memulai perjalanan.");
                  refreshOrder(id);
                } else if (CustomerApiService.enableLocalFallback) {
                  setState(() => _currentState = FlexRideState.tripStarted);
                }
              },
              onCompleteOrder: _showCompletionDialog,
            ),
          ],
        );
    }
  }
}
