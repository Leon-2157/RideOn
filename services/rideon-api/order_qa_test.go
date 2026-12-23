package main

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"rideon-api/internal/auth"
	"strings"
	"testing"
	"time"
)

type orderQA struct {
	*Server
	t *testing.T
}

func stage2(t *testing.T) *orderQA {
	if os.Getenv("RIDEON_STAGE2_SOCKET") != "1" || os.Getenv("APP_ENV") != "qa" {
		t.Skip("requires isolated stage 2 QA socket")
	}
	db, err := sql.Open("mysql", "root@unix(/var/run/mysqld/mysqld.sock)/rideon_db?parseTime=true")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Close() })
	var ok bool
	if err = db.QueryRow(`SELECT @@skip_networking AND EXISTS(SELECT 1 FROM stage2_qa_marker)`).Scan(&ok); err != nil || !ok {
		t.Fatal("not stage2 QA", err)
	}
	for range 2 {
		ensureOrderQASchema(t, db)
	}
	q := &orderQA{&Server{db: db, jwtSecret: newUUIDv4(), offerSeconds: 120, negativeBalanceLimit: 20000}, t}
	h := authCall(t, q.handleHealth, "GET", "", nil, 200)
	if h["environment"] != "qa" || h["database"] != "connected" || h["customer_auth_contract"] != float64(1) {
		t.Fatal(h)
	}
	t.Setenv("RIDEON_STAGE3_QA", "1")
	q.exec(`INSERT INTO wallets(id,owner_type,owner_id,balance) VALUES(?,'PLATFORM','stage3-qa',0) ON DUPLICATE KEY UPDATE id=id`, newUUIDv4())
	for _, service := range []string{"RIDE_MOTOR", "FLEX_SEND", "FLEX_FOOD"} {
		q.exec(`INSERT INTO pricing_rules(id,service_type,base_fare,min_fare,platform_fee_fixed,extra_stop_fee) VALUES(?,?,8000,8000,2000,3000) ON DUPLICATE KEY UPDATE id=id`, newUUIDv4(), service)
	}
	return q
}
func ensureOrderQASchema(t *testing.T, db *sql.DB) {
	t.Helper()
	for _, migrate := range []func(*sql.DB) error{ensureOrderSchema, ensurePaymentSchema, ensureSettlementSchema} {
		if err := migrate(db); err != nil {
			t.Fatal(err)
		}
	}
}

func (q *orderQA) exec(query string, args ...any) {
	if _, err := q.db.Exec(query, args...); err != nil {
		q.t.Fatal(err)
	}
}
func (q *orderQA) user(role string) (string, string) {
	id := newUUIDv4()
	q.exec(`INSERT INTO users(id,name,phone,phone_verified,password_hash,role) VALUES(?,'QA',?,1,'synthetic',?)`, id, id[:22], role)
	token, err := auth.GenerateJWT(q.jwtSecret, 1, id, role, "ACTIVE", "", "QA")
	if err != nil {
		q.t.Fatal(err)
	}
	return id, token
}

type qaResult struct {
	code int
	m    map[string]any
}

// These tests need states no longer reachable from checkout, including
// discounted Food cash and legacy orders without a running PayG.
func historicalFixtureGate(http.ResponseWriter, *http.Request, string, string, string) bool {
	return true
}

func (q *orderQA) fixtureOrder(token string, body any) qaResult {
	return q.request(token, "", body, true)
}

func (q *orderQA) call(token, path string, body any) qaResult {
	return q.request(token, path, body, false)
}

