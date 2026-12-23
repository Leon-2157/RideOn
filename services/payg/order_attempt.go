package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"errors"
	"math"
	"math/big"
	"net/http"
	"time"
)

type orderIntent struct {
	Purpose string `json:"purpose"`
	OrderID string `json:"order_id"`
	UserID  string `json:"user_id"`
	Base    int64  `json:"base_amount"`
	Version int64  `json:"order_version"`
	Key     string `json:"idempotency_key"`
	// Optional display metadata from RideOn. Never infer these from another order or database.
	Code    string `json:"order_code"`
	Service string `json:"service_type"`
}

func (i orderIntent) valid() bool {
	return i.Purpose == "ORDER_PAYMENT" && token(i.OrderID, 64) && token(i.UserID, 64) && token(i.Key, 128) && i.Base > 0 && i.Base <= math.MaxInt64-999 && i.Version > 0 && (i.Code == "" || token(i.Code, 64)) && (i.Service == "" || i.Service == "FLEX_RIDE" || i.Service == "RIDE_MOTOR" || i.Service == "RIDE_MOBIL" || i.Service == "FLEX_FOOD")
}

type orderAttempt struct {
	ID            string    `json:"id"`
	Ref           string    `json:"reference_id"`
	OrderID       string    `json:"order_id"`
	UserID        string    `json:"user_id"`
	Code          string    `json:"order_code"`
	Service       string    `json:"service_type"`
	Version       int64     `json:"order_version"`
	Method        string    `json:"payment_method"`
	Environment   string    `json:"environment"`
	Now           time.Time `json:"server_time"`
	Expires       time.Time `json:"expires_at"`
	Status        string    `json:"status"`
	Base          int64     `json:"base_amount"`
	Unique        int64     `json:"unique_code"`
	Payable       int64     `json:"payable_amount"`
	Replacement   string    `json:"replacement_method,omitempty"`
	AcceptedEvent string    `json:"accepted_event_id,omitempty"`
}

const attemptColumns = `id,reference_id,order_id,user_id,order_code,service_type,order_version,payment_method,environment,expires_at,status,base_amount,unique_code,payable_amount`

func readAttempt(row *sql.Row) (a orderAttempt, err error) {
	err = row.Scan(&a.ID, &a.Ref, &a.OrderID, &a.UserID, &a.Code, &a.Service, &a.Version, &a.Method, &a.Environment, &a.Expires, &a.Status, &a.Base, &a.Unique, &a.Payable)
	a.Now = time.Now().UTC()
	if a.Status == "PENDING" && !a.Now.Before(a.Expires) {
		a.Status = "EXPIRED"
	}
	return
}
func (s *Server) generateOrder(w http.ResponseWriter, r *http.Request) {
	var i orderIntent
	if !decodeRequest(w, r, &i) {
		return
	}
	if !i.valid() {
		orderError(w, 400, "invalid ORDER_PAYMENT intent")
		return
	}
	a, created, err := s.prepareOrder(r.Context(), i)
	if err != nil {
		orderFailure(w, err)
		return
	}
	status := 200
	if created {
		status = 201
	}
	writeJSON(w, status, a)
}

func (s *Server) getOrderAttempt(w http.ResponseWriter, r *http.Request) {
	id, user := r.PathValue("id"), r.URL.Query().Get("user_id")
	if !token(id, 64) || !token(user, 64) {
		orderError(w, 400, "invalid order identity")
		return
	}
	a, err := readAttempt(s.db.QueryRowContext(r.Context(), `SELECT `+attemptColumns+` FROM payg_order_attempts WHERE id=(SELECT attempt_id FROM payg_order_heads WHERE order_id=? AND user_id=?) AND environment=?`, id, user, s.environment))
	if err != nil {
		orderFailure(w, err)
		return
	}
	switch a.Status {
	case "CLOSED":
		err = readOrderClosure(r.Context(), s.db, &a)
	case "RECEIVED":
		err = s.db.QueryRowContext(r.Context(), `SELECT event_id FROM payg_order_events WHERE attempt_id=? AND disposition='ACCEPTED'`, a.ID).Scan(&a.AcceptedEvent)
	}
	if err != nil {
		// A missing proof is not the absence of an attempt.
		orderError(w, 503, "payment evidence unavailable")
		return
	}
	writeJSON(w, 200, a)
}

