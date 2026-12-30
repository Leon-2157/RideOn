package main

import (
	"bytes"
	"context"
	"database/sql"
	"database/sql/driver"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"rideon-api/internal/auth"
)

type stubQueryRule struct {
	match   string
	columns []string
	rows    [][]driver.Value
}

type stubSQLState struct {
	execErr  error
	mu       sync.Mutex
	queries  []stubQueryRule
	queried  []string
	executed []string
	args     [][]driver.Value
}

type stubConn struct {
	state *stubSQLState
}

func (c *stubConn) Prepare(query string) (driver.Stmt, error) { return nil, nil }
func (c *stubConn) Close() error                              { return nil }
func (c *stubConn) Begin() (driver.Tx, error)                 { return &stubTx{}, nil }

func (c *stubConn) ExecContext(_ context.Context, query string, args []driver.NamedValue) (driver.Result, error) {
	c.state.mu.Lock()
	defer c.state.mu.Unlock()
	c.state.executed = append(c.state.executed, query)
	if c.state.execErr != nil {
		return nil, c.state.execErr
	}
	vals := make([]driver.Value, len(args))
	for i, a := range args {
		vals[i] = a.Value
	}
	c.state.args = append(c.state.args, vals)
	return driver.RowsAffected(1), nil
}

func (c *stubConn) QueryContext(_ context.Context, query string, _ []driver.NamedValue) (driver.Rows, error) {
	c.state.mu.Lock()
	defer c.state.mu.Unlock()
	c.state.queried = append(c.state.queried, query)
	for _, rule := range c.state.queries {
		if strings.Contains(query, rule.match) {
			return &stubRows{columns: rule.columns, rows: rule.rows}, nil
		}
	}
	return &stubRows{columns: []string{"col"}, rows: nil}, nil
}

type stubTx struct{}

func (t *stubTx) Commit() error   { return nil }
func (t *stubTx) Rollback() error { return nil }

type stubRows struct {
	columns []string
	rows    [][]driver.Value
	idx     int
}

func (r *stubRows) Columns() []string { return r.columns }
func (r *stubRows) Close() error      { return nil }
func (r *stubRows) Next(dest []driver.Value) error {
	if r.idx >= len(r.rows) {
		return io.EOF
	}
	copy(dest, r.rows[r.idx])
	r.idx++
	return nil
}

var (
	stubRegOnce sync.Once
	activeStub  *stubSQLState
)

type dispatchDriver struct{}

func (d *dispatchDriver) Open(name string) (driver.Conn, error) {
	return &stubConn{state: activeStub}, nil
}

func openStubDB(t *testing.T, queries []stubQueryRule) (*sql.DB, *stubSQLState) {
	t.Helper()
	stubRegOnce.Do(func() {
		sql.Register("rideon_stub", &dispatchDriver{})
	})
	state := &stubSQLState{queries: queries}
	activeStub = state
	db, err := sql.Open("rideon_stub", "stub")
	if err != nil {
		t.Fatalf("open stub db: %v", err)
	}
	t.Cleanup(func() { _ = db.Close() })
	return db, state
}

