package finance

import "testing"

// Counterfactual funding scenarios only. Nothing in checkout or settlement
// selects a sponsor or books these transfers without an approved policy.
func TestQAFundingAlternatives(t *testing.T) {
	food := CalculateCommission(8000, 10000, 500, 500)
	platform := food.PlatformTotalShare + 2000
	for _, discount := range []int64{0, 500, 20000} {
		paid := 20000 - discount
		for _, cash := range []bool{false, true} {
			var held, unique int64
			if cash {
				held = paid
			} else if paid > 0 {
				unique = 123
			}
			// If the driver collected all cash, the clearing entry also owes the store's share.
			driverDelta := food.DriverNetEarning - held
			storeDelta := food.StoreNetEarning
			if cash && discount == 0 && driverDelta != -12400 {
				t.Fatal("store share not cleared")
			}
			for _, platformSponsor := range []bool{false, true} {
				platformDelta, externalFunding := platform, discount
				if platformSponsor {
					platformDelta -= discount
					externalFunding = 0
				}
				if driverDelta+held != 7600 || storeDelta != 9500 || platform != 2900 || driverDelta+storeDelta+platformDelta+unique != paid-held+externalFunding+unique {
					t.Fatal("unfunded or duplicated entitlement")
				}
				if discount == 20000 && (unique != 0 || paid != 0 || platformSponsor && platformDelta != -17100) {
					t.Fatal("zero-due funding")
				}
			}
		}
	}
	for _, stop := range []int64{0, 3000} {
		for _, actual := range []int64{0, 30000} {
			parking := int64(0)
			if actual > 0 {
				parking = 2000
			}
			split := CalculateCommission(8000+stop, 0, 500, 0)
			bill := 10000 + stop + actual + parking
			qrCredit := split.DriverNetEarning + actual + parking
			cashDelta := -split.DriverCommission - 2000
			if actual > 0 && bill != 42000+stop || bill+cashDelta != qrCredit || qrCredit+split.PlatformTotalShare+2000 != bill {
				t.Fatal("advance, parking or extra stop counted twice")
			}
		}
	}
}
