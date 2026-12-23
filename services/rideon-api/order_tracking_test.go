package main

import (
	"bytes"
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestStage4Tracking(t *testing.T) {
	secret := newUUIDv4()
	a, b := stage3PromoAPI(t, secret), stage3PromoAPI(t, secret)
	a.negativeBalanceLimit, b.negativeBalanceLimit = 20000, 20000
	owner, customer := promoActor(a, "CUSTOMER")
	_, stranger := promoActor(a, "CUSTOMER")
	newDriver := func() (string, string) {
		u, jwt := promoActor(a, "DRIVER")
		d := newUUIDv4()
		a.exec(`INSERT INTO drivers(id,user_id,vehicle_brand,vehicle_plate,is_online,last_lat,last_lng) VALUES(?,?,'QA',?,1,5.1,97.1)`, d, u, d[:12])
		a.exec(`INSERT INTO wallets(id,owner_type,owner_id,balance) VALUES(?,'DRIVER',?,5000)`, newUUIDv4(), d)
		t.Cleanup(func() { a.exec(`DELETE FROM wallets WHERE owner_type='DRIVER' AND owner_id=?`, d) })
		return d, jwt
	}
	d1, j1 := newDriver()
	d2, j2 := newDriver()
	id := newUUIDv4()
	a.exec(`INSERT INTO orders(id,order_code,service_type,customer_id,pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng,status,offer_expires_at,vehicle_type,talangan_est_amount,payment_method,payment_status)
	 VALUES(?,?,'RIDE_MOTOR',?,'QA A',5,97,'QA B',5.1,97,'SEARCHING_DRIVER',NOW()+INTERVAL 2 MINUTE,'MOTOR',0,'QRIS','PAID')`, id, strings.ReplaceAll(id, "-", ""), owner)
	t.Cleanup(func() { a.exec(`DELETE FROM orders WHERE id=?`, id) })
	assert := func(got qaResult, status int) map[string]any {
		t.Helper()
		if got.code != status {
			t.Fatalf("status %d, want %d: %v", got.code, status, got.m)
		}
		return got.m
	}
	write := func(jwt, driver, suffix string, body map[string]any) qaResult {
		var out map[string]any
		raw, _ := json.Marshal(body)
		r := httptest.NewRequest("POST", "/v1/drivers/"+driver+suffix, bytes.NewReader(raw))
		r.Header.Set("Authorization", "Bearer "+jwt)
		w := httptest.NewRecorder()
		a.handleDriverSubtree(w, r)
		_ = json.Unmarshal(w.Body.Bytes(), &out)
		return qaResult{w.Code, out}
	}
	path := "/" + id + "/tracking"
	if row := assert(a.call(customer, path, nil), 200); row["presence"] != "UNKNOWN" || row["location"] != nil {
		t.Fatal(row)
	}
	assert(a.call(stranger, path, nil), 404)
	assert(a.call(j1, path, nil), 403)
	if orders := assert(a.call(j1, "?available=true", nil), 200)["orders"].([]any); len(orders) != 0 {
		t.Fatal("legacy flag is not presence")
	}
	assert(write(j2, d1, "/status", map[string]any{"is_online": true}), 403)
	for jwt, driver := range map[string]string{j1: d1, j2: d2} {
		assert(write(jwt, driver, "/status", map[string]any{"is_online": true}), 200)
	}
	if orders := assert(a.call(j1, "?available=true", nil), 200)["orders"].([]any); len(orders) == 0 {
		t.Fatal("online driver did not receive the QA offer")
	}
	accept := "/" + id + "/accept-driver"
	winner, loser := raceOrders(func() qaResult { return a.call(j1, accept, map[string]any{}) }, func() qaResult { return b.call(j2, accept, map[string]any{}) })
	accepted := assert(winner, 200)["driver_id"].(string)
	assert(loser, 409)
	oldJWT, newJWT, newID := j1, j2, d2
	if accepted == d2 {
		oldJWT, newJWT, newID = j2, j1, d1
	}
	if row := assert(a.call(customer, path, nil), 200); row["presence"] != "ONLINE" || row["location"] != nil {
		t.Fatal(row)
	}
	sample := func(lat float64, at time.Time) map[string]any {
		return map[string]any{"location": map[string]any{"order_id": id, "lat": lat, "lng": 97.4, "accuracy_m": 5, "observed_at": at.UTC()}}
	}
	at := time.Now()
	assert(write(newJWT, newID, "/tracking", sample(5.1, at)), 409)
	assert(write(oldJWT, accepted, "/tracking", sample(5.3, at)), 200)
	if loc := assert(a.call(customer, path, nil), 200)["location"].(map[string]any); loc["lat"] != 5.3 || loc["observed_at"] != trackingTime(at.UnixMilli()) {
		t.Fatal(loc)
	}
	adminPoint := func(driver string) map[string]any {
		t.Helper()
		w := httptest.NewRecorder()
		a.handleAdminMap(w, httptest.NewRequest("GET", "/v1/admin/map", nil))
		var out map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &out); w.Code != 200 || err != nil {
			t.Fatal(w.Code, err)
		}
		if points, ok := out["points"].([]any); ok {
			for _, item := range points {
				p := item.(map[string]any)
				if p["id"] == driver && p["kind"] == "driver" {
					return p
				}
			}
		}
		return nil
	}
	if p := adminPoint(accepted); p["latitude"] != 5.3 || p["location_updated_at"] != trackingTime(at.UnixMilli()) {
		t.Fatal(p)
	}
	if p := adminPoint(newID); p != nil {
		t.Fatal("admin map used legacy GPS")
	}
	// Arrival order cannot turn a late GPS sample into current position.
	assert(write(oldJWT, accepted, "/tracking", sample(5.5, at)), 200)
	if loc := assert(a.call(customer, path, nil), 200)["location"].(map[string]any); loc["lat"] != 5.3 {
		t.Fatal(loc)
	}
	a.exec(`UPDATE orders SET accepted_at=NOW()-INTERVAL 5 MINUTE WHERE id=?`, id)
	a.exec(`UPDATE drivers SET tracking_position_ms=? WHERE id=?`, time.Now().Add(-3*time.Minute).UnixMilli(), accepted)
	if row := assert(a.call(customer, path, nil), 200); row["presence"] != "ONLINE" || row["location"] != nil || row["location_status"] != "STALE" {
		t.Fatal(row)
	}
	if p := adminPoint(accepted); p != nil {
		t.Fatal("admin map used stale GPS")
	}
	a.exec(`UPDATE drivers SET tracking_heartbeat_ms=? WHERE id=?`, time.Now().Add(-time.Minute).UnixMilli(), accepted)
	if row := assert(a.call(customer, path, nil), 200); row["presence"] != "OFFLINE" || row["location"] != nil {
		t.Fatal(row)
	}
	assert(write(oldJWT, accepted, "/tracking", map[string]any{}), 200)
	a.exec(`UPDATE orders SET driver_id=?,accepted_at=NOW(),order_version=order_version+1 WHERE id=?`, newID, id)
	assert(write(oldJWT, accepted, "/tracking", sample(5.3, time.Now())), 409)
	if row := assert(a.call(customer, path, nil), 200); row["driver_id"] != newID || row["location"] != nil {
		t.Fatal(row)
	}
	assert(write(newJWT, newID, "/tracking", sample(5.4, time.Now())), 200)
	assert(write(newJWT, newID, "/status", map[string]any{"is_online": false}), 200)
	assert(write(newJWT, newID, "/tracking", map[string]any{}), 409)
	if row := assert(a.call(customer, path, nil), 200); row["presence"] != "OFFLINE" || row["location"] != nil {
		t.Fatal(row)
	}
	a.exec(`UPDATE orders SET status='CANCELLED',order_version=order_version+1 WHERE id=?`, id)
	if row := assert(a.call(customer, path, nil), 200); row["status"] != "CANCELLED" || row["location"] != nil {
		t.Fatal(row)
	}
}
