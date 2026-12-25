package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"math"
	"net/http"
	"net/smtp"
	"os"
	"path"
	"strconv"
	"strings"
	"time"

	_ "github.com/go-sql-driver/mysql"
	"rideon-api/internal/auth"
	"rideon-api/internal/finance"
	"rideon-api/internal/firebase"
)

type Server struct {
	db                    *sql.DB
	jwtSecret             string
	jwtExpiresHours       int
	uploadsDir            string
	publicBaseURL         string
	waGatewayURL          string
	waGatewaySecret       string
	paygBaseURL           string
	paygWebhookSecret     string
	aiServiceURL          string
	osrmBaseURL           string
	resendAPIKey          string
	resendFromEmail       string
	gmailUser             string
	gmailAppPassword      string
	offerSeconds          int
	negativeBalanceLimit  int64
	withdrawAdminFee      int64
	firebase              *firebase.Client
	googleVerifier        *qaFirebaseVerifier
	googleWebClientID     string
	googleAndroidClientID string
}

func main() {
	port := getEnv("PORT", "8080")
	dbHost := getEnv("DB_HOST", "127.0.0.1")
	dbPort := getEnv("DB_PORT", "3306")
	dbName := getEnv("DB_DATABASE", "rideon_db")
	dbUser := getEnv("DB_USERNAME", "rideon")
	dbPass := getEnv("DB_PASSWORD", "rideon_secret")

	dsn := fmt.Sprintf("%s:%s@tcp(%s:%s)/%s?parseTime=true&loc=Asia%%2FJakarta&charset=utf8mb4",
		dbUser, dbPass, dbHost, dbPort, dbName)

	if paymentQAEnabled() {
		if os.Getenv("DB_SOCKET") != "/var/run/mysqld/mysqld.sock" || (dbName != "rideon_stage3_fresh" && dbName != "rideon_stage3_upgrade") {
			log.Fatal("[PAYMENT] Stage 3 requires the isolated QA schema and socket")
		}
		dsn = fmt.Sprintf("%s:%s@unix(/var/run/mysqld/mysqld.sock)/%s?parseTime=true", dbUser, os.Getenv("DB_PASSWORD"), dbName)
	}
	db, err := sql.Open("mysql", dsn)
	if err != nil {
		log.Fatalf("[RIDEON-API] failed to open mysql connection: %v", err)
	}
	db.SetMaxOpenConns(20)
	db.SetMaxIdleConns(5)
	if paymentQAEnabled() {
		var isolated bool
		if err := db.QueryRow(`SELECT @@skip_networking=1 AND @@hostname='rideon-stage3' AND COUNT(*)=1 AND MIN(BINARY marker)=BINARY 'synthetic-stage3-541aa8f' FROM stage3_qa_marker`).Scan(&isolated); err != nil || !isolated {
			log.Fatal("[PAYMENT] Stage 3 QA database marker or server identity mismatch")
		}
	}
	db.SetConnMaxLifetime(5 * time.Minute)

	uploadsDir := getEnv("UPLOADS_DIR", "/app/uploads")
	_ = os.MkdirAll(uploadsDir, 0755)

	jwtHours, _ := strconv.Atoi(getEnv("JWT_EXPIRES_HOURS", "168"))
	if jwtHours <= 0 {
		jwtHours = 168
	}
	offerSec, _ := strconv.Atoi(getEnv("DRIVER_OFFER_SECONDS", "16"))
	if offerSec <= 0 {
		offerSec = 16
	}
	negLimit, _ := strconv.ParseInt(getEnv("DRIVER_NEGATIVE_BALANCE_LIMIT", "20000"), 10, 64)
	if negLimit <= 0 {
		negLimit = 20000
	}
	withdrawFee, _ := strconv.ParseInt(getEnv("WITHDRAW_ADMIN_FEE", "2000"), 10, 64)
	if withdrawFee < 0 {
		withdrawFee = 2000
	}

	integration := func(key string) string {
		if os.Getenv("APP_ENV") != "production" {
			return ""
		}
		return strings.TrimSpace(os.Getenv(key))
	}
	jwtSecret := getEnv("JWT_SECRET", "change-me-rideon-jwt-secret-key-min-32-chars")
	if strings.EqualFold(strings.TrimSpace(os.Getenv("APP_ENV")), "production") && jwtSecret == "change-me-rideon-jwt-secret-key-min-32-chars" {
		log.Fatal("[RIDEON-API] JWT_SECRET must be configured in production")
	}
	srv := &Server{
		googleVerifier:        loadQAFirebaseVerifier(),
		db:                    db,
		jwtSecret:             jwtSecret,
		googleWebClientID:     integration("GOOGLE_WEB_CLIENT_ID"),
		googleAndroidClientID: integration("GOOGLE_ANDROID_CLIENT_ID"),
		jwtExpiresHours:       jwtHours,
		uploadsDir:            uploadsDir,
		publicBaseURL:         getEnv("PUBLIC_BASE_URL", "http://localhost:8088"),
		waGatewayURL:          strings.TrimRight(getEnv("WA_GATEWAY_URL", "http://wa-gateway:3100"), "/"),
		waGatewaySecret:       integration("WHATSAPP_GATEWAY_SECRET"),
		paygBaseURL:           strings.TrimRight(strings.TrimSpace(os.Getenv("PAYG_BASE_URL")), "/"),
		paygWebhookSecret:     strings.TrimSpace(os.Getenv("PAYG_WEBHOOK_SECRET")),
		aiServiceURL:          strings.TrimRight(getEnv("AI_SERVICE_URL", "http://ai-service:8083"), "/"),
		osrmBaseURL:           strings.TrimRight(integration("OSRM_BASE_URL"), "/"),
		resendAPIKey:          integration("RESEND_API_KEY"),
		resendFromEmail:       getEnv("RESEND_FROM_EMAIL", "noreply@rideons.app"),
		gmailUser:             integration("GMAIL_USER"),
		gmailAppPassword:      integration("GMAIL_APP_PASSWORD"),
		offerSeconds:          offerSec,
		negativeBalanceLimit:  negLimit,
		withdrawAdminFee:      withdrawFee,
		firebase: firebase.NewClientFromEnv(
			integration("FIREBASE_PROJECT_ID"),
			integration("FIREBASE_DATABASE_URL"),
			integration("FIREBASE_SERVICE_ACCOUNT_PATH"),
		),
	}
	if err := ensureSchemaMigrations(db); err != nil {
		log.Fatalf("[RIDEON-API] schema: %v", err)
	}
	if err := ensureOrderSchema(db); err != nil {
		log.Fatalf("[ORDER] schema: %v", err)
	}
	if err := ensurePaymentSchema(db); err != nil {
		log.Fatalf("[PAYMENT] schema: %v", err)
	}
	if err := ensureSettlementSchema(db); err != nil {
		log.Fatalf("[SETTLEMENT] schema: %v", err)
	}
	if err := ensureAuthSchema(db); err != nil {
		log.Fatalf("[AUTH] schema: %v", err)
	}
	if err := ensureCustomerPushSchema(db); err != nil {
		log.Fatalf("[PUSH] schema: %v", err)
	}
	if err := ensurePublicMediaSchema(db); err != nil {
		log.Fatalf("[MEDIA] public schema: %v", err)
	}
	if err := ensurePrivateMediaSchema(db); err != nil {
		log.Fatalf("[MEDIA] private schema: %v", err)
	}
	if root, err := srv.privateMediaRoot(); err != nil {
		log.Fatalf("[MEDIA] private storage: %v", err)
	} else if err := os.MkdirAll(root, 0700); err != nil {
		log.Fatalf("[MEDIA] private storage: %v", err)
	}

	address := "0.0.0.0:" + port
	if paymentQAEnabled() {
		address = "127.0.0.1:" + port
	}
	log.Printf("[RIDEON-API] listening on %s", address)
	if err := http.ListenAndServe(address, corsMiddleware(srv.routes())); err != nil {
		log.Fatalf("[RIDEON-API] server stopped: %v", err)
	}
}

