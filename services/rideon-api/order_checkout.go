package main

import (
	"context"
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

func (s *Server) checkoutWalletReady(ctx context.Context) bool {
	var available bool
	return paymentQAEnabled() && s.db != nil && s.db.QueryRowContext(ctx, `SELECT COUNT(*)=1 FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa'`).Scan(&available) == nil && available
}

func (s *Server) checkoutQRISReady(ctx context.Context) bool {
	var probe struct {
		Environment string `json:"environment"`
		Ready       bool   `json:"ready"`
	}
	code, err := s.paymentGateway(ctx, http.MethodGet, "/pay/internal/order-ready", nil, &probe)
	return err == nil && code == http.StatusOK && probe.Ready && probe.Environment == os.Getenv("APP_ENV")
}

func checkoutCapabilities(wallet, qris bool) map[string][]string {
	methods := map[string][]string{}
	for _, service := range []string{"RIDE_MOTOR", "RIDE_MOBIL", "FLEX_FOOD", "FLEX_SEND"} {
		methods[service] = []string{}
		for _, method := range []string{"CASH", "QRIS"} {
			if wallet && supportedCheckout(service, method) && (method != "QRIS" || qris) {
				methods[service] = append(methods[service], method)
			}
		}
	}
	return methods
}

func (s *Server) handleOrderCapabilities(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if r.Method != http.MethodGet {
		w.Header().Set("Allow", http.MethodGet)
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}

	methods := checkoutCapabilities(false, false)
	if s.checkoutWalletReady(r.Context()) {
		methods = checkoutCapabilities(true, s.checkoutQRISReady(r.Context()))
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"checkout_contract": 1,
		"environment":       os.Getenv("APP_ENV"),
		"payment_methods":   methods,
	})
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
	if !s.checkoutWalletReady(r.Context()) {
		authError(w, 503, "Pelunasan belum tersedia. Pesanan baru ditahan.")
		return false
	}
	if method == "QRIS" && !s.checkoutQRISReady(r.Context()) {
		authError(w, 503, "Simulator QRIS belum siap. Pesanan baru ditahan.")
		return false
	}
	return true
}
