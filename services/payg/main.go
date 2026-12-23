package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"math"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"

	_ "github.com/go-sql-driver/mysql"
	"rideon-payg/internal/qris"
)

const (
	driverTopup          = "DRIVER_TOPUP"
	defaultWebhookSecret = "rideon-payg-internal-secret"
	defaultJWTSecret     = "change-me-rideon-jwt-secret-key-min-32-chars"
)

type Server struct {
	environment       string
	simulatorSecret   string
	mutasiSecret      string
	db                *sql.DB
	webhookSecret     string
	jwtSecret         string
	staticQRIS        string
	expireMinutes     int
	rideonInternalURL string
}

// Select the deployment before opening any legacy DB or registering payment routes.
func simulatorMode(env string, stage3QA, hasOrderDSN bool) (bool, error) {
	if env == "qa" || env == "test" {
		if !hasOrderDSN {
			return false, errors.New("QA/test requires PAYG_ORDER_DSN; legacy PAYG is disabled")
		}
		return true, nil
	}
	if env != "production" || stage3QA || hasOrderDSN {
		return false, errors.New("legacy PAYG requires APP_ENV=production without simulator/QA configuration")
	}
	return false, nil
}

func main() {
	port := getEnv("PORT", "8082")
	env := os.Getenv("APP_ENV")
	orderDSN, hasOrderDSN := os.LookupEnv("PAYG_ORDER_DSN")
	simulate, err := simulatorMode(env, strings.TrimSpace(os.Getenv("RIDEON_STAGE3_QA")) == "1", hasOrderDSN)
	if err != nil {
		log.Fatal("[PAYG] ", err)
	}
	if simulate {
		if err := serveOrderSimulator(port, orderDSN); err != nil {
			log.Fatal("[PAYG] ", err)
		}
		return
	}

	webhookSecret := strings.TrimSpace(os.Getenv("PAYG_WEBHOOK_SECRET"))
	jwtSecret := strings.TrimSpace(os.Getenv("JWT_SECRET"))
	if webhookSecret == "" || webhookSecret == defaultWebhookSecret || jwtSecret == "" || jwtSecret == defaultJWTSecret {
		log.Fatal("[PAYG] production requires explicit non-default PAYG_WEBHOOK_SECRET and JWT_SECRET")
	}
	mutasiSecret := strings.TrimSpace(os.Getenv("MUTASI_WEBHOOK_SECRET"))
	if mutasiSecret == defaultWebhookSecret {
		mutasiSecret = ""
	}
	dbHost := getEnv("DB_HOST", "127.0.0.1")
	dbPort := getEnv("DB_PORT", "3306")
	dbName := getEnv("DB_DATABASE", "rideon_db")
	dbUser := getEnv("DB_USERNAME", "rideon")
	dbPass := getEnv("DB_PASSWORD", "rideon_secret")

	dsn := fmt.Sprintf("%s:%s@tcp(%s:%s)/%s?parseTime=true&loc=Asia%%2FJakarta&charset=utf8mb4",
		dbUser, dbPass, dbHost, dbPort, dbName)

	db, err := sql.Open("mysql", dsn)
	if err != nil {
		log.Fatalf("[PAYG] failed to open mysql connection: %v", err)
	}
	db.SetMaxOpenConns(10)
	db.SetMaxIdleConns(5)
	db.SetConnMaxLifetime(5 * time.Minute)

	expireMin, err := strconv.Atoi(getEnv("QRIS_EXPIRE_MINUTES", "15"))
	if err != nil || expireMin <= 0 {
		expireMin = 15
	}

	srv := &Server{
		db:                db,
		environment:       env,
		webhookSecret:     webhookSecret,
		jwtSecret:         jwtSecret,
		mutasiSecret:      mutasiSecret,
		staticQRIS:        strings.TrimSpace(os.Getenv("PAYG_STATIC_QRIS")),
		expireMinutes:     expireMin,
		rideonInternalURL: strings.TrimRight(getEnv("RIDEON_API_INTERNAL_URL", "http://rideon-api:8080"), "/"),
	}
	ensureQRISSchema(db)

	log.Printf("[PAYG] listening on 0.0.0.0:%s", port)
	if err := http.ListenAndServe("0.0.0.0:"+port, srv.legacyRoutes()); err != nil {
		log.Fatalf("[PAYG] server stopped: %v", err)
	}
}

