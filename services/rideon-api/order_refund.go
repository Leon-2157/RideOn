package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"os"
	"time"
)

type refundEvidence struct {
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

type refundOperation struct {
	Event, Actor, Environment, Key string
	Amount, Received, Before       int64
	Attempt                        int64
}

func (op *refundOperation) parse(body map[string]json.RawMessage) bool {
	var confirmation string
	if json.Unmarshal(body["confirmation"], &confirmation) != nil {
		return false
	}
	switch confirmation {
	case "SIMULATE_FULL_REFUND":
		return len(body) == 1
	case "SIMULATE_PARTIAL_REFUND":
		return len(body) == 3 && json.Unmarshal(body["amount"], &op.Amount) == nil && op.Amount > 0 &&
			json.Unmarshal(body["idempotency_key"], &op.Key) == nil && len(op.Key) >= 16 && paymentToken.MatchString(op.Key)
	}
	return false
}

func (op refundOperation) matches(proof refundEvidence) bool {
	return proof.Event == op.Event && proof.Amount == op.Amount && proof.Key == op.Key && proof.Environment == op.Environment &&
		proof.State == "SUCCESS_SIMULATED" && paymentToken.MatchString(proof.ID) && len(proof.ID) <= 64 && !proof.Confirmed.IsZero() &&
		(op.Key == "" || (proof.Received == op.Received && proof.Cumulative == op.Before+op.Amount))
}

func (op refundOperation) caseState() string {
	if op.Before+op.Amount == op.Received {
		return "SUCCESS_SIMULATED"
	}
	return "PARTIAL_SIMULATED"
}

// A replay reports the snapshot at this operation, not the result of a later part.
func (op refundOperation) response(ref string) map[string]any {
	out := map[string]any{"state": op.caseState(), "amount": op.Amount, "reference": ref, "simulated": true}
	if op.Key != "" {
		out["idempotency_key"] = op.Key
		out["cumulative_amount"] = op.Before + op.Amount
		out["remaining_amount"] = op.Received - op.Before - op.Amount
	}
	return out
}

var errRefundConflict = errors.New("conflicting refund operation")

func (s *Server) simulateOrderRefund(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	if s.db == nil || !s.paymentSimulator() {
		authError(w, 503, "Simulator refund tidak aktif")
		return
	}
	role, actor := s.orderActor(w, r)
	if role == "" {
		return
	}
	if role != "ADMIN" {
		authError(w, 403, "Akses refund ditolak")
		return
	}
	id := r.PathValue("id")
	op := refundOperation{Event: r.PathValue("event"), Actor: actor, Environment: os.Getenv("APP_ENV")}
	var body map[string]json.RawMessage
	if !decodePaymentBody(w, r, &body) {
		return
	}
	if !paymentToken.MatchString(id) || !paymentToken.MatchString(op.Event) || !op.parse(body) {
		authError(w, 400, "Konfirmasi simulator tidak lengkap")
		return
	}
	ctx := r.Context()
	ref, err := op.reserve(ctx, s.db, id)
	if err != nil {
		switch {
		case errors.Is(err, sql.ErrNoRows):
			authError(w, 404, "Pesanan tidak tersedia")
		case errors.Is(err, errRefundConflict):
			authError(w, 409, "Periksa bukti, nominal, dan permintaan refund sebelumnya")
		default:
			authError(w, 503, "Pemeriksaan refund tertunda")
		}
		return
	}
	if ref != "" {
		writeJSON(w, 200, op.response(ref))
		return
	}

	// No database lock spans HTTP. The committed intent is the only operation
	// allowed to reconcile an ambiguous reply, including after a restart.
	request := map[string]any{}
	if op.Key != "" {
		request["idempotency_key"], request["amount"] = op.Key, op.Amount
	}
	var proof refundEvidence
	_, err = s.paymentGateway(ctx, "POST", "/pay/internal/simulated-refund/"+url.PathEscape(op.Event), request, &proof)
	finish, cancel := context.WithTimeout(context.WithoutCancel(ctx), 3*time.Second)
	defer cancel()
	if err != nil || !op.matches(proof) {
		_ = op.finish(finish, s.db, nil)
		authError(w, 503, "Hasil simulasi belum diketahui; ulangi permintaan yang sama")
		return
	}
	if err = op.finish(finish, s.db, &proof); err != nil {
		if errors.Is(err, errRefundConflict) {
			authError(w, 409, "Bukti refund berbeda")
		} else {
			authError(w, 503, "Bukti refund belum dicatat; ulangi permintaan yang sama")
		}
		return
	}
	writeJSON(w, 200, op.response(proof.ID))
}

func (op *refundOperation) reserve(ctx context.Context, db *sql.DB, id string) (string, error) {
	tx, err := db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return "", err
	}
	defer tx.Rollback()
	o, err := readPaymentOrder(ctx, tx, id, true)
	if err != nil {
		return "", err
	}
	var state, disposition, env string
	var posted, full bool
	err = tx.QueryRowContext(ctx, `SELECT c.state,p.disposition,p.received_amount,p.environment,
		EXISTS(SELECT 1 FROM order_settlement_posts WHERE order_id=c.order_id),
		EXISTS(SELECT 1 FROM order_refund_operations WHERE payment_event_id=c.payment_event_id)
		FROM order_refund_cases c JOIN order_payment_inbox p ON p.event_id=c.payment_event_id AND p.order_id=c.order_id
		WHERE c.payment_event_id=? AND c.order_id=? AND p.user_id=? FOR UPDATE`, op.Event, id, o.User).
		Scan(&state, &disposition, &op.Received, &env, &posted, &full)
	if errors.Is(err, sql.ErrNoRows) {
		return "", errRefundConflict
	}
	if err != nil {
		return "", err
	}
	if o.ID != id || op.Received <= 0 || env != op.Environment || (disposition != "REVIEW" && (disposition != "APPLIED" || o.Status != "CANCELLED" || posted)) {
		return "", errRefundConflict
	}
	var ref string
	if op.Key == "" {
		ref, err = op.reserveFull(ctx, tx, state, full)
	} else if full {
		return "", errRefundConflict
	} else {
		ref, err = op.reservePart(ctx, tx, state)
	}
	if err != nil || ref != "" {
		return ref, err
	}
	if _, err = tx.ExecContext(ctx, `UPDATE order_refund_cases SET state='PROCESSING' WHERE payment_event_id=?`, op.Event); err != nil {
		return "", err
	}
	return "", tx.Commit()
}

