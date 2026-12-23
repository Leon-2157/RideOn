package main

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

type testTransport func(*http.Request) (*http.Response, error)

func (f testTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestPAYGStartupModes(t *testing.T) {
	for _, tc := range []struct {
		env             string
		flag, dsn       bool
		simulator, fail bool
	}{
		{"qa", false, false, false, true},
		{"qa", true, true, true, false},
		{"test", false, false, false, true},
		{"test", false, true, true, false},
		{"production", false, false, false, false},
		{"production", true, false, false, true},
		{"production", false, true, false, true},
		{"production", true, true, false, true},
		{"development", false, false, false, true},
		{"staging", false, true, false, true},
		{"QA", false, false, false, true},
		{"", false, false, false, true},
	} {
		got, err := simulatorMode(tc.env, tc.flag, tc.dsn)
		if tc.simulator != got || tc.fail != (err != nil) {
			t.Errorf("env=%q QA=%t DSN=%t: simulator=%t err=%v", tc.env, tc.flag, tc.dsn, got, err)
		}
	}
}

func TestLegacyRouteBoundaries(t *testing.T) {
	for _, env := range []string{"qa", "test", "development", "staging", ""} {
		s := Server{environment: env, webhookSecret: "unit-internal", mutasiSecret: "unit-mutasi", staticQRIS: "not-a-real-template"}
		for _, h := range []http.Handler{s.legacyRoutes(), s.orderRoutes()} {
			for _, path := range []string{"/pay/qris/webhook", "/pay/webhook/macrodroid", "/pay/webhook/mutasi", "/pay/checkout/create", "/pay/admin/static-qris", "/pay/qris/topup/confirm"} {
				if w := post(h, path, s.webhookSecret, `{}`); w.Code != http.StatusNotFound {
					t.Errorf("%s: %s returned %d", env, path, w.Code)
				}
			}
		}
		if s.resolveStaticQRIS(httptest.NewRequest(http.MethodPost, "/", nil)) != "" {
			t.Errorf("%s resolved a provider template", env)
		}
	}

	s := Server{environment: "production", webhookSecret: "unit-internal", mutasiSecret: "unit-mutasi", jwtSecret: "unit-jwt"}
	h := s.legacyRoutes()
	for _, tc := range []struct {
		path, secret, body string
		want               int
	}{
		{"/pay/checkout/create", "", `{}`, 401},
		{"/pay/checkout/create", s.webhookSecret, `{"purpose":"ORDER_PAYMENT","order_id":"o","amount":1}`, 400},
		{"/pay/qris/generate", s.webhookSecret, `{"order_id":"o","amount":1}`, 400},
		{"/pay/qris/generate", s.webhookSecret, `{"purpose":"DRIVER_TOPUP","order_id":"","amount":1}`, 400},
		{"/pay/qris/generate", s.webhookSecret, `{"reference_id":"qa-order-one","user_id":"u","amount":1}`, 400},
		{"/pay/qris/generate", s.webhookSecret, `{"order_version":1,"user_id":"u","amount":1}`, 400},
		{"/pay/qris/generate", s.webhookSecret, `{"user_id":"u","amount":9223372036854775807}`, 400},
		{"/pay/admin/static-qris", s.mutasiSecret, `{}`, 401},
		{"/pay/admin/static-qris", s.webhookSecret, `{"static_qris":"short"}`, 400},
		{"/pay/qris/qa-order-one/confirm", s.mutasiSecret, `{}`, 401},
		{"/pay/qris/qa-order-one/confirm", s.webhookSecret, `{}`, 409},
		{"/pay/qris/webhook", s.webhookSecret, `{"reference_id":"QA-ORDER-one"}`, 409},
		{"/pay/webhook/macrodroid", s.mutasiSecret, `{"reference_id":" QA-ORDER-one ","extra":true}`, 409},
		{"/pay/webhook/mutasi", s.mutasiSecret, `{"reference_id":"qa-order-one"}`, 409},
		{"/pay/webhook/mutasi", s.mutasiSecret, `{} {}`, 400},
		{"/pay/internal/order-events", s.webhookSecret, `{}`, 404},
	} {
		if w := post(h, tc.path, tc.secret, tc.body); w.Code != tc.want {
			t.Errorf("%s %s: got %d want %d", tc.path, tc.body, w.Code, tc.want)
		}
	}

	for _, tc := range []struct {
		method, path, role string
		want               int
	}{
		{"GET", "/pay/qris/qa-order-one/status", "DRIVER", 404},
		{"POST", "/pay/qris/qa-order-one/confirm", "DRIVER", 401},
		{"POST", "/pay/qris/qa-order-one/confirm", "ADMIN", 409},
		{"POST", "/pay/admin/static-qris", "DRIVER", 401},
		{"POST", "/pay/admin/static-qris", "ADMIN", 400},
	} {
		claims := fmt.Sprintf(`{"user_id":"test-user","role":%q,"exp":%d}`, tc.role, time.Now().Add(time.Hour).Unix())
		signed := base64.RawURLEncoding.EncodeToString([]byte(`{"alg":"HS256"}`)) + "." + base64.RawURLEncoding.EncodeToString([]byte(claims))
		mac := hmac.New(sha256.New, []byte(s.jwtSecret))
		mac.Write([]byte(signed))
		r := httptest.NewRequest(tc.method, tc.path, strings.NewReader(`{}`))
		r.Header.Set("Authorization", "Bearer "+signed+"."+base64.RawURLEncoding.EncodeToString(mac.Sum(nil)))
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != tc.want {
			t.Errorf("%s %s as %s: got %d want %d", tc.method, tc.path, tc.role, w.Code, tc.want)
		}
	}
}

func TestLegacyTopupPredicate(t *testing.T) {
	for _, tc := range []struct {
		purpose, ref string
		hasOrder     bool
		want         bool
	}{
		{driverTopup, "TOPUP-1", false, true},
		{driverTopup, "TOPUP-1", true, false},
		{driverTopup, " QA-ORDER-2 ", false, false},
		{"ORDER_PAYMENT", "LEGACY-1", true, false},
		{"ORDER_PAYMENT", "LEGACY-2", false, false},
		{"", "UNKNOWN-1", false, false},
	} {
		if got := legacyTopup(tc.purpose, sql.NullString{Valid: tc.hasOrder}, tc.ref); got != tc.want {
			t.Errorf("%+v: got %t", tc, got)
		}
	}
}

func TestParseMutasiAmount(t *testing.T) {
	for text, want := range map[string]int64{
		"Saldo masuk Rp 50234":               50234,
		"Terima Rp. 50.234,00 dari pengguna": 50234,
		"Received IDR 50,234.00.":            50234,
		"Dana masuk Rp 50.234":               50234,
		"Rp 50.234,50":                       0,
		"Rp 50.23":                           0,
		"Rp 50.234,500":                      0,
		"Rp -50000":                          0,
		"Saldo 50234":                        0,
		"Rp 9223372036854775808":             0,
	} {
		if got := parseMutasiAmount(text); got != want {
			t.Errorf("%q: got %d want %d", text, got, want)
		}
	}
}

func TestLegacyNotifyTopup(t *testing.T) {
	s := Server{webhookSecret: "unit-internal", rideonInternalURL: "http://rideon-api:8080"}
	called := false
	client := &http.Client{Transport: testTransport(func(r *http.Request) (*http.Response, error) {
		called = true
		if r.Method != http.MethodPost || r.URL.Path != "/v1/internal/qris-paid" || r.Header.Get("X-PayG-Secret") != s.webhookSecret {
			t.Fatal("wrong notification route or headers")
		}
		var body map[string]any
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatal(err)
		}
		if _, hasOrder := body["order_id"]; hasOrder || body["purpose"] != driverTopup || body["user_id"] != "driver-user-1" || body["reference_id"] != "TOPUP-1" || body["amount"] != float64(50234) || body["wallet_balance_after"] != float64(60234) {
			t.Fatalf("unexpected top-up payload: %+v", body)
		}
		return &http.Response{StatusCode: http.StatusOK, Body: io.NopCloser(strings.NewReader(""))}, nil
	})}
	s.sendTopupNotification(context.Background(), client, "TOPUP-1", "driver-user-1", 50234, 60234)
	if !called {
		t.Fatal("top-up notification not sent")
	}
}