func (q *orderQA) request(token, path string, body any, fixture bool) qaResult {
	raw, _ := json.Marshal(body)
	method := "POST"
	if body == nil {
		method = "GET"
	}
	r := httptest.NewRequest(method, "/v1/orders"+path, bytes.NewReader(raw))
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	if fixture {
		q.createOrderWithPolicy(w, r, historicalFixtureGate)
	} else if path == "/estimate" {
		q.handleOrderEstimate(w, r)
	} else if path == "" || path[0] == '?' {
		q.handleOrders(w, r)
	} else {
		q.handleOrderSubtree(w, r)
	}
	var data map[string]any
	json.Unmarshal(w.Body.Bytes(), &data)
	if order, ok := data["order"].(map[string]any); ok {
		data = order
	}
	return qaResult{w.Code, data}
}
func raceOrders(a, b func() qaResult) (qaResult, qaResult) {
	start := make(chan struct{})
	done := make(chan qaResult, 2)
	for _, f := range []func() qaResult{a, b} {
		go func() { <-start; done <- f() }()
	}
	close(start)
	x, y := <-done, <-done
	if x.code > y.code {
		return y, x
	}
	return x, y
}
func rideRequest() map[string]any {
	return map[string]any{"expected_total": 10000, "service_type": "RIDE_MOTOR", "vehicle_type": "MOTOR", "payment_method": "CASH", "pickup_address": "QA A", "dropoff_address": "QA B", "pickup_lat": 5.1, "pickup_lng": 97.1, "dropoff_lat": 5.101, "dropoff_lng": 97.101, "idempotency_key": newUUIDv4()}
}
func TestStage2Intent(t *testing.T) {
	q := stage2(t)
	_, token := q.user("CUSTOMER")
	_, other := q.user("CUSTOMER")
	body := rideRequest()
	post := func() qaResult { return q.call(token, "", body) }
	x, y := raceOrders(post, post)
	if x.code != 200 || y.code != 201 || x.m["id"] != y.m["id"] {
		t.Fatal(x, y)
	}
	id := x.m["id"].(string)
	if q.call(other, "/"+id, nil).code != 403 || q.call(token, "", rideRequest()).code != 409 {
		t.Fatal("owner/active guard")
	}
	retry := post()
	if retry.code != 200 || retry.m["id"] != id {
		t.Fatal(retry)
	}
	body["notes"] = "changed"
	if post().code != 422 {
		t.Fatal("changed payload accepted")
	}
	for _, filter := range []string{"?active=true", "?idempotency_key=" + body["idempotency_key"].(string)} {
		res := q.call(token, filter, nil)
		if res.code != 200 || len(res.m["orders"].([]any)) != 1 {
			t.Fatal(res)
		}
	}
	cancel := func() qaResult { return q.call(token, "/"+id+"/status", map[string]string{"status": "CANCELLED"}) }
	a, b := raceOrders(cancel, cancel)
	if a.code != 200 || b.code != 200 || a.m["order_version"] != b.m["order_version"] {
		t.Fatal(a, b)
	}
	if r := q.call(token, "", rideRequest()); r.code != 201 || r.m["id"] == id {
		t.Fatal(r)
	}
}
func TestStage2HistoryAndAccount(t *testing.T) {
	q := stage2(t)
	owner, token := q.user("CUSTOMER")
	for _, field := range []string{"phone_verified=0", "password_hash=NULL"} {
		q.exec(`UPDATE users SET `+field+` WHERE id=?`, owner)
		if res := q.call(token, "", rideRequest()); res.code != 403 {
			t.Fatal(res)
		}
		q.exec(`UPDATE users SET phone_verified=1,password_hash='synthetic' WHERE id=?`, owner)
	}
	adminID, admin := q.user("ADMIN")
	q.exec(`UPDATE users SET status='SUSPENDED' WHERE id=?`, adminID)
	if res := q.call(admin, "?active=true", nil); res.code != 403 {
		t.Fatal(res)
	}
	// Also exercise the nullable columns on fresh installs without changing pre-upgrade fixtures.
	legacy := newUUIDv4()
	q.exec(`INSERT INTO orders(id,order_code,customer_id,service_type,status,total_customer_pay,pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng) VALUES(?,?,?,'FLEX_SEND','COMPLETED',12345,'A',5,97,'B',5.1,97)`, legacy, legacy[:20], owner)
	if err := ensureOrderSchema(q.db); err != nil {
		t.Fatal(err)
	}
	r := q.call(token, "/"+legacy, nil)
	if r.code != 200 || r.m["status"] != "COMPLETED" || r.m["total_customer_pay"] != float64(12345) || r.m["actual_reported"] != false || r.m["receipt_status"] != nil || r.m["shopping_locations"] != nil {
		t.Fatal(r)
	}
	var oldOwner string
	err := q.db.QueryRow(`SELECT customer_id FROM orders WHERE id='legacy'`).Scan(&oldOwner)
	if err == sql.ErrNoRows {
		return
	}
	if err != nil {
		t.Fatal(err)
	}
	oldJWT, err := auth.GenerateJWT(q.jwtSecret, 1, oldOwner, "CUSTOMER", "ACTIVE", "", "QA")
	if err != nil {
		t.Fatal(err)
	}
	if r := q.call(oldJWT, "/legacy", nil); r.code != 200 || r.m["total_customer_pay"] != float64(12345) || r.m["status"] != "COMPLETED" || r.m["idempotency_key"] != "" {
		t.Fatal(r)
	}
}

