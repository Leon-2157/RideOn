package main

import (
	"context"
	"database/sql"
	"math"
	"net/http"
)

type orderReplacement struct {
	Purpose     string `json:"purpose"`
	Environment string `json:"environment"`
	UserID      string `json:"user_id"`
	Code        string `json:"order_code"`
	Service     string `json:"service_type"`
	Version     int64  `json:"order_version"`
	Base        int64  `json:"base_amount"`
	AttemptID   string `json:"attempt_id"`
	Method      string `json:"payment_method"`
}

func (in orderReplacement) valid() bool {
	ride := in.Service == "RIDE_MOTOR" || in.Service == "RIDE_MOBIL"
	return in.Purpose == "ORDER_PAYMENT" && token(in.UserID, 64) && token(in.Code, 64) && token(in.AttemptID, 36) &&
		in.Version > 0 && in.Version < math.MaxInt64 && in.Base > 0 && in.Base <= math.MaxInt64-999 &&
		(ride || in.Service == "FLEX_FOOD") && (in.Method == "QRIS" || ride && in.Method == "CASH")
}

func (s *Server) replaceOrderAttempt(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	var in orderReplacement
	if !decodeRequest(w, r, &in) {
		return
	}
	if !token(id, 64) || !in.valid() || in.Environment != s.environment {
		orderError(w, 400, "invalid order replacement")
		return
	}
	a, err := s.closeOrderAttempt(r.Context(), id, in)
	if err != nil {
		orderFailure(w, err)
		return
	}
	writeJSON(w, 200, a)
}

func readOrderClosure(ctx context.Context, db interface {
	QueryRowContext(context.Context, string, ...any) *sql.Row
}, a *orderAttempt) error {
	return db.QueryRowContext(ctx, `SELECT payment_method FROM payg_order_replacements WHERE attempt_id=? AND closed_at>=?`, a.ID, a.Expires).Scan(&a.Replacement)
}

func (s *Server) closeOrderAttempt(ctx context.Context, id string, in orderReplacement) (orderAttempt, error) {
	var empty orderAttempt
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return empty, err
	}
	defer tx.Rollback()
	var head sql.NullString
	if err = tx.QueryRowContext(ctx, `SELECT attempt_id FROM payg_order_heads WHERE order_id=? AND user_id=? FOR UPDATE`, id, in.UserID).Scan(&head); err != nil {
		return empty, err
	}
	// recordReceipt holds this same lock until both the event and status commit.
	a, err := readAttempt(tx.QueryRowContext(ctx, `SELECT `+attemptColumns+` FROM payg_order_attempts WHERE id=? AND order_id=? FOR UPDATE`, in.AttemptID, id))
	if err != nil {
		return empty, err
	}
	if a.Environment != s.environment || a.UserID != in.UserID || a.Code != in.Code || a.Service != in.Service || a.Method != "QRIS" || a.Version != in.Version || a.Base != in.Base || a.Now.Before(a.Expires) {
		return empty, errConflict
	}
	if a.Status == "CLOSED" {
		// A replay must survive both a successor and late REVIEW events.
		if err = readOrderClosure(ctx, tx, &a); err != nil {
			return empty, err
		}
		if a.Replacement != in.Method {
			return empty, errConflict
		}
		return a, tx.Commit()
	}
	if head.String != a.ID || a.Status != "EXPIRED" {
		return empty, errConflict
	}
	var money bool
	if err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM payg_order_events WHERE attempt_id=?)`, a.ID).Scan(&money); err != nil {
		return empty, err
	}
	if money {
		return empty, errConflict
	}
	if _, err = tx.ExecContext(ctx, `INSERT INTO payg_order_replacements(attempt_id,payment_method,closed_at) VALUES(?,?,?)`, a.ID, in.Method, a.Now); err != nil {
		return empty, err
	}
	if _, err = tx.ExecContext(ctx, `UPDATE payg_order_attempts SET status='CLOSED' WHERE id=?`, a.ID); err != nil {
		return empty, err
	}
	a.Status, a.Replacement = "CLOSED", in.Method
	return a, tx.Commit()
}

// Keep the closed head until the API has advanced its order and explicitly
// prepares the next bill. Never clear the head, even on a switch to CASH.
func (s *Server) authorizeSuccessor(ctx context.Context, tx *sql.Tx, head string, i orderIntent) error {
	a, err := readAttempt(tx.QueryRowContext(ctx, `SELECT `+attemptColumns+` FROM payg_order_attempts WHERE id=? FOR UPDATE`, head))
	if err != nil {
		return err
	}
	if a.Status != "CLOSED" || a.Method != "QRIS" || a.Environment != s.environment || a.OrderID != i.OrderID || a.UserID != i.UserID || a.Code != i.Code || a.Service != i.Service || a.Base != i.Base || a.Version != i.Version-1 {
		return errConflict
	}
	if err = readOrderClosure(ctx, tx, &a); err != nil {
		return err
	}
	if a.Replacement != "QRIS" {
		return errConflict
	}
	return nil
}
