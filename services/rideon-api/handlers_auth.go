package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"math/rand"
	"net/http"
	"net/url"
	"strings"
	"time"

	"rideon-api/internal/auth"
)

type loginRequest struct {
	Identifier string `json:"identifier"`
	Email      string `json:"email"`
	Phone      string `json:"phone"`
	Password   string `json:"password"`
	Role       string `json:"role"`
}

func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var req loginRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	ident := strings.TrimSpace(req.Identifier)
	if ident == "" {
		ident = strings.TrimSpace(req.Email)
	}
	if ident == "" {
		ident = strings.TrimSpace(req.Phone)
	}
	if ident == "" || strings.TrimSpace(req.Password) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Email/Nomor WA dan password wajib diisi"})
		return
	}

	var (
		userID    string
		email     sql.NullString
		phone     sql.NullString
		name      string
		role      string
		status    string
		avatarURL sql.NullString
	)

	reqRole := strings.ToUpper(strings.TrimSpace(req.Role))
	normPhone := normalizePhone(ident)
	if normPhone == "" {
		normPhone = ident
	}
	var (
		rows *sql.Rows
		err  error
	)
	if reqRole == "ADMIN" || reqRole == "OWNER" {
		rows, err = s.db.QueryContext(r.Context(), `
			SELECT id, email, phone, password_hash, name, role, status, avatar_url
			FROM users WHERE (email = ? OR phone = ?) AND role IN ('ADMIN', 'OWNER')
			LIMIT 5
		`, ident, normPhone)
	} else if reqRole == "CUSTOMER" || reqRole == "DRIVER" || reqRole == "STORE" {
		rows, err = s.db.QueryContext(r.Context(), `
			SELECT id, email, phone, password_hash, name, role, status, avatar_url
			FROM users WHERE (email = ? OR phone = ?) AND role = ?
			LIMIT 5
		`, ident, normPhone, reqRole)
	} else {
		rows, err = s.db.QueryContext(r.Context(), `
			SELECT id, email, phone, password_hash, name, role, status, avatar_url
			FROM users WHERE email = ? OR phone = ?
			ORDER BY FIELD(role, 'CUSTOMER', 'STORE', 'DRIVER', 'ADMIN', 'OWNER')
			LIMIT 10
		`, ident, normPhone)
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer rows.Close()

	matched := false
	for rows.Next() {
		var (
			cID, cName, cRole, cStatus         string
			cEmail, cPhone, cPassHash, cAvatar sql.NullString
		)
		if scanErr := rows.Scan(&cID, &cEmail, &cPhone, &cPassHash, &cName, &cRole, &cStatus, &cAvatar); scanErr != nil {
			continue
		}
		if cPassHash.Valid && auth.CheckPassword(cPassHash.String, req.Password) {
			userID, email, phone, name, role, status, avatarURL = cID, cEmail, cPhone, cName, cRole, cStatus, cAvatar
			matched = true
			break
		}
	}
	if !matched {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Email/Nomor WA atau kata sandi salah"})
		return
	}

	if (strings.EqualFold(role, "DRIVER") || strings.EqualFold(role, "STORE")) && !strings.EqualFold(status, "ACTIVE") {
		msg := fmt.Sprintf("Akun Mitra Anda berstatus %s. Hubungi Admin RideOn.", status)
		if strings.EqualFold(status, "PENDING_APPROVAL") {
			msg = "Akun Mitra Anda masih menunggu persetujuan Admin. Silakan tunggu verifikasi maksimal 1x24 jam."
		}
		writeJSON(w, http.StatusForbidden, map[string]any{
			"error":  msg,
			"status": status,
			"role":   role,
		})
		return
	}

	token, err := auth.GenerateJWT(s.jwtSecret, s.jwtExpiresHours, userID, role, status, email.String, name)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	profile := s.buildUserProfile(r.Context(), userID, email.String, phone.String, name, role, status, avatarURL.String)
	writeJSON(w, http.StatusOK, map[string]any{
		"token": token,
		"user":  profile,
	})
}

type googleLoginRequest struct {
	IDToken   string `json:"id_token"`
	GoogleUID string `json:"google_uid"`
	Email     string `json:"email"`
	Name      string `json:"name"`
	AvatarURL string `json:"avatar_url"`
	Role      string `json:"role"`
}

