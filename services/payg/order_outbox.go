package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"time"
)

const deliveryLimit = 6

var orderHTTP = &http.Client{Timeout: 3 * time.Second, Transport: &http.Transport{Proxy: nil}, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

type orderMessage struct {
	EventID     string `json:"event_id"`
	AttemptID   string `json:"attempt_id"`
	Version     int64  `json:"order_version"`
	OrderID     string `json:"order_id"`
	UserID      string `json:"user_id"`
	Ref         string `json:"reference_id"`
	Purpose     string `json:"purpose"`
	Amount      int64  `json:"amount"`
	Environment string `json:"environment"`
}

// Each immutable receipt is its own outbox job. Commit the try and lease BEFORE network I/O:
// a crashed worker can redeliver the same event, but cannot bypass its retry budget.
func (s *Server) claimOrderEvent(ctx context.Context) (m orderMessage, err error) {
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return m, err
	}
	defer tx.Rollback()
	var tries int
	err = tx.QueryRowContext(ctx, `SELECT event_id,attempt_id,received_amount,delivery_count FROM payg_order_events WHERE ack_at IS NULL AND delivery_count<? AND next_delivery_at<=UTC_TIMESTAMP(6) ORDER BY next_delivery_at,event_id LIMIT 1 FOR UPDATE`, deliveryLimit).Scan(&m.EventID, &m.AttemptID, &m.Amount, &tries)
	if err != nil {
		return m, err
	}
	err = tx.QueryRowContext(ctx, `SELECT order_version,order_id,user_id,reference_id,environment FROM payg_order_attempts WHERE id=?`, m.AttemptID).Scan(&m.Version, &m.OrderID, &m.UserID, &m.Ref, &m.Environment)
	if err != nil {
		return m, err
	}
	if m.Environment != s.environment {
		return m, errConflict
	}
	m.Purpose = "ORDER_PAYMENT"
	_, err = tx.ExecContext(ctx, `UPDATE payg_order_events SET delivery_count=delivery_count+1,next_delivery_at=TIMESTAMPADD(SECOND,?,UTC_TIMESTAMP(6)) WHERE event_id=?`, 5<<tries, m.EventID)
	if err != nil {
		return m, err
	}
	return m, tx.Commit()
}
func (s *Server) sendOrderEvent(ctx context.Context, client *http.Client, m orderMessage) (string, error) {
	body, err := json.Marshal(m)
	if err != nil {
		return "", err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.rideonInternalURL+"/v1/internal/qris-paid", bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	req.Header.Set("X-PayG-Secret", s.webhookSecret)
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return "", errors.New("receiver did not accept delivery")
	}
	data, err := io.ReadAll(io.LimitReader(resp.Body, 8193))
	var ack struct {
		EventID     string `json:"event_id"`
		Disposition string `json:"disposition"`
	}
	if err != nil || len(data) > 8192 || json.Unmarshal(data, &ack) != nil || ack.EventID != m.EventID || (ack.Disposition != "APPLIED" && ack.Disposition != "REVIEW") {
		return "", errors.New("receiver did not acknowledge event")
	}
	return ack.Disposition, nil
}
func (s *Server) deliverOrderEvent(ctx context.Context) error {
	m, err := s.claimOrderEvent(ctx)
	if err != nil {
		return err
	}
	ack, err := s.sendOrderEvent(ctx, orderHTTP, m)
	if err != nil {
		return err
	}
	_, err = s.db.ExecContext(ctx, `UPDATE payg_order_events SET ack_at=UTC_TIMESTAMP(6),ack_disposition=? WHERE event_id=? AND ack_at IS NULL`, ack, m.EventID)
	return err
}
func (s *Server) runOrderOutbox(ctx context.Context) {
	timer := time.NewTicker(time.Second)
	defer timer.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-timer.C:
			work, cancel := context.WithTimeout(ctx, 8*time.Second)
			err := s.deliverOrderEvent(work)
			cancel()
			if err != nil && !errors.Is(err, sql.ErrNoRows) {
				log.Print("[PAYG] ORDER outbox delivery incomplete; inspect pending/exhausted receipts")
			}
		}
	}
}
func (s *Server) replayOrder(w http.ResponseWriter, r *http.Request) {
	var input struct {
		EventID string `json:"event_id"`
	}
	if !decodeRequest(w, r, &input) {
		return
	}
	if !token(input.EventID, 128) {
		orderError(w, 400, "invalid event_id")
		return
	}
	res, err := s.db.ExecContext(r.Context(), `UPDATE payg_order_events SET delivery_count=0,next_delivery_at=UTC_TIMESTAMP(6) WHERE event_id=? AND ack_at IS NULL AND delivery_count>=? AND next_delivery_at<=UTC_TIMESTAMP(6)`, input.EventID, deliveryLimit)
	if err != nil {
		orderFailure(w, err)
		return
	}
	n, err := res.RowsAffected()
	if err != nil {
		orderFailure(w, err)
		return
	}
	if n != 1 {
		orderError(w, 409, "event not exhausted or already acknowledged")
		return
	}
	writeJSON(w, 202, map[string]string{"event_id": input.EventID, "status": "QUEUED"})
}
