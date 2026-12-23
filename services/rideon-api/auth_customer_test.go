package main

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"rideon-api/internal/auth"
)

type authBody map[string]any

func authCall(t *testing.T, h http.HandlerFunc, method, bearer string, body authBody, want int) authBody {
	t.Helper()
	data, err := json.Marshal(body)
	if err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequest(method, "/", bytes.NewReader(data))
	if bearer != "" {
		r.Header.Set("Authorization", "Bearer "+bearer)
	}
	rec := httptest.NewRecorder()
	h(rec, r)
	var result authBody
	if err := json.Unmarshal(rec.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	if rec.Code != want {
		t.Fatalf("got %d want %d (error: %v)", rec.Code, want, result["error"])
	}
	return result
}

func TestCustomerAuthGuards(t *testing.T) {
	s := &Server{}
	for _, env := range []string{"", "development", "dev", "production", "QA"} {
		t.Setenv("APP_ENV", env)
		for _, h := range []http.HandlerFunc{s.handleOTPSend, s.handleOTPVerify, s.handleResetPassword} {
			result := authCall(t, h, "POST", "", authBody{"target": "qa@example.test", "channel": "EMAIL", "purpose": "REGISTER"}, 503)
			if result["simulated_code"] != nil || result["verification_token"] != nil {
				t.Fatal("simulation leaked")
			}
		}
	}
	t.Setenv("APP_ENV", "test")
	authCall(t, s.handleGoogleLogin, "POST", "", authBody{"google_uid": "test", "email": "qa@example.test"}, 400)
	authCall(t, s.handleGoogleLogin, "POST", "", authBody{"id_token": "untrusted"}, 503)
	authCall(t, s.handleOTPSend, "POST", "", authBody{"target": "qa@example.test", "channel": "EMAIL", "purpose": "LOGIN"}, 400)
	authCall(t, s.handleOTPSend, "POST", "", authBody{"target": "qa@example.test", "channel": "EMAIL", "purpose": "UPDATE_CONTACT"}, 401)
	reg := authBody{"name": "QA", "phone": "081234567890", "password": "qa-only", "terms_version": "qa-1", "privacy_version": "qa-1"}
	authCall(t, s.handleRegister, "POST", "", reg, 400)
	reg["verification_token"] = "invalid"
	reg["privacy_version"] = "old"
	authCall(t, s.handleRegister, "POST", "", reg, 400)
}

func TestCustomerContacts(t *testing.T) {
	for _, bad := range []string{"a..b@example.com", "a b@example.com", "a@bad-.travel", "a@host", "a@host.c", "a@@host.travel", "Name <a@host.travel>"} {
		if authContact("EMAIL", bad) != "" {
			t.Errorf("accepted %q", bad)
		}
	}
	if authContact("EMAIL", "  A+b@Example.travel ") != "a+b@example.travel" || authContact("WHATSAPP", "+62 812-3456-7890") != "6281234567890" || authContact("WHATSAPP", "a081234567890") != "" {
		t.Fatal("invalid contact normalization")
	}
}

// Explicit opt-in inside the isolated QA container. No deletion or database reset.
func TestCustomerAuthMySQL(t *testing.T) {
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
	for i := 0; i < 2; i++ {
		if err := ensureAuthSchema(db); err != nil {
			t.Fatal(err)
		}
	}
	s := &Server{db: db, jwtSecret: newUUIDv4(), jwtExpiresHours: 1}
	health := authCall(t, s.handleHealth, "GET", "", nil, 200)
	if health["customer_auth_contract"] != float64(1) || health["environment"] != "qa" || health["database"] != "connected" {
		t.Fatal("QA API and customer auth contract do not match")
	}
	post := func(h http.HandlerFunc, token string, b authBody, want int) authBody {
		t.Helper()
		return authCall(t, h, "POST", token, b, want)
	}
	otp := func(target, channel, purpose string) authBody {
		return authBody{"target": target, "channel": channel, "purpose": purpose}
	}
	issue := func(b authBody, owner string) string {
		t.Helper()
		b["code"] = post(s.handleOTPSend, owner, b, 200)["simulated_code"]
		result := post(s.handleOTPVerify, owner, b, 200)
		if result["verified"] != true || result["verification_token"] == "" {
			t.Fatal("missing proof")
		}
		return result["verification_token"].(string)
	}
	suffix := time.Now().UnixNano() % 1000000000
	phone := fmt.Sprintf("6281%09d", suffix)
	other := fmt.Sprintf("6282%09d", suffix)
	email := "qa+" + newUUIDv4() + "@example.travel"
	challengeA := otp(phone, "WHATSAPP", "REGISTER")
	expire := func() {
		t.Helper()
		if _, err := db.Exec(`UPDATE auth_challenges SET expires_at=NOW()-INTERVAL 1 SECOND WHERE target=? AND purpose='REGISTER'`, phone); err != nil {
			t.Fatal(err)
		}
	}
	challengeA["code"] = post(s.handleOTPSend, "", challengeA, 200)["simulated_code"]
	expire()
	post(s.handleOTPVerify, "", challengeA, 400)
	post(s.handleOTPSend, "", challengeA, 200)
	challengeA["code"] = "000000"
	for i := 0; i < 5; i++ {
		post(s.handleOTPVerify, "", challengeA, 400)
	}
	post(s.handleOTPVerify, "", challengeA, 429)
	reg := authBody{"name": "QA", "email": email, "phone": phone, "password": "qa-only", "terms_version": "qa-1", "privacy_version": "qa-1"}
	reg["verification_token"] = issue(challengeA, "")
	expire()
	post(s.handleRegister, "", reg, 400)
	reg["verification_token"] = issue(challengeA, "")
	post(s.handleOTPVerify, "", challengeA, 400)
	proof := issue(challengeA, "")
	post(s.handleRegister, "", reg, 400)
	reg["verification_token"] = proof
	reg["phone"] = other
	post(s.handleRegister, "", reg, 400)
	reg["phone"] = phone
	a := post(s.handleRegister, "", reg, 201)["token"].(string)
	post(s.handleRegister, "", reg, 400)
	me := func(token string, want int) authBody {
		t.Helper()
		return authCall(t, s.handleAuthMe, "GET", token, nil, want)
	}
	profile := me(a, 200)["user"].(map[string]any)
	if profile["email_verified"] != false || profile["phone_verified"] != true || profile["terms_version"] != "qa-1" || profile["privacy_version"] != "qa-1" {
		t.Fatal("wrong initial profile")
	}
	reset := otp(email, "EMAIL", "RESET_PASSWORD")
	post(s.handleOTPSend, "", reset, 400)
	reg["phone"] = other
	reg["verification_token"] = issue(otp(other, "WHATSAPP", "REGISTER"), "")
	post(s.handleRegister, "", reg, 409)
	delete(reg, "email")
	b := post(s.handleRegister, "", reg, 201)["token"].(string)
	update := otp(email, "EMAIL", "UPDATE_CONTACT")
	update["code"] = post(s.handleOTPSend, a, update, 200)["simulated_code"]
	post(s.handleOTPVerify, b, update, 400)
	patch := authBody{"email": email, "verification_token": post(s.handleOTPVerify, a, update, 200)["verification_token"]}
	authCall(t, s.handleAuthMe, "PATCH", a, patch, 401)
	patch["current_password"] = "qa-only"
	authCall(t, s.handleAuthMe, "PATCH", b, patch, 400)
	authCall(t, s.handleAuthMe, "PATCH", a, patch, 200)
	if me(a, 200)["user"].(map[string]any)["email_verified"] != true {
		t.Fatal("email not verified")
	}
	login := authBody{"identifier": phone, "role": "DRIVER", "password": "qa-only"}
	post(s.handleLogin, "", login, 401)
	login["role"] = "CUSTOMER"
	second := post(s.handleLogin, "", login, 200)["token"].(string)
	reset["new_password"] = "qa-second"
	reset["verification_token"] = patch["verification_token"]
	post(s.handleResetPassword, "", reset, 400)
	reset["verification_token"] = issue(reset, "")
	post(s.handleResetPassword, "", reset, 200)
	post(s.handleResetPassword, "", reset, 400)
	me(a, 401)
	me(second, 401)
	me(b, 200)
	post(s.handleLogin, "", login, 401)
	login["password"] = "qa-second"
	fresh := post(s.handleLogin, "", login, 200)["token"].(string)
	me(fresh, 200)
	wa := otp(phone, "WHATSAPP", "RESET_PASSWORD")
	wa["verification_token"] = issue(wa, "")
	wa["new_password"] = "qa-third"
	post(s.handleResetPassword, "", wa, 200)
	me(fresh, 401)
	login["password"] = "qa-third"
	post(s.handleLogin, "", login, 200)

	newPhone := fmt.Sprintf("6283%09d", suffix)
	change := authBody{"phone": newPhone, "current_password": "wrong-password", "verification_token": issue(otp(newPhone, "WHATSAPP", "UPDATE_CONTACT"), b)}
	authCall(t, s.handleAuthMe, "PATCH", b, change, 401)
	change["current_password"] = "qa-only"
	authCall(t, s.handleAuthMe, "PATCH", b, change, 200)
	post(s.handleOTPSend, "", otp(other, "WHATSAPP", "RESET_PASSWORD"), 400)
	if me(b, 200)["user"].(map[string]any)["phone"] != newPhone {
		t.Fatal("number not changed")
	}
	concurrent := otp(newPhone, "WHATSAPP", "RESET_PASSWORD")
	concurrent["verification_token"] = issue(concurrent, "")
	concurrent["new_password"] = "concurrent-qa"
	data, err := json.Marshal(concurrent)
	if err != nil {
		t.Fatal(err)
	}
	statuses := make(chan int, 2)
	for i := 0; i < 2; i++ {
		go func() {
			rec := httptest.NewRecorder()
			s.handleResetPassword(rec, httptest.NewRequest("POST", "/", bytes.NewReader(data)))
			statuses <- rec.Code
		}()
	}
	first, last := <-statuses, <-statuses
	if !(first == 200 && last == 400 || first == 400 && last == 200) {
		t.Fatalf("concurrent reset: %d, %d", first, last)
	}
	me(b, 401)
	driverMail := "driver+" + newUUIDv4() + "@example.test"
	hash, err := auth.HashPassword("driver-qa")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(`INSERT INTO users(id,name,email,password_hash,role) VALUES (?,'QA Driver',?,?,'DRIVER')`, newUUIDv4(), driverMail, hash); err != nil {
		t.Fatal(err)
	}
	driver := authBody{"email": driverMail, "password": "driver-qa", "role": "CUSTOMER"}
	post(s.handleLogin, "", driver, 401)
	delete(driver, "role")
	post(s.handleLogin, "", driver, 200)
}
