package main

import (
	"crypto"
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"fmt"
	"maps"
	"net/http"
	"os"
	"strings"
	"testing"
	"time"
)

func syntheticGoogleKey(t *testing.T) *rsa.PrivateKey {
	t.Helper()
	key, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	der, err := x509.MarshalPKIXPublicKey(&key.PublicKey)
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("APP_ENV", "qa")
	t.Setenv("QA_FIREBASE_PROJECT_ID", "rideon-synthetic-qa")
	t.Setenv("QA_FIREBASE_KEY_ID", "synthetic-1")
	t.Setenv("QA_FIREBASE_PUBLIC_KEY_PEM", string(pem.EncodeToMemory(&pem.Block{Type: "PUBLIC KEY", Bytes: der})))
	return key
}

func googleClaims(uid, email string) authBody {
	now := time.Now().Unix()
	return authBody{"sub": uid, "user_id": uid, "email": email, "email_verified": true,
		"aud": "rideon-synthetic-qa", "iss": "https://securetoken.google.com/rideon-synthetic-qa",
		"iat": now - 5, "auth_time": now - 10, "exp": now + 300, "firebase": authBody{"sign_in_provider": "google.com"}}
}

func signGoogleQA(t *testing.T, key *rsa.PrivateKey, alg, kid string, claims authBody) string {
	t.Helper()
	encode := func(body authBody) string {
		b, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		return base64.RawURLEncoding.EncodeToString(b)
	}
	input := encode(authBody{"alg": alg, "kid": kid, "typ": "JWT"}) + "." + encode(claims)
	hash := sha256.Sum256([]byte(input))
	signature, err := rsa.SignPKCS1v15(rand.Reader, key, crypto.SHA256, hash[:])
	if err != nil {
		t.Fatal(err)
	}
	return input + "." + base64.RawURLEncoding.EncodeToString(signature)
}

func TestGoogleVerifierQA(t *testing.T) {
	key := syntheticGoogleKey(t)
	s := &Server{googleVerifier: loadQAFirebaseVerifier()}
	if s.googleVerifier == nil {
		t.Fatal("explicit QA configuration rejected")
	}
	claims := googleClaims("qa-user", "qa@example.test")
	valid := signGoogleQA(t, key, "RS256", "synthetic-1", claims)
	if _, ok := s.googleVerifier.verify(valid, time.Now()); !ok {
		t.Fatal("valid token rejected")
	}
	reject := func(t *testing.T, token string, want int) {
		t.Helper()
		response := authCall(t, s.handleGoogleLogin, http.MethodPost, "", authBody{"id_token": token}, want)
		if response["token"] != nil {
			t.Fatal("session issued")
		}
	}
	reject(t, "not-a-token", 401)
	reject(t, signGoogleQA(t, key, "HS256", "synthetic-1", claims), 401)
	reject(t, signGoogleQA(t, key, "RS256", "unknown", claims), 401)
	other, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	reject(t, signGoogleQA(t, other, "RS256", "synthetic-1", claims), 401)
	for _, tc := range []struct {
		field string
		value any
	}{
		{"aud", "wrong"}, {"iss", "https://securetoken.google.com/wrong"}, {"firebase", authBody{"sign_in_provider": "password"}},
		{"email_verified", false}, {"email", "bad"}, {"exp", time.Now().Unix()}, {"iat", time.Now().Unix() + 60}, {"auth_time", nil},
		{"sub", ""}, {"sub", strings.Repeat("x", 129)}, {"uid", "other"}, {"user_id", "other"},
	} {
		t.Run(tc.field, func(t *testing.T) {
			bad := maps.Clone(claims)
			bad[tc.field] = tc.value
			reject(t, signGoogleQA(t, key, "RS256", "synthetic-1", bad), 401)
		})
	}
	for _, env := range []string{"production", "dev", ""} {
		t.Setenv("APP_ENV", env)
		if loadQAFirebaseVerifier() != nil {
			t.Fatal("enabled outside QA/test")
		}
		reject(t, valid, 503)
	}
	t.Setenv("APP_ENV", "test")
	for _, name := range []string{"QA_FIREBASE_PROJECT_ID", "QA_FIREBASE_KEY_ID", "QA_FIREBASE_PUBLIC_KEY_PEM"} {
		t.Run(name, func(t *testing.T) {
			t.Setenv(name, "")
			if loadQAFirebaseVerifier() != nil {
				t.Fatal("incomplete configuration accepted")
			}
		})
	}
	t.Setenv("QA_FIREBASE_PUBLIC_KEY_PEM", "invalid")
	if loadQAFirebaseVerifier() != nil {
		t.Fatal("malformed key accepted")
	}
}