func TestHandleInternalQRISPaidTransitionsOrderAndTopup(t *testing.T) {
	// 1. Unauthorized secret -> 401
	sUnauth := &Server{paygWebhookSecret: "secret-123"}
	reqUnauth := httptest.NewRequest(http.MethodPost, "/v1/internal/qris-paid", strings.NewReader(`{"order_id":"ord-1"}`))
	recUnauth := httptest.NewRecorder()
	sUnauth.handleInternalQRISPaid(recUnauth, reqUnauth)
	if recUnauth.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 for missing secret, got %d", recUnauth.Code)
	}

	// 2. FLEX_FOOD CREATED -> WAITING_STORE_CONFIRM
	foodDB, foodState := openStubDB(t, []stubQueryRule{
		{
			match:   "FROM orders WHERE id = ?",
			columns: []string{"order_code", "service_type", "customer_id", "store_id", "vehicle_type", "status", "pickup_address", "dropoff_address", "talangan_est_amount", "total_customer_pay"},
			rows: [][]driver.Value{
				{"ORD-FOOD1", "FLEX_FOOD", "cust-1", "store-1", "MOTOR", "CREATED", "Jl A", "Jl B", int64(0), int64(28000)},
			},
		},
		{
			match:   "SELECT user_id FROM stores",
			columns: []string{"user_id"},
			rows:    [][]driver.Value{{"store-owner-1"}},
		},
	})
	sFood := &Server{db: foodDB, paygWebhookSecret: "secret-123", offerSeconds: 16}
	bodyFood := bytes.NewBufferString(`{"order_id":"ord-food-1","reference_id":"QRIS-1","purpose":"ORDER_PAYMENT"}`)
	reqFood := httptest.NewRequest(http.MethodPost, "/v1/internal/qris-paid", bodyFood)
	reqFood.Header.Set("X-PayG-Secret", "secret-123")
	recFood := httptest.NewRecorder()
	sFood.handleInternalQRISPaid(recFood, reqFood)
	if recFood.Code != http.StatusOK {
		t.Fatalf("FLEX_FOOD qris-paid status = %d: %s", recFood.Code, recFood.Body.String())
	}
	var respFood map[string]any
	if err := json.Unmarshal(recFood.Body.Bytes(), &respFood); err != nil {
		t.Fatalf("decode response: %v", err)
	}
	if respFood["status"] != "WAITING_STORE_CONFIRM" {
		t.Fatalf("FLEX_FOOD status = %v, want WAITING_STORE_CONFIRM", respFood["status"])
	}
	if len(foodState.executed) == 0 || !strings.Contains(foodState.executed[0], "WAITING_STORE_CONFIRM") {
		t.Fatalf("expected UPDATE to WAITING_STORE_CONFIRM, got %v", foodState.executed)
	}

	// 3. RIDE_MOTOR CREATED -> SEARCHING_DRIVER
	rideDB, rideState := openStubDB(t, []stubQueryRule{
		{
			match:   "FROM orders WHERE id = ?",
			columns: []string{"order_code", "service_type", "customer_id", "store_id", "vehicle_type", "status", "pickup_address", "dropoff_address", "talangan_est_amount", "total_customer_pay"},
			rows: [][]driver.Value{
				{"ORD-RIDE1", "RIDE_MOTOR", "cust-1", nil, "MOTOR", "CREATED", "Unimal", "Blang Pulo", int64(0), int64(10000)},
			},
		},
		{
			match:   "FROM drivers d",
			columns: []string{"id", "cash_float_amount", "balance"},
			rows:    [][]driver.Value{{"drv-1", int64(150000), int64(0)}},
		},
		{
			match:   "SELECT user_id FROM drivers",
			columns: []string{"user_id"},
			rows:    [][]driver.Value{{"drv-user-1"}},
		},
	})
	sRide := &Server{db: rideDB, paygWebhookSecret: "secret-123", offerSeconds: 16}
	bodyRide := bytes.NewBufferString(`{"order_id":"ord-ride-1","reference_id":"QRIS-2","purpose":"ORDER_PAYMENT"}`)
	reqRide := httptest.NewRequest(http.MethodPost, "/v1/internal/qris-paid", bodyRide)
	reqRide.Header.Set("X-PayG-Secret", "secret-123")
	recRide := httptest.NewRecorder()
	sRide.handleInternalQRISPaid(recRide, reqRide)
	if recRide.Code != http.StatusOK {
		t.Fatalf("RIDE_MOTOR qris-paid status = %d: %s", recRide.Code, recRide.Body.String())
	}
	var respRide map[string]any
	if err := json.Unmarshal(recRide.Body.Bytes(), &respRide); err != nil {
		t.Fatalf("decode ride response: %v", err)
	}
	if respRide["status"] != "SEARCHING_DRIVER" {
		t.Fatalf("RIDE_MOTOR status = %v, want SEARCHING_DRIVER", respRide["status"])
	}
	if len(rideState.executed) == 0 || !strings.Contains(rideState.executed[0], "SEARCHING_DRIVER") {
		t.Fatalf("expected UPDATE to SEARCHING_DRIVER, got %v", rideState.executed)
	}

	// 4. FLEX_FOOD already WAITING_STORE_CONFIRM with just_confirmed=true -> 200 OK & notifies store
	jcDB, jcState := openStubDB(t, []stubQueryRule{
		{
			match:   "FROM orders WHERE id = ?",
			columns: []string{"order_code", "service_type", "customer_id", "store_id", "vehicle_type", "status", "pickup_address", "dropoff_address", "talangan_est_amount", "total_customer_pay"},
			rows: [][]driver.Value{
				{"ORD-FOOD2", "FLEX_FOOD", "cust-1", "store-2", "MOTOR", "WAITING_STORE_CONFIRM", "Jl A", "Jl B", int64(0), int64(32000)},
			},
		},
		{
			match:   "SELECT user_id FROM stores",
			columns: []string{"user_id"},
			rows:    [][]driver.Value{{"store-owner-2"}},
		},
	})
	sJC := &Server{db: jcDB, paygWebhookSecret: "secret-123", offerSeconds: 16}
	bodyJC := bytes.NewBufferString(`{"order_id":"ord-food-2","reference_id":"QRIS-JC","purpose":"ORDER_PAYMENT","just_confirmed":true}`)
	reqJC := httptest.NewRequest(http.MethodPost, "/v1/internal/qris-paid", bodyJC)
	reqJC.Header.Set("X-PayG-Secret", "secret-123")
	recJC := httptest.NewRecorder()
	sJC.handleInternalQRISPaid(recJC, reqJC)
	if recJC.Code != http.StatusOK {
		t.Fatalf("FLEX_FOOD just_confirmed status = %d: %s", recJC.Code, recJC.Body.String())
	}
	foundStoreLookup := false
	for _, q := range jcState.queried {
		if strings.Contains(q, "SELECT user_id FROM stores") {
			foundStoreLookup = true
			break
		}
	}
	if !foundStoreLookup {
		t.Fatalf("expected store owner lookup for just_confirmed=true, got queried: %v", jcState.queried)
	}

	// 5. DRIVER_TOPUP -> 200 OK
	topupDB, _ := openStubDB(t, []stubQueryRule{
		{
			match:   "FROM drivers d",
			columns: []string{"id", "user_id", "balance"},
			rows:    [][]driver.Value{{"drv-1", "drv-user-1", int64(50000)}},
		},
	})
	sTopup := &Server{db: topupDB, paygWebhookSecret: "secret-123"}
	bodyTopup := bytes.NewBufferString(`{"purpose":"DRIVER_TOPUP","user_id":"drv-user-1","reference_id":"QRIS-TOPUP-1","amount":50000,"wallet_balance_after":50000}`)
	reqTopup := httptest.NewRequest(http.MethodPost, "/v1/internal/qris-paid", bodyTopup)
	reqTopup.Header.Set("X-PayG-Secret", "secret-123")
	recTopup := httptest.NewRecorder()
	sTopup.handleInternalQRISPaid(recTopup, reqTopup)
	if recTopup.Code != http.StatusOK {
		t.Fatalf("DRIVER_TOPUP qris-paid status = %d: %s", recTopup.Code, recTopup.Body.String())
	}
}

