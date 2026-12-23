package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"
	"unicode/utf8"

	"rideon-api/internal/auth"
	"rideon-api/internal/finance"
)

type orderItemInput struct {
	Unit          string   `json:"unit"`
	LocationIndex *int     `json:"location_index"`
	Variant       string   `json:"variant"`
	Addons        []string `json:"addons"`
	MenuID        *string  `json:"menu_id"`
	ItemName      string   `json:"item_name"`
	UnitPrice     int64    `json:"unit_price"`
	Qty           int      `json:"qty"`
	Notes         string   `json:"notes"`
}

type estimateOrderRequest struct {
	PaymentMethod     string             `json:"payment_method"`
	PickupAddress     string             `json:"pickup_address"`
	Locations         []shoppingLocation `json:"shopping_locations"`
	ServiceType       string             `json:"service_type"`
	VehicleType       string             `json:"vehicle_type"`
	StoreID           *string            `json:"store_id"`
	PickupLat         float64            `json:"pickup_lat"`
	PickupLng         float64            `json:"pickup_lng"`
	DropoffLat        float64            `json:"dropoff_lat"`
	DropoffLng        float64            `json:"dropoff_lng"`
	ExtraStops        int                `json:"extra_stops"`
	ItemsSubtotal     int64              `json:"items_subtotal"`
	Items             []orderItemInput   `json:"items"`
	TalanganEstAmount int64              `json:"talangan_est_amount"`
	PromoCode         string             `json:"promo_code"`
}

func validRideInputs(service, vehicle string, a, b, c, d float64, items, advance int64, stops int) bool {
	if map[string]string{"RIDE_MOTOR": "MOTOR", "RIDE_MOBIL": "MOBIL", "FLEX_FOOD": "MOTOR", "FLEX_SEND": "MOTOR"}[service] != vehicle || vehicle == "" {
		return false
	}
	valid := func(lat, lng float64) bool {
		return lat >= -90 && lat <= 90 && lng >= -180 && lng <= 180 && (lat != 0 || lng != 0) && !(lat == -2.5 && lng == 118)
	}
	return valid(a, b) && valid(c, d) && (a != c || b != d) && items >= 0 && items <= 1000000000 && advance >= 0 && advance <= 1000000000 && stops >= 0 && stops <= 20 && (service == "FLEX_FOOD" || items == 0) && (service == "FLEX_SEND" || advance == 0 && stops == 0)
}

func effectiveExtraStops(serviceType string, requested int) int {
	if serviceType != "FLEX_SEND" || requested <= 0 {
		return 0
	}
	if requested > 5 {
		return 5
	}
	return requested
}

func (s *Server) handleOrderEstimate(w http.ResponseWriter, r *http.Request) {
	s.estimateWithPricing(w, r, s.loadPricingRule, s.checkoutReady)
}

func (s *Server) estimateWithPricing(w http.ResponseWriter, r *http.Request, pricing func(context.Context, string) (pricingRuleRow, error), ready checkoutGate) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var req estimateOrderRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	serviceType, vehicleType := normalizeServiceAndVehicle(req.ServiceType, req.VehicleType)
	method := strings.ToUpper(strings.TrimSpace(req.PaymentMethod))
	if !validRideInputs(req.ServiceType, req.VehicleType, req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng, req.ItemsSubtotal, req.TalanganEstAmount, req.ExtraStops) {
		authError(w, 400, "Periksa layanan, kendaraan, nominal dan kedua pin")
		return
	}
	if serviceType == "FLEX_SEND" {
		if !validShopping(req.Locations, req.Items, req.PickupAddress, req.PickupLat, req.PickupLng, req.ExtraStops, req.TalanganEstAmount) {
			authError(w, 400, "Periksa lokasi, daftar belanja, satuan dan estimasi")
			return
		}
	} else if len(req.Locations) > 0 {
		authError(w, 400, "Lokasi belanja hanya untuk FlexSend")
		return
	}
	if !ready(w, r, serviceType, method, req.PromoCode) {
		return
	}
	distanceKm, durationMin, routeSource := s.orderRoute(r.Context(), req.Locations, req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng)
	if routeSource == "" {
		authError(w, 400, "Pin lokasi belanja tidak sah")
		return
	}

	rule, err := pricing(r.Context(), serviceType)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	extraStops := effectiveExtraStops(serviceType, req.ExtraStops)
	deliveryFee := finance.ComputeDeliveryFee(
		distanceKm, rule.BaseDistanceKm, rule.BaseFare, rule.PerKmFare, rule.MinFare, extraStops, rule.ExtraStopFee,
	)
	appServiceFee := rule.PlatformFeeFixed
	itemsSubtotal := req.ItemsSubtotal
	if serviceType == "FLEX_SEND" {
		// FlexSend shopping items are a checklist; cost is tracked via talangan_est_amount / talangan_actual_amount.
		itemsSubtotal = 0
	} else if itemsSubtotal == 0 && len(req.Items) > 0 {
		for _, it := range req.Items {
			qty := it.Qty
			if qty <= 0 {
				qty = 1
			}
			itemsSubtotal += it.UnitPrice * int64(qty)
		}
	}

	storeID := ""
	if req.StoreID != nil {
		storeID = strings.TrimSpace(*req.StoreID)
	}
	if !validCharge(deliveryFee, appServiceFee, itemsSubtotal, req.TalanganEstAmount) {
		authError(w, 409, "Komponen tarif belum mendukung pelunasan")
		return
	}
	grossAmount := deliveryFee + appServiceFee + itemsSubtotal + req.TalanganEstAmount
	discount, promoMsg := s.calculatePromoDiscount(r.Context(), req.PromoCode, grossAmount, serviceType, storeID)
	totalCustomerPay := grossAmount - discount
	if totalCustomerPay < 0 {
		totalCustomerPay = 0
	}

	split := finance.CalculateCommission(deliveryFee, itemsSubtotal, rule.DriverCommissionBPS, rule.StoreCommissionBPS)

	writeJSON(w, http.StatusOK, map[string]any{
		"service_type":   serviceType,
		"vehicle_type":   vehicleType,
		"payment_method": method,
		"distance_km":    distanceKm, "route_source": routeSource,
		"duration_min":               durationMin,
		"extra_stops":                extraStops,
		"extra_stop_fee":             int64(extraStops) * rule.ExtraStopFee,
		"delivery_fee":               deliveryFee,
		"app_service_fee":            appServiceFee,
		"service_fee":                appServiceFee,
		"items_subtotal":             itemsSubtotal,
		"talangan_est_amount":        req.TalanganEstAmount,
		"discount_amount":            discount,
		"promo_applied":              discount > 0,
		"promo_code":                 strings.ToUpper(strings.TrimSpace(req.PromoCode)),
		"promo_message":              promoMsg,
		"total_customer_pay":         totalCustomerPay,
		"platform_commission_driver": split.DriverCommission,
		"platform_commission_store":  split.StoreCommission,
	})
}

type pricingRuleRow struct {
	BaseFare            int64
	BaseDistanceKm      float64
	PerKmFare           int64
	MinFare             int64
	ExtraStopFee        int64
	DriverCommissionBPS int64
	StoreCommissionBPS  int64
	PlatformFeeFixed    int64
}

func (s *Server) loadPricingRule(ctx context.Context, serviceType string) (pricingRuleRow, error) {
	if s.db == nil {
		return pricingRuleRow{}, errors.New("Tarif tidak tersedia")
	}
	return readPricingRule(ctx, s.db, serviceType)
}

func readPricingRule(ctx context.Context, db orderReader, serviceType string) (pricingRuleRow, error) {
	var row pricingRuleRow
	err := db.QueryRowContext(ctx, `
		SELECT base_fare, base_distance_km, per_km_fare, min_fare, extra_stop_fee,
		       CAST(driver_commission_pct*100 AS SIGNED), CAST(store_commission_pct*100 AS SIGNED), platform_fee_fixed
		FROM pricing_rules WHERE service_type = ? AND is_active=1 LIMIT 1 FOR SHARE
	`, serviceType).Scan(
		&row.BaseFare, &row.BaseDistanceKm, &row.PerKmFare, &row.MinFare, &row.ExtraStopFee,
		&row.DriverCommissionBPS, &row.StoreCommissionBPS, &row.PlatformFeeFixed,
	)

	if err == nil && (row.DriverCommissionBPS < 0 || row.DriverCommissionBPS > 10000 || row.StoreCommissionBPS < 0 || row.StoreCommissionBPS > 10000) {
		err = errors.New("persentase komisi tidak valid")
	}
	return row, err
}

