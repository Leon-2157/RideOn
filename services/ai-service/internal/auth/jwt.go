package auth

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"strings"
	"time"
)

type Claims struct {
	UserID string `json:"user_id"`
	Role   string `json:"role"`
	Status string `json:"status"`
	Email  string `json:"email"`
	Name   string `json:"name"`
	Iat    int64  `json:"iat"`
	Exp    int64  `json:"exp"`
}

// VerifyJWT validates an HS256 JWT signature and expiration timestamp.
func VerifyJWT(tokenStr, secret string) (*Claims, error) {
	parts := strings.Split(strings.TrimSpace(tokenStr), ".")
	if len(parts) != 3 || strings.TrimSpace(secret) == "" {
		return nil, errors.New("invalid token format")
	}
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write([]byte(parts[0] + "." + parts[1]))
	expectedSig := base64.RawURLEncoding.EncodeToString(mac.Sum(nil))
	if !hmac.Equal([]byte(expectedSig), []byte(parts[2])) {
		return nil, errors.New("invalid token signature")
	}
	payloadBytes, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return nil, err
	}
	var claims Claims
	if err := json.Unmarshal(payloadBytes, &claims); err != nil {
		return nil, err
	}
	if claims.Exp <= 0 || time.Now().Unix() > claims.Exp {
		return nil, errors.New("token expired")
	}
	return &claims, nil
}

// ExtractBearerClaims extracts and verifies a Bearer token from an Authorization header.
func ExtractBearerClaims(authHeader, secret string) (*Claims, error) {
	header := strings.TrimSpace(authHeader)
	if !strings.HasPrefix(strings.ToLower(header), "bearer ") {
		return nil, errors.New("missing bearer token")
	}
	token := strings.TrimSpace(header[7:])
	if token == "" {
		return nil, errors.New("empty bearer token")
	}
	return VerifyJWT(token, secret)
}
