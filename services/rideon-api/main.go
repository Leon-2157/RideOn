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
	"io"
	"log"
	"math"
	"net/http"
	"net/smtp"
	"os"
	"path/filepath"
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
	appEnv                string
	jwtSecret             string
	jwtExpiresHours       int
	googleWebClientID     string
	googleAndroidClientID string
	uploadsDir            string
	publicBaseURL        string
	waGatewayURL         string
	waGatewaySecret      string
	paygBaseURL          string
	paygWebhookSecret    string
	aiServiceURL         string
	osrmBaseURL          string
	resendAPIKey         string
	resendFromEmail      string
	gmailUser            string
	gmailAppPassword     string
	offerSeconds         int
	negativeBalanceLimit int64
	withdrawAdminFee     int64
	firebase             *firebase.Client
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

	db, err := sql.Open("mysql", dsn)
	if err != nil {
		log.Fatalf("[RIDEON-API] failed to open mysql connection: %v", err)
	}
	db.SetMaxOpenConns(20)
	db.SetMaxIdleConns(5)
	db.SetConnMaxLifetime(5 * time.Minute)
	ensureRideOnSchema(db)
	ensureSchemaMigrations(db)
	if err := ensureStoreVouchers(db); err != nil {
		log.Fatal(err)
	}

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

	jwtSecret := getEnv("JWT_SECRET", "change-me-rideon-jwt-secret-key-min-32-chars")
	appEnv := strings.ToLower(getEnv("APP_ENV", "development"))
	if appEnv == "production" && jwtSecret == "change-me-rideon-jwt-secret-key-min-32-chars" {
		log.Fatal("[RIDEON-API] JWT_SECRET must be changed from default placeholder in production")
	}

	srv := &Server{
		db:                    db,
		appEnv:                appEnv,
		jwtSecret:             jwtSecret,
		jwtExpiresHours:       jwtHours,
		googleWebClientID:     strings.TrimSpace(os.Getenv("GOOGLE_WEB_CLIENT_ID")),
		googleAndroidClientID: strings.TrimSpace(os.Getenv("GOOGLE_ANDROID_CLIENT_ID")),
		uploadsDir:            uploadsDir,
		publicBaseURL:        getEnv("PUBLIC_BASE_URL", "http://localhost:8088"),
		waGatewayURL:         strings.TrimRight(getEnv("WA_GATEWAY_URL", "http://wa-gateway:3100"), "/"),
		waGatewaySecret:      getEnv("WHATSAPP_GATEWAY_SECRET", "rideon-wa-internal-secret"),
		paygBaseURL:          strings.TrimRight(getEnv("PAYG_BASE_URL", "http://payg:8082"), "/"),
		paygWebhookSecret:    getEnv("PAYG_WEBHOOK_SECRET", "rideon-payg-internal-secret"),
		aiServiceURL:         strings.TrimRight(getEnv("AI_SERVICE_URL", "http://ai-service:8083"), "/"),
		osrmBaseURL:          strings.TrimRight(getEnv("OSRM_BASE_URL", "https://router.project-osrm.org"), "/"),
		resendAPIKey:         strings.TrimSpace(os.Getenv("RESEND_API_KEY")),
		resendFromEmail:      getEnv("RESEND_FROM_EMAIL", "noreply@rideon.my.id"),
		gmailUser:            strings.TrimSpace(os.Getenv("GMAIL_USER")),
		gmailAppPassword:     strings.TrimSpace(os.Getenv("GMAIL_APP_PASSWORD")),
		offerSeconds:         offerSec,
		negativeBalanceLimit: negLimit,
		withdrawAdminFee:     withdrawFee,
		firebase: firebase.NewClientFromEnv(
			getEnv("FIREBASE_PROJECT_ID", "rideon-9eb77"),
			getEnv("FIREBASE_DATABASE_URL", "https://rideon-9eb77-default-rtdb.asia-southeast1.firebasedatabase.app"),
			getEnv("FIREBASE_SERVICE_ACCOUNT_PATH", "/app/secrets/firebase-service-account.json"),
		),
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/v1/health", srv.handleHealth)
	mux.HandleFunc("/health", srv.handleHealth)
	mux.HandleFunc("/v1/app-version", srv.handleAppVersion)
	mux.HandleFunc("/v1/upload", srv.handleUpload)
	mux.Handle("/uploads/", srv.serveProtectedUploads(http.StripPrefix("/uploads/", http.FileServer(http.Dir(uploadsDir)))))
	mux.HandleFunc("/v1/internal/qris-paid", srv.handleInternalQRISPaid)

	// Auth & OTP
	mux.HandleFunc("/v1/auth/login", srv.handleLogin)
	mux.HandleFunc("/v1/auth/google", srv.handleGoogleLogin)
	mux.HandleFunc("/v1/auth/otp/send", srv.handleOTPSend)
	mux.HandleFunc("/v1/auth/otp/verify", srv.handleOTPVerify)
	mux.HandleFunc("/v1/auth/register", srv.handleRegister)
	mux.HandleFunc("/v1/auth/me", srv.handleAuthMe)
	mux.HandleFunc("/v1/auth/password", srv.handleAuthPassword)
	mux.HandleFunc("/v1/auth/verify-password", srv.handleVerifyPassword)
	mux.HandleFunc("/v1/auth/reset-password", srv.handleResetPassword)
	mux.HandleFunc("/v1/auth/addresses", srv.handleAuthAddresses)
	mux.HandleFunc("/v1/auth/addresses/", srv.handleAuthAddressByID)

	// Catalog, Promotions, Favorites
	mux.HandleFunc("/v1/stores", srv.handleStores)
	mux.HandleFunc("/v1/stores/", srv.handleStoreSubtree)
	mux.HandleFunc("/v1/menus", srv.handlePublicMenus)
	mux.HandleFunc("/v1/menus/reviews", srv.handleMenuReviews)
	mux.HandleFunc("/v1/store-vouchers", srv.handleStoreVouchers)
	mux.HandleFunc("/v1/promotions", srv.handlePromotions)
	mux.HandleFunc("/v1/promotions/", srv.handlePromotionByID)
	mux.HandleFunc("/v1/favorites", srv.handleFavorites)
	mux.HandleFunc("/v1/favorites/", srv.handleFavoriteByID)
	mux.HandleFunc("/v1/tourism", srv.handleTourism)
	mux.HandleFunc("/v1/tourism/nearby", srv.handleNearbyTourism)
	mux.HandleFunc("/v1/tourism/photo", srv.handleTourismPhoto)
	mux.HandleFunc("/v1/tourism/photo-submit", srv.handleSubmitTourismPhoto)
	mux.HandleFunc("/v1/tourism/reviews", srv.handleTourismReviews)

	// Orders & Drivers
	mux.HandleFunc("/v1/drivers/", srv.handleDriverSubtree)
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
	mux.HandleFunc("/v1/admin/orders/cleanup-stale", srv.requireAdmin(srv.handleAdminCleanupStaleOrders))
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
	mux.HandleFunc("/v1/admin/support-tickets/", srv.requireAdmin(srv.handleAdminSupportTicketReply))
	mux.HandleFunc("/v1/admin/tourism", srv.requireAdmin(srv.handleAdminTourism))
	mux.HandleFunc("/v1/admin/tourism/", srv.requireAdmin(srv.handleAdminTourismByID))

	srv.ensurePaymentMethodSchema()
	srv.startOrderDispatchWorker()

	log.Printf("[RIDEON-API] listening on 0.0.0.0:%s", port)
	if err := http.ListenAndServe("0.0.0.0:"+port, corsMiddleware(mux)); err != nil {
		log.Fatalf("[RIDEON-API] server stopped: %v", err)
	}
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
	dbStatus := "connected"
	if err := s.db.PingContext(r.Context()); err != nil {
		dbStatus = "error: " + err.Error()
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"status":   "ok",
		"service":  "rideon-api",
		"database": dbStatus,
	})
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
	abi := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("abi")))
	clientBuild := 0
	if bStr := strings.TrimSpace(r.URL.Query().Get("build")); bStr != "" {
		if n, err := strconv.Atoi(bStr); err == nil && n > 0 {
			clientBuild = n
		}
	}
	if abi == "arm64-v8a" {
		if arm64URL := s.getStringSetting(ctx, app+"_update_url_arm64", ""); arm64URL != "" {
			updateURL = arm64URL
		}
	}
	message := s.getStringSetting(ctx, app+"_update_message", defaultMsg)

	resp := map[string]any{
		"app":            app,
		"min_version":    minVersion,
		"min_build":      minBuild,
		"latest_version": latestVersion,
		"latest_build":   latestBuild,
		"update_url":     updateURL,
		"message":        message,
	}

	targetSHA := s.getStringSetting(ctx, app+"_apk_sha256", "")
	if abi == "arm64-v8a" {
		if arm64SHA := s.getStringSetting(ctx, app+"_apk_sha256_arm64", ""); arm64SHA != "" {
			targetSHA = arm64SHA
		}
	}
	if targetSHA != "" {
		resp["target_sha256"] = strings.ToLower(targetSHA)
	}

	patchURL := s.getStringSetting(ctx, app+"_patch_url", "")
	patchFromBuild := s.getIntSetting(ctx, app+"_patch_from_build", 0)
	patchSize := s.getInt64Setting(ctx, app+"_patch_size", 0)
	if abi == "arm64-v8a" {
		if arm64Patch := s.getStringSetting(ctx, app+"_patch_url_arm64", ""); arm64Patch != "" {
			patchURL = arm64Patch
		}
		if arm64PatchSize := s.getInt64Setting(ctx, app+"_patch_size_arm64", 0); arm64PatchSize > 0 {
			patchSize = arm64PatchSize
		}
	}
	if patchURL != "" && (patchFromBuild <= 0 || clientBuild <= 0 || clientBuild == patchFromBuild) {
		resp["patch_url"] = patchURL
		if patchFromBuild > 0 {
			resp["patch_from_build"] = patchFromBuild
		}
		if patchSize > 0 {
			resp["patch_size"] = patchSize
		}
	}

	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) handleUpload(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if err := r.ParseMultipartForm(15 << 20); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Failed to parse multipart form: " + err.Error()})
		return
	}
	file, header, err := r.FormFile("file")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "file field is required"})
		return
	}
	defer file.Close()

	ext := strings.ToLower(filepath.Ext(header.Filename))
	switch ext {
	case ".jpg", ".jpeg", ".png", ".webp", ".pdf":
	default:
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "unsupported file extension"})
		return
	}
	category := sanitizeSegment(r.FormValue("category"))
	if category == "" {
		category = "general"
	}
	switch category {
	case "driver", "driver_doc", "driver_docs", "driver_ktp", "driver_sim", "driver_stnk", "driver_bank", "driver_skck", "store", "store_doc", "store_docs", "pending":
		// Pre-registration document uploads are permitted without an existing JWT.
	default:
		if _, err := s.extractClaims(r); err != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
			return
		}
	}
	targetDir := filepath.Join(s.uploadsDir, category)
	_ = os.MkdirAll(targetDir, 0755)

	filename := fmt.Sprintf("%d-%s%s", time.Now().Unix(), newUUIDv4()[:8], ext)
	destPath := filepath.Join(targetDir, filename)

	out, err := os.Create(destPath)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to create destination file"})
		return
	}
	defer out.Close()

	size, err := io.Copy(out, file)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to write uploaded file"})
		return
	}

	relURL := fmt.Sprintf("/uploads/%s/%s", category, filename)
	writeJSON(w, http.StatusCreated, map[string]any{
		"url":       relURL,
		"full_url":  strings.TrimRight(s.publicBaseURL, "/") + relURL,
		"filename":  filename,
		"category":  category,
		"size_byte": size,
	})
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

