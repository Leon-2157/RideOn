package main

import (
	"database/sql"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"rideon-api/internal/auth"
)

func TestTicketRequiresSession(t *testing.T) {
	s := &Server{}
	for _, method := range []string{"GET", "POST"} {
		w := httptest.NewRecorder()
		s.handleSupportTickets(w, httptest.NewRequest(method, "/v1/support-tickets", nil))
		if w.Code != 401 {
			t.Fatalf("%s: %d", method, w.Code)
		}
	}
}

func TestTicketTwoOwners(t *testing.T) {
	if os.Getenv("RIDEON_TICKET_QA") != "1" || os.Getenv("APP_ENV") != "qa" {
		t.Skip("requires isolated QA MySQL socket")
	}
	db, err := sql.Open("mysql", "root@unix(/var/run/mysqld/mysqld.sock)/rideon_db?parseTime=true")
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var offline bool
	if err := db.QueryRow(`SELECT @@skip_networking`).Scan(&offline); err != nil || !offline {
		t.Fatal("requires isolated socket")
	}
	s := &Server{db: db, jwtSecret: newUUIDv4()}
	account := func(role string) (string, string) {
		id := newUUIDv4()
		if _, err := db.Exec(`INSERT INTO users (id,name,role) VALUES (?, 'Ticket QA', ?)`, id, role); err != nil {
			t.Fatal(err)
		}
		token, err := auth.GenerateJWT(s.jwtSecret, 1, id, role, "ACTIVE", "", "Ticket QA")
		if err != nil {
			t.Fatal(err)
		}
		return id, token
	}
	a, ta := account("CUSTOMER")
	b, tb := account("CUSTOMER")
	admin, ts := account("ADMIN")
	call := func(token, path, body string, status int) map[string]any {
		t.Helper()
		method := "GET"
		if body != "" {
			method = "POST"
		}
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		var handler http.HandlerFunc = s.handleSupportTickets
		if strings.HasPrefix(path, "/v1/admin/") {
			handler = s.requireAdmin(s.handleAdminSupportTicketReply)
		}
		handler(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		var data map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &data); err != nil {
			t.Fatal(err)
		}
		return data
	}
	const path = "/v1/support-tickets"
	order := newUUIDv4()
	if _, err := db.Exec(`INSERT INTO orders (id, order_code, service_type, customer_id,
		pickup_address, pickup_lat, pickup_lng, dropoff_address, dropoff_lat, dropoff_lng)
		VALUES (?, ?, 'RIDE_MOTOR', ?, 'QA start', 0, 0, 'QA end', 0, 0)`,
		order, strings.ReplaceAll(order, "-", ""), a); err != nil {
		t.Fatal(err)
	}
	id := call(ta, path, `{"order_id":"`+order+`","user_id":"`+b+`","sender_contact":"fake@example.invalid","channel":"EMAIL","subject":"A","body":"private A"}`, 201)["id"].(string)
	other := call(tb, path, `{"subject":"B","body":"private B"}`, 201)["id"].(string)
	call(tb, path, `{"order_id":"`+order+`","subject":"B","body":"bad order"}`, 404)
	legacy := newUUIDv4()
	if _, err := db.Exec(`INSERT INTO support_tickets (id,user_id,sender_contact,subject,body) VALUES (?,?,'legacy@example.invalid','legacy','old')`, legacy, a); err != nil {
		t.Fatal(err)
	}
	replyPath := func(id string) string { return "/v1/admin/support-tickets/" + id + "/reply" }
	const reply = `{"reply":"only A","status":"RESOLVED"}`
	call(tb, replyPath(id), reply, 403)
	call(ts, replyPath(id), `{"reply":"test","status":"SENT"}`, 400)
	call(ts, replyPath(legacy), reply, 404)
	call(ts, replyPath(newUUIDv4()), reply, 404)
	result := call(ts, replyPath(id), reply, 200)
	if result["delivery_status"] != "SAVED_IN_APP" || result["email_provider"] != nil {
		t.Fatal(result)
	}
	var by string
	if err := db.QueryRow(`SELECT replied_by FROM support_tickets WHERE id=?`, id).Scan(&by); err != nil || by != admin {
		t.Fatalf("wrong admin: %v", err)
	}
	check := func(token, owner, ticket, status, text string) {
		t.Helper()
		rows := call(token, path+"?user_id="+a, "", 200)["support_tickets"].([]any)
		if len(rows) != 1 {
			t.Fatalf("unexpected ticket count: %d", len(rows))
		}
		row := rows[0].(map[string]any)
		if row["user_id"] != owner || row["id"] != ticket || row["channel"] != "IN_APP" || row["sender_contact"] != "" || row["admin_reply"] != text || row["status"] != status {
			t.Fatal(row)
		}
	}
	check(ta, a, id, "RESOLVED", "only A")
	check(tb, b, other, "OPEN", "")
	seen := 0
	for _, item := range call(ts, path, "", 200)["support_tickets"].([]any) {
		row := item.(map[string]any)
		if row["id"] == id || row["id"] == other {
			if row["can_reply"] != true {
				t.Fatal(row)
			}
			seen++
		}
	}
	if seen != 2 {
		t.Fatal("admin missing tickets")
	}
}
