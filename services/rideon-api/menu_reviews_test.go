package main

import (
	"database/sql/driver"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestMenuReviews(t *testing.T) {
	db, state := openStubDB(t, []stubQueryRule{
		{match: "AVG(r.store_score)", columns: []string{"avg", "total"}, rows: [][]driver.Value{{4.5, int64(2)}}},
		{match: "SELECT r.store_score, r.public_food_review", columns: []string{"score", "comment"}, rows: [][]driver.Value{{int64(4), "Enak"}}},
	})
	s := &Server{db: db}
	for _, tc := range []struct {
		method, path string
		want         int
	}{
		{"GET", "/v1/menus/reviews", 400},
		{"POST", "/v1/menus/reviews?menu_id=m", 405},
		{"GET", "/v1/menus/reviews?menu_id=m", 200},
	} {
		w := httptest.NewRecorder()
		s.handleMenuReviews(w, httptest.NewRequest(tc.method, tc.path, nil))
		if w.Code != tc.want {
			t.Fatal(w.Code, w.Body.String())
		}
		if tc.want == 200 {
			for _, word := range []string{`"average":4.5`, `"count":2`, `"comment":"Enak"`, `"score":4`} {
				if !strings.Contains(w.Body.String(), word) {
					t.Fatal(w.Body.String())
				}
			}
		}
	}
	for _, q := range state.queried {
		if strings.Contains(q, "r.comment") || !strings.Contains(q, "oi.menu_id = m.id") || !strings.Contains(q, "m.store_id = r.store_id") {
			t.Fatal(q)
		}
	}
}

func TestPublicFoodReviewSeparateFromPrivateComment(t *testing.T) {
	db, state := openStubDB(t, []stubQueryRule{{
		match:   "SELECT customer_id, driver_id, store_id FROM orders",
		columns: []string{"customer_id", "driver_id", "store_id"},
		rows:    [][]driver.Value{{"c", "d", "s"}},
	}})
	s := &Server{db: db}
	send := func(comment string, want int) {
		req := httptest.NewRequest("POST", "/", strings.NewReader(`{"store_score":4,"driver_score":5,"comment":"private","public_food_review":"`+comment+`"}`))
		rec := httptest.NewRecorder()
		s.handleOrderRating(rec, req, "o")
		if rec.Code != want {
			t.Fatalf("got %d: %s", rec.Code, rec.Body.String())
		}
	}
	send(strings.Repeat("x", 301), 400)
	if len(state.executed) != 0 {
		t.Fatal("invalid review saved")
	}
	send("  Enak  ", 201)
	if len(state.args) == 0 || len(state.args[0]) != 9 || state.args[0][7] != "private" || state.args[0][8] != "Enak" {
		t.Fatalf("wrong review arguments: %v", state.args)
	}
}
