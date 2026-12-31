package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"sort"
	"strconv"
	"strings"
)

func ensureStoreVouchers(db *sql.DB) error {
	for _, stmt := range []string{
		`CREATE TABLE IF NOT EXISTS store_vouchers (
 id VARCHAR(36) PRIMARY KEY, store_id VARCHAR(36) NOT NULL, title VARCHAR(100) NOT NULL,
 banner_url VARCHAR(512) NOT NULL, percentage BOOLEAN NOT NULL, amount BIGINT NOT NULL,
 minimum BIGINT NOT NULL, cap_amount BIGINT NOT NULL, budget BIGINT NOT NULL,
 active BOOLEAN NOT NULL DEFAULT TRUE, created_at TIMESTAMP(6) DEFAULT CURRENT_TIMESTAMP(6),
 INDEX(store_id,active)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS order_vouchers (
 order_id VARCHAR(36) NOT NULL, store_id VARCHAR(36) NOT NULL, voucher_id VARCHAR(36) NOT NULL,
 amount BIGINT NOT NULL, PRIMARY KEY(order_id,store_id), INDEX(voucher_id),
 FOREIGN KEY(voucher_id) REFERENCES store_vouchers(id)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
	} {
		if _, err := db.Exec(stmt); err != nil {
			return err
		}
	}
	return nil
}

type storeVoucher struct {
	ID        string `json:"id"`
	Store     string `json:"store_id"`
	Title     string `json:"title"`
	Banner    string `json:"banner_url"`
	Percent   bool   `json:"percentage"`
	Amount    int64  `json:"amount"`
	Minimum   int64  `json:"minimum"`
	Cap       int64  `json:"cap"`
	Budget    int64  `json:"budget"`
	Remaining int64  `json:"remaining"`
	Active    bool   `json:"active"`
}

const voucherSelect = `SELECT v.id,v.store_id,v.title,v.banner_url,v.percentage,v.amount,v.minimum,v.cap_amount,v.budget,v.active,
 v.budget-COALESCE((SELECT SUM(u.amount) FROM order_vouchers u JOIN orders o ON o.id=u.order_id
 WHERE u.voucher_id=v.id AND o.status <> 'CANCELLED'),0) FROM store_vouchers v `

type voucherReader interface {
	QueryRowContext(context.Context, string, ...any) *sql.Row
}
type voucherScanner interface{ Scan(...any) error }

func (v *storeVoucher) scan(row voucherScanner) error {
	return row.Scan(&v.ID, &v.Store, &v.Title, &v.Banner, &v.Percent, &v.Amount, &v.Minimum, &v.Cap, &v.Budget, &v.Active, &v.Remaining)
}
func (v storeVoucher) discount(sub int64) int64 {
	if !v.Active || sub < v.Minimum || sub <= 0 || sub > 1e12 {
		return 0
	}
	n := min(sub, v.Amount)
	if v.Percent {
		n = min(v.Cap, sub*v.Amount/100)
	}
	if n > v.Remaining {
		return 0
	}
	return n
}

func (s *Server) handleStoreVouchers(w http.ResponseWriter, r *http.Request) {
	ctx := r.Context()
	store := r.URL.Query().Get("store_id")
	owner := store == "" || r.Method != "GET"
	if owner {
		claims, err := s.extractClaims(r)
		if err != nil || !strings.EqualFold(claims.Status, "ACTIVE") || !strings.EqualFold(claims.Role, "STORE") || s.db.QueryRowContext(ctx, "SELECT id FROM stores WHERE user_id=?", claims.UserID).Scan(&store) != nil {
			writeJSON(w, 403, map[string]string{"error": "Akses toko diperlukan"})
			return
		}
	}
	fail := func() { writeJSON(w, 500, map[string]string{"error": "Gagal memproses voucher"}) }
	switch r.Method {
	case "GET":
		rows, err := s.db.QueryContext(ctx, voucherSelect+" WHERE v.store_id=? ORDER BY v.created_at DESC", store)
		if err != nil {
			fail()
			return
		}
		defer rows.Close()
		list := []storeVoucher{}
		for rows.Next() {
			var v storeVoucher
			if v.scan(rows) != nil {
				fail()
				return
			}
			if !owner {
				if !v.Active || v.Remaining <= 0 || (!v.Percent && v.Remaining < v.Amount) {
					continue
				}
				if raw := r.URL.Query().Get("subtotal"); raw != "" {
					subtotal, e := strconv.ParseInt(raw, 10, 64)
					if e != nil || subtotal < 0 || subtotal > 1e12 || v.discount(subtotal) == 0 {
						continue
					}
				}
				v.Budget = 0
				v.Remaining = 0
			}
			list = append(list, v)
		}
		if rows.Err() != nil {
			fail()
			return
		}
		writeJSON(w, 200, map[string]any{"vouchers": list})
	case "POST", "PATCH":
		var v storeVoucher
		if json.NewDecoder(r.Body).Decode(&v) != nil {
			writeJSON(w, 400, map[string]string{"error": "Data voucher tidak valid"})
			return
		}
		if r.Method == "PATCH" {
			if _, err := s.db.ExecContext(ctx, "UPDATE store_vouchers SET active=? WHERE id=? AND store_id=?", v.Active, v.ID, store); err != nil {
				fail()
				return
			}
		} else {
			v.Title = strings.TrimSpace(v.Title)
			if !v.Percent {
				v.Cap = v.Amount
			}
			if v.Title == "" || len([]rune(v.Title)) > 100 || v.Amount < 1 || (v.Percent && v.Amount > 100) || v.Minimum < 0 || v.Minimum > 1e12 || v.Cap < 1 || v.Cap > v.Budget || v.Budget > 1e12 || len(v.Banner) > 512 || (v.Banner != "" && !strings.HasPrefix(v.Banner, "https://") && !strings.HasPrefix(v.Banner, "/uploads/") && !strings.HasPrefix(v.Banner, "http://")) {
				writeJSON(w, 400, map[string]string{"error": "Periksa nama, foto, potongan, dan anggaran voucher"})
				return
			}
			if _, err := s.db.ExecContext(ctx, `INSERT INTO store_vouchers(id,store_id,title,banner_url,percentage,amount,minimum,cap_amount,budget) VALUES(?,?,?,?,?,?,?,?,?)`, newUUIDv4(), store, v.Title, v.Banner, v.Percent, v.Amount, v.Minimum, v.Cap, v.Budget); err != nil {
				fail()
				return
			}
		}
		writeJSON(w, 200, map[string]bool{"ok": true})
	default:
		w.WriteHeader(405)
	}
}

var voucherChanged = errors.New("Voucher berubah atau anggaran habis. Pilih ulang voucher sebelum memesan.")

// Always lock in ID order so concurrent carts containing the same stores serialize.
func voucherCuts(ctx context.Context, q voucherReader, ids []string, sub map[string]int64, lock bool) (map[string]int64, int64, error) {
	cuts := map[string]int64{}
	var total int64
	sort.Strings(ids)
	for _, id := range ids {
		if lock {
			var locked string
			if err := q.QueryRowContext(ctx, "SELECT id FROM store_vouchers WHERE id=? FOR UPDATE", id).Scan(&locked); err != nil {
				return nil, 0, voucherChanged
			}
		}
		var v storeVoucher
		if v.scan(q.QueryRowContext(ctx, voucherSelect+" WHERE v.id=?", id)) != nil || v.ID != id || cuts[v.Store] != 0 {
			return nil, 0, voucherChanged
		}
		n := v.discount(sub[v.Store])
		if n <= 0 {
			return nil, 0, voucherChanged
		}
		cuts[v.Store] = n
		total += n
	}
	return cuts, total, nil
}

// Resolve menu ownership from the catalog, including carts with several stores.
func (s *Server) voucherSubtotals(ctx context.Context, items []orderItemInput) (map[string]int64, error) {
	if len(items) > 100 {
		return nil, voucherChanged
	}
	sub := map[string]int64{}
	for _, it := range items {
		var sid string
		var price int64
		if it.MenuID == nil || it.Qty < 1 || it.Qty > 10000 || it.UnitPrice < 0 || it.UnitPrice > 1e10 || s.db.QueryRowContext(ctx, "SELECT store_id,price FROM store_menus WHERE id=? AND is_available=1", *it.MenuID).Scan(&sid, &price) != nil || price < 0 || price > 1e10 || it.StoreID == nil || *it.StoreID != sid {
			return nil, voucherChanged
		}
		sub[sid] += max(price, it.UnitPrice) * int64(it.Qty)
		if sub[sid] > 1e12 {
			return nil, voucherChanged
		}
	}
	return sub, nil
}

// For cash, the platform reimburses the driver for the portion the customer did
// not pay. For QRIS the store already receives its entire post-store-discount sale.
func recordFoodSubsidy(ctx context.Context, tx *sql.Tx, wallet, order string, before, delta int64) error {
	after := before + delta
	if _, err := tx.ExecContext(ctx, "UPDATE wallets SET balance=? WHERE id=?", after, wallet); err != nil {
		return err
	}
	_, err := tx.ExecContext(ctx, `INSERT INTO wallet_transactions(id,wallet_id,tx_type,amount,balance_before,balance_after,reference_type,reference_id,description)
 VALUES(?,?,'MANUAL_ADJUST',?,?,?,'ORDER',?,'Subsidi voucher aplikasi FlexFood')`, newUUIDv4(), wallet, delta, before, after, order)
	return err
}

// Checkout must not silently replace an expired quote with a more expensive order.
func matchesVoucherQuote(expected *int64, count int, code string, store, app int64) bool {
	if expected == nil {
		return count == 0
	}
	return *expected == store+app && (strings.TrimSpace(code) == "" || app > 0)
}
