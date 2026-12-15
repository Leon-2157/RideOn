package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"net/http"
	"net/http/httptest"
	"strconv"
	"testing"
	"time"
)

func makeTestJWT(secret, role string) string {
	header := base64.RawURLEncoding.EncodeToString([]byte(`{"alg":"HS256","typ":"JWT"}`))
	exp := strconv.FormatInt(time.Now().Add(time.Hour).Unix(), 10)
	payload := base64.RawURLEncoding.EncodeToString([]byte(`{"user_id":"u-1","role":"` + role + `","status":"ACTIVE","exp":` + exp + `}`))
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(header + "." + payload))
	return header + "." + payload + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

func TestRequireAdminProtectsProviders(t *testing.T) {
	srv := &Server{jwtSecret: "test-secret-key-min-32-characters"}
	called := false
	handler := srv.requireAdmin(func(w http.ResponseWriter, r *http.Request) {
		called = true
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
	})

	reqNoAuth := httptest.NewRequest(http.MethodGet, "/ai/providers", nil)
	recNoAuth := httptest.NewRecorder()
	handler(recNoAuth, reqNoAuth)
	if recNoAuth.Code != http.StatusUnauthorized {
		t.Fatalf("missing auth status = %d, want 401", recNoAuth.Code)
	}

	reqCustomer := httptest.NewRequest(http.MethodPost, "/ai/providers", nil)
	reqCustomer.Header.Set("Authorization", "Bearer "+makeTestJWT(srv.jwtSecret, "CUSTOMER"))
	recCustomer := httptest.NewRecorder()
	handler(recCustomer, reqCustomer)
	if recCustomer.Code != http.StatusForbidden {
		t.Fatalf("customer token status = %d, want 403", recCustomer.Code)
	}

	reqBadMethod := httptest.NewRequest(http.MethodDelete, "/ai/providers/", nil)
	reqBadMethod.Header.Set("Authorization", "Bearer "+makeTestJWT(srv.jwtSecret, "ADMIN"))
	recAdmin := httptest.NewRecorder()
	handler(recAdmin, reqBadMethod)
	if recAdmin.Code != http.StatusOK || !called {
		t.Fatalf("admin token status = %d, called=%v, want 200 and called=true", recAdmin.Code, called)
	}
}

