package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"strings"
	"time"

	"rideon-api/internal/auth"
)

type loginRequest struct {
	Role       string `json:"role"`
	Identifier string `json:"identifier"`
	Email      string `json:"email"`
	Phone      string `json:"phone"`
	Password   string `json:"password"`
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
		userID       string
		email        sql.NullString
		phone        sql.NullString
		passwordHash sql.NullString
		name         string
		role         string
		status       string
		avatarURL    sql.NullString
	)

	var v profileVerification
	var version int64
	query := `SELECT id,email,phone,password_hash,name,role,status,avatar_url,session_version,email_verified,phone_verified,terms_version,privacy_version FROM users WHERE `
	if strings.Contains(ident, "@") {
		query += "email = ?"
	} else {
		query += "phone = ?"
		ident = normalizePhone(ident)
	}
	err := s.db.QueryRowContext(r.Context(), query, ident).Scan(&userID, &email, &phone, &passwordHash, &name, &role, &status, &avatarURL, &version, &v.email, &v.phone, &v.terms, &v.privacy)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		authFailure(w)
		return
	}
	if err != nil || (req.Role != "" && !strings.EqualFold(strings.TrimSpace(req.Role), role)) || (role == "CUSTOMER" && status != "ACTIVE") || !auth.CheckPassword(passwordHash.String, req.Password) {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Email/Nomor WA atau kata sandi salah"})
		return
	}
	token, err := auth.GenerateSessionJWT(s.jwtSecret, s.jwtExpiresHours, userID, role, status, email.String, name, version)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	hasPassword := passwordHash.Valid && strings.TrimSpace(passwordHash.String) != ""
	profile := s.buildUserProfile(r.Context(), userID, email.String, phone.String, name, role, status, avatarURL.String, hasPassword)
	v.apply(profile)
	writeJSON(w, http.StatusOK, map[string]any{
		"token": token,
		"user":  profile,
	})
}

