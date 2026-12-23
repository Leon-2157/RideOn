package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"sync"
	"testing"
)

func TestStage3PayGReplacementContract(t *testing.T) {
	s := &Server{environment: "qa", webhookSecret: newUUIDv4(), simulatorSecret: newUUIDv4()}
	h := s.orderRoutes()
	for _, tc := range []struct {
		secret string
		want   int
	}{{"", 401}, {s.simulatorSecret, 401}, {s.webhookSecret, 503}} {
		r := httptest.NewRequest(http.MethodGet, "/pay/internal/order-ready", nil)
		r.Header.Set("X-PayG-Secret", tc.secret)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		var reply map[string]any
		if w.Code != tc.want || json.Unmarshal(w.Body.Bytes(), &reply) != nil || reply["ready"] != nil {
			t.Fatalf("readiness with missing auth or DB: %d %v", w.Code, reply)
		}
	}
	path := "/pay/internal/orders/o/payment-replacement"
	if post(h, path, s.simulatorSecret, `{}`).Code != 401 {
		t.Fatal("event simulator credential authorized a replacement")
	}
	in := orderReplacement{Purpose: "ORDER_PAYMENT", Environment: "qa", UserID: "user", Code: "ORD-1", Service: "RIDE_MOTOR", Version: 1, Base: 10000, AttemptID: newUUIDv4(), Method: "CASH"}
	if !in.valid() {
		t.Fatal("Ride CASH not supported")
	}
	for _, change := range []func(*orderReplacement){
		func(i *orderReplacement) { i.Service = "FLEX_FOOD" }, func(i *orderReplacement) { i.Service = "FLEX_SEND" },
		func(i *orderReplacement) { i.Code = "" }, func(i *orderReplacement) { i.Purpose = "DRIVER_TOPUP" },
		func(i *orderReplacement) { i.Version = 0 }, func(i *orderReplacement) { i.Base = -1 },
		func(i *orderReplacement) { i.Method = "cash" }, func(i *orderReplacement) { i.Environment = "test" },
		func(i *orderReplacement) { i.AttemptID = " " }, func(i *orderReplacement) { i.UserID = "" },
	} {
		bad := in
		change(&bad)
		raw, _ := json.Marshal(bad)
		if w := post(h, path, s.webhookSecret, string(raw)); w.Code != 400 {
			t.Fatalf("invalid replacement: got %d", w.Code)
		}
	}
	in.Method, in.Service = "QRIS", "FLEX_FOOD"
	if !in.valid() {
		t.Fatal("Food QRIS retry not supported")
	}
	s.environment = "production"
	if post(h, path, s.webhookSecret, `{}`).Code != 401 {
		t.Fatal("replacement enabled outside simulator environment")
	}
}

