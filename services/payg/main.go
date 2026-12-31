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
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"

	_ "github.com/go-sql-driver/mysql"
	"rideon-payg/internal/qris"
)

type Server struct {
	db                      *sql.DB
	webhookSecret           string
	jwtSecret               string
	staticQRIS              string
	expireMinutes           int
	rideonInternalURL       string
	publicBaseURL           string
	midtransEnabled         bool
	midtransIsProduction    bool
	midtransMerchantID      string
	midtransClientKey       string
	midtransServerKey       string
	midtransSignatureKey    string
	midtransSnapURLOverride string
	midtransCoreURLOverride string
}

func main() {
	port := getEnv("PORT", "8082")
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

	midtransServerKey := strings.TrimSpace(getEnv("MIDTRANS_SERVER_KEY", ""))
	midtransSignatureKey := strings.TrimSpace(getEnv("MIDTRANS_SIGNATURE_KEY", midtransServerKey))
	midtransEnabledRaw := strings.ToLower(strings.TrimSpace(getEnv("MIDTRANS_ENABLED", "")))
	midtransEnabled := midtransServerKey != "" && midtransEnabledRaw != "false" && midtransEnabledRaw != "0"
	midtransProdRaw := strings.ToLower(strings.TrimSpace(getEnv("MIDTRANS_IS_PRODUCTION", "false")))
	midtransIsProd := midtransProdRaw == "true" || midtransProdRaw == "1"

	srv := &Server{
		db:                   db,
		webhookSecret:        getEnv("PAYG_WEBHOOK_SECRET", "rideon-payg-internal-secret"),
		jwtSecret:            getEnv("JWT_SECRET", "change-me-rideon-jwt-secret-key-min-32-chars"),
		staticQRIS:           getEnv("PAYG_STATIC_QRIS", getEnv("QRIS_BASE_STRING", "")),
		expireMinutes:        expireMin,
		rideonInternalURL:    strings.TrimRight(getEnv("RIDEON_API_INTERNAL_URL", "http://rideon-api:8080"), "/"),
		publicBaseURL:        strings.TrimRight(getEnv("PUBLIC_BASE_URL", "https://rideon.my.id"), "/"),
		midtransEnabled:      midtransEnabled,
		midtransIsProduction: midtransIsProd,
		midtransMerchantID:   strings.TrimSpace(getEnv("MIDTRANS_MERCHANT_ID", "")),
		midtransClientKey:    strings.TrimSpace(getEnv("MIDTRANS_CLIENT_KEY", "")),
		midtransServerKey:    midtransServerKey,
		midtransSignatureKey: midtransSignatureKey,
	}
	ensureQRISSchema(db)

	mux := http.NewServeMux()
	mux.HandleFunc("/pay/health", srv.handleHealth)
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/pay/qris/generate", srv.handleGenerateQRIS)
	mux.HandleFunc("/pay/checkout/create", srv.handleGenerateQRIS)
	mux.HandleFunc("/pay/qris/webhook", srv.handleWebhook)
	mux.HandleFunc("/pay/webhook/macrodroid", srv.handleWebhook)
	mux.HandleFunc("/pay/webhook/mutasi", srv.handleWebhook)
	mux.HandleFunc("/pay/midtrans/webhook", srv.handleMidtransWebhook)
	mux.HandleFunc("/pay/midtrans/finish", srv.handleMidtransRedirectPage)
	mux.HandleFunc("/pay/midtrans/unfinish", srv.handleMidtransRedirectPage)
	mux.HandleFunc("/pay/midtrans/error", srv.handleMidtransRedirectPage)
	mux.HandleFunc("/pay/admin/static-qris", srv.handleSaveStaticQRIS)
	mux.HandleFunc("/pay/qris/", srv.handleQRISStatusSubtree)

	log.Printf("[PAYG] listening on 0.0.0.0:%s (midtrans_active=%v, production=%v)", port, srv.isMidtransActive(), srv.midtransIsProduction)
	if err := http.ListenAndServe("0.0.0.0:"+port, corsMiddleware(mux)); err != nil {
		log.Fatalf("[PAYG] server stopped: %v", err)
	}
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
	dbStatus := "connected"
	if err := s.db.PingContext(r.Context()); err != nil {
		dbStatus = "error: " + err.Error()
	}
	midtransMode := "disabled"
	if s.isMidtransActive() {
		if s.midtransIsProduction {
			midtransMode = "production"
		} else {
			midtransMode = "sandbox"
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"status":           "ok",
		"service":          "rideon-payg",
		"database":         dbStatus,
		"midtrans_enabled": s.isMidtransActive(),
		"midtrans_mode":    midtransMode,
	})
}

