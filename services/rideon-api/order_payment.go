package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strings"
	"time"
)

var paymentToken = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$`)

func paymentQAEnabled() bool {
	env := os.Getenv("APP_ENV")
	return (env == "qa" || env == "test") && os.Getenv("RIDEON_STAGE3_QA") == "1"
}

func (s *Server) paymentSimulator() bool {
	return paymentQAEnabled() && len(s.paygWebhookSecret) >= 16 && s.paygWebhookSecret != "rideon-payg-internal-secret"
}

func ensurePaymentSchema(db *sql.DB) error {
	_, err := db.Exec(`CREATE TABLE IF NOT EXISTS order_payment_inbox (
   event_id VARCHAR(128) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
   order_id VARCHAR(36) NOT NULL,
   attempt_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
   reference_id VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
   user_id CHAR(36) NOT NULL,
   order_version BIGINT NOT NULL,
   environment VARCHAR(8) NOT NULL,
   base_amount BIGINT NOT NULL,
   payable_amount BIGINT NOT NULL,
   received_amount BIGINT NOT NULL,
   received_at DATETIME(6) NOT NULL,
   disposition ENUM('APPLIED','REVIEW') NOT NULL,
   reason VARCHAR(32) NOT NULL,
   processed_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
   INDEX order_payment_events(order_id,disposition),
   FOREIGN KEY(order_id) REFERENCES orders(id)
 ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`)
	if err != nil {
		return err
	}
	return ensurePaymentReplacementSchema(db)
}

type paygAttempt struct {
	ID            string    `json:"id"`
	Reference     string    `json:"reference_id"`
	Order         string    `json:"order_id"`
	User          string    `json:"user_id"`
	Code          string    `json:"order_code"`
	Service       string    `json:"service_type"`
	Version       int64     `json:"order_version"`
	Method        string    `json:"payment_method"`
	Environment   string    `json:"environment"`
	Status        string    `json:"status"`
	Now           time.Time `json:"server_time"`
	Expires       time.Time `json:"expires_at"`
	Base          int64     `json:"base_amount"`
	Unique        int64     `json:"unique_code"`
	Payable       int64     `json:"payable_amount"`
	Replacement   string    `json:"replacement_method,omitempty"`
	AcceptedEvent string    `json:"accepted_event_id,omitempty"`
}

type paymentEvent struct {
	Event       string `json:"event_id"`
	Attempt     string `json:"attempt_id"`
	Order       string `json:"order_id"`
	User        string `json:"user_id"`
	Reference   string `json:"reference_id"`
	Version     int64  `json:"order_version"`
	Purpose     string `json:"purpose"`
	Amount      int64  `json:"amount"`
	Environment string `json:"environment"`
}

type paygReceipt struct {
	Event       string      `json:"event_id"`
	Amount      int64       `json:"received_amount"`
	At          time.Time   `json:"received_at"`
	Disposition string      `json:"disposition"`
	Attempt     paygAttempt `json:"attempt"`
}

var paygHTTP = &http.Client{Timeout: 4 * time.Second, Transport: &http.Transport{Proxy: nil}, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

func (s *Server) paymentGateway(ctx context.Context, method, path string, body any, out any) (int, error) {
	target, err := url.Parse(s.paygBaseURL)
	if err != nil {
		return 0, err
	}
	host := target.Hostname()
	if !s.paymentSimulator() || (target.Scheme != "http" && target.Scheme != "https") || (host != "localhost" && host != "payg" && !net.ParseIP(host).IsLoopback()) || target.User != nil || (target.Path != "" && target.Path != "/") || target.RawQuery != "" || target.Fragment != "" {
		return 0, errors.New("payment simulator unavailable")
	}
	var input io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			return 0, err
		}
		input = bytes.NewReader(raw)
	}
	req, err := http.NewRequestWithContext(ctx, method, strings.TrimRight(target.String(), "/")+path, input)
	if err != nil {
		return 0, err
	}
	req.Header.Set("X-PayG-Secret", s.paygWebhookSecret)
	req.Header.Set("Content-Type", "application/json")
	resp, err := paygHTTP.Do(req)
	if err != nil {
		return 0, err
	}
	defer resp.Body.Close()
	if resp.Header.Get("X-RideOn-Payment-Contract") != "order-simulator-v1" {
		return 0, errors.New("payment simulator contract not verified")
	}
	if resp.StatusCode != 200 && resp.StatusCode != 201 {
		return resp.StatusCode, errors.New("payment simulator did not return data")
	}
	raw, err := io.ReadAll(io.LimitReader(resp.Body, 16385))
	if err != nil || len(raw) > 16384 || json.Unmarshal(raw, out) != nil {
		return 0, errors.New("invalid payment simulator response")
	}
	return resp.StatusCode, nil
}

type paymentOrder struct {
	ID, User, Code, Service, Method, Status, Paid string
	Intent, Digest                                string
	Base, Version, Discount                       int64
	ZeroDue, Unassigned                           bool
}

// A default zero on a historical row is not evidence of a zero-due checkout.
const orderZeroDueSQL = `(o.total_customer_pay=0 AND o.discount_amount>0 AND o.idempotency_key IS NOT NULL)`

func readPaymentOrder(ctx context.Context, db orderReader, id string, lock bool) (o paymentOrder, err error) {
	q := `SELECT id,customer_id,order_code,service_type,payment_method,status,payment_status,total_customer_pay,order_version,` + orderZeroDueSQL + `,
		COALESCE(idempotency_key,''),COALESCE(request_hash,''),discount_amount,
		driver_id IS NULL AND driver_snapshot_id IS NULL AND accepted_at IS NULL AND completed_at IS NULL FROM orders o WHERE id=?`
	if lock {
		q += " FOR UPDATE"
	}
	err = db.QueryRowContext(ctx, q, id).Scan(&o.ID, &o.User, &o.Code, &o.Service, &o.Method, &o.Status, &o.Paid, &o.Base, &o.Version, &o.ZeroDue, &o.Intent, &o.Digest, &o.Discount, &o.Unassigned)
	return
}

func (o paymentOrder) eligible() bool {
	return o.Method == "QRIS" && o.Base > 0 && o.Status == "CREATED" && o.Paid == "PENDING" && (o.Service == "FLEX_FOOD" || o.Service == "RIDE_MOTOR" || o.Service == "RIDE_MOBIL")
}

func (o paymentOrder) matches(a paygAttempt) bool {
	return a.Order == o.ID && a.User == o.User && a.Code == o.Code && a.Service == o.Service && a.Method == o.Method && a.Version == o.Version && a.Base == o.Base && a.valid()
}

func (a paygAttempt) valid() bool {
	return paymentToken.MatchString(a.ID) && len(a.ID) <= 64 && paymentToken.MatchString(a.Reference) && len(a.Reference) <= 64 && a.Environment == os.Getenv("APP_ENV") && a.Method == "QRIS" && a.Base > 0 && a.Unique > 0 && a.Unique <= 999 && a.Payable > a.Base && a.Payable-a.Base == a.Unique && !a.Now.IsZero() && !a.Expires.IsZero()
}

func decodePaymentBody(w http.ResponseWriter, r *http.Request, out any) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192))
	d.DisallowUnknownFields()
	if d.Decode(out) != nil || d.Decode(new(any)) != io.EOF {
		authError(w, 400, "Isi permintaan pembayaran tidak valid")
		return false
	}
	return true
}

type paymentEvidence struct {
	Legacy, Review, Received bool
}

func readPaymentEvidence(ctx context.Context, db orderReader, id string) (e paymentEvidence, err error) {
	// Only reviews of a provably retired instrument are independent of the new bill.
	// A second receipt on a paid attempt still needs to surface as REVIEW.
	err = db.QueryRowContext(ctx, `SELECT
		EXISTS(SELECT 1 FROM qris_transactions WHERE order_id=?),
		EXISTS(SELECT 1 FROM order_payment_inbox i WHERE i.order_id=? AND i.disposition='REVIEW'
			AND NOT EXISTS(SELECT 1 FROM order_payment_replacements r WHERE r.order_id=i.order_id
				AND r.order_version=i.order_version AND r.attempt_id=i.attempt_id AND r.environment=i.environment
				AND (r.applied_at IS NOT NULL OR i.reason='ATTEMPT_CLOSED'))),
		EXISTS(SELECT 1 FROM order_payment_inbox WHERE order_id=? AND disposition='APPLIED')
			OR EXISTS(SELECT 1 FROM order_cash_receipts WHERE order_id=?)
			OR EXISTS(SELECT 1 FROM order_settlement_posts WHERE order_id=?)`, id, id, id, id, id).Scan(&e.Legacy, &e.Review, &e.Received)
	return
}

func (s *Server) paymentRecorded(ctx context.Context, o paymentOrder) bool {
	var ok bool
	err := s.db.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM orders o WHERE o.id=? AND o.customer_id=? AND o.order_version=?
		AND o.payment_status='PAID' AND o.total_customer_pay>0 AND (
		(o.payment_method='QRIS' AND EXISTS(SELECT 1 FROM order_payment_inbox i WHERE i.order_id=o.id AND i.user_id=o.customer_id
			AND i.disposition='APPLIED' AND i.environment=? AND i.order_version>0 AND i.order_version<o.order_version
			AND i.base_amount=o.total_customer_pay AND i.received_amount=i.payable_amount AND i.payable_amount-i.base_amount BETWEEN 1 AND 999))
		OR (o.payment_method='CASH' AND EXISTS(SELECT 1 FROM order_cash_receipts c WHERE c.order_id=o.id AND c.driver_id=o.driver_id
			AND c.order_version<o.order_version AND c.amount=o.total_customer_pay))))`, o.ID, o.User, o.Version, os.Getenv("APP_ENV")).Scan(&ok)
	return err == nil && ok
}

