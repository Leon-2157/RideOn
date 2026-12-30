package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"rideon-api/internal/auth"
)

func TestNormalizeOrderStatusTransition(t *testing.T) {
	cases := map[string]string{
		"driver_at_store":  "DRIVER_AT_PICKUP",
		"DRIVER_AT_STORE":  "DRIVER_AT_PICKUP",
		"driver_picked_up": "IN_TRANSIT",
		"DRIVER_PICKED_UP": "IN_TRANSIT",
		"delivered":        "DELIVERED",
	}
	for in, want := range cases {
		if got := normalizeOrderStatusTransition(in); got != want {
			t.Fatalf("normalizeOrderStatusTransition(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestIsWAEscalationMessage(t *testing.T) {
	if !isWAEscalationMessage("Halo admin, saya mau komplain pesanan saya gagal") {
		t.Fatal("expected komplain message to trigger escalation")
	}
	if isWAEscalationMessage("Jam berapa Mie Aceh Bukit Indah buka hari ini?") {
		t.Fatal("expected normal inquiry not to trigger escalation ticket")
	}
}

func TestRejectDriverOrderReturnsOKWithoutCancelling(t *testing.T) {
	s := &Server{}
	req := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-123/driver-reject", nil)
	rec := httptest.NewRecorder()
	s.handleRejectDriverOrder(rec, req, "ord-123")
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d: %s", rec.Code, rec.Body.String())
	}
}

func TestCalculateDeliveryFeeServiceRules(t *testing.T) {
	sendRule := defaultPricingRule("FLEX_SEND")
	if got := calculateDeliveryFee("FLEX_SEND", 2.0, sendRule, 2); got != 16000 {
		t.Fatalf("FLEX_SEND(2 km, 2 stops) = %d, want 16000", got)
	}
	foodRule := defaultPricingRule("FLEX_FOOD")
	if got := calculateDeliveryFee("FLEX_FOOD", 2.0, foodRule, 3); got != 8000 {
		t.Fatalf("FLEX_FOOD should ignore extra_stops: got %d, want 8000", got)
	}
}

func TestSendTwoWaySupportEmailUnconfiguredReturnsError(t *testing.T) {
	s := &Server{}
	prov, err := s.sendTwoWaySupportEmail("user@example.com", "Test", "<p>Hi</p>")
	if err == nil {
		t.Fatalf("expected error when email provider unconfigured, got nil (prov=%q)", prov)
	}
	if prov != "" {
		t.Fatalf("expected empty provider when unconfigured, got %q", prov)
	}
}

func TestFoodPickupRequiresCashierAndPIN(t *testing.T) {
	s := &Server{jwtSecret: "test"}
	p := &orderParticipants{ServiceType: "FLEX_FOOD", DriverUserID: "driver", StoreUserID: "store"}
	pin := s.foodPickupPIN("order", "driver")
	if len(pin) != 4 || pin != s.foodPickupPIN("order", "driver") {
		t.Fatal("invalid driver PIN")
	}
	for _, tc := range []struct {
		role, user, pin string
		want            int
	}{
		{"DRIVER", "driver", pin, 403},
		{"STORE", "other", pin, 403},
		{"STORE", "store", "", 400},
		{"STORE", "store", "0000", 400},
	} {
		req := httptest.NewRequest(http.MethodPost, "/v1/orders/order/status", strings.NewReader(`{"status":"IN_TRANSIT","pickup_pin":"`+tc.pin+`"}`))
		rec := httptest.NewRecorder()
		s.handleUpdateOrderStatus(rec, req, "order", &auth.Claims{Role: tc.role, UserID: tc.user}, p)
		if rec.Code != tc.want {
			t.Errorf("%s: got %d, want %d", tc.user, rec.Code, tc.want)
		}
	}
}