func (s *Server) legacyRoutes() http.Handler {
	if s.environment != "production" {
		return http.NotFoundHandler()
	}
	mux := http.NewServeMux()
	mux.HandleFunc("/pay/health", s.handleHealth)
	mux.HandleFunc("/health", s.handleHealth)
	mux.HandleFunc("/pay/qris/generate", s.handleGenerateQRIS)
	mux.HandleFunc("/pay/checkout/create", s.handleGenerateQRIS)
	mux.HandleFunc("/pay/qris/webhook", s.handleWebhook)
	mux.HandleFunc("/pay/webhook/macrodroid", s.handleWebhook)
	mux.HandleFunc("/pay/webhook/mutasi", s.handleWebhook)
	mux.HandleFunc("/pay/admin/static-qris", s.handleSaveStaticQRIS)
	mux.HandleFunc("/pay/qris/", s.handleQRISStatusSubtree)

	return corsMiddleware(mux)
}

func corsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization, X-PayG-Secret, X-Webhook-Secret")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusOK)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
	defer cancel()
	if s.db == nil || s.db.PingContext(ctx) != nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"service": "rideon-payg", "database": "disconnected"})
		return
	}
	health := map[string]string{"status": "ok", "service": "rideon-payg", "database": "connected"}
	if s.simulatorSecret != "" && (s.environment == "qa" || s.environment == "test") {
		health["contract"] = "order-simulator-v1"
		health["environment"] = s.environment
	}
	writeJSON(w, http.StatusOK, health)
}

type generateRequest struct {
	Purpose     string  `json:"purpose"`
	OrderID     *string `json:"order_id"`
	UserID      string  `json:"user_id"`
	BaseAmount  int64   `json:"base_amount"`
	Amount      int64   `json:"amount"`
	ReferenceID string  `json:"reference_id"`
}

func (s *Server) hasValidInternalSecret(r *http.Request) bool {
	if s.webhookSecret == "" {
		return false
	}
	return hmac.Equal([]byte(r.Header.Get("X-PayG-Secret")), []byte(s.webhookSecret)) ||
		hmac.Equal([]byte(r.Header.Get("X-Webhook-Secret")), []byte(s.webhookSecret))
}

func (s *Server) canManageTopups(r *http.Request) bool {
	if s.hasValidInternalSecret(r) {
		return true
	}
	_, role, ok := extractBearerJWT(r.Header.Get("Authorization"), s.jwtSecret)
	return ok && strings.EqualFold(role, "ADMIN")
}

func simulatorReference(ref string) bool {
	return strings.HasPrefix(strings.ToUpper(strings.TrimSpace(ref)), "QA-ORDER-")
}

func legacyTopup(purpose string, orderID sql.NullString, ref string) bool {
	return purpose == driverTopup && !orderID.Valid && !simulatorReference(ref)
}

