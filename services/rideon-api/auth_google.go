package main

import (
	"crypto"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"errors"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"

	"rideon-api/internal/auth"
)

// One explicitly pinned synthetic key. Never discover keys from the token or a URL.
type qaFirebaseVerifier struct {
	project, kid string
	key          *rsa.PublicKey
}

func loadQAFirebaseVerifier() *qaFirebaseVerifier {
	if !simulationEnabled() {
		return nil
	}
	project := strings.TrimSpace(os.Getenv("QA_FIREBASE_PROJECT_ID"))
	kid := strings.TrimSpace(os.Getenv("QA_FIREBASE_KEY_ID"))
	raw := strings.TrimSpace(os.Getenv("QA_FIREBASE_PUBLIC_KEY_PEM"))
	if project == "" || kid == "" || !strings.HasPrefix(raw, "-----BEGIN PUBLIC KEY-----") {
		return nil
	}
	block, rest := pem.Decode([]byte(raw))
	if block == nil || block.Type != "PUBLIC KEY" || len(rest) != 0 {
		return nil
	}
	parsed, err := x509.ParsePKIXPublicKey(block.Bytes)
	key, ok := parsed.(*rsa.PublicKey)
	if err != nil || !ok || key.N.BitLen() < 2048 || key.E != 65537 {
		return nil
	}
	return &qaFirebaseVerifier{project: project, kid: kid, key: key}
}

type firebaseIdentity struct {
	Subject       string  `json:"sub"`
	UserID        *string `json:"user_id"`
	UID           *string `json:"uid"`
	Email         string  `json:"email"`
	EmailVerified bool    `json:"email_verified"`
	Audience      string  `json:"aud"`
	Issuer        string  `json:"iss"`
	Expires       int64   `json:"exp"`
	Issued        int64   `json:"iat"`
	Authenticated int64   `json:"auth_time"`
	Firebase      struct {
		Provider string `json:"sign_in_provider"`
		Tenant   string `json:"tenant"`
	} `json:"firebase"`
}

func (v *qaFirebaseVerifier) verify(token string, now time.Time) (firebaseIdentity, bool) {
	var invalid firebaseIdentity
	parts := strings.Split(token, ".")
	if len(parts) != 3 || strings.ContainsAny(token, "\r\n") {
		return invalid, false
	}
	enc := base64.RawURLEncoding.Strict()
	header, err := enc.DecodeString(parts[0])
	var h struct {
		Alg  string          `json:"alg"`
		Kid  string          `json:"kid"`
		Crit json.RawMessage `json:"crit"`
	}
	if err != nil || json.Unmarshal(header, &h) != nil || h.Alg != "RS256" || h.Kid != v.kid || h.Crit != nil {
		return invalid, false
	}
	sig, err := enc.DecodeString(parts[2])
	digest := sha256.Sum256([]byte(parts[0] + "." + parts[1]))
	if err != nil || rsa.VerifyPKCS1v15(v.key, crypto.SHA256, digest[:], sig) != nil {
		return invalid, false
	}
	payload, err := enc.DecodeString(parts[1])
	var id firebaseIdentity
	if err != nil || json.Unmarshal(payload, &id) != nil {
		return invalid, false
	}
	if id.Audience != v.project || id.Issuer != "https://securetoken.google.com/"+v.project ||
		id.Firebase.Provider != "google.com" || id.Firebase.Tenant != "" || !id.EmailVerified {
		return invalid, false
	}
	if id.Expires <= now.Unix() || id.Issued <= 0 || id.Issued > now.Unix() || id.Authenticated <= 0 || id.Authenticated > id.Issued {
		return invalid, false
	}
	if id.Subject == "" || len(id.Subject) > 128 || strings.TrimSpace(id.Subject) != id.Subject ||
		(id.UserID != nil && *id.UserID != id.Subject) || (id.UID != nil && *id.UID != id.Subject) {
		return invalid, false
	}
	id.Email = authContact("EMAIL", id.Email)
	if id.Email == "" {
		return invalid, false
	}
	return id, true
}

