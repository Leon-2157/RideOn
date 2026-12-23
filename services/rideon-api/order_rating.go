package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
)

const rateableOrderSQL = `(o.status='COMPLETED' AND o.payment_status<>'REFUNDED' AND
	((o.payment_status='PAID' AND o.total_customer_pay>0) OR ` + orderZeroDueSQL + `))`

const orderRatingColumns = `rt.id,rt.driver_score,rt.store_score,COALESCE(rt.comment,''),rt.verified_at IS NOT NULL`

type orderRating struct {
	id            sql.NullString
	driver, store sql.NullInt64
	comment       string
	verified      bool
}

func (rt *orderRating) destinations() []any {
	return []any{&rt.id, &rt.driver, &rt.store, &rt.comment, &rt.verified}
}

func storedRatingScore(score sql.NullInt64) any {
	if score.Valid && score.Int64 >= 1 && score.Int64 <= 5 {
		return score.Int64
	}
	return nil
}

func (rt orderRating) addFields(out map[string]any) {
	out["rating_driver_score"] = storedRatingScore(rt.driver)
	out["rating_store_score"] = storedRatingScore(rt.store)
	out["rating_comment"] = rt.comment
	switch {
	case rt.verified:
		out["rating_source"] = "VERIFIED"
	case rt.id.Valid:
		out["rating_source"] = "LEGACY"
	default:
		out["rating_source"] = nil
	}
}

func ratingTargets(eligible bool, service, driver, store string) (bool, bool) {
	return eligible && driver != "", eligible && service == "FLEX_FOOD" && store != ""
}

func validRatingScore(score *int) bool { return score == nil || (*score >= 1 && *score <= 5) }

func sameRatingScore(saved sql.NullInt64, incoming *int) bool {
	if incoming == nil {
		return !saved.Valid
	}
	return saved.Valid && saved.Int64 == int64(*incoming)
}

