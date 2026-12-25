package main

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"os"
	"os/exec"
	"reflect"
	"strconv"
	"testing"
	"time"
)

func TestStage3APIChild(t *testing.T) {
	if os.Getenv("RIDEON_STAGE3_API_CHILD") != "1" || !paymentQAEnabled() {
		t.Skip("isolated child process only")
	}
	main()
}

func TestStage3CrossProcess(t *testing.T) {
	paygBinary := os.Getenv("RIDEON_STAGE3_PAYG_BINARY")
	if paygBinary == "" || os.Getenv("RIDEON_STAGE3_SOCKET") != "1" {
		t.Skip("requires isolated API/PayG process harness")
	}
	jwt := newUUIDv4()
	q := stage3PromoAPI(t, jwt)
	schema := os.Getenv("RIDEON_STAGE3_DB")
	var ok bool
	promoCheck(t, q.db, `SELECT @@hostname='rideon-stage3'`)
	paygDB, err := sql.Open("mysql", "root@unix(/var/run/mysqld/mysqld.sock)/payg_order_qa?parseTime=true")
	if err != nil {
		t.Fatal(err)
	}
	defer paygDB.Close()
	if err = paygDB.QueryRow(`SELECT @@skip_networking=1 AND @@hostname='rideon-stage3' AND COUNT(*)=1 AND MIN(BINARY marker)=BINARY 'synthetic-stage3-541aa8f' FROM stage3_qa_marker`).Scan(&ok); err != nil || !ok {
		t.Fatal("wrong PayG instance")
	}
	// The separate process cannot see the fixture's connection-local pricing table.
	// Check the permanent QA table through a different session without touching a shared tariff.
	apiDB, err := sql.Open("mysql", "root@unix(/var/run/mysqld/mysqld.sock)/"+schema+"?parseTime=true")
	if err != nil {
		t.Fatal(err)
	}
	defer apiDB.Close()
	if _, err = apiDB.Exec(`INSERT INTO pricing_rules(id,service_type,base_fare,base_distance_km,per_km_fare,min_fare,platform_fee_fixed) VALUES(?,'RIDE_MOTOR',8000,2,0,8000,2000) ON DUPLICATE KEY UPDATE id=id`, newUUIDv4()); err != nil {
		t.Fatal(err)
	}
	buyer, token := q.user("CUSTOMER")
	_, other := q.user("CUSTOMER")
	port := func() string {
		l, e := net.Listen("tcp4", "127.0.0.1:0")
		if e != nil {
			t.Fatal(e)
		}
		defer l.Close()
		return strconv.Itoa(l.Addr().(*net.TCPAddr).Port)
	}
	apiPort, payPort := port(), port()
	for apiPort == payPort {
		payPort = port()
	}
	apiURL, payURL := "http://127.0.0.1:"+apiPort, "http://127.0.0.1:"+payPort
	exe, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	secret, simSecret := newUUIDv4(), newUUIDv4()
	uploads := t.TempDir()
	client := &http.Client{Timeout: 2 * time.Second, Transport: &http.Transport{Proxy: nil}, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	call := func(method, path, credential string, input any) qaResult {
		var body io.Reader
		if input != nil {
			raw, _ := json.Marshal(input)
			body = bytes.NewReader(raw)
		}
		req, e := http.NewRequest(method, path, body)
		if e != nil {
			return qaResult{}
		}
		if credential == simSecret {
			req.Header.Set("X-PayG-Secret", credential)
		} else if credential != "" {
			req.Header.Set("Authorization", "Bearer "+credential)
		}
		res, e := client.Do(req)
		if e != nil {
			return qaResult{}
		}
		defer res.Body.Close()
		var m map[string]any
		_ = json.NewDecoder(io.LimitReader(res.Body, 65536)).Decode(&m)
		return qaResult{res.StatusCode, m}
	}
	ready := func(wait time.Duration, check func() bool) bool {
		for end := time.Now().Add(wait); time.Now().Before(end); {
			if check() {
				return true
			}
			time.Sleep(50 * time.Millisecond)
		}
		return false
	}
	var apiProc, payProc *exec.Cmd
	stop := func(p **exec.Cmd) {
		if *p != nil {
			_ = (*p).Process.Kill()
			_ = (*p).Wait()
			*p = nil
		}
	}
	defer stop(&apiProc)
	defer stop(&payProc)
	start := func(dst **exec.Cmd, binary, pattern string, env ...string) {
		p := exec.Command(binary, "-test.run="+pattern)
		p.Env = append([]string{"APP_ENV=qa"}, env...)
		p.Stdout, p.Stderr = io.Discard, io.Discard
		if e := p.Start(); e != nil {
			t.Fatal(e)
		}
		*dst = p
	}
	startAPI := func() {
		start(&apiProc, exe, "^TestStage3APIChild$", "PORT="+apiPort, "RIDEON_STAGE3_API_CHILD=1", "RIDEON_STAGE3_QA=1", "DB_DATABASE="+schema, "DB_USERNAME=root", "DB_SOCKET=/var/run/mysqld/mysqld.sock", "JWT_SECRET="+jwt, "UPLOADS_DIR="+uploads, "PAYG_BASE_URL="+payURL, "PAYG_WEBHOOK_SECRET="+secret, "DRIVER_OFFER_SECONDS=120")
		if !ready(5*time.Second, func() bool {
			h := call("GET", apiURL+"/v1/health", "", nil)
			return h.code == 200 && h.m["environment"] == "qa" && h.m["database"] == "connected" && h.m["customer_auth_contract"] == float64(1)
		}) {
			t.Fatal("actual API did not start with QA identity")
		}
	}
	startPayG := func() {
		start(&payProc, paygBinary, "^TestStage3PayGChild$", "PORT="+payPort, "RIDEON_PAYG_CHILD=1", "PAYG_WEBHOOK_SECRET="+secret, "PAYG_SIMULATOR_SECRET="+simSecret, "RIDEON_API_INTERNAL_URL="+apiURL)
		if !ready(5*time.Second, func() bool { return call("GET", payURL+"/pay/health", "", nil).code == 200 }) {
			t.Fatal("actual PayG simulator did not start")
		}
	}
	startAPI()
	q.exec(`INSERT INTO wallets(id,owner_type,owner_id,balance) VALUES(?,'PLATFORM','stage3-qa',0) ON DUPLICATE KEY UPDATE id=id`, newUUIDv4())
	assertMethods := func(qris bool) {
		t.Helper()
		ride, food := []any{"CASH"}, []any{}
		if qris {
			ride, food = append(ride, "QRIS"), append(food, "QRIS")
		}
		want := map[string]any{"RIDE_MOTOR": ride, "RIDE_MOBIL": ride, "FLEX_FOOD": food, "FLEX_SEND": []any{"CASH"}}
		r := call("GET", apiURL+"/v1/orders/capabilities", "", nil)
		if r.code != 200 || r.m["checkout_contract"] != float64(1) || r.m["environment"] != "qa" || !reflect.DeepEqual(r.m["payment_methods"], want) {
			t.Fatalf("unexpected checkout capability while QRIS ready=%t: HTTP %d", qris, r.code)
		}
	}
	assertMethods(false)
	startPayG()
	assertMethods(true)
	stop(&payProc)
	assertMethods(false)
	startPayG()
	assertMethods(true)
	body := rideRequest()
	body["payment_method"] = "QRIS"
	created := call("POST", apiURL+"/v1/orders", token, body)
	id, ok := created.m["id"].(string)
	if created.code != 201 || !ok {
		t.Fatalf("synthetic order creation status %d", created.code)
	}
	p := apiURL + "/v1/orders/" + id + "/payment"
	intent := map[string]any{"base_amount": 10000, "order_version": 1, "idempotency_key": newUUIDv4()}
	attempt := call("POST", p, token, intent)
	a, ok := attempt.m["payment"].(map[string]any)
	if attempt.code != 200 || !ok || a["status"] != "PENDING" || a["simulated"] != true || a["user_id"] != buyer || a["qris_payload"] != nil {
		t.Fatalf("synthetic attempt status %d", attempt.code)
	}
	if call("GET", p, other, nil).code != 403 {
		t.Fatal("wrong owner could read payment")
	}
	stop(&apiProc)
	event := newUUIDv4()
	pay := map[string]any{"event_id": event, "attempt_id": a["id"], "reference_id": a["reference_id"], "amount": a["payable_amount"]}
	receipt := call("POST", payURL+"/pay/internal/order-events", simSecret, pay)
	if receipt.code != 200 || receipt.m["disposition"] != "ACCEPTED" {
		t.Fatalf("PayG did not accept synthetic receipt: %d", receipt.code)
	}
	if !ready(12*time.Second, func() bool {
		var pending bool
		return paygDB.QueryRow(`SELECT delivery_count>=1 AND ack_at IS NULL FROM payg_order_events WHERE event_id=?`, event).Scan(&pending) == nil && pending
	}) {
		t.Fatal("outbox did not keep unacknowledged receipt while API down")
	}
	promoCheck(t, q.db, `SELECT status='CREATED' AND payment_status='PENDING' FROM orders WHERE id=?`, id)
	startAPI()
	if !ready(20*time.Second, func() bool {
		var applied bool
		return paygDB.QueryRow(`SELECT ack_disposition='APPLIED' AND ack_at IS NOT NULL FROM payg_order_events WHERE event_id=?`, event).Scan(&applied) == nil && applied
	}) {
		t.Fatal("order did not reconcile after actual API restart")
	}
	if call("POST", payURL+"/pay/internal/order-events", simSecret, pay).code != 200 {
		t.Fatal("duplicate event was not replayed")
	}
	promoCheck(t, q.db, `SELECT status='SEARCHING_DRIVER' AND payment_status='PAID' AND order_version=2 FROM orders WHERE id=?`, id)
	promoCheck(t, q.db, `SELECT COUNT(*)=1 AND MIN(base_amount)=10000 AND MIN(payable_amount)=MIN(received_amount) FROM order_payment_inbox WHERE order_id=?`, id)
	driver := q.driver()
	_, admin := q.user("ADMIN")
	var prior int64
	if e := q.db.QueryRow(`SELECT balance FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa'`).Scan(&prior); e != nil {
		t.Fatal(e)
	}
	orderURL := apiURL + "/v1/orders/" + id
	accepted := call("POST", orderURL+"/accept-driver", driver, struct{}{})
	driverID, ok := accepted.m["driver_id"].(string)
	if accepted.code != 200 || !ok {
		t.Fatalf("actual QRIS driver accept status %d", accepted.code)
	}
	for _, state := range []string{"DRIVER_AT_PICKUP", "IN_TRANSIT", "DELIVERED"} {
		if res := call("PATCH", orderURL+"/status", driver, map[string]string{"status": state}); res.code != 200 {
			t.Fatalf("QRIS transition %s: HTTP %d", state, res.code)
		}
	}
	if res := call("POST", orderURL+"/complete", driver, struct{}{}); res.code != 200 {
		t.Fatalf("QRIS settlement HTTP %d", res.code)
	}
	amount := int64(a["payable_amount"].(float64))
	promoCheck(t, q.db, `SELECT qr_received=? AND unique_unallocated=? AND driver_commission=400 AND service_fee=2000 FROM order_settlement_posts WHERE order_id=?`, amount, amount-10000, id)
	promoCheck(t, q.db, `SELECT COUNT(*)=3 AND SUM(amount)=10000 AND SUM(balance_before+amount=balance_after)=3 FROM wallet_transactions WHERE reference_id=?`, id)
	second := newUUIDv4()
	pay["event_id"] = second
	if call("POST", payURL+"/pay/internal/order-events", simSecret, pay).m["disposition"] != "REVIEW" {
		t.Fatal("second receipt should not dispatch")
	}
	if !ready(15*time.Second, func() bool {
		var ack bool
		return paygDB.QueryRow(`SELECT ack_disposition='REVIEW' FROM payg_order_events WHERE event_id=?`, second).Scan(&ack) == nil && ack
	}) {
		t.Fatal("second receipt review did not reach API")
	}
	refundURL := apiURL + "/v1/admin/order-financial/" + id + "/simulate-refund/" + second
	cmd := map[string]string{"confirmation": "SIMULATE_FULL_REFUND"}
	if call("POST", refundURL, token, cmd).code != 403 {
		t.Fatal("customer could initiate refund")
	}
	r1, r2 := raceOrders(func() qaResult { return call("POST", refundURL, admin, cmd) }, func() qaResult { return call("POST", refundURL, admin, cmd) })
	if r1.code != 200 || r2.code != 200 || r1.m["state"] != "SUCCESS_SIMULATED" || r1.m["reference"] != r2.m["reference"] {
		t.Fatalf("refund reconciliation: HTTP %d / %d", r1.code, r2.code)
	}
	promoCheck(t, paygDB, `SELECT COUNT(*)=1 AND SUM(refund_amount)=? FROM payg_order_simulated_refunds WHERE event_id=?`, amount, second)
	promoCheck(t, q.db, `SELECT COUNT(*)=1 AND SUM(amount)=? FROM order_refund_operations WHERE payment_event_id=? AND confirmed_at IS NOT NULL`, amount, second)
	promoCheck(t, q.db, `SELECT (SELECT balance FROM wallets WHERE owner_type='DRIVER' AND owner_id=?)=7600 AND (SELECT balance FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa')=? AND (SELECT COUNT(*) FROM wallet_transactions WHERE reference_id=?)=3`, driverID, prior+2400, id)
	t.Logf("synthetic Ride: base=10000 received=%d unique_unallocated=%d driver=7600 platform_delta=2400 mutations=3 second_receipt_refund_simulated=%d", amount, amount-10000, amount)
	t.Run("ExpiredReplacementAndPartialRefund", func(t *testing.T) {
		_, user := q.user("CUSTOMER")
		ride := rideRequest()
		ride["payment_method"] = "QRIS"
		created := call("POST", apiURL+"/v1/orders", user, ride)
		if created.code != 201 {
			t.Fatal("replacement checkout", created.code)
		}
		order := created.m["id"].(string)
		path := apiURL + "/v1/orders/" + order + "/payment"
		issue := func(version int) map[string]any {
			t.Helper()
			res := call("POST", path, user, map[string]any{"order_version": version, "base_amount": 10000, "idempotency_key": newUUIDv4()})
			a, ok := res.m["payment"].(map[string]any)
			if res.code != 200 || !ok || a["status"] != "PENDING" || a["order_version"] != float64(version) {
				t.Fatal("issue", version, res.code)
			}
			return a
		}
		old := issue(1)
		replace := map[string]any{"attempt_id": old["id"], "order_version": 1, "base_amount": 10000, "payment_method": "QRIS"}
		if call("POST", path+"-replacement", user, replace).code != 409 {
			t.Fatal("live instrument retired")
		}
		if _, err := paygDB.Exec(`UPDATE payg_order_attempts SET expires_at=UTC_TIMESTAMP(6)-INTERVAL 1 SECOND WHERE id=? AND order_id=? AND status='PENDING'`, old["id"], order); err != nil {
			t.Fatal(err)
		}
		for range 2 {
			res := call("POST", path+"-replacement", user, replace)
			if res.code != 200 || res.m["order_version"] != float64(2) {
				t.Fatal("replace/replay", res.code)
			}
		}
		fresh := issue(2)
		if old["id"] == fresh["id"] {
			t.Fatal("instrument reused")
		}
		late := newUUIDv4()
		latePay := map[string]any{"event_id": late, "attempt_id": old["id"], "reference_id": old["reference_id"], "amount": old["payable_amount"]}
		if call("POST", payURL+"/pay/internal/order-events", simSecret, latePay).m["disposition"] != "REVIEW" {
			t.Fatal("retired bill accepted")
		}
		if !ready(15*time.Second, func() bool {
			var ok bool
			return paygDB.QueryRow(`SELECT ack_disposition='REVIEW' FROM payg_order_events WHERE event_id=?`, late).Scan(&ok) == nil && ok
		}) {
			t.Fatal("missing review acknowledgement")
		}
		promoCheck(t, q.db, `SELECT payment_status='PENDING' AND status='CREATED' AND order_version=2 FROM orders WHERE id=?`, order)
		url := apiURL + "/v1/admin/order-financial/" + order + "/simulate-refund/" + late
		received := int(old["payable_amount"].(float64))
		for i, n := range []int{4000, received - 4000} {
			part := map[string]any{"confirmation": "SIMULATE_PARTIAL_REFUND", "amount": n, "idempotency_key": newUUIDv4()}
			r1 := call("POST", url, admin, part)
			if i == 0 {
				stop(&apiProc)
				startAPI()
			}
			r2 := call("POST", url, admin, part)
			if r1.code != 200 || r2.code != 200 || r1.m["state"] != []string{"PARTIAL_SIMULATED", "SUCCESS_SIMULATED"}[i] || r1.m["reference"] == nil || r1.m["reference"] != r2.m["reference"] {
				t.Fatal("partial proof", i, r1.code, r2.code)
			}
		}
		promoCheck(t, paygDB, `SELECT COUNT(*)=2 AND SUM(refund_amount)=? FROM payg_order_refund_parts WHERE event_id=?`, received, late)
		promoCheck(t, q.db, `SELECT COUNT(*)=2 AND SUM(amount)=? FROM order_refund_parts WHERE payment_event_id=? AND confirmed_at IS NOT NULL`, received, late)
		if call("PATCH", apiURL+"/v1/orders/"+order+"/status", user, map[string]string{"status": "CANCELLED"}).code != 200 {
			t.Fatal("could not cancel unpaid replacement")
		}
		promoCheck(t, q.db, `SELECT NOT EXISTS(SELECT 1 FROM wallet_transactions WHERE reference_id=?)`, order)
	})
	t.Run("FoodAndSendFulfillment", func(t *testing.T) {
		for _, service := range []string{"FLEX_FOOD", "FLEX_SEND"} {
			if _, err := apiDB.Exec(`INSERT INTO pricing_rules(id,service_type,base_fare,base_distance_km,per_km_fare,min_fare,platform_fee_fixed,driver_commission_pct,store_commission_pct)
				VALUES(?,?,8000,2,0,8000,2000,5,5) ON DUPLICATE KEY UPDATE id=id`, newUUIDv4(), service); err != nil {
				t.Fatal(err)
			}
		}
		expect := func(method, path, actor string, body any, code int) map[string]any {
			t.Helper()
			r := call(method, apiURL+path, actor, body)
			if r.code != code {
				t.Fatalf("%s (%s): HTTP %d, want %d, error=%v", method, path, r.code, code, r.m["error"])
			}
			if order, ok := r.m["order"].(map[string]any); ok {
				return order
			}
			return r.m
		}
		move := func(path, driver, status, pickup string, code int) {
			t.Helper()
			expect("PATCH", path+"/status", driver, map[string]string{"status": status, "pickup_code": pickup}, code)
		}
		shop, shopToken := q.user("STORE")
		store, menu := newUUIDv4(), newUUIDv4()
		q.exec(`INSERT INTO stores(id,user_id,store_name,address,lat,lng,open_time,close_time) VALUES(?,?,'QA Food','QA A',5.1,97.1,'00:00','00:00')`, store, shop)
		q.exec(`INSERT INTO store_menus(id,store_id,name,category,price,stock) VALUES(?,?,'QA Food Item','Makanan',5000,7)`, menu, store)
		_, foodBuyer := q.user("CUSTOMER")
		foodDriver := q.driver()
		food := rideRequest()
		food["service_type"], food["payment_method"], food["store_id"] = "FLEX_FOOD", "QRIS", store
		food["items_subtotal"], food["expected_total"] = 10000, 20000
		food["items"] = []any{map[string]any{"menu_id": menu, "item_name": "QA Food Item", "qty": 2, "unit_price": 5000, "notes": "QA kitchen"}}
		if estimate := expect("POST", "/v1/orders/estimate", foodBuyer, food, 200); estimate["total_customer_pay"] != float64(20000) {
			t.Fatal("wrong Food estimate", estimate["total_customer_pay"])
		}
		foodOrder := expect("POST", "/v1/orders", foodBuyer, food, 201)
		foodID := foodOrder["id"].(string)
		foodPath := "/v1/orders/" + foodID
		expect("POST", foodPath+"/store-confirm", shopToken, struct{}{}, 409)
		attempt := expect("POST", foodPath+"/payment", foodBuyer, map[string]any{
			"base_amount": 20000, "order_version": foodOrder["order_version"], "idempotency_key": newUUIDv4(),
		}, 200)["payment"].(map[string]any)
		if attempt["simulated"] != true || attempt["qris_payload"] != nil {
			t.Fatal("QA Food returned a payable QR")
		}
		event := newUUIDv4()
		if res := call("POST", payURL+"/pay/internal/order-events", simSecret, map[string]any{
			"event_id": event, "attempt_id": attempt["id"], "reference_id": attempt["reference_id"], "amount": attempt["payable_amount"],
		}); res.code != 200 || res.m["disposition"] != "ACCEPTED" {
			t.Fatal("Food QA event not accepted", res.code)
		}
		if !ready(12*time.Second, func() bool {
			var applied bool
			return paygDB.QueryRow(`SELECT ack_disposition='APPLIED' AND ack_at IS NOT NULL FROM payg_order_events WHERE event_id=?`, event).Scan(&applied) == nil && applied
		}) {
			t.Fatal("Food payment not applied")
		}
		expect("POST", foodPath+"/store-confirm", shopToken, struct{}{}, 200)
		active := expect("GET", "/v1/orders?active=true", shopToken, nil, 200)["orders"].([]any)
		var pickup string
		for _, item := range active {
			order := item.(map[string]any)
			if order["id"] == foodID {
				pickup, _ = order["pickup_code"].(string)
			}
		}
		if len(pickup) != 6 {
			t.Fatal("store active-order list did not return the pickup code")
		}
		expect("POST", foodPath+"/accept-driver", foodDriver, struct{}{}, 200)
		move(foodPath, foodDriver, "DRIVER_AT_PICKUP", "", 200)
		move(foodPath, foodDriver, "IN_TRANSIT", "0000000", 409)
		move(foodPath, foodDriver, "IN_TRANSIT", pickup, 200)
		move(foodPath, foodDriver, "DELIVERED", "", 200)
		expect("POST", foodPath+"/complete", foodDriver, struct{}{}, 200)
		expect("POST", foodPath+"/complete", foodDriver, struct{}{}, 200)
		for _, actor := range []string{foodBuyer, shopToken, foodDriver, admin} {
			receipt := expect("GET", foodPath, actor, nil, 200)
			items := receipt["items"].([]any)
			if receipt["status"] != "COMPLETED" || receipt["payment_status"] != "PAID" || receipt["total_customer_pay"] != float64(20000) || len(items) != 1 || items[0].(map[string]any)["qty"] != float64(2) {
				t.Fatal("Food receipt differs across roles")
			}
		}
		expect("POST", foodPath+"/rating", foodBuyer, map[string]int{"store_score": 4}, 201)
		catalog := expect("GET", "/v1/menus?sort=weekly&store_id="+store, "", nil, 200)["menus"].([]any)
		row := catalog[0].(map[string]any)
		if len(catalog) != 1 || row["sold_count"] != float64(2) || row["store_rating_avg"] != float64(4) || row["store_rating_count"] != float64(1) || row["stock"] != float64(5) {
			t.Fatal("Food sales, rating or stock do not follow the completed order", catalog)
		}
		promoCheck(t, q.db, `SELECT COUNT(*)=5 AND SUM(amount)=20000 AND SUM(balance_before+amount=balance_after)=5 FROM wallet_transactions WHERE reference_id=?`, foodID)
		promoCheck(t, q.db, `SELECT order_amount=20000 AND qr_received=order_amount+unique_unallocated AND store_commission=500 FROM order_settlement_posts WHERE order_id=?`, foodID)
		promoCheck(t, q.db, `SELECT SUM(IF(w.owner_type='DRIVER',t.amount,0))=7600 AND SUM(IF(w.owner_type='STORE',t.amount,0))=9500 AND SUM(IF(w.owner_type='PLATFORM',t.amount,0))=2900 FROM wallet_transactions t JOIN wallets w ON w.id=t.wallet_id WHERE t.reference_id=?`, foodID)
		t.Log("synthetic Food: 2 units, base=20000, 5 mutations, 1 review, 2 catalog sales")

		_, sendBuyer := q.user("CUSTOMER")
		sendDriver := q.driver()
		send := rideRequest()
		send["service_type"], send["expected_total"], send["talangan_est_amount"] = "FLEX_SEND", 25000, 15000
		send["shopping_locations"] = []any{map[string]any{"name": "QA A", "lat": 5.1, "lng": 97.1}}
		send["items"] = []any{map[string]any{"item_name": "QA Jeruk", "unit": "kg", "qty": 1, "unit_price": 15000, "location_index": 0}}
		if estimate := expect("POST", "/v1/orders/estimate", sendBuyer, send, 200); estimate["total_customer_pay"] != float64(25000) {
			t.Fatal("wrong Send estimate", estimate["total_customer_pay"])
		}
		created := expect("POST", "/v1/orders", sendBuyer, send, 201)
		move("/v1/orders/"+created["id"].(string), sendBuyer, "CANCELLED", "", 200)
		send["idempotency_key"] = newUUIDv4()
		created = expect("POST", "/v1/orders", sendBuyer, send, 201)
		sendID := created["id"].(string)
		sendPath := "/v1/orders/" + sendID
		expect("POST", sendPath+"/accept-driver", sendDriver, struct{}{}, 200)
		move(sendPath, sendDriver, "DRIVER_AT_PICKUP", "", 200)
		move(sendPath, sendDriver, "IN_TRANSIT", "", 409)
		expect("POST", sendPath+"/flexsend-receipt", sendDriver, map[string]any{"receipts": []map[string]int{{
			"location_index": 0, "actual_amount": 0, "parking_fee": 0,
		}}}, 200)
		move(sendPath, sendDriver, "IN_TRANSIT", "", 200)
		move(sendPath, sendDriver, "DELIVERED", "", 200)
		expect("POST", sendPath+"/complete", sendDriver, struct{}{}, 409)
		delivered := expect("GET", sendPath, sendDriver, nil, 200)
		expect("POST", sendPath+"/cash-confirmation", sendDriver, map[string]any{"received_amount": 25000, "order_version": delivered["order_version"]}, 409)
		expect("POST", sendPath+"/cash-confirmation", sendDriver, map[string]any{"received_amount": 10000, "order_version": delivered["order_version"]}, 200)
		expect("POST", sendPath+"/complete", sendDriver, struct{}{}, 200)
		expect("POST", sendPath+"/complete", sendDriver, struct{}{}, 200)
		for _, actor := range []string{sendBuyer, sendDriver, admin} {
			receipt := expect("GET", sendPath, actor, nil, 200)
			items := receipt["items"].([]any)
			if receipt["status"] != "COMPLETED" || receipt["payment_status"] != "PAID" || receipt["receipt_status"] != "CONFIRMED" || receipt["actual_reported"] != true || receipt["total_customer_pay"] != float64(10000) || len(items) != 1 || items[0].(map[string]any)["unit"] != "kg" {
				t.Fatal("Send receipt differs across roles")
			}
		}
		promoCheck(t, q.db, `SELECT cash_amount=10000 AND driver_advance=0 AND driver_parking=0 FROM order_settlement_posts WHERE order_id=?`, sendID)
		promoCheck(t, q.db, `SELECT COUNT(*)=2 AND SUM(amount)=0 AND SUM(balance_before+amount=balance_after)=2 FROM wallet_transactions WHERE reference_id=?`, sendID)
		promoCheck(t, q.db, `SELECT SUM(IF(w.owner_type='DRIVER',t.amount,0))=-2400 AND SUM(IF(w.owner_type='PLATFORM',t.amount,0))=2400 FROM wallet_transactions t JOIN wallets w ON w.id=t.wallet_id WHERE t.reference_id=?`, sendID)
		t.Log("synthetic Send: one cancellation, zero actual, cash=10000, 2 matching mutations")
	})
}
