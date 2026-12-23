package main

import (
	"context"
	"database/sql"
	"errors"
	"math"
	"os"
	"strings"
	"testing"
)

func TestOrderPromoAmount(t *testing.T) {
	for _, tc := range []struct {
		gross            int64
		kind             string
		value, cap, want int64
	}{
		{199, "PERCENTAGE", 33, 0, 65}, {199, "PERCENTAGE", 99, 100, 100},
		{math.MaxInt64, "PERCENTAGE", 100, 0, math.MaxInt64},
		{math.MaxInt64, "PERCENTAGE", 99, 0, 9131138316486228048},
		{99, "FIXED", math.MaxInt64, 0, 99}, {999, "FIXED", 100, 80, 80},
		{99, "PERCENTAGE", 101, 0, 0}, {100, "UNKNOWN", 2, 0, 0},
		{100, "FIXED", -1, 0, 0}, {100, "FIXED", 1, -1, 0},
	} {
		if got := promoAmount(tc.gross, tc.kind, tc.value, tc.cap); got != tc.want {
			t.Errorf("promoAmount(%+v) = %d", tc, got)
		}
	}
}

// One database session per synthetic API instance so pricing can be shadowed
// by a TEMPORARY table. Two instances can still genuinely contend on InnoDB.
func stage3PromoAPI(t *testing.T, secret string) *orderQA {
	t.Helper()
	database := os.Getenv("RIDEON_STAGE3_DB")
	if database == "" {
		t.Skip("requires explicit Stage 3 MySQL QA database")
	}
	if os.Getenv("APP_ENV") != "qa" || (database != "rideon_stage3_fresh" && database != "rideon_stage3_upgrade") {
		t.Fatal("refusing non-stage3 database or environment")
	}
	db, err := sql.Open("mysql", "root@unix(/var/run/mysqld/mysqld.sock)/"+database+"?parseTime=true&timeout=5s&readTimeout=20s&writeTimeout=10s")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Close() })
	db.SetMaxOpenConns(1)
	var ok bool
	err = db.QueryRow(`SELECT DATABASE()=? AND @@skip_networking=1 AND EXISTS(SELECT 1 FROM stage3_qa_marker WHERE BINARY marker='synthetic-stage3-541aa8f')`, database).Scan(&ok)
	if err != nil || !ok {
		t.Fatalf("stage3 safety check failed: %v", err)
	}
	ensureOrderQASchema(t, db)
	q := &orderQA{&Server{db: db, jwtSecret: secret, offerSeconds: 120}, t}
	q.exec(`CREATE TEMPORARY TABLE pricing_rules AS SELECT 'RIDE_MOTOR' service_type,8000 base_fare,2 base_distance_km,0 per_km_fare,8000 min_fare,0 extra_stop_fee,5 driver_commission_pct,5 store_commission_pct,2000 platform_fee_fixed,1 is_active UNION ALL SELECT 'FLEX_FOOD',8000,2,0,8000,0,5,5,2000,1`)
	return q
}

func promoFixture(q *orderQA, quota int) (string, string) {
	id := newUUIDv4()
	code := strings.ToUpper(id)
	q.exec(`INSERT INTO promotions(id,code,title,discount_value,quota) VALUES(?,?,'Stage3 QA',500,?)`, id, code, quota)
	q.t.Cleanup(func() { q.exec(`DELETE FROM promotions WHERE id=?`, id) })
	return id, code
}

func promoActor(q *orderQA, role string) (string, string) {
	id, token := q.user(role)
	q.t.Cleanup(func() {
		q.exec(`DELETE r FROM order_promo_reservations r JOIN orders o ON o.id=r.order_id WHERE o.customer_id=?`, id)
		q.exec(`DELETE FROM orders WHERE customer_id=?`, id)
		q.exec(`DELETE FROM users WHERE id=?`, id)
	})
	return id, token
}

func promoCheck(t *testing.T, db *sql.DB, sql string, args ...any) {
	t.Helper()
	var ok bool
	if err := db.QueryRow(sql, args...).Scan(&ok); err != nil || !ok {
		t.Fatalf("assertion failed: %s: %v", sql, err)
	}
}