func (s *Server) handleGenerateQRIS(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}

	isInternal := s.hasValidInternalSecret(r)
	jwtUserID, jwtRole, hasJWT := extractBearerJWT(r.Header.Get("Authorization"), s.jwtSecret)
	if !isInternal && !hasJWT {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}

	var req generateRequest
	if !decodeRequest(w, r, &req) {
		return
	}
	if !isInternal && !strings.EqualFold(jwtRole, "ADMIN") {
		req.UserID = jwtUserID
	}

	purpose := strings.ToUpper(strings.TrimSpace(req.Purpose))
	if purpose == "" {
		purpose = driverTopup
	}
	if !legacyTopup(purpose, sql.NullString{Valid: req.OrderID != nil}, req.ReferenceID) {
		orderError(w, http.StatusBadRequest, "legacy checkout supports top-ups only")
		return
	}
	if strings.TrimSpace(req.UserID) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "user_id is required"})
		return
	}
	baseAmount := req.BaseAmount
	if baseAmount <= 0 {
		baseAmount = req.Amount
	}
	if baseAmount <= 0 || baseAmount > math.MaxInt64-999 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "base_amount or amount is out of range"})
		return
	}

	staticTemplate := s.resolveStaticQRIS(r)
	if staticTemplate == "" {
		orderError(w, http.StatusServiceUnavailable, "QRIS tidak tersedia")
		return
	}
	uniqueCode, payableAmount, err := qris.AllocateUniqueCode(r.Context(), s.db, baseAmount)
	if err != nil {
		writeJSON(w, http.StatusConflict, map[string]any{"error": err.Error()})
		return
	}

	expireMin := s.resolveExpireMinutes(r)

	dynamicPayload, err := qris.GenerateDynamicQRIS(staticTemplate, payableAmount)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": err.Error()})
		return
	}
	qrSVG, svgErr := qris.RenderSVG(dynamicPayload)
	if svgErr != nil {
		qrSVG = ""
	}

	txID := newUUIDv4()
	refID := strings.TrimSpace(req.ReferenceID)
	if refID == "" {
		refID = fmt.Sprintf("QRIS-%d-%s", time.Now().Unix(), strings.ToUpper(txID[:6]))
	}
	expiresAt := time.Now().Add(time.Duration(expireMin) * time.Minute)

	_, err = s.db.ExecContext(r.Context(), `
		INSERT INTO qris_transactions (id, reference_id, purpose, order_id, user_id, base_amount, unique_code, amount, qris_payload, status, expires_at)
		VALUES (?, ?, ?, NULL, ?, ?, ?, ?, ?, 'PENDING', ?)
	`, txID, refID, purpose, strings.TrimSpace(req.UserID), baseAmount, uniqueCode, payableAmount, dynamicPayload, expiresAt)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to store qris transaction: " + err.Error()})
		return
	}

	writeJSON(w, http.StatusCreated, map[string]any{
		"id":             txID,
		"reference_id":   refID,
		"purpose":        purpose,
		"order_id":       nil,
		"user_id":        req.UserID,
		"base_amount":    baseAmount,
		"unique_code":    uniqueCode,
		"payable_amount": payableAmount,
		"amount":         payableAmount,
		"qris_payload":   dynamicPayload,
		"qr_svg":         qrSVG,
		"status":         "PENDING",
		"expires_at":     expiresAt.Format(time.RFC3339),
	})
}

func (s *Server) handleSaveStaticQRIS(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if !s.canManageTopups(r) {
		orderError(w, http.StatusUnauthorized, "Unauthorized")
		return
	}
	var body struct {
		StaticQRIS string `json:"static_qris"`
	}
	if !decodeRequest(w, r, &body) {
		return
	}
	val := strings.TrimSpace(body.StaticQRIS)
	if len(val) < 20 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "static_qris is invalid"})
		return
	}
	_, err := s.db.ExecContext(r.Context(), `
		INSERT INTO system_settings (`+"`key`"+`, value, updated_at)
		VALUES ('payg_static_qris', ?, NOW())
		ON DUPLICATE KEY UPDATE value = VALUES(value), updated_at = NOW()
	`, val)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "saved": true})
}

