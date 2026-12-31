package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"net/http/httptest"
	"os"
	"rideon-api/internal/auth"
	"strings"
	"testing"
	"time"
)

func TestVoucherDiscount(t *testing.T) {
	v := storeVoucher{Active: true, Percent: true, Amount: 20, Minimum: 50000, Cap: 20000, Remaining: 20000}
	for _, tc := range []struct{ sub, want int64 }{{49999, 0}, {50000, 10000}, {100000, 20000}, {150000, 20000}} {
		if got := v.discount(tc.sub); got != tc.want {
			t.Fatalf("subtotal %d: %d, want %d", tc.sub, got, tc.want)
		}
	}
	v.Remaining = 19999
	if v.discount(100000) != 0 || v.discount(50000) != 10000 {
		t.Fatal("do not truncate a discount to fit the budget")
	}
	v.Percent = false
	v.Minimum = 0
	v.Amount = 5000
	if v.discount(3000) != 3000 {
		t.Fatal("fixed discount exceeded subtotal")
	}
	v.Active = false
	if v.discount(50000) != 0 {
		t.Fatal("paused voucher applied")
	}
}

// Run only against an empty disposable database.
func TestVoucherBudgetTransaction(t *testing.T) {
	dsn := os.Getenv("VOUCHER_TEST_DSN")
	if dsn == "" {
		t.Skip("set VOUCHER_TEST_DSN for isolated MySQL")
	}
	db, err := sql.Open("mysql", dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var tables int
	if err = db.QueryRow("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema=DATABASE()").Scan(&tables); err != nil || tables != 0 {
		t.Fatal("expected an empty database")
	}
	if err = ensureStoreVouchers(db); err != nil {
		t.Fatal(err)
	}
	for _, q := range []string{
		"CREATE TABLE orders(id VARCHAR(36) PRIMARY KEY,status VARCHAR(40)) DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci",
		"INSERT INTO store_vouchers(id,store_id,title,banner_url,percentage,amount,minimum,cap_amount,budget) VALUES('a','s','Hemat','',1,20,50000,20000,20000),('b','t','Kopi','',0,5000,0,5000,5000)",
		"INSERT INTO orders VALUES('x','CREATED')",
	} {
		if _, err = db.Exec(q); err != nil {
			t.Fatal(err)
		}
	}
	if _, err = db.Exec("CREATE TABLE stores(id VARCHAR(36),user_id VARCHAR(36))"); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec("INSERT INTO stores VALUES('s','owner')"); err != nil {
		t.Fatal(err)
	}
	api := &Server{db: db, jwtSecret: "voucher-test"}
	token, err := auth.GenerateJWT(api.jwtSecret, 1, "owner", "STORE", "ACTIVE", "", "")
	if err != nil {
		t.Fatal(err)
	}
	run := func(method, path, body string, owner bool) string {
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		if owner {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		api.handleStoreVouchers(w, r)
		if w.Code != 200 {
			t.Fatal(w.Code, w.Body.String())
		}
		return w.Body.String()
	}
	run("POST", "/v1/store-vouchers?store_id=t", `{"title":"Lunch","percentage":true,"amount":10,"minimum":1000,"budget":50000,"cap":10000}`, true)
	if got := run("GET", "/v1/store-vouchers?store_id=s&subtotal=100000", "", false); !strings.Contains(got, "Lunch") || strings.Contains(got, "50000,\"active") {
		t.Fatal(got)
	}
	run("PATCH", "/v1/store-vouchers", `{"id":"b","active":false}`, true)
	if got := run("GET", "/v1/store-vouchers?store_id=t", "", false); !strings.Contains(got, "Kopi") {
		t.Fatal("cross-store mutation", got)
	}
	for _, stmt := range []string{
		"CREATE TABLE store_menus(id VARCHAR(36),store_id VARCHAR(36),price BIGINT,is_available BOOLEAN)",
		"INSERT INTO store_menus VALUES('m','s',100000,1)",
		"CREATE TABLE pricing_rules(service_type VARCHAR(36),base_fare BIGINT, base_distance_km DOUBLE, per_km_fare BIGINT, min_fare BIGINT,extra_stop_fee BIGINT,driver_commission_pct DOUBLE,store_commission_pct DOUBLE,platform_fee_fixed BIGINT)",
		"CREATE TABLE promotions(code VARCHAR(64),discount_type VARCHAR(30), discount_value BIGINT,min_order_amount BIGINT,max_discount_amount BIGINT,quota INT,used_count INT,is_active BOOL,service_type VARCHAR(32),store_id VARCHAR(36),start_at DATETIME,end_at DATETIME)",
		"INSERT INTO promotions VALUES('APP10','PERCENTAGE',10,75000,0,0,0,1,'FLEX_FOOD',NULL,NOW(),NULL),('APP25','FIXED',25000,90000,0,0,0,1,'ALL',NULL,NOW(),NULL)",
	} {
		if _, err = db.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range []struct {
		code string
		want int64
	}{{"APP10", 28000}, {"APP25", 20000}} {
		req := httptest.NewRequest("POST", "/v1/orders/estimate", strings.NewReader(`{"service_type":"FLEX_FOOD","items":[{"menu_id":"m","store_id":"s","qty":1,"unit_price":100000}],"store_voucher_ids":["a"],"promo_code":"`+c.code+`"}`))
		w := httptest.NewRecorder()
		api.handleOrderEstimate(w, req)
		var quote struct {
			Discount int64            `json:"discount_amount"`
			Stores   map[string]int64 `json:"store_discounts"`
		}
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &quote) != nil || quote.Discount != c.want || quote.Stores["s"] != 20000 {
			t.Fatal(w.Code, w.Body.String())
		}
	}
	ctx := context.Background()
	for _, stmt := range []string{
		"CREATE TABLE wallets(id VARCHAR(36) PRIMARY KEY,balance BIGINT)",
		"INSERT INTO wallets VALUES('platform',100000),('driver',0)",
		"CREATE TABLE wallet_transactions(id VARCHAR(36),wallet_id VARCHAR(36),tx_type VARCHAR(32),amount BIGINT,balance_before BIGINT,balance_after BIGINT,reference_type VARCHAR(32),reference_id VARCHAR(36),description TEXT)",
	} {
		if _, err = db.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
	payout, e := db.Begin()
	if e != nil {
		t.Fatal(e)
	}
	defer payout.Rollback()
	if e = recordFoodSubsidy(ctx, payout, "platform", "x", 100000, -8000); e != nil {
		t.Fatal(e)
	}
	if e = recordFoodSubsidy(ctx, payout, "driver", "x", 0, 8000); e != nil {
		t.Fatal(e)
	}
	if e = payout.Commit(); e != nil {
		t.Fatal(e)
	}
	var balance int64
	if e = db.QueryRow("SELECT balance FROM wallets WHERE id='driver'").Scan(&balance); e != nil || balance != 8000 {
		t.Fatal(balance, e)
	}

	sub := map[string]int64{"s": 100000, "t": 25000}
	if _, _, err = voucherCuts(ctx, db, []string{"a", "a"}, sub, false); err == nil {
		t.Fatal("duplicate voucher")
	}
	if _, _, err = voucherCuts(ctx, db, []string{"a"}, map[string]int64{"t": 100000}, false); err == nil {
		t.Fatal("wrong store")
	}
	tx, err := db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback()
	cuts, total, err := voucherCuts(ctx, tx, []string{"b", "a"}, sub, true)
	if err != nil || total != 25000 || cuts["s"] != 20000 || cuts["t"] != 5000 {
		t.Fatal(cuts, total, err)
	}
	if _, err = tx.Exec("INSERT INTO order_vouchers VALUES('x','s','a',20000)"); err != nil {
		t.Fatal(err)
	}
	waiting := make(chan error, 1)
	go func() {
		other, e := db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
		if e != nil {
			waiting <- e
			return
		}
		defer other.Rollback()
		_, _, e = voucherCuts(ctx, other, []string{"a"}, sub, true)
		waiting <- e
	}()
	select {
	case <-waiting:
		t.Fatal("reservation bypassed row lock")
	case <-time.After(40 * time.Millisecond):
	}
	if err = tx.Commit(); err != nil {
		t.Fatal(err)
	}
	if e := <-waiting; e != voucherChanged {
		t.Fatal("second order exceeded budget", e)
	}
	if _, _, err = voucherCuts(ctx, db, []string{"a"}, sub, false); err == nil {
		t.Fatal("over budget")
	}
	if _, err = db.Exec("UPDATE orders SET status='CANCELLED' WHERE id='x'"); err != nil {
		t.Fatal(err)
	}
	if _, n, e := voucherCuts(ctx, db, []string{"a"}, sub, false); e != nil || n != 20000 {
		t.Fatal("cancel did not release budget", n, e)
	}
}