type generateRequest struct {
	Purpose     string  `json:"purpose"`
	Channel     string  `json:"channel"`
	BankCode    string  `json:"bank_code"`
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
	return r.Header.Get("X-PayG-Secret") == s.webhookSecret || r.Header.Get("X-Webhook-Secret") == s.webhookSecret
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
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if !isInternal && !strings.EqualFold(jwtRole, "ADMIN") {
		req.UserID = jwtUserID
	}

	purpose := strings.ToUpper(strings.TrimSpace(req.Purpose))
	if purpose == "" {
		if req.OrderID != nil && *req.OrderID != "" {
			purpose = "ORDER_PAYMENT"
		} else {
			purpose = "DRIVER_TOPUP"
		}
	}
	if purpose != "ORDER_PAYMENT" && purpose != "DRIVER_TOPUP" && purpose != "STORE_TOPUP" && purpose != "CUSTOMER_TOPUP" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "purpose must be ORDER_PAYMENT, DRIVER_TOPUP, STORE_TOPUP, or CUSTOMER_TOPUP"})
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
	if purpose == "ORDER_PAYMENT" && !isInternal && !strings.EqualFold(jwtRole, "ADMIN") {
		if req.OrderID == nil || strings.TrimSpace(*req.OrderID) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "order_id is required for ORDER_PAYMENT"})
			return
		}
		targetOrderID := strings.TrimSpace(*req.OrderID)
		var (
			customerID       string
			totalCustomerPay int64
			paymentStatus    string
		)
		err := s.db.QueryRowContext(r.Context(), `
			SELECT customer_id, total_customer_pay, payment_status
			FROM orders WHERE id = ? LIMIT 1
		`, targetOrderID).Scan(&customerID, &totalCustomerPay, &paymentStatus)
		if errors.Is(err, sql.ErrNoRows) {
			writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
			return
		}
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		if customerID != jwtUserID {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
			return
		}
		if strings.EqualFold(paymentStatus, "PAID") {
			writeJSON(w, http.StatusConflict, map[string]any{"error": "Order already paid"})
			return
		}
		baseAmount = totalCustomerPay
	}
	if baseAmount <= 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "base_amount or amount must be greater than zero"})
		return
	}

	txID := newUUIDv4()
	expireMin := s.resolveExpireMinutes(r)
	expiresAt := time.Now().Add(time.Duration(expireMin) * time.Minute)

	var (
		uniqueCode      int
		payableAmount   int64
		dynamicPayload  string
		qrSVG           string
		paymentGateway  = "qris_static"
		snapToken       string
		snapRedirectURL string
		vaBank          string
		vaNumber        string
		billerCode      string
	)

	refID := strings.TrimSpace(req.ReferenceID)
	vaBankReq := normalizeMidtransVABank(req.BankCode, req.Channel)
	if s.isMidtransActive() {
		if refID == "" {
			refID = fmt.Sprintf("MID-%d-%s", time.Now().Unix(), strings.ToUpper(txID[:6]))
		}
		if len(refID) > 50 {
			refID = refID[:50]
		}
		uniqueCode = 0
		payableAmount = baseAmount
		paymentGateway = s.midtransGatewayName()

		if vaBankReq != "" {
			resBank, resVA, resBiller, vaErr := s.createMidtransCoreVATransaction(r.Context(), refID, purpose, vaBankReq, req.UserID, payableAmount, expireMin)
			if vaErr != nil {
				log.Printf("[PAYG][MIDTRANS] create VA failed ref=%s bank=%s: %v", refID, vaBankReq, vaErr)
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": "Midtrans Virtual Account gagal dibuat: " + vaErr.Error()})
				return
			}
			vaBank = resBank
			vaNumber = resVA
			billerCode = resBiller
			dynamicPayload = resVA
		} else {
			token, redirectURL, mtErr := s.createMidtransSnapTransactionWithChannel(r.Context(), refID, purpose, req.Channel, req.UserID, payableAmount, expireMin)
			if mtErr != nil {
				log.Printf("[PAYG][MIDTRANS] create snap failed ref=%s: %v", refID, mtErr)
				writeJSON(w, http.StatusBadGateway, map[string]any{"error": "Midtrans Snap gagal membuat transaksi: " + mtErr.Error()})
				return
			}
			snapToken = token
			snapRedirectURL = redirectURL
			dynamicPayload = redirectURL
			if svg, svgErr := qris.RenderSVG(redirectURL); svgErr == nil {
				qrSVG = svg
			}
		}
	} else {
		var allocErr error
		uniqueCode, payableAmount, allocErr = qris.AllocateUniqueCode(r.Context(), s.db, baseAmount)
		if allocErr != nil {
			writeJSON(w, http.StatusConflict, map[string]any{"error": allocErr.Error()})
			return
		}

		staticTemplate := s.resolveStaticQRIS(r)
		var genErr error
		dynamicPayload, genErr = qris.GenerateDynamicQRIS(staticTemplate, payableAmount)
		if genErr != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": genErr.Error()})
			return
		}
		if svg, svgErr := qris.RenderSVG(dynamicPayload); svgErr == nil {
			qrSVG = svg
		}
		if refID == "" {
			refID = fmt.Sprintf("QRIS-%d-%s", time.Now().Unix(), strings.ToUpper(txID[:6]))
		}
	}

	var orderIDVal any = nil
	if req.OrderID != nil && strings.TrimSpace(*req.OrderID) != "" {
		orderIDVal = strings.TrimSpace(*req.OrderID)
	}

	_, err := s.db.ExecContext(r.Context(), `
		INSERT INTO qris_transactions (id, reference_id, purpose, order_id, user_id, base_amount, unique_code, amount, qris_payload, payment_gateway, snap_token, snap_redirect_url, va_bank, va_number, biller_code, status, expires_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING', ?)
	`, txID, refID, purpose, orderIDVal, strings.TrimSpace(req.UserID), baseAmount, uniqueCode, payableAmount, dynamicPayload, paymentGateway, nullIfEmpty(snapToken), nullIfEmpty(snapRedirectURL), nullIfEmpty(vaBank), nullIfEmpty(vaNumber), nullIfEmpty(billerCode), expiresAt)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to store qris transaction: " + err.Error()})
		return
	}

	writeJSON(w, http.StatusCreated, map[string]any{
		"id":                  txID,
		"reference_id":        refID,
		"purpose":             purpose,
		"order_id":            orderIDVal,
		"user_id":             req.UserID,
		"base_amount":         baseAmount,
		"unique_code":         uniqueCode,
		"payable_amount":      payableAmount,
		"amount":              payableAmount,
		"qris_payload":        dynamicPayload,
		"qr_svg":              qrSVG,
		"payment_gateway":     paymentGateway,
		"is_sandbox":          s.isMidtransActive() && !s.midtransIsProduction,
		"snap_token":          snapToken,
		"snap_redirect_url":   snapRedirectURL,
		"va_bank":             vaBank,
		"va_number":           vaNumber,
		"biller_code":         billerCode,
		"midtrans_client_key": s.midtransClientKey,
		"status":              "PENDING",
		"expires_at":          expiresAt.Format(time.RFC3339),
	})
}