func (s *Server) verifyGoogleIDToken(ctx context.Context, idToken string) (email, sub, name, picture string, err error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, "https://oauth2.googleapis.com/tokeninfo?id_token="+url.QueryEscape(idToken), nil)
	if err != nil {
		return "", "", "", "", err
	}
	client := &http.Client{Timeout: 6 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return "", "", "", "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", "", "", "", errors.New("invalid Google ID token")
	}
	var payload struct {
		Email         string `json:"email"`
		EmailVerified string `json:"email_verified"`
		Sub           string `json:"sub"`
		Aud           string `json:"aud"`
		Name          string `json:"name"`
		Picture       string `json:"picture"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return "", "", "", "", err
	}
	if !strings.EqualFold(payload.EmailVerified, "true") || strings.TrimSpace(payload.Email) == "" || strings.TrimSpace(payload.Sub) == "" {
		return "", "", "", "", errors.New("Google email not verified")
	}
	if s.googleWebClientID != "" || s.googleAndroidClientID != "" {
		if payload.Aud != s.googleWebClientID && payload.Aud != s.googleAndroidClientID {
			return "", "", "", "", errors.New("Google token audience mismatch")
		}
	}
	return strings.TrimSpace(payload.Email), strings.TrimSpace(payload.Sub), strings.TrimSpace(payload.Name), strings.TrimSpace(payload.Picture), nil
}

func (s *Server) handleGoogleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var req googleLoginRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	idToken := strings.TrimSpace(req.IDToken)
	email := strings.TrimSpace(req.Email)
	googleUID := strings.TrimSpace(req.GoogleUID)
	if idToken != "" {
		vEmail, vSub, vName, vPic, vErr := s.verifyGoogleIDToken(r.Context(), idToken)
		if vErr != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized: " + vErr.Error()})
			return
		}
		email = vEmail
		googleUID = vSub
		if strings.TrimSpace(req.Name) == "" && vName != "" {
			req.Name = vName
		}
		if strings.TrimSpace(req.AvatarURL) == "" && vPic != "" {
			req.AvatarURL = vPic
		}
	} else if s.appEnv == "production" {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "id_token is required"})
		return
	}
	if email == "" && googleUID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "email or google_uid is required"})
		return
	}

	var (
		userID string
		uEmail sql.NullString
		uPhone sql.NullString
		uName  string
		uRole  string
		uStat  string
		uAvt   sql.NullString
	)
	reqRole := strings.ToUpper(strings.TrimSpace(req.Role))
	if reqRole != "DRIVER" && reqRole != "STORE" && reqRole != "ADMIN" && reqRole != "OWNER" {
		reqRole = "CUSTOMER"
	}
	err := s.db.QueryRowContext(r.Context(), `
		SELECT id, email, phone, name, role, status, avatar_url
		FROM users
		WHERE ((google_uid IS NOT NULL AND google_uid = ?) OR (email IS NOT NULL AND email = ?))
		  AND role = ?
		LIMIT 1
	`, googleUID, email, reqRole).Scan(&userID, &uEmail, &uPhone, &uName, &uRole, &uStat, &uAvt)

	if errors.Is(err, sql.ErrNoRows) {
		if reqRole == "DRIVER" || reqRole == "STORE" {
			roleLabel := "Driver"
			if reqRole == "STORE" {
				roleLabel = "Toko"
			}
			writeJSON(w, http.StatusNotFound, map[string]any{
				"error": fmt.Sprintf("Akun Mitra %s dengan email ini belum terdaftar. Silakan daftar terlebih dahulu dan lengkapi data serta dokumen.", roleLabel),
				"code":  "PARTNER_NOT_REGISTERED",
				"role":  reqRole,
			})
			return
		}
		userID = newUUIDv4()
		uName = strings.TrimSpace(req.Name)
		if uName == "" {
			uName = strings.Split(email, "@")[0]
		}
		uRole = "CUSTOMER"
		uStat = "ACTIVE"
		var gVal any = nil
		if googleUID != "" {
			gVal = googleUID
		}
		var eVal any = nil
		if email != "" {
			eVal = email
		}
		_, iErr := s.db.ExecContext(r.Context(), `
			INSERT INTO users (id, email, google_uid, firebase_uid, name, role, status, avatar_url)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?)
		`, userID, eVal, gVal, "fb-"+userID[:8], uName, uRole, uStat, req.AvatarURL)
		if iErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": iErr.Error()})
			return
		}
		_, _ = s.db.ExecContext(r.Context(), `
			INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'CUSTOMER', ?, 0)
		`, newUUIDv4(), userID)
		payloadBytes, _ := json.Marshal(map[string]any{
			"name":   uName,
			"email":  email,
			"source": "google",
		})
		_, _ = s.db.ExecContext(r.Context(), `
			INSERT INTO registrations (id, user_id, applicant_role, status, payload_json, reviewed_at)
			VALUES (?, ?, 'CUSTOMER', 'APPROVED', ?, NOW())
		`, newUUIDv4(), userID, string(payloadBytes))
		uEmail = sql.NullString{String: email, Valid: email != ""}
		uAvt = sql.NullString{String: req.AvatarURL, Valid: req.AvatarURL != ""}
	} else if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if strings.EqualFold(uRole, "ADMIN") && idToken == "" {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: ADMIN login requires verified Google ID token"})
		return
	}
	if (strings.EqualFold(uRole, "DRIVER") || strings.EqualFold(uRole, "STORE")) && !strings.EqualFold(uStat, "ACTIVE") {
		msg := fmt.Sprintf("Akun Mitra Anda berstatus %s. Hubungi Admin RideOn.", uStat)
		if strings.EqualFold(uStat, "PENDING_APPROVAL") {
			msg = "Akun Mitra Anda masih menunggu persetujuan Admin. Silakan tunggu verifikasi maksimal 1x24 jam."
		}
		writeJSON(w, http.StatusForbidden, map[string]any{
			"error":  msg,
			"status": uStat,
			"role":   uRole,
		})
		return
	}

	if strings.EqualFold(uRole, "STORE") {
		var storeCount int
		if cErr := s.db.QueryRowContext(r.Context(), `SELECT COUNT(*) FROM stores WHERE user_id = ?`, userID).Scan(&storeCount); cErr == nil && storeCount == 0 {
			storeID := newUUIDv4()
			pinHash, _ := auth.HashPassword("123456")
			_, _ = s.db.ExecContext(r.Context(), `
				INSERT INTO stores (id, user_id, store_name, category, description, address, lat, lng, is_open, open_time, close_time, pin_hash)
				VALUES (?, ?, ?, 'Kuliner', 'Mitra Toko RideOn', 'Lhokseumawe', 5.2041, 97.0638, 0, '08:00', '22:00', ?)
			`, storeID, userID, "Toko "+uName, pinHash)
			_, _ = s.db.ExecContext(r.Context(), `
				INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'STORE', ?, 0)
			`, newUUIDv4(), storeID)
		}
	}

	token, err := auth.GenerateJWT(s.jwtSecret, s.jwtExpiresHours, userID, uRole, uStat, uEmail.String, uName)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	profile := s.buildUserProfile(r.Context(), userID, uEmail.String, uPhone.String, uName, uRole, uStat, uAvt.String)
	writeJSON(w, http.StatusOK, map[string]any{
		"token": token,
		"user":  profile,
	})
}

type otpSendRequest struct {
	Target  string `json:"target"`
	Channel string `json:"channel"` // EMAIL or WHATSAPP
	Purpose string `json:"purpose"` // LOGIN, REGISTER, RESET_PASSWORD
}

func (s *Server) handleOTPSend(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var req otpSendRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	target := strings.TrimSpace(req.Target)
	if target == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "target is required"})
		return
	}
	channel := strings.ToUpper(strings.TrimSpace(req.Channel))
	if channel != "EMAIL" && channel != "WHATSAPP" {
		if strings.Contains(target, "@") {
			channel = "EMAIL"
		} else {
			channel = "WHATSAPP"
		}
	}
	if channel == "WHATSAPP" {
		target = normalizePhone(target)
	}
	purpose := strings.ToUpper(strings.TrimSpace(req.Purpose))
	switch purpose {
	case "LOGIN", "REGISTER", "RESET_PASSWORD":
	default:
		purpose = "REGISTER"
	}

	code := fmt.Sprintf("%06d", 100000+rand.Intn(900000))
	otpHash, err := auth.HashPassword(code)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	providerUsed := ""

	if channel == "WHATSAPP" {
		payload, _ := json.Marshal(map[string]any{
			"phoneNumber": target,
			"purpose":     strings.ToLower(purpose),
			"code":        code,
		})
		client := &http.Client{Timeout: 15 * time.Second}
		waReq, reqErr := http.NewRequestWithContext(r.Context(), http.MethodPost, s.waGatewayURL+"/api/send-otp", bytes.NewReader(payload))
		if reqErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"success": false, "error": "Gagal menyiapkan permintaan OTP WhatsApp."})
			return
		}
		waReq.Header.Set("Content-Type", "application/json")
		waReq.Header.Set("X-Gateway-Secret", s.waGatewaySecret)
		resp, dErr := client.Do(waReq)
		if dErr != nil {
			writeJSON(w, http.StatusBadGateway, map[string]any{"success": false, "error": "Tidak dapat menghubungi WhatsApp Gateway."})
			return
		}
		defer resp.Body.Close()
		var waResp map[string]any
		_ = json.NewDecoder(resp.Body).Decode(&waResp)
		if resp.StatusCode < 200 || resp.StatusCode >= 300 || waResp["success"] == false {
			errMsg := "Gagal mengirim kode OTP via WhatsApp."
			if msg, ok := waResp["error"].(string); ok && strings.TrimSpace(msg) != "" {
				errMsg = msg
			}
			writeJSON(w, http.StatusServiceUnavailable, map[string]any{"success": false, "error": errMsg})
			return
		}
		providerUsed = "wa-gateway"
	} else {
		html := fmt.Sprintf(`<div style="font-family:sans-serif;max-width:480px;margin:auto;padding:24px;border:1px solid #e5e7eb;border-radius:12px;">
			<h2 style="color:#6B48FC;margin-top:0;">RideOn Indonesia</h2>
			<p>Kode verifikasi OTP (%s) Anda adalah:</p>
			<div style="font-size:28px;font-weight:700;letter-spacing:4px;padding:12px 16px;background:#f5f3ff;color:#17152B;border-radius:8px;text-align:center;">%s</div>
			<p style="font-size:12px;color:#6b7280;">Berlaku selama 5 menit. Jangan berikan kode ini kepada siapa pun.</p>
		</div>`, purpose, code)
		prov, sendErr := s.sendEmailMessage(target, "Kode Verifikasi OTP RideOn", html)
		if sendErr != nil || prov == "" || prov == "simulated_local" {
			writeJSON(w, http.StatusServiceUnavailable, map[string]any{"success": false, "error": "Layanan pengiriman email OTP sedang tidak tersedia."})
			return
		}
		providerUsed = prov
	}

	_, _ = s.db.ExecContext(r.Context(), `
		UPDATE otp_verifications SET is_used = 1
		WHERE target = ? AND channel = ? AND is_used = 0
	`, target, channel)

	otpID := newUUIDv4()
	expiresAt := time.Now().Add(5 * time.Minute)
	_, err = s.db.ExecContext(r.Context(), `
		INSERT INTO otp_verifications (id, target, channel, otp_hash, purpose, attempts, is_used, expires_at)
		VALUES (?, ?, ?, ?, ?, 0, 0, ?)
	`, otpID, target, channel, otpHash, purpose, expiresAt)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	resp := map[string]any{
		"success":       true,
		"target":        target,
		"channel":       channel,
		"purpose":       purpose,
		"provider_used": providerUsed,
		"simulated":     false,
		"expires_at":    expiresAt.Format(time.RFC3339),
	}
	writeJSON(w, http.StatusOK, resp)
}

type otpVerifyRequest struct {
	Target  string `json:"target"`
	Channel string `json:"channel"`
	Code    string `json:"code"`
}

func (s *Server) handleOTPVerify(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var req otpVerifyRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	target := strings.TrimSpace(req.Target)
	channel := strings.ToUpper(strings.TrimSpace(req.Channel))
	if channel == "" {
		if strings.Contains(target, "@") {
			channel = "EMAIL"
		} else {
			channel = "WHATSAPP"
		}
	}
	if channel == "WHATSAPP" {
		target = normalizePhone(target)
	}
	code := strings.TrimSpace(req.Code)
	if target == "" || code == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "target and code are required"})
		return
	}

	var (
		id        string
		otpHash   string
		attempts  int
		expiresAt time.Time
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT id, otp_hash, attempts, expires_at
		FROM otp_verifications
		WHERE target = ? AND channel = ? AND is_used = 0
		ORDER BY created_at DESC
		LIMIT 1
	`, target, channel).Scan(&id, &otpHash, &attempts, &expiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kode OTP tidak ditemukan atau sudah digunakan"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if time.Now().After(expiresAt) {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kode OTP sudah kedaluwarsa"})
		return
	}
	if attempts >= 5 {
		writeJSON(w, http.StatusTooManyRequests, map[string]any{"error": "Terlalu banyak percobaan OTP yang salah"})
		return
	}
	if !auth.CheckPassword(otpHash, code) {
		_, _ = s.db.ExecContext(r.Context(), `UPDATE otp_verifications SET attempts = attempts + 1 WHERE id = ?`, id)
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kode OTP tidak sesuai"})
		return
	}

	_, _ = s.db.ExecContext(r.Context(), `UPDATE otp_verifications SET is_used = 1 WHERE id = ?`, id)
	writeJSON(w, http.StatusOK, map[string]any{
		"success":  true,
		"verified": true,
		"target":   target,
		"channel":  channel,
	})
}