func promoServiceMatches(promoService, orderService string) bool {
	ps := strings.ToUpper(strings.TrimSpace(promoService))
	os := strings.ToUpper(strings.TrimSpace(orderService))
	if ps == "" || ps == "ALL" {
		return true
	}
	if ps == "FLEX_RIDE" {
		return os == "RIDE_MOTOR" || os == "RIDE_MOBIL" || os == "FLEX_RIDE"
	}
	return ps == os
}

func (s *Server) calculatePromoDiscount(ctx context.Context, code string, orderAmount int64, serviceType, storeID string) (int64, string) {
	if s.db == nil {
		return 0, ""
	}
	return readPromoDiscount(ctx, s.db, code, orderAmount, serviceType, storeID)
}

func readPromoDiscount(ctx context.Context, db orderReader, code string, orderAmount int64, serviceType, storeID string) (int64, string) {
	q, err := quoteOrderPromo(ctx, db, code, orderAmount, serviceType, storeID)
	var conflict promoConflict
	switch {
	case errors.As(err, &conflict):
		return 0, conflict.Error()
	case err != nil:
		return 0, "Gagal memeriksa promo"
	case q.id == "":
		return 0, ""
	default:
		return q.discount, "Kode promo berhasil diterapkan"
	}
}

func normalizeServiceAndVehicle(rawService, rawVehicle string) (string, string) {
	st := strings.ToUpper(strings.TrimSpace(rawService))
	vt := strings.ToUpper(strings.TrimSpace(rawVehicle))
	switch st {
	case "RIDE_MOBIL":
		vt = "MOBIL"
	case "RIDE_MOTOR", "FLEX_FOOD", "FLEX_SEND":
		if vt != "MOBIL" {
			vt = "MOTOR"
		}
	default:
		if vt == "MOBIL" {
			st = "RIDE_MOBIL"
		} else {
			st = "RIDE_MOTOR"
			vt = "MOTOR"
		}
	}
	return st, vt
}

type createOrderRequest struct {
	Locations         []shoppingLocation `json:"shopping_locations"`
	ExpectedTotal     *int64             `json:"expected_total"`
	IdempotencyKey    string             `json:"idempotency_key"`
	ServiceType       string             `json:"service_type"`
	CustomerID        string             `json:"customer_id"`
	StoreID           *string            `json:"store_id"`
	VehicleType       string             `json:"vehicle_type"`
	PaymentMethod     string             `json:"payment_method"` // CASH or QRIS
	PickupAddress     string             `json:"pickup_address"`
	PickupLat         float64            `json:"pickup_lat"`
	PickupLng         float64            `json:"pickup_lng"`
	DropoffAddress    string             `json:"dropoff_address"`
	DropoffLat        float64            `json:"dropoff_lat"`
	DropoffLng        float64            `json:"dropoff_lng"`
	ExtraStops        int                `json:"extra_stops"`
	ItemsSubtotal     int64              `json:"items_subtotal"`
	Items             []orderItemInput   `json:"items"`
	TalanganEstAmount int64              `json:"talangan_est_amount"`
	PromoCode         string             `json:"promo_code"`
	Notes             string             `json:"notes"`
}

func (s *Server) handleOrders(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		if strings.EqualFold(strings.TrimSpace(r.URL.Query().Get("history")), "true") {
			s.handleOrderHistory(w, r)
			return
		}
		s.handleListOrders(w, r)
	case http.MethodPost:
		s.handleCreateOrder(w, r)
	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) handleListOrders(w http.ResponseWriter, r *http.Request) {
	if s.db == nil {
		authError(w, http.StatusServiceUnavailable, "Status pesanan tidak tersedia")
		return
	}
	customerID := strings.TrimSpace(r.URL.Query().Get("customer_id"))
	driverID := strings.TrimSpace(r.URL.Query().Get("driver_id"))
	storeID := strings.TrimSpace(r.URL.Query().Get("store_id"))
	statusParam := strings.TrimSpace(r.URL.Query().Get("status"))
	vehicleType := strings.ToUpper(strings.TrimSpace(r.URL.Query().Get("vehicle_type")))
	availableOnly := strings.EqualFold(strings.TrimSpace(r.URL.Query().Get("available")), "true")
	includeUnpaid := strings.EqualFold(strings.TrimSpace(r.URL.Query().Get("include_unpaid")), "true")
	role, actor := s.orderActor(w, r)
	if role == "" {
		return
	}
	isAdmin := role == "ADMIN"
	switch role {
	case "CUSTOMER":
		customerID = actor
	case "STORE":
		storeID = actor
	case "DRIVER":
		if !availableOnly {
			driverID = actor
		}
	}
	query := orderViewQuery(false) + ` WHERE 1=1`
	var args []any
	if r.URL.Query().Get("active") == "true" {
		query += " AND o." + activeOrderSQL
	}
	if key := r.URL.Query().Get("idempotency_key"); key != "" {
		if role != "CUSTOMER" {
			authError(w, 403, "Akses ditolak")
			return
		}
		query += " AND o.idempotency_key=?"
		args = append(args, key)
	}
	if customerID != "" {
		query += ` AND o.customer_id = ?`
		args = append(args, customerID)
	}
	if driverID != "" {
		query += ` AND o.driver_id = ?`
		args = append(args, driverID)
	}
	if storeID != "" {
		query += ` AND o.store_id = ?`
		args = append(args, storeID)
	}
	if statusParam != "" {
		parts := strings.Split(statusParam, ",")
		var placeholders []string
		for _, p := range parts {
			st := strings.ToUpper(strings.TrimSpace(p))
			if st != "" {
				placeholders = append(placeholders, "?")
				args = append(args, st)
			}
		}
		if len(placeholders) == 1 {
			query += ` AND o.status = ?`
		} else if len(placeholders) > 1 {
			query += ` AND o.status IN (` + strings.Join(placeholders, ",") + `)`
		}
	}
	if vehicleType == "MOTOR" || vehicleType == "MOBIL" {
		query += ` AND o.vehicle_type = ?`
		args = append(args, vehicleType)
	}
	if availableOnly {
		if role != "DRIVER" {
			authError(w, 403, "Hanya driver")
			return
		}
		query += ` AND o.status='SEARCHING_DRIVER' AND o.driver_id IS NULL AND o.offer_expires_at>NOW() AND (o.payment_method='CASH' OR o.payment_status='PAID')
 AND EXISTS(SELECT 1 FROM drivers a LEFT JOIN wallets wa ON wa.owner_type='DRIVER' AND wa.owner_id=a.id WHERE a.id=? AND a.is_online=1 AND a.` + driverLeaseSQL + ` AND a.vehicle_type=o.vehicle_type AND a.cash_float_amount>=o.talangan_est_amount AND (o.payment_method<>'CASH' OR COALESCE(wa.balance,0)>?) AND NOT EXISTS (SELECT 1 FROM orders busy WHERE busy.driver_id=a.id AND busy.` + activeOrderSQL + `))`
		args = append(args, actor, -s.getInt64Setting(r.Context(), "driver_negative_balance_limit", s.negativeBalanceLimit))
	}
	if !includeUnpaid && !isAdmin && customerID == "" {
		query += ` AND NOT (o.payment_method = 'QRIS' AND o.status = 'CREATED' AND o.payment_status <> 'PAID')`
	}
	query += ` ORDER BY o.created_at DESC LIMIT 100`

	ctx := r.Context()
	views, err := s.readOrderViews(ctx, false, query, args...)
	if err != nil {
		authError(w, 500, "Gagal membaca pesanan")
		return
	}
	list, err := s.orderViewPayloads(ctx, views, role, false)
	if err != nil {
		authError(w, 500, "Gagal membaca rincian pesanan")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"orders": list})
}