func (s *Server) handleSaveStaticQRIS(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if !s.isAuthorizedWebhook(r, "") {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	var body struct {
		StaticQRIS string `json:"static_qris"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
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
	s.staticQRIS = val
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "saved": true})
}

func (s *Server) handleQRISStatusSubtree(w http.ResponseWriter, r *http.Request) {
	// Support POST /pay/qris/:reference_id/confirm
	trimmed := strings.TrimPrefix(r.URL.Path, "/pay/qris/")
	parts := strings.Split(strings.Trim(trimmed, "/"), "/")
	if r.Method == http.MethodPost && len(parts) >= 2 && parts[1] == "confirm" {
		if !s.isAuthorizedWebhook(r, "") {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
			return
		}
		s.confirmQRISByRef(w, r, parts[0], "admin-manual")
		return
	}
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	isInternal := s.hasValidInternalSecret(r)
	jwtUserID, jwtRole, hasJWT := extractBearerJWT(r.Header.Get("Authorization"), s.jwtSecret)
	if !isInternal && !hasJWT {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	// Expect /pay/qris/:reference_id/status
	if len(parts) < 1 || parts[0] == "" {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "reference_id is required"})
		return
	}
	refID := parts[0]

	var (
		id              string
		referenceID     string
		purpose         string
		orderID         sql.NullString
		userID          string
		baseAmount      int64
		uniqueCode      int
		amount          int64
		qrisPayload     string
		paymentGateway  sql.NullString
		snapToken       sql.NullString
		snapRedirectURL sql.NullString
		vaBank          sql.NullString
		vaNumber        sql.NullString
		billerCode      sql.NullString
		status          string
		expiresAt       time.Time
		paidAt          sql.NullTime
	)

	err := s.db.QueryRowContext(r.Context(), `
		SELECT id, reference_id, purpose, order_id, user_id,
		       COALESCE(base_amount, amount), COALESCE(unique_code, 0), amount,
		       qris_payload, payment_gateway, snap_token, snap_redirect_url, va_bank, va_number, biller_code, status, expires_at, paid_at
		FROM qris_transactions
		WHERE reference_id = ?
	`, refID).Scan(&id, &referenceID, &purpose, &orderID, &userID, &baseAmount, &uniqueCode, &amount, &qrisPayload, &paymentGateway, &snapToken, &snapRedirectURL, &vaBank, &vaNumber, &billerCode, &status, &expiresAt, &paidAt)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "QRIS transaction not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to query transaction"})
		return
	}
	if !isInternal && !strings.EqualFold(jwtRole, "ADMIN") && userID != jwtUserID {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return
	}

	gatewayName := defaultString(paymentGateway.String, "qris_static")
	if status == "PENDING" {
		if syncedStatus, changed := s.syncMidtransStatusIfNeeded(r.Context(), r, referenceID, gatewayName); changed {
			status = syncedStatus
			if status == "PAID" && !paidAt.Valid {
				paidAt = sql.NullTime{Time: time.Now(), Valid: true}
			}
		}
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
	var orderIDOut any = nil
	if orderID.Valid {
		orderIDOut = orderID.String
	}
	qrSVG := ""
	if strings.TrimSpace(vaNumber.String) == "" {
		qrSVG, _ = qris.RenderSVG(qrisPayload)
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"id":                  id,
		"reference_id":        referenceID,
		"purpose":             purpose,
		"order_id":            orderIDOut,
		"user_id":             userID,
		"base_amount":         baseAmount,
		"unique_code":         uniqueCode,
		"payable_amount":      amount,
		"amount":              amount,
		"qris_payload":        qrisPayload,
		"qr_svg":              qrSVG,
		"payment_gateway":     gatewayName,
		"is_sandbox":          strings.EqualFold(gatewayName, "midtrans_sandbox"),
		"snap_token":          snapToken.String,
		"snap_redirect_url":   snapRedirectURL.String,
		"va_bank":             vaBank.String,
		"va_number":           vaNumber.String,
		"biller_code":         billerCode.String,
		"midtrans_client_key": s.midtransClientKey,
		"status":              status,
		"expires_at":          expiresAt.Format(time.RFC3339),
		"paid_at":             paidAtStr,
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

var amountRegex = regexp.MustCompile(`(?i)(?:rp\.?|idr)\s*([0-9]{1,3}(?:[.,][0-9]{3})*(?:[.,][0-9]{2})?|[0-9]+)`)
var amountFallbackRegex = regexp.MustCompile(`(?i)(?:sebesar|sejumlah|nominal|terima|diterima|masuk|transfer masuk)\s*[:=]?\s*(?:rp\.?|idr)?\s*([0-9]{1,3}(?:[.,][0-9]{3})*(?:[.,][0-9]{2})?|[0-9]+)`)

func parseMutasiAmount(text string) int64 {
	for _, re := range []*regexp.Regexp{amountRegex, amountFallbackRegex} {
		matches := re.FindStringSubmatch(text)
		if len(matches) <= 1 {
			continue
		}
		val := matches[1]
		if strings.HasSuffix(val, ".00") || strings.HasSuffix(val, ",00") {
			val = val[:len(val)-3]
		}
		val = strings.ReplaceAll(val, ".", "")
		val = strings.ReplaceAll(val, ",", "")
		if parsed, err := strconv.ParseInt(val, 10, 64); err == nil && parsed > 0 {
			return parsed
		}
	}
	return 0
}

func detectMutasiAppName(normalized, appName string) string {
	switch {
	case strings.Contains(normalized, "bsi") || strings.Contains(normalized, "byond") || strings.Contains(normalized, "bankbsi"):
		return "BSI"
	case strings.Contains(normalized, "bca") || strings.Contains(normalized, "mybca") || strings.Contains(normalized, "m-transfer"):
		return "BCA"
	case strings.Contains(normalized, "gopay") || strings.Contains(normalized, "gojek"):
		return "GOPAY"
	case strings.Contains(normalized, "shopee") || strings.Contains(normalized, "seabank"):
		return "SHOPEEPAY"
	case strings.Contains(normalized, "mandiri") || strings.Contains(normalized, "livin"):
		return "MANDIRI"
	case strings.Contains(normalized, "bri") || strings.Contains(normalized, "brimo"):
		return "BRI"
	case strings.Contains(normalized, "bni"):
		return "BNI"
	case strings.Contains(normalized, "ovo"):
		return "OVO"
	case strings.Contains(normalized, "dana"):
		return "DANA"
	default:
		return defaultString(strings.ToUpper(strings.TrimSpace(appName)), "DANA")
	}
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

func (s *Server) confirmQRISByRefInternal(ctx context.Context, r *http.Request, refID, verifiedBy string) (map[string]any, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()

	var qrisID, referenceID, purpose, userID, status string
	var orderID sql.NullString
	var amount int64
	err = tx.QueryRowContext(ctx, `
		SELECT id, reference_id, purpose, order_id, user_id, amount, status
		FROM qris_transactions WHERE reference_id = ? FOR UPDATE
	`, strings.TrimSpace(refID)).Scan(&qrisID, &referenceID, &purpose, &orderID, &userID, &amount, &status)
	if err != nil {
		return nil, err
	}
	if status == "PAID" {
		_ = tx.Commit()
		return map[string]any{"status": "PAID", "reference_id": referenceID, "idempotent": true}, nil
	}

	_, err = tx.ExecContext(ctx, `UPDATE qris_transactions SET status = 'PAID', paid_at = NOW(), verified_by = ? WHERE id = ?`, verifiedBy, qrisID)
	if err != nil {
		return nil, err
	}
	var walletBalanceAfter *int64
	if purpose == "DRIVER_TOPUP" || purpose == "STORE_TOPUP" || purpose == "CUSTOMER_TOPUP" {
		var walletID string
		var balanceBefore int64
		var wErr error
		if purpose == "STORE_TOPUP" {
			walletID, balanceBefore, wErr = resolveOrCreateStoreWallet(r, tx, userID)
		} else if purpose == "CUSTOMER_TOPUP" {
			walletID, balanceBefore, wErr = resolveOrCreateCustomerWallet(r, tx, userID)
		} else {
			walletID, balanceBefore, wErr = resolveOrCreateDriverWallet(r, tx, userID)
		}
		if wErr != nil {
			return nil, wErr
		}
		after := balanceBefore + amount
		if _, err := tx.ExecContext(ctx, `UPDATE wallets SET balance = ? WHERE id = ?`, after, walletID); err != nil {
			return nil, err
		}
		viaLabel := "QRIS"
		if strings.HasPrefix(strings.ToLower(verifiedBy), "midtrans") {
			viaLabel = "Midtrans"
		}
		desc := fmt.Sprintf("Top-Up Saldo Deposit %s (%s)", viaLabel, referenceID)
		if purpose == "STORE_TOPUP" {
			desc = fmt.Sprintf("Top-Up Saldo Toko %s (%s)", viaLabel, referenceID)
		} else if purpose == "CUSTOMER_TOPUP" {
			desc = fmt.Sprintf("Top-Up Saldo Dompet RideOn %s (%s)", viaLabel, referenceID)
		}
		if _, err := tx.ExecContext(ctx, `
			INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
			VALUES (?, ?, 'TOPUP_QRIS', ?, ?, ?, 'QRIS_TRANSACTION', ?, ?)
		`, newUUIDv4(), walletID, amount, balanceBefore, after, referenceID, desc); err != nil {
			return nil, err
		}
		walletBalanceAfter = &after
	} else if purpose == "ORDER_PAYMENT" && orderID.Valid && orderID.String != "" {
		if _, err := tx.ExecContext(ctx, `UPDATE orders SET payment_status = 'PAID' WHERE id = ?`, orderID.String); err != nil {
			return nil, err
		}
	}
	if err := tx.Commit(); err != nil {
		return nil, err
	}
	s.notifyRideonInternalAsync(orderID.String, referenceID, purpose, userID, amount, walletBalanceAfter)
	return map[string]any{"status": "PAID", "reference_id": referenceID, "purpose": purpose, "amount": amount}, nil
}

func (s *Server) confirmQRISByRef(w http.ResponseWriter, r *http.Request, refID, verifiedBy string) {
	res, err := s.confirmQRISByRefInternal(r.Context(), r, refID, verifiedBy)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "QRIS transaction not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, res)
}

func (s *Server) handleWebhook(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}

	var req webhookRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	if !s.isAuthorizedWebhook(r, req.Secret) {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized webhook secret or admin token"})
		return
	}

	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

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
	detectedApp := detectMutasiAppName(normalized, req.AppName)

	if strings.TrimSpace(req.ReferenceID) == "" && (isDebitNotification(normalized) || strings.Contains(fullText, "[not_text]") || strings.Contains(fullText, "[not_title]")) {
		_, _ = tx.ExecContext(r.Context(), `
			INSERT INTO mutasis (app_name, package_name, tipe, nominal, title, content, status, catatan, created_at, updated_at)
			VALUES (?, ?, 'DB', ?, ?, ?, 'IGNORED', 'Diabaikan: Debit atau placeholder [not_text]', NOW(), NOW())
		`, detectedApp, nullIfEmpty(req.PackageName), matchedAmount, nullIfEmpty(req.Title), fullText)
		_ = tx.Commit()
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

	var (
		qrisID      string
		referenceID string
		purpose     string
		orderID     sql.NullString
		userID      string
		amount      int64
		status      string
	)

	if strings.TrimSpace(req.ReferenceID) != "" {
		err = tx.QueryRowContext(r.Context(), `
			SELECT id, reference_id, purpose, order_id, user_id, amount, status
			FROM qris_transactions
			WHERE reference_id = ?
			FOR UPDATE
		`, strings.TrimSpace(req.ReferenceID)).Scan(&qrisID, &referenceID, &purpose, &orderID, &userID, &amount, &status)
	} else if matchedAmount > 0 {
		err = tx.QueryRowContext(r.Context(), `
			SELECT id, reference_id, purpose, order_id, user_id, amount, status
			FROM qris_transactions
			WHERE amount = ? AND status = 'PENDING' AND expires_at >= NOW()
			ORDER BY created_at DESC
			LIMIT 1
			FOR UPDATE
		`, matchedAmount).Scan(&qrisID, &referenceID, &purpose, &orderID, &userID, &amount, &status)
	} else {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "reference_id or amount/notification_text is required"})
		return
	}

	if errors.Is(err, sql.ErrNoRows) {
		_, _ = tx.ExecContext(r.Context(), `
			INSERT INTO mutasis (app_name, package_name, tipe, nominal, title, content, status, catatan, created_at, updated_at)
			VALUES (?, ?, 'CR', ?, ?, ?, 'UNMATCHED', 'Belum ada transaksi QRIS pending dengan nominal cocok', NOW(), NOW())
		`, detectedApp, nullIfEmpty(req.PackageName), matchedAmount, nullIfEmpty(req.Title), defaultString(fullText, "Nominal tanpa teks notifikasi"))
		_ = tx.Commit()
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "No matching QRIS transaction found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if status == "PAID" {
		_ = tx.Commit()
		writeJSON(w, http.StatusOK, map[string]any{
			"status":       "PAID",
			"reference_id": referenceID,
			"purpose":      purpose,
			"amount":       amount,
			"idempotent":   true,
		})
		return
	}

	verifiedBy := strings.TrimSpace(req.VerifiedBy)
	if verifiedBy == "" {
		verifiedBy = "payg-webhook"
	}

	_, err = tx.ExecContext(r.Context(), `
		UPDATE qris_transactions
		SET status = 'PAID', paid_at = NOW(), verified_by = ?
		WHERE id = ?
	`, verifiedBy, qrisID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to update qris status: " + err.Error()})
		return
	}

	var walletBalanceAfter *int64

	if purpose == "DRIVER_TOPUP" || purpose == "STORE_TOPUP" || purpose == "CUSTOMER_TOPUP" {
		var walletID string
		var balanceBefore int64
		var wErr error
		if purpose == "STORE_TOPUP" {
			walletID, balanceBefore, wErr = resolveOrCreateStoreWallet(r, tx, userID)
		} else if purpose == "CUSTOMER_TOPUP" {
			walletID, balanceBefore, wErr = resolveOrCreateCustomerWallet(r, tx, userID)
		} else {
			walletID, balanceBefore, wErr = resolveOrCreateDriverWallet(r, tx, userID)
		}
		if wErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to resolve wallet: " + wErr.Error()})
			return
		}
		after := balanceBefore + amount
		_, err = tx.ExecContext(r.Context(), `
			UPDATE wallets SET balance = ? WHERE id = ?
		`, after, walletID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to update wallet balance: " + err.Error()})
			return
		}

		wtxID := newUUIDv4()
		desc := fmt.Sprintf("Top-Up Saldo Deposit QRIS (%s)", referenceID)
		if purpose == "STORE_TOPUP" {
			desc = fmt.Sprintf("Top-Up Saldo Toko QRIS (%s)", referenceID)
		} else if purpose == "CUSTOMER_TOPUP" {
			desc = fmt.Sprintf("Top-Up Saldo Dompet RideOn QRIS (%s)", referenceID)
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
			VALUES (?, ?, 'TOPUP_QRIS', ?, ?, ?, 'QRIS_TRANSACTION', ?, ?)
		`, wtxID, walletID, amount, balanceBefore, after, referenceID, desc)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to insert wallet transaction: " + err.Error()})
			return
		}
		walletBalanceAfter = &after
	} else if purpose == "ORDER_PAYMENT" && orderID.Valid && orderID.String != "" {
		_, err = tx.ExecContext(r.Context(), `
			UPDATE orders SET payment_status = 'PAID', payment_method = 'QRIS' WHERE id = ?
		`, orderID.String)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to update order payment_status: " + err.Error()})
			return
		}
	}

	_, _ = tx.ExecContext(r.Context(), `
		INSERT INTO mutasis (order_id, qris_transaction_id, app_name, package_name, tipe, nominal, title, content, status, catatan, created_at, updated_at)
		VALUES (?, ?, ?, ?, 'CR', ?, ?, ?, 'MATCHED', ?, NOW(), NOW())
	`, nullIfEmpty(orderID.String), qrisID, detectedApp, nullIfEmpty(req.PackageName), amount, nullIfEmpty(req.Title), defaultString(fullText, "Webhook verified: "+verifiedBy), fmt.Sprintf("Otomatis cocok dengan %s (%s)", referenceID, purpose))

	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	resp := map[string]any{
		"status":       "PAID",
		"reference_id": referenceID,
		"purpose":      purpose,
		"user_id":      userID,
		"amount":       amount,
	}
	if walletBalanceAfter != nil {
		resp["wallet_balance_after"] = *walletBalanceAfter
	}
	orderIDStr := ""
	if orderID.Valid {
		orderIDStr = orderID.String
		resp["order_id"] = orderIDStr
	}
	s.notifyRideonInternalAsync(orderIDStr, referenceID, purpose, userID, amount, walletBalanceAfter)
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) notifyRideonInternal(ctx context.Context, orderID, userID, referenceID, purpose string, amount int64, walletBalanceAfter *int64) {
	if s.rideonInternalURL == "" {
		return
	}
	payload := map[string]any{
		"reference_id": referenceID,
		"purpose":      purpose,
		"user_id":      userID,
		"amount":       amount,
	}
	if orderID != "" {
		payload["order_id"] = orderID
	}
	if walletBalanceAfter != nil {
		payload["wallet_balance_after"] = *walletBalanceAfter
	}
	body, _ := json.Marshal(payload)
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.rideonInternalURL+"/v1/internal/qris-paid", bytes.NewReader(body))
	if err != nil {
		return
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-PayG-Secret", s.webhookSecret)
	client := &http.Client{Timeout: 4 * time.Second}
	if resp, err := client.Do(req); err == nil {
		resp.Body.Close()
	}
}

