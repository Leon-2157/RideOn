package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"

	"github.com/go-sql-driver/mysql"
	"rideon-api/internal/auth"
)

func contactWriteError(w http.ResponseWriter, err error) {
	var dbErr *mysql.MySQLError
	if errors.As(err, &dbErr) && dbErr.Number == 1062 {
		authError(w, 409, "Email atau Nomor WA sudah terdaftar")
		return
	}
	authFailure(w)
}

type profilePatch struct {
	Name              string `json:"name"`
	Phone             string `json:"phone"`
	Email             string `json:"email"`
	AvatarURL         string `json:"avatar_url"`
	FcmToken          string `json:"fcm_token"`
	CurrentPassword   string `json:"current_password"`
	VerificationToken string `json:"verification_token"`
}

func (s *Server) updateProfile(w http.ResponseWriter, r *http.Request, claims *auth.Claims) bool {
	var body profilePatch
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		authError(w, 400, "Invalid JSON body")
		return false
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		authFailure(w)
		return false
	}
	defer tx.Rollback()
	var hash, oldEmail, oldPhone string
	var emailVerified, phoneVerified bool
	err = tx.QueryRowContext(ctx, `SELECT COALESCE(password_hash,''),COALESCE(email,''),COALESCE(phone,''),email_verified,phone_verified FROM users WHERE id=? AND role=? AND session_version=? FOR UPDATE`, claims.UserID, claims.Role, claims.SessionVersion).Scan(&hash, &oldEmail, &oldPhone, &emailVerified, &phoneVerified)
	if err != nil {
		authError(w, 401, "Sesi tidak valid")
		return false
	}
	var sets []string
	var args []any
	add := func(column, value string) {
		if v := strings.TrimSpace(value); v != "" {
			sets = append(sets, column+" = ?")
			args = append(args, v)
		}
	}
	add("name", body.Name)
	add("avatar_url", body.AvatarURL)
	add("fcm_token", body.FcmToken)
	email, phone := strings.ToLower(strings.TrimSpace(body.Email)), strings.TrimSpace(body.Phone)
	if claims.Role == "CUSTOMER" {
		changeEmail := email != "" && email != strings.ToLower(oldEmail)
		changePhone := phone != "" && normalizePhone(phone) != oldPhone
		// A contact saved at registration may be verified later without changing its value.
		if !changeEmail && !changePhone && body.VerificationToken != "" {
			changeEmail = email != "" && !emailVerified
			changePhone = phone != "" && !phoneVerified
		}
		if changeEmail && changePhone {
			authError(w, 400, "Ubah satu kontak per permintaan")
			return false
		}
		if changeEmail || changePhone {
			if !auth.CheckPassword(hash, body.CurrentPassword) {
				authError(w, 401, "Kata sandi saat ini tidak sesuai")
				return false
			}
			c := challenge{Purpose: "UPDATE_CONTACT", owner: claims.UserID, version: claims.SessionVersion}
			column := "email"
			c.Channel, c.Target = "EMAIL", authContact("EMAIL", email)
			if changePhone {
				column = "phone"
				c.Channel, c.Target = "WHATSAPP", authContact("WHATSAPP", phone)
			}
			if c.Target == "" || body.VerificationToken == "" {
				authError(w, 400, "Kontak dan bukti verifikasi diperlukan")
				return false
			}
			if !c.consume(ctx, w, tx, body.VerificationToken) {
				return false
			}
			add(column, c.Target)
			sets = append(sets, column+"_verified = TRUE")
		} else if body.VerificationToken != "" {
			authError(w, 400, "Pilih kontak untuk diverifikasi")
			return false
		}
	} else {
		if strings.TrimSpace(body.CurrentPassword) != "" && hash != "" && !auth.CheckPassword(hash, body.CurrentPassword) {
			authError(w, 401, "Kata sandi saat ini tidak sesuai")
			return false
		}
		add("email", email)
		add("phone", normalizePhone(phone))
	}
	if len(sets) > 0 {
		_, err = tx.ExecContext(ctx, "UPDATE users SET "+strings.Join(sets, ", ")+" WHERE id = ?", append(args, claims.UserID)...)
		if err != nil {
			contactWriteError(w, err)
			return false
		}
	}
	if tx.Commit() != nil {
		authFailure(w)
		return false
	}
	return true
}
