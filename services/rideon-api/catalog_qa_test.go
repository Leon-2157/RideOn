package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"
)

func TestCatalogWeekWIB(t *testing.T) {
	for _, tc := range []struct{ at, start string }{
		{"2026-12-13T16:59:59Z", "2026-12-06T17:00:00Z"},
		{"2026-12-13T17:00:00Z", "2026-12-13T17:00:00Z"},
		{"2026-12-18T02:00:00Z", "2026-12-13T17:00:00Z"},
	} {
		at, _ := time.Parse(time.RFC3339, tc.at)
		if got := catalogWeekStart(at).UTC().Format(time.RFC3339); got != tc.start {
			t.Errorf("%s: got %s, want %s", tc.at, got, tc.start)
		}
	}
}

func TestCatalogUnavailableIsNotEmpty(t *testing.T) {
	s := &Server{}
	for path, handler := range map[string]http.HandlerFunc{
		"/v1/stores": s.handleStores, "/v1/menus": s.handlePublicMenus,
		"/v1/promotions": s.handlePromotions, "/v1/tourism": s.handleTourism,
		"/v1/media/platform/beranda": s.handleHomeBanner,
	} {
		w := httptest.NewRecorder()
		handler(w, httptest.NewRequest("GET", path, nil))
		if w.Code != 503 {
			t.Errorf("%s: got %d, want 503", path, w.Code)
		}
	}
}