func (s *Server) handleGoogleLogin(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		authError(w, 405, "Method not allowed")
		return
	}
	var req struct {
		IDToken string `json:"id_token"`
		Role    string `json:"role"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 32<<10)).Decode(&req) != nil || strings.TrimSpace(req.IDToken) == "" {
		authError(w, 400, "id_token diperlukan")
		return
	}
	role := strings.ToUpper(strings.TrimSpace(req.Role))
	switch role {
	case "DRIVER", "STORE", "ADMIN", "OWNER":
		s.loginGooglePartner(w, r, role, strings.TrimSpace(req.IDToken))
		return
	case "", "CUSTOMER":
	default:
		authError(w, 403, "Peran login Google tidak valid")
		return
	}
	if s.googleVerifier == nil || !simulationEnabled() {
		authError(w, 503, "Verifikasi Google belum tersedia")
		return
	}
	identity, ok := s.googleVerifier.verify(req.IDToken, time.Now())
	if !ok {
		authError(w, 401, "ID token tidak valid")
		return
	}
	s.loginLinkedGoogleCustomer(w, r, identity)
}

type profileVerification struct {
	email, phone   bool
	terms, privacy sql.NullString
}

func (v profileVerification) apply(profile map[string]any) {
	profile["email_verified"] = v.email
	profile["phone_verified"] = v.phone
	profile["terms_version"] = v.terms.String
	profile["privacy_version"] = v.privacy.String
}

type registerRequest struct {
	VerificationToken string  `json:"verification_token"`
	TermsVersion      string  `json:"terms_version"`
	PrivacyVersion    string  `json:"privacy_version"`
	Name              string  `json:"name"`
	Email             string  `json:"email"`
	Phone             string  `json:"phone"`
	Password          string  `json:"password"`
	Role              string  `json:"role"` // CUSTOMER, DRIVER, STORE
	VehicleType       string  `json:"vehicle_type"`
	VehicleBrand      string  `json:"vehicle_brand"`
	VehiclePlate      string  `json:"vehicle_plate"`
	KTPNumber         string  `json:"ktp_number"`
	SIMNumber         string  `json:"sim_number"`
	KTPPhotoURL       string  `json:"ktp_photo_url"`
	SIMPhotoURL       string  `json:"sim_photo_url"`
	STNKPhotoURL      string  `json:"stnk_photo_url"`
	SKCKPhotoURL      string  `json:"skck_photo_url"`
	BankPhotoURL      string  `json:"bank_photo_url"`
	StoreName         string  `json:"store_name"`
	Category          string  `json:"category"`
	Description       string  `json:"description"`
	Address           string  `json:"address"`
	Lat               float64 `json:"lat"`
	Lng               float64 `json:"lng"`
	StorePin          string  `json:"store_pin"`
	BusinessDocURL    string  `json:"business_doc_url"`
	OpenTime          string  `json:"open_time"`
	CloseTime         string  `json:"close_time"`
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

	var v profileVerification
	if role == "CUSTOMER" {
		phone = authContact("WHATSAPP", req.Phone)
		if phone == "" || (email != "" && authContact("EMAIL", email) == "") || req.TermsVersion != "qa-1" || req.PrivacyVersion != "qa-1" || req.VerificationToken == "" || len(strings.TrimSpace(req.Password)) < 6 || len(req.Password) > 72 {
			authError(w, 400, "Kontak, kata sandi, bukti verifikasi atau versi persetujuan tidak valid")
			return
		}
		if !simulationEnabled() {
			authError(w, 503, "Penyedia OTP belum tersedia")
			return
		}
		email = authContact("EMAIL", email)
		v.phone = true
		v.terms = sql.NullString{String: req.TermsVersion, Valid: true}
		v.privacy = sql.NullString{String: req.PrivacyVersion, Valid: true}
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

	if role == "CUSTOMER" {
		proof := challenge{Target: phone, Channel: "WHATSAPP", Purpose: "REGISTER"}
		if !proof.consume(r.Context(), w, tx, req.VerificationToken) {
			return
		}
	}
	userID := newUUIDv4()
	var eVal, pVal any
	if email != "" {
		eVal = email
	}
	if phone != "" {
		pVal = phone
	}

	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO users (id, email, phone, password_hash, firebase_uid, name, role, status, phone_verified, terms_version, privacy_version)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, userID, eVal, pVal, passHash, "fb-"+userID[:12], name, role, userStatus, v.phone, v.terms, v.privacy)
	if err != nil {
		contactWriteError(w, err)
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
		custPayload, _ := json.Marshal(map[string]any{"source": "register", "email": email, "phone": phone})
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO registrations (id, user_id, applicant_role, status, payload_json, reviewed_at)
			VALUES (?, ?, 'CUSTOMER', 'APPROVED', ?, NOW())
		`, newUUIDv4(), userID, string(custPayload))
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
			vBrand = "Motor Operasional"
		}
		vPlate := strings.TrimSpace(req.VehiclePlate)
		if vPlate == "" {
			vPlate = "RDO-" + strings.ToUpper(driverID[:4])
		}
		var dLat, dLng any
		if req.Lat != 0 || req.Lng != 0 {
			dLat = req.Lat
			dLng = req.Lng
		}
		var ktpURL, simURL, stnkURL, skckURL, bankURL string
		for _, doc := range []struct {
			url, purpose string
			result       *string
		}{
			{req.KTPPhotoURL, "driver_ktp", &ktpURL},
			{req.SIMPhotoURL, "driver_sim", &simURL},
			{req.STNKPhotoURL, "driver_stnk", &stnkURL},
			{req.SKCKPhotoURL, "driver_skck", &skckURL},
			{req.BankPhotoURL, "driver_bank", &bankURL},
		} {
			*doc.result, err = redeemRegistrationMedia(r.Context(), tx, doc.url, doc.purpose, userID)
			if err != nil {
				writeRegistrationMediaError(w, doc.purpose, err)
				return
			}
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO drivers (id, user_id, vehicle_type, vehicle_brand, vehicle_plate, ktp_number, sim_number, ktp_photo_url, sim_photo_url, stnk_photo_url, is_online, cash_float_amount, last_lat, last_lng)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 100000, ?, ?)
		`, driverID, userID, vType, vBrand, vPlate, req.KTPNumber, req.SIMNumber, ktpURL, simURL, stnkURL, dLat, dLng)
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Gagal membuat profil driver: " + err.Error()})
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
			"ktp_photo_url":  ktpURL,
			"sim_photo_url":  simURL,
			"stnk_photo_url": stnkURL,
			"skck_photo_url": skckURL,
			"bank_photo_url": bankURL,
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
			sName = "Toko " + name
		}
		cat := strings.TrimSpace(req.Category)
		if cat == "" {
			cat = "Kuliner"
		}
		addr := strings.TrimSpace(req.Address)
		if addr == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Alamat toko wajib diisi"})
			return
		}
		lat := req.Lat
		lng := req.Lng
		pinPlain := strings.TrimSpace(req.StorePin)
		openTime := strings.TrimSpace(req.OpenTime)
		if openTime == "" {
			openTime = "08:00"
		}
		closeTime := strings.TrimSpace(req.CloseTime)
		if closeTime == "" {
			closeTime = "22:00"
		}
		docURL, err := redeemRegistrationMedia(r.Context(), tx, s.registrationMediaReference(req.BusinessDocURL), "business_doc", userID)
		if err != nil {
			writeRegistrationMediaError(w, "business_doc", err)
			return
		}
		slugStoreName := slugifyFolderName(sName)
		storeSubdir := fmt.Sprintf("restoran/%s.%s", storeID, slugStoreName)
		for _, sub := range []string{"profil", "promo", "menu/food", "menu/drink", "menu/cemilan"} {
			_ = os.MkdirAll(filepath.Join(s.uploadsDir, storeSubdir, sub), 0755)
		}
		var pinHash any
		if pinPlain != "" {
			pin, err := auth.HashPassword(pinPlain)
			if err != nil {
				authError(w, 400, "PIN pencairan tidak valid")
				return
			}
			pinHash = pin
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO stores (id, user_id, store_name, category, description, address, lat, lng, is_open, open_time, close_time, pin_hash)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?)
		`, storeID, userID, sName, cat, req.Description, addr, lat, lng, openTime, closeTime, pinHash)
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
			"address":          addr,
			"lat":              lat,
			"lng":              lng,
			"open_time":        openTime,
			"close_time":       closeTime,
			"business_doc_url": docURL,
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

	token, err := auth.GenerateJWT(s.jwtSecret, s.jwtExpiresHours, userID, role, userStatus, email, name)
	if err != nil {
		authFailure(w)
		return
	}
	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if role != "CUSTOMER" && s.firebase != nil && email != "" {
		go func(em, pw, nm string) {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.SyncAuthUser(ctx, em, pw, nm)
		}(email, req.Password, name)
	}

	profile := s.buildUserProfile(r.Context(), userID, email, phone, name, role, userStatus, "", true)
	v.apply(profile)
	writeJSON(w, http.StatusCreated, map[string]any{
		"token": token,
		"user":  profile,
	})
}

