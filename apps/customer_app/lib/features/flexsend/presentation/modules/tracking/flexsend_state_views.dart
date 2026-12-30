import 'package:flutter/material.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import '../form/shopping_form_view.dart';
import '../models/flexsend_item_model.dart';
import '../receipt/shopping_receipt_view.dart';
import '../searching/searching_view.dart';
import 'delivering_progress_view.dart';
import 'driver_arrived_view.dart';
import 'driver_found_view.dart';
import 'flexsend_tracking_map.dart';
import 'shopping_progress_view.dart';

enum FlexSendState {
  form,
  searching,
  driverFound,
  shopping,
  delivering,
  arrived,
  receipt,
}

class FlexSendStateViewBuilder extends StatelessWidget {
  final FlexSendState currentState;
  final AnimationController radarController;
  final List<FlexSendLocation> locations;
  final int baseOngkir;
  final int extraStopFee;
  final int itemQuotaFee;
  final int appServiceFee;
  final int discountAmount;
  final String appliedPromoCode;
  final String? promoFeedbackMessage;
  final bool isEstimatingPromo;
  final int totalOngkir;
  final int totalTalangan;
  final int totalBayar;
  final String dropoffAddress;
  final String? activeOrderId;
  final String orderCode;
  final String driverId;
  final String driverName;
  final String driverPlate;
  final String driverVehicleBrand;
  final String driverRating;
  final String driverAvatarUrl;
  final String orderStatus;
  final int? talanganActualAmount;
  final int? parkingFee;
  final double? pickupLat;
  final double? pickupLng;
  final double? dropoffLat;
  final double? dropoffLng;
  final double? driverLat;
  final double? driverLng;
  final double? driverHeading;
  final VoidCallback onAddLocation;
  final ValueChanged<int> onDeleteLocation;
  final ValueChanged<int> onAddItem;
  final VoidCallback onStartSearching;
  final ValueChanged<String> onApplyPromo;
  final VoidCallback onRemovePromo;
  final VoidCallback onEditDropoffAddress;
  final VoidCallback onCancelSearching;
  final VoidCallback onStopAndBackToForm;
  final ValueChanged<FlexSendState> onTransitionState;

  const FlexSendStateViewBuilder({
    super.key,
    required this.currentState,
    required this.radarController,
    required this.locations,
    required this.baseOngkir,
    required this.extraStopFee,
    required this.itemQuotaFee,
    required this.appServiceFee,
    required this.discountAmount,
    required this.appliedPromoCode,
    required this.promoFeedbackMessage,
    required this.isEstimatingPromo,
    required this.totalOngkir,
    required this.totalTalangan,
    required this.totalBayar,
    required this.dropoffAddress,
    required this.activeOrderId,
    required this.orderCode,
    required this.driverId,
    required this.driverName,
    required this.driverPlate,
    required this.driverVehicleBrand,
    required this.driverRating,
    required this.driverAvatarUrl,
    required this.orderStatus,
    required this.talanganActualAmount,
    required this.parkingFee,
    this.pickupLat,
    this.pickupLng,
    this.dropoffLat,
    this.dropoffLng,
    this.driverLat,
    this.driverLng,
    this.driverHeading,
    required this.onAddLocation,
    required this.onDeleteLocation,
    required this.onAddItem,
    required this.onStartSearching,
    required this.onApplyPromo,
    required this.onRemovePromo,
    required this.onEditDropoffAddress,
    required this.onCancelSearching,
    required this.onStopAndBackToForm,
    required this.onTransitionState,
  });

