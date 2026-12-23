package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"

	"rideon-api/internal/auth"
)

func TestCustomerPushEnvelope(t *testing.T) {
	id := newUUIDv4()
	title, body, data := customerOrderPushEnvelope(id)
	if title != "RideOn" || body != "Buka RideOn untuk melihat pembaruan." ||
		!reflect.DeepEqual(data, map[string]string{"type": "order_update", "order_id": id}) {
		t.Fatal("customer envelope must use fixed OS text and an opaque route only")
	}
	if _, _, data := customerOrderPushEnvelope("../../profile"); data != nil {
		t.Fatal("invalid order id was accepted")
	}
}

func TestCustomerPushDeviceMySQL(t *testing.T) {
	// This fixture starts a new MariaDB in t.TempDir with --no-defaults and
	// --skip-networking; it has no DSN or existing database fallback.
	db := startPrivateMediaTestDB(t)
	for i := 0; i < 2; i++ {
		if err := ensureCustomerPushSchema(db); err != nil {
			t.Fatal("apply push migration", err)
		}
	}
	var isolated bool
	if err := db.QueryRow(`SELECT @@skip_networking`).Scan(&isolated); err != nil || !isolated {
		t.Fatal("requires disposable skip-networking database", err)
	}
	s := &Server{db: db, jwtSecret: newUUIDv4()}
	var (
		a, b           = newUUIDv4(), newUUIDv4()
		orderA, orderB = newUUIDv4(), newUUIDv4()
		key            = strings.Repeat("a", 64)
		otherKey       = strings.Repeat("b", 64)
		unknownKey     = strings.Repeat("c", 64)
	)
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(query, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec(`INSERT INTO users(id,name,role,status,fcm_token) VALUES (?, 'QA A','CUSTOMER','ACTIVE','legacy-unused'), (?, 'QA B','CUSTOMER','ACTIVE',NULL)`, a, b)
	for order, owner := range map[string]string{orderA: a, orderB: b} {
		exec(`INSERT INTO orders(id,order_code,service_type,customer_id,pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng)
			VALUES (?,?,'RIDE_MOTOR',?,'QA',5,97,'QA',5.1,97)`, order, order[:24], owner)
	}
	jwt := func(owner, role string, version int64) string {
		t.Helper()
		bearer, err := auth.GenerateSessionJWT(s.jwtSecret, 1, owner, role, "ACTIVE", "", "QA", version)
		if err != nil {
			t.Fatal(err)
		}
		return bearer
	}
	bearerA, bearerB := jwt(a, "CUSTOMER", 0), jwt(b, "CUSTOMER", 0)
	mux := http.NewServeMux()
	mux.HandleFunc("/v1/auth/push-device", s.handleCustomerPushDevice)
	mux.HandleFunc("/v1/auth/push-device/revoke", s.handleCustomerPushRevoke)
	call := func(method, path, bearer string, body customerPushRequest, want int) {
		t.Helper()
		data, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(method, "/v1/auth/push-device"+path, strings.NewReader(string(data)))
		if bearer != "" {
			req.Header.Set("Authorization", "Bearer "+bearer)
		}
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		if res.Code != want {
			t.Fatalf("%s /push-device%s = %d, want %d: %s", method, path, res.Code, want, res.Body.String())
		}
	}
	provision := func(key, bearer string, want int) {
		t.Helper()
		call("POST", "", bearer, customerPushRequest{DeviceKey: key}, want)
	}
	put := func(key, bearer string, rev int64, token string, want int) {
		t.Helper()
		call("PUT", "", bearer, customerPushRequest{DeviceKey: key, Revision: rev, Token: token}, want)
	}
	revoke := func(key string, rev int64) {
		t.Helper()
		call("POST", "/revoke", "", customerPushRequest{DeviceKey: key, Revision: rev}, 204)
	}
	tokens := func(orderID string, want ...string) {
		t.Helper()
		got, err := s.customerOrderPushTokens(context.Background(), orderID)
		if err != nil || !reflect.DeepEqual(got, want) {
			t.Fatalf("incorrect device selection, got %d tokens; want %d: %v", len(got), len(want), err)
		}
	}

	tokens(orderA) // Legacy users.fcm_token is never a customer destination.
	provision(key, "", 401)
	provision(key, jwt(a, "DRIVER", 0), 403)
	provision(key, jwt(a, "CUSTOMER", 1), 401)
	put(key, bearerA, 1, "initial", 404)
	revoke(unknownKey, 900)
	provision(unknownKey, bearerA, 204)
	put(unknownKey, bearerA, 1, "first-on-new-device", 204) // Anonymous revoke did not allocate a row.
	revoke(unknownKey, 2)

	provision(key, bearerA, 204)
	put(key, bearerA, 1, "initial", 204)
	put(key, bearerA, 1, "initial", 204) // Exact retry after a lost response.
	put(key, bearerA, 1, "different", 409)
	put(key, bearerA, 2, "rotated", 204)
	put(key, bearerA, 1, "initial", 409)
	tokens(orderA, "rotated")
	tokens(orderB)

	provision(otherKey, bearerB, 204)
	put(otherKey, bearerB, 1, "rotated", 409) // Unique across installations, no takeover.
	revoke(otherKey, 2)
	put(otherKey, bearerB, 1, "late-first-put", 409) // Fenced even before the first bind.
	put(key, bearerB, 4, "rotated", 204)             // The same installation can switch owners.
	put(key, bearerA, 2, "rotated", 409)
	revoke(key, 3) // Old logout arrives after B's PUT; it cannot unlink B.
	tokens(orderA)
	tokens(orderB, "rotated")
	revoke(key, 5)
	revoke(key, 5)
	put(key, bearerB, 4, "rotated", 409)
	put(key, bearerB, 5, "rotated", 409)
	tokens(orderB)

	put(key, bearerB, 6, "rotated", 204)
	exec(`UPDATE customer_push_devices SET session_expires_at=UNIX_TIMESTAMP()-1 WHERE owner_id=?`, b)
	tokens(orderB)
	put(key, bearerB, 7, "rotated", 204)
	exec(`UPDATE users SET session_version=1 WHERE id=?`, b)
	tokens(orderB)
	put(key, bearerB, 8, "rotated", 401)
	put(key, jwt(b, "CUSTOMER", 1), 8, "rotated", 204)
	exec(`UPDATE users SET status='SUSPENDED' WHERE id=?`, b)
	tokens(orderB)
}
