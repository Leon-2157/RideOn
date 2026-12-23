package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"
)

func refundAdminRequest(q *orderQA, token, order, event string, body any) qaResult {
	var r *http.Request
	w := httptest.NewRecorder()
	path := "/v1/admin/order-financial/" + order
	if event == "" {
		r = httptest.NewRequest("GET", path, nil)
	} else {
		raw, _ := json.Marshal(body)
		r = httptest.NewRequest("POST", path+"/simulate-refund/"+event, bytes.NewReader(raw))
		r.SetPathValue("event", event)
	}
	r.SetPathValue("id", order)
	r.Header.Set("Authorization", "Bearer "+token)
	if event == "" {
		q.requireAdmin(func(w http.ResponseWriter, r *http.Request) { q.handleOrderFinancial(w, r, order, true) })(w, r)
	} else {
		q.requireAdmin(q.simulateOrderRefund)(w, r)
	}
	var result map[string]any
	_ = json.Unmarshal(w.Body.Bytes(), &result)
	return qaResult{w.Code, result}
}

func TestStage3PaymentRefundParts(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	t.Setenv("RIDEON_STAGE3_QA", "1")
	if err := ensureSettlementSchema(q.db); err != nil {
		t.Fatal(err)
	}
	buyerID, buyer := q.user("CUSTOMER")
	adminID, admin := q.user("ADMIN")
	_, otherAdmin := q.user("ADMIN")
	staleID, stale := q.user("ADMIN")
	q.exec(`UPDATE users SET session_version=session_version+1 WHERE id=?`, staleID)
	order := c10Order(q, buyerID, "FLEX_FOOD", "CANCELLED", "QRIS", "PAID", 10000)
	otherOrder := c10Order(q, buyerID, "RIDE_MOTOR", "CANCELLED", "QRIS", "PAID", 10000)
	addEvent := func(order, event, disposition string) {
		q.exec(`INSERT INTO order_payment_inbox(event_id,order_id,attempt_id,reference_id,user_id,order_version,environment,
			base_amount,payable_amount,received_amount,received_at,disposition,reason) VALUES(?,?,?,?,?,1,'qa',10000,10003,10003,UTC_TIMESTAMP(6),?,'QA')`,
			event, order, newUUIDv4(), newUUIDv4(), buyerID, disposition)
		q.exec(`INSERT INTO order_refund_cases(payment_event_id,order_id,reason) VALUES(?,?,'ORDER_CANCELLED')`, event, order)
	}
	event, legacy := newUUIDv4(), newUUIDv4()
	addEvent(order, event, "APPLIED")
	first, last, rival := newUUIDv4(), newUUIDv4(), newUUIDv4()
	ref1, ref2, fullRef := newUUIDv4(), newUUIDv4(), newUUIDv4()
	at := time.Now().UTC().Truncate(time.Microsecond)
	q.paygWebhookSecret = newUUIDv4()
	var calls atomic.Int32
	gateway := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "POST" || r.Header.Get("X-PayG-Secret") != q.paygWebhookSecret {
			w.WriteHeader(401)
			return
		}
		w.Header().Set("X-RideOn-Payment-Contract", "order-simulator-v1")
		var request map[string]any
		if json.NewDecoder(r.Body).Decode(&request) != nil || request == nil {
			w.WriteHeader(400)
			return
		}
		n := calls.Add(1)
		proof := refundEvidence{Event: event, Confirmed: at, Environment: "qa", State: "SUCCESS_SIMULATED"}
		switch r.URL.Path {
		case "/pay/internal/simulated-refund/" + legacy:
			if len(request) != 0 {
				w.WriteHeader(400)
				return
			}
			proof.Event, proof.ID, proof.Amount = legacy, fullRef, 10003
		case "/pay/internal/simulated-refund/" + event:
			proof.Key, _ = request["idempotency_key"].(string)
			proof.Received = 10003
			switch proof.Key {
			case first:
				proof.ID, proof.Amount, proof.Cumulative = ref1, 4000, 4000
				if n == 1 {
					w.WriteHeader(503) // Lost result; retry must reuse this identity.
					return
				}
				if n == 2 {
					proof.Key = rival // A valid-looking proof for a different intent.
				}
			case last, rival:
				proof.ID, proof.Amount, proof.Cumulative = ref2, 6003, 10003
			default:
				w.WriteHeader(409)
				return
			}
			if len(request) != 2 || request["amount"] != float64(proof.Amount) {
				w.WriteHeader(400)
				return
			}
		default:
			w.WriteHeader(404)
			return
		}
		writeJSON(w, 200, proof)
	}))
	defer gateway.Close()
	q.paygBaseURL = gateway.URL
	q.db.SetMaxOpenConns(6)
	part := func(key string, amount int) map[string]any {
		return map[string]any{"confirmation": "SIMULATE_PARTIAL_REFUND", "amount": amount, "idempotency_key": key}
	}
	full := map[string]any{"confirmation": "SIMULATE_FULL_REFUND"}
	apply := func(body any) qaResult { return refundAdminRequest(q, admin, order, event, body) }
	start := func() qaResult { return apply(part(first, 4000)) }
	trace := func() qaResult { return refundAdminRequest(q, admin, order, "", nil) }
	checkStatus := func(status string, reviews int) {
		t.Helper()
		got := q.call(buyer, "/"+order, nil)
		if got.code != 200 || got.m["refund_status"] != status || got.m["payment_status"] != "PAID" || got.m["status"] != "CANCELLED" {
			t.Fatalf("receipt: HTTP %d, refund=%v, want %s", got.code, got.m["refund_status"], status)
		}
		financial := q.call(buyer, "/"+order+"/financial", nil)
		if financial.code != 200 || financial.m["refund_review_count"] != float64(reviews) || financial.m["refund_parts"] != nil || financial.m["refund_cases"] != nil {
			t.Fatal("customer summary or audit isolation", financial)
		}
	}
	for _, tok := range []string{buyer, stale} {
		if refundAdminRequest(q, tok, order, event, part(first, 4000)).code != 403 || refundAdminRequest(q, tok, order, "", nil).code != 403 {
			t.Fatal("non-admin or stale session reached refund or audit")
		}
	}
	if refundAdminRequest(q, admin, otherOrder, event, part(first, 4000)).code != 409 || apply(part(first, 10003)).code != 409 || apply(part(first, 10004)).code != 409 || calls.Load() != 0 {
		t.Fatal("wrong order or invalid initial amount reached simulator")
	}
	checkStatus("REVIEW", 1)
	if start().code != 503 || apply(part(last, 1)).code != 409 || apply(full).code != 409 || apply(part(first, 3999)).code != 409 ||
		refundAdminRequest(q, otherAdmin, order, event, part(first, 4000)).code != 409 || calls.Load() != 1 {
		t.Fatal("unknown reservation could be replaced")
	}
	if start().code != 503 {
		t.Fatal("wrong proof key accepted")
	}
	checkStatus("UNKNOWN", 1)
	promoCheck(t, q.db, `SELECT requested_by=? AND amount=4000 AND attempt_count=2 AND state='UNKNOWN' AND simulator_reference IS NULL AND confirmed_at IS NULL FROM order_refund_parts WHERE idempotency_key=?`, adminID, first)
	a, b := raceOrders(start, start)
	for _, result := range []qaResult{a, b} {
		if result.code != 200 || result.m["reference"] != ref1 || result.m["state"] != "PARTIAL_SIMULATED" || result.m["remaining_amount"] != float64(6003) || result.m["simulated"] != true {
			t.Fatal("partial retry did not converge", result)
		}
	}
	checkStatus("PARTIAL_SIMULATED", 1)
	before := calls.Load()
	if apply(full).code != 409 || apply(part(first, 2000)).code != 409 || apply(part(last, 6004)).code != 409 || calls.Load() != before {
		t.Fatal("full/partial mixing, changed key payload or cumulative overrun")
	}
	// A case label cannot turn an incomplete sum into a full refund on old reads.
	q.exec(`UPDATE order_refund_cases SET state='SUCCESS_SIMULATED' WHERE payment_event_id=?`, event)
	checkStatus("UNKNOWN", 1)
	q.exec(`UPDATE order_refund_cases SET state='PARTIAL_SIMULATED' WHERE payment_event_id=?`, event)
	a, b = raceOrders(func() qaResult { return apply(part(last, 6003)) }, func() qaResult { return apply(part(rival, 6003)) })
	if a.code != 200 || b.code != 409 || a.m["state"] != "SUCCESS_SIMULATED" || a.m["cumulative_amount"] != float64(10003) || a.m["remaining_amount"] != float64(0) || a.m["reference"] != ref2 {
		t.Fatal("last remainder race", a, b)
	}
	if replay := start(); replay.code != 200 || replay.m["reference"] != ref1 || replay.m["remaining_amount"] != float64(6003) || calls.Load() != before+1 {
		t.Fatal("replay advanced or called gateway", replay)
	}
	if apply(full).code != 409 || apply(part(newUUIDv4(), 1)).code != 409 {
		t.Fatal("cap not final")
	}
	// The first request may still have a reply in flight after its retry and the final part.
	old := refundOperation{Event: event, Key: first, Actor: adminID, Amount: 4000, Received: 10003, Attempt: 1}
	for _, late := range []*refundEvidence{nil, {Event: event, ID: ref1, Confirmed: at, Key: first, Amount: 4000, Cumulative: 4000, Received: 10003, Environment: "qa", State: "SUCCESS_SIMULATED"}} {
		if err := old.finish(context.Background(), q.db, late); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("RIDEON_STAGE3_QA", "0")
	checkStatus("SUCCESS_SIMULATED", 0)
	if start().code != 503 {
		t.Fatal("disabled simulator accepted a write")
	}
	t.Setenv("RIDEON_STAGE3_QA", "1")
	promoCheck(t, q.db, `SELECT COUNT(*)=2 AND COUNT(DISTINCT simulator_reference)=2 AND COUNT(confirmed_at)=2 AND SUM(amount)=10003 AND MIN(requested_by)=? FROM order_refund_parts WHERE payment_event_id=?`, adminID, event)
	promoCheck(t, q.db, `SELECT COUNT(*)=0 FROM order_refund_operations WHERE payment_event_id=?`, event)
	got := trace()
	parts, ok := got.m["refund_parts"].([]any)
	if got.code != 200 || !ok || len(parts) != 2 {
		t.Fatal("admin audit missing", got.code)
	}
	for _, row := range parts {
		op := row.(map[string]any)
		if op["requested_by"] != adminID || op["reason"] != "ORDER_CANCELLED" || op["attempt_count"] == nil || op["requested_at"] == nil || op["simulator_reference"] == nil || op["confirmed_at"] == nil {
			t.Fatal("incomplete audit", op)
		}
	}
	addEvent(order, legacy, "REVIEW")
	checkStatus("REVIEW", 1)
	if refundAdminRequest(q, admin, order, legacy, part(first, 4000)).code != 409 {
		t.Fatal("key reused on different event")
	}
	for range 2 {
		legacyResult := refundAdminRequest(q, admin, order, legacy, full)
		if legacyResult.code != 200 || legacyResult.m["reference"] != fullRef || legacyResult.m["amount"] != float64(10003) || len(legacyResult.m) != 4 {
			t.Fatal("legacy full replay", legacyResult)
		}
	}
	if refundAdminRequest(q, admin, order, legacy, part(newUUIDv4(), 1)).code != 409 || calls.Load() != before+2 {
		t.Fatal("legacy event received a second operation")
	}
	checkStatus("SUCCESS_SIMULATED", 0)
	promoCheck(t, q.db, `SELECT COUNT(*)=1 AND MIN(requested_by)=? AND MIN(amount)=10003 FROM order_refund_operations WHERE payment_event_id=?`, adminID, legacy)
	promoCheck(t, q.db, `SELECT NOT EXISTS(SELECT 1 FROM order_settlement_posts WHERE order_id=?) AND NOT EXISTS(SELECT 1 FROM wallet_transactions WHERE reference_id=?)`, order, order)

	extra := newUUIDv4()
	addEvent(otherOrder, extra, "REVIEW")
	q.exec(`INSERT INTO order_refund_operations(payment_event_id,requested_by,amount,simulator_reference,confirmed_at) VALUES(?,?,10003,?,UTC_TIMESTAMP(6))`, extra, adminID, newUUIDv4())
	q.exec(`UPDATE order_refund_cases SET state='SUCCESS_SIMULATED' WHERE payment_event_id=?`, extra)
	if receipt := q.call(buyer, "/"+otherOrder, nil); receipt.code != 200 || receipt.m["refund_status"] != "UNKNOWN" {
		t.Fatal("refund of a separate review event was presented as refund of a legacy paid order")
	}
}