func (s *Server) fetchOrderItemsMap(ctx context.Context, orderIDs []string) (map[string][]map[string]any, error) {
	out := map[string][]map[string]any{}
	if len(orderIDs) == 0 {
		return out, nil
	}
	placeholders := make([]string, len(orderIDs))
	args := make([]any, len(orderIDs))
	for i, id := range orderIDs {
		placeholders[i] = "?"
		args[i] = id
	}
	rows, err := s.db.QueryContext(ctx, `
		SELECT id, order_id, COALESCE(menu_snapshot,menu_id, ''), item_name, unit_price, qty, subtotal, COALESCE(notes, ''),COALESCE(variant,''),COALESCE(addons,'[]'),COALESCE(unit,''),location_index
		FROM order_items
		WHERE order_id IN (`+strings.Join(placeholders, ",")+`) ORDER BY order_id,line_no,id
	`, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var (
			id, oID, mID, name, notes, variant, addons, unit string
			locationIndex                                    *int
			unitPrice, subtotal                              int64
			qty                                              int
		)
		if err := rows.Scan(&id, &oID, &mID, &name, &unitPrice, &qty, &subtotal, &notes, &variant, &addons, &unit, &locationIndex); err != nil {
			return nil, err
		}
		out[oID] = append(out[oID], map[string]any{
			"id":        id,
			"menu_id":   mID,
			"item_name": name, "variant": variant, "addons": json.RawMessage(addons), "unit": unit, "location_index": locationIndex,
			"unit_price": unitPrice,
			"qty":        qty,
			"subtotal":   subtotal,
			"notes":      notes,
		})
	}
	return out, rows.Err()
}

func (s *Server) handleCreateOrder(w http.ResponseWriter, r *http.Request) {
	s.createOrderWithPolicy(w, r, s.checkoutReady)
}