func TestOrderStateGraph(t *testing.T) {
	if canMove("CUSTOMER", "FLEX_FOOD", "SEARCHING_DRIVER", "CANCELLED") || canMove("DRIVER", "RIDE_MOTOR", "DRIVER_ASSIGNED", "DELIVERED") || canMove("STORE", "FLEX_FOOD", "COMPLETED", "CANCELLED") || !canMove("DRIVER", "RIDE_MOTOR", "IN_TRANSIT", "DELIVERED") {
		t.Fatal("invalid transition")
	}
}
func (q *orderQA) driver() string {
	u, t := q.user("DRIVER")
	q.exec(`INSERT INTO drivers(id,user_id,vehicle_brand,vehicle_plate,is_online,cash_float_amount,tracking_heartbeat_ms) VALUES(?,?,'QA',?,1,300000,UNIX_TIMESTAMP(NOW(3))*1000)`, newUUIDv4(), u, u[:16])
	return t
}
func (q *orderQA) ride() (string, string) {
	_, token := q.user("CUSTOMER")
	res := q.call(token, "", rideRequest())
	if res.code != 201 {
		q.t.Fatal(res)
	}
	return token, res.m["id"].(string)
}
func (q *orderQA) accept(token, id string) func() qaResult {
	return func() qaResult { return q.call(token, "/"+id+"/accept-driver", map[string]string{}) }
}
func TestStage2Dispatch(t *testing.T) {
	q := stage2(t)
	a, b := q.driver(), q.driver()
	_, id := q.ride()
	x, y := raceOrders(q.accept(a, id), q.accept(b, id))
	if x.code != 200 || y.code != 409 {
		t.Fatal(x, y)
	}
	c := q.driver()
	_, m := q.ride()
	_, n := q.ride()
	x, y = raceOrders(q.accept(c, m), q.accept(c, n))
	if x.code != 200 || y.code != 409 {
		t.Fatal(x, y)
	}
	if res := q.call(c, "?available=true", nil); res.code != 200 || len(res.m["orders"].([]any)) != 0 {
		t.Fatal(res)
	}
	d := q.driver()
	owner, k := q.ride()
	x, y = raceOrders(q.accept(d, k), func() qaResult { return q.call(owner, "/"+k+"/status", map[string]string{"status": "CANCELLED"}) })
	if x.code != 200 || y.code != 409 {
		t.Fatal(x, y)
	}
	e := q.driver()
	_, expired := q.ride()
	q.exec(`UPDATE orders SET offer_expires_at=NOW() WHERE id=?`, expired)
	if r := q.accept(e, expired)(); r.code != 409 {
		t.Fatal(r)
	}
	for _, o := range q.call(e, "?available=true", nil).m["orders"].([]any) {
		if o.(map[string]any)["id"] == expired {
			t.Fatal("expired visible")
		}
	}
	body := rideRequest()
	_, u := q.user("CUSTOMER")
	if r := q.call(u, "/estimate", body); r.m["route_source"] != "approximate" {
		t.Fatal(r)
	}
	body["expected_total"] = 0
	if q.call(u, "", body).code != 409 {
		t.Fatal("stale quote")
	}
	body["pickup_lat"] = 0
	body["pickup_lng"] = 0
	if q.call(u, "/estimate", body).code != 400 {
		t.Fatal("missing pin")
	}
}
func TestStage2Food(t *testing.T) {
	q := stage2(t)
	shop, owner := q.user("STORE")
	store, menu, second := newUUIDv4(), newUUIDv4(), newUUIDv4()
	q.exec(`INSERT INTO stores(id,user_id,store_name,address,lat,lng,open_time,close_time) VALUES(?,?,'QA Store','QA A',5.1,97.1,'00:00','00:00')`, store, shop)
	q.exec(`INSERT INTO store_menus(id,store_id,name,price,stock,customization_json) VALUES(?,?,'QA',1000,1,'{"variant_group":{"required":true,"options":[{"label":"A","price":200},{"label":"B","price":0}]},"addons":[{"label":"X","price":300}]}'),(?,?,'QA2',500,4,NULL)`, menu, store, second, store)
	_, a := q.user("CUSTOMER")
	_, b := q.user("CUSTOMER")
	body := rideRequest()
	body["service_type"] = "FLEX_FOOD"
	body["store_id"] = store
	promo := strings.ToUpper(newUUIDv4())
	q.exec(`INSERT INTO promotions(id,code,title,service_type,store_id,discount_value,quota) VALUES(?,?,'QA','FLEX_FOOD',?,500,1)`, newUUIDv4(), promo, store)
	body["promo_code"] = promo
	body["items_subtotal"] = 1500
	body["expected_total"] = 11000
	row := map[string]any{"item_name": "QA", "qty": 1, "menu_id": menu, "unit_price": 1500, "variant": "A", "addons": []string{"X"}, "notes": "kitchen"}
	body["items"] = []any{row}
	post := func() qaResult { return q.fixtureOrder(a, body) }
	stock := func(want int) {
		var n int
		if err := q.db.QueryRow(`SELECT stock FROM store_menus WHERE id=?`, menu).Scan(&n); err != nil || n != want {
			t.Fatalf("stock %d want %d err %v", n, want, err)
		}
	}
	for _, change := range []string{"is_open=0", "open_time='invalid'"} {
		q.exec(`UPDATE stores SET `+change+` WHERE id=?`, store)
		if r := post(); r.code != 409 {
			t.Fatal(r)
		}
		q.exec(`UPDATE stores SET is_open=1,open_time='00:00' WHERE id=?`, store)
	}
	for _, change := range []string{"price=1100", "is_available=0"} {
		q.exec(`UPDATE store_menus SET `+change+` WHERE id=?`, menu)
		if r := post(); r.code != 409 {
			t.Fatal(r)
		}
		q.exec(`UPDATE store_menus SET price=1000,is_available=1 WHERE id=?`, menu)
	}
	row["variant"] = "wrong"
	if r := post(); r.code != 409 {
		t.Fatal(r)
	}
	row["variant"] = "A"
	stock(1)
	// Deliberately fail a detail INSERT after reservation. The isolated fixture only targets this menu.
	trigger := "fail_" + strings.ReplaceAll(menu, "-", "")
	q.exec(`CREATE TRIGGER ` + trigger + ` BEFORE INSERT ON order_items FOR EACH ROW BEGIN IF NEW.menu_id='` + menu + `' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='stage2 rollback'; END IF; END`)
	failed := post()
	q.exec(`DROP TRIGGER ` + trigger)
	if failed.code != 500 {
		t.Fatal(failed)
	}
	stock(1)
	x, y := raceOrders(post, func() qaResult { return q.fixtureOrder(b, body) })
	if x.code != 201 || y.code != 409 {
		t.Fatal(x, y)
	}
	stock(0)
	id := x.m["id"].(string)
	reject := func() qaResult { return q.call(owner, "/"+id+"/store-reject", map[string]string{}) }
	x, y = raceOrders(reject, reject)
	if x.code != 200 || y.code != 200 {
		t.Fatal(x, y)
	}
	stock(1)
	var used int
	if err := q.db.QueryRow(`SELECT used_count FROM promotions WHERE code=?`, promo).Scan(&used); err != nil || used != 0 {
		t.Fatal(used, err)
	}
	q.exec(`UPDATE store_menus SET stock=3 WHERE id=?`, menu)
	row["qty"] = 2
	body["idempotency_key"] = newUUIDv4()
	body["items_subtotal"] = 4500
	body["expected_total"] = 14000
	body["items"] = []any{row, map[string]any{"item_name": "QA", "qty": 1, "menu_id": menu, "unit_price": 1000, "variant": "B", "notes": "other"}, map[string]any{"item_name": "QA2", "qty": 1, "menu_id": second, "unit_price": 500}}
	x, y = raceOrders(post, post)
	if x.code != 200 || y.code != 201 {
		t.Fatal(x, y)
	}
	stock(0)
	if err := q.db.QueryRow(`SELECT used_count FROM promotions WHERE code=?`, promo).Scan(&used); err != nil || used != 1 {
		t.Fatal(used, err)
	}
	id = x.m["id"].(string)
	path := "/" + id
	q.exec(`UPDATE store_menus SET price=7000,name='renamed' WHERE id=?`, menu)
	if r := q.call(owner, path+"/store-confirm", map[string]string{}); r.code != 200 {
		t.Fatal(r)
	}
	orders := q.call(owner, "?active=true", nil)
	code := orders.m["orders"].([]any)[0].(map[string]any)["pickup_code"].(string)
	if len(code) != 6 {
		t.Fatal("missing pickup code")
	}
	driver := q.driver()
	if r := q.accept(driver, id)(); r.code != 200 {
		t.Fatal(r)
	}
	_, admin := q.user("ADMIN")
	for _, token := range []string{a, owner, driver, admin} {
		r := q.call(token, path, nil)
		items := r.m["items"].([]any)
		if len(items) != 3 || r.m["total_customer_pay"] != float64(14000) || r.m["discount_amount"] != float64(500) || r.m["items_subtotal"] != float64(4500) || items[0].(map[string]any)["item_name"] != "QA" || items[0].(map[string]any)["notes"] != "A · X · kitchen" || r.m["order_code"] != y.m["order_code"] {
			t.Fatal(r)
		}
	}
	for _, step := range []struct {
		status, proof string
		want          int
	}{{"DRIVER_AT_PICKUP", "", 200}, {"IN_TRANSIT", "wrong", 409}, {"IN_TRANSIT", code, 200}, {"DELIVERED", "", 200}} {
		if r := q.call(driver, path+"/status", map[string]string{"status": step.status, "pickup_code": step.proof}); r.code != step.want {
			t.Fatal(r)
		}
	}
	// C08 does not complete unpaid CASH FlexFood or infer payment from delivery.
	complete := func() qaResult { return q.call(driver, path+"/complete", map[string]string{}) }
	x, y = raceOrders(complete, complete)
	if x.code != 409 || y.code != 409 {
		t.Fatal(x, y)
	}
	if r := q.call(a, path+"/rating", map[string]int{"driver_score": 4, "store_score": 5}); r.code != 409 {
		t.Fatal(r)
	}
	promoCheck(t, q.db, `SELECT status='DELIVERED' AND payment_status='UNPAID' AND completed_at IS NULL
		AND NOT EXISTS(SELECT 1 FROM wallet_transactions WHERE reference_id=o.id)
		AND NOT EXISTS(SELECT 1 FROM order_settlement_posts WHERE order_id=o.id)
		AND NOT EXISTS(SELECT 1 FROM ratings WHERE order_id=o.id) FROM orders o WHERE o.id=?`, id)
	if r := q.call(a, path+"/status", map[string]string{"status": "CANCELLED"}); r.code != 409 {
		t.Fatal(r)
	}
	if r := q.call(a, "", rideRequest()); r.code != 409 || r.m["id"] != id {
		t.Fatal(r)
	}
}
func TestShopHoursWIB(t *testing.T) {
	at := time.Date(2026, 1, 1, 17, 30, 0, 0, time.UTC)
	if !storeOpen(true, "22:00", "01:00", at) || storeOpen(true, "22:00", "00:30", at) || storeOpen(false, "00:00", "00:00", at) {
		t.Fatal("WIB schedule")
	}
}
func TestStage2Catalog(t *testing.T) {
	q := stage2(t)
	if err := ensurePublicMediaSchema(q.db); err != nil {
		t.Fatal(err)
	}
	u, shop := q.user("STORE")
	store, menu := newUUIDv4(), newUUIDv4()
	q.exec(`INSERT INTO stores(id,user_id,store_name,address,lat,lng,open_time,close_time) VALUES(?,?,'QA Shop','QA A',5.1,97.1,'00:00','00:00')`, store, u)
	q.exec(`INSERT INTO store_menus(id,store_id,name,price,stock) VALUES(?,?,'QA',16000,1)`, menu, store)
	catalog := func(method, path string, body any) map[string]any {
		raw, _ := json.Marshal(body)
		r := httptest.NewRequest(method, "/v1/stores/"+store+path, bytes.NewReader(raw))
		r.Header.Set("Authorization", "Bearer "+shop)
		w := httptest.NewRecorder()
		q.handleStoreSubtree(w, r)
		if w.Code != 200 {
			t.Fatal(w.Code, w.Body.String())
		}
		var data map[string]any
		json.Unmarshal(w.Body.Bytes(), &data)
		return data
	}
	catalog("PUT", "/menus/"+menu, map[string]any{"customization_json": `{"addons":[{"label":"X","price":300}]}`})
	detail := catalog("GET", "", nil)["store"].(map[string]any)
	items := detail["menus"].([]any)
	if len(items) != 1 || items[0].(map[string]any)["stock"] != float64(1) || !strings.Contains(items[0].(map[string]any)["customization_json"].(string), "300") {
		t.Fatal(items)
	}
	buyerID, buyer := q.user("CUSTOMER")
	body := rideRequest()
	body["service_type"] = "FLEX_FOOD"
	body["payment_method"] = "QRIS"
	body["store_id"] = store
	body["items_subtotal"] = 16000
	body["expected_total"] = 26000
	body["items"] = []any{map[string]any{"item_name": "QA", "qty": 1, "menu_id": menu, "unit_price": 16000}}
	r := q.fixtureOrder(buyer, body)
	if r.code != 201 || r.m["status"] != "CREATED" {
		t.Fatal(r)
	}
	id := r.m["id"].(string)
	// The legacy callback cannot authorize a C07 order, even if an old transaction row says PAID.
	ref := newUUIDv4()
	q.paygWebhookSecret = newUUIDv4()
	q.exec(`INSERT INTO qris_transactions(id,reference_id,purpose,order_id,user_id,base_amount,amount,qris_payload,status,expires_at) VALUES(?,?,'ORDER_PAYMENT',?,?,26000,26001,'synthetic','PAID',NOW())`, newUUIDv4(), ref, id, buyerID)
	for range 2 {
		raw, _ := json.Marshal(map[string]any{"order_id": id, "user_id": buyerID, "reference_id": ref, "purpose": "ORDER_PAYMENT", "amount": 26001})
		r := httptest.NewRequest("POST", "/v1/internal/qris-paid", bytes.NewReader(raw))
		r.Header.Set("X-PayG-Secret", q.paygWebhookSecret)
		w := httptest.NewRecorder()
		q.handleInternalQRISPaid(w, r)
		if w.Code != 409 {
			t.Fatal("legacy callback authorized or unexpected status", w.Code, w.Body.String())
		}
	}
	if got := q.call(buyer, "/"+id, nil); got.m["status"] != "CREATED" || got.m["payment_status"] == "PAID" {
		t.Fatal(got)
	}
	cancelled := q.call(buyer, "/"+id+"/status", map[string]string{"status": "CANCELLED"})
	if cancelled.m["status"] != "CANCELLED" || cancelled.m["payment_status"] == "PAID" {
		t.Fatal(cancelled)
	}
	var stock int
	if err := q.db.QueryRow(`SELECT stock FROM store_menus WHERE id=?`, menu).Scan(&stock); err != nil || stock != 1 {
		t.Fatal(stock, err)
	}
}
func TestStage2Send(t *testing.T) {
	q := stage2(t)
	if err := ensurePrivateMediaSchema(q.db); err != nil {
		t.Fatal(err)
	}
	q.uploadsDir = t.TempDir()
	t.Setenv("PRIVATE_UPLOADS_DIR", t.TempDir())
	_, admin := q.user("ADMIN")
	_, other := q.user("CUSTOMER")
	for _, scenario := range []string{"zero", "parking", "over"} {
		multi := scenario != "zero"
		_, customer := q.user("CUSTOMER")
		driver := q.driver()
		body := rideRequest()
		body["service_type"] = "FLEX_SEND"
		stops := []any{map[string]any{"name": "QA A", "lat": 5.1, "lng": 97.1, "notes": "first"}}
		items := []any{map[string]any{"item_name": "Jeruk", "unit": "kg", "qty": 1, "unit_price": 15000, "location_index": 0}}
		body["talangan_est_amount"] = 15000
		body["expected_total"] = 25000
		if multi {
			stops = append(stops, map[string]any{"name": "QA stop", "lat": 5.1005, "lng": 97.1, "notes": "next"})
			items = append(items, map[string]any{"item_name": "Jeruk", "unit": "buah", "qty": 2, "unit_price": 10000, "location_index": 1})
			body["extra_stops"] = 1
			body["talangan_est_amount"] = 35000
			body["expected_total"] = 48000
		}
		body["items"] = items
		body["shopping_locations"] = stops
		estimate := q.call(customer, "/estimate", body)
		if estimate.code != 200 || int(estimate.m["total_customer_pay"].(float64)) != body["expected_total"] {
			t.Fatal(estimate)
		}
		r := q.call(customer, "", body)
		if r.code != 201 {
			t.Fatal(r)
		}
		id := r.m["id"].(string)
		path := "/" + id
		if res := q.accept(driver, id)(); res.code != 200 {
			t.Fatal(res)
		}
		read := func(tok string) map[string]any {
			r := q.call(tok, path, nil)
			if r.code != 200 {
				t.Fatal(r)
			}
			return r.m
		}
		d := read(driver)
		if d["actual_reported"] != false || d["receipt_status"] != nil || len(d["shopping_locations"].([]any)) != len(stops) || d["items"].([]any)[0].(map[string]any)["unit"] != "kg" {
			t.Fatal(d)
		}
		move := func(status string) qaResult {
			return q.call(driver, path+"/status", map[string]string{"status": status})
		}
		if r := move("DRIVER_AT_PICKUP"); r.code != 200 {
			t.Fatal(r)
		}
		submit := func(rows ...any) qaResult {
			return q.call(driver, path+"/flexsend-receipt", map[string]any{"receipts": rows})
		}
		empty := map[string]any{"location_index": 0, "parking_fee": 0}
		if !multi && submit(empty).code != 400 {
			t.Fatal("missing amount")
		}
		empty["actual_amount"] = 0
		want := float64(10000)
		if multi {
			want = 45000
			second := map[string]any{"location_index": 1, "actual_amount": 30000, "parking_fee": 2000}
			if scenario == "over" {
				second["actual_amount"] = 40000
				second["parking_fee"] = 0
				want = 53000
			} else {
				empty["notes"] = "Tidak tersedia"
			}
			if submit(empty, second).code != 400 {
				t.Fatal("missing proof")
			}
			upload := func(purpose string) string {
				r := privateTestUpload(t, privateMediaPath, driver, purpose, id, privateTestPNG(t))
				w := privateTestCall(t, q.handlePrivateMedia, r, 201)
				var data map[string]any
				json.Unmarshal(w.Body.Bytes(), &data)
				return data["url"].(string)
			}
			receipt := upload("order_receipt")
			proofs := []string{receipt}
			second["receipt_photo_url"] = receipt
			if scenario == "parking" {
				parking := upload("order_parking")
				second["parking_photo_url"] = parking
				proofs = append(proofs, parking)
			}
			send := func() qaResult { return submit(empty, second) }
			a, b := raceOrders(send, send)
			if a.code != 200 || b.code != 200 {
				t.Fatal(a, b)
			}
			if move("IN_TRANSIT").code != 409 {
				t.Fatal("approval bypass")
			}
			for _, token := range []string{customer, admin, other} {
				for _, url := range proofs {
					req := httptest.NewRequest("GET", url, nil)
					req.Header.Set("Authorization", "Bearer "+token)
					expected := 200
					if token == other {
						expected = 404
					}
					privateTestCall(t, q.handlePrivateMedia, req, expected)
				}
			}
			d = read(customer)
			if d["total_customer_pay"] != float64(48000) || d["proposed_total"] != want || d["receipt_status"] != "PENDING_APPROVAL" || d["items"].([]any)[1].(map[string]any)["unit"] != "buah" {
				t.Fatal(d)
			}
			approve := func(tok string, v any) qaResult {
				return q.call(tok, path+"/approve-receipt", map[string]any{"order_version": v, "proposed_total": want})
			}
			if approve(other, d["order_version"]).code != 403 || approve(customer, 1).code != 409 || approve(customer, d["order_version"]).code != 200 || approve(customer, d["order_version"]).code != 409 {
				t.Fatal("approval version/owner")
			}
		} else {
			if r := submit(empty); r.code != 200 {
				t.Fatal(r)
			}
			empty["actual_amount"] = 1
			if r := submit(empty); r.code != 409 {
				t.Fatal("receipt overwritten")
			}
		}
		for _, token := range []string{customer, admin, driver} {
			d := read(token)
			if d["total_customer_pay"] != want || d["actual_reported"] != true || d["receipt_status"] != "CONFIRMED" {
				t.Fatal(d)
			}
		}
		if r := move("IN_TRANSIT"); r.code != 200 {
			t.Fatal(r)
		}
	}
}
