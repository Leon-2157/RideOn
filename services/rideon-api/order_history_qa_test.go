package main

import (
	"net/url"
	"slices"
	"sort"
	"strings"
	"testing"
)

func c10Result(t *testing.T, r qaResult, status int) map[string]any {
	t.Helper()
	if r.code != status {
		t.Fatalf("status %d, want %d: %v", r.code, status, r.m)
	}
	return r.m
}

func c10Order(q *orderQA, owner, service, status, method, paid string, total int) string {
	id := newUUIDv4()
	vehicle := "MOTOR"
	if service == "RIDE_MOBIL" {
		vehicle = "MOBIL"
	}
	q.exec(`INSERT INTO orders(id,order_code,customer_id,service_type,vehicle_type,status,payment_method,payment_status,total_customer_pay,
		pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng)
		VALUES(?,?,?,?,?,?,?,?,?,'Approved pickup',5.1,97.1,'Approved dropoff',5.11,97.11)`,
		id, strings.ReplaceAll(id, "-", ""), owner, service, vehicle, status, method, paid, total)
	return id
}

func c10Partners(q *orderQA) (driver, driverToken, user, plate, store, storeToken string) {
	user, driverToken = promoActor(q, "DRIVER")
	driver, plate = newUUIDv4(), user[:16]
	q.exec(`UPDATE users SET name='Driver when accepted',avatar_url='/uploads/driver-original.png' WHERE id=?`, user)
	q.exec(`INSERT INTO drivers(id,user_id,vehicle_brand,vehicle_plate,is_online,tracking_heartbeat_ms)
		VALUES(?,?,'Original motor',?,1,UNIX_TIMESTAMP(NOW(3))*1000)`, driver, user, plate)
	shop, storeToken := promoActor(q, "STORE")
	store = newUUIDv4()
	q.exec(`INSERT INTO stores(id,user_id,store_name,address,lat,lng,open_time,close_time,logo_url)
		VALUES(?,?,'Original shop','QA A',5.1,97.1,'00:00','00:00','/uploads/logo-original.png')`, store, shop)
	return
}

