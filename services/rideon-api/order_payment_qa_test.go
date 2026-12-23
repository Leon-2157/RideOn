package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"
)

func TestStage3PaymentInbox(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	t.Setenv("RIDEON_STAGE3_QA", "1")
	for range 2 {
		if err := ensurePaymentSchema(q.db); err != nil {
			t.Fatal(err)
		}
		if err := ensureSettlementSchema(q.db); err != nil {
			t.Fatal(err)
		}
	}
	buyerID, buyer := q.user("CUSTOMER")
	_, other := q.user("CUSTOMER")
	_, admin := q.user("ADMIN")
	body := rideRequest()
	body["payment_method"] = "QRIS"
	start := q.fixtureOrder(buyer, body)
	if start.code != 201 || start.m["status"] != "CREATED" || start.m["qris"] != nil {
		t.Fatal("order setup")
	}
	id := start.m["id"].(string)
	path := "/" + id + "/payment"
	o, err := readPaymentOrder(context.Background(), q.db, id, false)
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC().Truncate(time.Microsecond)
	a := paygAttempt{ID: newUUIDv4(), Reference: newUUIDv4(), Order: id, User: buyerID, Code: o.Code, Service: o.Service, Version: o.Version, Method: "QRIS", Environment: "qa", Status: "PENDING", Now: now, Expires: now.Add(time.Minute), Base: o.Base, Unique: 3, Payable: o.Base + 3}
	first := paygReceipt{Event: newUUIDv4(), Amount: a.Payable, At: now, Disposition: "ACCEPTED", Attempt: a}
	second := paygReceipt{Event: newUUIDv4(), Amount: a.Payable, At: now.Add(time.Minute), Disposition: "REVIEW", Attempt: a}
	q.paygWebhookSecret = newUUIDv4()
	var mu sync.Mutex
	var created bool
	refundCalls := 0
	refundRef := newUUIDv4()
	gateway := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-PayG-Secret") != q.paygWebhookSecret {
			w.WriteHeader(401)
			return
		}
		w.Header().Set("X-RideOn-Payment-Contract", "order-simulator-v1")
		mu.Lock()
		defer mu.Unlock()
		switch r.URL.Path {
		case "/pay/internal/orders/" + id + "/payment":
			if !created || r.URL.Query().Get("user_id") != buyerID {
				w.WriteHeader(404)
				return
			}
			writeJSON(w, 200, a)
		case "/pay/qris/generate":
			var req map[string]any
			if json.NewDecoder(r.Body).Decode(&req) != nil || req["order_id"] != id || req["base_amount"] != float64(o.Base) || req["order_version"] != float64(o.Version) {
				w.WriteHeader(409)
				return
			}
			created = true
			writeJSON(w, 201, a)
		case "/pay/internal/order-events/" + first.Event:
			writeJSON(w, 200, first)
		case "/pay/internal/order-events/" + second.Event:
			writeJSON(w, 200, second)
		case "/pay/internal/simulated-refund/" + second.Event:
			refundCalls++
			if refundCalls == 1 {
				w.WriteHeader(503)
				return
			}
			writeJSON(w, 200, refundEvidence{Event: second.Event, ID: refundRef, Amount: second.Amount, Confirmed: second.At, Environment: "qa", State: "SUCCESS_SIMULATED"})
		default:
			w.WriteHeader(404)
		}
	}))
	defer gateway.Close()
	q.paygBaseURL = gateway.URL
	status := func(g qaResult, v string) bool {
		p, ok := g.m["payment"].(map[string]any)
		return g.code == 200 && ok && p["status"] == v
	}
	if q.call(other, path, nil).code != 403 || !status(q.call(buyer, path, nil), "NOT_AVAILABLE") {
		t.Fatal("ownership/initial state")
	}
	intent := map[string]any{"order_version": a.Version, "base_amount": a.Base, "idempotency_key": newUUIDv4()}
	if !status(q.call(buyer, path, intent), "PENDING") || !status(q.call(buyer, path, nil), "PENDING") {
		t.Fatal("restore attempt")
	}
	callback := func(e paygReceipt, amount int64, secret string) qaResult {
		in := paymentEvent{Event: e.Event, Order: id, User: buyerID, Reference: a.Reference, Attempt: a.ID, Version: a.Version, Amount: amount, Environment: "qa", Purpose: "ORDER_PAYMENT"}
		raw, _ := json.Marshal(in)
		w := httptest.NewRecorder()
		r := httptest.NewRequest("POST", "/v1/internal/qris-paid", bytes.NewReader(raw))
		r.Header.Set("X-PayG-Secret", secret)
		q.handleInternalQRISPaid(w, r)
		var response map[string]any
		json.Unmarshal(w.Body.Bytes(), &response)
		return qaResult{w.Code, response}
	}
	if callback(first, a.Payable, "").code != 401 || callback(first, a.Payable+1, q.paygWebhookSecret).code != 409 {
		t.Fatal("invalid event accepted")
	}
	q.db.SetMaxOpenConns(4)
	f := func() qaResult { return callback(first, a.Payable, q.paygWebhookSecret) }
	x, y := raceOrders(f, f)
	if x.code != 200 || y.code != 200 || x.m["disposition"] != "APPLIED" || y.m["disposition"] != "APPLIED" {
		t.Fatal(x, y)
	}
	promoCheck(t, q.db, `SELECT status='SEARCHING_DRIVER' AND payment_status='PAID' AND order_version=? FROM orders WHERE id=?`, o.Version+1, id)
	promoCheck(t, q.db, `SELECT COUNT(*)=1 FROM order_payment_inbox WHERE order_id=? AND disposition='APPLIED' AND received_amount-payable_amount=0`, id)
	if !status(q.call(buyer, path, nil), "PAID") || callback(second, a.Payable, q.paygWebhookSecret).m["disposition"] != "REVIEW" || !status(q.call(buyer, path, nil), "REVIEW") {
		t.Fatal("late/second receipt or review state")
	}
	promoCheck(t, q.db, `SELECT COUNT(*)=2 AND SUM(received_amount)=? FROM order_payment_inbox WHERE order_id=?`, 2*a.Payable, id)
	promoCheck(t, q.db, `SELECT COUNT(*)=1 FROM order_refund_cases WHERE order_id=? AND state='REVIEW'`, id)
	refund := func(token, event string) qaResult {
		r := httptest.NewRequest("POST", "/simulate-refund", bytes.NewBufferString(`{"confirmation":"SIMULATE_FULL_REFUND"}`))
		r.Header.Set("Authorization", "Bearer "+token)
		r.SetPathValue("id", id)
		r.SetPathValue("event", event)
		w := httptest.NewRecorder()
		q.simulateOrderRefund(w, r)
		var data map[string]any
		json.Unmarshal(w.Body.Bytes(), &data)
		return qaResult{w.Code, data}
	}
	if refund(buyer, second.Event).code != 403 || refund(admin, first.Event).code != 409 || refund(admin, second.Event).code != 503 {
		t.Fatal("refund authorization or unknown result")
	}
	promoCheck(t, q.db, `SELECT state='UNKNOWN' FROM order_refund_cases WHERE payment_event_id=?`, second.Event)
	apply := func() qaResult { return refund(admin, second.Event) }
	x, y = raceOrders(apply, apply)
	if x.code != 200 || y.code != 200 || x.m["reference"] != refundRef || y.m["reference"] != refundRef {
		t.Fatal("refund replay did not converge", x, y)
	}
	promoCheck(t, q.db, `SELECT COUNT(*)=1 AND SUM(op.amount)=? AND COUNT(op.confirmed_at)=1 FROM order_refund_operations op JOIN order_refund_cases c ON c.payment_event_id=op.payment_event_id WHERE c.order_id=? AND c.state='SUCCESS_SIMULATED'`, second.Amount, id)
	promoCheck(t, q.db, `SELECT COUNT(*)=0 FROM wallet_transactions WHERE reference_id=?`, id)
}
