package main

import (
	"strings"
	"testing"
)

func TestStage4OrderRatings(t *testing.T) {
	secret := newUUIDv4()
	a, b := stage3PromoAPI(t, secret), stage3PromoAPI(t, secret)
	driver, driverToken, _, _, store, _ := c10Partners(a)
	buyer, token := promoActor(a, "CUSTOMER")
	otherID, other := promoActor(a, "CUSTOMER")
	makeOrder := func(service, status, paid string, total int, d, st any) string {
		t.Helper()
		id := c10Order(a, buyer, service, status, "CASH", paid, total)
		a.exec(`UPDATE orders SET driver_id=?,store_id=? WHERE id=?`, d, st, id)
		return id
	}
	food := func() string { return makeOrder("FLEX_FOOD", "COMPLETED", "PAID", 12000, driver, store) }
	rating := func(q *orderQA, actor, id string, body any) qaResult { return q.call(actor, "/"+id+"/rating", body) }
	read := func(id string) map[string]any { return c10Result(t, a.call(token, "/"+id, nil), 200) }
	checkAverages := func(d, st string) {
		t.Helper()
		promoCheck(t, a.db, `SELECT (SELECT rating_avg FROM drivers WHERE id=?)=CAST(? AS DECIMAL(3,2))
			AND (SELECT rating_avg FROM stores WHERE id=?)=CAST(? AS DECIMAL(3,2))`, driver, d, store, st)
	}
	assertScores := func(out map[string]any, driverScore, storeScore any, source string) {
		t.Helper()
		if out["rating_driver_score"] != driverScore || out["rating_store_score"] != storeScore || out["rating_source"] != source ||
			out["can_rate"] != false || out["can_rate_driver"] != false || out["can_rate_store"] != false {
			t.Fatal(out)
		}
	}

	legacy := food()
	legacyRating := newUUIDv4()
	a.exec(`INSERT INTO ratings(id,order_id,customer_id,driver_id,store_id,driver_score,store_score,comment)
		VALUES(?,?,?,?,?,5,5,'legacy score')`, legacyRating, legacy, buyer, driver, store)
	ensureOrderQASchema(t, a.db)
	assertScores(read(legacy), float64(5), float64(5), "LEGACY")
	active := makeOrder("RIDE_MOTOR", "DRIVER_ASSIGNED", "UNPAID", 12000, driver, nil)
	if score := read(active)["driver_rating"]; score != nil {
		t.Fatal("driver without verified reviews has a rating", score)
	}
	old := c10Result(t, rating(a, token, legacy, map[string]int{"driver_score": 3}), 409)
	if old["id"] != legacyRating {
		t.Fatal(old)
	}
	assertScores(old, float64(5), float64(5), "LEGACY")
	promoCheck(t, a.db, `SELECT driver_score=5 AND store_score=5 AND comment='legacy score' AND verified_at IS NULL FROM ratings WHERE id=?`, legacyRating)

	first := food()
	before := read(first)
	if before["can_rate"] != true || before["can_rate_driver"] != true || before["can_rate_store"] != true ||
		before["rating_driver_score"] != nil || before["rating_store_score"] != nil || before["rating_source"] != nil {
		t.Fatal(before)
	}
	for _, invalid := range []map[string]any{
		{}, {"driver_score": nil, "store_score": nil}, {"comment": "no score"},
		{"driver_score": 4, "store_score": 0}, {"driver_score": 6, "store_score": 4}, {"driver_score": 4.5},
	} {
		c10Result(t, rating(a, token, first, invalid), 400)
	}
	body := map[string]any{"driver_score": 4, "store_score": 2, "comment": "chosen"}
	c10Result(t, rating(a, "", first, body), 401)
	c10Result(t, rating(a, driverToken, first, body), 403)
	c10Result(t, rating(a, other, first, body), 404)
	c10Result(t, rating(a, token, newUUIDv4(), body), 404)
	c10Result(t, rating(a, token, first, map[string]any{"customer_id": otherID, "driver_score": 4}), 403)
	for _, id := range []string{
		makeOrder("FLEX_FOOD", "CANCELLED", "PAID", 12000, driver, store),
		makeOrder("FLEX_FOOD", "DELIVERED", "PAID", 12000, driver, store),
		makeOrder("FLEX_FOOD", "COMPLETED", "UNPAID", 12000, driver, store),
		makeOrder("FLEX_FOOD", "COMPLETED", "REFUNDED", 12000, driver, store),
		makeOrder("FLEX_FOOD", "COMPLETED", "PAID", 0, driver, store),
		makeOrder("FLEX_FOOD", "COMPLETED", "PAID", 12000, nil, nil),
	} {
		c10Result(t, rating(a, token, id, body), 409)
		if got := read(id); got["can_rate"] != false || got["rating_driver_score"] != nil || got["rating_store_score"] != nil {
			t.Fatal(got)
		}
	}
	promoCheck(t, a.db, `SELECT COUNT(*)=1 FROM ratings WHERE customer_id=?`, buyer)
	checkAverages("5.00", "5.00")

	x, y := raceOrders(func() qaResult { return rating(a, token, first, body) }, func() qaResult { return rating(b, token, first, body) })
	duplicate, created := c10Result(t, x, 200), c10Result(t, y, 201)
	if duplicate["id"] != created["id"] || duplicate["idempotent"] != true {
		t.Fatal(x, y)
	}
	assertScores(duplicate, float64(4), float64(2), "VERIFIED")
	assertScores(read(first), float64(4), float64(2), "VERIFIED")
	out := c10Result(t, rating(a, token, first, map[string]int{"driver_score": 1}), 409)
	assertScores(out, float64(4), float64(2), "VERIFIED")
	promoCheck(t, a.db, `SELECT COUNT(*)=1 AND MIN(verified_at) IS NOT NULL FROM ratings WHERE order_id=?`, first)
	checkAverages("4.00", "2.00")
	if score := read(active)["driver_rating"]; score != float64(4) {
		t.Fatal("active order driver rating must follow verified reviews only", score)
	}

	second, third := food(), food()
	x, y = raceOrders(
		func() qaResult { return rating(a, token, second, map[string]int{"driver_score": 2, "store_score": 4}) },
		func() qaResult { return rating(b, token, third, map[string]int{"driver_score": 3, "store_score": 5}) },
	)
	c10Result(t, x, 201)
	c10Result(t, y, 201)
	checkAverages("3.00", "3.67")

	// A known zero-due checkout can be rated; a store on a non-Food order cannot.
	zero := makeOrder("RIDE_MOTOR", "COMPLETED", "UNPAID", 0, driver, store)
	a.exec(`UPDATE orders SET discount_amount=10000,idempotency_key=? WHERE id=?`, newUUIDv4(), zero)
	if d := read(zero); d["payment_outcome"] != "ZERO_DUE" || d["can_rate_driver"] != true || d["can_rate_store"] != false {
		t.Fatal(d)
	}
	c10Result(t, rating(a, token, zero, map[string]int{"store_score": 5}), 409)
	five := c10Result(t, rating(a, token, zero, map[string]any{"driver_score": 5, "store_score": nil}), 201)
	assertScores(five, float64(5), nil, "VERIFIED")
	promoCheck(t, a.db, `SELECT driver_score=5 AND store_score IS NULL AND store_id IS NULL FROM ratings WHERE order_id=?`, zero)
	checkAverages("3.50", "3.67")

	storeOnly := makeOrder("FLEX_FOOD", "COMPLETED", "PAID", 12000, nil, store)
	if d := read(storeOnly); d["can_rate_driver"] != false || d["can_rate_store"] != true {
		t.Fatal(d)
	}
	c10Result(t, rating(a, token, storeOnly, body), 409)
	assertScores(c10Result(t, rating(a, token, storeOnly, map[string]int{"store_score": 1}), 201), nil, float64(1), "VERIFIED")
	checkAverages("3.50", "3.00")

	last := food()
	trigger := "c10_rate_" + strings.ReplaceAll(last, "-", "")
	a.exec(`CREATE TRIGGER ` + trigger + ` BEFORE UPDATE ON stores FOR EACH ROW BEGIN IF NEW.id='` + store + `' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='C10 QA rollback'; END IF; END`)
	t.Cleanup(func() { a.exec(`DROP TRIGGER IF EXISTS ` + trigger) })
	c10Result(t, rating(a, token, last, map[string]int{"driver_score": 1, "store_score": 1}), 503)
	checkAverages("3.50", "3.00")
	promoCheck(t, a.db, `SELECT COUNT(*)=0 FROM ratings WHERE order_id=?`, last)
	a.exec(`DROP TRIGGER ` + trigger)
	x, y = raceOrders(
		func() qaResult {
			return rating(a, token, last, map[string]any{"driver_score": 1, "store_score": 1, "comment": "A"})
		},
		func() qaResult {
			return rating(b, token, last, map[string]any{"driver_score": 1, "store_score": 1, "comment": "B"})
		},
	)
	winner, conflict := c10Result(t, x, 201), c10Result(t, y, 409)
	if winner["id"] != conflict["id"] || winner["rating_comment"] != conflict["rating_comment"] {
		t.Fatal(x, y)
	}
	checkAverages("3.00", "2.60")
	promoCheck(t, a.db, `SELECT COUNT(*)=7 AND COUNT(verified_at)=6 FROM ratings WHERE customer_id=?`, buyer)
	assertScores(read(legacy), float64(5), float64(5), "LEGACY")

	listed := false
	for _, raw := range c10Result(t, a.call(token, "?history=true", nil), 200)["orders"].([]any) {
		row := raw.(map[string]any)
		if row["id"] == first {
			listed = true
			assertScores(row, float64(4), float64(2), "VERIFIED")
		}
	}
	if !listed {
		t.Fatal("first rating missing from history")
	}
}
