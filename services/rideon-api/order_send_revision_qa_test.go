package main

import (
	"encoding/json"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestStage2SendReceiptRevision(t *testing.T) {
	q := stage2(t)
	if err := ensurePrivateMediaSchema(q.db); err != nil {
		t.Fatal(err)
	}
	q.uploadsDir = t.TempDir()
	root := t.TempDir()
	t.Setenv("PRIVATE_UPLOADS_DIR", root)
	_, owner := q.user("CUSTOMER")
	_, other := q.user("CUSTOMER")
	driver, stranger := q.driver(), q.driver()
	want := func(r qaResult, code int) map[string]any {
		t.Helper()
		if r.code != code {
			t.Fatalf("status %d, want %d", r.code, code)
		}
		return r.m
	}
	body := rideRequest()
	body["service_type"], body["talangan_est_amount"], body["expected_total"] = "FLEX_SEND", 15000, 25000
	body["shopping_locations"] = []any{map[string]any{"name": "QA A", "lat": 5.1, "lng": 97.1}}
	body["items"] = []any{map[string]any{"item_name": "Jeruk", "unit": "kg", "qty": 1, "unit_price": 15000, "location_index": 0}}
	id := want(q.call(owner, "", body), 201)["id"].(string)
	path := "/" + id
	want(q.accept(driver, id)(), 200)
	move := func(status string) qaResult {
		return q.call(driver, path+"/status", map[string]string{"status": status})
	}
	want(move("DRIVER_AT_PICKUP"), 200)
	read := func(token string) map[string]any { return want(q.call(token, path, nil), 200) }
	version := int(read(driver)["order_version"].(float64))
	check := func(status string, total int, proposal any) map[string]any {
		t.Helper()
		var detail map[string]any
		for _, token := range []string{owner, driver} {
			detail = read(token)
			if detail["order_version"] != float64(version) || detail["receipt_status"] != status ||
				detail["total_customer_pay"] != float64(total) || detail["proposed_total"] != proposal ||
				detail["payment_status"] != "UNPAID" || len(detail["receipts"].([]any)) != 1 {
				t.Fatalf("unexpected %s snapshot at version %d", status, version)
			}
		}
		return detail
	}
	upload := func(purpose string) string {
		r := privateTestUpload(t, privateMediaPath, driver, purpose, id, privateTestPNG(t))
		w := privateTestCall(t, q.handlePrivateMedia, r, 201)
		var data map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &data); err != nil {
			t.Fatal(err)
		}
		return data["url"].(string)
	}
	submit := func(token string, v int, row map[string]any) qaResult {
		req := map[string]any{"receipts": []any{row}}
		if v > 0 {
			req["order_version"] = v
		}
		return q.call(token, path+"/flexsend-receipt", req)
	}
	decide := func(token, action string, v, amount int) qaResult {
		return q.call(token, path+"/"+action+"-receipt", map[string]int{"order_version": v, "proposed_total": amount})
	}
	privateTestCall(t, q.handlePrivateMedia, privateTestUpload(t, privateMediaPath, driver, "order_receipt", id, []byte("broken")), 415)
	photo, parking := upload("order_receipt"), upload("order_parking")
	first := map[string]any{"location_index": 0, "actual_amount": 16000, "parking_fee": 1000, "receipt_photo_url": photo, "parking_photo_url": parking}
	zero := map[string]any{"location_index": 0, "actual_amount": 0, "parking_fee": 0}
	want(submit(driver, version, first), 200)
	version++
	check("PENDING_APPROVAL", 25000, float64(27000))
	want(submit(driver, version, zero), 409)
	want(decide(other, "reject", version, 27000), 403)
	want(decide(driver, "reject", version, 27000), 403)
	want(decide(owner, "reject", version-1, 27000), 409)
	want(decide(owner, "reject", version, 27001), 409)
	want(decide(owner, "approve", version, 27001), 409)
	want(decide(other, "escalate", version, 27000), 403)
	want(decide(stranger, "escalate", version, 27000), 403)
	want(decide(owner, "escalate", version-1, 27000), 409)
	help := func() qaResult { return decide(driver, "escalate", version, 27000) }
	a, b := raceOrders(help, help)
	if want(a, 200)["ticket_id"] == nil || a.m["ticket_id"] != want(b, 200)["ticket_id"] {
		t.Fatal("help retry created another ticket")
	}
	check("PENDING_APPROVAL", 25000, float64(27000))
	want(move("IN_TRANSIT"), 409)
	want(decide(owner, "reject", version, 27000), 200)
	version++
	check("REJECTED", 25000, float64(27000))
	want(move("IN_TRANSIT"), 409)
	want(decide(owner, "escalate", version, 27000), 200)
	want(decide(owner, "reject", version-1, 27000), 409)
	want(decide(owner, "approve", version, 27000), 409)
	want(submit(stranger, version, zero), 403)
	want(submit(driver, 0, first), 409)
	want(submit(driver, 0, zero), 409)
	want(submit(driver, version-1, zero), 409)
	want(submit(driver, version, map[string]any{"location_index": 0, "actual_amount": 1, "parking_fee": 0, "receipt_photo_url": parking}), 400)
	check("REJECTED", 25000, float64(27000))

	// Even below the estimate and with no note or surcharge the revision waits.
	replacement := upload("order_receipt")
	second := map[string]any{"location_index": 0, "actual_amount": 12000, "parking_fee": 0, "receipt_photo_url": replacement}
	revise := func() qaResult { return submit(driver, version, second) }
	a, b = raceOrders(revise, revise)
	want(a, 200)
	want(b, 409)
	version++
	check("PENDING_APPROVAL", 25000, float64(22000))
	if err := os.Truncate(filepath.Join(root, privateMediaIDFromURL(replacement)), 33); err != nil {
		t.Fatal(err)
	}
	want(decide(owner, "approve", version, 22000), 409)
	want(decide(owner, "reject", version, 22000), 200)
	version++
	want(submit(driver, version, second), 409)
	second["actual_amount"] = 11000
	want(submit(driver, version, second), 400)
	want(submit(driver, version, zero), 200)
	version++
	check("PENDING_APPROVAL", 25000, float64(10000))
	want(move("IN_TRANSIT"), 409)
	stale := version
	want(decide(owner, "reject", version, 10000), 200)
	version++
	zero["notes"] = "Barang kosong"
	want(submit(driver, version, zero), 200)
	version++
	want(decide(owner, "approve", stale, 10000), 409)
	want(decide(owner, "reject", stale, 10000), 409)
	approve := func() qaResult { return decide(owner, "approve", version, 10000) }
	a, b = raceOrders(approve, approve)
	want(a, 200)
	want(b, 409)
	version++
	want(submit(driver, version, first), 409)
	want(decide(owner, "reject", version, 10000), 409)
	want(decide(driver, "escalate", version, 10000), 409)
	final := check("CONFIRMED", 10000, nil)
	history := final["receipt_history"].([]any)
	if len(history) != 3 || history[2].(map[string]any)["receipt_photo_url"] != photo || history[2].(map[string]any)["parking_photo_url"] != parking ||
		history[2].(map[string]any)["rejected_total"] != float64(27000) || final["talangan_actual_amount"] != float64(0) {
		t.Fatal("revision lost evidence or changed actual zero")
	}
	for _, url := range []string{photo, parking} {
		for token, code := range map[string]int{owner: 200, other: 404} {
			r := httptest.NewRequest("GET", url, nil)
			r.Header.Set("Authorization", "Bearer "+token)
			privateTestCall(t, q.handlePrivateMedia, r, code)
		}
	}
	want(move("IN_TRANSIT"), 200)
}