func (s *Server) createOrderWithPolicy(w http.ResponseWriter, r *http.Request, checkout checkoutGate) {
	var req createOrderRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	serviceType, vehicleType := normalizeServiceAndVehicle(req.ServiceType, req.VehicleType)
	payMethod := strings.ToUpper(strings.TrimSpace(req.PaymentMethod))

	if strings.TrimSpace(req.PickupAddress) == "" || strings.TrimSpace(req.DropoffAddress) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "pickup_address and dropoff_address are required"})
		return
	}
	claims, err := s.extractClaims(r)
	if err != nil || claims.Role != "CUSTOMER" {
		authError(w, 401, "Sesi customer diperlukan")
		return
	}
	customerID := claims.UserID
	if req.CustomerID != "" && req.CustomerID != customerID {
		authError(w, 403, "Pemilik pesanan tidak cocok")
		return
	}
	if !intentKey.MatchString(req.IdempotencyKey) {
		authError(w, 400, "Perbarui aplikasi untuk memesan (idempotency_key diperlukan)")
		return
	}
	if s.db == nil {
		authError(w, 503, "Status pesanan tidak tersedia")
		return
	}
	digest := orderDigest(req)
	if s.replayIntent(w, r, s.db, customerID, req.IdempotencyKey, digest) {
		return
	}
	if !checkout(w, r, serviceType, payMethod, req.PromoCode) {
		return
	}
	if serviceType == "FLEX_SEND" && payMethod != "CASH" {
		authError(w, 400, "FlexSend memerlukan konfirmasi nota sebelum pelunasan tunai")
		return
	}
	if (payMethod != "QRIS" && payMethod != "CASH") || (serviceType != "FLEX_FOOD" && req.StoreID != nil) || (strings.HasPrefix(serviceType, "RIDE_") && len(req.Items) != 0) {
		authError(w, 400, "Isi pesanan tidak cocok dengan layanan")
		return
	}
	req.PickupAddress = strings.TrimSpace(req.PickupAddress)
	req.DropoffAddress = strings.TrimSpace(req.DropoffAddress)

	if !validRideInputs(req.ServiceType, req.VehicleType, req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng, req.ItemsSubtotal, req.TalanganEstAmount, req.ExtraStops) {
		authError(w, 400, "Periksa layanan, kendaraan, nominal dan kedua pin")
		return
	}
	if serviceType == "FLEX_SEND" {
		if !validShopping(req.Locations, req.Items, req.PickupAddress, req.PickupLat, req.PickupLng, req.ExtraStops, req.TalanganEstAmount) {
			authError(w, 400, "Periksa lokasi, daftar belanja, satuan dan estimasi")
			return
		}
	} else if len(req.Locations) > 0 {
		authError(w, 400, "Lokasi belanja hanya untuk FlexSend")
		return
	}
	distanceKm, durationMin, routeSource := s.orderRoute(r.Context(), req.Locations, req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng)
	if routeSource == "" {
		authError(w, 400, "Pin lokasi belanja tidak sah")
		return
	}
	offerSec := s.getIntSetting(r.Context(), "driver_offer_seconds", s.offerSeconds)
	var txOpts *sql.TxOptions
	if strings.TrimSpace(req.PromoCode) != "" {
		// Customer and promotion rows serialize intents and quota. Do not also
		// hold empty active-order index gaps while waiting for the last slot.
		txOpts = &sql.TxOptions{Isolation: sql.LevelReadCommitted}
	}
	tx, err := s.db.BeginTx(r.Context(), txOpts)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	// Serialize distinct intents as well as retries without holding a lock across routing or PayG.
	var ready bool
	err = tx.QueryRowContext(r.Context(), `SELECT phone_verified AND COALESCE(phone,'')<>'' AND COALESCE(password_hash,'')<>'' AND status='ACTIVE' AND session_version=? FROM users WHERE id=? FOR UPDATE`, claims.SessionVersion, customerID).Scan(&ready)
	if err != nil || !ready {
		authError(w, 403, "Verifikasi nomor WhatsApp dan lengkapi kata sandi")
		return
	}
	if s.replayIntent(w, r, tx, customerID, req.IdempotencyKey, digest) {
		return
	}
	var active string
	err = tx.QueryRowContext(r.Context(), `SELECT id FROM orders WHERE customer_id=? AND `+activeOrderSQL+` LIMIT 1 FOR UPDATE`, customerID).Scan(&active)
	if err == nil {
		writeJSON(w, 409, map[string]any{"error": "Masih ada pesanan aktif. Buka Aktivitas.", "id": active})
		return
	}
	if !errors.Is(err, sql.ErrNoRows) {
		authError(w, 500, "Gagal memeriksa pesanan aktif")
		return
	}
	rule, err := readPricingRule(r.Context(), tx, serviceType)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	extraStops := effectiveExtraStops(serviceType, req.ExtraStops)
	deliveryFee := finance.ComputeDeliveryFee(
		distanceKm, rule.BaseDistanceKm, rule.BaseFare, rule.PerKmFare, rule.MinFare, extraStops, rule.ExtraStopFee,
	)
	appServiceFee := rule.PlatformFeeFixed
	itemsSubtotal := req.ItemsSubtotal
	if serviceType == "FLEX_SEND" {
		// FlexSend shopping items are a checklist; cost is tracked via talangan_est_amount / talangan_actual_amount.
		itemsSubtotal = 0
	} else if itemsSubtotal == 0 && len(req.Items) > 0 {
		for _, it := range req.Items {
			qty := it.Qty
			if qty <= 0 {
				qty = 1
			}
			itemsSubtotal += it.UnitPrice * int64(qty)
		}
	}
	if serviceType != "FLEX_FOOD" {
		rule.StoreCommissionBPS = 0
	}

	storeIDStr := ""
	if req.StoreID != nil {
		storeIDStr = strings.TrimSpace(*req.StoreID)
	}
	if !validCharge(deliveryFee, appServiceFee, itemsSubtotal, req.TalanganEstAmount) {
		authError(w, 409, "Komponen tarif belum mendukung pelunasan")
		return
	}
	grossAmount := deliveryFee + appServiceFee + itemsSubtotal + req.TalanganEstAmount

	split := finance.CalculateCommission(deliveryFee, itemsSubtotal, rule.DriverCommissionBPS, rule.StoreCommissionBPS)

	orderID := newUUIDv4()
	orderCode := fmt.Sprintf("ORD-%s", strings.ToUpper(orderID[:6]))

	var storeIDVal any = nil
	if req.StoreID != nil && strings.TrimSpace(*req.StoreID) != "" {
		storeIDVal = strings.TrimSpace(*req.StoreID)
	}

	var locations any
	if serviceType == "FLEX_SEND" {
		locations = jsonValue(req.Locations)
	}
	var stockState, storeSnapshot any
	if serviceType == "FLEX_FOOD" {
		name, err := reserveFood(r.Context(), tx, &req, storeIDStr)
		if err != nil {
			authError(w, 409, err.Error())
			return
		}
		stockState = "RESERVED"
		storeSnapshot = name
	}
	promo, err := quoteOrderPromo(r.Context(), tx, req.PromoCode, grossAmount, serviceType, storeIDStr)
	if err != nil {
		promoError(w, err)
		return
	}
	discount, appliedPromoCode := promo.discount, promo.code
	totalCustomerPay := max(int64(0), grossAmount-discount)
	if env := os.Getenv("APP_ENV"); payMethod == "QRIS" && totalCustomerPay > 0 && env != "qa" && env != "test" {
		authError(w, 503, "Pembuatan tagihan QRIS hanya tersedia di simulator QA")
		return
	}
	initialStatus, payStatus, offerExpiresAt := resolveInitialOrderStateForAmount(serviceType, payMethod, totalCustomerPay, time.Now(), offerSec)
	if req.ExpectedTotal == nil || *req.ExpectedTotal != totalCustomerPay {
		writeJSON(w, 409, map[string]any{"error": "Tarif berubah. Periksa dan konfirmasi ulang.", "total_customer_pay": totalCustomerPay})
		return
	}

	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO orders (
			id, order_code, service_type, customer_id, store_id, vehicle_type,
			status, payment_method, payment_status,
			pickup_address, pickup_lat, pickup_lng, dropoff_address, dropoff_lat, dropoff_lng,
			distance_km, duration_min, extra_stops, delivery_fee, app_service_fee, items_subtotal,
			talangan_est_amount, discount_amount,
			platform_commission_driver, platform_commission_store, total_customer_pay,
			notes, promo_code, offer_expires_at,idempotency_key,request_hash,stock_state,store_snapshot,shopping_locations,extra_stop_fee
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`,
		orderID, orderCode, serviceType, customerID, storeIDVal, vehicleType,
		initialStatus, payMethod, payStatus,
		req.PickupAddress, req.PickupLat, req.PickupLng, req.DropoffAddress, req.DropoffLat, req.DropoffLng,
		distanceKm, durationMin, extraStops, deliveryFee, appServiceFee, itemsSubtotal,
		req.TalanganEstAmount, discount,
		split.DriverCommission, split.StoreCommission, totalCustomerPay,
		req.Notes, appliedPromoCode, offerExpiresAt, req.IdempotencyKey, digest, stockState, storeSnapshot, locations, int64(extraStops)*rule.ExtraStopFee,
	)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to create order: " + err.Error()})
		return
	}

	if err := reserveOrderPromo(r.Context(), tx, orderID, promo); err != nil {
		promoError(w, err)
		return
	}

	for index, it := range req.Items {
		addons, _ := json.Marshal(it.Addons)
		_, err = tx.ExecContext(r.Context(), `INSERT INTO order_items(id,order_id,menu_id,item_name,unit_price,qty,subtotal,notes,line_no,menu_snapshot,variant,addons,unit,location_index) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,NULLIF(?,''),?)`, newUUIDv4(), orderID, it.MenuID, it.ItemName, it.UnitPrice, it.Qty, it.UnitPrice*int64(it.Qty), it.Notes, index, it.MenuID, it.Variant, addons, it.Unit, it.LocationIndex)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to insert order item: " + err.Error()})
			return
		}
	}

	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	// Eligible candidate drivers matching vehicle_type, cash_float_amount (for FLEX_SEND), and negative balance limit (for CASH).
	var eligibleDrivers []string
	if initialStatus == "SEARCHING_DRIVER" {
		eligibleDrivers = s.findEligibleDrivers(r.Context(), vehicleType, payMethod, req.TalanganEstAmount)
	} else {
		eligibleDrivers = []string{}
	}

	resp := map[string]any{
		"id": orderID, "customer_id": customerID, "order_version": 1, "idempotency_key": req.IdempotencyKey,
		"order_code":     orderCode,
		"service_type":   serviceType,
		"vehicle_type":   vehicleType,
		"status":         initialStatus,
		"payment_method": payMethod,
		"payment_status": payStatus,
		"distance_km":    distanceKm, "route_source": routeSource,
		"duration_min":               durationMin,
		"extra_stops":                extraStops,
		"extra_stop_fee":             int64(extraStops) * rule.ExtraStopFee,
		"delivery_fee":               deliveryFee,
		"app_service_fee":            appServiceFee,
		"service_fee":                appServiceFee,
		"items_subtotal":             itemsSubtotal,
		"talangan_est_amount":        req.TalanganEstAmount,
		"discount_amount":            discount,
		"platform_commission_driver": split.DriverCommission,
		"platform_commission_store":  split.StoreCommission,
		"total_customer_pay":         totalCustomerPay,
		"eligible_driver_ids":        eligibleDrivers,
	}

	s.pingOrderRTDBAsync(orderID, initialStatus, "", req.PickupAddress, req.DropoffAddress, totalCustomerPay, eligibleDrivers)
	if initialStatus == "WAITING_STORE_CONFIRM" && storeIDVal != nil {
		s.notifyStoreOwnerAsync(fmt.Sprint(storeIDVal), "Pesanan FlexFood Baru", fmt.Sprintf("Pesanan %s (Tunai) menunggu konfirmasi Anda.", orderCode))
	} else if initialStatus == "SEARCHING_DRIVER" && len(eligibleDrivers) > 0 {
		s.notifyDriversAsync(eligibleDrivers, "Tawaran Order RideOn", fmt.Sprintf("Order %s siap diambil (%s).", orderCode, req.PickupAddress))
	}
	writeJSON(w, http.StatusCreated, resp)
}

func (s *Server) findEligibleDrivers(ctx context.Context, vehicleType, payMethod string, talanganEst int64) []string {
	negLimit := s.getInt64Setting(ctx, "driver_negative_balance_limit", s.negativeBalanceLimit)
	minBal := -negLimit

	rows, err := s.db.QueryContext(ctx, `
		SELECT d.id, d.cash_float_amount, COALESCE(w.balance, 0)
		FROM drivers d
		JOIN users u ON u.id = d.user_id
		LEFT JOIN wallets w ON w.owner_type = 'DRIVER' AND w.owner_id = d.id
		WHERE u.status = 'ACTIVE' AND d.is_online = 1 AND d.`+driverLeaseSQL+` AND d.vehicle_type = ? AND NOT EXISTS (SELECT 1 FROM orders busy WHERE busy.driver_id=d.id AND busy.`+activeOrderSQL+`)
	`, vehicleType)
	if err != nil {
		return []string{}
	}
	defer rows.Close()

	var ids []string
	for rows.Next() {
		var (
			id        string
			cashFloat int64
			balance   int64
		)
		if err := rows.Scan(&id, &cashFloat, &balance); err != nil {
			continue
		}
		if payMethod == "CASH" && balance <= minBal {
			continue
		}
		if talanganEst > 0 && cashFloat < talanganEst {
			continue
		}
		ids = append(ids, id)
	}
	if ids == nil {
		ids = []string{}
	}
	return ids
}

func (s *Server) handleOrderSubtree(w http.ResponseWriter, r *http.Request) {
	trimmed := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/orders/"), "/")
	parts := strings.Split(trimmed, "/")
	if len(parts) == 0 || parts[0] == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "order id is required"})
		return
	}
	orderID := parts[0]
	if len(parts) == 2 {
		switch parts[1] {
		case "store-confirm", "accept-store":
			if r.Method == http.MethodPost && !s.ownsOrder(w, r, orderID, "STORE") {
				return
			}
		case "complete":
			if r.Method == http.MethodPost && !s.ownsOrder(w, r, orderID, "DRIVER") {
				return
			}
		}
	}

	if len(parts) == 1 && r.Method == http.MethodGet {
		s.handleGetOrderDetail(w, r, orderID)
		return
	}
	if len(parts) == 2 {
		if parts[1] == "financial" && r.Method == http.MethodGet {
			s.handleOrderFinancial(w, r, orderID, false)
			return
		}
		if parts[1] == "cash-confirmation" && r.Method == http.MethodPost {
			s.confirmOrderCash(w, r, orderID)
			return
		}
		if parts[1] == "payment-replacement" && r.Method == http.MethodPost {
			s.handlePaymentReplacement(w, r, orderID)
			return
		}
		if parts[1] == "payment" && (r.Method == http.MethodGet || r.Method == http.MethodPost) {
			s.handleOrderPayment(w, r, orderID)
			return
		}
		switch parts[1] {
		case "messages":
			s.handleOrderMessages(w, r, orderID)
			return
		case "tracking":
			if r.Method == http.MethodGet {
				s.handleOrderTracking(w, r, orderID)
				return
			}
		case "call":
			if r.Method == http.MethodGet || r.Method == http.MethodPost {
				s.handleOrderCall(w, r, orderID)
				return
			}
		}
		if parts[1] == "status" && (r.Method == http.MethodPost || r.Method == http.MethodPatch) {
			s.handleUpdateOrderStatus(w, r, orderID)
			return
		}
		if r.Method == http.MethodPost {
			switch parts[1] {
			case "store-confirm", "accept-store":
				s.handleStoreConfirmOrder(w, r, orderID)
			case "store-reject":
				s.handleStoreRejectOrder(w, r, orderID)
			case "accept-driver", "driver-accept":
				s.handleAcceptDriverOrder(w, r, orderID)
			case "driver-reject":
				s.handleRejectDriverOrder(w, r, orderID)
			case "approve-receipt":
				s.approveReceipt(w, r, orderID)
			case "reject-receipt":
				s.decideReceipt(w, r, orderID, false)
			case "escalate-receipt":
				s.escalateReceipt(w, r, orderID)
			case "flexsend-receipt":
				s.handleFlexSendReceipt(w, r, orderID)
			case "complete":
				s.handleCompleteOrder(w, r, orderID)
			case "rating":
				s.handleOrderRating(w, r, orderID)
			default:
				writeJSON(w, http.StatusNotFound, map[string]any{"error": "Unknown order action"})
			}
			return
		}
	}
	writeJSON(w, http.StatusNotFound, map[string]any{"error": "Endpoint not found"})
}

func (s *Server) handleGetOrderDetail(w http.ResponseWriter, r *http.Request, orderID string) {
	w.Header().Set("Cache-Control", "no-store")
	if s.db == nil {
		authError(w, 503, "Status pesanan tidak tersedia")
		return
	}
	role, actor := s.orderActor(w, r)
	if role == "" {
		return
	}
	ctx := r.Context()
	// Customer receipts always read persisted evidence, even when the QA writers are disabled.
	evidence := role == "CUSTOMER" || paymentQAEnabled()
	o, err := scanOrderView(s.db.QueryRowContext(ctx, orderViewQuery(evidence)+` WHERE o.id=?`, orderID), evidence)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 404, "Pesanan tidak ditemukan")
		return
	}
	if err != nil {
		authError(w, 500, "Gagal membaca pesanan")
		return
	}
	if role != "ADMIN" && map[string]string{"CUSTOMER": o.customer, "STORE": o.store, "DRIVER": o.driver}[role] != actor {
		authError(w, 403, "Akses ditolak")
		return
	}
	orders, err := s.orderViewPayloads(ctx, []orderView{o}, role, true)
	if err != nil {
		authError(w, 500, "Gagal membaca rincian pesanan")
		return
	}
	writeJSON(w, 200, map[string]any{"order": orders[0]})
}

func (s *Server) handleStoreConfirmOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	offerSec := s.getIntSetting(r.Context(), "driver_offer_seconds", s.offerSeconds)
	offerExpiresAt := time.Now().Add(time.Duration(offerSec) * time.Second)

	pickup, err := newPickupCode()
	if err != nil {
		authError(w, 500, "Gagal membuat kode")
		return
	}
	res, err := s.db.ExecContext(r.Context(), `
		UPDATE orders
		SET pickup_code=?,order_version=order_version+1,status = 'SEARCHING_DRIVER', offer_expires_at = ?
		WHERE id = ?
		  AND service_type='FLEX_FOOD' AND status IN ('WAITING_STORE_CONFIRM', 'STORE_PREPARING')
		  AND (payment_method <> 'QRIS' OR payment_status = 'PAID')
	`, pickup, offerExpiresAt, orderID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	affected, _ := res.RowsAffected()
	if affected == 0 {
		writeJSON(w, http.StatusConflict, map[string]any{"error": "Order belum lunas atau tidak dalam status menunggu konfirmasi toko"})
		return
	}
	var code, cID, vType, pMethod, pAddr, dAddr string
	var talEst, totalPay int64
	_ = s.db.QueryRowContext(r.Context(), `SELECT order_code, customer_id, vehicle_type, payment_method, talangan_est_amount, pickup_address, dropoff_address, total_customer_pay FROM orders WHERE id = ?`, orderID).
		Scan(&code, &cID, &vType, &pMethod, &talEst, &pAddr, &dAddr, &totalPay)
	eligibleDrivers := s.findEligibleDrivers(r.Context(), vType, pMethod, talEst)
	s.pingOrderRTDBAsync(orderID, "SEARCHING_DRIVER", "", pAddr, dAddr, totalPay, eligibleDrivers)
	s.notifyUserAsync(cID, "Toko Sedang Menyiapkan Pesanan", fmt.Sprintf("Pesanan %s telah diterima toko dan sedang dicarikan driver.", code), "", "")
	if len(eligibleDrivers) > 0 {
		s.notifyDriversAsync(eligibleDrivers, "Order FlexFood Siap Jemput", fmt.Sprintf("Pesanan %s siap diantar (%s).", code, pAddr))
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"id":               orderID,
		"status":           "SEARCHING_DRIVER",
		"offer_expires_at": offerExpiresAt.Format(time.RFC3339),
	})
}

func (s *Server) handleStoreRejectOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		Reason string `json:"reason"`
	}
	_ = json.NewDecoder(r.Body).Decode(&body)
	if strings.TrimSpace(body.Reason) == "" {
		body.Reason = "Pesanan ditolak toko"
	}
	s.moveOrder(w, r, orderID, "CANCELLED", body.Reason, "STORE", "")
}

// handleAcceptDriverOrder enforces an Atomic Conditional UPDATE in MySQL InnoDB
// so only one driver can claim an order when multiple drivers swipe simultaneously.
func (s *Server) handleAcceptDriverOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		DriverID string `json:"driver_id"`
		UserID   string `json:"user_id"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	role, driverID := s.orderActor(w, r)
	if role == "" {
		return
	}
	if role != "DRIVER" || body.DriverID != "" && body.DriverID != driverID {
		authError(w, 403, "Driver tidak sesuai")
		return
	}
	ctx := r.Context()
	limit := s.getInt64Setting(ctx, "driver_negative_balance_limit", s.negativeBalanceLimit)
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		authError(w, 500, "Gagal membuka pesanan")
		return
	}
	defer tx.Rollback()
	// Lock the candidate first: two different order rows cannot protect one driver.
	var vehicle, name, plate, brand string
	var cash, balance int64
	err = tx.QueryRowContext(ctx, `SELECT d.vehicle_type,d.cash_float_amount,COALESCE(w.balance,0),u.name,d.vehicle_plate,d.vehicle_brand FROM drivers d JOIN users u ON u.id=d.user_id LEFT JOIN wallets w ON w.owner_type='DRIVER' AND w.owner_id=d.id WHERE d.id=? AND d.is_online=1 AND d.`+driverLeaseSQL+` AND u.status='ACTIVE' FOR UPDATE`, driverID).Scan(&vehicle, &cash, &balance, &name, &plate, &brand)
	if err != nil {
		authError(w, 409, "Driver tidak siap")
		return
	}
	var busy bool
	if err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM orders WHERE driver_id=? AND `+activeOrderSQL+`)`, driverID).Scan(&busy); err != nil || busy {
		authError(w, 409, "Masih ada penugasan aktif")
		return
	}
	res, err := tx.ExecContext(ctx, `UPDATE orders SET driver_id=?,driver_snapshot_id=?,driver_name_snapshot=?,driver_plate_snapshot=?,driver_brand_snapshot=?,
		status='DRIVER_ASSIGNED',order_version=order_version+1,accepted_at=NOW()
		WHERE id=? AND status='SEARCHING_DRIVER' AND driver_id IS NULL AND offer_expires_at>NOW() AND vehicle_type=? AND talangan_est_amount<=?
		AND ((payment_method='CASH' AND ?>?) OR (payment_method='QRIS' AND payment_status='PAID'))`,
		driverID, driverID, name, plate, brand, orderID, vehicle, cash, balance, -limit)
	if err != nil {
		authError(w, 500, "Gagal mengambil pesanan")
		return
	}
	if n, _ := res.RowsAffected(); n != 1 {
		authError(w, 409, "Tawaran tidak tersedia, sudah berakhir, atau syarat driver belum terpenuhi")
		return
	}
	var version int64
	if tx.QueryRowContext(ctx, `SELECT order_version FROM orders WHERE id=?`, orderID).Scan(&version) != nil || tx.Commit() != nil {
		authError(w, 500, "Periksa penugasan aktif")
		return
	}
	s.clearAllDriverOffersAsync(orderID)
	s.pingOrderRTDBAsync(orderID, "DRIVER_ASSIGNED", driverID, "", "", 0, nil)
	writeJSON(w, http.StatusOK, map[string]any{
		"id":            orderID,
		"driver_id":     driverID,
		"status":        "DRIVER_ASSIGNED",
		"order_version": version, "accepted_at": time.Now().Format(time.RFC3339),
	})
}

func (s *Server) handleRejectDriverOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		DriverID string `json:"driver_id"`
	}
	_ = json.NewDecoder(r.Body).Decode(&body)
	driverID := strings.TrimSpace(body.DriverID)
	if s.db != nil {
		role, actor := s.orderActor(w, r)
		if role == "" {
			return
		}
		if role != "DRIVER" {
			authError(w, 403, "Hanya driver")
			return
		}
		driverID = actor
	}
	if driverID != "" && s.firebase != nil {
		go func(dID, oID string) {
			ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
			defer cancel()
			_ = s.firebase.ClearOrderOffer(ctx, dID, oID)
		}(driverID, orderID)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"order_id":           orderID,
		"driver_id":          driverID,
		"rejected_by_driver": true,
	})
}

func normalizeOrderStatusTransition(raw string) string {
	st := strings.ToUpper(strings.TrimSpace(raw))
	switch st {
	case "DRIVER_AT_STORE":
		return "DRIVER_AT_PICKUP"
	case "DRIVER_PICKED_UP":
		return "IN_TRANSIT"
	case "READY_FOR_PICKUP":
		return "SEARCHING_DRIVER"
	default:
		return st
	}
}

func (s *Server) handleUpdateOrderStatus(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		Status       string `json:"status"`
		CancelReason string `json:"cancel_reason"`
		PickupCode   string `json:"pickup_code"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	st := normalizeOrderStatusTransition(body.Status)
	if st == "SEARCHING_DRIVER" {
		if s.ownsOrder(w, r, orderID, "STORE") {
			s.handleStoreConfirmOrder(w, r, orderID)
		}
		return
	}
	s.moveOrder(w, r, orderID, st, body.CancelReason, "", body.PickupCode)
}