func (s *Server) handleQRISStatusSubtree(w http.ResponseWriter, r *http.Request) {
	trimmed := strings.TrimPrefix(r.URL.Path, "/pay/qris/")
	parts := strings.Split(strings.Trim(trimmed, "/"), "/")
	// Keep the team's bare-reference GET alias along with /status.
	if parts[0] == "" || len(parts) > 2 || len(parts) == 2 && parts[1] != "status" && parts[1] != "confirm" {
		orderError(w, http.StatusNotFound, "QRIS route not found")
		return
	}
	if len(parts) == 2 && parts[1] == "confirm" {
		if r.Method != http.MethodPost {
			orderError(w, http.StatusMethodNotAllowed, "Method not allowed")
			return
		}
		if !s.canManageTopups(r) {
			orderError(w, http.StatusUnauthorized, "Unauthorized")
			return
		}
		s.confirmTopup(w, r, parts[0], 0, "admin-manual", true)
		return
	}
	if r.Method != http.MethodGet {
		orderError(w, http.StatusMethodNotAllowed, "Method not allowed")
		return
	}
	isInternal := s.hasValidInternalSecret(r)
	jwtUserID, jwtRole, hasJWT := extractBearerJWT(r.Header.Get("Authorization"), s.jwtSecret)
	if !isInternal && !hasJWT {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	refID := parts[0]
	if simulatorReference(refID) {
		orderError(w, http.StatusNotFound, "QRIS transaction not found")
		return
	}

	var (
		id          string
		referenceID string
		purpose     string
		orderID     sql.NullString
		userID      string
		baseAmount  int64
		uniqueCode  int
		amount      int64
		qrisPayload string
		status      string
		expiresAt   time.Time
		paidAt      sql.NullTime
	)

	err := s.db.QueryRowContext(r.Context(), `
		SELECT id, reference_id, purpose, order_id, user_id,
		       COALESCE(base_amount, amount), COALESCE(unique_code, 0), amount,
		       qris_payload, status, expires_at, paid_at
		FROM qris_transactions
		WHERE reference_id = ? AND purpose = 'DRIVER_TOPUP' AND order_id IS NULL
	`, refID).Scan(&id, &referenceID, &purpose, &orderID, &userID, &baseAmount, &uniqueCode, &amount, &qrisPayload, &status, &expiresAt, &paidAt)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "QRIS transaction not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to query transaction"})
		return
	}
	if !legacyTopup(purpose, orderID, referenceID) {
		orderError(w, http.StatusNotFound, "QRIS transaction not found")
		return
	}
	if !isInternal && !strings.EqualFold(jwtRole, "ADMIN") && userID != jwtUserID {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return
	}

	if status == "PENDING" && time.Now().After(expiresAt) {
		_, _ = s.db.ExecContext(r.Context(), `
			UPDATE qris_transactions SET status = 'EXPIRED' WHERE id = ? AND status = 'PENDING'
		`, id)
		status = "EXPIRED"
	}

	var paidAtStr any = nil
	if paidAt.Valid {
		paidAtStr = paidAt.Time.Format(time.RFC3339)
	}
	qrSVG, _ := qris.RenderSVG(qrisPayload)

	writeJSON(w, http.StatusOK, map[string]any{
		"id":             id,
		"reference_id":   referenceID,
		"purpose":        purpose,
		"order_id":       nil,
		"user_id":        userID,
		"base_amount":    baseAmount,
		"unique_code":    uniqueCode,
		"payable_amount": amount,
		"amount":         amount,
		"qris_payload":   qrisPayload,
		"qr_svg":         qrSVG,
		"status":         status,
		"expires_at":     expiresAt.Format(time.RFC3339),
		"paid_at":        paidAtStr,
	})
}

type webhookRequest struct {
	ReferenceID      string `json:"reference_id"`
	AppName          string `json:"app_name"`
	PackageName      string `json:"package_name"`
	Title            string `json:"title"`
	Content          string `json:"content"`
	Text             string `json:"text"`
	Message          string `json:"message"`
	Body             string `json:"body"`
	Description      string `json:"description"`
	Nominal          int64  `json:"nominal"`
	Amount           int64  `json:"amount"`
	NotificationText string `json:"notification_text"`
	VerifiedBy       string `json:"verified_by"`
	Secret           string `json:"secret"`
}

var amountRegex = regexp.MustCompile(`(?i)\b(?:rp\.?|idr)\s*([0-9]+(?:[.,][0-9]+)*)`)
var groupedAmount = regexp.MustCompile(`^(?:[0-9]{1,3}(?:\.[0-9]{3})+|[0-9]{1,3}(?:,[0-9]{3})+)$`)