func TestStage3PayGReplacementClosure(t *testing.T) {
	if os.Getenv("RIDEON_STAGE3_SOCKET") != "1" || os.Getenv("RIDEON_STAGE3_SCHEMA") != "payg_order_qa" || os.Getenv("APP_ENV") != "qa" {
		t.Skip("isolated PayG QA only")
	}
	db, err := openOrderDB("root@unix(/var/run/mysqld/mysqld.sock)/payg_order_qa", "qa")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Close() })
	var isolated bool
	if err = db.QueryRow(`SELECT @@skip_networking=1 AND @@hostname='rideon-stage3' AND COUNT(*)=1 AND MIN(BINARY marker)=BINARY 'synthetic-stage3-541aa8f' FROM stage3_qa_marker`).Scan(&isolated); err != nil || !isolated {
		t.Fatal("unexpected PayG QA identity")
	}
	s := &Server{db: db, environment: "qa", expireMinutes: 15, webhookSecret: newUUIDv4(), simulatorSecret: newUUIDv4()}
	h := s.orderRoutes()
	get := func(path string, dst any) {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, path, nil)
		r.Header.Set("X-PayG-Secret", s.webhookSecret)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != 200 || w.Header().Get("X-RideOn-Payment-Contract") != "order-simulator-v1" || w.Header().Get("Cache-Control") != "no-store" || json.Unmarshal(w.Body.Bytes(), dst) != nil {
			t.Fatalf("%s: HTTP %d", path, w.Code)
		}
	}
	var ready map[string]any
	get("/pay/internal/order-ready", &ready)
	if len(ready) != 2 || ready["ready"] != true || ready["environment"] != "qa" {
		t.Fatal("readiness contract", ready)
	}
	ctx := context.Background()
	makeAttempt := func() (orderIntent, orderAttempt, orderReplacement) {
		t.Helper()
		i := orderIntent{Purpose: "ORDER_PAYMENT", OrderID: newUUIDv4(), UserID: newUUIDv4(), Code: "ORD-QA", Service: "RIDE_MOTOR", Version: 1, Base: 10000, Key: newUUIDv4()}
		a, created, err := s.prepareOrder(ctx, i)
		if err != nil || !created {
			t.Fatal("initial bill", err)
		}
		t.Cleanup(func() {
			for _, q := range []string{
				`DELETE FROM payg_order_events WHERE attempt_id IN (SELECT id FROM payg_order_attempts WHERE order_id=?)`,
				`DELETE FROM payg_order_replacements WHERE attempt_id IN (SELECT id FROM payg_order_attempts WHERE order_id=?)`,
				`DELETE FROM payg_order_attempts WHERE order_id=?`, `DELETE FROM payg_order_heads WHERE order_id=?`,
			} {
				if _, err := db.Exec(q, i.OrderID); err != nil {
					t.Error(err)
				}
			}
		})
		return i, a, orderReplacement{Purpose: i.Purpose, Environment: "qa", UserID: i.UserID, Code: i.Code, Service: i.Service, Version: i.Version, Base: i.Base, AttemptID: a.ID, Method: "QRIS"}
	}
	expire := func(id string) {
		t.Helper()
		if _, err := db.Exec(`UPDATE payg_order_attempts SET expires_at=UTC_TIMESTAMP(6)-INTERVAL 1 SECOND WHERE id=?`, id); err != nil {
			t.Fatal(err)
		}
	}
	i, a, in := makeAttempt()
	path := "/pay/internal/orders/" + i.OrderID + "/payment-replacement"
	closeBill := func(r orderReplacement) int {
		raw, _ := json.Marshal(r)
		return post(h, path, s.webhookSecret, string(raw)).Code
	}
	if closeBill(in) != 409 {
		t.Fatal("live attempt closed")
	}
	expire(a.ID)
	next := i
	next.Version, next.Key = 2, newUUIDv4()
	if _, _, err := s.prepareOrder(ctx, next); !errors.Is(err, errConflict) {
		t.Fatal("expiry alone authorized a second bill", err)
	}
	wrong := in
	wrong.Base++
	if closeBill(wrong) != 409 {
		t.Fatal("wrong amount closed attempt")
	}
	var wg sync.WaitGroup
	var codes [2]int
	for idx := range codes {
		wg.Add(1)
		go func() { defer wg.Done(); codes[idx] = closeBill(in) }()
	}
	wg.Wait()
	if codes != [2]int{200, 200} {
		t.Fatal("concurrent identical closure", codes)
	}
	wrong = in
	wrong.Method = "CASH"
	late := simulatedReceipt{EventID: newUUIDv4(), AttemptID: a.ID, Ref: a.Ref, Amount: a.Payable}
	if disp, err := s.recordReceipt(ctx, late); disp != "REVIEW" || err != nil || closeBill(in) != 200 || closeBill(wrong) != 409 {
		t.Fatal("late event reopened or changed closure", disp, err)
	}
	var head orderAttempt
	get("/pay/internal/orders/"+i.OrderID+"/payment?user_id="+i.UserID, &head)
	if head.ID != a.ID || head.Status != "CLOSED" || head.Replacement != "QRIS" {
		t.Fatal("missing terminal proof")
	}
	for _, change := range []func(*orderIntent){
		func(i *orderIntent) { i.Base++ }, func(i *orderIntent) { i.Version++ }, func(i *orderIntent) { i.Version-- },
		func(i *orderIntent) { i.Code += "x" }, func(i *orderIntent) { i.Service = "FLEX_FOOD" }, func(i *orderIntent) { i.UserID = newUUIDv4() },
	} {
		bad := next
		change(&bad)
		if _, _, err := s.prepareOrder(ctx, bad); !errors.Is(err, errConflict) {
			t.Fatal("changed successor accepted", err)
		}
	}
	b, created, err := s.prepareOrder(ctx, next)
	if err != nil || !created || b.ID == a.ID || b.Payable == a.Payable || b.Version != 2 || closeBill(in) != 200 {
		t.Fatal("successor did not preserve the original decision", err)
	}
	if old, created, err := s.prepareOrder(ctx, i); err != nil || created || old.ID != a.ID || old.Status != "CLOSED" {
		t.Fatal("original key no longer immutable", err)
	}
	expire(b.ID)
	in.AttemptID, in.Version, in.Method = b.ID, 2, "CASH"
	if closeBill(in) != 200 || closeBill(in) != 200 {
		t.Fatal("CASH closure retry")
	}
	next.Version, next.Key = 3, newUUIDv4()
	if _, _, err := s.prepareOrder(ctx, next); !errors.Is(err, errConflict) {
		t.Fatal("QRIS reopened after CASH", err)
	}
	// Whichever transaction locks the expired attempt first, the receipt
	// must remain REVIEW and a committed closure can never be reopened.
	raceOrder, raceAttempt, raceInput := makeAttempt()
	expire(raceAttempt.ID)
	raceReceipt := simulatedReceipt{EventID: newUUIDv4(), AttemptID: raceAttempt.ID, Ref: raceAttempt.Ref, Amount: raceAttempt.Payable}
	var disposition string
	var receiptErr, closeErr error
	start := make(chan struct{})
	wg.Add(2)
	go func() {
		defer wg.Done()
		<-start
		disposition, receiptErr = s.recordReceipt(ctx, raceReceipt)
	}()
	go func() {
		defer wg.Done()
		<-start
		_, closeErr = s.closeOrderAttempt(ctx, raceOrder.OrderID, raceInput)
	}()
	close(start)
	wg.Wait()
	if receiptErr != nil || disposition != "REVIEW" || closeErr != nil && !errors.Is(closeErr, errConflict) {
		t.Fatal("receipt/closure race", disposition, receiptErr, closeErr)
	}
	var result orderAttempt
	get("/pay/internal/orders/"+raceOrder.OrderID+"/payment?user_id="+raceOrder.UserID, &result)
	if closeErr == nil && result.Status != "CLOSED" || closeErr != nil && result.Status != "REVIEW" {
		t.Fatal("terminal state disagrees with serialized outcome", result.Status, closeErr)
	}
	for _, delta := range []int64{0, 1} {
		i, a, in := makeAttempt()
		e := simulatedReceipt{EventID: newUUIDv4(), AttemptID: a.ID, Ref: a.Ref, Amount: a.Payable + delta}
		if _, err := s.recordReceipt(ctx, e); err != nil {
			t.Fatal(err)
		}
		if delta == 0 {
			var received orderAttempt
			get("/pay/internal/orders/"+i.OrderID+"/payment?user_id="+i.UserID, &received)
			if received.AcceptedEvent != e.EventID || received.Status != "RECEIVED" {
				t.Fatal("missing accepted event for reconciliation")
			}
		}
		expire(a.ID)
		if _, err := s.closeOrderAttempt(ctx, i.OrderID, in); !errors.Is(err, errConflict) {
			t.Fatal("receipt allowed replacement", err)
		}
		// Even a stale status cache cannot override persisted money evidence.
		if _, err := db.Exec(`UPDATE payg_order_attempts SET status='PENDING' WHERE id=?`, a.ID); err != nil {
			t.Fatal(err)
		}
		if _, err := s.closeOrderAttempt(ctx, i.OrderID, in); !errors.Is(err, errConflict) {
			t.Fatal("money evidence bypassed", err)
		}
	}
}