func (s *Server) extractClaims(r *http.Request) (*auth.Claims, error) {
	header := strings.TrimSpace(r.Header.Get("Authorization"))
	if !strings.HasPrefix(strings.ToLower(header), "bearer ") {
		return nil, errors.New("missing bearer token")
	}
	token := strings.TrimSpace(header[7:])
	return auth.VerifyJWT(token, s.jwtSecret)
}

func (s *Server) requireAuth(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if _, err := s.extractClaims(r); err != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
			return
		}
		next(w, r)
	}
}

func (s *Server) serveProtectedUploads(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		lowerPath := strings.ToLower(r.URL.Path)
		isSensitiveDoc := strings.Contains(lowerPath, "/dokumen/") ||
			strings.Contains(lowerPath, "/driver_ktp") ||
			strings.Contains(lowerPath, "/driver_sim") ||
			strings.Contains(lowerPath, "/driver_stnk")
		if isSensitiveDoc {
			claims, err := s.extractClaims(r)
			if err != nil {
				writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized: dokumen identitas bersifat rahasia"})
				return
			}
			isMgmt := strings.EqualFold(claims.Role, "ADMIN") || strings.EqualFold(claims.Role, "OWNER")
			isOwnerDriver := strings.EqualFold(claims.Role, "DRIVER") && claims.UserID != "" &&
				strings.Contains(lowerPath, "/driver/"+strings.ToLower(claims.UserID)+".")
			if !isMgmt && !isOwnerDriver {
				writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: akses dokumen rahasia dibatasi"})
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

func (s *Server) requireAdmin(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		claims, err := s.extractClaims(r)
		if err != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized: " + err.Error()})
			return
		}
		if !strings.EqualFold(claims.Role, "ADMIN") && !strings.EqualFold(claims.Role, "OWNER") {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: membutuhkan akses ADMIN atau OWNER"})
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

func (s *Server) getStringSetting(ctx context.Context, key, fallback string) string {
	var v string
	if err := s.db.QueryRowContext(ctx, "SELECT value FROM system_settings WHERE `key` = ? LIMIT 1", key).Scan(&v); err == nil {
		if trimmed := strings.TrimSpace(v); trimmed != "" {
			return trimmed
		}
	}
	return fallback
}

func (s *Server) getIntSetting(ctx context.Context, key string, fallback int) int {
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

func (s *Server) sendEmailMessage(toEmail, subject, htmlBody string) (string, error) {
	if prov, ok := s.sendViaResend(toEmail, subject, htmlBody, ""); ok {
		return prov, nil
	}
	if prov, ok := s.sendViaGmailSMTP(toEmail, subject, htmlBody); ok {
		return prov, nil
	}
	return "", fmt.Errorf("email provider not configured")
}

// sendTwoWaySupportEmail prioritizes Gmail SMTP for 2-way CS ticket replies
// so customers can reply directly to the Admin Gmail inbox, falling back to
// Resend with Reply-To set when Gmail SMTP is not configured.
func (s *Server) sendTwoWaySupportEmail(toEmail, subject, htmlBody string) (string, error) {
	if prov, ok := s.sendViaGmailSMTP(toEmail, subject, htmlBody); ok {
		return prov, nil
	}
	if prov, ok := s.sendViaResend(toEmail, subject, htmlBody, s.gmailUser); ok {
		return prov, nil
	}
	return "", fmt.Errorf("email provider not configured")
}

func (s *Server) sendViaResend(toEmail, subject, htmlBody, replyTo string) (string, bool) {
	if s.resendAPIKey == "" {
		return "", false
	}
	payload := map[string]any{
		"from":    fmt.Sprintf("RideOn Indonesia <%s>", s.resendFromEmail),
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
		return "", false
	}
	req.Header.Set("Authorization", "Bearer "+s.resendAPIKey)
	req.Header.Set("Content-Type", "application/json")
	client := &http.Client{Timeout: 8 * time.Second}
	resp, rErr := client.Do(req)
	if rErr != nil {
		return "", false
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		return "resend", true
	}
	return "", false
}

func (s *Server) sendViaGmailSMTP(toEmail, subject, htmlBody string) (string, bool) {
	if s.gmailUser == "" || s.gmailAppPassword == "" {
		return "", false
	}
	authSMTP := smtp.PlainAuth("", s.gmailUser, s.gmailAppPassword, "smtp.gmail.com")
	msg := []byte(fmt.Sprintf("To: %s\r\nFrom: Tim Bantuan RideOn <%s>\r\nSubject: %s\r\nMIME-Version: 1.0\r\nContent-Type: text/html; charset=\"UTF-8\"\r\n\r\n%s\r\n",
		toEmail, s.gmailUser, subject, htmlBody))
	if err := smtp.SendMail("smtp.gmail.com:587", authSMTP, s.gmailUser, []string{toEmail}, msg); err == nil {
		return "gmail_smtp", true
	}
	return "", false
}

func (s *Server) notifyUserAsync(userID, title, body, emailSubject, emailHTML string) {
	if strings.TrimSpace(userID) == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		var email, fcmToken sql.NullString
		_ = s.db.QueryRowContext(ctx, `SELECT email, fcm_token FROM users WHERE id = ? LIMIT 1`, userID).Scan(&email, &fcmToken)
		if s.firebase != nil && fcmToken.Valid && strings.TrimSpace(fcmToken.String) != "" {
			_ = s.firebase.SendFCM(ctx, fcmToken.String, title, body, map[string]string{"title": title, "body": body})
		}
		if email.Valid && strings.TrimSpace(email.String) != "" && emailSubject != "" {
			_, _ = s.sendEmailMessage(strings.TrimSpace(email.String), emailSubject, emailHTML)
		}
	}()
}

func (s *Server) sendWhatsAppToPhoneAsync(rawPhone, message string) {
	target := normalizePhone(rawPhone)
	if target == "" || strings.TrimSpace(message) == "" || strings.TrimSpace(s.waGatewayURL) == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
		defer cancel()
		waPayload, _ := json.Marshal(map[string]any{
			"target":  target,
			"message": message,
		})
		waReq, err := http.NewRequestWithContext(ctx, http.MethodPost, s.waGatewayURL+"/send", bytes.NewReader(waPayload))
		if err != nil {
			return
		}
		waReq.Header.Set("Content-Type", "application/json")
		waReq.Header.Set("X-Gateway-Secret", s.waGatewaySecret)
		client := &http.Client{Timeout: 5 * time.Second}
		if waResp, dErr := client.Do(waReq); dErr == nil {
			waResp.Body.Close()
		}
	}()
}

func (s *Server) sendWhatsAppToUserAsync(userID, message string) {
	if strings.TrimSpace(userID) == "" || strings.TrimSpace(message) == "" || strings.TrimSpace(s.waGatewayURL) == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
		defer cancel()
		var phone sql.NullString
		_ = s.db.QueryRowContext(ctx, `SELECT phone FROM users WHERE id = ? LIMIT 1`, userID).Scan(&phone)
		if !phone.Valid || strings.TrimSpace(phone.String) == "" {
			return
		}
		s.sendWhatsAppToPhoneAsync(phone.String, message)
	}()
}

func (s *Server) notifyPaymentReceiverAsync(ctx context.Context, message string) {
	if strings.TrimSpace(message) == "" || strings.TrimSpace(s.waGatewayURL) == "" {
		return
	}
	var phone string
	if s.db != nil {
		_ = s.db.QueryRowContext(ctx, `SELECT value FROM system_settings WHERE `+"`key`"+` = 'payment_notify_phone' LIMIT 1`).Scan(&phone)
	}
	phone = strings.TrimSpace(phone)
	if phone == "" {
		phone = getEnv("PAYMENT_NOTIFY_PHONE", "")
	}
	if phone == "" {
		return
	}
	s.sendWhatsAppToPhoneAsync(phone, message)
}

func (s *Server) estimateOSRMDistance(ctx context.Context, lat1, lng1, lat2, lng2 float64) (float64, int) {
	url := fmt.Sprintf("%s/route/v1/driving/%.6f,%.6f;%.6f,%.6f?overview=false",
		s.osrmBaseURL, lng1, lat1, lng2, lat2)
	client := &http.Client{Timeout: 3 * time.Second}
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
					return km, min
				}
			}
		}
	}
	km := finance.HaversineRoadKm(lat1, lng1, lat2, lng2)
	min := int(math.Ceil(km * 2.5))
	if min < 4 {
		min = 4
	}
	return km, min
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