func writeRegistrationMediaError(w http.ResponseWriter, purpose string, err error) {
	if errors.Is(err, errPrivateMediaReference) {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid or expired registration upload", "category": purpose})
		return
	}
	privateMediaServerError(w, err)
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
		if !s.updateProfile(w, r, claims) {
			return
		}
	}
	var v profileVerification
	var (
		email, phone, passHash, avatar sql.NullString
		name, role, status             string
	)
	err = s.db.QueryRowContext(r.Context(), `
		SELECT email, phone, password_hash, name, role, status, avatar_url,email_verified,phone_verified,terms_version,privacy_version FROM users WHERE id = ?
	`, claims.UserID).Scan(&email, &phone, &passHash, &name, &role, &status, &avatar, &v.email, &v.phone, &v.terms, &v.privacy)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "user not found"})
		return
	}
	hasPassword := passHash.Valid && strings.TrimSpace(passHash.String) != ""
	profile := s.buildUserProfile(r.Context(), claims.UserID, email.String, phone.String, name, role, status, avatar.String, hasPassword)
	v.apply(profile)
	writeJSON(w, http.StatusOK, map[string]any{"user": profile})
}

func (s *Server) buildUserProfile(ctx context.Context, userID, email, phone, name, role, status, avatarURL string, hasPassword bool) map[string]any {
	profile := map[string]any{
		"id":           userID,
		"email":        email,
		"phone":        phone,
		"name":         name,
		"role":         role,
		"status":       status,
		"avatar_url":   avatarURL,
		"has_password": hasPassword,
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
			sID, sName, cat, addr, openT, closeT string
			lat, lng, ratingAvg                  float64
			isOpen                               int
		)
		if err := s.db.QueryRowContext(ctx, `
			SELECT id, store_name, category, address, lat, lng, is_open, rating_avg,open_time,close_time
			FROM stores WHERE user_id = ? LIMIT 1
		`, userID).Scan(&sID, &sName, &cat, &addr, &lat, &lng, &isOpen, &ratingAvg, &openT, &closeT); err == nil {
			var bal int64
			_ = s.db.QueryRowContext(ctx, `SELECT balance FROM wallets WHERE owner_type = 'STORE' AND owner_id = ? LIMIT 1`, sID).Scan(&bal)
			profile["store"] = map[string]any{
				"id":         sID,
				"store_name": sName,
				"category":   cat,
				"address":    addr,
				"lat":        lat,
				"lng":        lng,
				"is_open":    storeOpen(isOpen == 1, openT, closeT, time.Now()), "manual_open": isOpen == 1, "open_time": openT, "close_time": closeT,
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
	if err := s.db.QueryRowContext(r.Context(), `SELECT password_hash FROM users WHERE id = ? LIMIT 1`, claims.UserID).Scan(&existingHash); err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "User tidak ditemukan"})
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
	result, err := s.db.ExecContext(r.Context(), `UPDATE users SET password_hash=? WHERE id=? AND session_version=? AND password_hash <=> ?`, newHash, claims.UserID, claims.SessionVersion, existingHash)
	if err != nil {
		authFailure(w)
		return
	}
	if n, err := result.RowsAffected(); err != nil || n != 1 {
		authError(w, 401, "Sesi atau kata sandi berubah")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"updated": true, "has_password": true})
}