func TestStage5CatalogEvidence(t *testing.T) {
	q := stage3PromoAPI(t, newUUIDv4())
	if err := ensurePublicMediaSchema(q.db); err != nil {
		t.Fatal(err)
	}
	shop, _ := promoActor(q, "STORE")
	buyer, token := promoActor(q, "CUSTOMER")
	store, menu, other := newUUIDv4(), newUUIDv4(), newUUIDv4()
	q.exec(`INSERT INTO stores(id,user_id,store_name,address,lat,lng,is_open,open_time,close_time,rating_avg)
		VALUES(?,?,'QA C11','QA',5.1,97.1,1,'00:00','00:00',4.99)`, store, shop)
	q.exec(`INSERT INTO store_menus(id,store_id,name,category,price,stock) VALUES
		(?,?,'QA Roti Kopi','Makanan Utama',10000,9),(?,?,'QA Kue','Camilan',9000,2)`, menu, store, other, store)

	get := func(path string, handle http.HandlerFunc) map[string]any {
		t.Helper()
		w := httptest.NewRecorder()
		handle(w, httptest.NewRequest("GET", path, nil))
		var out map[string]any
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &out) != nil {
			t.Fatalf("%s: %d %s", path, w.Code, w.Body.String())
		}
		return out
	}
	list := func(params url.Values) []any {
		t.Helper()
		params.Set("store_id", store)
		return get("/v1/menus?"+params.Encode(), q.handlePublicMenus)["menus"].([]any)
	}
	storeDetail := func() map[string]any {
		return get("/v1/stores/"+store, q.handleStoreSubtree)["store"].(map[string]any)
	}
	checkRating := func(avg, count float64) {
		t.Helper()
		for _, row := range []map[string]any{storeDetail(), list(url.Values{"ids": {menu}})[0].(map[string]any)} {
			rating, n := row["rating_avg"], row["rating_count"]
			if n == nil {
				rating, n = row["store_rating_avg"], row["store_rating_count"]
			}
			if rating != avg || n != count {
				t.Fatalf("rating = %v from %v reviews, want %v from %v", rating, n, avg, count)
			}
		}
	}
	makeOrder := func(service, status, paid string, completed any, qty int, settled bool) string {
		t.Helper()
		id := c10Order(q, buyer, service, status, "CASH", paid, 10000)
		q.exec(`UPDATE orders SET store_id=?,completed_at=FROM_UNIXTIME(?) WHERE id=?`, store, completed, id)
		q.exec(`INSERT INTO order_items(id,order_id,menu_id,item_name,unit_price,qty) VALUES(?,?,?,'QA',10000,?)`, newUUIDv4(), id, menu, qty)
		if settled {
			q.exec(`INSERT INTO order_settlement_posts(order_id,post_id,order_version,payment_method,order_amount,cash_amount,qr_received,unique_unallocated,discount_amount,
				driver_commission,store_commission,service_fee,driver_delivery,store_items,driver_advance,driver_parking)
				VALUES(?,?,1,'CASH',10000,10000,0,0,0,0,0,0,0,10000,0,0)`, id, newUUIDv4())
		}
		t.Cleanup(func() {
			for _, tbl := range []string{"ratings", "order_settlement_posts", "order_items"} {
				q.exec("DELETE FROM "+tbl+" WHERE order_id=?", id)
			}
			q.exec(`DELETE FROM orders WHERE id=?`, id)
		})
		return id
	}
	start := catalogWeekStart(time.Now()).Unix()
	legacy := makeOrder("FLEX_FOOD", "COMPLETED", "PAID", start, 9, false)
	q.exec(`INSERT INTO ratings(id,order_id,customer_id,store_id,store_score) VALUES(?,?,?,?,5)`, newUUIDv4(), legacy, buyer, store)
	checkRating(0, 0)
	makeOrder("FLEX_FOOD", "COMPLETED", "PAID", start-1, 10, true)
	makeOrder("FLEX_FOOD", "COMPLETED", "PAID", nil, 10, true)
	makeOrder("FLEX_FOOD", "CANCELLED", "PAID", start, 12, true)
	makeOrder("FLEX_FOOD", "COMPLETED", "REFUNDED", start, 11, true)
	makeOrder("RIDE_MOTOR", "COMPLETED", "PAID", start, 14, true)
	for _, record := range list(url.Values{"sort": {"weekly"}}) {
		if record.(map[string]any)["sold_count"] != float64(0) {
			t.Fatal("ineligible sale counted", record)
		}
	}
	valid := makeOrder("FLEX_FOOD", "COMPLETED", "PAID", start, 2, true)
	c10Result(t, q.call(token, "/"+valid+"/rating", map[string]int{"store_score": 2}), 201)
	second := makeOrder("FLEX_FOOD", "COMPLETED", "PAID", start, 3, true)
	c10Result(t, q.call(token, "/"+second+"/rating", map[string]int{"store_score": 5}), 201)
	checkRating(3.5, 2)
	ranked := list(url.Values{"sort": {"weekly"}})
	if len(ranked) != 2 || ranked[0].(map[string]any)["id"] != menu || ranked[0].(map[string]any)["sold_count"] != float64(5) {
		t.Fatal(ranked)
	}
	for _, query := range []url.Values{{"category": {"Camilan"}}, {"q": {"cemilan"}}} {
		matches := list(query)
		if len(matches) != 1 || matches[0].(map[string]any)["category"] != "Cemilan" {
			t.Fatal(query, matches)
		}
	}
	if len(list(url.Values{"q": {"%"}})) != 0 {
		t.Fatal("literal wildcard query was broadened")
	}
	peer := stage3PromoAPI(t, q.jwtSecret)
	favorite := func(api *orderQA, payload map[string]string) qaResult {
		raw, _ := json.Marshal(payload)
		r := httptest.NewRequest("POST", "/v1/favorites", bytes.NewReader(raw))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		api.handleFavorites(w, r)
		var out map[string]any
		_ = json.Unmarshal(w.Body.Bytes(), &out)
		return qaResult{w.Code, out}
	}
	for _, target := range []map[string]string{{"target_type": "STORE", "store_id": store}, {"target_type": "MENU", "menu_id": menu}} {
		left, right := raceOrders(func() qaResult { return favorite(q, target) }, func() qaResult { return favorite(peer, target) })
		duplicate, created := c10Result(t, left, 200), c10Result(t, right, 201)
		if duplicate["id"] != created["id"] || duplicate["duplicate"] != true {
			t.Fatal(left, right)
		}
		t.Cleanup(func() { q.exec(`DELETE FROM user_favorites WHERE id=? AND user_id=?`, created["id"], buyer) })
	}
	c10Result(t, favorite(q, map[string]string{"target_type": "MENU", "menu_id": menu, "store_id": other}), 404)
	q.exec(`UPDATE stores SET is_open=0 WHERE id=?`, store)
	q.exec(`UPDATE store_menus SET is_available=0 WHERE id=?`, menu)
	if got := list(url.Values{"ids": {menu}})[0].(map[string]any); got["store_is_open"] != false || got["is_available"] != false {
		t.Fatal(got)
	}
	if got := list(url.Values{}); len(got) != 1 || got[0].(map[string]any)["id"] == menu {
		t.Fatal(got)
	}
	p, _ := promoFixture(q, 1)
	q.exec(`UPDATE promotions SET used_count=1,store_id=?,service_type='FLEX_FOOD' WHERE id=?`, store, p)
	contains := func() bool {
		out := get("/v1/promotions", q.handlePromotions)
		encoded, _ := json.Marshal(out["promotions"])
		return strings.Contains(string(encoded), p)
	}
	if contains() {
		t.Fatal("exhausted promotion visible")
	}
	q.exec(`UPDATE promotions SET used_count=0,end_at=NOW()-INTERVAL 1 SECOND WHERE id=?`, p)
	if contains() {
		t.Fatal("expired promotion visible")
	}
	q.exec(`UPDATE promotions SET end_at=NOW()+INTERVAL 1 DAY WHERE id=?`, p)
	if !contains() {
		t.Fatal("active promotion missing")
	}
}
