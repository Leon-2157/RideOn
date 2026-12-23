package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"
)

// The original checkout key and request hash never change. One durable decision
// per source version bridges the two commits without holding an order lock over HTTP.
func ensurePaymentReplacementSchema(db *sql.DB) error {
	_, err := db.Exec(`CREATE TABLE IF NOT EXISTS order_payment_replacements (
		order_id VARCHAR(36) NOT NULL,
		order_version BIGINT NOT NULL,
		attempt_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL UNIQUE,
		payment_method ENUM('QRIS','CASH') NOT NULL,
		base_amount BIGINT NOT NULL,
		customer_id VARCHAR(36) NOT NULL,
		order_code VARCHAR(64) NOT NULL,
		service_type VARCHAR(32) NOT NULL,
		environment VARCHAR(8) NOT NULL,
		idempotency_key VARCHAR(96) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
		request_hash BINARY(32) NOT NULL,
		reference_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
		payable_amount BIGINT NOT NULL,
		expires_at_us BIGINT NOT NULL,
		requested_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
		applied_at TIMESTAMP(6) NULL DEFAULT NULL,
		PRIMARY KEY(order_id,order_version),
		FOREIGN KEY(order_id) REFERENCES orders(id)
	) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`)
	return err
}

type paymentReplacement struct {
	Version int64  `json:"order_version"`
	Base    int64  `json:"base_amount"`
	Attempt string `json:"attempt_id"`
	Method  string `json:"payment_method"`
}

// encoding/json otherwise accepts repeated or case-folded keys, including two
// different payment methods in a single authorization.
func (in *paymentReplacement) UnmarshalJSON(raw []byte) error {
	d := json.NewDecoder(bytes.NewReader(raw))
	fields := map[string]any{"order_version": &in.Version, "base_amount": &in.Base, "attempt_id": &in.Attempt, "payment_method": &in.Method}
	start, err := d.Token()
	if err != nil || start != json.Delim('{') {
		return errors.New("expected replacement object")
	}
	for d.More() {
		key, err := d.Token()
		name, ok := key.(string)
		if err != nil || !ok || fields[name] == nil || d.Decode(fields[name]) != nil {
			return errors.New("invalid replacement field")
		}
		delete(fields, name)
	}
	if len(fields) != 0 {
		return errors.New("incomplete replacement")
	}
	return nil
}

func (in paymentReplacement) valid() bool {
	return in.Version > 0 && in.Version < math.MaxInt64 && in.Base > 0 && in.Base <= math.MaxInt64-999 &&
		paymentToken.MatchString(in.Attempt) && len(in.Attempt) <= 36 && (in.Method == "QRIS" || in.Method == "CASH")
}

func (o paymentOrder) freshBill() bool {
	return o.eligible() && o.Version > 0 && o.Unassigned && o.Discount == 0 && intentKey.MatchString(o.Intent) &&
		len(o.Digest) == 32 && strings.Trim(o.Digest, "\x00") != "" && paymentToken.MatchString(o.Code)
}

func (in paymentReplacement) matches(o paymentOrder, a paygAttempt) bool {
	return in.valid() && o.freshBill() && in.Version == o.Version && in.Base == o.Base &&
		(in.Method == "QRIS" || o.Service == "RIDE_MOTOR" || o.Service == "RIDE_MOBIL") &&
		o.matches(a) && a.ID == in.Attempt && !a.Now.Before(a.Expires) && a.AcceptedEvent == "" &&
		(a.Status == "EXPIRED" && a.Replacement == "" || a.Status == "CLOSED" && a.Replacement == in.Method)
}

type replacementRecord struct {
	paymentReplacement
	owner, code, service, environment, intent, digest string
	reference                                         string
	payable, expires                                  int64
	applied                                           bool
}

func readReplacement(ctx context.Context, db orderReader, id string, version int64) (rec replacementRecord, err error) {
	err = db.QueryRowContext(ctx, `SELECT order_version,base_amount,attempt_id,payment_method,customer_id,order_code,
		service_type,environment,idempotency_key,request_hash,reference_id,payable_amount,expires_at_us,applied_at IS NOT NULL
		FROM order_payment_replacements WHERE order_id=? AND order_version=?`, id, version).Scan(
		&rec.Version, &rec.Base, &rec.Attempt, &rec.Method, &rec.owner, &rec.code, &rec.service, &rec.environment,
		&rec.intent, &rec.digest, &rec.reference, &rec.payable, &rec.expires, &rec.applied)
	return
}