func (s *Server) handleAuthVerifyPassword(w http.ResponseWriter, r *http.Request) {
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
		Password        string `json:"password"`
		CurrentPassword string `json:"current_password"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	candidate := body.Password
	if candidate == "" {
		candidate = body.CurrentPassword
	}
	if s.db == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"error": "database unavailable"})
		return
	}
	var existingHash sql.NullString
	if err := s.db.QueryRowContext(r.Context(), `SELECT password_hash FROM users WHERE id = ? LIMIT 1`, claims.UserID).Scan(&existingHash); err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "User tidak ditemukan"})
		return
	}
	if !existingHash.Valid || strings.TrimSpace(existingHash.String) == "" {
		writeJSON(w, http.StatusOK, map[string]any{"verified": true, "has_password": false})
		return
	}
	if !auth.CheckPassword(existingHash.String, candidate) {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Kata sandi saat ini tidak sesuai"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"verified": true, "has_password": true})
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
			SELECT id, label, address, COALESCE(note, ''), lat, lng, is_default, updated_at
			FROM user_addresses
			WHERE user_id = ?
			ORDER BY is_default DESC, updated_at DESC
		`, claims.UserID)
		if qErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": qErr.Error()})
			return
		}
		defer rows.Close()

		var addresses []map[string]any
		for rows.Next() {
			var (
				id, label, addr, note string
				lat, lng              float64
				isDefault             int
				updatedAt             time.Time
			)
			if err := rows.Scan(&id, &label, &addr, &note, &lat, &lng, &isDefault, &updatedAt); err != nil {
				authFailure(w)
				return
			}
			addresses = append(addresses, map[string]any{
				"id":         id,
				"label":      label,
				"address":    addr,
				"note":       note,
				"lat":        lat,
				"lng":        lng,
				"is_default": isDefault == 1,
				"is_primary": isDefault == 1,
				"updated_at": updatedAt.Format(time.RFC3339),
			})
		}
		if rows.Err() != nil {
			authFailure(w)
			return
		}
		if addresses == nil {
			addresses = []map[string]any{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"addresses": addresses})

	case http.MethodPost:
		var body struct {
			Label     string  `json:"label"`
			Address   string  `json:"address"`
			Note      string  `json:"note"`
			Lat       float64 `json:"lat"`
			Lng       float64 `json:"lng"`
			IsDefault *bool   `json:"is_default"`
			IsPrimary *bool   `json:"is_primary"`
			ID        string  `json:"id"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		addr := strings.TrimSpace(body.Address)
		if addr == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "address is required"})
			return
		}
		label := strings.TrimSpace(body.Label)
		if label == "" {
			label = "Rumah"
		}
		if body.IsDefault != nil && body.IsPrimary != nil && *body.IsDefault != *body.IsPrimary {
			authError(w, 400, "is_default and is_primary must agree")
			return
		}
		if body.IsDefault == nil {
			body.IsDefault = body.IsPrimary
		}
		isDefault := 1
		if body.IsDefault != nil && !*body.IsDefault {
			isDefault = 0
		}
		if body.Lat < -90 || body.Lat > 90 || body.Lng < -180 || body.Lng > 180 {
			authError(w, 400, "Pin alamat tidak sah")
			return
		}
		ctx := r.Context()
		tx, err := s.db.BeginTx(ctx, nil)
		if err != nil {
			authFailure(w)
			return
		}
		defer tx.Rollback()
		// Lock the owner even when no address exists yet. Two first saves must not both become default.
		var version int64
		if err := tx.QueryRowContext(ctx, `SELECT session_version FROM users WHERE id=? FOR UPDATE`, claims.UserID).Scan(&version); err != nil {
			authFailure(w)
			return
		}
		if version != claims.SessionVersion {
			authError(w, 401, "Sesi telah berubah")
			return
		}
		id, statusCode := strings.TrimSpace(body.ID), http.StatusOK
		if id != "" {
			var owned bool
			err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM user_addresses WHERE id=? AND user_id=?)`, id, claims.UserID).Scan(&owned)
			if err != nil {
				authFailure(w)
				return
			}
			if !owned {
				authError(w, 404, "Alamat tidak ditemukan")
				return
			}
		}
		if isDefault == 1 {
			if _, err := tx.ExecContext(ctx, `UPDATE user_addresses SET is_default = 0 WHERE user_id = ? AND is_default=1`, claims.UserID); err != nil {
				authFailure(w)
				return
			}
		}
		note := strings.TrimSpace(body.Note)
		if id == "" {
			id, statusCode = newUUIDv4(), http.StatusCreated
			_, err = tx.ExecContext(ctx, `INSERT INTO user_addresses (id,user_id,label,address,note,lat,lng,is_default) VALUES (?,?,?,?,?,?,?,?)`,
				id, claims.UserID, label, addr, note, body.Lat, body.Lng, isDefault)
		} else {
			_, err = tx.ExecContext(ctx, `UPDATE user_addresses SET label=?,address=?,note=?,lat=?,lng=?,is_default=? WHERE id=? AND user_id=?`,
				label, addr, note, body.Lat, body.Lng, isDefault, id, claims.UserID)
		}
		if err != nil || tx.Commit() != nil {
			authFailure(w)
			return
		}
		writeJSON(w, statusCode, map[string]any{
			"address": map[string]any{
				"id":         id,
				"label":      label,
				"address":    addr,
				"note":       strings.TrimSpace(body.Note),
				"lat":        body.Lat,
				"lng":        body.Lng,
				"is_default": isDefault == 1,
				"is_primary": isDefault == 1,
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
	id := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/auth/addresses/"), "/")
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "address id is required"})
		return
	}
	res, err := s.db.ExecContext(r.Context(), `DELETE FROM user_addresses WHERE id = ? AND user_id = ?`, id, claims.UserID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if aff, _ := res.RowsAffected(); aff == 0 {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Alamat tidak ditemukan"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"deleted": true, "id": id})
}

// Legacy public promotion helper, retained for the existing compatibility test.
// Registration must only attach receipts through redeemRegistrationMedia.
func (s *Server) promotePendingUpload(rawURL, targetSubdir, prefix string) string {
	rawURL = strings.TrimSpace(rawURL)
	if !strings.HasPrefix(rawURL, "/uploads/pending/") {
		return rawURL
	}
	base := filepath.Base(rawURL)
	if base == "" || base == "." || base == "/" {
		return rawURL
	}
	srcPath := filepath.Join(s.uploadsDir, "pending", base)
	if _, err := os.Stat(srcPath); err != nil {
		return rawURL
	}
	targetDir := filepath.Join(s.uploadsDir, targetSubdir)
	if err := os.MkdirAll(targetDir, 0755); err != nil {
		return rawURL
	}
	newFilename := base
	if prefix != "" {
		newFilename = prefix + "-" + base
	}
	dstPath := filepath.Join(targetDir, newFilename)
	if err := os.Rename(srcPath, dstPath); err != nil {
		return rawURL
	}
	return "/uploads/" + path.Join(filepath.ToSlash(targetSubdir), newFilename)
}