type registerRequest struct {
	Name           string  `json:"name"`
	Email          string  `json:"email"`
	Phone          string  `json:"phone"`
	Password       string  `json:"password"`
	Role           string  `json:"role"` // CUSTOMER, DRIVER, STORE
	VehicleType    string  `json:"vehicle_type"`
	VehicleBrand   string  `json:"vehicle_brand"`
	VehiclePlate   string  `json:"vehicle_plate"`
	KTPNumber      string  `json:"ktp_number"`
	SIMNumber      string  `json:"sim_number"`
	KTPPhotoURL    string  `json:"ktp_photo_url"`
	SIMPhotoURL    string  `json:"sim_photo_url"`
	STNKPhotoURL   string  `json:"stnk_photo_url"`
	StoreName      string  `json:"store_name"`
	Category       string  `json:"category"`
	Description    string  `json:"description"`
	Address        string  `json:"address"`
	Lat            float64 `json:"lat"`
	Lng            float64 `json:"lng"`
	StorePin       string  `json:"store_pin"`
	BusinessDocURL string  `json:"business_doc_url"`
	OpenTime       string  `json:"open_time"`
	CloseTime      string  `json:"close_time"`
}

func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var req registerRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	name := strings.TrimSpace(req.Name)
	email := strings.TrimSpace(req.Email)
	phone := normalizePhone(req.Phone)
	if name == "" || (email == "" && phone == "") || len(req.Password) < 6 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Nama, Email/Nomor WA, dan password (minimal 6 karakter) wajib diisi"})
		return
	}

	role := strings.ToUpper(strings.TrimSpace(req.Role))
	switch role {
	case "DRIVER", "STORE", "CUSTOMER":
	default:
		role = "CUSTOMER"
	}

	userStatus := "ACTIVE"
	if role == "DRIVER" || role == "STORE" {
		userStatus = "PENDING_APPROVAL"
	}

	passHash, err := auth.HashPassword(req.Password)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	userID := newUUIDv4()
	var eVal, pVal any
	if email != "" {
		eVal = email
	}
	if phone != "" {
		pVal = phone
	}

	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO users (id, email, phone, password_hash, firebase_uid, name, role, status)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)
	`, userID, eVal, pVal, passHash, "fb-"+userID[:12], name, role, userStatus)
	if err != nil {
		writeJSON(w, http.StatusConflict, map[string]any{"error": "Email atau Nomor WA sudah terdaftar untuk peran " + role + "."})
		return
	}

	if role == "CUSTOMER" {
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'CUSTOMER', ?, 0)
		`, newUUIDv4(), userID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		payloadBytes, _ := json.Marshal(map[string]any{
			"name":  name,
			"email": email,
			"phone": phone,
		})
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO registrations (id, user_id, applicant_role, status, payload_json, reviewed_at)
			VALUES (?, ?, 'CUSTOMER', 'APPROVED', ?, NOW())
		`, newUUIDv4(), userID, string(payloadBytes))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	} else if role == "DRIVER" {
		driverID := newUUIDv4()
		vType := strings.ToUpper(strings.TrimSpace(req.VehicleType))
		if vType != "MOBIL" {
			vType = "MOTOR"
		}
		vBrand := strings.TrimSpace(req.VehicleBrand)
		if vBrand == "" {
			vBrand = "Honda Beat"
		}
		vPlate := strings.TrimSpace(req.VehiclePlate)
		if vPlate == "" || strings.EqualFold(vPlate, "BL 0000 XX") {
			vPlate = "BL " + strings.ToUpper(driverID[:4]) + " N"
		}
		lat := req.Lat
		lng := req.Lng
		if lat == 0 {
			lat = 5.2039
		}
		if lng == 0 {
			lng = 97.0642
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO drivers (id, user_id, vehicle_type, vehicle_brand, vehicle_plate, ktp_number, sim_number, ktp_photo_url, sim_photo_url, stnk_photo_url, is_online, cash_float_amount, last_lat, last_lng)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 100000, ?, ?)
		`, driverID, userID, vType, vBrand, vPlate, req.KTPNumber, req.SIMNumber, req.KTPPhotoURL, req.SIMPhotoURL, req.STNKPhotoURL, lat, lng)
		if err != nil {
			msg := "Gagal membuat profil driver: " + err.Error()
			if strings.Contains(err.Error(), "uk_drivers_vehicle_plate") {
				msg = "Plat nomor kendaraan sudah terdaftar. Gunakan plat nomor lain."
			}
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": msg})
			return
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'DRIVER', ?, 0)
		`, newUUIDv4(), driverID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		payloadBytes, _ := json.Marshal(map[string]any{
			"vehicle_type":   vType,
			"vehicle_brand":  vBrand,
			"vehicle_plate":  vPlate,
			"ktp_number":     req.KTPNumber,
			"sim_number":     req.SIMNumber,
			"ktp_photo_url":  strings.TrimSpace(req.KTPPhotoURL),
			"sim_photo_url":  strings.TrimSpace(req.SIMPhotoURL),
			"stnk_photo_url": strings.TrimSpace(req.STNKPhotoURL),
			"lat":            lat,
			"lng":            lng,
			"area":           "Lhokseumawe & Aceh Utara",
		})
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO registrations (id, user_id, applicant_role, status, payload_json)
			VALUES (?, ?, 'DRIVER', 'PENDING', ?)
		`, newUUIDv4(), userID, string(payloadBytes))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	} else if role == "STORE" {
		storeID := newUUIDv4()
		sName := strings.TrimSpace(req.StoreName)
		if sName == "" {
			sName = "Warung " + name
		}
		cat := strings.TrimSpace(req.Category)
		if cat == "" {
			cat = "Kuliner"
		}
		addr := strings.TrimSpace(req.Address)
		if addr == "" {
			addr = "Bukit Indah, Lhokseumawe"
		}
		lat := req.Lat
		lng := req.Lng
		if lat == 0 {
			lat = 5.2041
		}
		if lng == 0 {
			lng = 97.0638
		}
		pinPlain := strings.TrimSpace(req.StorePin)
		if pinPlain == "" {
			pinPlain = "123456"
		}
		openTime := strings.TrimSpace(req.OpenTime)
		if openTime == "" {
			openTime = "08:00"
		}
		closeTime := strings.TrimSpace(req.CloseTime)
		if closeTime == "" {
			closeTime = "22:00"
		}
		ktpNumber := strings.TrimSpace(req.KTPNumber)
		var ktpVal any = nil
		if ktpNumber != "" {
			var ktpCount int
			if err := tx.QueryRowContext(r.Context(), `SELECT COUNT(*) FROM stores WHERE ktp_number = ?`, ktpNumber).Scan(&ktpCount); err == nil && ktpCount > 0 {
				writeJSON(w, http.StatusConflict, map[string]any{"error": "NIK / nomor identitas sudah terdaftar pada akun toko lain"})
				return
			}
			ktpVal = ktpNumber
		}
		pinHash, _ := auth.HashPassword(pinPlain)
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO stores (id, user_id, ktp_number, store_name, category, description, address, lat, lng, banner_url, is_open, open_time, close_time, pin_hash)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 0, ?, ?, ?)
		`, storeID, userID, ktpVal, sName, cat, req.Description, addr, lat, lng, openTime, closeTime, pinHash)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Gagal membuat profil toko: " + err.Error()})
			return
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, 'STORE', ?, 0)
		`, newUUIDv4(), storeID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		payloadBytes, _ := json.Marshal(map[string]any{
			"store_name":       sName,
			"category":         cat,
			"description":      strings.TrimSpace(req.Description),
			"address":          addr,
			"lat":              lat,
			"lng":              lng,
			"ktp_number":       ktpNumber,
			"open_time":        openTime,
			"close_time":       closeTime,
			"business_doc_url": strings.TrimSpace(req.BusinessDocURL),
			"area":             addr,
		})
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO registrations (id, user_id, applicant_role, status, payload_json)
			VALUES (?, ?, 'STORE', 'PENDING', ?)
		`, newUUIDv4(), userID, string(payloadBytes))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}

	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if s.firebase != nil && email != "" {
		go func(em, pw, nm string) {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.SyncAuthUser(ctx, em, pw, nm)
		}(email, req.Password, name)
	}

	token := ""
	if strings.EqualFold(userStatus, "ACTIVE") {
		token, _ = auth.GenerateJWT(s.jwtSecret, s.jwtExpiresHours, userID, role, userStatus, email, name)
	}
	profile := s.buildUserProfile(r.Context(), userID, email, phone, name, role, userStatus, "")
	writeJSON(w, http.StatusCreated, map[string]any{
		"token": token,
		"user":  profile,
	})
}

func (s *Server) handleAuthMe(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodPatch && r.Method != http.MethodPut {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": err.Error()})
		return
	}

	if r.Method == http.MethodPatch || r.Method == http.MethodPut {
		var body struct {
			Name      *string `json:"name"`
			Phone     *string `json:"phone"`
			Email     *string `json:"email"`
			AvatarURL *string `json:"avatar_url"`
			FCMToken  *string `json:"fcm_token"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		var sets []string
		var args []any
		if body.Name != nil && strings.TrimSpace(*body.Name) != "" {
			sets = append(sets, "name = ?")
			args = append(args, strings.TrimSpace(*body.Name))
		}
		if body.Phone != nil && strings.TrimSpace(*body.Phone) != "" {
			sets = append(sets, "phone = ?")
			args = append(args, normalizePhone(*body.Phone))
		}
		if body.Email != nil && strings.TrimSpace(*body.Email) != "" {
			sets = append(sets, "email = ?")
			args = append(args, strings.ToLower(strings.TrimSpace(*body.Email)))
		}
		if body.AvatarURL != nil && strings.TrimSpace(*body.AvatarURL) != "" {
			sets = append(sets, "avatar_url = ?")
			args = append(args, strings.TrimSpace(*body.AvatarURL))
		}
		if body.FCMToken != nil {
			trimmed := strings.TrimSpace(*body.FCMToken)
			if trimmed == "" {
				sets = append(sets, "fcm_token = NULL")
			} else {
				sets = append(sets, "fcm_token = ?")
				args = append(args, trimmed)
			}
		}
		if len(sets) > 0 {
			args = append(args, claims.UserID)
			if _, uErr := s.db.ExecContext(r.Context(), "UPDATE users SET "+strings.Join(sets, ", ")+" WHERE id = ?", args...); uErr != nil {
				status := http.StatusInternalServerError
				if strings.Contains(uErr.Error(), "Duplicate") {
					status = http.StatusConflict
				}
				writeJSON(w, status, map[string]any{"error": uErr.Error()})
				return
			}
			if body.AvatarURL != nil && strings.TrimSpace(*body.AvatarURL) != "" {
				_, _ = s.db.ExecContext(r.Context(), `UPDATE stores SET logo_url = ? WHERE user_id = ?`, strings.TrimSpace(*body.AvatarURL), claims.UserID)
			}
		}
	}

	var (
		email, phone, avatar sql.NullString
		name, role, status   string
	)
	err = s.db.QueryRowContext(r.Context(), `
		SELECT email, phone, name, role, status, avatar_url FROM users WHERE id = ?
	`, claims.UserID).Scan(&email, &phone, &name, &role, &status, &avatar)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "user not found"})
		return
	}
	profile := s.buildUserProfile(r.Context(), claims.UserID, email.String, phone.String, name, role, status, avatar.String)
	writeJSON(w, http.StatusOK, map[string]any{"user": profile})
}

