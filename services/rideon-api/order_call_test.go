package main

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"encoding/json"
	"fmt"
	"io"
	"net/http/httptest"
	"rideon-api/internal/auth"
	"strings"
	"testing"
	"time"
)

// The connector has no socket and implements no writes. Only the order/actor
// lookup and customer session lookup can be exercised by these handler tests.
type callTestConnector struct{ row []driver.Value }
type callTestConn struct{ source *callTestConnector }
type callTestTx struct{}
type callTestRows struct{ row []driver.Value }

func (c *callTestConnector) Driver() driver.Driver { return nil }
func (c *callTestConnector) Connect(context.Context) (driver.Conn, error) {
	return callTestConn{c}, nil
}
func (c callTestConn) Prepare(string) (driver.Stmt, error) { return nil, fmt.Errorf("unexpected SQL") }
func (c callTestConn) Close() error                        { return nil }
func (c callTestConn) Begin() (driver.Tx, error)           { return callTestTx{}, nil }
func (callTestTx) Commit() error {
	return fmt.Errorf("call signaling must not commit a DB transaction")
}
func (callTestTx) Rollback() error        { return nil }
func (r *callTestRows) Close() error      { return nil }
func (r *callTestRows) Columns() []string { return make([]string, len(r.row)) }
func (r *callTestRows) Next(dest []driver.Value) error {
	if r.row == nil {
		return io.EOF
	}
	copy(dest, r.row)
	r.row = nil
	return nil
}

func (c callTestConn) QueryContext(_ context.Context, query string, args []driver.NamedValue) (driver.Rows, error) {
	if strings.HasPrefix(query, "SELECT session_version FROM users") && len(args) == 1 {
		if args[0].Value == "owner" || args[0].Value == "other-owner" {
			return &callTestRows{row: []driver.Value{int64(1)}}, nil
		}
		return &callTestRows{row: nil}, nil
	}
	if strings.Contains(query, "JOIN drivers d ON d.id=o.driver_id") && strings.HasSuffix(query, "FOR UPDATE") && len(args) == 1 {
		return &callTestRows{row: append([]driver.Value(nil), c.source.row...)}, nil
	}
	return nil, fmt.Errorf("unexpected SQL")
}

func TestOrderCallRESTTwoRoles(t *testing.T) {
	t.Setenv("APP_ENV", "qa")
	t.Setenv("RIDEON_C09_CALL_QA", "1")
	for i, service := range []string{"FLEX_FOOD", "RIDE_MOTOR", "RIDE_MOBIL", "FLEX_SEND"} {
		t.Run(service, func(t *testing.T) {
			orderID := "call-test-" + service
			t.Cleanup(func() { qaOrderCalls.drop(orderID) })
			source := &callTestConnector{row: []driver.Value{orderID, "owner", "assigned-profile", "assigned-user",
				int64(100), int64(1), int64(1), "DRIVER_ASSIGNED", service, "CUSTOMER", "ACTIVE", "DRIVER", "ACTIVE"}}
			db := sql.OpenDB(source)
			t.Cleanup(func() { db.Close() })
			s := &Server{db: db, jwtSecret: newUUIDv4()}
			token := func(id, role string, version int64) string {
				t.Helper()
				value, err := auth.GenerateSessionJWT(s.jwtSecret, 1, id, role, "ACTIVE", "", "QA", version)
				if err != nil {
					t.Fatal(err)
				}
				return value
			}
			owner, driver := token("owner", "CUSTOMER", 1), token("assigned-user", "DRIVER", 1)
			call := func(method, bearer, id, body string, want int) *orderCallView {
				t.Helper()
				path := "/v1/orders/" + orderID + "/call"
				if id != "" {
					path += "?call_id=" + id
				}
				r := httptest.NewRequest(method, path, strings.NewReader(body))
				if bearer != "" {
					r.Header.Set("Authorization", "Bearer "+bearer)
				}
				w := httptest.NewRecorder()
				s.handleOrderSubtree(w, r)
				if w.Code != want || w.Header().Get("Cache-Control") != "no-store" {
					t.Fatalf("%s call API: got %d, want %d: %s", method, w.Code, want, w.Body.String())
				}
				var result struct{ Call *orderCallView }
				if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil {
					t.Fatal(err)
				}
				return result.Call
			}
			command := func(bearer, action, id string, want int) *orderCallView {
				t.Helper()
				body, err := json.Marshal(orderCallRequest{Action: action, ID: id, Description: fakeCallDescription(action)})
				if err != nil {
					t.Fatal(err)
				}
				return call("POST", bearer, "", string(body), want)
			}
			call("GET", "", "", "", 401)
			call("GET", token("owner", "CUSTOMER", 0), "", "", 401)
			for _, bearer := range []string{token("other-owner", "CUSTOMER", 1), token("other-user", "DRIVER", 1), token("assigned-profile", "DRIVER", 1), token("assigned-user", "DRIVER", 0), token("owner", "ADMIN", 1)} {
				call("GET", bearer, "", "", 403)
			}
			call("POST", owner, "", `{"action":"start","caller_role":"DRIVER"}`, 400)
			caller, callee, role := owner, driver, "CUSTOMER"
			if i%2 != 0 {
				caller, callee, role = driver, owner, "DRIVER"
			}
			if got := call("GET", callee, "", "", 200); got != nil {
				t.Fatal("unexpected ring")
			}
			first := command(caller, "start", "", 200)
			if first.Status != "PREPARING" || first.Caller != role || !callAttemptID.MatchString(first.ID) {
				t.Fatal("invalid initial attempt")
			}
			command(callee, "start", "", 409)
			command(callee, "offer", first.ID, 409)
			command(caller, "offer", first.ID, 200)
			if got := call("GET", caller, "", "", 200); got != nil {
				t.Fatal("caller received its own ring")
			}
			ring := call("GET", callee, "", "", 200)
			if ring == nil || ring.Status != "RINGING" || ring.ID != first.ID || ring.Description != nil {
				t.Fatal("invalid ring or leaked SDP")
			}
			command(caller, "reject", first.ID, 409)
			command(callee, "reject", first.ID, 200)
			if got := command(caller, "end", first.ID, 200); got.Status != "REJECTED" || got.Description != nil {
				t.Fatal("terminal reason was overwritten")
			}
			second := command(callee, "start", "", 200)
			if second.ID == first.ID {
				t.Fatal("attempt ID reused")
			}
			command(callee, "offer", second.ID, 200)
			command(caller, "accept", first.ID, 409)
			command(caller, "end", first.ID, 409)
			call("GET", caller, first.ID, "", 409)
			accept := command(caller, "accept", second.ID, 200)
			if accept.Status != "ANSWERING" || accept.Description == nil || accept.Description.Type != "offer" {
				t.Fatal("no offer for accepted attempt")
			}
			command(caller, "accept", second.ID, 409)
			command(callee, "answer", second.ID, 409)
			if got := command(caller, "answer", second.ID, 200); got.Status != "ANSWERED" || got.Description != nil {
				t.Fatal("answer was treated as connected or echoed")
			}
			answered := call("GET", callee, second.ID, "", 200)
			if answered.Description == nil || answered.Description.Type != "answer" {
				t.Fatal("missing counterparty answer")
			}
			source.row[7] = "IN_TRANSIT"
			call("GET", driver, second.ID, "", 200)
			source.row[2], source.row[3], source.row[4] = "new-profile", "new-user", int64(101)
			call("GET", driver, second.ID, "", 403)
			call("GET", owner, second.ID, "", 409)
			newDriver := token("new-user", "DRIVER", 1)
			third := command(newDriver, "start", "", 200)
			source.row[7] = "COMPLETED"
			call("GET", owner, third.ID, "", 403)
			command(newDriver, "end", third.ID, 403)
			command(owner, "start", "", 403)
		})
	}
}