func (op *refundOperation) reserveFull(ctx context.Context, tx *sql.Tx, state string, exists bool) (string, error) {
	var parts bool
	if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM order_refund_parts WHERE payment_event_id=?)`, op.Event).Scan(&parts); err != nil {
		return "", err
	}
	if parts {
		return "", errRefundConflict
	}
	op.Amount = op.Received
	if !exists {
		if state != "REVIEW" {
			return "", errRefundConflict
		}
		_, err := tx.ExecContext(ctx, `INSERT INTO order_refund_operations(payment_event_id,requested_by,amount) VALUES(?,?,?)`, op.Event, op.Actor, op.Amount)
		return "", err
	}
	var amount int64
	var ref sql.NullString
	var confirmed sql.NullTime
	if err := tx.QueryRowContext(ctx, `SELECT amount,simulator_reference,confirmed_at FROM order_refund_operations WHERE payment_event_id=?`, op.Event).
		Scan(&amount, &ref, &confirmed); err != nil {
		return "", err
	}
	if amount == op.Amount && state == "SUCCESS_SIMULATED" && paymentToken.MatchString(ref.String) && !confirmed.Time.IsZero() {
		return ref.String, nil
	}
	if amount != op.Amount || ref.Valid || confirmed.Valid || (state != "PROCESSING" && state != "UNKNOWN") {
		return "", errRefundConflict
	}
	return "", nil
}
