package main

import (
	"database/sql"
	"net/http/httptest"
	"net/url"
	"rideon-api/internal/auth"
	"strings"
	"testing"
	"time"
)

func TestOrderHistoryCursor(t *testing.T) {
	f, err := parseOrderHistoryFilter(url.Values{"scope": {"active"}, "service": {"flex_ride"}}, "owner")
	if err != nil || f.limit != 20 || f.scope != "ACTIVE" || f.service != "FLEX_RIDE" {
		t.Fatal(f, err)
	}
	created := time.Date(2026, 12, 18, 1, 2, 3, 123456000, time.FixedZone("WIB", 7*3600))
	cursor, err := f.cursor(orderView{id: "qa-last-order", created: created})
	if err != nil {
		t.Fatal(err)
	}
	f, err = parseOrderHistoryFilter(url.Values{"scope": {"ACTIVE"}, "service": {"FLEX_RIDE"}, "limit": {"1"}, "cursor": {cursor}}, "owner")
	if err != nil || !f.before.Created.Equal(created) || f.before.ID != "qa-last-order" {
		t.Fatal(f, err)
	}
	query, args := f.query()
	if !strings.Contains(query, "ORDER BY o.created_at DESC, o.id DESC LIMIT ?") ||
		!strings.Contains(query, "o.created_at = ? AND o.id < ?") ||
		!strings.Contains(query, "o."+activeOrderSQL) ||
		!strings.Contains(query, "o.service_type IN ('RIDE_MOTOR','RIDE_MOBIL')") ||
		len(args) != 5 || args[0] != "owner" || args[1] != "2026-12-18 01:02:03.123456" || args[1] != args[2] || args[3] != "qa-last-order" || args[4] != 2 {
		t.Fatalf("invalid keyset query: %s, %v", query, args)
	}
	for _, bad := range []url.Values{
		{"scope": {"REVIEW"}}, {"service": {"RIDE_MOTOR"}}, {"limit": {"0"}}, {"limit": {"101"}}, {"limit": {"abc"}}, {"limit": {""}},
		{"cursor": {"garbage"}}, {"cursor": {strings.Repeat("a", 1025)}},
		{"scope": {"HISTORY"}, "service": {"FLEX_RIDE"}, "cursor": {cursor}},
		{"scope": {"ACTIVE"}, "service": {"FLEX_FOOD"}, "cursor": {cursor}},
	} {
		if _, err := parseOrderHistoryFilter(bad, "owner"); err == nil {
			t.Errorf("accepted invalid query %v", bad)
		}
	}
	if _, err := parseOrderHistoryFilter(url.Values{"scope": {"ACTIVE"}, "service": {"FLEX_RIDE"}, "cursor": {cursor}}, "other"); err == nil {
		t.Fatal("accepted a cursor from another customer")
	}
}

func TestOrderHistoryUnavailable(t *testing.T) {
	w := httptest.NewRecorder()
	(&Server{}).handleOrders(w, httptest.NewRequest("GET", "/v1/orders?history=true", nil))
	if w.Code != 503 || strings.Contains(w.Body.String(), `"orders"`) || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatalf("database failure must not look like empty history: %d %s", w.Code, w.Body.String())
	}
}

func TestOrderHistorySessionStorageUnavailable(t *testing.T) {
	// Close a lazy handle before making the request; no MySQL connection is opened.
	db, err := sql.Open("mysql", "")
	if err != nil {
		t.Fatal(err)
	}
	if err := db.Close(); err != nil {
		t.Fatal(err)
	}
	s := &Server{db: db, jwtSecret: newUUIDv4()}
	token, err := auth.GenerateJWT(s.jwtSecret, 1, "owner", "CUSTOMER", "ACTIVE", "", "QA")
	if err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequest("GET", "/v1/orders?history=true", nil)
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	s.handleOrders(w, r)
	if w.Code != 503 || strings.Contains(w.Body.String(), `"orders"`) {
		t.Fatalf("session storage failure looks like logout or empty history: %d %s", w.Code, w.Body.String())
	}
}

func TestOrderReceiptUnknownAndZero(t *testing.T) {
	o := orderView{service: "FLEX_SEND", status: "COMPLETED", paid: "PAID", rateable: true, driver: "new-driver",
		driverName: "Current name", driverPlate: "Current plate", storeName: "Current store", estimate: 15000,
		snapshotDriver: sql.NullString{String: "old-driver", Valid: true}, snapshotName: sql.NullString{String: "Old name", Valid: true}}
	view := o.fields("CUSTOMER", true)
	if view["driver_name"] != "" || view["driver_vehicle_plate"] != "" || view["store_name"] != "" ||
		view["talangan_actual_amount"] != nil || view["parking_fee"] != nil || view["actual_reported"] != false ||
		view["rating_driver_score"] != nil || view["rating_store_score"] != nil || view["rating_source"] != nil ||
		view["can_rate_driver"] != true || view["can_rate_store"] != false || view["completed_at"] != nil {
		t.Fatal(view)
	}
	o.driver = "old-driver"
	o.shopping.status = sql.NullString{String: "CONFIRMED", Valid: true}
	view = o.fields("CUSTOMER", true)
	if view["driver_name"] != "Old name" || view["talangan_actual_amount"] != int64(0) || view["parking_fee"] != int64(0) || view["actual_reported"] != true {
		t.Fatal(view)
	}
	o.rating = orderRating{id: sql.NullString{String: "old-review", Valid: true}, driver: sql.NullInt64{Int64: 5, Valid: true}}
	view = o.fields("CUSTOMER", true)
	if view["rating_driver_score"] != int64(5) || view["rating_store_score"] != nil || view["rating_source"] != "LEGACY" || view["can_rate"] != false {
		t.Fatal(view)
	}
}

func TestOrderReceiptRefundStates(t *testing.T) {
	for _, tc := range []struct {
		status, paid string
		zeroDue      bool
		evidenceRank int64
		want         any
	}{
		{"CREATED", "PENDING", false, 0, nil},
		{"CREATED", "PAID", false, 0, nil},
		{"CANCELLED", "UNPAID", false, 0, nil},
		{"CANCELLED", "PAID", false, 0, "UNKNOWN"},
		{"CANCELLED", "PAID", true, 0, nil},
		{"CANCELLED", "REFUNDED", false, 0, "UNKNOWN"},
		{"CANCELLED", "PAID", false, 1, "SUCCESS_SIMULATED"},
		{"CANCELLED", "PAID", false, 2, "REVIEW"},
		{"CANCELLED", "PAID", false, 3, "UNKNOWN"},
		{"CANCELLED", "PAID", false, 4, "PROCESSING"},
	} {
		o := orderView{status: tc.status, paid: tc.paid, zeroDue: tc.zeroDue, refundRank: sql.NullInt64{Int64: tc.evidenceRank, Valid: tc.evidenceRank != 0}}
		if got := o.refundStatus(); got != tc.want {
			t.Errorf("refund %+v: got %v", tc, got)
		}
	}
}