func TestStage3PromoPeriodAndScope(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	id, code := promoFixture(q, 0)
	q.exec(`SET timestamp=1800000000`)
	q.exec(`UPDATE promotions SET start_at=NOW(),end_at=NOW(),min_order_amount=101,discount_type='PERCENTAGE',discount_value=100,service_type='FLEX_FOOD',store_id='stage3-shop' WHERE id=?`, id)
	quote := func(gross int64, svc, shop string, want int64) {
		t.Helper()
		got, err := quoteOrderPromo(context.Background(), q.db, " "+strings.ToLower(code)+" ", gross, svc, shop)
		var rejected promoConflict
		if got.discount != want || (want == 0 && !errors.As(err, &rejected)) || (want > 0 && err != nil) {
			t.Fatalf("quote %+v %v; want %d", got, err, want)
		}
	}
	quote(101, "FLEX_FOOD", "stage3-shop", 101)
	quote(100, "FLEX_FOOD", "stage3-shop", 0)
	quote(101, "FLEX_FOOD", "other", 0)
	quote(101, "FLEX_SEND", "stage3-shop", 0)
	q.exec(`SET timestamp=1799999999`)
	quote(101, "FLEX_FOOD", "stage3-shop", 0)
	q.exec(`SET timestamp=1800000001`)
	quote(101, "FLEX_FOOD", "stage3-shop", 0)
	q.exec(`UPDATE promotions SET end_at=NULL,service_type='FLEX_RIDE',store_id=NULL,max_discount_amount=50,used_count=2 WHERE id=?`, id)
	quote(101, "RIDE_MOBIL", "", 50)
	quote(101, "FLEX_SEND", "", 0)
	q.exec(`UPDATE promotions SET quota=2 WHERE id=?`, id)
	quote(101, "RIDE_MOTOR", "", 0)
	q.exec(`UPDATE promotions SET quota=0,is_active=0 WHERE id=?`, id)
	quote(101, "RIDE_MOTOR", "", 0)
	promoCheck(t, q.db, `SELECT used_count=2 FROM promotions WHERE id=?`, id)
}

func TestStage3PromoLastSlot(t *testing.T) {
	secret := newUUIDv4()
	a, b := stage3PromoAPI(t, secret), stage3PromoAPI(t, secret)
	promo, code := promoFixture(a, 2)
	// One historical use has no ledger row and must survive every transition.
	a.exec(`UPDATE promotions SET used_count=1 WHERE id=?`, promo)
	_, ta := promoActor(a, "CUSTOMER")
	_, tb := promoActor(b, "CUSTOMER")
	body := rideRequest()
	body["promo_code"], body["expected_total"] = code, 9500
	postA := func() qaResult { return a.fixtureOrder(ta, body) }
	postB := func() qaResult { return b.fixtureOrder(tb, body) }
	x, y := raceOrders(postA, postB)
	if x.code != 201 || y.code != 409 {
		t.Fatal(x, y)
	}
	order := x.m["id"].(string)
	winner := ta
	if x.m["customer_id"] != nil && postA().code != 200 {
		winner = tb
	}
	assertState := func(state string, count int) {
		t.Helper()
		promoCheck(t, a.db, `SELECT r.state=? AND p.used_count=? AND r.discount_amount=500 AND r.discount_amount=o.discount_amount FROM order_promo_reservations r JOIN promotions p ON p.id=r.promotion_id JOIN orders o ON o.id=r.order_id WHERE r.order_id=? AND p.id=?`, state, count, order, promo)
	}
	// Replay through a separate API instance with the same JWT secret.
	if r := b.call(winner, "", body); r.code != 200 || r.m["id"] != order {
		t.Fatal(r)
	}
	assertState("RESERVED", 2)
	cancel := func(q *orderQA) qaResult {
		return q.call(winner, "/"+order+"/status", map[string]string{"status": "CANCELLED"})
	}
	x, y = raceOrders(func() qaResult { return cancel(a) }, func() qaResult { return cancel(b) })
	if x.code != 200 || y.code != 200 {
		t.Fatal(x, y)
	}
	assertState("RELEASED", 1)
	// Exercise the real driver transition twice without touching settlement.
	du, driver := promoActor(a, "DRIVER")
	d := newUUIDv4()
	a.exec(`INSERT INTO drivers(id,user_id,vehicle_brand,vehicle_plate) VALUES(?,?,'QA',?)`, d, du, d[:16])
	body["idempotency_key"] = newUUIDv4()
	r := a.fixtureOrder(winner, body)
	if r.code != 201 {
		t.Fatal(r)
	}
	order = r.m["id"].(string)
	a.exec(`UPDATE orders SET driver_id=?,status='DRIVER_AT_PICKUP' WHERE id=?`, d, order)
	for range 2 {
		if r := a.call(driver, "/"+order+"/status", map[string]string{"status": "IN_TRANSIT"}); r.code != 200 {
			t.Fatal(r)
		}
	}
	assertState("CONSUMED", 2)
}