func (srv *Server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("/v1/health", srv.handleHealth)
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/v1/app-version", srv.handleAppVersion)
	mux.HandleFunc("/v1/upload", srv.handleUpload)
	mux.HandleFunc("/uploads/", srv.servePublicUpload)
	mux.HandleFunc("/v1/media/", srv.handlePublicMedia)
	mux.HandleFunc("/v1/media/private", srv.handlePrivateMedia)
	mux.HandleFunc("/v1/media/private/", srv.handlePrivateMedia)
	mux.HandleFunc("/v1/internal/qris-paid", srv.handleInternalQRISPaid)

	// Auth & OTP
	mux.HandleFunc("/v1/auth/login", srv.handleLogin)
	mux.HandleFunc("/v1/auth/google", srv.handleGoogleLogin)
	mux.HandleFunc("/v1/auth/otp/send", srv.handleOTPSend)
	mux.HandleFunc("/v1/auth/otp/verify", srv.handleOTPVerify)
	mux.HandleFunc("/v1/auth/reset-password", srv.handleResetPassword)
	mux.HandleFunc("/v1/auth/register", srv.handleRegister)
	mux.HandleFunc("/v1/auth/me", srv.handleAuthMe)
	mux.HandleFunc("/v1/auth/push-device", srv.handleCustomerPushDevice)
	mux.HandleFunc("/v1/auth/push-device/revoke", srv.handleCustomerPushRevoke)
	mux.HandleFunc("/v1/auth/password", srv.handleAuthPassword)
	mux.HandleFunc("/v1/auth/verify-password", srv.handleAuthVerifyPassword)
	mux.HandleFunc("/v1/auth/addresses", srv.handleAuthAddresses)
	mux.HandleFunc("/v1/auth/addresses/", srv.handleAuthAddressByID)

	// Catalog, Promotions, Tourism, Favorites
	mux.HandleFunc("/v1/stores", srv.handleStores)
	mux.HandleFunc("/v1/stores/", srv.handleStoreSubtree)
	mux.HandleFunc("/v1/menus", srv.handlePublicMenus)
	mux.HandleFunc("/v1/promotions", srv.handlePromotions)
	mux.HandleFunc("/v1/promotions/", srv.handlePromotionByID)
	mux.HandleFunc("/v1/tourism", srv.handleTourism)
	mux.HandleFunc("/v1/favorites", srv.handleFavorites)
	mux.HandleFunc("/v1/favorites/", srv.handleFavoriteByID)

	// Orders & Drivers
	mux.HandleFunc("/v1/drivers/", srv.handleDriverSubtree)
	mux.HandleFunc("/v1/orders/capabilities", srv.handleOrderCapabilities)
	mux.HandleFunc("/v1/orders/estimate", srv.handleOrderEstimate)
	mux.HandleFunc("/v1/orders", srv.handleOrders)
	mux.HandleFunc("/v1/orders/", srv.handleOrderSubtree)

	// Wallets, Withdrawals, Talangan Claims, Support Tickets, Webhooks
	mux.HandleFunc("/v1/wallets/", srv.handleWalletsSubtree)
	mux.HandleFunc("/v1/withdrawals", srv.handleWithdrawals)
	mux.HandleFunc("/v1/talangan-claims", srv.handleTalanganClaims)
	mux.HandleFunc("/v1/talangan-claims/", srv.handleTalanganClaimSubtree)
	mux.HandleFunc("/v1/support-tickets", srv.handleSupportTickets)
	mux.HandleFunc("/v1/webhooks/wa", srv.handleWAWebhook)

	// Admin
	mux.HandleFunc("/v1/admin/overview", srv.requireAdmin(srv.handleAdminOverview))
	mux.HandleFunc("/v1/admin/map", srv.requireAdmin(srv.handleAdminMap))
	mux.HandleFunc("/v1/admin/registrations", srv.requireAdmin(srv.handleAdminRegistrations))
	mux.HandleFunc("/v1/admin/registrations/", srv.requireAdmin(srv.handleAdminRegistrationAction))
	mux.HandleFunc("/v1/admin/orders", srv.requireAdmin(srv.handleAdminOrders))
	mux.HandleFunc("POST /v1/admin/order-financial/{id}/simulate-refund/{event}", srv.requireAdmin(srv.simulateOrderRefund))
	mux.HandleFunc("GET /v1/admin/order-financial/{id}", srv.requireAdmin(func(w http.ResponseWriter, r *http.Request) {
		srv.handleOrderFinancial(w, r, r.PathValue("id"), true)
	}))
	mux.HandleFunc("/v1/admin/drivers", srv.requireAdmin(srv.handleAdminDrivers))
	mux.HandleFunc("/v1/admin/drivers/", srv.requireAdmin(srv.handleAdminDriverAction))
	mux.HandleFunc("/v1/admin/stores", srv.requireAdmin(srv.handleAdminStores))
	mux.HandleFunc("/v1/admin/stores/", srv.requireAdmin(srv.handleAdminStoreAction))
	mux.HandleFunc("/v1/admin/customers", srv.requireAdmin(srv.handleAdminCustomers))
	mux.HandleFunc("/v1/admin/finance", srv.requireAdmin(srv.handleAdminFinance))
	mux.HandleFunc("/v1/admin/withdrawals/", srv.requireAdmin(srv.handleAdminWithdrawalAction))
	mux.HandleFunc("/v1/admin/talangan-claims/", srv.requireAdmin(srv.handleAdminTalanganAction))
	mux.HandleFunc("/v1/admin/settings", srv.requireAdmin(srv.handleAdminSettings))
	mux.HandleFunc("/v1/admin/pricing-rules", srv.requireAdmin(srv.handleAdminPricingRules))
	mux.HandleFunc("/v1/admin/pricing-rules/", srv.requireAdmin(srv.handleAdminPricingRuleByID))
	mux.HandleFunc("/v1/admin/promotions", srv.requireAdmin(srv.handlePromotions))
	mux.HandleFunc("/v1/admin/promotions/", srv.requireAdmin(srv.handlePromotionByID))
	mux.HandleFunc("/v1/admin/tourism", srv.requireAdmin(srv.handleAdminTourism))
	mux.HandleFunc("/v1/admin/tourism/", srv.requireAdmin(srv.handleAdminTourismByID))
	mux.HandleFunc("/v1/admin/support-tickets/", srv.requireAdmin(srv.handleAdminSupportTicketReply))

	return mux
}

func corsMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, Authorization, X-Gateway-Secret")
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
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "unavailable", "database": "disconnected", "service": "rideon-api"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"status":                 "ok",
		"service":                "rideon-api",
		"environment":            os.Getenv("APP_ENV"),
		"customer_auth_contract": 1,
		"database":               "connected",
		"order_contract":         2,
		"finance_qa":             s.paymentSimulator(),
	})
}

func (s *Server) handleUpload(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if !parsePrivateMediaForm(w, r) {
		return
	}
	defer r.MultipartForm.RemoveAll()
	category := privateMediaFormCategory(r.MultipartForm)
	if r.Header.Get("Authorization") == "" && registrationMediaCategory(category) != "" {
		s.handleRegistrationMedia(w, r)
		return
	}
	if privateMediaCategory(category) != "" {
		s.handlePrivateMedia(w, r)
		return
	}
	writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Use the store, menu or platform media endpoint for catalog uploads"})
}

func slugifyFolderName(name string) string {
	name = strings.TrimSpace(name)
	if name == "" {
		return "unknown"
	}
	var sb strings.Builder
	lastDash := false
	for _, r := range name {
		if (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') {
			sb.WriteRune(r)
			lastDash = false
		} else if r == ' ' || r == '-' || r == '_' {
			if !lastDash && sb.Len() > 0 {
				sb.WriteRune('-')
				lastDash = true
			}
		}
	}
	res := strings.Trim(sb.String(), "-")
	if res == "" {
		return "unknown"
	}
	return res
}

