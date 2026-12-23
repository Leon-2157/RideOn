package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"time"
)

type simulatedRefund struct {
	Event       string    `json:"event_id"`
	ID          string    `json:"refund_id"`
	Amount      int64     `json:"refund_amount"`
	Confirmed   time.Time `json:"confirmed_at"`
	Environment string    `json:"environment"`
	State       string    `json:"state"`
	Key         string    `json:"idempotency_key,omitempty"`
	Received    int64     `json:"received_amount,omitempty"`
	Cumulative  int64     `json:"cumulative_amount,omitempty"`
}

// Only the original empty object requests a full refund. A malformed part (even
// explicit zero or null) must never fall through to that more powerful action.
func (s *Server) simulateRefund(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if !token(id, 128) {
		orderError(w, 400, "invalid event identity")
		return
	}
	var body map[string]json.RawMessage
	if !decodeRequest(w, r, &body) {
		return
	}
	var key string
	var amount int64
	if body == nil {
		orderError(w, 400, "invalid refund operation")
		return
	}
	if len(body) != 0 {
		if len(body) != 2 || json.Unmarshal(body["idempotency_key"], &key) != nil || len(key) < 16 || !token(key, 128) ||
			json.Unmarshal(body["amount"], &amount) != nil || amount <= 0 {
			orderError(w, 400, "invalid refund operation")
			return
		}
	}
	if s.db == nil || (s.environment != "qa" && s.environment != "test") {
		orderError(w, 503, "order simulator unavailable")
		return
	}
	proof, err := s.recordSimulatedRefund(r.Context(), id, key, amount)
	if err != nil {
		orderFailure(w, err)
		return
	}
	writeJSON(w, 200, proof)
}

// Both modes serialize on the receipt, including the first operation. This is
// synthetic evidence only; there is no payment provider or ledger call.
func (s *Server) recordSimulatedRefund(ctx context.Context, event, key string, amount int64) (simulatedRefund, error) {
	proof := simulatedRefund{Event: event, Environment: s.environment, State: "SUCCESS_SIMULATED"}
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return proof, err
	}
	defer tx.Rollback()
	var received int64
	err = tx.QueryRowContext(ctx, `SELECT e.received_amount FROM payg_order_events e
		JOIN payg_order_attempts a ON a.id=e.attempt_id WHERE e.event_id=? AND a.environment=? FOR UPDATE`, event, s.environment).Scan(&received)
	if err != nil {
		return proof, err
	}
	if received <= 0 {
		return proof, errConflict
	}
	err = tx.QueryRowContext(ctx, `SELECT refund_id,refund_amount,confirmed_at FROM payg_order_simulated_refunds WHERE event_id=?`, event).
		Scan(&proof.ID, &proof.Amount, &proof.Confirmed)
	if err == nil {
		if key != "" || proof.Amount != received || !token(proof.ID, 36) || proof.Confirmed.IsZero() {
			return proof, errConflict
		}
		return proof, tx.Commit()
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return proof, err
	}
	if key != "" {
		proof.Key, proof.Received = key, received
		var priorEvent string
		err = tx.QueryRowContext(ctx, `SELECT event_id,refund_id,refund_amount,cumulative_amount,confirmed_at
			FROM payg_order_refund_parts WHERE idempotency_key=?`, key).
			Scan(&priorEvent, &proof.ID, &proof.Amount, &proof.Cumulative, &proof.Confirmed)
		if err == nil {
			if priorEvent != event || proof.Amount != amount || proof.Cumulative < amount || proof.Cumulative > received || !token(proof.ID, 36) || proof.Confirmed.IsZero() {
				return proof, errConflict
			}
			return proof, tx.Commit()
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return proof, err
		}
	}
	var prior, parts int64
	err = tx.QueryRowContext(ctx, `SELECT COALESCE(SUM(refund_amount),0),COUNT(*) FROM payg_order_refund_parts WHERE event_id=?`, event).Scan(&prior, &parts)
	if err != nil {
		return proof, err
	}
	proof.ID, proof.Confirmed = newUUIDv4(), time.Now().UTC().Truncate(time.Microsecond)
	if key == "" {
		if parts != 0 {
			return proof, errConflict
		}
		proof.Amount = received
		_, err = tx.ExecContext(ctx, `INSERT INTO payg_order_simulated_refunds(event_id,refund_id,refund_amount,confirmed_at) VALUES(?,?,?,?)`, event, proof.ID, received, proof.Confirmed)
	} else {
		if prior < 0 || amount <= 0 || amount >= received || amount > received-prior {
			return proof, errConflict
		}
		proof.Amount, proof.Cumulative = amount, prior+amount
		_, err = tx.ExecContext(ctx, `INSERT INTO payg_order_refund_parts(event_id,idempotency_key,refund_id,refund_amount,cumulative_amount,confirmed_at)
			VALUES(?,?,?,?,?,?)`, event, key, proof.ID, proof.Amount, proof.Cumulative, proof.Confirmed)
	}
	if err != nil {
		return proof, err
	}
	return proof, tx.Commit()
}
