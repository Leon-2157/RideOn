package main

import "testing"

func TestStage3CashSendActual(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	t.Setenv("RIDEON_STAGE3_QA", "1")
	if err := ensurePaymentSchema(q.db); err != nil {
		t.Fatal(err)
	}
	if err := ensureSettlementSchema(q.db); err != nil {
		t.Fatal(err)
	}
	buyer, _ := q.user("CUSTOMER")
	user, driver := q.user("DRIVER")
	did, wid := newUUIDv4(), newUUIDv4()
	q.exec(`INSERT INTO drivers(id,user_id,vehicle_type,vehicle_plate,vehicle_brand) VALUES(?,?,'MOTOR',?,'QA')`, did, user, did[:12])
	q.exec(`INSERT INTO wallets(id,owner_type,owner_id,balance) VALUES(?,'DRIVER',?,10000)`, wid, did)
	q.exec(`INSERT INTO wallets(id,owner_type,owner_id,balance) VALUES(?,'PLATFORM','stage3-qa',0) ON DUPLICATE KEY UPDATE id=id`, newUUIDv4())
	for _, tc := range []struct{ actual, parking int64 }{{0, 0}, {30000, 2000}} {
		id := newUUIDv4()
		total := tc.actual + tc.parking + 10000
		q.exec(`INSERT INTO orders(id,order_code,service_type,customer_id,driver_id,status,pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng,delivery_fee,app_service_fee,talangan_est_amount,talangan_actual_amount,parking_fee,platform_commission_driver,total_customer_pay,idempotency_key,receipt_status) VALUES(?,?,'FLEX_SEND',?,?,'DELIVERED','QA A',5,97,'QA B',5.01,97,8000,2000,15000,?,?,400,?,?,'PENDING_APPROVAL')`, id, id[:12], buyer, did, tc.actual, tc.parking, total, newUUIDv4())
		confirm := func() qaResult {
			return q.call(driver, "/"+id+"/cash-confirmation", map[string]any{"order_version": 1, "received_amount": total})
		}
		if confirm().code != 409 {
			t.Fatal("unapproved Send receipt accepted")
		}
		// Fixture represents the final C06 receipt approved with this amount. This
		// test exercises settlement, not the upload or customer approval endpoint.
		q.exec(`UPDATE orders SET receipt_status='CONFIRMED' WHERE id=?`, id)
		if confirm().code != 200 {
			t.Fatal("final Send amount not accepted")
		}
		complete := func() qaResult { return q.call(driver, "/"+id+"/complete", map[string]any{}) }
		if complete().code != 200 || complete().code != 200 {
			t.Fatal("Send settlement/replay")
		}
		promoCheck(t, q.db, `SELECT driver_advance=? AND driver_parking=? AND cash_amount=? FROM order_settlement_posts WHERE order_id=?`, tc.actual, tc.parking, total, id)
		promoCheck(t, q.db, `SELECT COUNT(*)=1 AND SUM(amount)=-2400 FROM wallet_transactions WHERE reference_id=? AND wallet_id=?`, id, wid)
	}
	promoCheck(t, q.db, `SELECT balance=5200 FROM wallets WHERE id=?`, wid)
}

