package main

import (
	"context"
	"database/sql"
	"database/sql/driver"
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
	mu       sync.Mutex
	queries  []stubQueryRule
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

func TestLegacyQRISCallbackCannotWriteFinance(t *testing.T) {
	for _, mode := range []string{"qa", "production"} {
		t.Run(mode, func(t *testing.T) {
			t.Setenv("APP_ENV", mode)
			t.Setenv("RIDEON_STAGE3_QA", "0")
			db, state := openStubDB(t, nil)
			s := &Server{db: db, paygWebhookSecret: newUUIDv4()}
			for _, tc := range []struct {
				body string
				want int
			}{
				{`{"order_id":"ord-1","purpose":"ORDER_PAYMENT","amount":10000}`, 409},
				{`{"user_id":"driver-1","purpose":"DRIVER_TOPUP","amount":10000}`, 200},
			} {
				r := httptest.NewRequest("POST", "/v1/internal/qris-paid", strings.NewReader(tc.body))
				r.Header.Set("X-PayG-Secret", s.paygWebhookSecret)
				w := httptest.NewRecorder()
				s.routes().ServeHTTP(w, r)
				if w.Code != tc.want || len(state.executed) != 0 {
					t.Fatalf("callback status %d (want %d), writes: %v", w.Code, tc.want, state.executed)
				}
			}
		})
	}
}

func TestPatchAuthMeUpdatesFCMToken(t *testing.T) {
	secret := "test-rideon-jwt-secret-32-characters"
	tok, err := auth.GenerateJWT(secret, 24, "user-123", "CUSTOMER", "ACTIVE", "cust@rideons.app", "Cut Meutia")
	if err != nil {
		t.Fatalf("generate jwt: %v", err)
	}

	db, state := openStubDB(t, []stubQueryRule{
		{match: "SELECT session_version FROM users", columns: []string{"session_version"}, rows: [][]driver.Value{{int64(0)}}},
		{match: "FOR UPDATE", columns: []string{"password", "email", "phone", "email_verified", "phone_verified"}, rows: [][]driver.Value{{"", "cust@example.test", "6285260000101", false, false}}},
		{match: "SELECT email, phone, password_hash", columns: []string{"email", "phone", "password_hash", "name", "role", "status", "avatar_url", "email_verified", "phone_verified", "terms", "privacy"},
			rows: [][]driver.Value{{"cust@example.test", "6285260000101", nil, "Test Customer", "CUSTOMER", "ACTIVE", "", false, false, nil, nil}}},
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

func TestLegacyWalletWritersFailClosedInQA(t *testing.T) {
	t.Setenv("APP_ENV", "qa")
	db, state := openStubDB(t, []stubQueryRule{
		{match: "SELECT EXISTS(SELECT 1 FROM users", columns: []string{"active"}, rows: [][]driver.Value{{true}}},
	})
	s := &Server{db: db, jwtSecret: newUUIDv4()}
	routes := s.routes()
	for _, path := range []string{"/v1/withdrawals", "/v1/admin/withdrawals/synthetic/approve", "/v1/admin/talangan-claims/synthetic/reimburse"} {
		r := httptest.NewRequest("POST", path, strings.NewReader(`{}`))
		token, err := auth.GenerateJWT(s.jwtSecret, 1, "synthetic-user", "ADMIN", "ACTIVE", "", "QA")
		if err != nil {
			t.Fatal(err)
		}
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		routes.ServeHTTP(w, r)
		if w.Code != 503 || len(state.executed) != 0 {
			t.Fatalf("%s: HTTP %d, writes %v", path, w.Code, state.executed)
		}
	}
}