func (s *Server) notifyRideonInternalAsync(orderID, referenceID, purpose, userID string, amount int64, walletBalanceAfter *int64) {
	if s.rideonInternalURL == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		defer cancel()
		s.notifyRideonInternal(ctx, orderID, userID, referenceID, purpose, amount, walletBalanceAfter)
	}()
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
		`ALTER TABLE qris_transactions ADD COLUMN payment_gateway VARCHAR(32) DEFAULT 'qris_static' AFTER qris_payload`,
		`ALTER TABLE qris_transactions ADD COLUMN snap_token VARCHAR(255) DEFAULT NULL AFTER payment_gateway`,
		`ALTER TABLE qris_transactions ADD COLUMN snap_redirect_url TEXT DEFAULT NULL AFTER snap_token`,
		`ALTER TABLE qris_transactions ADD COLUMN va_bank VARCHAR(32) DEFAULT NULL AFTER snap_redirect_url`,
		`ALTER TABLE qris_transactions ADD COLUMN va_number VARCHAR(64) DEFAULT NULL AFTER va_bank`,
		`ALTER TABLE qris_transactions ADD COLUMN biller_code VARCHAR(32) DEFAULT NULL AFTER va_number`,
		`ALTER TABLE qris_transactions MODIFY COLUMN verified_by VARCHAR(64) DEFAULT NULL`,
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

