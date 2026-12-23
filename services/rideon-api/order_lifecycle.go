package main

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"regexp"
	"strings"
)

const activeOrderSQL = `status NOT IN ('COMPLETED','CANCELLED','TALANGAN_CLAIMED')`

var intentKey = regexp.MustCompile(`^[a-zA-Z0-9_-]{16,96}$`)

func ensureOrderSchema(db *sql.DB) error {
	for table, fields := range map[string][]string{
		"orders": {
			"idempotency_key VARCHAR(96) CHARACTER SET ascii COLLATE ascii_bin NULL", "request_hash BINARY(32) NULL", "order_version BIGINT NOT NULL DEFAULT 1", "stock_state VARCHAR(12) NULL", "store_snapshot VARCHAR(191) NULL", "pickup_code CHAR(6) NULL", "shopping_locations JSON NULL", "receipts JSON NULL", "receipt_status VARCHAR(24) NULL", "proposed_total BIGINT NULL", "extra_stop_fee BIGINT NULL",
			"driver_snapshot_id VARCHAR(36) NULL", "driver_name_snapshot VARCHAR(191) NULL", "driver_plate_snapshot VARCHAR(32) NULL", "driver_brand_snapshot VARCHAR(100) NULL",
		},
		"order_items": {"line_no INT NULL", "menu_snapshot VARCHAR(36) NULL", "variant VARCHAR(191) NULL", "addons JSON NULL", "unit VARCHAR(32) NULL", "location_index INT NULL"},
		"ratings":     {"verified_at TIMESTAMP NULL DEFAULT NULL"},
	} {
		for _, field := range fields {
			name, _, _ := strings.Cut(field, " ")
			var n int
			if err := db.QueryRow(`SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name=? AND column_name=?`, table, name).Scan(&n); err != nil {
				return err
			}
			if n == 0 {
				if _, err := db.Exec("ALTER TABLE " + table + " ADD COLUMN " + field); err != nil {
					return err
				}
			}
		}
	}
	var n int
	if err := db.QueryRow(`SELECT COUNT(*) FROM information_schema.statistics WHERE table_schema=DATABASE() AND table_name='orders' AND index_name='uk_order_intent'`).Scan(&n); err != nil {
		return err
	}
	if n == 0 {
		if _, err := db.Exec(`ALTER TABLE orders ADD UNIQUE KEY uk_order_intent(customer_id,idempotency_key)`); err != nil {
			return err
		}
	}
	if err := ensureDriverTrackingSchema(db); err != nil {
		return err
	}
	return ensureOrderPromoSchema(db)
}

func orderDigest(req createOrderRequest) []byte {
	data, _ := json.Marshal(req)
	h := sha256.Sum256(data)
	return h[:]
}

type orderReader interface {
	QueryRowContext(context.Context, string, ...any) *sql.Row
}

func (s *Server) replayIntent(w http.ResponseWriter, r *http.Request, db orderReader, owner, key string, digest []byte) bool {
	var id string
	var stored []byte
	err := db.QueryRowContext(r.Context(), `SELECT id, request_hash FROM orders WHERE customer_id=? AND idempotency_key=?`, owner, key).Scan(&id, &stored)
	if errors.Is(err, sql.ErrNoRows) {
		return false
	}
	if tx, ok := db.(*sql.Tx); ok {
		tx.Rollback()
	}
	if err != nil {
		authError(w, 500, "Gagal memeriksa pesanan")
	} else if string(stored) != string(digest) {
		authError(w, 422, "Kunci pesanan dipakai untuk isi yang berbeda. Periksa Aktivitas.")
	} else {
		s.handleGetOrderDetail(w, r, id)
	}
	return true
}

// A driver's or store's business UUID is never the JWT user UUID.
func (s *Server) orderActor(w http.ResponseWriter, r *http.Request) (string, string) {
	c, err := s.extractClaims(r)
	if err != nil {
		authError(w, 401, "Masuk untuk mengakses pesanan")
		return "", ""
	}
	if s.db == nil {
		authError(w, 503, "Status pesanan tidak tersedia")
		return "", ""
	}
	id := c.UserID
	switch c.Role {
	case "CUSTOMER":
		return c.Role, id
	case "ADMIN":
		err = s.db.QueryRowContext(r.Context(), `SELECT id FROM users WHERE id=? AND role='ADMIN' AND status='ACTIVE' AND session_version=?`, id, c.SessionVersion).Scan(&id)
		if err == nil {
			return c.Role, id
		}
	case "DRIVER", "STORE":
		table := "drivers"
		if c.Role == "STORE" {
			table = "stores"
		}
		err = s.db.QueryRowContext(r.Context(), `SELECT a.id FROM `+table+` a JOIN users u ON u.id=a.user_id WHERE u.status='ACTIVE' AND u.role=? AND u.id=?`, c.Role, c.UserID).Scan(&id)
		if err == nil {
			return c.Role, id
		}
	}
	authError(w, 403, "Akun tidak aktif")
	return "", ""
}
func (s *Server) orderCustomer(w http.ResponseWriter, r *http.Request) (string, bool) {
	if s.db == nil {
		authError(w, http.StatusServiceUnavailable, "Status pesanan tidak tersedia")
		return "", false
	}
	claims, err := s.extractClaims(r)
	if errors.Is(err, errCustomerSessionRead) {
		authError(w, http.StatusServiceUnavailable, "Status sesi belum tersedia")
		return "", false
	}
	if err != nil {
		authError(w, http.StatusUnauthorized, "Masuk untuk mengakses pesanan")
		return "", false
	}
	if claims.Role != "CUSTOMER" {
		authError(w, http.StatusForbidden, "Akses hanya untuk customer")
		return "", false
	}
	return claims.UserID, true
}