func (s *Server) loginLinkedGoogleCustomer(w http.ResponseWriter, r *http.Request, id firebaseIdentity) {
	var userID, name, linkedUID string
	var email, phone, avatar sql.NullString
	var hasPassword bool
	var version int64
	var v profileVerification
	// Legacy clients linked Firebase user.uid in google_uid. Compare again in Go
	// because the users table uses a case-insensitive collation.
	err := s.db.QueryRowContext(r.Context(), `SELECT id,google_uid,name,email,phone,avatar_url,
		COALESCE(TRIM(password_hash),'') <> '',session_version,email_verified,phone_verified,terms_version,privacy_version
		FROM users WHERE google_uid=? AND role='CUSTOMER' AND status='ACTIVE'`, id.Subject).Scan(
		&userID, &linkedUID, &name, &email, &phone, &avatar, &hasPassword, &version, &v.email, &v.phone, &v.terms, &v.privacy)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		authFailure(w)
		return
	}
	if err != nil || linkedUID != id.Subject || !v.email || !v.phone || authContact("EMAIL", email.String) != id.Email ||
		authContact("WHATSAPP", phone.String) == "" || v.terms.String != "qa-1" || v.privacy.String != "qa-1" {
		authError(w, 403, "Akun customer tidak memenuhi syarat login Google")
		return
	}
	token, err := auth.GenerateSessionJWT(s.jwtSecret, s.jwtExpiresHours, userID, "CUSTOMER", "ACTIVE", email.String, name, version)
	if err != nil {
		authFailure(w)
		return
	}
	profile := s.buildUserProfile(r.Context(), userID, email.String, phone.String, name, "CUSTOMER", "ACTIVE", avatar.String, hasPassword)
	v.apply(profile)
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, 200, map[string]any{"token": token, "user": profile})
}

// Use the team's Google tokeninfo integration only for explicitly configured,
// pre-linked partner accounts. The synthetic customer verifier is separate.
func (s *Server) loginGooglePartner(w http.ResponseWriter, r *http.Request, role, token string) {
	if os.Getenv("APP_ENV") != "production" || (s.googleWebClientID == "" && s.googleAndroidClientID == "") || s.db == nil {
		authError(w, 503, "Verifikasi Google belum tersedia")
		return
	}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, "https://oauth2.googleapis.com/tokeninfo?id_token="+url.QueryEscape(token), nil)
	if err != nil {
		authError(w, 400, "ID token tidak valid")
		return
	}
	client := &http.Client{Timeout: 6 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	resp, err := client.Do(req)
	if err != nil {
		authError(w, 503, "Verifikasi Google belum tersedia")
		return
	}
	defer resp.Body.Close()
	var info googleTokenInfo
	if resp.StatusCode != http.StatusOK || json.NewDecoder(resp.Body).Decode(&info) != nil || !s.acceptGoogleTokenInfo(info, time.Now()) {
		authError(w, 401, "ID token tidak valid")
		return
	}

	var id, name, status string
	var email, phone, avatar, hash sql.NullString
	var version int64
	var v profileVerification
	err = s.db.QueryRowContext(r.Context(), `SELECT id,name,status,email,phone,avatar_url,password_hash,
		session_version,email_verified,phone_verified,terms_version,privacy_version
		FROM users WHERE BINARY google_uid=? AND role=? AND LOWER(email)=?`, info.Subject, role, authContact("EMAIL", info.Email)).
		Scan(&id, &name, &status, &email, &phone, &avatar, &hash, &version, &v.email, &v.phone, &v.terms, &v.privacy)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && status != "ACTIVE" && (status != "PENDING_APPROVAL" || role == "ADMIN" || role == "OWNER")) {
		authError(w, 403, "Akun Google belum terhubung atau tidak aktif")
		return
	}
	if err != nil {
		authFailure(w)
		return
	}
	session, err := auth.GenerateSessionJWT(s.jwtSecret, s.jwtExpiresHours, id, role, status, email.String, name, version)
	if err != nil {
		authFailure(w)
		return
	}
	profile := s.buildUserProfile(r.Context(), id, email.String, phone.String, name, role, status, avatar.String, strings.TrimSpace(hash.String) != "")
	v.apply(profile)
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, 200, map[string]any{"token": session, "user": profile})
}

type googleTokenInfo struct {
	Subject       string `json:"sub"`
	Email         string `json:"email"`
	EmailVerified string `json:"email_verified"`
	Audience      string `json:"aud"`
	Issuer        string `json:"iss"`
	Expires       string `json:"exp"`
}

func (s *Server) acceptGoogleTokenInfo(info googleTokenInfo, now time.Time) bool {
	exp, err := strconv.ParseInt(info.Expires, 10, 64)
	return err == nil && exp > now.Unix() && info.Subject != "" && authContact("EMAIL", info.Email) != "" &&
		strings.EqualFold(info.EmailVerified, "true") && (info.Issuer == "accounts.google.com" || info.Issuer == "https://accounts.google.com") &&
		info.Audience != "" && (info.Audience == s.googleWebClientID || info.Audience == s.googleAndroidClientID)
}
