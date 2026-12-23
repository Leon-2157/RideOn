package main

import (
	"context"
	"crypto/hmac"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strings"
	"time"

	"github.com/go-sql-driver/mysql"
)

func openOrderDB(dsn, env string) (*sql.DB, error) {
	if env != "qa" && env != "test" {
		return nil, errors.New("ORDER simulator requires APP_ENV=qa or test")
	}
	cfg, err := mysql.ParseDSN(dsn)
	if err != nil || cfg.DBName != "payg_order_"+env || cfg.Net != "unix" || cfg.Addr != "/var/run/mysqld/mysqld.sock" || len(cfg.Params) != 0 {
		return nil, errors.New("PAYG_ORDER_DSN must select the dedicated payg_order_<APP_ENV> database")
	}
	cfg.ParseTime = true
	cfg.Loc = time.UTC
	cfg.MultiStatements = false
	conn, err := mysql.NewConnector(cfg)
	if err != nil {
		return nil, err
	}
	return sql.OpenDB(conn), nil
}

func serveOrderSimulator(port, dsn string) error {
	env := os.Getenv("APP_ENV")
	secret := strings.TrimSpace(os.Getenv("PAYG_WEBHOOK_SECRET"))
	simulator := strings.TrimSpace(os.Getenv("PAYG_SIMULATOR_SECRET"))
	if len(secret) < 16 || len(simulator) < 16 || simulator == secret || secret == defaultWebhookSecret || simulator == defaultWebhookSecret {
		return errors.New("configure distinct non-default PAYG_WEBHOOK_SECRET and PAYG_SIMULATOR_SECRET (16+ characters)")
	}
	target, err := url.Parse(os.Getenv("RIDEON_API_INTERNAL_URL"))
	if err != nil || !internalOrderTarget(target) {
		return errors.New("RIDEON_API_INTERNAL_URL must be a loopback or rideon-api HTTP(S) origin")
	}
	db, err := openOrderDB(dsn, env)
	if err != nil {
		return err
	}
	defer db.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	var isolated bool
	if err = db.QueryRowContext(ctx, `SELECT @@skip_networking=1 AND @@hostname='rideon-stage3' AND COUNT(*)=1 AND MIN(BINARY marker)=BINARY 'synthetic-stage3-541aa8f' FROM stage3_qa_marker`).Scan(&isolated); err != nil || !isolated {
		return errors.New("ORDER database is not the isolated Stage 3 QA instance")
	}
	if err := checkOrderSchema(ctx, db); err != nil {
		return err
	}
	s := &Server{db: db, webhookSecret: secret, simulatorSecret: simulator, environment: env, rideonInternalURL: strings.TrimRight(target.String(), "/"), expireMinutes: 15}
	work, stop := context.WithCancel(context.Background())
	defer stop()
	go s.runOrderOutbox(work)
	log.Printf("[PAYG] %s ORDER simulator only, listening on :%s", env, port)
	server := http.Server{Addr: "127.0.0.1:" + port, Handler: s.orderRoutes(), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 15 * time.Second}
	return server.ListenAndServe()
}

func checkOrderSchema(ctx context.Context, db *sql.DB) error {
	// The outbox, allocation and receipt paths depend on transactions and row locks.
	// A table name alone is not enough to accept payments on a partial install.
	tables := []struct{ name, columns string }{
		{"payg_order_allocation", "id"},
		{"payg_order_heads", "order_id,user_id,attempt_id"},
		{"payg_order_attempts", "id,reference_id,order_id,user_id,order_version,idempotency_key,order_code,service_type,payment_method,environment,base_amount,unique_code,payable_amount,status,created_at,expires_at"},
		{"payg_order_events", "event_id,attempt_id,received_amount,disposition,received_at,delivery_count,next_delivery_at,ack_disposition,ack_at"},
		{"payg_order_replacements", "attempt_id,payment_method,closed_at"},
		{"payg_order_simulated_refunds", "event_id,refund_id,refund_amount,confirmed_at"},
		{"payg_order_refund_parts", "idempotency_key,event_id,refund_id,refund_amount,cumulative_amount,confirmed_at"},
	}
	var args []any
	for _, table := range tables {
		args = append(args, table.name)
		rows, err := db.QueryContext(ctx, "SELECT "+table.columns+" FROM "+table.name+" LIMIT 0")
		if err != nil || rows.Close() != nil {
			return errors.New("ORDER database not ready: verify services/payg/order_schema.sql in the dedicated database")
		}
	}
	var count int
	if err := db.QueryRowContext(ctx, `
		SELECT COUNT(*) FROM information_schema.tables
		WHERE table_schema=DATABASE() AND engine='InnoDB'
		  AND table_name IN (`+strings.TrimSuffix(strings.Repeat("?,", len(args)), ",")+`)
	`, args...).Scan(&count); err != nil || count != len(tables) {
		return errors.New("ORDER database not ready: all simulator tables must use InnoDB")
	}
	return nil
}