func (s *Server) resolveUploadSubdir(ctx context.Context, claims *auth.Claims, rawCategory string) string {
	if claims == nil {
		return "pending"
	}
	raw := strings.ToLower(strings.TrimSpace(rawCategory))
	role := strings.ToUpper(strings.TrimSpace(claims.Role))

	switch role {
	case "CUSTOMER":
		userName := claims.Name
		if userName == "" && s.db != nil {
			_ = s.db.QueryRowContext(ctx, "SELECT name FROM users WHERE id = ? LIMIT 1", claims.UserID).Scan(&userName)
		}
		slug := slugifyFolderName(userName)
		folder := fmt.Sprintf("%s.%s", claims.UserID, slug)
		return path.Join("customer", folder, "profil")

	case "DRIVER":
		if raw == "talangan" || raw == "donation" || raw == "receipt" || raw == "goods" {
			return "talangan"
		}
		driverName := claims.Name
		if driverName == "" && s.db != nil {
			_ = s.db.QueryRowContext(ctx, "SELECT name FROM users WHERE id = ? LIMIT 1", claims.UserID).Scan(&driverName)
		}
		slug := slugifyFolderName(driverName)
		folder := fmt.Sprintf("%s.%s", claims.UserID, slug)
		if raw == "profil" || raw == "avatar" {
			return path.Join("driver", folder, "profil")
		}
		return path.Join("driver", folder, "dokumen")

	case "STORE":
		var storeID, storeName string
		if s.db != nil {
			_ = s.db.QueryRowContext(ctx, "SELECT id, store_name FROM stores WHERE user_id = ? OR id = ? LIMIT 1", claims.UserID, claims.UserID).Scan(&storeID, &storeName)
		}
		if storeID == "" {
			storeID = claims.UserID
		}
		if storeName == "" {
			storeName = claims.Name
		}
		slug := slugifyFolderName(storeName)
		folder := fmt.Sprintf("%s.%s", storeID, slug)

		switch raw {
		case "profil", "avatar":
			return path.Join("restoran", folder, "profil")
		case "promo":
			return path.Join("restoran", folder, "promo")
		case "menu/drink", "drink", "minuman":
			return path.Join("restoran", folder, "menu", "drink")
		case "menu/cemilan", "cemilan":
			return path.Join("restoran", folder, "menu", "cemilan")
		case "store", "banner", "logo":
			return path.Join("restoran", folder)
		default:
			return path.Join("restoran", folder, "menu", "food")
		}

	case "ADMIN":
		if raw == "wisata" {
			return "wisata"
		}
		if raw == "promo" || raw == "promo-rideon" {
			return "promo-RideOn"
		}
		return "general"

	default:
		return "general"
	}
}