func (s *Server) getOrderEvent(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if !token(id, 128) {
		orderError(w, 400, "invalid event identity")
		return
	}
	var attemptID, disposition string
	var amount int64
	var received time.Time
	err := s.db.QueryRowContext(r.Context(), `SELECT attempt_id,received_amount,disposition,received_at FROM payg_order_events WHERE event_id=?`, id).Scan(&attemptID, &amount, &disposition, &received)
	if err != nil {
		orderFailure(w, err)
		return
	}
	a, err := readAttempt(s.db.QueryRowContext(r.Context(), `SELECT `+attemptColumns+` FROM payg_order_attempts WHERE id=? AND environment=?`, attemptID, s.environment))
	if err != nil {
		orderFailure(w, err)
		return
	}
	writeJSON(w, 200, map[string]any{"event_id": id, "received_amount": amount, "received_at": received, "disposition": disposition, "attempt": a})
}

func (s *Server) prepareOrder(ctx context.Context, i orderIntent) (orderAttempt, bool, error) {
	var empty orderAttempt
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return empty, false, err
	}
	defer tx.Rollback()
	// A stable lock even for the first attempt. Different keys/versions cannot race two active bills into existence.
	_, err = tx.ExecContext(ctx, `INSERT INTO payg_order_heads(order_id,user_id) VALUES (?,?) ON DUPLICATE KEY UPDATE order_id=VALUES(order_id)`, i.OrderID, i.UserID)
	if err != nil {
		return empty, false, err
	}
	var owner string
	var head sql.NullString
	err = tx.QueryRowContext(ctx, `SELECT user_id,attempt_id FROM payg_order_heads WHERE order_id=? FOR UPDATE`, i.OrderID).Scan(&owner, &head)
	if err != nil {
		return empty, false, err
	}
	if owner != i.UserID {
		return empty, false, errConflict
	}
	prior, err := readAttempt(tx.QueryRowContext(ctx, `SELECT `+attemptColumns+` FROM payg_order_attempts WHERE user_id=? AND idempotency_key=? FOR UPDATE`, i.UserID, i.Key))
	if err == nil {
		if prior.Environment != s.environment || prior.OrderID != i.OrderID || prior.Version != i.Version || prior.Base != i.Base || prior.Code != i.Code || prior.Service != i.Service {
			return empty, false, errConflict
		}
		return prior, false, tx.Commit()
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return empty, false, err
	}
	if head.Valid {
		if err := s.authorizeSuccessor(ctx, tx, head.String, i); err != nil {
			return empty, false, err
		}
	}
	if _, err = tx.ExecContext(ctx, `INSERT INTO payg_order_allocation(id) VALUES(1) ON DUPLICATE KEY UPDATE id=id`); err != nil {
		return empty, false, err
	}
	now := time.Now().UTC().Truncate(time.Microsecond)
	rows, err := tx.QueryContext(ctx, `SELECT payable_amount FROM payg_order_attempts WHERE payable_amount BETWEEN ? AND ? AND ((status='PENDING' AND expires_at>?) OR order_id=?)`, i.Base+1, i.Base+999, now, i.OrderID)
	if err != nil {
		return empty, false, err
	}
	var used [1000]bool
	for rows.Next() {
		var v int64
		if err = rows.Scan(&v); err != nil {
			rows.Close()
			return empty, false, err
		}
		used[v-i.Base] = true
	}
	if err = rows.Err(); err != nil {
		rows.Close()
		return empty, false, err
	}
	rows.Close()
	code, err := rand.Int(rand.Reader, big.NewInt(999))
	if err != nil {
		return empty, false, err
	}
	var chosen int64
	for n := int64(0); n < 999; n++ {
		candidate := (code.Int64()+n)%999 + 1
		if !used[candidate] {
			chosen = candidate
			break
		}
	}
	if chosen == 0 {
		return empty, false, errConflict
	}
	id := newUUIDv4()
	a := orderAttempt{ID: id, Ref: "QA-ORDER-" + id, OrderID: i.OrderID, UserID: i.UserID, Code: i.Code, Service: i.Service, Version: i.Version, Method: "QRIS", Environment: s.environment, Now: now, Expires: now.Add(time.Duration(s.expireMinutes) * time.Minute), Status: "PENDING", Base: i.Base, Unique: chosen}
	a.Payable = a.Base + a.Unique
	_, err = tx.ExecContext(ctx, `INSERT INTO payg_order_attempts (`+attemptColumns+`,created_at,idempotency_key) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`, a.ID, a.Ref, a.OrderID, a.UserID, a.Code, a.Service, a.Version, a.Method, a.Environment, a.Expires, a.Status, a.Base, a.Unique, a.Payable, now, i.Key)
	if err != nil {
		return empty, false, err
	}
	if _, err = tx.ExecContext(ctx, `UPDATE payg_order_heads SET attempt_id=? WHERE order_id=?`, id, i.OrderID); err != nil {
		return empty, false, err
	}
	return a, true, tx.Commit()
}