func TestPatchAuthMeUpdatesFCMToken(t *testing.T) {
	secret := "test-rideon-jwt-secret-32-characters"
	tok, err := auth.GenerateJWT(secret, 24, "user-123", "CUSTOMER", "ACTIVE", "cust@rideon.my.id", "Cut Meutia")
	if err != nil {
		t.Fatalf("generate jwt: %v", err)
	}

	db, state := openStubDB(t, []stubQueryRule{
		{
			match:   "SELECT email, phone, name, role, status, avatar_url FROM users",
			columns: []string{"email", "phone", "name", "role", "status", "avatar_url"},
			rows:    [][]driver.Value{{"cust@rideon.my.id", "6285260000101", "Cut Meutia", "CUSTOMER", "ACTIVE", ""}},
		},
	})
	s := &Server{db: db, jwtSecret: secret}

	req := httptest.NewRequest(http.MethodPatch, "/v1/auth/me", strings.NewReader(`{"fcm_token":"fcm-device-token-abc"}`))
	req.Header.Set("Authorization", "Bearer "+tok)
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()

	s.handleAuthMe(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("PATCH /v1/auth/me status = %d: %s", rec.Code, rec.Body.String())
	}
	if len(state.executed) == 0 || !strings.Contains(state.executed[0], "fcm_token = ?") {
		t.Fatalf("expected UPDATE users SET fcm_token = ?, got %v", state.executed)
	}
	if len(state.args) == 0 || state.args[0][0] != "fcm-device-token-abc" || state.args[0][1] != "user-123" {
		t.Fatalf("unexpected SQL args for fcm_token update: %v", state.args)
	}
}

func TestOrderParticipantsAllowsOnlyParticipantsOrAdmin(t *testing.T) {
	p := &orderParticipants{
		OrderCode:      "ORD-1",
		CustomerUserID: "cust-1",
		DriverUserID:   "drv-1",
		StoreUserID:    "str-1",
	}
	if !p.allowsUser("cust-1", "CUSTOMER") {
		t.Fatal("expected customer participant to be allowed")
	}
	if !p.allowsUser("drv-1", "DRIVER") {
		t.Fatal("expected driver participant to be allowed")
	}
	if !p.allowsUser("str-1", "STORE") {
		t.Fatal("expected store participant to be allowed")
	}
	if !p.allowsUser("admin-9", "ADMIN") {
		t.Fatal("expected admin to be allowed")
	}
	if p.allowsUser("other-user", "CUSTOMER") {
		t.Fatal("expected unrelated user to be denied")
	}
}

