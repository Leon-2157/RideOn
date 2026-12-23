package main

import (
	"context"
	"database/sql"
	"errors"
	"net/http"
)

func ensureSettlementSchema(db *sql.DB) error {
	for _, ddl := range []string{
		`CREATE TABLE IF NOT EXISTS order_cash_receipts (
  order_id VARCHAR(36) PRIMARY KEY, driver_id VARCHAR(36) NOT NULL,
  order_version BIGINT NOT NULL, amount BIGINT NOT NULL,
  received_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  FOREIGN KEY(order_id) REFERENCES orders(id)
 ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS order_settlement_posts (
  order_id VARCHAR(36) PRIMARY KEY, post_id VARCHAR(36) NOT NULL UNIQUE,
  order_version BIGINT NOT NULL, payment_method VARCHAR(16) NOT NULL,
  order_amount BIGINT NOT NULL, cash_amount BIGINT NOT NULL, qr_received BIGINT NOT NULL,
  unique_unallocated BIGINT NOT NULL, discount_amount BIGINT NOT NULL,
  driver_commission BIGINT NOT NULL, store_commission BIGINT NOT NULL, service_fee BIGINT NOT NULL,
  driver_delivery BIGINT NOT NULL, store_items BIGINT NOT NULL, driver_advance BIGINT NOT NULL, driver_parking BIGINT NOT NULL,
  posted_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  FOREIGN KEY(order_id) REFERENCES orders(id)
 ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS order_refund_cases (
  payment_event_id VARCHAR(128) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
  order_id VARCHAR(36) NOT NULL, reason VARCHAR(32) NOT NULL,
  state VARCHAR(24) NOT NULL DEFAULT 'REVIEW',
  created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  INDEX refund_order(order_id),
  FOREIGN KEY(order_id) REFERENCES orders(id),
  FOREIGN KEY(payment_event_id) REFERENCES order_payment_inbox(event_id)
 ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS order_refund_operations (
  payment_event_id VARCHAR(128) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
  requested_by VARCHAR(36) NOT NULL, amount BIGINT NOT NULL,
  simulator_reference VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin UNIQUE,
  confirmed_at DATETIME(6) NULL,
  FOREIGN KEY(payment_event_id) REFERENCES order_refund_cases(payment_event_id)
 ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS order_refund_parts (
  idempotency_key VARCHAR(128) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
  payment_event_id VARCHAR(128) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
  requested_by VARCHAR(36) NOT NULL, amount BIGINT NOT NULL, refunded_before BIGINT NOT NULL,
  state VARCHAR(24) NOT NULL DEFAULT 'PROCESSING',
  attempt_count INT UNSIGNED NOT NULL DEFAULT 1,
  requested_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  last_attempt_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
  simulator_reference VARCHAR(64) CHARACTER SET ascii COLLATE ascii_bin UNIQUE,
  confirmed_at DATETIME(6) NULL,
  UNIQUE KEY refund_event(payment_event_id,refunded_before),
  FOREIGN KEY(payment_event_id) REFERENCES order_refund_cases(payment_event_id)
 ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
	} {
		if _, err := db.Exec(ddl); err != nil {
			return err
		}
	}
	return nil
}

func reviewOrderRefund(ctx context.Context, tx *sql.Tx, id, reason string) error {
	_, err := tx.ExecContext(ctx, `INSERT INTO order_refund_cases(payment_event_id,order_id,reason) SELECT event_id,order_id,? FROM order_payment_inbox WHERE order_id=? ON DUPLICATE KEY UPDATE state=order_refund_cases.state`, reason, id)
	return err
}

func (s *Server) confirmOrderCash(w http.ResponseWriter, r *http.Request, id string) {
	w.Header().Set("Cache-Control", "no-store")
	if !paymentQAEnabled() || s.db == nil {
		authError(w, 503, "Konfirmasi tunai tahap 3 belum aktif di lingkungan ini")
		return
	}
	role, driver := s.orderActor(w, r)
	if role == "" {
		return
	}
	if role != "DRIVER" {
		authError(w, 403, "Hanya driver penerima yang dapat mengonfirmasi tunai")
		return
	}
	var in struct {
		Version int64 `json:"order_version"`
		Amount  int64 `json:"received_amount"`
	}
	if !decodePaymentBody(w, r, &in) {
		return
	}
	if in.Version <= 0 || in.Amount <= 0 {
		authError(w, 400, "Nilai dan versi konfirmasi wajib diisi")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		authError(w, 503, "Konfirmasi tunai tertunda")
		return
	}
	defer tx.Rollback()
	o, err := readPaymentOrder(ctx, tx, id, true)
	if err != nil {
		authError(w, 404, "Pesanan tidak tersedia")
		return
	}
	var assigned, receiptStatus string
	if err = tx.QueryRowContext(ctx, `SELECT COALESCE(driver_id,''),COALESCE(receipt_status,'') FROM orders WHERE id=?`, id).Scan(&assigned, &receiptStatus); err != nil {
		authError(w, 503, "Penugasan tidak dapat diperiksa")
		return
	}
	if driver != assigned {
		authError(w, 403, "Pesanan bukan penugasan driver ini")
		return
	}
	var recordedDriver string
	var version, amount int64
	err = tx.QueryRowContext(ctx, `SELECT driver_id,order_version,amount FROM order_cash_receipts WHERE order_id=?`, id).Scan(&recordedDriver, &version, &amount)
	if err == nil {
		if recordedDriver != driver || version != in.Version || amount != in.Amount {
			authError(w, 409, "Konfirmasi tunai telah tercatat dengan isi berbeda")
			return
		}
		writeJSON(w, 200, map[string]any{"status": "CONFIRMED", "order_id": id, "amount": amount, "order_version": o.Version})
		return
	}
	if !errors.Is(err, sql.ErrNoRows) {
		authError(w, 503, "Konfirmasi tunai tidak dapat diperiksa")
		return
	}
	if o.Status != "DELIVERED" || o.Paid != "UNPAID" || o.Method != "CASH" || in.Amount != o.Base || in.Version != o.Version || o.Intent == "" || (o.Service == "FLEX_SEND" && receiptStatus != "CONFIRMED") {
		authError(w, 409, "Tagihan atau bukti penyerahan belum sesuai")
		return
	}
	if o.Service == "FLEX_FOOD" || o.Discount != 0 || o.Base <= 0 {
		authError(w, 409, "Pembagian tunai belum didukung untuk tagihan ini")
		return
	}
	var wallet string
	if err = tx.QueryRowContext(ctx, `SELECT id FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa' FOR SHARE`).Scan(&wallet); err != nil {
		authError(w, 503, "Wallet platform QA belum tersedia")
		return
	}
	if _, err = tx.ExecContext(ctx, `INSERT INTO order_cash_receipts(order_id,driver_id,order_version,amount) VALUES(?,?,?,?)`, id, driver, in.Version, in.Amount); err != nil {
		authError(w, 503, "Konfirmasi tunai tertunda")
		return
	}
	if _, err = tx.ExecContext(ctx, `UPDATE orders SET payment_status='PAID',order_version=order_version+1 WHERE id=?`, id); err != nil {
		authError(w, 503, "Konfirmasi tunai tertunda")
		return
	}
	if err = tx.Commit(); err != nil {
		authError(w, 503, "Konfirmasi tunai tertunda")
		return
	}
	writeJSON(w, 200, map[string]any{"status": "CONFIRMED", "order_id": id, "amount": in.Amount, "order_version": o.Version + 1})
}