func internalOrderTarget(u *url.URL) bool {
	host := u.Hostname()
	ip := net.ParseIP(host)
	return (u.Scheme == "http" || u.Scheme == "https") && (host == "rideon-api" || host == "localhost" || ip.IsLoopback()) && u.User == nil && (u.Path == "" || u.Path == "/") && u.RawQuery == "" && u.Fragment == ""
}

func (s *Server) orderRoutes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", s.handleHealth)
	mux.HandleFunc("GET /pay/health", s.handleHealth)
	mux.HandleFunc("POST /pay/qris/generate", s.orderAuth(s.webhookSecret, s.generateOrder))
	mux.HandleFunc("GET /pay/internal/order-ready", s.orderAuth(s.webhookSecret, s.orderReady))
	mux.HandleFunc("GET /pay/internal/orders/{id}/payment", s.orderAuth(s.webhookSecret, s.getOrderAttempt))
	mux.HandleFunc("POST /pay/internal/orders/{id}/payment-replacement", s.orderAuth(s.webhookSecret, s.replaceOrderAttempt))
	mux.HandleFunc("GET /pay/internal/order-events/{id}", s.orderAuth(s.webhookSecret, s.getOrderEvent))
	mux.HandleFunc("POST /pay/internal/simulated-refund/{id}", s.orderAuth(s.webhookSecret, s.simulateRefund))
	mux.HandleFunc("POST /pay/internal/order-events", s.orderAuth(s.simulatorSecret, s.confirmOrder))
	mux.HandleFunc("POST /pay/internal/order-events/replay", s.orderAuth(s.simulatorSecret, s.replayOrder))
	return mux
}

func (s *Server) orderReady(w http.ResponseWriter, r *http.Request) {
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	if s.db == nil || s.db.PingContext(ctx) != nil {
		orderError(w, http.StatusServiceUnavailable, "order simulator unavailable")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"environment": s.environment, "ready": true})
}

func (s *Server) orderAuth(secret string, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if (s.environment != "qa" && s.environment != "test") || secret == "" || !hmac.Equal([]byte(secret), []byte(r.Header.Get("X-PayG-Secret"))) {
			orderError(w, 401, "unauthorized")
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-RideOn-Payment-Contract", "order-simulator-v1")
		next(w, r)
	}
}
func orderError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]string{"error": msg})
}
func decodeRequest(w http.ResponseWriter, r *http.Request, out any) bool {
	return decodeJSONRequest(w, r, out, true)
}

func decodeJSONRequest(w http.ResponseWriter, r *http.Request, out any, strict bool) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192))
	if strict {
		d.DisallowUnknownFields()
	}
	if d.Decode(out) != nil || d.Decode(new(any)) != io.EOF {
		orderError(w, 400, "invalid request body")
		return false
	}
	return true
}

var orderToken = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.:-]*$`)

func token(s string, max int) bool { return len(s) <= max && orderToken.MatchString(s) }

var errConflict = errors.New("conflicting intent or event")

func orderFailure(w http.ResponseWriter, err error) {
	var dbErr *mysql.MySQLError
	switch {
	case errors.Is(err, errConflict), errors.As(err, &dbErr) && dbErr.Number == 1062:
		orderError(w, 409, "conflicting intent or event")
	case errors.Is(err, sql.ErrNoRows):
		orderError(w, 404, "attempt or event not found")
	default:
		orderError(w, 503, "order simulator unavailable")
	}
}