func TestStage3PaymentCashReceiptGuards(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	t.Setenv("RIDEON_STAGE3_QA", "1")
	buyer, _ := q.user("CUSTOMER")
	user, driver := q.user("DRIVER")
	did := newUUIDv4()
	q.exec(`INSERT INTO drivers(id,user_id,vehicle_type,vehicle_plate,vehicle_brand) VALUES(?,?,'MOTOR',?,'QA')`, did, user, did[:12])
	// The single-connection fixture shadows wallets, never removing the shared QA wallet.
	q.exec(`CREATE TEMPORARY TABLE wallets (id VARCHAR(36),owner_type VARCHAR(16),owner_id VARCHAR(36)) ENGINE=InnoDB`)
	q.exec(`INSERT INTO wallets VALUES(?,'PLATFORM','stage2-qa')`, newUUIDv4())
	makeOrder := func(service string, total, discount int) string {
		id := c10Order(q, buyer, service, "DELIVERED", "CASH", "UNPAID", total)
		q.exec(`UPDATE orders SET driver_id=?,idempotency_key=?,discount_amount=? WHERE id=?`, did, newUUIDv4(), discount, id)
		return id
	}
	confirm := func(id string, amount int) int {
		return q.call(driver, "/"+id+"/cash-confirmation", map[string]any{"order_version": 1, "received_amount": amount}).code
	}
	noReceipt := func(id string) {
		promoCheck(t, q.db, `SELECT payment_status='UNPAID' AND order_version=1 AND NOT EXISTS(SELECT 1 FROM order_cash_receipts WHERE order_id=?) FROM orders WHERE id=?`, id, id)
	}
	ride := makeOrder("RIDE_MOTOR", 10000, 0)
	if confirm(ride, 10000) != 503 {
		t.Fatal("missing stage3 platform wallet accepted")
	}
	noReceipt(ride)
	walletID := newUUIDv4()
	q.exec(`INSERT INTO wallets VALUES(?,'PLATFORM','stage3-qa')`, walletID)
	for _, id := range []string{makeOrder("FLEX_FOOD", 10000, 0), makeOrder("RIDE_MOTOR", 10000, 500), makeOrder("RIDE_MOTOR", 0, 0), makeOrder("FLEX_SEND", 10000, 0)} {
		if confirm(id, 10000) != 409 {
			t.Fatal("unsupported cash receipt accepted")
		}
		noReceipt(id)
	}
	if confirm(ride, 10000) != 200 {
		t.Fatal("eligible receipt rejected")
	}
	q.exec(`UPDATE wallets SET owner_id='unavailable' WHERE id=? AND owner_id='stage3-qa'`, walletID)
	q.exec(`UPDATE orders SET discount_amount=500 WHERE id=?`, ride)
	if confirm(ride, 10000) != 200 || confirm(ride, 9999) != 409 {
		t.Fatal("receipt replay re-evaluated new-write policy or ignored changed amount")
	}
	promoCheck(t, q.db, `SELECT COUNT(*)=1 AND SUM(amount)=10000 FROM order_cash_receipts WHERE order_id=?`, ride)
}