func TestGoogleCustomerMySQL(t *testing.T) {
	if os.Getenv("RIDEON_C01_QA_SOCKET") != "1" || os.Getenv("APP_ENV") != "qa" {
		t.Skip("QA socket only")
	}
	db, err := sql.Open("mysql", "root@unix(/var/run/mysqld/mysqld.sock)/rideon_db?parseTime=true")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var offline bool
	if err := db.QueryRow(`SELECT @@skip_networking`).Scan(&offline); err != nil || !offline {
		t.Fatal("requires skip-networking", err)
	}
	key := syntheticGoogleKey(t)
	s := &Server{db: db, jwtSecret: newUUIDv4(), googleVerifier: loadQAFirebaseVerifier()}
	base := time.Now().UnixNano() % 1000000000
	for i, scenario := range []string{"linked", "unlinked", "case mismatch", "email mismatch", "driver", "suspended", "unverified phone", "unverified email", "missing phone", "old terms", "missing privacy"} {
		t.Run(scenario, func(t *testing.T) {
			userID, uid := newUUIDv4(), "QA-"+newUUIDv4()
			email := "qa+" + userID + "@example.test"
			var link, phone, privacy any = uid, fmt.Sprintf("6285%09d", (base+int64(i))%1000000000), "qa-1"
			terms, role, status := "qa-1", "CUSTOMER", "ACTIVE"
			emailOK, phoneOK := true, true
			switch scenario {
			case "unlinked":
				link = nil
			case "case mismatch":
				link = strings.ToLower(uid)
			case "driver":
				role = "DRIVER"
			case "suspended":
				status = "SUSPENDED"
			case "unverified phone":
				phoneOK = false
			case "unverified email":
				emailOK = false
			case "missing phone":
				phone = nil
			case "old terms":
				terms = "old"
			case "missing privacy":
				privacy = nil
			}
			_, err := db.Exec(`INSERT INTO users(id,name,google_uid,email,phone,email_verified,phone_verified,terms_version,privacy_version,role,status,session_version)
 VALUES (?,'QA Google',?,?,?,?,?,?,?,?,?,7)`, userID, link, email, phone, emailOK, phoneOK, terms, privacy, role, status)
			if err != nil {
				t.Fatal(err)
			}
			if scenario == "email mismatch" {
				email = "other@example.test"
			}
			claims := googleClaims(uid, email)
			request := authBody{"id_token": signGoogleQA(t, key, "RS256", "synthetic-1", claims), "role": "CUSTOMER"}
			if scenario != "linked" {
				res := authCall(t, s.handleGoogleLogin, "POST", "", request, 403)
				if res["token"] != nil {
					t.Fatal("unexpected session")
				}
				return
			}
			res := authCall(t, s.handleGoogleLogin, "POST", "", request, 200)
			me := authCall(t, s.handleAuthMe, "GET", res["token"].(string), nil, 200)
			for _, body := range []authBody{res, me} {
				user := body["user"].(map[string]any)
				if user["id"] != userID || user["role"] != "CUSTOMER" || user["email_verified"] != true || user["phone_verified"] != true || user["privacy_version"] != "qa-1" || user["terms_version"] != "qa-1" || user["has_password"] != false {
					t.Fatal("wrong customer profile")
				}
			}
			request["role"] = "DRIVER"
			authCall(t, s.handleGoogleLogin, "POST", "", request, 403)
			claims["exp"] = time.Now().Unix() - 1
			authCall(t, s.handleGoogleLogin, "POST", "", authBody{"id_token": signGoogleQA(t, key, "RS256", "synthetic-1", claims), "google_uid": uid, "email": email}, 401)
			authCall(t, s.handleGoogleLogin, "POST", "", authBody{"google_uid": uid, "email": email}, 400)
		})
	}
}
