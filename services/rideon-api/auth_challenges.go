package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"net/http"
	"os"
	"regexp"
	"strings"
	"time"

	"rideon-api/internal/auth"
)

var (
	emailPattern  = regexp.MustCompile(`^[a-z0-9!#$%&'*+/=?^_{|}~-]+(?:\.[a-z0-9!#$%&'*+/=?^_{|}~-]+)*@(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$`)
	phonePattern  = regexp.MustCompile(`^\+?[0-9][0-9 -]*$`)
	mobilePattern = regexp.MustCompile(`^628[0-9]{8,11}$`)
)

func authContact(channel, raw string) string {
	v := strings.TrimSpace(raw)
	switch channel {
	case "EMAIL":
		v = strings.ToLower(v)
		if len(v) <= 191 && strings.IndexByte(v, '@') <= 64 && emailPattern.MatchString(v) {
			return v
		}
	case "WHATSAPP":
		if phonePattern.MatchString(v) && !strings.HasPrefix(v, "+0") {
			n := normalizePhone(v)
			if mobilePattern.MatchString(n) {
				return n
			}
		}
	}
	return ""
}

func authError(w http.ResponseWriter, status int, msg string) {
	writeJSON(w, status, map[string]any{"error": msg})
}
func authFailure(w http.ResponseWriter) { authError(w, 500, "Operasi akun gagal") }
func simulationEnabled() bool           { env := os.Getenv("APP_ENV"); return env == "qa" || env == "test" }

type challenge struct {
	Target  string `json:"target"`
	Channel string `json:"channel"`
	Purpose string `json:"purpose"`
	owner   string
	version int64
}

const challengeWhere = `target=? AND channel=? AND purpose=? AND owner_id=? AND session_version=?`

func (c challenge) key() []any { return []any{c.Target, c.Channel, c.Purpose, c.owner, c.version} }

// Recovery is bound to the verified owner and session generation at issuance.
func (s *Server) resolveChallenge(w http.ResponseWriter, r *http.Request, c *challenge) bool {
	c.Channel = strings.ToUpper(strings.TrimSpace(c.Channel))
	c.Purpose = strings.ToUpper(strings.TrimSpace(c.Purpose))
	c.Target = authContact(c.Channel, c.Target)
	if c.Target == "" {
		authError(w, 400, "Kontak tidak valid")
		return false
	}
	switch c.Purpose {
	case "REGISTER":
	case "UPDATE_CONTACT":
		claims, err := s.extractClaims(r)
		if err != nil || claims.Role != "CUSTOMER" {
			authError(w, 401, "Sesi customer diperlukan")
			return false
		}
		c.owner, c.version = claims.UserID, claims.SessionVersion
	case "RESET_PASSWORD":
		err := s.db.QueryRowContext(r.Context(), `SELECT id,session_version FROM users WHERE role='CUSTOMER' AND status='ACTIVE' AND
 ((?='EMAIL' AND email_verified AND BINARY LOWER(email)=?) OR (?='WHATSAPP' AND phone_verified AND BINARY phone=?))`, c.Channel, c.Target, c.Channel, c.Target).Scan(&c.owner, &c.version)
		if errors.Is(err, sql.ErrNoRows) {
			authError(w, 400, "Kontak pemulihan tidak valid")
			return false
		}
		if err != nil {
			authFailure(w)
			return false
		}
	default:
		authError(w, 400, "Tujuan OTP tidak valid")
		return false
	}
	return true
}

func otpAvailable(w http.ResponseWriter, r *http.Request) bool {
	if r.Method != http.MethodPost {
		authError(w, 405, "Method not allowed")
		return false
	}
	if !simulationEnabled() {
		authError(w, 503, "Penyedia OTP belum tersedia")
		return false
	}
	return true
}

func (s *Server) handleOTPSend(w http.ResponseWriter, r *http.Request) {
	if !otpAvailable(w, r) {
		return
	}
	var c challenge
	if json.NewDecoder(r.Body).Decode(&c) != nil {
		authError(w, 400, "Invalid JSON body")
		return
	}
	if !s.resolveChallenge(w, r, &c) {
		return
	}
	n, err := rand.Int(rand.Reader, big.NewInt(900000))
	if err != nil {
		authFailure(w)
		return
	}
	code := fmt.Sprintf("%06d", 100000+n.Int64())
	hash, err := auth.HashPassword(code)
	if err != nil {
		authFailure(w)
		return
	}
	// One row per scope: resend atomically replaces both the code and any unused proof.
	_, err = s.db.ExecContext(r.Context(), `INSERT INTO auth_challenges (target,channel,purpose,owner_id,session_version,otp_hash,expires_at)
 VALUES (?,?,?,?,?,?,NOW()+INTERVAL 5 MINUTE) ON DUPLICATE KEY UPDATE otp_hash=?,attempts=0,token_hash=NULL,expires_at=NOW()+INTERVAL 5 MINUTE`, append(c.key(), hash, hash)...)
	if err != nil {
		authFailure(w)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, 200, map[string]any{"success": true, "target": c.Target, "channel": c.Channel, "purpose": c.Purpose, "provider_used": "simulated_local", "simulated": true, "simulated_code": code, "expires_at": time.Now().Add(5 * time.Minute).Format(time.RFC3339)})
}