func sanitizeSegment(in string) string {
	var b strings.Builder
	for _, r := range strings.ToLower(strings.TrimSpace(in)) {
		if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '-' || r == '_' {
			b.WriteRune(r)
		}
	}
	return b.String()
}

func requestBearer(r *http.Request) (string, error) {
	header := strings.TrimSpace(r.Header.Get("Authorization"))
	if !strings.HasPrefix(strings.ToLower(header), "bearer ") {
		return "", errors.New("missing bearer token")
	}
	return strings.TrimSpace(header[7:]), nil
}

// Preserve the legacy message while letting history and rating distinguish an outage.
var errCustomerSessionRead = errors.New("invalid session")

func (s *Server) extractClaims(r *http.Request) (*auth.Claims, error) {
	token, err := requestBearer(r)
	if err != nil {
		return nil, err
	}
	claims, err := auth.VerifyJWT(token, s.jwtSecret)
	if err != nil || claims.Role != "CUSTOMER" || s.db == nil {
		return claims, err
	}
	var version int64
	err = s.db.QueryRowContext(r.Context(), `SELECT session_version FROM users WHERE id=? AND role='CUSTOMER' AND status='ACTIVE'`, claims.UserID).Scan(&version)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return nil, errCustomerSessionRead
	}
	if err != nil || version != claims.SessionVersion {
		return nil, errors.New("invalid session")
	}
	return claims, nil
}