type simulatedReceipt struct {
	EventID   string `json:"event_id"`
	AttemptID string `json:"attempt_id"`
	Ref       string `json:"reference_id"`
	Amount    int64  `json:"amount"`
}

func (s *Server) confirmOrder(w http.ResponseWriter, r *http.Request) {
	var receipt simulatedReceipt
	if !decodeRequest(w, r, &receipt) {
		return
	}
	if !token(receipt.EventID, 128) || !token(receipt.AttemptID, 36) || !token(receipt.Ref, 64) || receipt.Amount <= 0 {
		orderError(w, 400, "invalid simulator receipt")
		return
	}
	disposition, err := s.recordReceipt(r.Context(), receipt)
	if err != nil {
		orderFailure(w, err)
		return
	}
	writeJSON(w, 200, map[string]string{"event_id": receipt.EventID, "disposition": disposition})
}
func (s *Server) recordReceipt(ctx context.Context, r simulatedReceipt) (string, error) {
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return "", err
	}
	defer tx.Rollback()
	a, err := readAttempt(tx.QueryRowContext(ctx, `SELECT `+attemptColumns+` FROM payg_order_attempts WHERE id=? FOR UPDATE`, r.AttemptID))
	if err != nil {
		return "", err
	}
	if a.Ref != r.Ref || a.Environment != s.environment {
		return "", errConflict
	}
	var attempt, disp string
	var amount int64
	err = tx.QueryRowContext(ctx, `SELECT attempt_id,received_amount,disposition FROM payg_order_events WHERE event_id=?`, r.EventID).Scan(&attempt, &amount, &disp)
	if err == nil {
		if attempt != a.ID || amount != r.Amount {
			return "", errConflict
		}
		return disp, tx.Commit()
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return "", err
	}
	// A late event is still outbox/refund evidence. It cannot reopen a CLOSED attempt.
	disp = "REVIEW"
	status := a.Status
	if status == "EXPIRED" {
		status = "REVIEW"
	}
	if status == "PENDING" {
		status = "REVIEW"
		if r.Amount == a.Payable {
			disp = "ACCEPTED"
			status = "RECEIVED"
		}
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO payg_order_events(event_id,attempt_id,received_amount,disposition,received_at,next_delivery_at) VALUES(?,?,?,?,?,?)`, r.EventID, a.ID, r.Amount, disp, a.Now, a.Now)
	if err != nil {
		return "", err
	}
	_, err = tx.ExecContext(ctx, `UPDATE payg_order_attempts SET status=? WHERE id=?`, status, a.ID)
	if err != nil {
		return "", err
	}
	return disp, tx.Commit()
}
