package main

import (
	"math"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestCheckoutRoutes(t *testing.T) {
	for _, service := range []string{"RIDE_MOTOR", "RIDE_MOBIL", "FLEX_FOOD", "FLEX_SEND", ""} {
		for _, method := range []string{"CASH", "QRIS", "", "WALLET"} {
			want := (service == "RIDE_MOTOR" || service == "RIDE_MOBIL") && (method == "CASH" || method == "QRIS") || service == "FLEX_FOOD" && method == "QRIS" || service == "FLEX_SEND" && method == "CASH"
			if supportedCheckout(service, method) != want {
				t.Fatal(service, method)
			}
		}
	}
	if validCharge(0, 0, 0, 30000) || validCharge(-1, 2000, 0, 0) || validCharge(1, math.MaxInt64, 0, 0) || !validCharge(8000, 2000, 0, 0) {
		t.Fatal("invalid charge boundaries")
	}
}

func TestStage3PaymentCheckoutGates(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	buyer, token := q.user("CUSTOMER")
	owner, _ := q.user("STORE")
	store, menu := newUUIDv4(), newUUIDv4()
	q.exec(`INSERT INTO stores(id,user_id,store_name,address,lat,lng,open_time,close_time) VALUES(?,?,'QA','QA A',5.1,97.1,'00:00','00:00')`, store, owner)
	q.exec(`INSERT INTO store_menus(id,store_id,name,price,stock) VALUES(?,?,'QA',1000,1)`, menu, store)
	promo, code := promoFixture(q, 1)
	q.exec(`CREATE TEMPORARY TABLE wallets (owner_type VARCHAR(16),owner_id VARCHAR(36))`)
	body := rideRequest()
	both := func(want int) {
		t.Helper()
		for _, path := range []string{"/estimate", ""} {
			if r := q.call(token, path, body); r.code != want {
				t.Fatalf("%s: expected %d got %d", path, want, r.code)
			}
		}
	}
	t.Setenv("RIDEON_STAGE3_QA", "1")
	both(503)
	q.exec(`INSERT INTO wallets VALUES('PLATFORM','stage3-qa')`)
	t.Setenv("RIDEON_STAGE3_QA", "0")
	both(503)
	t.Setenv("RIDEON_STAGE3_QA", "1")
	body["service_type"], body["store_id"], body["items_subtotal"], body["expected_total"] = "FLEX_FOOD", store, 1000, 11000
	body["items"] = []any{map[string]any{"item_name": "QA", "unit_price": 1000, "qty": 1, "menu_id": menu}}
	both(400)
	body["payment_method"], body["promo_code"] = "QRIS", code
	both(409)
	delete(body, "promo_code")
	both(503)
	q.paygWebhookSecret = newUUIDv4()
	for _, env := range []string{"development", "qa"} {
		gw := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/pay/internal/order-ready" || r.Header.Get("X-PayG-Secret") != q.paygWebhookSecret {
				w.WriteHeader(401)
				return
			}
			if env != "qa" {
				w.Header().Set("X-RideOn-Payment-Contract", "order-simulator-v1")
			}
			writeJSON(w, 200, map[string]any{"environment": env, "ready": true})
		}))
		q.paygBaseURL = gw.URL
		both(503)
		gw.Close()
	}
	promoCheck(t, q.db, `SELECT (SELECT stock FROM store_menus WHERE id=?)=1 AND (SELECT used_count FROM promotions WHERE id=?)=0 AND NOT EXISTS(SELECT 1 FROM orders WHERE customer_id=?)`, menu, promo, buyer)
	// Existing intents remain readable even if the finance contract goes offline.
	body = rideRequest()
	created := q.call(token, "", body)
	if created.code != 201 {
		t.Fatal(created.code)
	}
	t.Setenv("RIDEON_STAGE3_QA", "0")
	if replay := q.call(token, "", body); replay.code != 200 || replay.m["id"] != created.m["id"] {
		t.Fatal("lost original order")
	}
	promoCheck(t, q.db, `SELECT NOT EXISTS(SELECT 1 FROM wallet_transactions WHERE reference_id=?) AND NOT EXISTS(SELECT 1 FROM order_promo_reservations WHERE order_id=?)`, created.m["id"], created.m["id"])
}