func (s *Server) handleCompleteOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	var (
		orderCode                                 string
		serviceType                               string
		driverID                                  sql.NullString
		storeID                                   sql.NullString
		status                                    string
		paymentMethod                             string
		paymentStatus, receiptState               string
		orderVersion, total, serviceFee, discount int64
		cash, qrReceived, uniqueUnallocated       int64
		deliveryFee                               int64
		itemsSubtotal                             int64
		talanganActual                            int64
		parkingFee                                int64
		intent                                    sql.NullString
		split                                     finance.CommissionSplit
	)

	err = tx.QueryRowContext(r.Context(), `
		SELECT order_code, service_type, driver_id, store_id, status, payment_method,
		       delivery_fee, items_subtotal, talangan_actual_amount, parking_fee,
		       idempotency_key, platform_commission_driver, platform_commission_store,
		       payment_status,COALESCE(receipt_status,''),order_version,total_customer_pay,app_service_fee,discount_amount
		FROM orders WHERE id = ? FOR UPDATE
	`, orderID).Scan(
		&orderCode, &serviceType, &driverID, &storeID, &status, &paymentMethod,
		&deliveryFee, &itemsSubtotal, &talanganActual, &parkingFee,
		&intent, &split.DriverCommission, &split.StoreCommission,
		&paymentStatus, &receiptState, &orderVersion, &total, &serviceFee, &discount,
	)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if status != "COMPLETED" && status != "DELIVERED" {
		writeJSON(w, 409, map[string]any{"error": "Pesanan belum diantar", "status": status})
		return
	}
	if status == "COMPLETED" {
		_ = tx.Commit()
		writeJSON(w, http.StatusOK, map[string]any{"id": orderID, "status": "COMPLETED", "idempotent": true, "settlement": "PERIKSA_JURNAL"})
		return
	}

	if !paymentQAEnabled() || !intent.Valid || !driverID.Valid || (serviceType == "FLEX_SEND" && receiptState != "CONFIRMED") {
		authError(w, 409, "Penyelesaian memerlukan kontrak QA dan bukti transaksi")
		return
	}
	ctx := r.Context()
	if paymentStatus != "PAID" || total <= 0 || discount != 0 || !supportedCheckout(serviceType, paymentMethod) {
		authError(w, 409, "Pembayaran atau pembagian dana memerlukan pemeriksaan")
		return
	}
	var storeGross int64
	if serviceType == "FLEX_FOOD" {
		storeGross = itemsSubtotal
	}
	if deliveryFee < 0 || storeGross < 0 || serviceFee < 0 || parkingFee < 0 || talanganActual < 0 || total-deliveryFee-storeGross-serviceFee-parkingFee-talanganActual != 0 || split.DriverCommission < 0 || split.DriverCommission > deliveryFee || split.StoreCommission < 0 || split.StoreCommission > storeGross {
		authError(w, 409, "Komponen tagihan tidak sesuai snapshot")
		return
	}
	switch paymentMethod {
	case "CASH":
		err = tx.QueryRowContext(ctx, `SELECT amount FROM order_cash_receipts WHERE order_id=? AND driver_id=?`, orderID, driverID.String).Scan(&cash)
		if err != nil || cash != total {
			authError(w, 409, "Penerimaan tunai belum terkonfirmasi")
			return
		}
	case "QRIS":
		if serviceType == "FLEX_SEND" {
			authError(w, 409, "QRIS FlexSend tertahan")
			return
		}
		err = tx.QueryRowContext(ctx, `SELECT received_amount, payable_amount-base_amount FROM order_payment_inbox WHERE order_id=? AND disposition='APPLIED' AND base_amount=? AND received_amount=payable_amount`, orderID, total).Scan(&qrReceived, &uniqueUnallocated)
		if err != nil || uniqueUnallocated <= 0 || qrReceived-uniqueUnallocated != total {
			authError(w, 409, "Bukti QRIS belum terkonfirmasi")
			return
		}
	default:
		authError(w, 409, "Metode pembayaran belum didukung")
		return
	}
	split.DriverNetEarning = deliveryFee - split.DriverCommission
	split.StoreNetEarning = storeGross - split.StoreCommission
	split.PlatformTotalShare = split.DriverCommission + split.StoreCommission + serviceFee
	if _, err = tx.ExecContext(ctx, `INSERT INTO order_settlement_posts(order_id,post_id,order_version,payment_method,order_amount,cash_amount,qr_received,unique_unallocated,discount_amount,driver_commission,store_commission,service_fee,driver_delivery,store_items,driver_advance,driver_parking) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`, orderID, newUUIDv4(), orderVersion, paymentMethod, total, cash, qrReceived, uniqueUnallocated, discount, split.DriverCommission, split.StoreCommission, serviceFee, deliveryFee, storeGross, talanganActual, parkingFee); err != nil {
		authError(w, 503, "Pencatatan penyelesaian tertunda")
		return
	}

	completed, err := tx.ExecContext(r.Context(), `
		UPDATE orders
		SET order_version=order_version+1,status = 'COMPLETED',
		    platform_commission_driver = ?,
		    platform_commission_store = ?,
		    completed_at = NOW()
		WHERE id = ? AND status='DELIVERED' AND payment_status='PAID'
	`, split.DriverCommission, split.StoreCommission, orderID)
	if err == nil {
		if n, _ := completed.RowsAffected(); n != 1 {
			authError(w, 409, "Pembayaran belum terkonfirmasi")
			return
		}
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	post := func(walletID string, before, delta int64, kind, description string) error {
		_, err := tx.ExecContext(ctx, `
			INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
			VALUES (?, ?, ?, ?, ?, ?, 'ORDER', ?, ?)
		`, newUUIDv4(), walletID, kind, delta, before, before+delta, orderID, description+" ("+orderCode+")")
		return err
	}
	apply := func(ownerType, ownerID string, credit, commission int64, earning, deduction string) (*int64, error) {
		walletID, before, err := s.getOrCreateWalletTx(ctx, tx, ownerType, ownerID)
		if err != nil {
			return nil, err
		}
		if paymentMethod == "CASH" {
			credit = 0
		}
		after := before + credit - commission
		if _, err = tx.ExecContext(ctx, `UPDATE wallets SET balance=? WHERE id=?`, after, walletID); err != nil {
			return nil, err
		}
		if credit > 0 {
			if err = post(walletID, before, credit, "ORDER_EARNING", earning); err != nil {
				return nil, err
			}
		}
		if commission > 0 {
			if err = post(walletID, before+credit, -commission, "COMMISSION_DEDUCT", deduction); err != nil {
				return nil, err
			}
		}
		return &after, nil
	}
	fail := func() { authError(w, 500, "Penyelesaian dan pencatatan saldo gagal") }
	if !driverID.Valid || driverID.String == "" {
		authError(w, 409, "Penugasan driver tidak tersedia")
		return
	}
	result, err := tx.ExecContext(ctx, `UPDATE drivers SET total_trips=total_trips+1 WHERE id=?`, driverID.String)
	if err != nil {
		fail()
		return
	}
	if n, err := result.RowsAffected(); err != nil || n != 1 {
		fail()
		return
	}
	driverCharge := split.DriverCommission
	if paymentMethod == "CASH" {
		driverCharge += serviceFee
	}
	driverBalanceAfter, err := apply("DRIVER", driverID.String, deliveryFee+talanganActual+parkingFee, driverCharge, "Pendapatan Ongkir QRIS", "Potongan Driver: komisi dan biaya layanan jika tunai (QA)")
	if err != nil {
		fail()
		return
	}
	var storeBalanceAfter *int64
	if serviceType == "FLEX_FOOD" && itemsSubtotal > 0 {
		if !storeID.Valid || storeID.String == "" {
			authError(w, 409, "Toko tidak tersedia")
			return
		}
		storeBalanceAfter, err = apply("STORE", storeID.String, itemsSubtotal, split.StoreCommission, "Penjualan Menu FlexFood QRIS", "Potongan Komisi Toko "+paymentMethod)
		if err != nil {
			fail()
			return
		}
	}
	if split.PlatformTotalShare > 0 {
		var walletID string
		var before int64
		err = tx.QueryRowContext(ctx, `SELECT id,balance FROM wallets WHERE owner_type='PLATFORM' AND owner_id='stage3-qa' FOR UPDATE`).Scan(&walletID, &before)
		if err != nil {
			fail()
			return
		}
		if _, err = tx.ExecContext(ctx, `UPDATE wallets SET balance=? WHERE id=?`, before+split.PlatformTotalShare, walletID); err != nil {
			fail()
			return
		}
		if err = post(walletID, before, split.PlatformTotalShare, "ORDER_EARNING", "Pendapatan Komisi dan Biaya Layanan Platform (QA)"); err != nil {
			fail()
			return
		}
	}

	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	resp := map[string]any{
		"id":                         orderID,
		"order_code":                 orderCode,
		"status":                     "COMPLETED",
		"payment_method":             paymentMethod,
		"order_version":              orderVersion + 1,
		"platform_commission_driver": split.DriverCommission,
		"platform_commission_store":  split.StoreCommission,
		"driver_net_earning":         split.DriverNetEarning,
		"store_net_earning":          split.StoreNetEarning,
	}
	if driverBalanceAfter != nil {
		resp["driver_wallet_balance_after"] = *driverBalanceAfter
	}
	if storeBalanceAfter != nil {
		resp["store_wallet_balance_after"] = *storeBalanceAfter
	}
	s.pingOrderRTDBAsync(orderID, "COMPLETED", driverID.String, "", "", 0, nil)
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) pingOrderRTDBAsync(orderID, status, _, pickupAddr, dropoffAddr string, totalPay int64, offerDriverIDs []string) {
	s.notifyCustomerOrderPushAsync(orderID)
	if !s.firebase.IsEnabled() || orderID == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		defer cancel()
		s.publishOrderTrackingHint(ctx, orderID)

		if status == "SEARCHING_DRIVER" && len(offerDriverIDs) > 0 {
			offerPayload := map[string]any{
				"order_id":           orderID,
				"status":             status,
				"pickup_address":     pickupAddr,
				"dropoff_address":    dropoffAddr,
				"total_customer_pay": totalPay,
			}
			for _, dID := range offerDriverIDs {
				_ = s.firebase.BroadcastOrderOffer(ctx, dID, orderID, offerPayload)
			}
		}
	}()
}