func parseMutasiAmount(text string) int64 {
	matches := amountRegex.FindStringSubmatch(text)
	if len(matches) <= 1 {
		return 0
	}
	val := matches[1]
	if strings.HasSuffix(val, ".00") || strings.HasSuffix(val, ",00") {
		val = val[:len(val)-3]
	}
	if strings.ContainsAny(val, ".,") && !groupedAmount.MatchString(val) {
		return 0
	}
	val = strings.NewReplacer(".", "", ",", "").Replace(val)
	parsed, err := strconv.ParseInt(val, 10, 64)
	if err != nil {
		return 0
	}
	return parsed
}

func isDebitNotification(normalized string) bool {
	keywords := []string{
		"melakukan pembayaran", "pembayaran ke", "transfer ke", "bayar ke", "pengeluaran", "debet",
		"debit", "pulsa berhasil", "berhasil bayar", "kamu telah bayar", "telah bayar",
		"berhasil kirim", "kirim uang", "terpotong", "tagihan berhasil dibayar",
	}
	for _, kw := range keywords {
		if strings.Contains(normalized, kw) {
			return true
		}
	}
	return false
}

func (s *Server) handleWebhook(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		orderError(w, http.StatusMethodNotAllowed, "Method not allowed")
		return
	}

	var req webhookRequest
	// Provider envelopes can include fields that PAYG does not use.
	if !decodeJSONRequest(w, r, &req, false) {
		return
	}
	if !s.isAuthorizedWebhook(r, req.Secret) {
		orderError(w, http.StatusUnauthorized, "Unauthorized webhook secret or admin token")
		return
	}

	matchedAmount := req.Amount
	if matchedAmount <= 0 && req.Nominal > 0 {
		matchedAmount = req.Nominal
	}
	rawContent := req.Content
	if rawContent == "" {
		for _, cand := range []string{req.NotificationText, req.Text, req.Message, req.Body, req.Description} {
			if strings.TrimSpace(cand) != "" {
				rawContent = cand
				break
			}
		}
	}
	fullText := strings.TrimSpace(req.Title + " " + rawContent)
	normalized := strings.ToLower(fullText + " " + req.PackageName + " " + req.AppName)
	ref := strings.TrimSpace(req.ReferenceID)

	if ref == "" && (isDebitNotification(normalized) || strings.Contains(fullText, "[not_text]") || strings.Contains(fullText, "[not_title]")) {
		_, _ = s.db.ExecContext(r.Context(), `
			INSERT INTO mutasis (app_name, package_name, tipe, nominal, title, content, status, catatan, created_at, updated_at)
			VALUES (?, ?, 'DB', ?, ?, ?, 'IGNORED', 'Diabaikan: Debit atau placeholder [not_text]', NOW(), NOW())
		`, defaultString(req.AppName, "DANA"), nullIfEmpty(req.PackageName), matchedAmount, nullIfEmpty(req.Title), fullText)
		writeJSON(w, http.StatusOK, map[string]any{
			"success": true,
			"matched": false,
			"status":  "IGNORED",
			"message": "Diabaikan: Transaksi keluar/debit atau placeholder notifikasi.",
		})
		return
	}

	if matchedAmount <= 0 && fullText != "" {
		matchedAmount = parseMutasiAmount(fullText)
	}
	if ref == "" && matchedAmount <= 0 {
		orderError(w, http.StatusBadRequest, "reference_id or amount/notification_text is required")
		return
	}
	s.confirmTopup(w, r, ref, matchedAmount, defaultString(req.VerifiedBy, "payg-webhook"), false)
}

