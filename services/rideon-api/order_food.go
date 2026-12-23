package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"strings"
	"time"
	"unicode/utf8"
)

func storeOpen(manual bool, start, end string, now time.Time) bool {
	a, err := time.Parse("15:04", start)
	if !manual || err != nil {
		return false
	}
	b, err := time.Parse("15:04", end)
	if err != nil {
		return false
	}
	t := now.UTC().Add(7 * time.Hour)
	minutes := func(d time.Time) int { return d.Hour()*60 + d.Minute() }
	x, y, z := minutes(a), minutes(b), minutes(t)
	if x < y {
		return z >= x && z < y
	}
	return z >= x || z < y
}

type foodOption struct {
	Label string `json:"label"`
	Price int64  `json:"price"`
}
type foodChoices struct {
	Variant struct {
		Required bool         `json:"required"`
		Options  []foodOption `json:"options"`
	} `json:"variant_group"`
	Addons []foodOption `json:"addons"`
}

func parseChoices(raw string) (foodChoices, error) {
	var c foodChoices
	if strings.TrimSpace(raw) != "" {
		if err := json.Unmarshal([]byte(raw), &c); err != nil {
			return c, err
		}
	}
	for _, group := range [][]foodOption{c.Variant.Options, c.Addons} {
		seen := map[string]bool{}
		for _, v := range group {
			if v.Price < 0 || v.Price > 100000000 || strings.TrimSpace(v.Label) == "" || seen[v.Label] {
				return c, errors.New("opsi menu tidak sah")
			}
			seen[v.Label] = true
		}
	}
	if c.Variant.Required && len(c.Variant.Options) == 0 {
		return c, errors.New("varian wajib belum diisi")
	}
	return c, nil
}
func validMenuEdit(in menuInput) bool {
	if in.Stock != nil && (*in.Stock < 0 || *in.Stock > 1000000000) || in.Price < 0 || in.Price > 100000000 {
		return false
	}
	if in.CustomizationJSON != nil {
		_, err := parseChoices(*in.CustomizationJSON)
		return err == nil
	}
	return true
}
func (c foodChoices) price(base int64, it *orderItemInput) (int64, error) {
	if base <= 0 || base > 100000000 || it.Qty < 1 || it.Qty > 999 || len(it.Addons) > 50 || c.Variant.Required && it.Variant == "" {
		return 0, errors.New("Periksa jumlah dan varian wajib")
	}
	labels := []string{}
	total := base
	add := func(options []foodOption, label string) bool {
		for _, v := range options {
			if v.Label == label {
				total += v.Price
				labels = append(labels, label)
				return true
			}
		}
		return false
	}
	if it.Variant != "" && !add(c.Variant.Options, it.Variant) {
		return 0, errors.New("Varian berubah")
	}
	seen := map[string]bool{}
	for _, label := range it.Addons {
		if seen[label] || !add(c.Addons, label) {
			return 0, errors.New("Pilihan tambahan berubah")
		}
		seen[label] = true
	}
	if note := strings.TrimSpace(it.Notes); note != "" {
		labels = append(labels, note)
	}
	it.Notes = strings.Join(labels, " · ")
	if utf8.RuneCountInString(it.Notes) > 255 {
		return 0, errors.New("Catatan dan opsi terlalu panjang")
	}
	return total, nil
}

// All menu writes take the store lock first (same ordering as the gallery editor).
func reserveFood(ctx context.Context, tx *sql.Tx, req *createOrderRequest, store string) (string, error) {
	if store == "" || len(req.Items) == 0 || len(req.Items) > 100 {
		return "", errors.New("Pilih restoran dan menu")
	}
	var name, addr, start, end string
	var lat, lng float64
	var manual bool
	err := tx.QueryRowContext(ctx, `SELECT st.store_name,st.address,st.lat,st.lng,st.is_open,st.open_time,st.close_time FROM stores st JOIN users u ON u.id=st.user_id WHERE st.id=? AND u.status='ACTIVE' FOR UPDATE`, store).Scan(&name, &addr, &lat, &lng, &manual, &start, &end)
	if err != nil || !storeOpen(manual, start, end, time.Now()) {
		return "", errors.New("Restoran tidak tersedia atau di luar jadwal")
	}
	if addr == "" || lat != req.PickupLat || lng != req.PickupLng || addr != req.PickupAddress {
		return "", errors.New("Lokasi restoran berubah")
	}
	var sum int64
	for i := range req.Items {
		it := &req.Items[i]
		if it.MenuID == nil {
			return "", errors.New("Pilih menu yang tersedia")
		}
		var item, raw string
		var price int64
		var available bool
		err := tx.QueryRowContext(ctx, `SELECT name,price,COALESCE(customization_json,''),is_available FROM store_menus WHERE id=? AND store_id=? FOR UPDATE`, *it.MenuID, store).Scan(&item, &price, &raw, &available)
		if err != nil || !available || item != it.ItemName {
			return "", errors.New("Menu berubah atau nonaktif")
		}
		opts, err := parseChoices(raw)
		if err != nil {
			return "", errors.New("Opsi menu tidak tersedia")
		}
		unit, err := opts.price(price, it)
		if err != nil {
			return "", err
		}
		if unit != it.UnitPrice {
			return "", fmt.Errorf("Harga %s berubah menjadi Rp%d", item, unit)
		}
		it.UnitPrice = unit
		sum += unit * int64(it.Qty)
		res, err := tx.ExecContext(ctx, `UPDATE store_menus SET stock=stock-? WHERE id=? AND store_id=? AND stock>=?`, it.Qty, *it.MenuID, store, it.Qty)
		if err != nil {
			return "", errors.New("Gagal memesan stok")
		}
		if n, _ := res.RowsAffected(); n != 1 {
			return "", fmt.Errorf("Stok %s tidak cukup", item)
		}
	}
	if sum != req.ItemsSubtotal {
		return "", errors.New("Subtotal menu berubah")
	}
	return name, nil
}
func releaseReservation(ctx context.Context, tx *sql.Tx, id string) error {
	var state, pay string
	var total int64
	if err := tx.QueryRowContext(ctx, `SELECT COALESCE(stock_state,''),payment_status,total_customer_pay FROM orders WHERE id=? FOR UPDATE`, id).Scan(&state, &pay, &total); err != nil {
		return err
	}
	if state == "RESERVED" {
		res, err := tx.ExecContext(ctx, `UPDATE store_menus m JOIN (SELECT menu_id,SUM(qty) qty FROM order_items WHERE order_id=? GROUP BY menu_id) i ON i.menu_id=m.id SET m.stock=m.stock+i.qty`, id)
		if err != nil {
			return err
		}
		var count int64
		if err = tx.QueryRowContext(ctx, `SELECT COUNT(DISTINCT menu_id) FROM order_items WHERE order_id=?`, id).Scan(&count); err != nil {
			return err
		}
		if n, _ := res.RowsAffected(); count == 0 || n != count {
			return errors.New("stok tidak dapat dikembalikan")
		}
		if _, err = tx.ExecContext(ctx, `UPDATE orders SET stock_state='RELEASED' WHERE id=?`, id); err != nil {
			return err
		}
	}
	if pay == "UNPAID" || pay == "PENDING" || pay == "PAID" && total == 0 {
		return finishOrderPromo(ctx, tx, id, "RELEASED")
	}
	// A paid rejection is not a refund or authority to reissue the quota.
	return finishOrderPromo(ctx, tx, id, "REVIEW")
}
func newPickupCode() (string, error) {
	n, err := rand.Int(rand.Reader, big.NewInt(1000000))
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("%06d", n.Int64()), nil
}