func (s *Server) ownsOrder(w http.ResponseWriter, r *http.Request, id, role string) bool {
	actual, actor := s.orderActor(w, r)
	if actual == "" {
		return false
	}
	col := map[string]string{"CUSTOMER": "customer_id", "STORE": "store_id", "DRIVER": "driver_id"}[role]
	var ok bool
	if actual != role || col == "" || s.db.QueryRowContext(r.Context(), `SELECT EXISTS(SELECT 1 FROM orders WHERE id=? AND `+col+`=?)`, id, actor).Scan(&ok) != nil || !ok {
		authError(w, 403, "Pesanan bukan milik akun ini")
		return false
	}
	return true
}
func canMove(role, service, from, to string) bool {
	switch role {
	case "CUSTOMER":
		return to == "CANCELLED" && (from == "CREATED" || from == "WAITING_STORE_CONFIRM" || from == "SEARCHING_DRIVER" && service != "FLEX_FOOD")
	case "STORE":
		return service == "FLEX_FOOD" && from == "WAITING_STORE_CONFIRM" && to == "CANCELLED"
	case "DRIVER":
		return map[string]string{"DRIVER_ASSIGNED": "DRIVER_AT_PICKUP", "DRIVER_AT_PICKUP": "IN_TRANSIT", "IN_TRANSIT": "DELIVERED"}[from] == to && to != ""
	}
	return false
}
func (s *Server) moveOrder(w http.ResponseWriter, r *http.Request, id, to, reason, requiredRole, pickupCode string) {
	role, actor := s.orderActor(w, r)
	if role == "" {
		return
	}
	if requiredRole != "" && role != requiredRole {
		authError(w, 403, "Aksi tidak diizinkan")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		authError(w, 500, "Gagal membuka pesanan")
		return
	}
	defer tx.Rollback()
	var customer, store, driver, service, status, pay string
	var version int64
	err = tx.QueryRowContext(ctx, `SELECT customer_id,COALESCE(store_id,''),COALESCE(driver_id,''),service_type,status,payment_status,order_version FROM orders WHERE id=? FOR UPDATE`, id).Scan(&customer, &store, &driver, &service, &status, &pay, &version)
	if err != nil {
		authError(w, 404, "Pesanan tidak ditemukan")
		return
	}
	if actor != map[string]string{"CUSTOMER": customer, "DRIVER": driver, "STORE": store}[role] {
		authError(w, 403, "Pesanan bukan milik akun ini")
		return
	}
	if status == to && (to == "CANCELLED" || role == "DRIVER") {
		writeJSON(w, 200, map[string]any{"id": id, "status": status, "order_version": version, "idempotent": true})
		return
	}
	if !canMove(role, service, status, to) || (role == "CUSTOMER" && pay == "PAID") {
		writeJSON(w, 409, map[string]any{"id": id, "status": status, "order_version": version, "error": "Status berubah. Periksa pesanan."})
		return
	}
	if to == "CANCELLED" {
		if err := releaseReservation(ctx, tx, id); err != nil {
			authError(w, 500, "Gagal melepas reservasi")
			return
		}
		if paymentQAEnabled() {
			if err := reviewOrderRefund(ctx, tx, id, "ORDER_CANCELLED"); err != nil {
				authError(w, 503, "Pemeriksaan pembayaran belum tersimpan")
				return
			}
		}
	}
	if to == "IN_TRANSIT" && service == "FLEX_SEND" {
		var confirmed bool
		if tx.QueryRowContext(ctx, `SELECT receipt_status='CONFIRMED' FROM orders WHERE id=?`, id).Scan(&confirmed) != nil || !confirmed {
			authError(w, 409, "Nota belum dikonfirmasi")
			return
		}
	}
	if to == "IN_TRANSIT" && service == "FLEX_FOOD" {
		var expected string
		if len(pickupCode) != 6 || tx.QueryRowContext(ctx, `SELECT pickup_code FROM orders WHERE id=?`, id).Scan(&expected) != nil || expected != pickupCode {
			authError(w, 409, "Kode pengambilan tidak sesuai. Periksa dengan toko.")
			return
		}
	}
	if to == "IN_TRANSIT" {
		if err := finishOrderPromo(ctx, tx, id, "CONSUMED"); err != nil {
			promoError(w, err)
			return
		}
	}
	if to != "CANCELLED" {
		reason = ""
	}
	res, err := tx.ExecContext(ctx, `UPDATE orders SET stock_state=IF(?='IN_TRANSIT' AND stock_state='RESERVED','CONSUMED',stock_state),status=?,order_version=order_version+1,cancel_reason=NULLIF(?,''),offer_expires_at=NULL WHERE id=? AND status=?`, to, to, reason, id, status)
	if err != nil {
		authError(w, 500, "Gagal memperbarui status")
		return
	}
	if n, _ := res.RowsAffected(); n != 1 || tx.Commit() != nil {
		authError(w, 500, "Periksa ulang status pesanan")
		return
	}
	if to == "CANCELLED" {
		s.clearAllDriverOffersAsync(id)
	}
	s.pingOrderRTDBAsync(id, to, driver, "", "", 0, nil)
	writeJSON(w, 200, map[string]any{"id": id, "status": to, "payment_status": pay, "order_version": version + 1})
}
