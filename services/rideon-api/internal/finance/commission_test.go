package finance

import "testing"

func TestCalculateCommission(t *testing.T) {
	split := CalculateCommission(10000, 40000, 500, 500)
	if split.DriverCommission != 500 || split.DriverNetEarning != 9500 {
		t.Fatalf("driver split = (%d, %d), want (500, 9500)", split.DriverCommission, split.DriverNetEarning)
	}
	if split.StoreCommission != 2000 || split.StoreNetEarning != 38000 {
		t.Fatalf("store split = (%d, %d), want (2000, 38000)", split.StoreCommission, split.StoreNetEarning)
	}
	if split.PlatformTotalShare != 2500 {
		t.Fatalf("PlatformTotalShare = %d, want 2500", split.PlatformTotalShare)
	}
}

func TestCalculateCommissionExactRounding(t *testing.T) {
	if got := CalculateCommission(5000, 9999, 1, 1); got.DriverCommission != 1 || got.StoreCommission != 1 {
		t.Fatal(got)
	}
	const large int64 = 9_007_199_254_740_993
	if got := CalculateCommission(large, 0, 10000, 0); got.DriverCommission != large {
		t.Fatal(got)
	}
}

func TestCheckDriverCashEligibility(t *testing.T) {
	if err := CheckDriverCashEligibility(0, 20000); err != nil {
		t.Fatalf("expected balance 0 to be eligible, got: %v", err)
	}
	if err := CheckDriverCashEligibility(-19500, 20000); err != nil {
		t.Fatalf("expected balance -19500 to be eligible, got: %v", err)
	}
	if err := CheckDriverCashEligibility(-20000, 20000); err == nil {
		t.Fatal("expected balance -20000 to be blocked for cash orders")
	}
	if err := CheckDriverCashEligibility(-25000, 20000); err == nil {
		t.Fatal("expected balance -25000 to be blocked for cash orders")
	}
}

func TestComputeFare(t *testing.T) {
	// 1.5 km within 2 km base -> minFare 8000
	if got := ComputeFare(1.5, 5000, 2200, 8000, 0); got != 8000 {
		t.Fatalf("ComputeFare(1.5 km) = %d, want 8000", got)
	}
	// 4.2 km -> base 5000 + ceil(2.2)*2200 = 5000 + 6600 = 11600
	if got := ComputeFare(4.2, 5000, 2200, 8000, 0); got != 11600 {
		t.Fatalf("ComputeFare(4.2 km) = %d, want 11600", got)
	}
}

func TestCalculateDeliveryFeeBlueprint85(t *testing.T) {
	// RIDE_MOTOR: <= 2 km => base 8000 + app 2000 = 10000
	if got := CalculateDeliveryFee(1.8, 2.0, 8000, 2500, 8000, 2000, 0, 0); got != 10000 {
		t.Fatalf("RIDE_MOTOR(1.8 km) = %d, want 10000", got)
	}
	// RIDE_MOTOR: 3.5 km => base 8000 + ceil(1.5)*2500 (5000) + app 2000 = 15000
	if got := CalculateDeliveryFee(3.5, 2.0, 8000, 2500, 8000, 2000, 0, 0); got != 15000 {
		t.Fatalf("RIDE_MOTOR(3.5 km) = %d, want 15000", got)
	}
	// RIDE_MOBIL: <= 2 km => base 15000 + app 3000 = 18000
	if got := CalculateDeliveryFee(2.0, 2.0, 15000, 4000, 15000, 3000, 0, 0); got != 18000 {
		t.Fatalf("RIDE_MOBIL(2.0 km) = %d, want 18000", got)
	}
	// FLEX_FOOD: <= 2 km => base 6000 + app 2000 = 8000
	if got := CalculateDeliveryFee(1.2, 2.0, 6000, 2000, 6000, 2000, 0, 0); got != 8000 {
		t.Fatalf("FLEX_FOOD(1.2 km) = %d, want 8000", got)
	}
	// FLEX_SEND with extra_stops = 2: 2.0 km => base 8000 + 2*3000 + app 2000 = 16000
	if got := CalculateDeliveryFee(2.0, 2.0, 8000, 2500, 8000, 2000, 3000, 2); got != 16000 {
		t.Fatalf("FLEX_SEND(2.0 km, 2 extra stops) = %d, want 16000", got)
	}
	// FLEX_SEND with extra_stops = 2: 3.1 km => base 8000 + ceil(1.1)*2500 (5000) + 2*3000 (6000) + app 2000 = 21000
	if got := CalculateDeliveryFee(3.1, 2.0, 8000, 2500, 8000, 2000, 3000, 2); got != 21000 {
		t.Fatalf("FLEX_SEND(3.1 km, 2 extra stops) = %d, want 21000", got)
	}
}
