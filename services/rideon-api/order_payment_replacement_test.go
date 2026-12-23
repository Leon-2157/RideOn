package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestStage3PaymentReplacementContract(t *testing.T) {
	t.Setenv("APP_ENV", "qa")
	for _, raw := range []string{
		`{}`, `null`, `{"order_version":1,"base_amount":1,"attempt_id":"x","payment_method":"CASH","payment_method":"QRIS"}`,
		`{"order_version":1,"base_amount":1,"attempt_id":"x","PAYMENT_METHOD":"CASH"}`,
		`{"order_version":1,"base_amount":1,"attempt_id":"x","payment_method":"QRIS","user_id":"other"}`,
		`{"order_version":1.5,"base_amount":1,"attempt_id":"x","payment_method":"CASH"}`,
		`{"order_version":1,"base_amount":1,"attempt_id":"x","payment_method":"CASH"} {}`,
	} {
		var in paymentReplacement
		if decodePaymentBody(httptest.NewRecorder(), httptest.NewRequest("POST", "/", strings.NewReader(raw)), &in) {
			t.Errorf("accepted ambiguous replacement: %s", raw)
		}
	}
	o := paymentOrder{ID: newUUIDv4(), User: newUUIDv4(), Code: "ORD-1", Service: "RIDE_MOTOR", Method: "QRIS", Status: "CREATED", Paid: "PENDING", Intent: newUUIDv4(), Digest: strings.Repeat("a", 32), Version: 1, Base: 10000, Unassigned: true}
	a := expiredPaymentFixture(o)
	in := paymentReplacement{Version: o.Version, Base: o.Base, Attempt: a.ID, Method: "CASH"}
	if !in.matches(o, a) {
		t.Fatal("valid expired Ride rejected")
	}
	for _, change := range []func(*paymentOrder){
		func(o *paymentOrder) { o.Unassigned = false }, func(o *paymentOrder) { o.Intent = "" },
		func(o *paymentOrder) { o.Digest = "" }, func(o *paymentOrder) { o.Discount = 1 },
		func(o *paymentOrder) { o.Paid = "PAID" }, func(o *paymentOrder) { o.Status = "CANCELLED" },
		func(o *paymentOrder) { o.Method = "CASH" }, func(o *paymentOrder) { o.User = "another" },
	} {
		bad := o
		change(&bad)
		if in.matches(bad, a) {
			t.Error("ineligible or changed order accepted")
		}
	}
	for _, change := range []func(*paygAttempt){
		func(a *paygAttempt) { a.Now = a.Expires.Add(-time.Second) }, func(a *paygAttempt) { a.ID = "other" },
		func(a *paygAttempt) { a.Status = "RECEIVED" }, func(a *paygAttempt) { a.Status = "REVIEW" },
		func(a *paygAttempt) { a.Status = "PENDING" }, func(a *paygAttempt) { a.Version++ },
		func(a *paygAttempt) { a.Environment = "test" }, func(a *paygAttempt) { a.Payable++ },
		func(a *paygAttempt) { a.AcceptedEvent = "e" }, func(a *paygAttempt) { a.Status, a.Replacement = "CLOSED", "QRIS" },
	} {
		bad := a
		change(&bad)
		if in.matches(o, bad) {
			t.Error("unverified instrument accepted")
		}
	}
	o.Service, a.Service = "FLEX_FOOD", "FLEX_FOOD"
	if in.matches(o, a) {
		t.Fatal("Food CASH enabled")
	}
	in.Method = "QRIS"
	if !in.matches(o, a) {
		t.Fatal("Food QRIS replacement disabled")
	}
	s := &Server{db: new(sql.DB), paygWebhookSecret: newUUIDv4()}
	for _, env := range []struct{ name, enabled string }{{"production", "1"}, {"qa", "0"}, {"dev", "1"}} {
		t.Setenv("APP_ENV", env.name)
		t.Setenv("RIDEON_STAGE3_QA", env.enabled)
		w := httptest.NewRecorder()
		s.handlePaymentReplacement(w, httptest.NewRequest("POST", "/", nil), o.ID)
		if w.Code != 503 || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("replacement enabled outside QA policy")
		}
	}
}

func expiredPaymentFixture(o paymentOrder) paygAttempt {
	now := time.Now().UTC().Truncate(time.Microsecond)
	return paygAttempt{ID: newUUIDv4(), Reference: newUUIDv4(), Order: o.ID, User: o.User, Code: o.Code, Service: o.Service,
		Version: o.Version, Base: o.Base, Method: "QRIS", Environment: "qa", Status: "EXPIRED", Now: now,
		Expires: now.Add(-time.Minute), Unique: 3, Payable: o.Base + 3}
}

