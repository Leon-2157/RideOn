package main

import (
	"database/sql"
	"encoding/json"
	"math"
	"net/http/httptest"
	"testing"
	"time"
)

func TestStage3PaymentRefundContract(t *testing.T) {
	for _, tc := range []struct {
		body  string
		valid bool
	}{
		{`{"confirmation":"SIMULATE_FULL_REFUND"}`, true},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":4000,"idempotency_key":"qa-refund-part-001"}`, true},
		{`null`, false},
		{`{}`, false},
		{`{"confirmation":"SIMULATE_FULL_REFUND","amount":null}`, false},
		{`{"confirmation":"SIMULATE_FULL_REFUND","idempotency_key":"qa-refund-part-001"}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":100}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":100,"idempotency_key":"short"}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":100,"idempotency_key":"not a valid key!"}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":1.5,"idempotency_key":"qa-refund-part-001"}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":0,"idempotency_key":"qa-refund-part-001"}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":-1,"idempotency_key":"qa-refund-part-001"}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":9223372036854775808,"idempotency_key":"qa-refund-part-001"}`, false},
		{`{"confirmation":"SIMULATE_PARTIAL_REFUND","amount":1,"idempotency_key":"qa-refund-part-001","requested_by":"someone"}`, false},
	} {
		var body map[string]json.RawMessage
		var op refundOperation
		if err := json.Unmarshal([]byte(tc.body), &body); err != nil {
			t.Fatal(err)
		}
		if op.parse(body) != tc.valid {
			t.Errorf("unexpected validation: %s", tc.body)
		}
	}
	for _, tc := range []struct {
		before, amount, received int64
		ok                       bool
	}{
		{0, 1, 2, true}, {0, 2, 2, false}, {0, 3, 2, false}, {1, 1, 2, true}, {2, 1, 2, false},
		{-1, 1, 2, false}, {0, 0, 2, false}, {0, 1, 0, false}, {math.MaxInt64 - 1, 2, math.MaxInt64, false},
		{math.MaxInt64 - 1, 1, math.MaxInt64, true},
	} {
		op := refundOperation{Before: tc.before, Amount: tc.amount, Received: tc.received}
		if op.fits() != tc.ok {
			t.Errorf("cap: %+v", tc)
		}
	}
	if got := (orderView{refundRank: sql.NullInt64{Int64: 5, Valid: true}}).refundStatus(); got != "PARTIAL_SIMULATED" {
		t.Fatal(got)
	}
}

func TestStage3PaymentRefundProof(t *testing.T) {
	op := refundOperation{Event: "event", Environment: "qa", Key: "qa-refund-part-001", Before: 2000, Amount: 4000, Received: 10003}
	proof := refundEvidence{Event: op.Event, Environment: op.Environment, Key: op.Key, ID: newUUIDv4(), Amount: op.Amount,
		State: "SUCCESS_SIMULATED", Received: op.Received, Cumulative: 6000, Confirmed: time.Now().UTC()}
	if !op.matches(proof) || op.response(proof.ID)["state"] != "PARTIAL_SIMULATED" || op.response(proof.ID)["remaining_amount"] != int64(4003) {
		t.Fatal("valid part proof or receipt rejected")
	}
	for _, change := range []func(*refundEvidence){
		func(p *refundEvidence) { p.Event += "x" }, func(p *refundEvidence) { p.Environment = "test" },
		func(p *refundEvidence) { p.Key = "" }, func(p *refundEvidence) { p.Key += "x" },
		func(p *refundEvidence) { p.Amount++ }, func(p *refundEvidence) { p.ID = "" },
		func(p *refundEvidence) { p.Confirmed = time.Time{} }, func(p *refundEvidence) { p.State = "SUCCESS" },
		func(p *refundEvidence) { p.Received++ }, func(p *refundEvidence) { p.Cumulative++ },
	} {
		bad := proof
		change(&bad)
		if op.matches(bad) {
			t.Errorf("accepted mismatched proof: %+v", bad)
		}
	}
	full := refundOperation{Event: op.Event, Environment: "qa", Amount: 10003, Received: 10003}
	proof.Key, proof.Amount, proof.Cumulative, proof.Received = "", 10003, 0, 0
	if !full.matches(proof) || len(full.response(proof.ID)) != 4 || full.response(proof.ID)["state"] != "SUCCESS_SIMULATED" {
		t.Fatal("legacy proof/response changed")
	}
}

func TestStage3PaymentRefundDisabled(t *testing.T) {
	s := &Server{db: new(sql.DB), paygWebhookSecret: newUUIDv4()}
	for _, tc := range []struct{ env, enabled string }{{"production", "1"}, {"qa", "0"}, {"dev", "1"}} {
		t.Setenv("APP_ENV", tc.env)
		t.Setenv("RIDEON_STAGE3_QA", tc.enabled)
		w := httptest.NewRecorder()
		s.simulateOrderRefund(w, httptest.NewRequest("POST", "/simulate-refund", nil))
		if w.Code != 503 || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("simulator not disabled in %s", tc.env)
		}
	}
}