func (s *Server) activeSession(ctx context.Context, claims *auth.Claims) bool {
	var active bool
	return s.db != nil && s.db.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM users WHERE id=? AND role=? AND status='ACTIVE' AND session_version=?)`,
		claims.UserID, claims.Role, claims.SessionVersion).Scan(&active) == nil && active
}

func (s *Server) checkAdminRequest(w http.ResponseWriter, r *http.Request) bool {
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized: " + err.Error()})
		return false
	}
	if !strings.EqualFold(claims.Role, "ADMIN") {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: membutuhkan akses ADMIN"})
		return false
	}
	if !s.activeSession(r.Context(), claims) {
		authError(w, 403, "Sesi admin tidak aktif")
		return false
	}
	return true
}

func (s *Server) requireAdmin(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if !s.checkAdminRequest(w, r) {
			return
		}
		next(w, r)
	}
}

func normalizePhone(raw string) string {
	var digits strings.Builder
	for _, c := range raw {
		if c >= '0' && c <= '9' {
			digits.WriteRune(c)
		}
	}
	p := digits.String()
	if strings.HasPrefix(p, "0") {
		return "62" + p[1:]
	}
	return p
}

func (s *Server) getIntSetting(ctx context.Context, key string, fallback int) int {
	if s.db == nil {
		return fallback
	}
	var v string
	if err := s.db.QueryRowContext(ctx, "SELECT value FROM system_settings WHERE `key` = ? LIMIT 1", key).Scan(&v); err == nil {
		if n, pErr := strconv.Atoi(strings.TrimSpace(v)); pErr == nil && n > 0 {
			return n
		}
	}
	return fallback
}

func (s *Server) getInt64Setting(ctx context.Context, key string, fallback int64) int64 {
	var v string
	if err := s.db.QueryRowContext(ctx, "SELECT value FROM system_settings WHERE `key` = ? LIMIT 1", key).Scan(&v); err == nil {
		if n, pErr := strconv.ParseInt(strings.TrimSpace(v), 10, 64); pErr == nil && n >= 0 {
			return n
		}
	}
	return fallback
}

func (s *Server) sendResendEmail(toEmail, subject, htmlBody, replyTo string) bool {
	if s.resendAPIKey == "" {
		return false
	}
	payload := map[string]any{
		"from":    fmt.Sprintf("RideOn <%s>", s.resendFromEmail),
		"to":      []string{toEmail},
		"subject": subject,
		"html":    htmlBody,
	}
	if strings.TrimSpace(replyTo) != "" {
		payload["reply_to"] = strings.TrimSpace(replyTo)
	}
	b, _ := json.Marshal(payload)
	req, err := http.NewRequest(http.MethodPost, "https://api.resend.com/emails", bytes.NewReader(b))
	if err != nil {
		return false
	}
	req.Header.Set("Authorization", "Bearer "+s.resendAPIKey)
	req.Header.Set("Content-Type", "application/json")
	client := &http.Client{Timeout: 8 * time.Second}
	resp, rErr := client.Do(req)
	if rErr != nil {
		return false
	}
	defer resp.Body.Close()
	return resp.StatusCode >= 200 && resp.StatusCode < 300
}

func (s *Server) sendGmailSMTP(toEmail, subject, htmlBody string) bool {
	if s.gmailUser == "" || s.gmailAppPassword == "" {
		return false
	}
	authSMTP := smtp.PlainAuth("", s.gmailUser, s.gmailAppPassword, "smtp.gmail.com")
	msg := []byte(fmt.Sprintf("To: %s\r\nFrom: Tim Bantuan RideOn <%s>\r\nSubject: %s\r\nMIME-Version: 1.0\r\nContent-Type: text/html; charset=\"UTF-8\"\r\n\r\n%s\r\n",
		toEmail, s.gmailUser, subject, htmlBody))
	return smtp.SendMail("smtp.gmail.com:587", authSMTP, s.gmailUser, []string{toEmail}, msg) == nil
}

// sendEmailMessage sends one-way transactional emails (OTP, approval/rejection) via Resend first,
// failing over to Gmail SMTP when Resend is unavailable.
func (s *Server) sendEmailMessage(toEmail, subject, htmlBody string) (string, error) {
	if s.sendResendEmail(toEmail, subject, htmlBody, "") {
		return "resend", nil
	}
	if s.sendGmailSMTP(toEmail, subject, htmlBody) {
		return "gmail_smtp", nil
	}
	return "simulated_local", nil
}

// sendTwoWaySupportEmail sends 2-way CS ticket replies via Admin Gmail SMTP first so user
// replies land directly in the Admin inbox, falling back to Resend with Reply-To set.
func (s *Server) sendTwoWaySupportEmail(toEmail, subject, htmlBody string) (string, error) {
	if s.sendGmailSMTP(toEmail, subject, htmlBody) {
		return "gmail_smtp", nil
	}
	if s.sendResendEmail(toEmail, subject, htmlBody, s.gmailUser) {
		return "resend", nil
	}
	return "", errors.New("support email provider unavailable")
}

func (s *Server) notifyUserAsync(userID, title, body, emailSubject, emailHTML string) {
	if s.db == nil || strings.TrimSpace(userID) == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		var email, fcmToken sql.NullString
		// Customer pushes never consult the legacy profile token or send caller-supplied text.
		_ = s.db.QueryRowContext(ctx, `SELECT email, CASE WHEN role <> 'CUSTOMER' THEN fcm_token END FROM users WHERE id = ? LIMIT 1`, userID).Scan(&email, &fcmToken)
		if s.firebase != nil && fcmToken.Valid && strings.TrimSpace(fcmToken.String) != "" {
			_ = s.firebase.SendFCM(ctx, fcmToken.String, title, body, map[string]string{"title": title, "body": body})
		}
		if email.Valid && strings.TrimSpace(email.String) != "" && emailSubject != "" {
			_, _ = s.sendEmailMessage(strings.TrimSpace(email.String), emailSubject, emailHTML)
		}
	}()
}

func (s *Server) estimateOSRMDistance(ctx context.Context, lat1, lng1, lat2, lng2 float64) (float64, int, string) {
	if (lat1 == 0 && lng1 == 0) || (lat2 == 0 && lng2 == 0) {
		return 0, 0, ""
	}
	url := fmt.Sprintf("%s/route/v1/driving/%.6f,%.6f;%.6f,%.6f?overview=false",
		s.osrmBaseURL, lng1, lat1, lng2, lat2)
	client := &http.Client{Timeout: 3 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err == nil {
		resp, dErr := client.Do(req)
		if dErr == nil {
			defer resp.Body.Close()
			if resp.StatusCode == http.StatusOK {
				var parsed struct {
					Routes []struct {
						Distance float64 `json:"distance"`
						Duration float64 `json:"duration"`
					} `json:"routes"`
				}
				if json.NewDecoder(resp.Body).Decode(&parsed) == nil && len(parsed.Routes) > 0 && parsed.Routes[0].Distance > 0 {
					km := math.Round((parsed.Routes[0].Distance/1000.0)*100) / 100
					if km < 0.5 {
						km = 0.5
					}
					min := int(math.Ceil(parsed.Routes[0].Duration / 60.0))
					if min < 3 {
						min = 3
					}
					return km, min, "route"
				}
			}
		}
	}
	km := finance.HaversineRoadKm(lat1, lng1, lat2, lng2)
	min := int(math.Ceil(km * 2.5))
	if min < 4 {
		min = 4
	}
	return km, min, "approximate"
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

func (s *Server) handleAppVersion(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}

	app := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("app")))
	if app == "store" {
		app = "toko"
	}
	if app != "driver" && app != "toko" {
		app = "customer"
	}

	defaultURL := "https://play.google.com/store/apps/details?id=com.rideon.customer"
	defaultMsg := "Pembaruan aplikasi RideOn tersedia untuk pengalaman yang lebih baik."
	if app == "driver" {
		defaultURL = "https://play.google.com/store/apps/details?id=com.rideon.driver"
		defaultMsg = "Pembaruan aplikasi RideOn Driver tersedia untuk pengalaman yang lebih baik."
	} else if app == "toko" {
		defaultURL = "https://play.google.com/store/apps/details?id=com.rideon.page_toko"
		defaultMsg = "Pembaruan aplikasi RideOn Toko tersedia untuk pengalaman yang lebih baik."
	}

	ctx := r.Context()
	minVersion := s.getStringSetting(ctx, app+"_min_version", "1.0.0")
	minBuild := s.getIntSetting(ctx, app+"_min_build", 1)
	latestVersion := s.getStringSetting(ctx, app+"_latest_version", "1.0.0")
	latestBuild := s.getIntSetting(ctx, app+"_latest_build", 1)
	if latestBuild < minBuild {
		latestBuild = minBuild
	}
	updateURL := s.getStringSetting(ctx, app+"_update_url", defaultURL)
	message := s.getStringSetting(ctx, app+"_update_message", defaultMsg)

	writeJSON(w, http.StatusOK, map[string]any{
		"app":            app,
		"min_version":    minVersion,
		"min_build":      minBuild,
		"latest_version": latestVersion,
		"latest_build":   latestBuild,
		"update_url":     updateURL,
		"message":        message,
	})
}

func (s *Server) getStringSetting(ctx context.Context, key, fallback string) string {
	if s.db == nil {
		return fallback
	}
	var v string
	if err := s.db.QueryRowContext(ctx, "SELECT value FROM system_settings WHERE `key` = ? LIMIT 1", key).Scan(&v); err == nil {
		if trimmed := strings.TrimSpace(v); trimmed != "" {
			return trimmed
		}
	}
	return fallback
}