func (s *Server) handleOTPVerify(w http.ResponseWriter, r *http.Request) {
	if !otpAvailable(w, r) {
		return
	}
	var req struct {
		challenge
		Code string `json:"code"`
	}
	if json.NewDecoder(r.Body).Decode(&req) != nil || req.Code == "" {
		authError(w, 400, "Kode OTP diperlukan")
		return
	}
	// Older store/driver registration clients omit purpose and sometimes channel.
	if req.Purpose == "" {
		req.Purpose = "REGISTER"
		if req.Channel == "" {
			req.Channel = "WHATSAPP"
			if strings.Contains(req.Target, "@") {
				req.Channel = "EMAIL"
			}
		}
	}
	if !s.resolveChallenge(w, r, &req.challenge) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		authFailure(w)
		return
	}
	defer tx.Rollback()
	var hash string
	var attempts int
	err = tx.QueryRowContext(ctx, `SELECT otp_hash,attempts FROM auth_challenges WHERE `+challengeWhere+` AND otp_hash IS NOT NULL AND expires_at>NOW() FOR UPDATE`, req.key()...).Scan(&hash, &attempts)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 400, "OTP tidak valid atau kedaluwarsa")
		return
	}
	if err != nil {
		authFailure(w)
		return
	}
	if attempts >= 5 {
		authError(w, 429, "Terlalu banyak percobaan OTP")
		return
	}
	if len(req.Code) != 6 || !auth.CheckPassword(hash, req.Code) {
		if _, err = tx.ExecContext(ctx, `UPDATE auth_challenges SET attempts=attempts+1 WHERE `+challengeWhere, req.key()...); err != nil || tx.Commit() != nil {
			authFailure(w)
			return
		}
		authError(w, 400, "Kode OTP tidak sesuai")
		return
	}
	var buf [32]byte
	if _, err := rand.Read(buf[:]); err != nil {
		authFailure(w)
		return
	}
	token := base64.RawURLEncoding.EncodeToString(buf[:])
	digest := sha256.Sum256([]byte(token))
	if _, err = tx.ExecContext(ctx, `UPDATE auth_challenges SET otp_hash=NULL,token_hash=?,expires_at=NOW()+INTERVAL 5 MINUTE WHERE `+challengeWhere, append([]any{digest[:]}, req.key()...)...); err != nil || tx.Commit() != nil {
		authFailure(w)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, 200, map[string]any{"success": true, "verified": true, "verification_token": token, "target": req.Target, "channel": req.Channel, "purpose": req.Purpose})
}

func (c challenge) consume(ctx context.Context, w http.ResponseWriter, tx *sql.Tx, token string) bool {
	if !simulationEnabled() {
		authError(w, 503, "Penyedia OTP belum tersedia")
		return false
	}
	digest := sha256.Sum256([]byte(token))
	result, err := tx.ExecContext(ctx, `UPDATE auth_challenges SET token_hash=NULL WHERE `+challengeWhere+` AND token_hash=? AND expires_at>NOW()`, append(c.key(), digest[:])...)
	if err != nil {
		authFailure(w)
		return false
	}
	n, err := result.RowsAffected()
	if err != nil || n != 1 {
		authError(w, 400, "Bukti verifikasi tidak valid atau kedaluwarsa")
		return false
	}
	return true
}

func (s *Server) handleResetPassword(w http.ResponseWriter, r *http.Request) {
	if !otpAvailable(w, r) {
		return
	}
	var req struct {
		challenge
		Token    string `json:"verification_token"`
		Password string `json:"new_password"`
	}
	if json.NewDecoder(r.Body).Decode(&req) != nil || req.Token == "" || len(strings.TrimSpace(req.Password)) < 6 || len(req.Password) > 72 {
		authError(w, 400, "Bukti verifikasi dan kata sandi baru diperlukan")
		return
	}
	req.Purpose = "RESET_PASSWORD"
	if !s.resolveChallenge(w, r, &req.challenge) {
		return
	}
	hash, err := auth.HashPassword(req.Password)
	if err != nil {
		authFailure(w)
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		authFailure(w)
		return
	}
	defer tx.Rollback()
	if !req.consume(ctx, w, tx, req.Token) {
		return
	}
	result, err := tx.ExecContext(ctx, `UPDATE users SET password_hash=?,session_version=session_version+1 WHERE id=? AND session_version=? AND role='CUSTOMER' AND status='ACTIVE' AND
 ((?='EMAIL' AND email_verified AND BINARY LOWER(email)=?) OR (?='WHATSAPP' AND phone_verified AND BINARY phone=?))`, hash, req.owner, req.version, req.Channel, req.Target, req.Channel, req.Target)
	if err != nil {
		authFailure(w)
		return
	}
	if n, err := result.RowsAffected(); err != nil || n != 1 {
		authError(w, 400, "Kontak pemulihan tidak valid")
		return
	}
	if tx.Commit() != nil {
		authFailure(w)
		return
	}
	writeJSON(w, 200, map[string]any{"success": true, "updated": true})
}