func TestStage4OrderHistoryPagination(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	owner, token := promoActor(q, "CUSTOMER")
	otherID, other := promoActor(q, "CUSTOMER")
	_, admin := promoActor(q, "ADMIN")
	_, driver := promoActor(q, "DRIVER")
	_, store := promoActor(q, "STORE")
	original := c10Result(t, q.call(token, "?history=true", nil), 200)
	if rows, ok := original["orders"].([]any); !ok || len(rows) != 0 || original["next_cursor"] != nil {
		t.Fatal(original)
	}
	c10Order(q, otherID, "RIDE_MOTOR", "COMPLETED", "CASH", "PAID", 10000)
	type fixtureOrder struct {
		id, service, status string
		second              int
	}
	var all []fixtureOrder
	add := func(service, status, method, pay string, second int) string {
		id := c10Order(q, owner, service, status, method, pay, 10000)
		q.exec(`UPDATE orders SET created_at=DATE_ADD('2026-12-18 03:01:00',INTERVAL ? SECOND) WHERE id=?`, second, id)
		all = append(all, fixtureOrder{id, service, status, second})
		return id
	}
	services := []string{"RIDE_MOTOR", "FLEX_FOOD", "RIDE_MOBIL", "FLEX_SEND"}
	terminal := []string{"COMPLETED", "CANCELLED", "TALANGAN_CLAIMED"}
	for i := range 129 {
		add(services[i%len(services)], terminal[i%len(terminal)], "CASH", "UNPAID", i%3)
	}
	pending := add("RIDE_MOTOR", "CREATED", "QRIS", "PENDING", 4)
	paid := add("RIDE_MOBIL", "CREATED", "QRIS", "PAID", 4)
	unpaid := add("FLEX_FOOD", "CREATED", "QRIS", "UNPAID", 4)
	add("FLEX_SEND", "DELIVERED", "CASH", "UNPAID", 4)
	key := newUUIDv4()
	q.exec(`UPDATE orders SET idempotency_key=? WHERE id=?`, key, pending)
	sort.Slice(all, func(i, j int) bool {
		if all[i].second != all[j].second {
			return all[i].second > all[j].second
		}
		return all[i].id > all[j].id
	})
	collect := func(scope, service string) ([]string, string) {
		t.Helper()
		filters := url.Values{"history": {"true"}, "scope": {scope}, "service": {service}, "customer_id": {otherID}}
		var got []string
		var first string
		for page := 0; page < 15; page++ {
			out := c10Result(t, q.call(token, "?"+filters.Encode(), nil), 200)
			orders := out["orders"].([]any)
			if len(orders) > 20 || (out["next_cursor"] != nil && len(orders) != 20) {
				t.Fatalf("invalid page %d: %d orders", page, len(orders))
			}
			for _, raw := range orders {
				o := raw.(map[string]any)
				if o["customer_id"] != owner || o["items"] == nil {
					t.Fatal(o)
				}
				if o["id"] == pending && (o["status"] != "CREATED" || o["payment_status"] != "PENDING" || o["idempotency_key"] != key) {
					t.Fatal("pending QRIS is not resumable", o)
				}
				got = append(got, o["id"].(string))
			}
			if out["next_cursor"] == nil {
				return got, first
			}
			next := out["next_cursor"].(string)
			if next == "" || next == filters.Get("cursor") {
				t.Fatal("cursor did not advance")
			}
			if page == 0 {
				first = next
			}
			filters.Set("cursor", next)
		}
		t.Fatal("pagination did not terminate")
		return nil, ""
	}
	want := func(keep func(fixtureOrder) bool) []string {
		var ids []string
		for _, order := range all {
			if keep(order) {
				ids = append(ids, order.id)
			}
		}
		return ids
	}
	got, first := collect("ALL", "")
	if expected := want(func(fixtureOrder) bool { return true }); len(got) <= 100 || !slices.Equal(got, expected) {
		t.Fatalf("all pages did not preserve keyset ordering: got %d vs %d", len(got), len(expected))
	}
	for _, tc := range []struct {
		scope, service string
		keep           func(fixtureOrder) bool
	}{
		{"ACTIVE", "", func(f fixtureOrder) bool { return !slices.Contains(terminal, f.status) }},
		{"HISTORY", "FLEX_RIDE", func(f fixtureOrder) bool {
			return slices.Contains(terminal, f.status) && strings.HasPrefix(f.service, "RIDE_")
		}},
		{"ACTIVE", "FLEX_FOOD", func(f fixtureOrder) bool { return f.id == unpaid }},
		{"HISTORY", "FLEX_SEND", func(f fixtureOrder) bool { return f.service == "FLEX_SEND" && f.status != "DELIVERED" }},
	} {
		got, _ := collect(tc.scope, tc.service)
		if !slices.Equal(got, want(tc.keep)) {
			t.Fatalf("bad %s/%s results: %v", tc.scope, tc.service, got)
		}
	}
	if !slices.Contains(got, paid) || !slices.Contains(got, pending) || !slices.Contains(got, unpaid) {
		t.Fatal("history omitted an active QRIS order")
	}
	for _, wrong := range []string{admin, driver, store} {
		c10Result(t, q.call(wrong, "?history=true", nil), 403)
	}
	c10Result(t, q.call("", "?history=true", nil), 401)
	c10Result(t, q.call(other, "?history=true&cursor="+first, nil), 400)
	c10Result(t, q.call(token, "?history=true&scope=HISTORY&cursor="+first, nil), 400)
	old := c10Result(t, q.call(token, "?history=false", nil), 200)
	if _, exists := old["next_cursor"]; exists || len(old["orders"].([]any)) != 100 {
		t.Fatal("legacy order list changed")
	}
	journal := c10Result(t, q.call(token, "?active=true&idempotency_key="+key, nil), 200)["orders"].([]any)
	if len(journal) != 1 || journal[0].(map[string]any)["id"] != pending {
		t.Fatal("legacy active journal cannot resume pending QRIS", journal)
	}
	q.exec(`UPDATE users SET session_version=session_version+1 WHERE id=?`, owner)
	c10Result(t, q.call(token, "?history=true", nil), 401)
}

