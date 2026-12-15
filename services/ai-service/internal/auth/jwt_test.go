package auth

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"net/http/httptest"
	"strconv"
	"testing"
	"time"
)

func sign(secret, headerJSON, payloadJSON string) string {
	h := base64.RawURLEncoding.EncodeToString([]byte(headerJSON))
	p := base64.RawURLEncoding.EncodeToString([]byte(payloadJSON))
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(h + "." + p))
	return h + "." + p + "." + base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
}

const hs256 = `{"alg":"HS256","typ":"JWT"}`

func TestVerifyJWTValid(t *testing.T) {
	exp := time.Now().Add(time.Hour).Unix()
	tok := sign("s3cret", hs256, `{"user_id":"u1","role":"ADMIN","status":"ACTIVE","exp":`+fmtInt(exp)+`}`)
	claims, err := VerifyJWT(tok, "s3cret")
	if err != nil {
		t.Fatalf("valid token rejected: %v", err)
	}
	if claims.UserID != "u1" || claims.Role != "ADMIN" {
		t.Fatalf("unexpected claims: %+v", claims)
	}
}

func TestVerifyJWTRejects(t *testing.T) {
	future := fmtInt(time.Now().Add(time.Hour).Unix())
	past := fmtInt(time.Now().Add(-time.Hour).Unix())
	good := sign("s3cret", hs256, `{"user_id":"u1","role":"ADMIN","exp":`+future+`}`)

	cases := map[string]struct {
		token, secret string
		want          error
	}{
		"wrong secret":  {good, "other", ErrInvalidToken},
		"empty secret":  {good, "", ErrInvalidToken},
		"malformed":     {"abc.def", "s3cret", ErrInvalidToken},
		"empty":         {"", "s3cret", ErrInvalidToken},
		"expired":       {sign("s3cret", hs256, `{"user_id":"u1","role":"ADMIN","exp":`+past+`}`), "s3cret", ErrExpiredToken},
		"alg none":      {sign("s3cret", `{"alg":"none"}`, `{"user_id":"u1","role":"ADMIN","exp":`+future+`}`), "s3cret", ErrInvalidToken},
		"tampered body": {good[:len(good)-3] + "AAA", "s3cret", ErrInvalidToken},
	}
	for name, tc := range cases {
		if _, err := VerifyJWT(tc.token, tc.secret); err != tc.want {
			t.Errorf("%s: got %v, want %v", name, err, tc.want)
		}
	}
}

func TestClaimsFromRequest(t *testing.T) {
	tok := sign("s3cret", hs256, `{"user_id":"u1","role":"CUSTOMER","exp":`+fmtInt(time.Now().Add(time.Hour).Unix())+`}`)

	req := httptest.NewRequest("GET", "/ai/providers", nil)
	if _, err := ClaimsFromRequest(req, "s3cret"); err != ErrMissingToken {
		t.Fatalf("no header: got %v, want ErrMissingToken", err)
	}
	req.Header.Set("Authorization", "Bearer "+tok)
	claims, err := ClaimsFromRequest(req, "s3cret")
	if err != nil || claims.UserID != "u1" {
		t.Fatalf("bearer token: claims=%+v err=%v", claims, err)
	}
}

func fmtInt(n int64) string { return strconv.FormatInt(n, 10) }