func (s *Server) confirmTopup(w http.ResponseWriter, r *http.Request, ref string, matchedAmount int64, verifiedBy string, manual bool) {
	if simulatorReference(ref) {
		orderError(w, http.StatusConflict, "legacy confirmation supports top-ups only")
		return
	}
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		orderError(w, http.StatusInternalServerError, "failed to start confirmation")
		return
	}
	defer tx.Rollback()

	var row *sql.Row
	if ref != "" {
		row = tx.QueryRowContext(r.Context(), `
			SELECT id, reference_id, purpose, order_id, user_id, amount, status
			FROM qris_transactions WHERE reference_id = ? FOR UPDATE
		`, ref)
	} else {
		// An amount-only notification cannot distinguish a top-up from money sent to an old order bill.
		row = tx.QueryRowContext(r.Context(), `
			SELECT id, reference_id, purpose, order_id, user_id, amount, status
			FROM qris_transactions
			WHERE amount = ? AND status = 'PENDING' AND expires_at >= NOW()
			  AND NOT EXISTS (SELECT 1 FROM qris_transactions legacy_order
			                  WHERE legacy_order.amount = ? AND (`+qris.NonTopupPredicate+`))
			ORDER BY created_at DESC
			LIMIT 1 FOR UPDATE
		`, matchedAmount, matchedAmount)
	}
	var qrisID, referenceID, purpose, userID, status string
	var orderID sql.NullString
	var amount int64
	if err := row.Scan(&qrisID, &referenceID, &purpose, &orderID, &userID, &amount, &status); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			message := "No matching QRIS transaction found"
			if manual {
				message = "QRIS transaction not found"
			}
			orderError(w, http.StatusNotFound, message)
		} else {
			orderError(w, http.StatusInternalServerError, "failed to query transaction")
		}
		return
	}
	// Apply the fence to every lookup, before either idempotent success or wallet writes.
	if !legacyTopup(purpose, orderID, referenceID) {
		orderError(w, http.StatusConflict, "legacy confirmation supports top-ups only")
		return
	}
	resp := map[string]any{"status": "PAID", "reference_id": referenceID, "purpose": purpose, "amount": amount}
	if status == "PAID" {
		resp["idempotent"] = true
		if manual {
			delete(resp, "purpose")
			delete(resp, "amount")
		}
		writeJSON(w, http.StatusOK, resp)
		return
	}

	if _, err := tx.ExecContext(r.Context(), `
		UPDATE qris_transactions SET status = 'PAID', paid_at = NOW(), verified_by = ? WHERE id = ?
	`, verifiedBy, qrisID); err != nil {
		orderError(w, http.StatusInternalServerError, "failed to update qris status")
		return
	}
	walletID, before, err := resolveOrCreateDriverWallet(r, tx, userID)
	if err != nil {
		orderError(w, http.StatusInternalServerError, "failed to resolve driver wallet")
		return
	}
	after := before + amount
	if _, err := tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, after, walletID); err != nil {
		orderError(w, http.StatusInternalServerError, "failed to update wallet balance")
		return
	}
	desc := fmt.Sprintf("Top-Up Saldo Deposit QRIS (%s)", referenceID)
	if _, err := tx.ExecContext(r.Context(), `
		INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
		VALUES (?, ?, 'TOPUP_QRIS', ?, ?, ?, 'QRIS_TRANSACTION', ?, ?)
	`, newUUIDv4(), walletID, amount, before, after, referenceID, desc); err != nil {
		orderError(w, http.StatusInternalServerError, "failed to insert wallet transaction")
		return
	}
	if err := tx.Commit(); err != nil {
		orderError(w, http.StatusInternalServerError, "failed to commit confirmation")
		return
	}
	go s.notifyTopup(referenceID, userID, amount, after)
	if !manual {
		resp["user_id"] = userID
		resp["wallet_balance_after"] = after
	}
	writeJSON(w, http.StatusOK, resp)
}

var topupHTTP = &http.Client{Timeout: 4 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}

func (s *Server) notifyTopup(referenceID, userID string, amount, balance int64) {
	ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
	defer cancel()
	s.sendTopupNotification(ctx, topupHTTP, referenceID, userID, amount, balance)
}

func (s *Server) sendTopupNotification(ctx context.Context, client *http.Client, referenceID, userID string, amount, balance int64) {
	if s.rideonInternalURL == "" || strings.TrimSpace(userID) == "" {
		return
	}
	body, _ := json.Marshal(map[string]any{
		"reference_id":         referenceID,
		"purpose":              driverTopup,
		"user_id":              userID,
		"amount":               amount,
		"wallet_balance_after": balance,
	})
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.rideonInternalURL+"/v1/internal/qris-paid", bytes.NewReader(body))
	if err != nil {
		return
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-PayG-Secret", s.webhookSecret)
	if resp, err := client.Do(req); err == nil {
		resp.Body.Close()
	}
}

