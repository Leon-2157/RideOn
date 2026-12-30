package main

import (
	"bytes"
	"context"
	"database/sql/driver"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"rideon-api/internal/auth"
)

func TestHandleListOrdersAvailableUsesSearchingWindowNot15MinOfferExpiry(t *testing.T) {
	secret := "test-rideon-jwt-secret-32-characters"
	drvTok, err := auth.GenerateJWT(secret, 24, "drv-u-1", "DRIVER", "ACTIVE", "drv@rideon.my.id", "Joni")
	if err != nil {
		t.Fatalf("generate driver jwt: %v", err)
	}

	db, state := openStubDB(t, []stubQueryRule{
		{
			match:   "FROM drivers AS drv",
			columns: []string{"id", "status", "vehicle_type", "cash_float_amount", "balance"},
			rows:    [][]driver.Value{{"drv-1", "ACTIVE", "MOTOR", int64(200000), int64(0)}},
		},
		{
			match:   "SELECT id, order_code FROM orders",
			columns: []string{"id", "order_code"},
			rows:    nil,
		},
		{
			match:   "SELECT drv.cash_float_amount",
			columns: []string{"cash_float_amount", "balance"},
			rows:    [][]driver.Value{{int64(200000), int64(0)}},
		},
		{
			match: "FROM orders o",
			columns: []string{
				"id", "order_code", "service_type", "customer_id", "customer_name", "phone",
				"driver_id", "driver_name", "driver_user_id", "vehicle_plate",
				"store_id", "store_name", "store_address", "vehicle_type", "status", "payment_method", "payment_status",
				"pickup_address", "pickup_lat", "pickup_lng", "dropoff_address", "dropoff_lat", "dropoff_lng",
				"distance_km", "duration_min", "delivery_fee", "items_subtotal",
				"talangan_est_amount", "talangan_actual_amount", "parking_fee", "discount_amount",
				"platform_commission_driver", "platform_commission_store", "total_customer_pay",
				"cancel_reason", "offer_expires_at", "searching_started_at", "last_broadcast_at", "re_broadcast_count", "created_at", "rating_driver_score", "rating_store_score",
			},
			rows: [][]driver.Value{{
				"ord-food-7b0bd5", "ORD-7B0BD5", "FLEX_FOOD", "cust-u-1", "Siti", "08123",
				"", "", "", "",
				"store-1", "Warung Taufiq", "Jl Medan Banda Aceh", "MOTOR", "SEARCHING_DRIVER", "QRIS", "PAID",
				"Jl Medan Banda Aceh", 5.2041, 97.0638, "Blang Pulo", 5.2015, 97.0619,
				1.5, 5, int64(8000), int64(25000),
				int64(0), int64(0), int64(0), int64(0),
				int64(400), int64(1250), int64(33000),
				"", time.Now().Add(-20 * time.Minute), time.Now().Add(-5 * time.Minute), time.Now(), int64(1), time.Now().Add(-22 * time.Minute), int64(0), int64(0),
			}},
		},
	})

	s := &Server{db: db, jwtSecret: secret, negativeBalanceLimit: 20000}
	req := httptest.NewRequest(http.MethodGet, "/v1/orders?status=SEARCHING_DRIVER&available=true", nil)
	req.Header.Set("Authorization", "Bearer "+drvTok)
	rec := httptest.NewRecorder()
	s.handleOrders(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("GET /v1/orders?available=true status = %d: %s", rec.Code, rec.Body.String())
	}

	var resp struct {
		Orders []map[string]any `json:"orders"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode resp: %v", err)
	}
	if len(resp.Orders) != 1 || resp.Orders[0]["order_code"] != "ORD-7B0BD5" {
		t.Fatalf("expected ORD-7B0BD5 in available orders, got %v", resp.Orders)
	}

	foundSearchingFilter := false
	for _, q := range state.queried {
		if strings.Contains(q, "searching_started_at") && strings.Contains(q, "o.customer_id <> ?") {
			foundSearchingFilter = true
			if strings.Contains(q, "INTERVAL 15 MINUTE") {
				t.Fatalf("legacy 15-minute offer_expires_at filter still present in query: %s", q)
			}
		}
	}
	if !foundSearchingFilter {
		t.Fatalf("expected searching_started_at and self-order filter in queries: %v", state.queried)
	}
}

func TestCancelAndRefundOrderTxRefundsQRISPaidAndRestoresStock(t *testing.T) {
	db, state := openStubDB(t, []stubQueryRule{
		{
			match:   "FROM orders",
			columns: []string{"order_code", "service_type", "customer_id", "store_id", "driver_id", "status", "payment_method", "payment_status", "total_customer_pay"},
			rows: [][]driver.Value{
				{"ORD-7B0BD5", "FLEX_FOOD", "cust-u-1", "store-1", nil, "SEARCHING_DRIVER", "QRIS", "PAID", int64(33000)},
			},
		},
		{
			match:   "SELECT COUNT(*) FROM wallet_transactions",
			columns: []string{"cnt"},
			rows:    [][]driver.Value{{int64(0)}},
		},
		{
			match:   "SELECT id, balance FROM wallets",
			columns: []string{"id", "balance"},
			rows:    [][]driver.Value{{"wal-cust-1", int64(10000)}},
		},
		{
			match:   "SELECT menu_id, qty FROM order_items",
			columns: []string{"menu_id", "qty"},
			rows:    [][]driver.Value{{"menu-1", int64(2)}},
		},
	})

	s := &Server{db: db}
	res, code, err := s.cancelAndRefundOrderTx(
		context.Background(),
		"ord-7b0bd5",
		"Kedaluwarsa otomatis 30 menit",
		"SYSTEM",
		"SYSTEM",
		"Auto-Expire Worker",
		[]string{"SEARCHING_DRIVER"},
	)
	if err != nil || code != http.StatusOK {
		t.Fatalf("cancelAndRefundOrderTx failed code=%d err=%v", code, err)
	}
	if !res.Refunded || res.RefundAmount != 33000 || res.PaymentStatus != "REFUNDED" {
		t.Fatalf("unexpected refund result: %+v", res)
	}

	var hasWalletCredit, hasRefundTx, hasOrderCancel, hasStockRestore bool
	for _, q := range state.executed {
		if strings.Contains(q, "UPDATE wallets SET balance = ?") {
			hasWalletCredit = true
		}
		if strings.Contains(q, "INSERT INTO wallet_transactions") && strings.Contains(q, "ORDER_REFUND") {
			hasRefundTx = true
		}
		if strings.Contains(q, "UPDATE orders") && strings.Contains(q, "STATUS = 'CANCELLED'") || strings.Contains(q, "status = 'CANCELLED'") {
			hasOrderCancel = true
		}
		if strings.Contains(q, "UPDATE store_menus SET stock = stock + ?") {
			hasStockRestore = true
		}
	}
	if !hasWalletCredit || !hasRefundTx || !hasOrderCancel || !hasStockRestore {
		t.Fatalf("missing expected SQL statements: wallet=%v refundTx=%v cancel=%v stock=%v executed=%v",
			hasWalletCredit, hasRefundTx, hasOrderCancel, hasStockRestore, state.executed)
	}
}

func TestStoreRebroadcastAndCancelEndpoints(t *testing.T) {
	secret := "test-rideon-jwt-secret-32-characters"
	storeTok, err := auth.GenerateJWT(secret, 24, "store-u-1", "STORE", "ACTIVE", "toko@rideon.my.id", "Taufiq")
	if err != nil {
		t.Fatalf("generate store jwt: %v", err)
	}

	db, _ := openStubDB(t, []stubQueryRule{
		{
			match:   "SELECT o.order_code, o.customer_id, d.user_id, st.user_id",
			columns: []string{"order_code", "customer_id", "driver_user_id", "store_user_id"},
			rows:    [][]driver.Value{{"ORD-7B0BD5", "cust-u-1", nil, "store-u-1"}},
		},
		{
			match:   "SELECT DISTINCT st.user_id",
			columns: []string{"user_id"},
			rows:    [][]driver.Value{{"store-u-1"}},
		},
		{
			match:   "SELECT order_code, service_type, customer_id, vehicle_type",
			columns: []string{"order_code", "service_type", "customer_id", "vehicle_type", "status", "payment_method", "pickup_address", "pickup_lat", "pickup_lng", "dropoff_address", "talangan_est_amount", "total_customer_pay", "re_broadcast_count"},
			rows:    [][]driver.Value{{"ORD-7B0BD5", "FLEX_FOOD", "cust-u-1", "MOTOR", "SEARCHING_DRIVER", "CASH", "Jl A", 5.20, 97.06, "Jl B", int64(0), int64(33000), int64(1)}},
		},
		{
			match:   "FROM drivers d",
			columns: []string{"id", "cash_float_amount", "balance"},
			rows:    [][]driver.Value{{"drv-1", int64(100000), int64(0)}},
		},
	})
	s := &Server{db: db, jwtSecret: secret, offerSeconds: 16, negativeBalanceLimit: 20000}

	req := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-7b0bd5/rebroadcast", bytes.NewBufferString(`{}`))
	req.Header.Set("Authorization", "Bearer "+storeTok)
	rec := httptest.NewRecorder()
	s.handleOrderSubtree(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("POST /rebroadcast status = %d: %s", rec.Code, rec.Body.String())
	}
	var resp map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil {
		t.Fatalf("decode rebroadcast resp: %v", err)
	}
	if resp["ok"] != true || resp["status"] != "SEARCHING_DRIVER" {
		t.Fatalf("unexpected rebroadcast response: %v", resp)
	}
}