func fakeCallDescription(action string) *orderCallDescription {
	if action != "offer" && action != "answer" {
		return nil
	}
	return &orderCallDescription{Type: action, SDP: "v=0\r\nm=audio synthetic-qa"}
}

func TestOrderCallGate(t *testing.T) {
	for _, env := range []string{"production", "development", "qa"} {
		t.Setenv("APP_ENV", env)
		flag := "1"
		if env == "qa" {
			flag = "0"
		}
		t.Setenv("RIDEON_C09_CALL_QA", flag)
		w := httptest.NewRecorder()
		(&Server{}).handleOrderSubtree(w, httptest.NewRequest("GET", "/v1/orders/qa/call", nil))
		if w.Code != 404 || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("signaling available outside enabled QA")
		}
	}
}

func TestOrderCallExpiresAndRemainsBounded(t *testing.T) {
	now := time.Now()
	st := &orderCallStore{entries: make(map[string]*orderCallAttempt), clock: func() time.Time { return now }}
	advance := func(amount time.Duration) { st.mu.Lock(); now = now.Add(amount); st.mu.Unlock() }
	t.Cleanup(func() {
		for key := range st.entries {
			st.drop(key)
		}
	})
	pair := orderCallPair{orderID: "qa"}
	attempt, _ := st.apply(pair, "CUSTOMER", orderCallRequest{Action: "start"})
	st.apply(pair, "CUSTOMER", orderCallRequest{Action: "offer", ID: attempt.ID, Description: fakeCallDescription("offer")})
	advance(callRingTTL)
	if got, _ := st.apply(pair, "DRIVER", orderCallRequest{}); got != nil {
		t.Fatal("stale ring visible")
	}
	if got, _ := st.apply(pair, "DRIVER", orderCallRequest{ID: attempt.ID}); got.Status != "EXPIRED" || got.Description != nil {
		t.Fatal("expired attempt still usable")
	}
	if _, code := st.apply(pair, "DRIVER", orderCallRequest{Action: "accept", ID: attempt.ID}); code != 409 {
		t.Fatal("expired accept succeeded")
	}
	advance(callTerminalTTL)
	if _, code := st.apply(pair, "DRIVER", orderCallRequest{ID: attempt.ID}); code != 409 {
		t.Fatal("tombstone persisted")
	}
	for i := range maxOrderCalls {
		if _, code := st.apply(orderCallPair{orderID: fmt.Sprintf("qa-%d", i)}, "CUSTOMER", orderCallRequest{Action: "start"}); code != 200 {
			t.Fatal("capacity exhausted early")
		}
	}
	if _, code := st.apply(pair, "CUSTOMER", orderCallRequest{Action: "start"}); code != 503 {
		t.Fatal("store exceeded bound")
	}
}
