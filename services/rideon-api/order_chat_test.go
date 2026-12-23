package main

import (
	"os"
	"reflect"
	"strings"
	"testing"
)

func TestStage3ChatMessages(t *testing.T) {
	// The runner sets these only inside its socket-only, marked QA database.
	if os.Getenv("RIDEON_STAGE3_SOCKET") != "1" || os.Getenv("RIDEON_STAGE3_DB") == "" {
		t.Skip("requires the isolated Stage 3 socket QA runner")
	}
	secret := newUUIDv4()
	a, b := stage3PromoAPI(t, secret), stage3PromoAPI(t, secret)
	account := func(role string) (string, string) {
		id, jwt := a.user(role)
		t.Cleanup(func() { a.exec(`DELETE FROM users WHERE id=?`, id) })
		return id, jwt
	}
	customer, customerJWT := account("CUSTOMER")
	_, strangerJWT := account("CUSTOMER")
	oldUser, oldJWT := account("DRIVER")
	newUser, newJWT := account("DRIVER")
	oldDriver, newDriver := newUUIDv4(), newUUIDv4()
	for driver, user := range map[string]string{oldDriver: oldUser, newDriver: newUser} {
		a.exec(`INSERT INTO drivers(id,user_id,vehicle_brand,vehicle_plate) VALUES(?,?,'QA',?)`, driver, user, driver[:12])
	}
	order := func() string {
		id := newUUIDv4()
		a.exec(`INSERT INTO orders(id,order_code,service_type,customer_id,pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng)
			VALUES(?,?,'RIDE_MOTOR',?,'QA A',5,97,'QA B',5.1,97)`, id, strings.ReplaceAll(id, "-", ""), customer)
		t.Cleanup(func() { a.exec(`DELETE FROM orders WHERE id=?`, id) })
		return id
	}
	id, otherOrder := order(), order()
	legacy := newUUIDv4()
	a.exec(`INSERT INTO order_messages(id,order_id,sender_id,sender_role,message_text) VALUES(?,?,?,'CUSTOMER','unbound legacy')`, legacy, id, customer)
	for _, q := range []*orderQA{a, b} {
		if err := ensureOrderChatSchema(q.db); err != nil {
			t.Fatal(err)
		}
	}
	promoCheck(t, a.db, `SELECT chat_driver_id IS NULL AND client_message_id IS NULL FROM order_messages WHERE id=?`, legacy)

	path := "/" + id + "/messages"
	key := newUUIDv4()
	send := func(key, driver, text string) map[string]string {
		return map[string]string{"client_message_id": key, "driver_id": driver, "message": text}
	}
	expect := func(got qaResult, status int) map[string]any {
		t.Helper()
		if got.code != status {
			t.Fatalf("status=%d want=%d, body=%v", got.code, status, got.m)
		}
		return got.m
	}
	history := func(q *orderQA, jwt, driver string, version int, canSend bool) []any {
		t.Helper()
		m := expect(q.call(jwt, path, nil), 200)
		if m["order_id"] != id || m["customer_id"] != customer || m["driver_id"] != driver || m["order_version"] != float64(version) || m["can_send"] != canSend {
			t.Fatal(m)
		}
		return m["messages"].([]any)
	}
	assign := func(o, driver string) {
		a.exec(`UPDATE orders SET driver_id=?, status='DRIVER_ASSIGNED', order_version=order_version+1 WHERE id=?`, driver, o)
	}
	if len(history(a, customerJWT, "", 1, false)) != 0 {
		t.Fatal("unbound messages were exposed")
	}
	expect(a.call(customerJWT, path, send(key, oldDriver, "QA")), 409)
	assign(id, oldDriver)
	assign(otherOrder, oldDriver)
	expect(a.call(strangerJWT, path, nil), 403)
	expect(a.call(strangerJWT, path, send(key, oldDriver, "QA")), 403)
	expect(a.call(newJWT, path, nil), 403)
	expect(a.call(newJWT, path, send(key, oldDriver, "QA")), 403)

	body := send(key, oldDriver, " QA customer 🚗 ")
	body["sender_id"], body["sender_role"], body["sender_name"] = oldUser, "DRIVER", "Spoofed"
	// Two independent connections contend, then the client repeats because it did not receive an acknowledgement.
	replay, first := raceOrders(func() qaResult { return a.call(customerJWT, path, body) }, func() qaResult { return b.call(customerJWT, path, body) })
	created := expect(first, 201)
	saved := created["message"].(map[string]any)
	readReplay := expect(replay, 200)
	if created["replayed"] != false || readReplay["replayed"] != true || !reflect.DeepEqual(readReplay["message"], saved) ||
		saved["sender_id"] != customer || saved["sender_role"] != "CUSTOMER" || saved["sender_name"] != "QA" ||
		saved["message"] != "QA customer 🚗" || saved["order_id"] != id || saved["driver_id"] != oldDriver || saved["client_message_id"] != key {
		t.Fatal(created, readReplay)
	}
	retry := expect(b.call(customerJWT, path, send(key, oldDriver, "QA customer 🚗")), 200)
	if !reflect.DeepEqual(retry["message"], saved) {
		t.Fatal(retry)
	}
	expect(a.call(customerJWT, path, send(key, oldDriver, "Qa customer 🚗")), 409)
	driverMessage := expect(b.call(oldJWT, path, send(key, oldDriver, "QA driver")), 201)["message"].(map[string]any)
	if driverMessage["sender_id"] != oldUser || driverMessage["sender_role"] != "DRIVER" || driverMessage["id"] == saved["id"] {
		t.Fatal(driverMessage)
	}
	other := expect(b.call(customerJWT, "/"+otherOrder+"/messages", send(key, oldDriver, "QA elsewhere")), 201)["message"].(map[string]any)
	if other["id"] == saved["id"] || other["order_id"] != otherOrder {
		t.Fatal(other)
	}
	ownerRows := history(a, customerJWT, oldDriver, 2, true)
	if len(ownerRows) != 2 || !reflect.DeepEqual(ownerRows, history(b, oldJWT, oldDriver, 2, true)) {
		t.Fatal(ownerRows)
	}
	promoCheck(t, a.db, `SELECT COUNT(*)=1 FROM order_messages WHERE order_id=? AND sender_id=? AND client_message_id=?`, id, customer, key)

	// Messages are private to the assignment, even for the next legitimate driver.
	assign(id, newDriver)
	expect(a.call(oldJWT, path, nil), 403)
	expect(a.call(oldJWT, path, send(key, oldDriver, "QA driver")), 403)
	expect(a.call(customerJWT, path, send(key, oldDriver, "QA customer 🚗")), 409)
	expect(a.call(customerJWT, path, send(key, newDriver, "QA customer 🚗")), 409)
	if len(history(a, newJWT, newDriver, 3, true)) != 0 || len(history(a, customerJWT, newDriver, 3, true)) != 0 {
		t.Fatal("previous assignment leaked into current chat")
	}
	finalKey := newUUIDv4()
	finalBody := send(finalKey, newDriver, "QA close")
	final := expect(a.call(newJWT, path, finalBody), 201)["message"]
	a.exec(`UPDATE orders SET status='COMPLETED', order_version=order_version+1 WHERE id=?`, id)
	expect(a.call(newJWT, path, send(newUUIDv4(), newDriver, "QA late")), 409)
	if !reflect.DeepEqual(expect(b.call(newJWT, path, finalBody), 200)["message"], final) || len(history(b, customerJWT, newDriver, 4, false)) != 1 {
		t.Fatal("committed message should remain readable and replayable after close")
	}
	a.exec(`UPDATE users SET session_version=session_version+1 WHERE id=?`, newUser)
	expect(b.call(newJWT, path, nil), 401)
	expect(b.call(newJWT, path, finalBody), 401)
	a.exec(`UPDATE users SET status='SUSPENDED' WHERE id=?`, customer)
	expect(b.call(customerJWT, path, nil), 401)
}