func (s *Server) currentPaymentAttempt(ctx context.Context, o paymentOrder) (paygAttempt, int, error) {
	var a paygAttempt
	path := "/pay/internal/orders/" + url.PathEscape(o.ID) + "/payment?user_id=" + url.QueryEscape(o.User)
	code, err := s.paymentGateway(ctx, http.MethodGet, path, nil, &a)
	return a, code, err
}

func (s *Server) handleOrderPayment(w http.ResponseWriter, r *http.Request, id string) {
	w.Header().Set("Cache-Control", "no-store")
	if s.db == nil {
		authError(w, 503, "Pembayaran tidak tersedia")
		return
	}
	customer, ok := s.orderCustomer(w, r)
	if !ok {
		return
	}
	if !paymentToken.MatchString(id) || len(id) > 36 {
		authError(w, 400, "Identitas pembayaran tidak valid")
		return
	}
	ctx := r.Context()
	o, err := readPaymentOrder(ctx, s.db, id, false)
	if errors.Is(err, sql.ErrNoRows) || err == nil && (o.User != customer || o.ID != id) {
		authError(w, 403, "Pesanan bukan milik akun ini")
		return
	}
	if err != nil {
		authError(w, 503, "Tagihan tidak dapat diperiksa")
		return
	}
	evidence, err := readPaymentEvidence(ctx, s.db, id)
	if err != nil {
		authError(w, 503, "Pembayaran tidak dapat diperiksa")
		return
	}
	summary := func(status string) {
		writeJSON(w, 200, map[string]any{"payment": map[string]any{"status": status, "simulated": true}})
	}
	if r.Method == http.MethodGet {
		switch {
		case evidence.Review:
			summary("REVIEW")
			return
		case o.Paid == "PAID" && o.Base > 0:
			if s.paymentRecorded(ctx, o) {
				summary("PAID")
			} else {
				summary("UNKNOWN")
			}
			return
		case o.ZeroDue:
			summary("ZERO")
			return
		case o.Base == 0:
			summary("UNKNOWN")
			return
		case !o.eligible():
			summary("ENDED")
			return
		case evidence.Legacy || evidence.Received:
			summary("REVIEW")
			return
		}
	}
	if !s.paymentSimulator() {
		summary("UNKNOWN")
		return
	}
	var a paygAttempt
	if r.Method == http.MethodGet {
		var code int
		a, code, err = s.currentPaymentAttempt(ctx, o)
		if code == 404 && o.freshBill() && o.Version == 1 {
			summary("NOT_AVAILABLE")
			return
		}
		if err != nil {
			summary("UNKNOWN")
			return
		}
	} else {
		var in struct {
			Version int64  `json:"order_version"`
			Base    int64  `json:"base_amount"`
			Key     string `json:"idempotency_key"`
		}
		if !decodePaymentBody(w, r, &in) {
			return
		}
		if evidence.Legacy || evidence.Review || evidence.Received || !o.freshBill() || in.Version != o.Version || in.Base != o.Base || len(in.Key) < 16 || !paymentToken.MatchString(in.Key) {
			authError(w, 409, "Tagihan berubah atau perlu diperiksa")
			return
		}
		body := map[string]any{"purpose": "ORDER_PAYMENT", "order_id": id, "user_id": o.User, "order_code": o.Code, "service_type": o.Service, "order_version": in.Version, "base_amount": in.Base, "idempotency_key": in.Key}
		code, err := s.paymentGateway(ctx, "POST", "/pay/qris/generate", body, &a)
		if err != nil {
			if code == 409 {
				authError(w, 409, "Percobaan sudah ada atau isinya berbeda")
			} else {
				summary("UNKNOWN")
			}
			return
		}
	}
	// PayG HTTP runs without a database lock. Recheck after it returns.
	latest, err := readPaymentOrder(ctx, s.db, id, false)
	if err != nil || latest != o {
		summary("UNKNOWN")
		return
	}
	if a.Status == "CLOSED" && r.Method == http.MethodGet {
		summary(s.reconcileReplacement(ctx, o, a))
		return
	}
	if !o.matches(a) {
		summary("REVIEW")
		return
	}
	switch a.Status {
	case "PENDING":
		if !a.Now.Before(a.Expires) {
			a.Status = "EXPIRED"
		}
	case "RECEIVED", "PAID":
		// A gateway status is not proof that the order transaction committed.
		if r.Method == http.MethodGet && paymentToken.MatchString(a.AcceptedEvent) {
			s.reconcilePaymentReceipt(ctx, a)
		}
		summary("UNKNOWN")
		return
	case "EXPIRED", "REVIEW":
	default:
		summary("REVIEW")
		return
	}
	writeJSON(w, 200, map[string]any{"payment": struct {
		paygAttempt
		Simulated bool `json:"simulated"`
	}{a, true}})
}