func (rec replacementRecord) matchesOrder(o paymentOrder, in paymentReplacement) bool {
	return rec.paymentReplacement == in && rec.owner == o.User && rec.code == o.Code && rec.service == o.Service &&
		rec.Base == o.Base && rec.environment == os.Getenv("APP_ENV") && rec.intent == o.Intent && rec.digest == o.Digest
}

func (rec replacementRecord) matchesAttempt(a paygAttempt) bool {
	return rec.reference == a.Reference && rec.payable == a.Payable && rec.expires == a.Expires.UnixMicro()
}

func (rec replacementRecord) replay(o paymentOrder, in paymentReplacement) bool {
	if !rec.applied || !rec.matchesOrder(o, in) || o.Version != in.Version+1 || o.Method != in.Method || !o.Unassigned || o.Discount != 0 {
		return false
	}
	return o.freshBill() || o.Method == "CASH" && o.Status == "SEARCHING_DRIVER" && o.Paid == "UNPAID"
}

var errReplacementConflict = errors.New("payment replacement conflict")

// An EXPIRED read reserves the exact request. Only the corresponding terminal
// CLOSED proof may apply it, including after a lost response or process restart.
func (s *Server) saveReplacement(ctx context.Context, o paymentOrder, in paymentReplacement, a paygAttempt) (bool, error) {
	if !s.paymentSimulator() || !in.matches(o, a) {
		return false, errReplacementConflict
	}
	offer := s.offerSeconds
	if a.Status == "CLOSED" && in.Method == "CASH" {
		offer = s.getIntSetting(ctx, "driver_offer_seconds", offer)
	}
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return false, err
	}
	defer tx.Rollback()
	current, err := readPaymentOrder(ctx, tx, o.ID, true)
	if err != nil {
		return false, err
	}
	rec, err := readReplacement(ctx, tx, o.ID, in.Version)
	missing := errors.Is(err, sql.ErrNoRows)
	if err != nil && !missing {
		return false, err
	}
	if !missing && (!rec.matchesOrder(current, in) || !rec.matchesAttempt(a)) {
		return false, errReplacementConflict
	}
	if rec.replay(current, in) {
		return true, nil
	}
	if current != o || rec.applied || missing && a.Status == "CLOSED" {
		return false, errReplacementConflict
	}
	evidence, err := readPaymentEvidence(ctx, tx, o.ID)
	if err != nil {
		return false, err
	}
	if evidence.Legacy || evidence.Review || evidence.Received {
		return false, errReplacementConflict
	}
	if missing {
		_, err = tx.ExecContext(ctx, `INSERT INTO order_payment_replacements(order_id,order_version,attempt_id,payment_method,
			base_amount,customer_id,order_code,service_type,environment,idempotency_key,request_hash,reference_id,payable_amount,expires_at_us)
			VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)`, o.ID, in.Version, a.ID, in.Method, o.Base, o.User, o.Code, o.Service,
			a.Environment, o.Intent, o.Digest, a.Reference, a.Payable, a.Expires.UnixMicro())
		if err != nil {
			return false, err
		}
	}
	if a.Status == "EXPIRED" {
		return false, tx.Commit()
	}
	status, paid, expiry := resolveInitialOrderStateForAmount(o.Service, in.Method, o.Base, time.Now(), offer)
	if _, err = tx.ExecContext(ctx, `UPDATE orders SET payment_method=?,status=?,payment_status=?,offer_expires_at=?,
		order_version=order_version+1 WHERE id=?`, in.Method, status, paid, expiry, o.ID); err != nil {
		return false, err
	}
	if _, err = tx.ExecContext(ctx, `UPDATE order_payment_replacements SET applied_at=CURRENT_TIMESTAMP(6)
		WHERE order_id=? AND order_version=?`, o.ID, in.Version); err != nil {
		return false, err
	}
	return true, tx.Commit()
}