func TestStage4OrderReceiptSnapshots(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	q.negativeBalanceLimit = 20000
	_, coupon := promoFixture(q, 1)
	driver, driverToken, driverUser, plate, store, storeToken := c10Partners(q)
	buyer, token := promoActor(q, "CUSTOMER")
	_, other := promoActor(q, "CUSTOMER")
	menu := newUUIDv4()
	q.exec(`INSERT INTO store_menus(id,store_id,name,price,stock,customization_json)
		VALUES(?,?,'Original dish',1000,2,'{"variant_group":{"required":true,"options":[{"label":"Large","price":200}]},"addons":[{"label":"Extra","price":300}]}')`, menu, store)
	body := rideRequest()
	body["service_type"], body["store_id"], body["items_subtotal"], body["expected_total"] = "FLEX_FOOD", store, 3000, 12500
	body["promo_code"], body["notes"] = coupon, "Approved address note"
	body["items"] = []map[string]any{{"menu_id": menu, "item_name": "Original dish", "unit_price": 1500, "qty": 2,
		"variant": "Large", "addons": []string{"Extra"}, "notes": "kitchen"}}
	food := c10Result(t, q.fixtureOrder(token, body), 201)["id"].(string)
	c10Result(t, q.call(storeToken, "/"+food+"/store-confirm", map[string]any{}), 200)
	c10Result(t, q.call(driverToken, "/"+food+"/accept-driver", map[string]any{}), 200)
	promoCheck(t, q.db, `SELECT driver_id=? AND driver_snapshot_id=driver_id AND driver_name_snapshot='Driver when accepted'
		AND driver_plate_snapshot=? AND driver_brand_snapshot='Original motor' FROM orders WHERE id=?`, driver, plate, food)
	q.exec(`UPDATE store_menus SET name='Live dish',price=75000 WHERE id=?`, menu)
	q.exec(`UPDATE stores SET store_name='Live shop',address='Live address',logo_url='/uploads/live.png' WHERE id=?`, store)
	q.exec(`UPDATE users SET name='Live driver',avatar_url='/uploads/live.png' WHERE id=?`, driverUser)
	q.exec(`UPDATE drivers SET vehicle_plate=?,vehicle_brand='Live motor' WHERE id=?`, "NEW-"+plate, driver)
	// Model a terminal receipt without invoking settlement for unsupported CASH FlexFood.
	q.exec(`UPDATE orders SET status='COMPLETED',payment_status='PAID',completed_at='2026-12-18 01:00:00' WHERE id=?`, food)
	legacy := c10Order(q, buyer, "FLEX_FOOD", "COMPLETED", "CASH", "PAID", 12000)
	q.exec(`UPDATE orders SET driver_id=?,store_id=? WHERE id=?`, driver, store, legacy)
	ensureOrderQASchema(t, q.db)
	promoCheck(t, q.db, `SELECT driver_snapshot_id IS NULL AND driver_name_snapshot IS NULL AND store_snapshot IS NULL AND completed_at IS NULL FROM orders WHERE id=?`, legacy)

	unknown := c10Order(q, buyer, "FLEX_SEND", "CANCELLED", "CASH", "UNPAID", 25000)
	zero := c10Order(q, buyer, "FLEX_SEND", "COMPLETED", "CASH", "PAID", 10000)
	positive := c10Order(q, buyer, "FLEX_SEND", "COMPLETED", "CASH", "PAID", 45000)
	q.exec(`UPDATE orders SET talangan_est_amount=15000 WHERE id IN (?,?)`, unknown, zero)
	q.exec(`UPDATE orders SET receipt_status='CONFIRMED',delivery_fee=8000,app_service_fee=2000,extra_stop_fee=0,
		receipts='[{"location_index":0,"actual_amount":0,"parking_fee":0,"notes":"not available"}]' WHERE id=?`, zero)
	proof, parkingProof := "/v1/media/private/qa-receipt", "/v1/media/private/qa-parking"
	q.exec(`UPDATE orders SET receipt_status='CONFIRMED',extra_stops=1,extra_stop_fee=3000,delivery_fee=11000,app_service_fee=2000,
		talangan_actual_amount=30000,parking_fee=2000,receipt_photo_url=?,parking_photo_url=?,
		shopping_locations=JSON_ARRAY(JSON_OBJECT('name','Approved pickup'),JSON_OBJECT('name','Approved second stop')),
		receipts=JSON_ARRAY(JSON_OBJECT('location_index',0,'actual_amount',30000,'parking_fee',2000,'receipt_photo_url',?,'parking_photo_url',?),
		JSON_OBJECT('location_index',1,'actual_amount',0,'parking_fee',0)) WHERE id=?`, proof, parkingProof, proof, parkingProof, positive)
	q.exec(`INSERT INTO order_items(id,order_id,line_no,item_name,unit,location_index,unit_price,qty,subtotal,notes)
		VALUES(?,?,0,'Rice','kg',0,15000,2,30000,'first stop'),(?,?,1,'Rice','bag',1,0,1,0,'second stop')`, newUUIDv4(), positive, newUUIDv4(), positive)

	assertReceipts := func(read func(string) map[string]any) {
		t.Helper()
		f := read(food)
		if f["store_name"] != "Original shop" || f["driver_name"] != "Driver when accepted" || f["driver_vehicle_plate"] != plate ||
			f["driver_vehicle_brand"] != "Original motor" || f["vehicle_type"] != "MOTOR" || f["store_address"] != "QA A" ||
			f["pickup_address"] != "QA A" || f["dropoff_address"] != "QA B" || f["notes"] != "Approved address note" ||
			f["items_subtotal"] != float64(3000) || f["delivery_fee"] != float64(8000) || f["app_service_fee"] != float64(2000) ||
			f["discount_amount"] != float64(500) || f["promo_code"] != coupon || f["total_customer_pay"] != float64(12500) ||
			f["completed_at"] == nil || f["driver_avatar_url"] != "" || f["store_logo_url"] != "" {
			t.Fatal(f)
		}
		item := f["items"].([]any)[0].(map[string]any)
		if item["item_name"] != "Original dish" || item["unit_price"] != float64(1500) || item["subtotal"] != float64(3000) ||
			item["variant"] != "Large" || item["addons"].([]any)[0] != "Extra" || item["notes"] != "Large · Extra · kitchen" {
			t.Fatal(item)
		}
		old := read(legacy)
		if old["store_name"] != "" || old["driver_name"] != "" || old["driver_vehicle_plate"] != "" || old["driver_vehicle_brand"] != "" ||
			old["store_address"] != "Approved pickup" || old["completed_at"] != nil {
			t.Fatal(old)
		}
		z, u, p := read(zero), read(unknown), read(positive)
		if z["actual_reported"] != true || z["talangan_actual_amount"] != float64(0) || z["parking_fee"] != float64(0) || z["total_customer_pay"] != float64(10000) ||
			u["actual_reported"] != false || u["talangan_actual_amount"] != nil || u["parking_fee"] != nil || u["total_customer_pay"] != float64(25000) {
			t.Fatal(z, u)
		}
		if p["talangan_actual_amount"] != float64(30000) || p["parking_fee"] != float64(2000) || p["extra_stop_fee"] != float64(3000) ||
			p["total_customer_pay"] != float64(45000) || p["receipt_photo_url"] != proof || p["parking_photo_url"] != parkingProof ||
			len(p["shopping_locations"].([]any)) != 2 || p["receipts"].([]any)[0].(map[string]any)["parking_photo_url"] != parkingProof {
			t.Fatal(p)
		}
		items := p["items"].([]any)
		if len(items) != 2 || items[0].(map[string]any)["unit"] != "kg" || items[1].(map[string]any)["unit"] != "bag" ||
			items[1].(map[string]any)["location_index"] != float64(1) || items[0].(map[string]any)["notes"] != "first stop" {
			t.Fatal(items)
		}
	}
	assertReceipts(func(id string) map[string]any { return c10Result(t, q.call(token, "/"+id, nil), 200) })
	c10Result(t, q.call(other, "/"+food, nil), 403)
	history := make(map[string]map[string]any)
	for _, raw := range c10Result(t, q.call(token, "?history=true&scope=HISTORY", nil), 200)["orders"].([]any) {
		row := raw.(map[string]any)
		history[row["id"].(string)] = row
	}
	assertReceipts(func(id string) map[string]any { return history[id] })
}

