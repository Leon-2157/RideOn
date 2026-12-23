package finance

import (
	"errors"
	"math"
)

type CommissionSplit struct {
	DriverCommission   int64
	DriverNetEarning   int64
	StoreCommission    int64
	StoreNetEarning    int64
	PlatformTotalShare int64
}

// CalculateCommission uses basis points (1 basis point = 0.01%) and rounds
// nonnegative commission to the nearest Rupiah, ties up, before snapshotting.
func CalculateCommission(deliveryFee, itemsSubtotal, driverBPS, storeBPS int64) CommissionSplit {
	deliveryFee = max(0, deliveryFee)
	itemsSubtotal = max(0, itemsSubtotal)
	commission := func(value, bps int64) int64 {
		bps = max(0, min(10000, bps))
		return (value/10000)*bps + ((value%10000)*bps+5000)/10000
	}
	driverComm := commission(deliveryFee, driverBPS)
	storeComm := commission(itemsSubtotal, storeBPS)

	return CommissionSplit{
		DriverCommission:   driverComm,
		DriverNetEarning:   deliveryFee - driverComm,
		StoreCommission:    storeComm,
		StoreNetEarning:    itemsSubtotal - storeComm,
		PlatformTotalShare: driverComm + storeComm,
	}
}

// CheckDriverCashEligibility verifies whether a driver's wallet balance can accept
// a CASH order given the negative balance tolerance (e.g. limit = 20000 means balance >= -20000).
// Once balance reaches <= -20000, the driver must top up via QRIS or take a QRIS order.
func CheckDriverCashEligibility(currentBalance int64, negativeLimitPositive int64) error {
	if negativeLimitPositive < 0 {
		negativeLimitPositive = -negativeLimitPositive
	}
	minAllowed := -negativeLimitPositive
	if currentBalance <= minAllowed {
		return errors.New("saldo deposit driver telah menyentuh batas minus maksimum (-Rp 20.000), silakan Top-Up via QRIS terlebih dahulu")
	}
	return nil
}

// ComputeFare calculates delivery_fee for the default 2 km base distance.
func ComputeFare(distanceKm float64, baseFare, perKmFare, minFare, platformFeeFixed int64) int64 {
	return ComputeDeliveryFee(distanceKm, 2.0, baseFare, perKmFare, minFare, 0, 0) + platformFeeFixed
}

// ComputeDeliveryFee calculates delivery_fee from distanceKm, configurable baseDistanceKm,
// and optional FlexSend intermediate stops (extraStops * extraStopFee).
func ComputeDeliveryFee(distanceKm, baseDistanceKm float64, baseFare, perKmFare, minFare int64, extraStops int, extraStopFee int64) int64 {
	if distanceKm < 0 {
		distanceKm = 0
	}
	if baseDistanceKm <= 0 {
		baseDistanceKm = 2.0
	}
	extraKm := distanceKm - baseDistanceKm
	if extraKm < 0 {
		extraKm = 0
	}
	fare := baseFare + int64(math.Ceil(extraKm))*perKmFare
	if fare < minFare {
		fare = minFare
	}
	if extraStops > 0 && extraStopFee > 0 {
		fare += int64(extraStops) * extraStopFee
	}
	return fare
}

// HaversineRoadKm estimates road distance in km between two GPS points
// (straight-line Haversine distance multiplied by 1.32 road factor).
func HaversineRoadKm(lat1, lng1, lat2, lng2 float64) float64 {
	const earthRadiusKm = 6371.0
	dLat := (lat2 - lat1) * math.Pi / 180.0
	dLng := (lng2 - lng1) * math.Pi / 180.0
	rLat1 := lat1 * math.Pi / 180.0
	rLat2 := lat2 * math.Pi / 180.0

	a := math.Sin(dLat/2)*math.Sin(dLat/2) +
		math.Cos(rLat1)*math.Cos(rLat2)*math.Sin(dLng/2)*math.Sin(dLng/2)
	c := 2 * math.Atan2(math.Sqrt(a), math.Sqrt(1-a))
	roadKm := earthRadiusKm * c * 1.32
	if roadKm < 0.5 {
		roadKm = 1.0
	}
	return math.Round(roadKm*100) / 100
}

// CalculateDeliveryFee returns the all-in fee for callers that display a combined fare.
func CalculateDeliveryFee(distanceKm, baseDistanceKm float64, baseFare, perKmFare, minFare, platformFeeFixed, extraStopFee int64, extraStops int) int64 {
	return ComputeDeliveryFee(distanceKm, baseDistanceKm, baseFare, perKmFare, minFare, extraStops, extraStopFee) + platformFeeFixed
}