func (s *Server) clearAllDriverOffersAsync(orderID string) {
	if s.firebase == nil || orderID == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		defer cancel()
		rows, err := s.db.QueryContext(ctx, `SELECT id FROM drivers WHERE is_online = 1`)
		if err != nil {
			return
		}
		defer rows.Close()
		for rows.Next() {
			var dID string
			if rows.Scan(&dID) == nil {
				_ = s.firebase.ClearOrderOffer(ctx, dID, orderID)
			}
		}
	}()
}

// resolveInitialOrderState ensures QRIS orders stay at CREATED/PENDING until payment
// is confirmed by payg webhook, while CASH orders enter dispatch immediately.
func resolveInitialOrderState(serviceType, payMethod string, now time.Time, offerSec int) (string, string, any) {
	return resolveInitialOrderStateForAmount(serviceType, payMethod, 1, now, offerSec)
}

// resolveInitialOrderStateForAmount avoids stranding zero-total QRIS orders (e.g. 100% promo) at CREATED/PENDING.
func resolveInitialOrderStateForAmount(serviceType, payMethod string, totalCustomerPay int64, now time.Time, offerSec int) (string, string, any) {
	if strings.EqualFold(payMethod, "QRIS") && totalCustomerPay > 0 {
		return "CREATED", "PENDING", nil
	}
	payStatus := "UNPAID"
	if strings.EqualFold(payMethod, "QRIS") && totalCustomerPay <= 0 {
		payStatus = "PAID"
	}
	if serviceType == "FLEX_FOOD" {
		return "WAITING_STORE_CONFIRM", payStatus, nil
	}
	if offerSec <= 0 {
		offerSec = 16
	}
	return "SEARCHING_DRIVER", payStatus, now.Add(time.Duration(offerSec) * time.Second)
}

