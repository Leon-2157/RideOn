package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"net/http"
	"strings"
)

// Fresh installs and upgrades use the same additive DDL. Historical used_count
// is not a per-order record: never synthesize reservations from it or promo_code.
func ensureOrderPromoSchema(db *sql.DB) error {
	_, err := db.Exec(`CREATE TABLE IF NOT EXISTS order_promo_reservations (
		order_id VARCHAR(36) NOT NULL PRIMARY KEY,
		promotion_id VARCHAR(36) NOT NULL,
		discount_amount BIGINT NOT NULL,
		state ENUM('RESERVED','RELEASED','CONSUMED','REVIEW') NOT NULL DEFAULT 'RESERVED',
		reserved_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
		resolved_at TIMESTAMP NULL DEFAULT NULL,
		KEY idx_promo_state (promotion_id,state),
		CONSTRAINT fk_order_promo_order FOREIGN KEY (order_id) REFERENCES orders(id),
		CONSTRAINT fk_order_promo_promotion FOREIGN KEY (promotion_id) REFERENCES promotions(id)
	) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`)
	return err
}

type promoConflict string

func (p promoConflict) Error() string { return string(p) }

func promoError(w http.ResponseWriter, err error) {
	var conflict promoConflict
	if errors.As(err, &conflict) {
		authError(w, http.StatusConflict, conflict.Error())
	} else {
		authError(w, http.StatusInternalServerError, "Gagal memeriksa reservasi promo")
	}
}

type promoQuote struct {
	id, code string
	discount int64
}

const promoPeriodSQL = `is_active=1 AND (start_at IS NULL OR start_at<=NOW()) AND (end_at IS NULL OR end_at>=NOW())`

func quoteOrderPromo(ctx context.Context, db orderReader, code string, gross int64, service, store string) (promoQuote, error) {
	code = strings.ToUpper(strings.TrimSpace(code))
	if code == "" {
		return promoQuote{}, nil
	}
	query := `SELECT id,code,discount_type,discount_value,min_order_amount,COALESCE(max_discount_amount,0),quota,used_count,service_type,COALESCE(store_id,'') FROM promotions WHERE code=? AND ` + promoPeriodSQL
	if _, checkout := db.(*sql.Tx); checkout {
		query += ` FOR UPDATE`
	}
	var q promoQuote
	var kind, svc, shop string
	var value, minimum, cap, quota, used int64
	err := db.QueryRowContext(ctx, query, code).Scan(&q.id, &q.code, &kind, &value, &minimum, &cap, &quota, &used, &svc, &shop)
	if errors.Is(err, sql.ErrNoRows) {
		return promoQuote{}, promoConflict("Kode promo tidak ditemukan atau di luar masa berlaku")
	}
	if err != nil {
		return promoQuote{}, err
	}
	if quota < 0 || used < 0 || minimum < 0 || strings.TrimSpace(svc) == "" {
		return promoQuote{}, promoConflict("Aturan promo tidak valid")
	}
	if quota > 0 && used >= quota {
		return promoQuote{}, promoConflict("Kuota kode promo sudah habis")
	}
	if !promoServiceMatches(svc, service) {
		return promoQuote{}, promoConflict(fmt.Sprintf("Kode promo ini khusus untuk layanan %s", svc))
	}
	if shop != "" && (service != "FLEX_FOOD" || strings.TrimSpace(store) != shop) {
		return promoQuote{}, promoConflict("Kode promo ini hanya berlaku untuk restoran tertentu")
	}
	if gross < minimum {
		return promoQuote{}, promoConflict(fmt.Sprintf("Minimal transaksi Rp %d untuk memakai kode promo ini", minimum))
	}
	q.discount = promoAmount(gross, kind, value, cap)
	if q.discount == 0 {
		return promoQuote{}, promoConflict("Kode promo tidak menghasilkan diskon yang berlaku")
	}
	return q, nil
}

func promoAmount(gross int64, kind string, value, cap int64) int64 {
	if gross <= 0 || value <= 0 || cap < 0 {
		return 0
	}
	switch kind {
	case "PERCENTAGE":
		if value > 100 {
			return 0
		}
		// Floor to whole rupiah without overflowing gross * percent.
		value = gross/100*value + (gross%100)*value/100
	case "FIXED":
	default:
		return 0
	}
	if cap > 0 {
		value = min(value, cap)
	}
	return min(value, gross)
}

// Called after inserting the new order, while still holding the quote's lock.
func reserveOrderPromo(ctx context.Context, tx *sql.Tx, orderID string, q promoQuote) error {
	if q.id == "" {
		return nil
	}
	res, err := tx.ExecContext(ctx, `UPDATE promotions SET used_count=used_count+1 WHERE id=? AND (quota=0 OR used_count<quota) AND `+promoPeriodSQL, q.id)
	if err != nil {
		return err
	}
	n, err := res.RowsAffected()
	if err != nil {
		return err
	}
	if n != 1 {
		return promoConflict("Kuota habis atau masa berlaku promo telah berakhir")
	}
	_, err = tx.ExecContext(ctx, `INSERT INTO order_promo_reservations(order_id,promotion_id,discount_amount) VALUES(?,?,?)`, orderID, q.id, q.discount)
	return err
}

// Caller holds the order lock. A missing row means no C07 reservation, even
// if an older order carries a code. Only RELEASED returns quota to inventory.
func finishOrderPromo(ctx context.Context, tx *sql.Tx, orderID, target string) error {
	var id, state string
	err := tx.QueryRowContext(ctx, `SELECT promotion_id,state FROM order_promo_reservations WHERE order_id=? FOR UPDATE`, orderID).Scan(&id, &state)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	if err != nil || state != "RESERVED" {
		return err
	}
	if target == "RELEASED" {
		res, err := tx.ExecContext(ctx, `UPDATE promotions SET used_count=used_count-1 WHERE id=? AND used_count>0`, id)
		if err != nil {
			return err
		}
		if n, err := res.RowsAffected(); err != nil || n != 1 {
			return errors.New("kuota promo tidak konsisten")
		}
	}
	_, err = tx.ExecContext(ctx, `UPDATE order_promo_reservations SET state=?,resolved_at=NOW() WHERE order_id=? AND state='RESERVED'`, target, orderID)
	return err
}