func TestOrderCallRingRoutesStoreToDriverAndCustomerToDriver(t *testing.T) {
	secret := "test-rideon-jwt-secret-32-characters"
	db, _ := openStubDB(t, []stubQueryRule{
		{
			match:   "SELECT o.order_code, o.customer_id, d.user_id, st.user_id, o.service_type",
			columns: []string{"order_code", "customer_id", "driver_user_id", "store_user_id", "service_type"},
			rows:    [][]driver.Value{{"FD-8821", "cust-u-1", "drv-u-1", "store-u-1", "FLEX_FOOD"}},
		},
		{
			match:   "SELECT COALESCE(store_name, '') FROM stores",
			columns: []string{"store_name"},
			rows:    [][]driver.Value{{"Warung Taufiq"}},
		},
	})
	s := &Server{db: db, jwtSecret: secret}

	// 1. STORE calls DRIVER
	storeTok, err := auth.GenerateJWT(secret, 24, "store-u-1", "STORE", "ACTIVE", "toko@rideon.my.id", "Taufiq")
	if err != nil {
		t.Fatalf("generate store jwt: %v", err)
	}
	reqStore := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-food-1/call-ring", strings.NewReader(`{"action":"RING","target_role":"DRIVER"}`))
	reqStore.Header.Set("Authorization", "Bearer "+storeTok)
	recStore := httptest.NewRecorder()
	s.handleOrderSubtree(recStore, reqStore)
	if recStore.Code != http.StatusOK {
		t.Fatalf("STORE call-ring status = %d: %s", recStore.Code, recStore.Body.String())
	}
	var storeResp map[string]any
	if err := json.Unmarshal(recStore.Body.Bytes(), &storeResp); err != nil {
		t.Fatalf("decode store call-ring resp: %v", err)
	}
	if storeResp["target_user_id"] != "drv-u-1" || storeResp["caller_role"] != "STORE" {
		t.Fatalf("unexpected STORE call-ring routing: %v", storeResp)
	}

	// 2. CUSTOMER calls DRIVER (must remain intact)
	custTok, err := auth.GenerateJWT(secret, 24, "cust-u-1", "CUSTOMER", "ACTIVE", "cust@rideon.my.id", "Siti")
	if err != nil {
		t.Fatalf("generate customer jwt: %v", err)
	}
	reqCust := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-food-1/call-ring", strings.NewReader(`{"action":"RING"}`))
	reqCust.Header.Set("Authorization", "Bearer "+custTok)
	recCust := httptest.NewRecorder()
	s.handleOrderSubtree(recCust, reqCust)
	if recCust.Code != http.StatusOK {
		t.Fatalf("CUSTOMER call-ring status = %d: %s", recCust.Code, recCust.Body.String())
	}
	var custResp map[string]any
	_ = json.Unmarshal(recCust.Body.Bytes(), &custResp)
	if custResp["target_user_id"] != "drv-u-1" || custResp["caller_role"] != "CUSTOMER" {
		t.Fatalf("unexpected CUSTOMER call-ring routing: %v", custResp)
	}

	// 3. DRIVER calls CUSTOMER
	drvTok, err := auth.GenerateJWT(secret, 24, "drv-u-1", "DRIVER", "ACTIVE", "drv@rideon.my.id", "Joni")
	if err != nil {
		t.Fatalf("generate driver jwt: %v", err)
	}
	reqDrv := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-food-1/call-ring", strings.NewReader(`{"action":"RING"}`))
	reqDrv.Header.Set("Authorization", "Bearer "+drvTok)
	recDrv := httptest.NewRecorder()
	s.handleOrderSubtree(recDrv, reqDrv)
	if recDrv.Code != http.StatusOK {
		t.Fatalf("DRIVER call-ring status = %d: %s", recDrv.Code, recDrv.Body.String())
	}
	var drvResp map[string]any
	_ = json.Unmarshal(recDrv.Body.Bytes(), &drvResp)
	if drvResp["target_user_id"] != "cust-u-1" || drvResp["caller_role"] != "DRIVER" {
		t.Fatalf("unexpected DRIVER call-ring routing: %v", drvResp)
	}
}
