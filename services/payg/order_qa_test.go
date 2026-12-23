package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"strconv"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestStage3PayGChild(t *testing.T) {
	if os.Getenv("RIDEON_PAYG_CHILD") != "1" {
		t.Skip("isolated child process only")
	}
	if err := serveOrderSimulator(os.Getenv("PORT"), "root@unix(/var/run/mysqld/mysqld.sock)/payg_order_qa"); err != nil {
		t.Fatal(err)
	}
}

func TestStage3PayGProcessRecovery(t *testing.T) {
	if os.Getenv("RIDEON_STAGE3_SOCKET") != "1" || os.Getenv("RIDEON_STAGE3_SCHEMA") != "payg_order_qa" || os.Getenv("APP_ENV") != "qa" {
		t.Skip("isolated PayG QA only")
	}
	db, err := openOrderDB("root@unix(/var/run/mysqld/mysqld.sock)/payg_order_qa", "qa")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var ok bool
	if db.QueryRow(`SELECT @@skip_networking=1 AND @@hostname='rideon-stage3' AND COUNT(*)=1 AND MIN(BINARY marker)=BINARY 'synthetic-stage3-541aa8f' FROM stage3_qa_marker`).Scan(&ok) != nil || !ok {
		t.Fatal("unexpected PayG QA identity")
	}
	tmp := make([]byte, 32)
	if _, err := rand.Read(tmp); err != nil {
		t.Fatal(err)
	}
	apiSecret, simSecret := hex.EncodeToString(tmp[:16]), hex.EncodeToString(tmp[16:])
	a := orderIntent{Purpose: "ORDER_PAYMENT", OrderID: newUUIDv4(), UserID: newUUIDv4(), Base: 10000, Version: 1, Key: newUUIDv4(), Code: "RIDE-QA", Service: "RIDE_MOTOR"}
	var offline atomic.Bool
	offline.Store(true)
	var received atomic.Int32
	receiver := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var m orderMessage
		if r.Header.Get("X-PayG-Secret") != apiSecret || json.NewDecoder(r.Body).Decode(&m) != nil || m.OrderID != a.OrderID {
			w.WriteHeader(403)
			return
		}
		received.Add(1)
		if offline.Load() {
			w.WriteHeader(503)
			return
		}
		writeJSON(w, 200, map[string]string{"event_id": m.EventID, "disposition": "APPLIED"})
	}))
	defer receiver.Close()
	l, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	port := l.Addr().(*net.TCPAddr).Port
	l.Close()
	origin := "http://127.0.0.1:" + strconv.Itoa(port)
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	var proc *exec.Cmd
	stop := func() {
		if proc != nil {
			_ = proc.Process.Kill()
			_ = proc.Wait()
			proc = nil
		}
	}
	defer stop()
	httpClient := &http.Client{Timeout: 2 * time.Second, Transport: &http.Transport{Proxy: nil}}
	start := func() {
		proc = exec.Command(exe, "-test.run=^TestStage3PayGChild$")
		proc.Env = []string{"APP_ENV=qa", "RIDEON_PAYG_CHILD=1", "PORT=" + strconv.Itoa(port), "PAYG_WEBHOOK_SECRET=" + apiSecret, "PAYG_SIMULATOR_SECRET=" + simSecret, "RIDEON_API_INTERNAL_URL=" + receiver.URL}
		proc.Stdout, proc.Stderr = io.Discard, io.Discard
		if err := proc.Start(); err != nil {
			t.Fatal(err)
		}
		for range 60 {
			r, e := httpClient.Get(origin + "/pay/health")
			if e == nil {
				r.Body.Close()
				if r.StatusCode == 200 {
					return
				}
			}
			time.Sleep(50 * time.Millisecond)
		}
		t.Fatal("simulator child did not become ready")
	}
	call := func(method, path, secret string, input any, out any) int {
		raw, _ := json.Marshal(input)
		var body io.Reader
		if input != nil {
			body = bytes.NewReader(raw)
		}
		req, e := http.NewRequest(method, origin+path, body)
		if e != nil {
			return 0
		}
		req.Header.Set("X-PayG-Secret", secret)
		r, e := httpClient.Do(req)
		if e != nil {
			return 0
		}
		defer r.Body.Close()
		if out != nil && r.StatusCode < 300 && json.NewDecoder(r.Body).Decode(out) != nil {
			return 0
		}
		return r.StatusCode
	}
	start()
	var x, y, b orderAttempt
	var codes [3]int
	var wg sync.WaitGroup
	ready := make(chan struct{})
	other := a
	other.OrderID, other.UserID = newUUIDv4(), newUUIDv4()
	for i, fn := range []func() int{
		func() int { return call("POST", "/pay/qris/generate", apiSecret, a, &x) }, func() int { return call("POST", "/pay/qris/generate", apiSecret, a, &y) }, func() int { return call("POST", "/pay/qris/generate", apiSecret, other, &b) },
	} {
		wg.Add(1)
		go func() { defer wg.Done(); <-ready; codes[i] = fn() }()
	}
	close(ready)
	wg.Wait()
	if codes[0]+codes[1] != 401 || codes[2] != 201 || x.ID == "" || x.ID != y.ID || x.Payable == b.Payable {
		t.Fatalf("attempt race: status=%v or allocation conflict", codes)
	}
	changed := a
	changed.Base++
	if call("POST", "/pay/qris/generate", apiSecret, changed, nil) != 409 {
		t.Fatal("accepted different intent under same key")
	}
	receipt := simulatedReceipt{EventID: newUUIDv4(), AttemptID: x.ID, Ref: x.Ref, Amount: x.Payable}
	wg.Add(2)
	for i := range 2 {
		go func() {
			defer wg.Done()
			codes[i] = call("POST", "/pay/internal/order-events", simSecret, receipt, nil)
		}()
	}
	wg.Wait()
	conflict := receipt
	conflict.Amount++
	if codes[0] != 200 || codes[1] != 200 || call("POST", "/pay/internal/order-events", simSecret, conflict, nil) != 409 {
		t.Fatal("receipt idempotency failed")
	}
	for end := time.Now().Add(4 * time.Second); received.Load() == 0 && time.Now().Before(end); {
		time.Sleep(30 * time.Millisecond)
	}
	if received.Load() != 1 {
		t.Fatal("expected one failed delivery")
	}
	stop()
	var persisted, acked int
	if err := db.QueryRow(`SELECT COUNT(*),COUNT(ack_at) FROM payg_order_events WHERE event_id=? AND received_amount=?`, receipt.EventID, x.Payable).Scan(&persisted, &acked); err != nil || persisted != 1 || acked != 0 {
		t.Fatal("receipt not persisted awaiting delivery", err)
	}
	offline.Store(false)
	start()
	var restored orderAttempt
	if call("GET", "/pay/internal/orders/"+a.OrderID+"/payment?user_id="+a.UserID, apiSecret, nil, &restored) != 200 || restored.ID != x.ID || restored.Status != "RECEIVED" {
		t.Fatal("attempt not restored")
	}
	for end := time.Now().Add(12 * time.Second); time.Now().Before(end); {
		if db.QueryRow(`SELECT COUNT(ack_at) FROM payg_order_events WHERE event_id=? AND ack_disposition='APPLIED'`, receipt.EventID).Scan(&acked) == nil && acked == 1 {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	if acked != 1 || received.Load() != 2 {
		t.Fatal("restart retry did not converge")
	}
	// Expired payment is evidence for review, not a reason to create an attempt.
	if _, err = db.ExecContext(context.Background(), `UPDATE payg_order_attempts SET expires_at=TIMESTAMPADD(SECOND,-1,UTC_TIMESTAMP(6)) WHERE id=? AND status='PENDING'`, b.ID); err != nil {
		t.Fatal(err)
	}
	late := simulatedReceipt{EventID: newUUIDv4(), AttemptID: b.ID, Ref: b.Ref, Amount: b.Payable}
	var out map[string]string
	if call("POST", "/pay/internal/order-events", simSecret, late, &out) != 200 || out["disposition"] != "REVIEW" {
		t.Fatal("late receipt not retained for review")
	}
	other.Key = newUUIDv4()
	if call("POST", "/pay/qris/generate", apiSecret, other, nil) != 409 {
		t.Fatal("replacement of ambiguous payment is not authorized")
	}
	var refunds [2]map[string]any
	wg.Add(2)
	for i := range 2 {
		go func() {
			defer wg.Done()
			codes[i] = call("POST", "/pay/internal/simulated-refund/"+late.EventID, apiSecret, struct{}{}, &refunds[i])
		}()
	}
	wg.Wait()
	if codes[0] != 200 || codes[1] != 200 || refunds[0]["refund_amount"] != float64(late.Amount) || refunds[0]["refund_id"] == nil || refunds[0]["refund_id"] != refunds[1]["refund_id"] {
		t.Fatal("simulated refund identity or amount differs")
	}
	stop()
	start()
	var recovered map[string]any
	if call("POST", "/pay/internal/simulated-refund/"+late.EventID, apiSecret, struct{}{}, &recovered) != 200 || recovered["refund_id"] != refunds[0]["refund_id"] {
		t.Fatal("refund evidence did not survive restart")
	}
}