func defaultString(s, fallback string) string {
	if strings.TrimSpace(s) != "" {
		return strings.TrimSpace(s)
	}
	return fallback
}

func nullIfEmpty(s string) any {
	if strings.TrimSpace(s) == "" {
		return nil
	}
	return strings.TrimSpace(s)
}

func ensureQRISSchema(db *sql.DB) {
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	for _, stmt := range []string{
		`ALTER TABLE qris_transactions ADD COLUMN base_amount BIGINT DEFAULT NULL AFTER user_id`,
		`ALTER TABLE qris_transactions ADD COLUMN unique_code INT DEFAULT NULL AFTER base_amount`,
		`CREATE TABLE IF NOT EXISTS mutasis (
			id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
			order_id VARCHAR(36) NULL,
			qris_transaction_id VARCHAR(36) NULL,
			app_name VARCHAR(50) NOT NULL DEFAULT 'DANA',
			package_name VARCHAR(100) NULL,
			tipe VARCHAR(10) NOT NULL DEFAULT 'CR',
			nominal DECIMAL(15,2) NOT NULL DEFAULT 0,
			sender VARCHAR(150) NULL,
			title VARCHAR(255) NULL,
			content TEXT NOT NULL,
			status VARCHAR(30) NOT NULL DEFAULT 'UNMATCHED',
			catatan TEXT NULL,
			raw_payload JSON NULL,
			created_at TIMESTAMP NULL,
			updated_at TIMESTAMP NULL,
			INDEX idx_mutasis_order_id (order_id),
			INDEX idx_mutasis_qris_tx_id (qris_transaction_id),
			INDEX idx_mutasis_nominal (nominal)
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
	} {
		if _, err := db.ExecContext(ctx, stmt); err != nil {
			msg := strings.ToLower(err.Error())
			if !strings.Contains(msg, "duplicate column") && !strings.Contains(msg, "1060") && !strings.Contains(msg, "already exists") {
				log.Printf("[PAYG] schema check warning: %v", err)
			}
		}
	}
}

func resolveOrCreateDriverWallet(r *http.Request, tx *sql.Tx, userOrDriverID string) (string, int64, error) {
	// First check if a DRIVER wallet exists directly for userOrDriverID
	var walletID string
	var balance int64
	err := tx.QueryRowContext(r.Context(), `
		SELECT id, balance FROM wallets WHERE owner_type = 'DRIVER' AND owner_id = ? FOR UPDATE
	`, userOrDriverID).Scan(&walletID, &balance)
	if err == nil {
		return walletID, balance, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return "", 0, err
	}

	// If user_id was passed, look up drivers.id for that user_id
	var driverID string
	dErr := tx.QueryRowContext(r.Context(), `
		SELECT id FROM drivers WHERE user_id = ? LIMIT 1
	`, userOrDriverID).Scan(&driverID)
	ownerID := userOrDriverID
	if dErr == nil && driverID != "" {
		ownerID = driverID
		err = tx.QueryRowContext(r.Context(), `
			SELECT id, balance FROM wallets WHERE owner_type = 'DRIVER' AND owner_id = ? FOR UPDATE
		`, ownerID).Scan(&walletID, &balance)
		if err == nil {
			return walletID, balance, nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return "", 0, err
		}
	}

	// Create wallet if it didn't exist yet
	walletID = newUUIDv4()
	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'DRIVER', ?, 0)
	`, walletID, ownerID)
	if err != nil {
		return "", 0, err
	}
	return walletID, 0, nil
}

