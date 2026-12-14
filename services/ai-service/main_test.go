package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	aiauth "rideon-ai-service/internal/auth"
)

func makeTestJWT(t *testing.T, secret, userID, role string) string {
	t.Helper()
	now := time.Now().Unix()
	claims := aiauth.Claims{
		UserID: userID,
		Role:   role,
		Iat:    now,
		Exp:    now + 3600,
	}
	hEnc := base64.RawURLEncoding.EncodeToString([]byte(`{"alg":"HS256","typ":"JWT"}`))
	cb, err := json.Marshal(claims)
	if err != nil {
		t.Fatalf("marshal claims: %v", err)
	}
	pEnc := base64.RawURLEncoding.EncodeToString(cb)
	input := hEnc + "." + pEnc
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(input))
	return input + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

func TestRequireAdminMiddlewareOnAIProviders(t *testing.T) {
	srv := &Server{jwtSecret: "test-rideon-jwt-secret-32-characters"}
	protected := srv.requireAdmin(func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	})

	// 1. Missing token -> 401
	req := httptest.NewRequest(http.MethodGet, "/ai/providers", nil)
	rec := httptest.NewRecorder()
	protected(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("missing token status = %d, want 401", rec.Code)
	}

	// 2. Customer token -> 403
	custTok := makeTestJWT(t, srv.jwtSecret, "cust-1", "CUSTOMER")
	reqCust := httptest.NewRequest(http.MethodPost, "/ai/providers", nil)
	reqCust.Header.Set("Authorization", "Bearer "+custTok)
	recCust := httptest.NewRecorder()
	protected(recCust, reqCust)
	if recCust.Code != http.StatusForbidden {
		t.Fatalf("customer token status = %d, want 403", recCust.Code)
	}

	// 3. Admin token -> 200
	adminTok := makeTestJWT(t, srv.jwtSecret, "admin-1", "ADMIN")
	reqAdmin := httptest.NewRequest(http.MethodDelete, "/ai/providers/prov-1", nil)
	reqAdmin.Header.Set("Authorization", "Bearer "+adminTok)
	recAdmin := httptest.NewRecorder()
	protected(recAdmin, reqAdmin)
	if recAdmin.Code != http.StatusOK {
		t.Fatalf("admin token status = %d, want 200", recAdmin.Code)
	}
}
