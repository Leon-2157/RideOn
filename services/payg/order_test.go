package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func post(h http.Handler, path, secret, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest("POST", path, strings.NewReader(body))
	r.Header.Set("X-PayG-Secret", secret)
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}
func TestSimulatorBoundaries(t *testing.T) {
	s := Server{environment: "qa", webhookSecret: "api", simulatorSecret: "qa"}
	h := s.orderRoutes()
	for _, tt := range []struct {
		path, secret, body string
		status             int
	}{
		{"/pay/qris/generate", "", "{}", 401}, {"/pay/qris/generate", "qa", "{}", 401}, {"/pay/qris/generate", "api", `{"amount":100}`, 400}, {"/pay/qris/generate", "api", `{} {}`, 400}, {"/pay/qris/generate", "api", `{"order_version":1.5}`, 400}, {"/pay/internal/order-events", "api", `{}`, 401}, {"/pay/internal/order-events", "qa", `{"amount":200}`, 400}, {"/pay/internal/order-events/replay", "api", `{}`, 401}, {"/pay/internal/simulated-refund/e", "qa", `{}`, 401}, {"/pay/internal/simulated-refund/e", "api", `{"unknown":true}`, 400}, {"/pay/qris/webhook", "qa", `{}`, 404}, {"/pay/webhook/macrodroid", "qa", `{}`, 404}, {"/pay/checkout/create", "api", `{}`, 404}, {"/pay/qris/ref/status", "api", `{}`, 404}} {
		if w := post(h, tt.path, tt.secret, tt.body); w.Code != tt.status {
			t.Errorf("%s: got %d want %d", tt.path, w.Code, tt.status)
		}
	}
	legacy := (&Server{environment: "production", webhookSecret: "api"}).legacyRoutes()
	for _, body := range []string{`{"purpose":"ORDER_PAYMENT","order_id":"o","amount":1}`, `{"order_id":"o","amount":1}`, `{"purpose":"DRIVER_TOPUP","order_id":"o","amount":1}`, `{"order_version":1,"user_id":"u","amount":1}`} {
		if w := post(legacy, "/pay/checkout/create", "api", body); w.Code != 400 {
			t.Errorf("legacy generate: %d", w.Code)
		}
	}
	for _, env := range []string{"production", "", "test"} {
		if db, err := openOrderDB("u@tcp(127.0.0.1)/rideon_db", env); err == nil {
			db.Close()
			t.Fatal("accepted wrong database/environment")
		}
	}
	i := orderIntent{OrderID: "o", UserID: "u", Key: "i", Version: 1, Base: 1, Purpose: "ORDER_PAYMENT"}
	for _, mut := range []func(*orderIntent){func(j *orderIntent) { j.Key = "" }, func(j *orderIntent) { j.OrderID = " " }, func(j *orderIntent) { j.UserID = "" }, func(j *orderIntent) { j.Version = 0 }, func(j *orderIntent) { j.Base = 0 }, func(j *orderIntent) { j.Base = 1<<63 - 1 }, func(j *orderIntent) { j.Purpose = "DRIVER_TOPUP" }} {
		j := i
		mut(&j)
		if j.valid() {
			t.Fatal("invalid intent accepted")
		}
	}
}
func TestOrderAck(t *testing.T) {
	for _, tt := range []struct {
		status      int
		reply, want string
	}{
		{200, `{"ok":true}`, ""}, {204, "", ""}, {409, `{"event_id":"e","disposition":"REVIEW"}`, ""}, {200, `{"event_id":"other","disposition":"APPLIED"}`, ""}, {200, `{"event_id":"e","disposition":"ACCEPTED"}`, ""}, {200, `{"event_id":"e","disposition":"APPLIED"} {}`, ""}, {200, `{"event_id":"e","disposition":"APPLIED"}`, "APPLIED"}, {200, `{"event_id":"e","disposition":"REVIEW"}`, "REVIEW"}} {
		t.Run(fmt.Sprintf("%d-%s", tt.status, tt.reply), func(t *testing.T) {
			m := orderMessage{"e", "a", 3, "o", "u", "r", "ORDER_PAYMENT", 57, "qa"}
			client := &http.Client{Transport: testTransport(func(r *http.Request) (*http.Response, error) {
				var got orderMessage
				if r.URL.Path != "/v1/internal/qris-paid" || r.Method != "POST" || r.Header.Get("X-PayG-Secret") != "secret" || json.NewDecoder(r.Body).Decode(&got) != nil || m != got {
					t.Error("wrong delivery contract")
				}
				return &http.Response{StatusCode: tt.status, Body: io.NopCloser(strings.NewReader(tt.reply))}, nil
			})}
			s := Server{webhookSecret: "secret", rideonInternalURL: "http://rideon-api:8080"}
			ack, err := s.sendOrderEvent(context.Background(), client, m)
			if ack != tt.want || (err == nil) != (tt.want != "") {
				t.Fatalf("ack=%s error=%v", ack, err)
			}
		})
	}
}