func (s *Server) buildUserProfile(ctx context.Context, userID, email, phone, name, role, status, avatarURL string) map[string]any {
	var pwHash sql.NullString
	_ = s.db.QueryRowContext(ctx, `SELECT password_hash FROM users WHERE id = ? LIMIT 1`, userID).Scan(&pwHash)
	profile := map[string]any{
		"id":           userID,
		"email":        email,
		"phone":        phone,
		"name":         name,
		"role":         role,
		"status":       status,
		"avatar_url":   avatarURL,
		"has_password": pwHash.Valid && strings.TrimSpace(pwHash.String) != "",
	}

	if role == "DRIVER" {
		var (
			dID, vType, vBrand, vPlate string
			isOnline                   int
			cashFloat                  int64
			ratingAvg                  float64
			totalTrips                 int
		)
		if err := s.db.QueryRowContext(ctx, `
			SELECT id, vehicle_type, vehicle_brand, vehicle_plate, is_online, cash_float_amount, rating_avg, total_trips
			FROM drivers WHERE user_id = ? LIMIT 1
		`, userID).Scan(&dID, &vType, &vBrand, &vPlate, &isOnline, &cashFloat, &ratingAvg, &totalTrips); err == nil {
			var bal int64
			_ = s.db.QueryRowContext(ctx, `SELECT balance FROM wallets WHERE owner_type = 'DRIVER' AND owner_id = ? LIMIT 1`, dID).Scan(&bal)
			profile["driver"] = map[string]any{
				"id":                dID,
				"vehicle_type":      vType,
				"vehicle_brand":     vBrand,
				"vehicle_plate":     vPlate,
				"is_online":         isOnline == 1,
				"cash_float_amount": cashFloat,
				"rating_avg":        ratingAvg,
				"total_trips":       totalTrips,
				"wallet_balance":    bal,
			}
		}
	} else if role == "STORE" {
		var (
			sID, sName, cat, desc, addr string
			openTime, closeTime, bannerURL string
			lat, lng, ratingAvg            float64
			isOpen                         int
		)
		if err := s.db.QueryRowContext(ctx, `
			SELECT id, store_name, category, COALESCE(description, ''), address, lat, lng, is_open,
			       COALESCE(open_time, '08:00'), COALESCE(close_time, '22:00'), rating_avg, COALESCE(banner_url, '')
			FROM stores WHERE user_id = ? LIMIT 1
		`, userID).Scan(&sID, &sName, &cat, &desc, &addr, &lat, &lng, &isOpen, &openTime, &closeTime, &ratingAvg, &bannerURL); err == nil {
			if isStoreRegistrationDocURL(bannerURL) {
				bannerURL = ""
			}
			var bal int64
			_ = s.db.QueryRowContext(ctx, `SELECT balance FROM wallets WHERE owner_type = 'STORE' AND owner_id = ? LIMIT 1`, sID).Scan(&bal)
			profile["store"] = map[string]any{
				"id":             sID,
				"store_name":     sName,
				"category":       cat,
				"description":    desc,
				"address":        addr,
				"lat":            lat,
				"lng":            lng,
				"banner_url":     bannerURL,
				"is_open":        isOpen == 1,
				"open_time":      openTime,
				"close_time":     closeTime,
				"rating_avg":     ratingAvg,
				"wallet_balance": bal,
			}
		}
	}
	return profile
}

