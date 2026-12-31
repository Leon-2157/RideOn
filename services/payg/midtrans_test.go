package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestMidtransSignatureVerification(t *testing.T) {
	srv := &Server{
		midtransServerKey:    "Mid-server-TESTKEY123",
		midtransSignatureKey: "Mid-server-TESTKEY123",
	}
	sig := computeMidtransSignature("MID-123", "200", "25000.00", "Mid-server-TESTKEY123")
	notif := midtransNotification{
		OrderID:      "MID-123",
		StatusCode:   "200",
		GrossAmount:  "25000.00",
		SignatureKey: sig,
	}
	if !srv.verifyMidtransSignature(notif) {
		t.Fatal("expected valid Midtrans signature to pass")
	}

	notif.SignatureKey = "deadbeef"
	if srv.verifyMidtransSignature(notif) {
		t.Fatal("expected invalid Midtrans signature to fail")
	}
}

func TestMidtransStatusHelpers(t *testing.T) {
	if !isMidtransPaidStatus("settlement", "") {
		t.Fatal("settlement should be paid")
	}
	if !isMidtransPaidStatus("capture", "accept") {
		t.Fatal("capture+accept should be paid")
	}
	if isMidtransPaidStatus("capture", "challenge") {
		t.Fatal("capture+challenge should not be paid")
	}
	if isMidtransPaidStatus("pending", "") {
		t.Fatal("pending should not be paid")
	}
	if !isMidtransTerminalFailureStatus("expire") || !isMidtransTerminalFailureStatus("cancel") {
		t.Fatal("expire and cancel should be terminal failure")
	}
}

func TestCreateMidtransSnapTransaction(t *testing.T) {
	const serverKey = "Mid-server-UNITTEST"
	expectedAuth := "Basic " + base64.StdEncoding.EncodeToString([]byte(serverKey+":"))

	mockMidtrans := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/snap/v1/transactions" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		if got := r.Header.Get("Authorization"); got != expectedAuth {
			t.Errorf("unexpected auth header: got %q want %q", got, expectedAuth)
		}
		var body midtransSnapRequest
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatalf("failed to decode snap body: %v", err)
		}
		if body.TransactionDetails.OrderID != "MID-TEST-001" || body.TransactionDetails.GrossAmount != 50000 {
			t.Errorf("unexpected tx details: %+v", body.TransactionDetails)
		}
		writeJSON(w, http.StatusCreated, map[string]any{
			"token":        "snap-token-xyz",
			"redirect_url": "https://app.sandbox.midtrans.com/snap/v4/redirection/snap-token-xyz",
		})
	}))
	defer mockMidtrans.Close()

	srv := &Server{
		midtransEnabled:         true,
		midtransIsProduction:    false,
		midtransServerKey:       serverKey,
		publicBaseURL:           "https://rideon.my.id",
		midtransSnapURLOverride: mockMidtrans.URL,
	}

	token, redirectURL, err := srv.createMidtransSnapTransaction(context.Background(), "MID-TEST-001", "CUSTOMER_TOPUP", "", 50000, 30)
	if err != nil {
		t.Fatalf("expected no error, got %v", err)
	}
	if token != "snap-token-xyz" {
		t.Fatalf("expected token snap-token-xyz, got %q", token)
	}
	if !strings.Contains(redirectURL, "snap-token-xyz") {
		t.Fatalf("unexpected redirect_url: %q", redirectURL)
	}
}

func TestMidtransWebhookRejectsInvalidSignature(t *testing.T) {
	srv := &Server{
		midtransServerKey:    "Mid-server-TESTKEY123",
		midtransSignatureKey: "Mid-server-TESTKEY123",
	}
	payload := []byte(`{"order_id":"MID-999","status_code":"200","gross_amount":"10000.00","signature_key":"wrong","transaction_status":"settlement"}`)
	req := httptest.NewRequest(http.MethodPost, "/pay/midtrans/webhook", bytes.NewReader(payload))
	rr := httptest.NewRecorder()
	srv.handleMidtransWebhook(rr, req)
	if rr.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401, got %d", rr.Code)
	}
}

func TestMidtransRedirectPage(t *testing.T) {
	srv := &Server{}
	req := httptest.NewRequest(http.MethodGet, "/pay/midtrans/finish?order_id=MID-1&transaction_status=settlement", nil)
	rr := httptest.NewRecorder()
	srv.handleMidtransRedirectPage(rr, req)
	if rr.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rr.Code)
	}
	if !strings.Contains(rr.Body.String(), "Pembayaran Berhasil!") {
		t.Fatalf("expected success page HTML")
	}
}

func TestNormalizeMidtransVABank(t *testing.T) {
	if got := normalizeMidtransVABank("BCA", ""); got != "bca" {
		t.Fatalf("got %q, want bca", got)
	}
	if got := normalizeMidtransVABank("", "BANK_TRANSFER:mandiri"); got != "mandiri" {
		t.Fatalf("got %q, want mandiri", got)
	}
	if got := normalizeMidtransVABank("echannel", ""); got != "mandiri" {
		t.Fatalf("got %q, want mandiri", got)
	}
	if got := normalizeMidtransVABank("", "BANK_TRANSFER"); got != "" {
		t.Fatalf("got %q, want empty", got)
	}
}

func TestCreateMidtransCoreVATransaction(t *testing.T) {
	const serverKey = "Mid-server-UNITTEST"
	mockMidtrans := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/v2/charge" {
			t.Fatalf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		var body midtransCoreChargeRequest
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatalf("failed to decode core charge body: %v", err)
		}
		switch body.PaymentType {
		case "bank_transfer":
			writeJSON(w, http.StatusOK, map[string]any{
				"status_code": "201",
				"va_numbers": []map[string]any{
					{"bank": body.BankTransfer.Bank, "va_number": "82770800123456"},
				},
			})
		case "echannel":
			writeJSON(w, http.StatusOK, map[string]any{
				"status_code": "201",
				"biller_code": "70012",
				"bill_key":    "990012345678",
			})
		case "permata":
			writeJSON(w, http.StatusOK, map[string]any{
				"status_code":       "201",
				"permata_va_number": "857800001234",
			})
		default:
			t.Fatalf("unexpected payment_type: %s", body.PaymentType)
		}
	}))
	defer mockMidtrans.Close()

	srv := &Server{
		midtransEnabled:         true,
		midtransServerKey:       serverKey,
		midtransCoreURLOverride: mockMidtrans.URL,
	}

	bank, va, biller, err := srv.createMidtransCoreVATransaction(context.Background(), "MID-VA-1", "ORDER_PAYMENT", "bca", "", 27000, 30)
	if err != nil || bank != "BCA" || va != "82770800123456" || biller != "" {
		t.Fatalf("unexpected BCA VA result: bank=%s va=%s biller=%s err=%v", bank, va, biller, err)
	}

	bank, va, biller, err = srv.createMidtransCoreVATransaction(context.Background(), "MID-VA-2", "ORDER_PAYMENT", "mandiri", "", 27000, 30)
	if err != nil || bank != "MANDIRI" || va != "990012345678" || biller != "70012" {
		t.Fatalf("unexpected Mandiri VA result: bank=%s va=%s biller=%s err=%v", bank, va, biller, err)
	}

	bank, va, biller, err = srv.createMidtransCoreVATransaction(context.Background(), "MID-VA-3", "ORDER_PAYMENT", "permata", "", 27000, 30)
	if err != nil || bank != "PERMATA" || va != "857800001234" || biller != "" {
		t.Fatalf("unexpected Permata VA result: bank=%s va=%s biller=%s err=%v", bank, va, biller, err)
	}
}
