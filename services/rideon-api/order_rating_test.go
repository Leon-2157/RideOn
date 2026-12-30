package main

import (
	"database/sql/driver"
	"encoding/json"
	"net/http/httptest"
	"rideon-api/internal/auth"
	"strings"
	"testing"
	"time"

	"github.com/go-sql-driver/mysql"
)

func TestOrderRatingCannotOverwrite(t *testing.T) {
	db, state := openStubDB(t, []stubQueryRule{{
		match:   "SELECT customer_id, driver_id, store_id FROM orders",
		columns: []string{"customer_id", "driver_id", "store_id"},
		rows:    [][]driver.Value{{"customer", "driver", "store"}},
	}})
	s := &Server{db: db}
	for _, want := range []int{201, 409} {
		if want == 409 {
			state.execErr = &mysql.MySQLError{Number: 1062}
		}
		req := httptest.NewRequest("POST", "/", strings.NewReader(`{"driver_score":4,"store_score":3}`))
		w := httptest.NewRecorder()
		n := len(state.executed)
		s.handleOrderRating(w, req, "order")
		if w.Code != want || len(state.executed) <= n || strings.Contains(strings.ToUpper(state.executed[n]), "DUPLICATE KEY UPDATE") {
			t.Fatalf("expected %d, got %d %s: %v", want, w.Code, w.Body.String(), state.executed)
		}
		if want == 409 && len(state.executed) != n+1 {
			t.Fatal("duplicate must not update averages")
		}
	}
}

func TestOrderRatingInHistoryAndDetail(t *testing.T) {
	const secret = "test-order-rating"
	token, err := auth.GenerateJWT(secret, 1, "c", "CUSTOMER", "ACTIVE", "", "")
	if err != nil {
		t.Fatal(err)
	}
	for _, detail := range []bool{false, true} {
		row := []driver.Value{"id", "code", "FLEX_FOOD", "c", "name", "", "driver", "name"}
		if detail {
			row = append(row, "", "", "", "", 4.9, "store", "name")
		} else {
			row = append(row, "u", "", "store", "name", "address")
		}
		row = append(row, "MOTOR", "COMPLETED", "CASH", "PAID", "pickup", 1.0, 2.0, "dest", 3.0, 4.0, 1.5, 5, 8000, 25000, 0, 0, 0, 0, 400, 1250, 33000)
		if detail {
			row = append(row, "", "", "", "", nil, nil, 0)
		} else {
			row = append(row, "", nil, nil, nil, 0, time.Now())
		}
		row = append(row, 3, 4)
		db, _ := openStubDB(t, []stubQueryRule{{match: "LEFT JOIN ratings rt ON rt.order_id = o.id", columns: make([]string, len(row)), rows: [][]driver.Value{row}}})
		s := &Server{db: db, jwtSecret: secret}
		req := httptest.NewRequest("GET", "/v1/orders", nil)
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		if detail {
			s.handleGetOrderDetail(w, req, "id", "")
		} else {
			s.handleListOrders(w, req)
		}
		var data struct {
			Order  map[string]any
			Orders []map[string]any
		}
		if err := json.Unmarshal(w.Body.Bytes(), &data); err != nil {
			t.Fatal(err)
		}
		order := data.Order
		if !detail && len(data.Orders) == 1 {
			order = data.Orders[0]
		}
		if w.Code != 200 || order["rating_driver_score"] != float64(3) || order["rating_store_score"] != float64(4) {
			t.Fatalf("detail=%v: %s", detail, w.Body.String())
		}
	}
}