func TestStage3CashSettlement(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	t.Setenv("RIDEON_STAGE3_QA", "1")
	for range 2 {
		if err := ensurePaymentSchema(q.db); err != nil {
			t.Fatal(err)
		}
		if err := ensureSettlementSchema(q.db); err != nil {
			t.Fatal(err)
		}
	}
	_, buyer := q.user("CUSTOMER")
	user, driver := q.user("DRIVER")
	_, wrong := q.user("DRIVER")
	did := newUUIDv4()
	q.exec(`INSERT INTO drivers(id,user_id,vehicle_type,vehicle_plate,vehicle_brand) VALUES(?,?,'MOTOR',?,'QA')`, did, user, did[:12])
	dw := newUUIDv4()
	q.exec(`INSERT INTO wallets(id,owner_type,owner_id,balance) VALUES(?,'DRIVER',?,5000)`, dw, did)
	q.exec(`INSERT INTO wallets(id,owner_type,owner_id,balance) VALUES(?,'PLATFORM','stage3-qa',0) ON DUPLICATE KEY UPDATE id=id`, newUUIDv4())
	var before int64
	if err := q.db.QueryRow(`SELECT balance FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa'`).Scan(&before); err != nil {
		t.Fatal(err)
	}
	created := q.call(buyer, "", rideRequest())
	if created.code != 201 {
		t.Fatal(created)
	}
	id := created.m["id"].(string)
	q.exec(`UPDATE orders SET status='DELIVERED',driver_id=?,order_version=4 WHERE id=?`, did, id)
	q.db.SetMaxOpenConns(4)
	complete := func() qaResult { return q.call(driver, "/"+id+"/complete", map[string]any{}) }
	if complete().code != 409 {
		t.Fatal("delivery without cash evidence completed")
	}
	cash := func(tok string, amount int) qaResult {
		return q.call(tok, "/"+id+"/cash-confirmation", map[string]any{"order_version": 4, "received_amount": amount})
	}
	if cash(wrong, 10000).code != 403 || cash(buyer, 10000).code != 403 || cash(driver, 9999).code != 409 {
		t.Fatal("invalid cash confirmation accepted")
	}
	a, b := raceOrders(func() qaResult { return cash(driver, 10000) }, func() qaResult { return cash(driver, 10000) })
	if a.code != 200 || b.code != 200 || cash(driver, 9999).code != 409 {
		t.Fatal("cash confirmation race", a, b)
	}
	promoCheck(t, q.db, `SELECT status='DELIVERED' AND payment_status='PAID' AND order_version=5 FROM orders WHERE id=?`, id)
	trigger := "qa_s3_" + id[:8]
	q.exec(`CREATE TRIGGER ` + trigger + ` BEFORE INSERT ON wallet_transactions FOR EACH ROW BEGIN IF NEW.reference_id='` + id + `' AND NEW.tx_type='ORDER_EARNING' THEN SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='synthetic rollback'; END IF; END`)
	t.Cleanup(func() { q.exec(`DROP TRIGGER IF EXISTS ` + trigger) })
	if complete().code != 500 {
		t.Fatal("injected ledger failure not returned")
	}
	promoCheck(t, q.db, `SELECT (SELECT COUNT(*) FROM order_settlement_posts WHERE order_id=?)=0 AND (SELECT COUNT(*) FROM wallet_transactions WHERE reference_id=?)=0 AND (SELECT balance FROM wallets WHERE id=?)=5000 AND (SELECT total_trips FROM drivers WHERE id=?)=0`, id, id, dw, did)
	q.exec(`DROP TRIGGER ` + trigger)
	a, b = raceOrders(complete, complete)
	if a.code != 200 || b.code != 200 {
		t.Fatal(a, b)
	}
	promoCheck(t, q.db, `SELECT COUNT(*)=1 AND MIN(cash_amount)=10000 AND MIN(driver_delivery)=8000 AND MIN(driver_commission)=400 AND MIN(service_fee)=2000 FROM order_settlement_posts WHERE order_id=?`, id)
	promoCheck(t, q.db, `SELECT COUNT(*)=2 AND SUM(amount)=0 AND SUM(balance_before+amount=balance_after)=2 FROM wallet_transactions WHERE reference_id=?`, id)
	promoCheck(t, q.db, `SELECT (SELECT balance FROM wallets WHERE id=?)=2600 AND (SELECT balance FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa')=? AND (SELECT total_trips FROM drivers WHERE id=?)=1`, dw, before+2400, did)
	if q.call(wrong, "/"+id+"/financial", nil).code != 403 {
		t.Fatal("financial trace leaked")
	}
	got := q.call(buyer, "/"+id+"/financial", nil)
	if got.code != 200 || got.m["settlement_posted"] != true || got.m["cash_confirmed"] != true || got.m["wallet_entries"] != nil {
		t.Fatal("invalid customer financial summary", got)
	}
}