func (s *Server) handleAuthPassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPatch && r.Method != http.MethodPut && r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": err.Error()})
		return
	}
	var body struct {
		CurrentPassword string `json:"current_password"`
		NewPassword     string `json:"new_password"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if len(strings.TrimSpace(body.NewPassword)) < 6 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kata sandi baru minimal 6 karakter"})
		return
	}

	var existingHash sql.NullString
	err = s.db.QueryRowContext(r.Context(), `SELECT password_hash FROM users WHERE id = ? LIMIT 1`, claims.UserID).Scan(&existingHash)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "user not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if existingHash.Valid && strings.TrimSpace(existingHash.String) != "" {
		if !auth.CheckPassword(existingHash.String, body.CurrentPassword) {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Kata sandi saat ini tidak sesuai"})
			return
		}
	}

	newHash, err := auth.HashPassword(body.NewPassword)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if _, err := s.db.ExecContext(r.Context(), `UPDATE users SET password_hash = ? WHERE id = ?`, newHash, claims.UserID); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"success": true, "updated": true})
}

func (s *Server) handleVerifyPassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": err.Error()})
		return
	}
	var body struct {
		Password string `json:"password"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	var existingHash sql.NullString
	err = s.db.QueryRowContext(r.Context(), `SELECT password_hash FROM users WHERE id = ? LIMIT 1`, claims.UserID).Scan(&existingHash)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "user not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if !existingHash.Valid || strings.TrimSpace(existingHash.String) == "" || !auth.CheckPassword(existingHash.String, body.Password) {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"verified": false, "error": "Kata sandi tidak sesuai"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"verified": true})
}