  @override
  Widget build(BuildContext context) {
    final dId = driverId.isNotEmpty ? driverId : null;
    final dName = driverName.isNotEmpty ? driverName : null;
    final dPlate = driverPlate.isNotEmpty ? driverPlate : null;
    final dBrand = driverVehicleBrand.isNotEmpty ? driverVehicleBrand : null;
    final dAvatar = driverAvatarUrl.isNotEmpty ? driverAvatarUrl : null;
    final mapBg = FlexSendTrackingMap(
      pickupLat: pickupLat,
      pickupLng: pickupLng,
      dropoffLat: dropoffLat,
      dropoffLng: dropoffLng,
      driverLat: driverLat,
      driverLng: driverLng,
      driverHeading: driverHeading,
      driverLabel: dName,
      isArrived: currentState == FlexSendState.arrived,
    );

    switch (currentState) {
      case FlexSendState.form:
        return ShoppingFormView(
          onBack: () => Navigator.of(context).maybePop(),
          locations: locations,
          onAddLocation: onAddLocation,
          onDeleteLocation: onDeleteLocation,
          onAddItem: onAddItem,
          onStartSearching: onStartSearching,
          baseOngkir: baseOngkir,
          extraStopFee: extraStopFee,
          itemQuotaFee: itemQuotaFee,
          appServiceFee: appServiceFee,
          discountAmount: discountAmount,
          promoCode: appliedPromoCode,
          promoFeedbackMessage: promoFeedbackMessage,
          isEstimatingPromo: isEstimatingPromo,
          onApplyPromo: onApplyPromo,
          onRemovePromo: onRemovePromo,
          totalOngkir: totalOngkir,
          totalTalangan: totalTalangan,
          totalBayar: totalBayar,
          dropoffAddress:
              CustomerApiService.enableLocalFallback ? null : dropoffAddress,
          onEditDropoffAddress: CustomerApiService.enableLocalFallback
              ? null
              : onEditDropoffAddress,
        );

      case FlexSendState.searching:
        return FlexSendSearchingView(
          radarController: radarController,
          locations: locations,
          totalBayar: totalBayar,
          mapBackground: mapBg,
          onCancel: onCancelSearching,
          onDriverFound: () {
            if (!CustomerApiService.enableLocalFallback) return;
            onTransitionState(FlexSendState.driverFound);
          },
        );

      case FlexSendState.driverFound:
        return DriverFoundView(
          orderId: activeOrderId,
          driverId: dId,
          driverName: dName,
          driverPlate: dPlate,
          driverVehicleBrand: dBrand,
          driverRating: driverRating,
          driverAvatarUrl: dAvatar,
          orderStatus: orderStatus,
          mapBackground: mapBg,
          onBack: onStopAndBackToForm,
          onProceed: () {
            if (!CustomerApiService.enableLocalFallback) return;
            onTransitionState(FlexSendState.shopping);
          },
        );

      case FlexSendState.shopping:
        return ShoppingProgressView(
          locations: locations,
          orderId: activeOrderId,
          driverId: dId,
          driverName: dName,
          driverPlate: dPlate,
          driverVehicleBrand: dBrand,
          driverRating: driverRating,
          driverAvatarUrl: dAvatar,
          orderStatus: orderStatus,
          mapBackground: mapBg,
          onBack: onStopAndBackToForm,
          onAdvanceToDelivering: () =>
              onTransitionState(FlexSendState.delivering),
        );

      case FlexSendState.delivering:
        return DeliveringProgressView(
          locations: locations,
          orderId: activeOrderId,
          driverId: dId,
          driverName: dName,
          driverPlate: dPlate,
          driverVehicleBrand: dBrand,
          driverRating: driverRating,
          driverAvatarUrl: dAvatar,
          orderStatus: orderStatus,
          mapBackground: mapBg,
          onBack: onStopAndBackToForm,
          onAdvanceToArrived: () => onTransitionState(FlexSendState.arrived),
        );

      case FlexSendState.arrived:
        return DriverArrivedView(
          locations: locations,
          orderId: activeOrderId,
          driverId: dId,
          driverName: dName,
          driverPlate: dPlate,
          driverVehicleBrand: dBrand,
          driverRating: driverRating,
          driverAvatarUrl: dAvatar,
          orderStatus: orderStatus,
          mapBackground: mapBg,
          onBack: () => onTransitionState(FlexSendState.delivering),
          onSeeReceipt: () => onTransitionState(FlexSendState.receipt),
        );

      case FlexSendState.receipt:
        return ShoppingReceiptView(
          locations: locations,
          baseOngkir: baseOngkir,
          extraStopFee: extraStopFee,
          itemQuotaFee: itemQuotaFee,
          appServiceFee: appServiceFee,
          discountAmount: discountAmount,
          promoCode: appliedPromoCode,
          totalOngkir: totalOngkir,
          totalTalangan: totalTalangan,
          totalBayar: totalBayar,
          orderId: activeOrderId,
          orderCode: orderCode.isNotEmpty ? orderCode : null,
          driverId: dId,
          driverName: dName,
          driverPlate: dPlate,
          driverVehicleBrand: dBrand,
          driverRating: driverRating,
          driverAvatarUrl: dAvatar,
          orderStatus: orderStatus,
          talanganActualOverride: talanganActualAmount,
          parkingFeeOverride: parkingFee,
          onFinish: () => Navigator.of(context).maybePop(),
        );
    }
  }
}