func (s *Server) isAuthorizedWebhook(r *http.Request, bodySecret string) bool {
	candidates := []string{
		r.Header.Get("X-PayG-Secret"),
		r.Header.Get("X-Webhook-Secret"),
		bodySecret,
		r.URL.Query().Get("secret"),
	}
	for _, c := range candidates {
		if c == "" {
			continue
		}
		if s.webhookSecret != "" && hmac.Equal([]byte(c), []byte(s.webhookSecret)) {
			return true
		}
		if s.mutasiSecret != "" && hmac.Equal([]byte(c), []byte(s.mutasiSecret)) {
			return true
		}
	}
	authHeader := strings.TrimSpace(r.Header.Get("Authorization"))
	if strings.HasPrefix(strings.ToLower(authHeader), "bearer ") {
		token := strings.TrimSpace(authHeader[7:])
		if (s.webhookSecret != "" && hmac.Equal([]byte(token), []byte(s.webhookSecret))) ||
			(s.mutasiSecret != "" && hmac.Equal([]byte(token), []byte(s.mutasiSecret))) ||
			verifyHS256AdminJWT(token, s.jwtSecret) {
			return true
		}
	}
	return false
}

func extractBearerJWT(authHeader, secret string) (string, string, bool) {
	h := strings.TrimSpace(authHeader)
	if !strings.HasPrefix(strings.ToLower(h), "bearer ") {
		return "", "", false
	}
	return verifyHS256JWT(strings.TrimSpace(h[7:]), secret)
}

func verifyHS256JWT(tokenStr, secret string) (string, string, bool) {
	parts := strings.Split(strings.TrimSpace(tokenStr), ".")
	if len(parts) != 3 || secret == "" {
		return "", "", false
	}
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(parts[0] + "." + parts[1]))
	expectedSig := base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
	if !hmac.Equal([]byte(expectedSig), []byte(parts[2])) {
		return "", "", false
	}
	payloadBytes, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return "", "", false
	}
	var claims map[string]any
	if err := json.Unmarshal(payloadBytes, &claims); err != nil {
		return "", "", false
	}
	expFloat, hasExp := claims["exp"].(float64)
	if !hasExp || int64(expFloat) <= 0 || time.Now().Unix() > int64(expFloat) {
		return "", "", false
	}
	userID, _ := claims["user_id"].(string)
	role, _ := claims["role"].(string)
	return strings.TrimSpace(userID), strings.TrimSpace(role), true
}

func verifyHS256AdminJWT(tokenStr, secret string) bool {
	_, role, ok := verifyHS256JWT(tokenStr, secret)
	return ok && strings.EqualFold(role, "ADMIN")
}

func (s *Server) resolveStaticQRIS(r *http.Request) string {
	if s.environment != "production" {
		return ""
	}
	var val string
	err := s.db.QueryRowContext(r.Context(), `
		SELECT value FROM system_settings WHERE `+"`key`"+` = 'payg_static_qris' LIMIT 1
	`).Scan(&val)
	if err == nil && strings.TrimSpace(val) != "" {
		return strings.TrimSpace(val)
	}
	if err == nil || errors.Is(err, sql.ErrNoRows) {
		return s.staticQRIS
	}
	return ""
}

func (s *Server) resolveExpireMinutes(r *http.Request) int {
	var val string
	err := s.db.QueryRowContext(r.Context(), `
		SELECT value FROM system_settings WHERE `+"`key`"+` = 'qris_expire_minutes' LIMIT 1
	`).Scan(&val)
	if err == nil {
		if parsed, pErr := strconv.Atoi(strings.TrimSpace(val)); pErr == nil && parsed > 0 {
			return parsed
		}
	}
	return s.expireMinutes
}

func newUUIDv4() string {
	var b [16]byte
	_, _ = rand.Read(b[:])
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%s-%s-%s-%s-%s",
		hex.EncodeToString(b[0:4]),
		hex.EncodeToString(b[4:6]),
		hex.EncodeToString(b[6:8]),
		hex.EncodeToString(b[8:10]),
		hex.EncodeToString(b[10:16]),
	)
}

func getEnv(key, fallback string) string {
	if v := strings.TrimSpace(os.Getenv(key)); v != "" {
		return v
	}
	return fallback
}

func writeJSON(w http.ResponseWriter, status int, data any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(data)
}