func (s *Server) handleOrderFinancial(w http.ResponseWriter, r *http.Request, id string, admin bool) {
	if s.db == nil {
		authError(w, 503, "Pencatatan belum tersedia")
		return
	}
	if admin {
		role, _ := s.orderActor(w, r)
		if role == "" {
			return
		}
		if role != "ADMIN" {
			authError(w, 403, "Akses finansial ditolak")
			return
		}
	} else if !s.ownsOrder(w, r, id, "CUSTOMER") {
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	o, err := readPaymentOrder(r.Context(), s.db, id, false)
	if err != nil {
		authError(w, 404, "Pesanan tidak tersedia")
		return
	}
	ctx := r.Context()
	var cash, posted bool
	var refunds, reviews int
	if err = s.db.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM order_cash_receipts WHERE order_id=?),
		EXISTS(SELECT 1 FROM order_settlement_posts WHERE order_id=?),
		(SELECT COUNT(*) `+refundCaseFrom+` WHERE c.order_id=? AND `+refundCaseState+`<>'SUCCESS_SIMULATED'),
		(SELECT COUNT(*) FROM order_payment_inbox WHERE order_id=? AND disposition='REVIEW')`, id, id, id, id).Scan(&cash, &posted, &refunds, &reviews); err != nil {
		authError(w, 503, "Pencatatan belum tersedia")
		return
	}
	out := map[string]any{"order_id": id, "order_version": o.Version, "order_status": o.Status, "payment_method": o.Method, "payment_status": o.Paid, "order_amount": o.Base, "cash_confirmed": cash, "settlement_posted": posted, "refund_review_count": refunds, "payment_review_count": reviews}
	if admin {
		queries := map[string]string{
			"events": `SELECT event_id,attempt_id,reference_id,order_version,environment,base_amount,payable_amount,received_amount,received_amount-payable_amount AS difference,disposition,reason FROM order_payment_inbox WHERE order_id=? ORDER BY processed_at,event_id LIMIT 100`,
			"refund_cases": `SELECT c.payment_event_id,` + refundCaseState + ` AS state,c.reason,c.created_at,p.received_amount,
				op.requested_by,op.amount,op.simulator_reference,op.confirmed_at ` + refundCaseFrom + ` WHERE c.order_id=? ORDER BY c.created_at LIMIT 100`,
			"refund_parts": `SELECT rp.payment_event_id,rp.idempotency_key,c.reason,rp.requested_by,rp.requested_at,rp.attempt_count,
				rp.last_attempt_at,IF(rp.state='PROCESSING' OR (` + confirmedPartSQL + `),rp.state,'UNKNOWN') AS state,
				rp.amount,rp.refunded_before,IF(` + confirmedPartSQL + `,rp.refunded_before+rp.amount,NULL) AS cumulative_amount,
				rp.simulator_reference,rp.confirmed_at
				FROM order_refund_parts rp JOIN order_refund_cases c ON c.payment_event_id=rp.payment_event_id
				WHERE c.order_id=? ORDER BY rp.last_attempt_at DESC,rp.idempotency_key LIMIT 100`,
			"posts":          `SELECT post_id,payment_method,order_version,order_amount,cash_amount,qr_received,unique_unallocated,discount_amount,driver_commission,store_commission,service_fee,driver_delivery,store_items,driver_advance,driver_parking FROM order_settlement_posts WHERE order_id=?`,
			"wallet_entries": `SELECT tx_type,amount,balance_before,balance_after,w.owner_type FROM wallet_transactions t JOIN wallets w ON t.wallet_id=w.id WHERE reference_type='ORDER' AND reference_id=? ORDER BY t.created_at,t.id LIMIT 100`,
		}
		for name, query := range queries {
			rows, e := s.db.QueryContext(ctx, query, id)
			if e != nil {
				authError(w, 503, "Jejak transaksi belum tersedia")
				return
			}
			fields, e := rows.Columns()
			if e != nil {
				rows.Close()
				authError(w, 503, "Jejak transaksi belum tersedia")
				return
			}
			entries := make([]map[string]any, 0)
			for rows.Next() {
				values := make([]any, len(fields))
				dest := make([]any, len(fields))
				for i := range dest {
					dest[i] = &values[i]
				}
				if e = rows.Scan(dest...); e != nil {
					break
				}
				entry := map[string]any{}
				for i, key := range fields {
					if b, ok := values[i].([]byte); ok {
						entry[key] = string(b)
					} else {
						entry[key] = values[i]
					}
				}
				entries = append(entries, entry)
			}
			if e == nil {
				e = rows.Err()
			}
			rows.Close()
			if e != nil {
				authError(w, 503, "Jejak transaksi belum tersedia")
				return
			}
			out[name] = entries
		}
	}
	writeJSON(w, 200, out)
}