func (s *Server) replacePayment(ctx context.Context, o paymentOrder, in paymentReplacement) error {
	if o.Version == in.Version+1 {
		rec, err := readReplacement(ctx, s.db, o.ID, in.Version)
		if err != nil {
			return err
		}
		if rec.replay(o, in) {
			return nil
		}
		return errReplacementConflict
	}
	if !o.freshBill() || o.Version != in.Version || o.Base != in.Base || in.Method == "CASH" && o.Service == "FLEX_FOOD" {
		return errReplacementConflict
	}
	evidence, err := readPaymentEvidence(ctx, s.db, o.ID)
	if err != nil {
		return err
	}
	if evidence.Legacy || evidence.Review || evidence.Received {
		return errReplacementConflict
	}
	a, code, err := s.currentPaymentAttempt(ctx, o)
	if code == 404 || code == 409 {
		return errReplacementConflict
	}
	if err != nil {
		return err
	}
	done, err := s.saveReplacement(ctx, o, in, a)
	if err != nil || done {
		return err
	}
	body := map[string]any{
		"purpose": "ORDER_PAYMENT", "environment": a.Environment, "user_id": o.User, "order_code": o.Code,
		"service_type": o.Service, "order_version": o.Version, "base_amount": o.Base, "attempt_id": a.ID, "payment_method": in.Method,
	}
	var closed paygAttempt
	code, err = s.paymentGateway(ctx, http.MethodPost, "/pay/internal/orders/"+url.PathEscape(o.ID)+"/payment-replacement", body, &closed)
	if code == 409 || code == 404 {
		return errReplacementConflict
	}
	if err != nil {
		// The simulator may have committed despite a timeout. Read, never
		// authorize another instrument on the strength of an unknown result.
		closed, _, err = s.currentPaymentAttempt(ctx, o)
		if err != nil {
			return err
		}
	}
	if closed.Status != "CLOSED" {
		return errors.New("unconfirmed payment closure")
	}
	_, err = s.saveReplacement(ctx, o, in, closed)
	return err
}

func (s *Server) reconcileReplacement(ctx context.Context, o paymentOrder, a paygAttempt) string {
	in := paymentReplacement{Version: a.Version, Base: a.Base, Attempt: a.ID, Method: a.Replacement}
	if a.Version == o.Version {
		// Resume only a decision already recorded by this customer. The caller
		// must refresh the order before preparing a bill for the new version.
		if _, err := s.saveReplacement(ctx, o, in, a); err == nil && in.Method == "CASH" {
			return "ENDED"
		}
		return "UNKNOWN"
	}
	old := o
	old.Version = a.Version
	if in.Method == "QRIS" && in.matches(old, a) && o.Version == a.Version+1 {
		rec, err := readReplacement(ctx, s.db, o.ID, a.Version)
		if err == nil && rec.replay(o, in) && rec.matchesAttempt(a) {
			return "NOT_AVAILABLE"
		}
	}
	return "UNKNOWN"
}

func (s *Server) handlePaymentReplacement(w http.ResponseWriter, r *http.Request, id string) {
	w.Header().Set("Cache-Control", "no-store")
	if r.Method != http.MethodPost {
		authError(w, 405, "Metode tidak didukung")
		return
	}
	if !s.paymentSimulator() || s.db == nil {
		authError(w, 503, "Penggantian pembayaran tidak tersedia")
		return
	}
	customer, ok := s.orderCustomer(w, r)
	if !ok {
		return
	}
	var in paymentReplacement
	if !decodePaymentBody(w, r, &in) {
		return
	}
	if !paymentToken.MatchString(id) || len(id) > 36 || !in.valid() {
		authError(w, 400, "Isi penggantian pembayaran tidak valid")
		return
	}
	o, err := readPaymentOrder(r.Context(), s.db, id, false)
	if errors.Is(err, sql.ErrNoRows) || err == nil && (o.ID != id || o.User != customer) {
		authError(w, 403, "Pesanan bukan milik akun ini")
		return
	}
	if err == nil {
		err = s.replacePayment(r.Context(), o, in)
	}
	if errors.Is(err, errReplacementConflict) || errors.Is(err, sql.ErrNoRows) {
		authError(w, 409, "Tagihan berubah atau perlu diperiksa")
		return
	}
	if err != nil {
		authError(w, 503, "Hasil penggantian belum diketahui. Periksa pembayaran kembali.")
		return
	}
	status, _, _ := resolveInitialOrderState(o.Service, in.Method, time.Now(), s.offerSeconds)
	writeJSON(w, 200, map[string]any{"order_id": id, "order_version": in.Version + 1, "payment_method": in.Method, "status": status})
}