type replacementQA struct {
	*orderQA
	buyer                 string
	o                     paymentOrder
	mu                    sync.Mutex
	head                  paygAttempt
	proof                 map[string]paygReceipt
	lose, offline, cancel bool
}

func newReplacementQA(t *testing.T) *replacementQA {
	t.Helper()
	q := stage3PromoAPI(t, newUUIDv4())
	t.Setenv("RIDEON_STAGE3_QA", "1")
	q.paygWebhookSecret = newUUIDv4()
	f := &replacementQA{orderQA: q, proof: make(map[string]paygReceipt)}
	gw := httptest.NewServer(http.HandlerFunc(f.gateway))
	t.Cleanup(gw.Close)
	q.paygBaseURL = gw.URL
	_, f.buyer = q.user("CUSTOMER")
	body := rideRequest()
	body["payment_method"] = "QRIS"
	res := q.fixtureOrder(f.buyer, body)
	if res.code != 201 {
		t.Fatal("create QRIS Ride", res)
	}
	o, err := readPaymentOrder(context.Background(), q.db, res.m["id"].(string), false)
	if err != nil {
		t.Fatal(err)
	}
	f.mu.Lock()
	f.o, f.head = o, expiredPaymentFixture(o)
	f.mu.Unlock()
	return f
}