func (s *Server) handleResetPassword(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var body struct {
		Target      string `json:"target"`
		Channel     string `json:"channel"`
		Code        string `json:"code"`
		NewPassword string `json:"new_password"`
		Role        string `json:"role"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	target := strings.TrimSpace(body.Target)
	code := strings.TrimSpace(body.Code)
	if target == "" || code == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "target and code are required"})
		return
	}
	if len(strings.TrimSpace(body.NewPassword)) < 6 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kata sandi baru minimal 6 karakter"})
		return
	}
	channel := strings.ToUpper(strings.TrimSpace(body.Channel))
	if channel == "" {
		if strings.Contains(target, "@") {
			channel = "EMAIL"
		} else {
			channel = "WHATSAPP"
		}
	}
	if channel == "WHATSAPP" {
		target = normalizePhone(target)
	} else {
		target = strings.ToLower(target)
	}

	var (
		otpID     string
		otpHash   string
		attempts  int
		isUsed    int
		expiresAt time.Time
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT id, otp_hash, attempts, is_used, expires_at
		FROM otp_verifications
		WHERE target = ? AND channel = ?
		ORDER BY created_at DESC
		LIMIT 1
	`, target, channel).Scan(&otpID, &otpHash, &attempts, &isUsed, &expiresAt)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kode OTP tidak ditemukan"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if attempts >= 5 {
		writeJSON(w, http.StatusTooManyRequests, map[string]any{"error": "Terlalu banyak percobaan OTP yang salah"})
		return
	}
	if isUsed == 0 && time.Now().After(expiresAt) {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kode OTP sudah kedaluwarsa"})
		return
	}
	if isUsed == 1 && time.Since(expiresAt) > 10*time.Minute {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Sesi verifikasi OTP sudah kedaluwarsa"})
		return
	}
	if !auth.CheckPassword(otpHash, code) {
		_, _ = s.db.ExecContext(r.Context(), `UPDATE otp_verifications SET attempts = attempts + 1 WHERE id = ?`, otpID)
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Kode OTP tidak sesuai"})
		return
	}

	var userID string
	reqRole := strings.ToUpper(strings.TrimSpace(body.Role))
	if reqRole == "CUSTOMER" || reqRole == "DRIVER" || reqRole == "STORE" {
		if channel == "EMAIL" {
			err = s.db.QueryRowContext(r.Context(), `SELECT id FROM users WHERE email = ? AND role = ? LIMIT 1`, target, reqRole).Scan(&userID)
		} else {
			err = s.db.QueryRowContext(r.Context(), `SELECT id FROM users WHERE phone = ? AND role = ? LIMIT 1`, target, reqRole).Scan(&userID)
		}
	} else if channel == "EMAIL" {
		err = s.db.QueryRowContext(r.Context(), `SELECT id FROM users WHERE email = ? ORDER BY FIELD(role, 'CUSTOMER', 'STORE', 'DRIVER', 'ADMIN', 'OWNER') LIMIT 1`, target).Scan(&userID)
	} else {
		err = s.db.QueryRowContext(r.Context(), `SELECT id FROM users WHERE phone = ? ORDER BY FIELD(role, 'CUSTOMER', 'STORE', 'DRIVER', 'ADMIN', 'OWNER') LIMIT 1`, target).Scan(&userID)
	}
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Akun tidak ditemukan"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	newHash, err := auth.HashPassword(body.NewPassword)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if _, err := s.db.ExecContext(r.Context(), `UPDATE users SET password_hash = ? WHERE id = ?`, newHash, userID); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	_, _ = s.db.ExecContext(r.Context(), `UPDATE otp_verifications SET is_used = 1, attempts = 99 WHERE id = ?`, otpID)
	writeJSON(w, http.StatusOK, map[string]any{"success": true, "reset": true})
}