func (s *Server) notifyStoreOwnerAsync(storeID, title, body string) {
	if s.db == nil || strings.TrimSpace(storeID) == "" {
		return
	}
	var ownerUserID string
	if s.db.QueryRowContext(context.Background(), `SELECT user_id FROM stores WHERE id = ? LIMIT 1`, storeID).Scan(&ownerUserID) == nil && ownerUserID != "" {
		s.notifyUserAsync(ownerUserID, title, body, "", "")
	}
}

func (s *Server) notifyDriversAsync(driverIDs []string, title, body string) {
	if s.db == nil || len(driverIDs) == 0 {
		return
	}
	for _, dID := range driverIDs {
		var uID string
		if s.db.QueryRowContext(context.Background(), `SELECT user_id FROM drivers WHERE id = ? LIMIT 1`, dID).Scan(&uID) == nil && uID != "" {
			s.notifyUserAsync(uID, title, body, "", "")
		}
	}
}

type orderChatMessage struct {
	ID              string    `json:"id"`
	OrderID         string    `json:"order_id"`
	DriverID        string    `json:"driver_id"`
	ClientMessageID string    `json:"client_message_id"`
	SenderID        string    `json:"sender_id"`
	SenderUserID    string    `json:"sender_user_id"`
	SenderRole      string    `json:"sender_role"`
	SenderName      string    `json:"sender_name"`
	Text            string    `json:"message"`
	CreatedAt       time.Time `json:"created_at"`
}

