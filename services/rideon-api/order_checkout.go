package main

import (
	"math"
	"net/http"
	"os"
	"strings"
)

type checkoutGate func(http.ResponseWriter, *http.Request, string, string, string) bool

func supportedCheckout(service, method string) bool {
	switch service {
	case "RIDE_MOTOR", "RIDE_MOBIL":
		return method == "CASH" || method == "QRIS"
	case "FLEX_FOOD":
		return method == "QRIS"
	case "FLEX_SEND":
		return method == "CASH"
	}
	return false
}

// The actual advance may be zero. It must not be the only source of a
// positive bill. Leave room for the existing basis-point multiplication.
func validCharge(delivery, fee, items, advance int64) bool {
	for _, amount := range []int64{delivery, fee, items, advance} {
		if amount < 0 || amount > math.MaxInt64/10000 {
			return false
		}
	}
	return delivery+fee+items > 0
}

// Probe dependencies before opening the stock/promotion transaction, never
// during replay. A health response alone is not an authenticated PayG probe.
func (s *Server) checkoutReady(w http.ResponseWriter, r *http.Request, service, method, promo string) bool {
	if !supportedCheckout(service, method) {
		authError(w, 400, "Metode pembayaran tidak tersedia untuk layanan ini")
		return false
	}
	if strings.TrimSpace(promo) != "" {
		authError(w, 409, "Pembagian subsidi belum tersedia. Hapus kode promo untuk melanjutkan.")
		return false
	}
	var available bool
	if !paymentQAEnabled() || s.db == nil || s.db.QueryRowContext(r.Context(), `SELECT COUNT(*)=1 FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa'`).Scan(&available) != nil || !available {
		authError(w, 503, "Pelunasan belum tersedia. Pesanan baru ditahan.")
		return false
	}
	if method == "QRIS" {
		var probe struct {
			Environment string `json:"environment"`
			Ready       bool   `json:"ready"`
		}
		code, err := s.paymentGateway(r.Context(), http.MethodGet, "/pay/internal/order-ready", nil, &probe)
		if err != nil || code != http.StatusOK || !probe.Ready || probe.Environment != os.Getenv("APP_ENV") {
			authError(w, 503, "Simulator QRIS belum siap. Pesanan baru ditahan.")
			return false
		}
	}
	return true
}