func TestStage4OrderReceiptPayments(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	t.Setenv("RIDEON_STAGE3_QA", "0") // Persisted evidence remains readable with financial writers disabled.
	driver, _, _, _, _, _ := c10Partners(q)
	buyer, token := promoActor(q, "CUSTOMER")
	cancelPaid := c10Order(q, buyer, "FLEX_FOOD", "CANCELLED", "QRIS", "PAID", 12000)
	cancelUnpaid := c10Order(q, buyer, "FLEX_FOOD", "CANCELLED", "QRIS", "UNPAID", 12000)
	pending := c10Order(q, buyer, "RIDE_MOTOR", "CREATED", "QRIS", "PENDING", 12000)
	createdPaid := c10Order(q, buyer, "RIDE_MOTOR", "CREATED", "QRIS", "PAID", 12000)
	refunded := c10Order(q, buyer, "RIDE_MOTOR", "CANCELLED", "QRIS", "REFUNDED", 12000)
	cash := c10Order(q, buyer, "RIDE_MOTOR", "COMPLETED", "CASH", "PAID", 10000)
	zero := c10Order(q, buyer, "RIDE_MOTOR", "COMPLETED", "QRIS", "PAID", 0)
	q.exec(`UPDATE orders SET discount_amount=10000,idempotency_key=? WHERE id=?`, newUUIDv4(), zero)
	q.exec(`UPDATE orders SET driver_id=? WHERE id=?`, driver, cash)
	q.exec(`INSERT INTO order_cash_receipts(order_id,driver_id,order_version,amount) VALUES(?,?,1,10000)`, cash, driver)
	t.Cleanup(func() { q.exec(`DELETE FROM order_cash_receipts WHERE order_id=?`, cash) })
	addEvent := func(order, disposition string) string {
		id := newUUIDv4()
		q.exec(`INSERT INTO order_payment_inbox(event_id,order_id,attempt_id,reference_id,user_id,order_version,environment,
			base_amount,payable_amount,received_amount,received_at,disposition,reason) VALUES(?,?,?,?,?,1,'qa',12000,12003,12003,
			'2026-12-18 00:00:00',?,'QA')`, id, order, newUUIDv4(), newUUIDv4(), buyer, disposition)
		t.Cleanup(func() {
			q.exec(`DELETE FROM order_refund_operations WHERE payment_event_id=?`, id)
			q.exec(`DELETE FROM order_refund_cases WHERE payment_event_id=?`, id)
			q.exec(`DELETE FROM order_payment_inbox WHERE event_id=?`, id)
		})
		return id
	}
	applied := addEvent(cancelPaid, "APPLIED")
	addEvent(createdPaid, "APPLIED")
	read := func(id string) map[string]any { return c10Result(t, q.call(token, "/"+id, nil), 200) }
	for _, tc := range []struct {
		id, orderStatus, paymentStatus string
		refund                         any
	}{
		{cancelPaid, "CANCELLED", "PAID", "UNKNOWN"}, {cancelUnpaid, "CANCELLED", "UNPAID", nil},
		{pending, "CREATED", "PENDING", nil}, {createdPaid, "CREATED", "PAID", nil}, {refunded, "CANCELLED", "REFUNDED", "UNKNOWN"},
	} {
		o := read(tc.id)
		if o["status"] != tc.orderStatus || o["payment_status"] != tc.paymentStatus || o["payment_method"] != "QRIS" || o["refund_status"] != tc.refund {
			t.Fatal(o)
		}
	}
	if got := read(cash)["payment_evidence"].(map[string]any); got["source"] != "CASH_RECEIPT" || got["received_amount"] != float64(10000) {
		t.Fatal(got)
	}
	if got := read(zero); got["payment_outcome"] != "ZERO_DUE" || got["payment_evidence"] != nil || got["total_customer_pay"] != float64(0) {
		t.Fatal(got)
	}
	q.exec(`INSERT INTO order_refund_cases(payment_event_id,order_id,reason,state) VALUES(?,?,'QA','PROCESSING')`, applied, cancelPaid)
	if got := read(cancelPaid); got["refund_status"] != "PROCESSING" || got["payment_status"] != "PAID" {
		t.Fatal(got)
	}
	q.exec(`UPDATE order_refund_cases SET state='SUCCESS_SIMULATED' WHERE payment_event_id=?`, applied)
	if got := read(cancelPaid); got["refund_status"] != "UNKNOWN" {
		t.Fatal("simulator status alone is not proof", got)
	}
	q.exec(`INSERT INTO order_refund_operations(payment_event_id,requested_by,amount,simulator_reference,confirmed_at)
		VALUES(?,?,12003,?,'2026-12-18 01:00:00')`, applied, buyer, newUUIDv4())
	if got := read(cancelPaid); got["refund_status"] != "SUCCESS_SIMULATED" || got["payment_status"] != "PAID" {
		t.Fatal(got)
	}
	qr := read(cancelPaid)["payment_evidence"].(map[string]any)
	if qr["source"] != "QRIS_INBOX" || qr["base_amount"] != float64(12000) || qr["received_amount"] != float64(12003) ||
		qr["unique_code"] != float64(3) || qr["simulated"] != true || read(pending)["payment_evidence"] != nil {
		t.Fatal(qr)
	}
	listed := false
	for _, raw := range c10Result(t, q.call(token, "?history=true", nil), 200)["orders"].([]any) {
		o := raw.(map[string]any)
		if o["id"] == cancelPaid {
			listed = true
			if o["refund_status"] != "SUCCESS_SIMULATED" || o["payment_status"] != "PAID" {
				t.Fatal(o)
			}
		}
	}
	if !listed {
		t.Fatal("cancelled paid order missing from history")
	}
	late := addEvent(cancelPaid, "REVIEW")
	q.exec(`INSERT INTO order_refund_cases(payment_event_id,order_id,reason) VALUES(?,?,'QA')`, late, cancelPaid)
	if got := read(cancelPaid); got["refund_status"] != "REVIEW" || got["payment_status"] != "PAID" {
		t.Fatal("unresolved event must not be hidden by a different simulated refund", got)
	}
}
