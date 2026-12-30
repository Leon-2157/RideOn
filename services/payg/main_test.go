package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestNotifyRideonInternalSendsBothOrderAndTopup(t *testing.T) {
	var received []map[string]any
	var secrets []string

	mockAPI := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		secrets = append(secrets, r.Header.Get("X-PayG-Secret"))
		var body map[string]any
		_ = json.NewDecoder(r.Body).Decode(&body)
		received = append(received, body)
		w.WriteHeader(http.StatusOK)
	}))
	defer mockAPI.Close()

	srv := &Server{
		webhookSecret:     "test-payg-secret",
		rideonInternalURL: mockAPI.URL,
	}

	srv.notifyRideonInternal(context.Background(), "ord-1", "cust-1", "PAYG-1", "ORDER_PAYMENT", 25123, nil)
	srv.notifyRideonInternal(context.Background(), "", "drv-user-1", "PAYG-2", "DRIVER_TOPUP", 50234, nil)

	if len(received) != 2 {
		t.Fatalf("expected 2 internal notifications, got %d", len(received))
	}
	if secrets[0] != "test-payg-secret" || secrets[1] != "test-payg-secret" {
		t.Fatalf("unexpected webhook secrets: %+v", secrets)
	}
	if received[0]["purpose"] != "ORDER_PAYMENT" || received[0]["order_id"] != "ord-1" {
		t.Fatalf("unexpected ORDER_PAYMENT payload: %+v", received[0])
	}
	if received[1]["purpose"] != "DRIVER_TOPUP" || received[1]["user_id"] != "drv-user-1" {
		t.Fatalf("unexpected DRIVER_TOPUP payload: %+v", received[1])
	}
}

func TestDetectMutasiAppNameAndParseAmount(t *testing.T) {
	cases := []struct {
		name      string
		text      string
		pkg       string
		appName   string
		wantApp   string
		wantValue int64
	}{
		{
			name:      "BYOND by BSI with dana masuk wording",
			text:      "BYOND by BSI Dana masuk sebesar Rp 50.142 dari transfer QRIS",
			pkg:       "co.id.bankbsi.superapp",
			appName:   "",
			wantApp:   "BSI",
			wantValue: 50142,
		},
		{
			name:      "BSI fallback amount without Rp prefix",
			text:      "BYOND by BSI transfer masuk sebesar 75.200",
			pkg:       "co.id.bankbsi.superapp",
			appName:   "BSI",
			wantApp:   "BSI",
			wantValue: 75200,
		},
		{
			name:      "DANA Bisnis QRIS notification",
			text:      "DANA Kamu menerima uang Rp 25.123 dari Budi via QRIS",
			pkg:       "id.dana",
			appName:   "DANA",
			wantApp:   "DANA",
			wantValue: 25123,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			normalized := tc.text + " " + tc.pkg + " " + tc.appName
			gotApp := detectMutasiAppName(toLowerSimple(normalized), tc.appName)
			if gotApp != tc.wantApp {
				t.Fatalf("detectMutasiAppName = %q, want %q", gotApp, tc.wantApp)
			}
			gotAmount := parseMutasiAmount(tc.text)
			if gotAmount != tc.wantValue {
				t.Fatalf("parseMutasiAmount = %d, want %d", gotAmount, tc.wantValue)
			}
		})
	}
}

func toLowerSimple(s string) string {
	b := []byte(s)
	for i := range b {
		if b[i] >= 'A' && b[i] <= 'Z' {
			b[i] += 'a' - 'A'
		}
	}
	return string(b)
}

