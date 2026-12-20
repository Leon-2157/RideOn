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

	srv.notifyRideonInternal(context.Background(), "ord-1", "cust-1", "PAYG-1", "ORDER_PAYMENT", 25123)
	srv.notifyRideonInternal(context.Background(), "", "drv-user-1", "PAYG-2", "DRIVER_TOPUP", 50234)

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