func TestStage3PromoRejection(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	pid, code := promoFixture(q, 1)
	shop, storeToken := promoActor(q, "STORE")
	store, menu := newUUIDv4(), newUUIDv4()
	q.exec(`INSERT INTO stores(id,user_id,store_name,address,lat,lng,open_time,close_time) VALUES(?,?,'QA Store','QA A',5.1,97.1,'00:00','00:00')`, store, shop)
	q.exec(`INSERT INTO store_menus(id,store_id,name,price,stock) VALUES(?,?,'QA',1000,1)`, menu, store)
	buyer, token := promoActor(q, "CUSTOMER")
	body := rideRequest()
	body["items_subtotal"], body["service_type"], body["store_id"] = 1000, "FLEX_FOOD", store
	body["items"] = []any{map[string]any{"menu_id": menu, "item_name": "QA", "unit_price": 1000, "qty": 1}}
	body["expected_total"], body["promo_code"] = 11000, "UNKNOWN-"+code
	post := func() qaResult { return q.fixtureOrder(token, body) }
	if r := post(); r.code != 409 {
		t.Fatal("explicit invalid promo silently ignored", r)
	}
	body["promo_code"] = code
	if r := post(); r.code != 409 {
		t.Fatal("stale total accepted", r)
	}
	promoCheck(t, q.db, `SELECT stock=1 FROM store_menus WHERE id=?`, menu)
	promoCheck(t, q.db, `SELECT COUNT(*)=0 FROM orders WHERE customer_id=?`, buyer)
	promoCheck(t, q.db, `SELECT used_count=0 FROM promotions WHERE id=?`, pid)
	q.exec(`UPDATE promotions SET discount_type='PERCENTAGE',discount_value=100 WHERE id=?`, pid)
	body["expected_total"], body["payment_method"] = 0, "QRIS"
	r := post()
	if r.code != 201 || r.m["total_customer_pay"] != float64(0) || r.m["qris"] != nil || r.m["payment_status"] != "PAID" {
		t.Fatal(r)
	}
	order := r.m["id"].(string)
	reject := func() {
		t.Helper()
		if r := q.call(storeToken, "/"+order+"/store-reject", map[string]string{}); r.code != 200 {
			t.Fatal(r)
		}
	}
	reject()
	reject()
	promoCheck(t, q.db, `SELECT state='RELEASED' FROM order_promo_reservations WHERE order_id=?`, order)
	promoCheck(t, q.db, `SELECT used_count=0 FROM promotions WHERE id=?`, pid)
	q.exec(`UPDATE promotions SET discount_value=50 WHERE id=?`, pid)
	body["expected_total"], body["payment_method"], body["idempotency_key"] = 5500, "CASH", newUUIDv4()
	r = post()
	if r.code != 201 {
		t.Fatal(r)
	}
	order = r.m["id"].(string)
	// Synthetic payment only; past offer deadline alone is not a cancellation.
	q.exec(`UPDATE orders SET payment_method='QRIS',payment_status='PAID',offer_expires_at=NOW()-INTERVAL 1 SECOND WHERE id=?`, order)
	if r := q.call(token, "/"+order+"/status", map[string]string{"status": "CANCELLED"}); r.code != 409 {
		t.Fatal(r)
	}
	promoCheck(t, q.db, `SELECT state='RESERVED' FROM order_promo_reservations WHERE order_id=?`, order)
	reject()
	reject()
	promoCheck(t, q.db, `SELECT state='REVIEW' AND o.payment_status='PAID' AND o.status='CANCELLED' FROM order_promo_reservations r JOIN orders o ON o.id=r.order_id WHERE r.order_id=?`, order)
	promoCheck(t, q.db, `SELECT used_count=1 FROM promotions WHERE id=?`, pid)
	promoCheck(t, q.db, `SELECT stock=1 FROM store_menus WHERE id=?`, menu)
}

func TestStage3PromoLegacyAndRollback(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	pid, code := promoFixture(q, 0)
	owner, token := promoActor(q, "CUSTOMER")
	order := newUUIDv4()
	q.exec(`UPDATE promotions SET used_count=3 WHERE id=?`, pid)
	q.exec(`INSERT INTO orders(id,order_code,customer_id,idempotency_key,service_type,promo_code,discount_amount,total_customer_pay,pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng) VALUES(?,?,?,?,'RIDE_MOTOR',?,500,9500,'QA',5,97,'QA',5.1,97)`, order, order[:20], owner, newUUIDv4(), code)
	if err := ensureOrderPromoSchema(q.db); err != nil {
		t.Fatal(err)
	}
	if r := q.call(token, "/"+order+"/status", map[string]string{"status": "CANCELLED"}); r.code != 200 {
		t.Fatal(r)
	}
	promoCheck(t, q.db, `SELECT COUNT(*)=0 FROM order_promo_reservations WHERE order_id=?`, order)
	promoCheck(t, q.db, `SELECT used_count=3 FROM promotions WHERE id=?`, pid)
	promoCheck(t, q.db, `SELECT discount_amount=500 AND total_customer_pay=9500 AND promo_code=? FROM orders WHERE id=?`, code, order)
	// The FK failure happens after incrementing the aggregate in the same tx.
	tx, err := q.db.Begin()
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback()
	ctx := context.Background()
	quote, err := quoteOrderPromo(ctx, tx, code, 10000, "RIDE_MOTOR", "")
	if err != nil {
		t.Fatal(err)
	}
	if err := reserveOrderPromo(ctx, tx, newUUIDv4(), quote); err == nil {
		t.Fatal("missing order accepted")
	}
	if err := tx.Rollback(); err != nil {
		t.Fatal(err)
	}
	promoCheck(t, q.db, `SELECT used_count=3 FROM promotions WHERE id=?`, pid)
}