func (s *Server) handleOrderRating(w http.ResponseWriter, r *http.Request, orderID string) {
	w.Header().Set("Cache-Control", "no-store")
	owner, ok := s.orderCustomer(w, r)
	if !ok {
		return
	}
	var body struct {
		CustomerID  string `json:"customer_id"`
		DriverScore *int   `json:"driver_score"`
		StoreScore  *int   `json:"store_score"`
		Comment     string `json:"comment"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF {
		authError(w, 400, "Isi ulasan tidak valid")
		return
	}
	if body.CustomerID != "" && body.CustomerID != owner {
		authError(w, 403, "Pemilik pesanan tidak cocok")
		return
	}
	if !validRatingScore(body.DriverScore) || !validRatingScore(body.StoreScore) || (body.DriverScore == nil && body.StoreScore == nil) {
		authError(w, 400, "Pilih setidaknya satu nilai antara 1 dan 5")
		return
	}

	ctx := r.Context()
	fail := func() { authError(w, 503, "Ulasan belum dapat disimpan. Coba lagi.") }
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		fail()
		return
	}
	defer tx.Rollback()
	// This lock serializes submissions for one order. Partner locks serialize
	// averages across distinct orders; at READ COMMITTED each average sees the prior commit.
	var eligible bool
	var service, driver, store string
	err = tx.QueryRowContext(ctx, `SELECT `+rateableOrderSQL+`,o.service_type,COALESCE(o.driver_id,''),COALESCE(o.store_id,'')
		FROM orders o WHERE o.id=? AND o.customer_id=? FOR UPDATE`, orderID, owner).Scan(&eligible, &service, &driver, &store)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 404, "Pesanan tidak ditemukan")
		return
	}
	if err != nil {
		fail()
		return
	}
	canDriver, canStore := ratingTargets(eligible, service, driver, store)
	if body.DriverScore != nil && !canDriver || body.StoreScore != nil && !canStore {
		authError(w, 409, "Pesanan atau mitra belum memenuhi syarat ulasan")
		return
	}

	var saved orderRating
	err = tx.QueryRowContext(ctx, `SELECT `+orderRatingColumns+` FROM ratings rt WHERE rt.order_id=?`, orderID).Scan(saved.destinations()...)
	if err == nil {
		out := ratingResponse(orderID, saved)
		if sameRatingScore(saved.driver, body.DriverScore) && sameRatingScore(saved.store, body.StoreScore) && saved.comment == body.Comment {
			out["idempotent"] = true
			writeJSON(w, 200, out)
		} else {
			out["error"] = "Ulasan pesanan sudah tersimpan"
			writeJSON(w, 409, out)
		}
		return
	}
	if !errors.Is(err, sql.ErrNoRows) {
		fail()
		return
	}

	// Lock and reference only the reviewed partners, always driver before store.
	var driverTarget, storeTarget any
	var lockedID string
	if body.DriverScore != nil {
		if err := tx.QueryRowContext(ctx, `SELECT id FROM drivers WHERE id=? FOR UPDATE`, driver).Scan(&lockedID); err != nil {
			fail()
			return
		}
		driverTarget = driver
		saved.driver = sql.NullInt64{Int64: int64(*body.DriverScore), Valid: true}
	}
	if body.StoreScore != nil {
		if err := tx.QueryRowContext(ctx, `SELECT id FROM stores WHERE id=? FOR UPDATE`, store).Scan(&lockedID); err != nil {
			fail()
			return
		}
		storeTarget = store
		saved.store = sql.NullInt64{Int64: int64(*body.StoreScore), Valid: true}
	}
	saved.id = sql.NullString{String: newUUIDv4(), Valid: true}
	saved.comment, saved.verified = body.Comment, true
	if _, err = tx.ExecContext(ctx, `INSERT INTO ratings
		(id,order_id,customer_id,driver_id,store_id,driver_score,store_score,comment,verified_at)
		VALUES (?,?,?,?,?,?,?,?,NOW())`, saved.id.String, orderID, owner, driverTarget, storeTarget, saved.driver, saved.store, saved.comment); err != nil {
		fail()
		return
	}
	if body.DriverScore != nil {
		if err := updateOrderRatingAverage(ctx, tx, "drivers", "driver", driver); err != nil {
			fail()
			return
		}
	}
	if body.StoreScore != nil {
		if err := updateOrderRatingAverage(ctx, tx, "stores", "store", store); err != nil {
			fail()
			return
		}
	}
	if err := tx.Commit(); err != nil {
		fail()
		return
	}
	writeJSON(w, 201, ratingResponse(orderID, saved))
}

func ratingResponse(orderID string, saved orderRating) map[string]any {
	out := map[string]any{"id": saved.id.String, "order_id": orderID, "saved": true,
		"can_rate": false, "can_rate_driver": false, "can_rate_store": false}
	saved.addFields(out)
	return out
}

func updateOrderRatingAverage(ctx context.Context, tx *sql.Tx, table, target, id string) error {
	// Only C10 writes prove an explicit, eligible submission. Leave old rows intact,
	// including fives, without treating their scores as proof of intent.
	idColumn, scoreColumn := target+"_id", target+"_score"
	query := `SELECT ROUND(AVG(rt.` + scoreColumn + `),2) FROM ratings rt
		JOIN orders o ON o.id=rt.order_id AND o.customer_id=rt.customer_id AND o.` + idColumn + `=rt.` + idColumn + `
		WHERE rt.` + idColumn + `=? AND rt.verified_at IS NOT NULL AND rt.` + scoreColumn + ` BETWEEN 1 AND 5 AND ` + rateableOrderSQL
	if target == "store" {
		query += ` AND o.service_type='FLEX_FOOD'`
	}
	var average string
	if err := tx.QueryRowContext(ctx, query, id).Scan(&average); err != nil {
		return err
	}
	_, err := tx.ExecContext(ctx, `UPDATE `+table+` SET rating_avg=? WHERE id=?`, average, id)
	return err
}