func (f *replacementQA) gateway(w http.ResponseWriter, r *http.Request) {
	if r.Header.Get("X-PayG-Secret") != f.paygWebhookSecret {
		w.WriteHeader(401)
		return
	}
	w.Header().Set("X-RideOn-Payment-Contract", "order-simulator-v1")
	if r.URL.Path == "/pay/internal/order-ready" {
		writeJSON(w, 200, map[string]any{"environment": "qa", "ready": true})
		return
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	path := "/pay/internal/orders/" + f.o.ID + "/payment"
	switch {
	case r.Method == "GET" && r.URL.Path == path && r.URL.Query().Get("user_id") == f.o.User:
		if f.offline && f.head.Status == "CLOSED" {
			w.WriteHeader(503)
			return
		}
		writeJSON(w, 200, f.head)
	case r.Method == "POST" && r.URL.Path == path+"-replacement":
		var body map[string]any
		if json.NewDecoder(r.Body).Decode(&body) != nil || len(body) != 9 || body["order_version"] != float64(f.o.Version) || body["attempt_id"] != f.head.ID ||
			body["order_code"] != f.o.Code || body["service_type"] != f.o.Service || body["base_amount"] != float64(f.o.Base) || body["user_id"] != f.o.User || body["purpose"] != "ORDER_PAYMENT" || body["environment"] != "qa" {
			f.t.Error("different PayG closure intent")
			w.WriteHeader(409)
			return
		}
		// stage3PromoAPI has a one-connection pool. A transaction held over
		// HTTP would prevent this query from completing.
		ctx, stop := context.WithTimeout(r.Context(), time.Second)
		defer stop()
		var recorded bool
		if err := f.db.QueryRowContext(ctx, `SELECT payment_method=? AND attempt_id=? FROM order_payment_replacements WHERE order_id=? AND order_version=?`, body["payment_method"], f.head.ID, f.o.ID, f.o.Version).Scan(&recorded); err != nil || !recorded {
			f.t.Error("missing committed decision or API lock held over HTTP", err)
			w.WriteHeader(409)
			return
		}
		if f.cancel {
			if _, err := f.db.ExecContext(ctx, `UPDATE orders SET status='CANCELLED',order_version=order_version+1 WHERE id=?`, f.o.ID); err != nil {
				f.t.Error(err)
			}
		}
		f.head.Status, f.head.Replacement = "CLOSED", body["payment_method"].(string)
		if f.lose {
			w.WriteHeader(503)
			return
		}
		writeJSON(w, 200, f.head)
	case r.Method == "POST" && r.URL.Path == "/pay/qris/generate":
		var body map[string]any
		if json.NewDecoder(r.Body).Decode(&body) != nil || body["order_version"] != float64(2) || f.head.Status != "CLOSED" || f.head.Replacement != "QRIS" {
			w.WriteHeader(409)
			return
		}
		f.head.ID, f.head.Reference, f.head.Version = newUUIDv4(), newUUIDv4(), 2
		f.head.Status, f.head.Replacement, f.head.Expires = "PENDING", "", f.head.Now.Add(time.Minute)
		f.head.Unique, f.head.Payable = 4, f.o.Base+4
		writeJSON(w, 201, f.head)
	case r.Method == "GET" && strings.HasPrefix(r.URL.Path, "/pay/internal/order-events/"):

		if proof, ok := f.proof[strings.TrimPrefix(r.URL.Path, "/pay/internal/order-events/")]; ok {
			writeJSON(w, 200, proof)
			return
		}
		w.WriteHeader(404)
	default:
		w.WriteHeader(404)
	}
}

func (f *replacementQA) replace(token string, in paymentReplacement) qaResult {
	raw, _ := json.Marshal(in)
	r := httptest.NewRequest(http.MethodPost, "/v1/orders/"+f.o.ID+"/payment-replacement", bytes.NewReader(raw))
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	f.handlePaymentReplacement(w, r, f.o.ID)
	var response map[string]any
	json.Unmarshal(w.Body.Bytes(), &response)
	return qaResult{w.Code, response}
}

func (f *replacementQA) payment(body any, want string) {
	f.t.Helper()
	res := f.call(f.buyer, "/"+f.o.ID+"/payment", body)
	p, ok := res.m["payment"].(map[string]any)
	if res.code != 200 || !ok || p["status"] != want {
		f.t.Fatalf("want %s, got %v", want, res)
	}
}

func (f *replacementQA) receipt(disposition string) paymentEvent {
	f.mu.Lock()
	defer f.mu.Unlock()
	a := f.head
	id := newUUIDv4()
	if disposition == "ACCEPTED" {
		f.head.AcceptedEvent = id
	}
	f.proof[id] = paygReceipt{Event: id, Attempt: a, Amount: a.Payable, At: a.Now, Disposition: disposition}
	return paymentEvent{Event: id, Order: a.Order, User: a.User, Reference: a.Reference, Attempt: a.ID, Version: a.Version, Amount: a.Payable, Environment: "qa", Purpose: "ORDER_PAYMENT"}
}

func TestStage3PaymentReplacementRecovery(t *testing.T) {
	f := newReplacementQA(t)
	id := f.o.ID
	in := paymentReplacement{Version: 1, Base: f.o.Base, Attempt: f.head.ID, Method: "QRIS"}
	f.mu.Lock()
	f.lose, f.offline = true, true
	f.mu.Unlock()
	if res := f.replace(f.buyer, in); res.code != 503 {
		t.Fatal("unknown closure reported success", res)
	}
	promoCheck(t, f.db, `SELECT order_version=1 AND status='CREATED' AND payment_status='PENDING' FROM orders WHERE id=?`, id)
	late := f.receipt("REVIEW")
	if code, d := f.processPaymentEvent(context.Background(), late); code != 200 || d != "REVIEW" {
		t.Fatal("late receipt bypassed review", code, d)
	}
	f.mu.Lock()
	f.offline = false
	f.mu.Unlock()
	f.payment(nil, "UNKNOWN")
	f.payment(nil, "NOT_AVAILABLE")
	if res := f.replace(f.buyer, in); res.code != 200 || len(res.m) != 4 || res.m["order_id"] != id || res.m["order_version"] != float64(2) || res.m["status"] != "CREATED" || res.m["payment_method"] != "QRIS" {
		t.Fatal("recovery/replay", res)
	}
	promoCheck(t, f.db, `SELECT order_version=2 AND payment_status='PENDING' AND idempotency_key=? AND request_hash=? FROM orders WHERE id=?`, f.o.Intent, f.o.Digest, id)
	promoCheck(t, f.db, `SELECT COUNT(*)=1 FROM order_refund_cases WHERE payment_event_id=?`, late.Event)
	if res := f.call(f.buyer, "/"+id+"/payment", map[string]any{"base_amount": in.Base, "order_version": 1, "idempotency_key": newUUIDv4()}); res.code != 409 {
		t.Fatal("stale bill can still prepare an attempt")
	}
	f.payment(map[string]any{"base_amount": in.Base, "order_version": 2, "idempotency_key": newUUIDv4()}, "PENDING")
	for _, status := range []string{"PAID", "RECEIVED"} {
		f.mu.Lock()
		f.head.Status = status
		f.mu.Unlock()
		f.payment(nil, "UNKNOWN")
	}
	promoCheck(t, f.db, `SELECT order_version=2 AND payment_status='PENDING' FROM orders WHERE id=?`, id)
	accepted := f.receipt("ACCEPTED")
	f.payment(nil, "UNKNOWN")
	f.payment(nil, "PAID")
	if code, d := f.processPaymentEvent(context.Background(), accepted); code != 200 || d != "APPLIED" {
		t.Fatal("outbox replay after polling", code, d)
	}
	promoCheck(t, f.db, `SELECT order_version=3 AND status='SEARCHING_DRIVER' AND payment_status='PAID' FROM orders WHERE id=?`, id)
	promoCheck(t, f.db, `SELECT COUNT(*)=2 AND SUM(disposition='APPLIED')=1 FROM order_payment_inbox WHERE order_id=?`, id)
}

func TestStage3PaymentReplacementCash(t *testing.T) {
	f := newReplacementQA(t)
	in := paymentReplacement{Version: 1, Base: f.o.Base, Attempt: f.head.ID, Method: "CASH"}
	f.mu.Lock()
	f.lose = true
	f.mu.Unlock()
	call := func() qaResult { return f.replace(f.buyer, in) }
	x, y := raceOrders(call, call)
	for _, res := range []qaResult{x, y, call()} {
		if res.code != 200 || res.m["order_id"] != f.o.ID || res.m["order_version"] != float64(2) || res.m["payment_method"] != "CASH" || res.m["status"] != "SEARCHING_DRIVER" {
			t.Fatal("CASH retry did not converge", res)
		}
	}
	promoCheck(t, f.db, `SELECT payment_method='CASH' AND payment_status='UNPAID' AND order_version=2 AND driver_id IS NULL AND offer_expires_at>NOW() AND idempotency_key=? AND request_hash=? FROM orders WHERE id=?`, f.o.Intent, f.o.Digest, f.o.ID)
	promoCheck(t, f.db, `SELECT COUNT(*)=1 AND COUNT(applied_at)=1 FROM order_payment_replacements WHERE order_id=?`, f.o.ID)
	in.Method = "QRIS"
	if call().code != 409 {
		t.Fatal("changed choice replayed")
	}
	f.payment(nil, "ENDED")
}

func TestStage3PaymentReplacementContested(t *testing.T) {
	f := newReplacementQA(t)
	qr := paymentReplacement{Version: 1, Base: f.o.Base, Attempt: f.head.ID, Method: "QRIS"}
	cash := qr
	cash.Method = "CASH"
	x, y := raceOrders(func() qaResult { return f.replace(f.buyer, qr) }, func() qaResult { return f.replace(f.buyer, cash) })
	if x.code != 200 || y.code != 409 {
		t.Fatal("conflicting methods did not produce exactly one decision", x, y)
	}
	promoCheck(t, f.db, `SELECT o.order_version=2 AND o.payment_method=? AND r.payment_method=o.payment_method AND r.applied_at IS NOT NULL
		FROM orders o JOIN order_payment_replacements r ON r.order_id=o.id AND r.order_version=1 WHERE o.id=?`, x.m["payment_method"], f.o.ID)
}

func TestStage3PaymentReplacementGuards(t *testing.T) {
	f := newReplacementQA(t)
	id := f.o.ID
	_, other := f.user("CUSTOMER")
	_, admin := f.user("ADMIN")
	in := paymentReplacement{Version: 1, Base: f.o.Base, Attempt: f.head.ID, Method: "CASH"}
	if f.replace("", in).code != 401 || f.replace(other, in).code != 403 || f.replace(admin, in).code != 403 {
		t.Fatal("customer/owner check")
	}
	for _, change := range []func(*paymentReplacement){func(i *paymentReplacement) { i.Base++ }, func(i *paymentReplacement) { i.Version++ }, func(i *paymentReplacement) { i.Attempt = newUUIDv4() }} {
		bad := in
		change(&bad)
		if f.replace(f.buyer, bad).code != 409 {
			t.Fatal("wrong bill accepted")
		}
	}
	for _, field := range []string{"request_hash=NULL", "idempotency_key=NULL", "driver_snapshot_id='assigned'", "discount_amount=1", "payment_status='PAID'"} {
		f.exec(`UPDATE orders SET `+field+` WHERE id=?`, id)
		if f.replace(f.buyer, in).code != 409 {
			t.Fatal("invalid order accepted", field)
		}
		if field == "payment_status='PAID'" {
			f.payment(nil, "UNKNOWN")
		}
		f.exec(`UPDATE orders SET request_hash=?,idempotency_key=?,driver_snapshot_id=NULL,discount_amount=0,payment_status='PENDING' WHERE id=?`, f.o.Digest, f.o.Intent, id)
	}
	legacy := newUUIDv4()
	f.exec(`INSERT INTO qris_transactions(id,reference_id,purpose,order_id,user_id,amount,qris_payload,status,expires_at) VALUES(?,?,'ORDER_PAYMENT',?,?,10000,'synthetic','EXPIRED',NOW())`, legacy, legacy, id, f.o.User)
	if f.replace(f.buyer, in).code != 409 {
		t.Fatal("legacy payment replaced")
	}
	f.exec(`DELETE FROM qris_transactions WHERE id=?`, legacy)
	promoCheck(t, f.db, `SELECT COUNT(*)=0 FROM order_payment_replacements WHERE order_id=?`, id)
	f.mu.Lock()
	f.cancel = true
	f.mu.Unlock()
	if f.replace(f.buyer, in).code != 409 {
		t.Fatal("cancellation lost while awaiting PayG")
	}
	promoCheck(t, f.db, `SELECT status='CANCELLED' AND payment_method='QRIS' AND order_version=2 AND offer_expires_at IS NULL FROM orders WHERE id=?`, id)
}