func (s *Server) applyPaymentEvent(w http.ResponseWriter, r *http.Request, in paymentEvent) {
	code, result := s.processPaymentEvent(r.Context(), in)
	if code != http.StatusOK {
		authError(w, code, result)
		return
	}
	writeJSON(w, 200, map[string]string{"event_id": in.Event, "disposition": result})
}

// Polling can recover an exhausted or delayed outbox delivery. The event ID is
// only a hint: use exactly the same verified receipt and inbox as the callback.
func (s *Server) reconcilePaymentReceipt(ctx context.Context, a paygAttempt) {
	s.processPaymentEvent(ctx, paymentEvent{Event: a.AcceptedEvent, Attempt: a.ID, Order: a.Order, User: a.User,
		Reference: a.Reference, Version: a.Version, Purpose: "ORDER_PAYMENT", Amount: a.Payable, Environment: a.Environment})
}

func (s *Server) processPaymentEvent(ctx context.Context, in paymentEvent) (int, string) {
	if !s.paymentSimulator() || in.Environment != os.Getenv("APP_ENV") || s.db == nil {
		return 409, "Kontrak pembayaran tidak aktif"
	}
	if !paymentToken.MatchString(in.Event) || !paymentToken.MatchString(in.Attempt) || !paymentToken.MatchString(in.Reference) || !paymentToken.MatchString(in.Order) || !paymentToken.MatchString(in.User) || in.Amount <= 0 || in.Version <= 0 {
		return 400, "Identitas event tidak lengkap"
	}
	var receipt paygReceipt
	code, err := s.paymentGateway(ctx, "GET", "/pay/internal/order-events/"+url.PathEscape(in.Event), nil, &receipt)
	if err != nil {
		if code == 404 {
			return 409, "Bukti event belum tersedia"
		}
		return 503, "Bukti event tidak dapat diperiksa"
	}
	a := receipt.Attempt
	if !a.valid() || receipt.Event != in.Event || receipt.Amount != in.Amount || a.ID != in.Attempt || a.Order != in.Order || a.User != in.User || a.Reference != in.Reference || a.Version != in.Version || receipt.At.IsZero() || (receipt.Disposition != "ACCEPTED" && receipt.Disposition != "REVIEW") {
		return 409, "Event berbeda dari bukti PayG"
	}
	// Resolve the offer configuration without a transaction/connection held.
	offer := s.getIntSetting(ctx, "driver_offer_seconds", s.offerSeconds)
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		return 503, "Pencatatan event tertunda"
	}
	defer tx.Rollback()
	o, err := readPaymentOrder(ctx, tx, in.Order, true)
	if err != nil {
		return 503, "Pesanan event tidak tersedia"
	}
	var prior paymentEvent
	var d string
	err = tx.QueryRowContext(ctx, `SELECT order_id,user_id,attempt_id,reference_id,order_version,received_amount,environment,disposition FROM order_payment_inbox WHERE event_id=?`, in.Event).Scan(&prior.Order, &prior.User, &prior.Attempt, &prior.Reference, &prior.Version, &prior.Amount, &prior.Environment, &d)
	if err == nil {
		prior.Event, prior.Purpose = in.Event, in.Purpose
		if prior != in {
			return 409, "Event sudah dicatat dengan isi berbeda"
		}
		return 200, d
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return 503, "Event tidak dapat diperiksa"
	}
	disposition, reason := "REVIEW", "PAYG_REVIEW"
	switch {
	case a.Status == "CLOSED":
		reason = "ATTEMPT_CLOSED"
	case !o.matches(a):
		reason = "BILL_CHANGED"
	case !o.freshBill():
		reason = "ORDER_NOT_PAYABLE"
	case !receipt.At.Before(a.Expires):
		reason = "LATE"
	case a.Payable != in.Amount:
		reason = "AMOUNT_MISMATCH"
	case receipt.Disposition == "ACCEPTED" && (a.Status == "RECEIVED" || a.Status == "PENDING" || a.Status == "PAID"):
		evidence, err := readPaymentEvidence(ctx, tx, o.ID)
		if err != nil {
			return 503, "Bukti pembayaran tidak dapat diperiksa"
		}
		if evidence.Legacy || evidence.Received {
			reason = "PAYMENT_CONFLICT"
		} else {
			disposition, reason = "APPLIED", "MATCHED"
		}
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO order_payment_inbox(event_id,order_id,attempt_id,reference_id,user_id,order_version,environment,base_amount,payable_amount,received_amount,received_at,disposition,reason) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)`, in.Event, in.Order, in.Attempt, in.Reference, in.User, in.Version, in.Environment, a.Base, a.Payable, in.Amount, receipt.At.UTC(), disposition, reason)
	if err != nil {
		return 503, "Pencatatan event tertunda"
	}
	var next string
	if disposition == "APPLIED" {
		next = "WAITING_STORE_CONFIRM"
		var expires any
		if o.Service != "FLEX_FOOD" {
			next = "SEARCHING_DRIVER"
			expires = time.Now().Add(time.Duration(offer) * time.Second)
		}
		if _, err = tx.ExecContext(ctx, `UPDATE orders SET payment_status='PAID',status=?,offer_expires_at=?,order_version=order_version+1 WHERE id=?`, next, expires, o.ID); err != nil {
			return 503, "Pencatatan event tertunda"
		}
	}
	if disposition == "REVIEW" {
		if _, err = tx.ExecContext(ctx, `INSERT INTO order_refund_cases(payment_event_id,order_id,reason) VALUES(?,?,?)`, in.Event, in.Order, reason); err != nil {
			return 503, "Pemeriksaan pembayaran belum tersimpan"
		}
	}
	if err = tx.Commit(); err != nil {
		return 503, "Pencatatan event tertunda"
	}
	// SQL order becomes discoverable on polling after commit. Simulator has no external notification dependency.
	return 200, disposition
}

func (s *Server) handleInternalQRISPaid(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		authError(w, 405, "Metode tidak didukung")
		return
	}
	if s.paygWebhookSecret == "" || !hmac.Equal([]byte(s.paygWebhookSecret), []byte(r.Header.Get("X-PayG-Secret"))) {
		authError(w, 401, "Callback tidak sah")
		return
	}
	var in paymentEvent
	if !decodePaymentBody(w, r, &in) {
		return
	}
	switch in.Purpose {
	case "ORDER_PAYMENT":
		s.applyPaymentEvent(w, r, in)
	case "DRIVER_TOPUP":
		// Legacy top-up notification only; it cannot change orders or wallets here.
		if in.User == "" || in.Amount <= 0 {
			authError(w, 400, "Top-up tidak valid")
			return
		}
		user := in.User
		if s.db != nil {
			var resolved string
			if s.db.QueryRowContext(r.Context(), `SELECT user_id FROM drivers WHERE id=?`, user).Scan(&resolved) == nil {
				user = resolved
			}
		}
		s.notifyUserAsync(user, "Top-Up Saldo Berhasil", "Top-up QRIS telah tercatat.", "", "")
		writeJSON(w, 200, map[string]string{"purpose": "DRIVER_TOPUP"})
	default:
		authError(w, 400, "Tujuan pembayaran tidak valid")
	}
}
