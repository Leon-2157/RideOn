package auth

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"testing"
	"time"
)

func signTestJWT(t *testing.T, secret string, claims Claims) string {
	t.Helper()
	hEnc := base64.RawURLEncoding.EncodeToString([]byte(`{"alg":"HS256","typ":"JWT"}`))
	cb, err := json.Marshal(claims)
	if err != nil {
		t.Fatalf("marshal claims: %v", err)
	}
	pEnc := base64.RawURLEncoding.EncodeToString(cb)
	input := hEnc + "." + pEnc
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(input))
	sig := base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
	return input + "." + sig
}

func TestExtractBearerClaimsAndExpiry(t *testing.T) {
	secret := "test-rideon-jwt-secret-32-characters"
	now := time.Now().Unix()

	validTok := signTestJWT(t, secret, Claims{
		UserID: "admin-1",
		Role:   "ADMIN",
		Iat:    now,
		Exp:    now + 3600,
	})
	c, err := ExtractBearerClaims("Bearer "+validTok, secret)
	if err != nil {
		t.Fatalf("expected valid token, got err: %v", err)
	}
	if c.UserID != "admin-1" || c.Role != "ADMIN" {
		t.Fatalf("unexpected claims: %+v", c)
	}

	expiredTok := signTestJWT(t, secret, Claims{
		UserID: "admin-1",
		Role:   "ADMIN",
		Iat:    now - 7200,
		Exp:    now - 10,
	})
	if _, err := ExtractBearerClaims("Bearer "+expiredTok, secret); err == nil {
		t.Fatal("expected expired token to be rejected")
	}

	if _, err := ExtractBearerClaims("Bearer "+validTok, "wrong-secret"); err == nil {
		t.Fatal("expected wrong secret to fail signature verification")
	}
}