func resolveOrCreateStoreWallet(r *http.Request, tx *sql.Tx, userOrStoreID string) (string, int64, error) {
	var walletID string
	var balance int64
	err := tx.QueryRowContext(r.Context(), `
		SELECT id, balance FROM wallets WHERE owner_type = 'STORE' AND owner_id = ? FOR UPDATE
	`, userOrStoreID).Scan(&walletID, &balance)
	if err == nil {
		return walletID, balance, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return "", 0, err
	}

	var storeID string
	sErr := tx.QueryRowContext(r.Context(), `
		SELECT id FROM stores WHERE user_id = ? LIMIT 1
	`, userOrStoreID).Scan(&storeID)
	ownerID := userOrStoreID
	if sErr == nil && storeID != "" {
		ownerID = storeID
		err = tx.QueryRowContext(r.Context(), `
			SELECT id, balance FROM wallets WHERE owner_type = 'STORE' AND owner_id = ? FOR UPDATE
		`, ownerID).Scan(&walletID, &balance)
		if err == nil {
			return walletID, balance, nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return "", 0, err
		}
	}

	walletID = newUUIDv4()
	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'STORE', ?, 0)
	`, walletID, ownerID)
	if err != nil {
		return "", 0, err
	}
	return walletID, 0, nil
}

func resolveOrCreateCustomerWallet(r *http.Request, tx *sql.Tx, userID string) (string, int64, error) {
	var walletID string
	var balance int64
	err := tx.QueryRowContext(r.Context(), `
		SELECT id, balance FROM wallets WHERE owner_type = 'CUSTOMER' AND owner_id = ? FOR UPDATE
	`, userID).Scan(&walletID, &balance)
	if err == nil {
		return walletID, balance, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return "", 0, err
	}

	walletID = newUUIDv4()
	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'CUSTOMER', ?, 0)
	`, walletID, userID)
	if err != nil {
		return "", 0, err
	}
	return walletID, 0, nil
}

func (s *Server) isAuthorizedWebhook(r *http.Request, bodySecret string) bool {
	mutasiSecret := strings.TrimSpace(os.Getenv("MUTASI_WEBHOOK_SECRET"))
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
		if mutasiSecret != "" && hmac.Equal([]byte(c), []byte(mutasiSecret)) {
			return true
		}
	}
	authHeader := strings.TrimSpace(r.Header.Get("Authorization"))
	if strings.HasPrefix(strings.ToLower(authHeader), "bearer ") {
		token := strings.TrimSpace(authHeader[7:])
		if (s.webhookSecret != "" && hmac.Equal([]byte(token), []byte(s.webhookSecret))) ||
			(mutasiSecret != "" && hmac.Equal([]byte(token), []byte(mutasiSecret))) ||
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
	var val string
	err := s.db.QueryRowContext(r.Context(), `
		SELECT value FROM system_settings WHERE `+"`key`"+` = 'payg_static_qris' LIMIT 1
	`).Scan(&val)
	if err == nil && strings.TrimSpace(val) != "" {
		return strings.TrimSpace(val)
	}
	return s.staticQRIS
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