const chatMessageColumns = `id, order_id, chat_driver_id, client_message_id, sender_id, sender_role, sender_name, message_text, created_at`

func readChatMessage(row interface{ Scan(...any) error }) (orderChatMessage, error) {
	var m orderChatMessage
	err := row.Scan(&m.ID, &m.OrderID, &m.DriverID, &m.ClientMessageID, &m.SenderID, &m.SenderRole, &m.SenderName, &m.Text, &m.CreatedAt)
	m.SenderUserID = m.SenderID
	m.CreatedAt = m.CreatedAt.UTC()
	return m, err
}

func (s *Server) handleOrderMessages(w http.ResponseWriter, r *http.Request, orderID string) {
	w.Header().Set("Cache-Control", "no-store")
	sending := r.Method == http.MethodPost
	if !sending && r.Method != http.MethodGet {
		w.Header().Set("Allow", "GET, POST")
		authError(w, http.StatusMethodNotAllowed, "Method not allowed")
		return
	}
	scheme, token, _ := strings.Cut(strings.TrimSpace(r.Header.Get("Authorization")), " ")
	if !strings.EqualFold(scheme, "Bearer") {
		authError(w, http.StatusUnauthorized, "Masuk untuk mengakses chat")
		return
	}
	// Check signature/expiry here, then verify the account and session version
	// in SQL below so an unavailable database is not mistaken for logout.
	claims, err := auth.VerifyJWT(token, s.jwtSecret)
	if err != nil || claims.UserID == "" {
		authError(w, http.StatusUnauthorized, "Masuk untuk mengakses chat")
		return
	}
	if claims.Role != "CUSTOMER" && claims.Role != "DRIVER" {
		authError(w, http.StatusForbidden, "Akses chat ditolak")
		return
	}
	var input struct {
		ClientID string `json:"client_message_id"`
		DriverID string `json:"driver_id"`
		Text     string `json:"message"`
	}
	if sending {
		decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 32<<10))
		if decoder.Decode(&input) != nil || decoder.Decode(new(any)) != io.EOF {
			authError(w, http.StatusBadRequest, "Isi pesan tidak valid")
			return
		}
		input.Text = strings.TrimSpace(input.Text)
		if !intentKey.MatchString(input.ClientID) || input.DriverID == "" || len(input.DriverID) > 36 || input.Text == "" || utf8.RuneCountInString(input.Text) > 2000 {
			authError(w, http.StatusBadRequest, "ID pesan, driver dan pesan (1–2000 karakter) diperlukan")
			return
		}
	}

	ctx := r.Context()
	unavailable := func() { authError(w, http.StatusServiceUnavailable, "Chat tidak tersedia") }
	if s.db == nil {
		unavailable()
		return
	}
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		unavailable()
		return
	}
	defer tx.Rollback()
	// Hold the assignment steady through the read or commit. POSTs also serialize
	// replays with the original insert, including across API processes.
	lock := " LOCK IN SHARE MODE"
	if sending {
		lock = " FOR UPDATE"
	}
	var matchedOrderID, customerID, driverID, status string
	var version int64
	err = tx.QueryRowContext(ctx, `SELECT id, customer_id, COALESCE(driver_id, ''), status, order_version FROM orders WHERE id=?`+lock, orderID).
		Scan(&matchedOrderID, &customerID, &driverID, &status, &version)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && matchedOrderID != orderID) {
		authError(w, http.StatusNotFound, "Pesanan tidak ditemukan")
		return
	}
	if err != nil {
		unavailable()
		return
	}
	var senderName, senderDriverID string
	err = tx.QueryRowContext(ctx, `SELECT u.name, COALESCE(d.id, '') FROM users u LEFT JOIN drivers d ON d.user_id=u.id
		WHERE u.id=? AND u.role=? AND u.status='ACTIVE' AND u.session_version=?`, claims.UserID, claims.Role, claims.SessionVersion).
		Scan(&senderName, &senderDriverID)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, http.StatusUnauthorized, "Sesi chat tidak berlaku")
		return
	}
	if err != nil {
		unavailable()
		return
	}
	if (claims.Role == "CUSTOMER" && customerID != claims.UserID) ||
		(claims.Role == "DRIVER" && (driverID == "" || driverID != senderDriverID)) {
		authError(w, http.StatusForbidden, "Akses chat ditolak")
		return
	}
	canSend := driverID != "" && (status == "DRIVER_ASSIGNED" || status == "DRIVER_AT_PICKUP" || status == "IN_TRANSIT" || status == "DELIVERED")
	if !sending {
		messages := make([]orderChatMessage, 0)
		if driverID != "" {
			rows, err := tx.QueryContext(ctx, `SELECT `+chatMessageColumns+` FROM order_messages
				WHERE order_id=? AND chat_driver_id=? ORDER BY created_at DESC, id DESC LIMIT 200`, orderID, driverID)
			if err != nil {
				unavailable()
				return
			}
			defer rows.Close()
			for rows.Next() {
				m, err := readChatMessage(rows)
				if err != nil {
					unavailable()
					return
				}
				messages = append(messages, m)
			}
			if rows.Err() != nil {
				unavailable()
				return
			}
			for i, j := 0, len(messages)-1; i < j; i, j = i+1, j-1 {
				messages[i], messages[j] = messages[j], messages[i]
			}
		}
		if tx.Commit() != nil {
			unavailable()
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"order_id": orderID, "customer_id": customerID, "driver_id": driverID,
			"order_version": version, "status": status, "can_send": canSend, "messages": messages})
		return
	}

	if driverID == "" || input.DriverID != driverID {
		authError(w, http.StatusConflict, "Penugasan driver berubah")
		return
	}
	stored, err := readChatMessage(tx.QueryRowContext(ctx, `SELECT `+chatMessageColumns+` FROM order_messages
		WHERE order_id=? AND sender_id=? AND client_message_id=?`, orderID, claims.UserID, input.ClientID))
	if err == nil {
		if stored.Text != input.Text || stored.DriverID != driverID || stored.SenderRole != claims.Role {
			authError(w, http.StatusConflict, "ID pesan sudah dipakai untuk isi atau penugasan berbeda")
			return
		}
		if tx.Commit() != nil {
			unavailable()
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"message": stored, "replayed": true})
		return
	}
	if !errors.Is(err, sql.ErrNoRows) {
		unavailable()
		return
	}
	if !canSend {
		authError(w, http.StatusConflict, "Chat hanya tersedia saat pesanan aktif")
		return
	}
	id := newUUIDv4()
	_, err = tx.ExecContext(ctx, `INSERT INTO order_messages
		(id, order_id, chat_driver_id, client_message_id, sender_id, sender_role, sender_name, message_text)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)`, id, orderID, driverID, input.ClientID, claims.UserID, claims.Role, senderName, input.Text)
	if err != nil {
		unavailable()
		return
	}
	stored, err = readChatMessage(tx.QueryRowContext(ctx, `SELECT `+chatMessageColumns+` FROM order_messages WHERE id=?`, id))
	if err != nil || tx.Commit() != nil {
		unavailable()
		return
	}
	// SQL is the only message transport; no text or sender metadata goes to RTDB.
	writeJSON(w, http.StatusCreated, map[string]any{"message": stored, "replayed": false})
}

func (s *Server) getOrCreateWalletTx(ctx context.Context, tx *sql.Tx, ownerType, ownerID string) (string, int64, error) {
	var id string
	var bal int64
	err := tx.QueryRowContext(ctx, `
		SELECT id, balance FROM wallets WHERE owner_type = ? AND owner_id = ? FOR UPDATE
	`, ownerType, ownerID).Scan(&id, &bal)
	if err == nil {
		return id, bal, nil
	}
	if !errors.Is(err, sql.ErrNoRows) {
		return "", 0, err
	}
	id = newUUIDv4()
	_, err = tx.ExecContext(ctx, `
		INSERT INTO wallets (id, owner_type, owner_id, balance) VALUES (?, ?, ?, 0)
	`, id, ownerType, ownerID)
	return id, 0, err
}