func (s *Server) handleAuthAddresses(w http.ResponseWriter, r *http.Request) {
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": err.Error()})
		return
	}

	switch r.Method {
	case http.MethodGet:
		rows, qErr := s.db.QueryContext(r.Context(), `
			SELECT id, label, address, lat, lng, COALESCE(note, ''), is_primary, updated_at
			FROM user_addresses
			WHERE user_id = ?
			ORDER BY is_primary DESC, updated_at DESC
		`, claims.UserID)
		if qErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": qErr.Error()})
			return
		}
		defer rows.Close()

		var list []map[string]any
		for rows.Next() {
			var (
				id, label, addr, note string
				lat, lng              float64
				isPrimary             int
				updatedAt             time.Time
			)
			if rows.Scan(&id, &label, &addr, &lat, &lng, &note, &isPrimary, &updatedAt) == nil {
				list = append(list, map[string]any{
					"id":         id,
					"label":      label,
					"address":    addr,
					"lat":        lat,
					"lng":        lng,
					"note":       note,
					"is_primary": isPrimary == 1,
					"updated_at": updatedAt.Format(time.RFC3339),
				})
			}
		}
		if list == nil {
			list = []map[string]any{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"addresses": list})

	case http.MethodPost:
		var in struct {
			ID        string  `json:"id"`
			Label     string  `json:"label"`
			Address   string  `json:"address"`
			Lat       float64 `json:"lat"`
			Lng       float64 `json:"lng"`
			Note      string  `json:"note"`
			IsPrimary *bool   `json:"is_primary"`
		}
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		addr := strings.TrimSpace(in.Address)
		if addr == "" || (in.Lat == 0 && in.Lng == 0) {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "address, lat, dan lng wajib diisi"})
			return
		}
		label := strings.TrimSpace(in.Label)
		if label == "" {
			label = "Rumah"
		}
		isPrimary := true
		if in.IsPrimary != nil {
			isPrimary = *in.IsPrimary
		}

		tx, err := s.db.BeginTx(r.Context(), nil)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer tx.Rollback()

		if isPrimary {
			_, _ = tx.ExecContext(r.Context(), `UPDATE user_addresses SET is_primary = 0 WHERE user_id = ?`, claims.UserID)
		}
		primaryInt := 0
		if isPrimary {
			primaryInt = 1
		}

		addrID := strings.TrimSpace(in.ID)
		statusCode := http.StatusCreated
		if addrID != "" {
			res, uErr := tx.ExecContext(r.Context(), `
				UPDATE user_addresses
				SET label = ?, address = ?, lat = ?, lng = ?, note = ?, is_primary = ?
				WHERE id = ? AND user_id = ?
			`, label, addr, in.Lat, in.Lng, strings.TrimSpace(in.Note), primaryInt, addrID, claims.UserID)
			if uErr == nil {
				if aff, _ := res.RowsAffected(); aff > 0 {
					statusCode = http.StatusOK
				} else {
					addrID = ""
				}
			} else {
				addrID = ""
			}
		}
		if addrID == "" {
			addrID = newUUIDv4()
			if _, iErr := tx.ExecContext(r.Context(), `
				INSERT INTO user_addresses (id, user_id, label, address, lat, lng, note, is_primary)
				VALUES (?, ?, ?, ?, ?, ?, ?, ?)
			`, addrID, claims.UserID, label, addr, in.Lat, in.Lng, strings.TrimSpace(in.Note), primaryInt); iErr != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"error": iErr.Error()})
				return
			}
		}
		if err := tx.Commit(); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, statusCode, map[string]any{
			"address": map[string]any{
				"id":         addrID,
				"label":      label,
				"address":    addr,
				"lat":        in.Lat,
				"lng":        in.Lng,
				"note":       strings.TrimSpace(in.Note),
				"is_primary": isPrimary,
			},
		})

	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) handleAuthAddressByID(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodDelete {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": err.Error()})
		return
	}
	addrID := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/auth/addresses/"), "/")
	if addrID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "address id is required"})
		return
	}
	res, err := s.db.ExecContext(r.Context(), `DELETE FROM user_addresses WHERE id = ? AND user_id = ?`, addrID, claims.UserID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if aff, _ := res.RowsAffected(); aff == 0 {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "address not found"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": addrID, "deleted": true})
}

