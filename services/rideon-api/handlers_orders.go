package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"rideon-api/internal/finance"
)

type orderItemInput struct {
	MenuID    *string `json:"menu_id"`
	ItemName  string  `json:"item_name"`
	UnitPrice int64   `json:"unit_price"`
	Qty       int     `json:"qty"`
	Notes     string  `json:"notes"`
}

type estimateOrderRequest struct {
	ServiceType       string           `json:"service_type"`
	VehicleType       string           `json:"vehicle_type"`
	StoreID           *string          `json:"store_id"`
	PickupLat         float64          `json:"pickup_lat"`
	PickupLng         float64          `json:"pickup_lng"`
	DropoffLat        float64          `json:"dropoff_lat"`
	DropoffLng        float64          `json:"dropoff_lng"`
	ExtraStops        int              `json:"extra_stops"`
	ItemsSubtotal     int64            `json:"items_subtotal"`
	Items             []orderItemInput `json:"items"`
	TalanganEstAmount int64            `json:"talangan_est_amount"`
	PromoCode         string           `json:"promo_code"`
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
	distanceKm, durationMin := s.estimateOSRMDistance(r.Context(), req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng)

	rule, err := s.loadPricingRule(r.Context(), serviceType)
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
	grossAmount := deliveryFee + appServiceFee + itemsSubtotal + req.TalanganEstAmount
	discount, promoMsg := s.calculatePromoDiscount(r.Context(), req.PromoCode, grossAmount, serviceType, storeID)
	totalCustomerPay := grossAmount - discount
	if totalCustomerPay < 0 {
		totalCustomerPay = 0
	}

	split := finance.CalculateCommission5Pct5Pct(deliveryFee, itemsSubtotal, rule.DriverCommissionPct, rule.StoreCommissionPct)

	writeJSON(w, http.StatusOK, map[string]any{
		"service_type":               serviceType,
		"vehicle_type":               vehicleType,
		"distance_km":                distanceKm,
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
	DriverCommissionPct float64
	StoreCommissionPct  float64
	PlatformFeeFixed    int64
}

func defaultPricingRuleForService(serviceType string) pricingRuleRow {
	switch serviceType {
	case "RIDE_MOBIL":
		return pricingRuleRow{BaseFare: 15000, BaseDistanceKm: 2.0, PerKmFare: 4000, MinFare: 15000, DriverCommissionPct: 5.0, PlatformFeeFixed: 3000}
	case "FLEX_FOOD":
		return pricingRuleRow{BaseFare: 6000, BaseDistanceKm: 2.0, PerKmFare: 2000, MinFare: 6000, DriverCommissionPct: 5.0, StoreCommissionPct: 5.0, PlatformFeeFixed: 2000}
	case "FLEX_SEND":
		return pricingRuleRow{BaseFare: 8000, BaseDistanceKm: 2.0, PerKmFare: 2500, MinFare: 8000, ExtraStopFee: 3000, DriverCommissionPct: 5.0, PlatformFeeFixed: 2000}
	default:
		return pricingRuleRow{BaseFare: 8000, BaseDistanceKm: 2.0, PerKmFare: 2500, MinFare: 8000, DriverCommissionPct: 5.0, PlatformFeeFixed: 2000}
	}
}

func (s *Server) loadPricingRule(ctx context.Context, serviceType string) (pricingRuleRow, error) {
	if s.db == nil {
		return defaultPricingRuleForService(serviceType), nil
	}
	var row pricingRuleRow
	err := s.db.QueryRowContext(ctx, `
		SELECT base_fare, base_distance_km, per_km_fare, min_fare, extra_stop_fee,
		       driver_commission_pct, store_commission_pct, platform_fee_fixed
		FROM pricing_rules WHERE service_type = ? LIMIT 1
	`, serviceType).Scan(
		&row.BaseFare, &row.BaseDistanceKm, &row.PerKmFare, &row.MinFare, &row.ExtraStopFee,
		&row.DriverCommissionPct, &row.StoreCommissionPct, &row.PlatformFeeFixed,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return defaultPricingRuleForService(serviceType), nil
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
	code = strings.ToUpper(strings.TrimSpace(code))
	if code == "" || s.db == nil {
		return 0, ""
	}
	var (
		dType, promoService, promoStore string
		dVal, minOrd, maxDisc           int64
		quota, used, active             int
		startAt                         sql.NullTime
	)
	err := s.db.QueryRowContext(ctx, `
		SELECT discount_type, discount_value, min_order_amount, COALESCE(max_discount_amount, 0),
		       quota, used_count, is_active, COALESCE(service_type, 'ALL'), COALESCE(store_id, ''), start_at
		FROM promotions
		WHERE code = ? AND is_active = 1 AND (end_at IS NULL OR end_at >= NOW())
		LIMIT 1
	`, code).Scan(&dType, &dVal, &minOrd, &maxDisc, &quota, &used, &active, &promoService, &promoStore, &startAt)
	if err != nil || active == 0 {
		return 0, "Kode promo tidak ditemukan atau sudah tidak berlaku"
	}
	if startAt.Valid && time.Now().Before(startAt.Time) {
		return 0, "Kode promo belum berlaku"
	}
	if quota > 0 && used >= quota {
		return 0, "Kuota kode promo sudah habis"
	}
	if !promoServiceMatches(promoService, serviceType) {
		return 0, fmt.Sprintf("Kode promo ini khusus untuk layanan %s", promoService)
	}
	if promoStore != "" && strings.TrimSpace(storeID) != promoStore {
		return 0, "Kode promo ini hanya berlaku untuk restoran tertentu"
	}
	if orderAmount < minOrd {
		return 0, fmt.Sprintf("Minimal transaksi Rp %d untuk memakai kode promo ini", minOrd)
	}
	var disc int64
	if dType == "PERCENTAGE" {
		disc = (orderAmount * dVal) / 100
	} else {
		disc = dVal
	}
	if maxDisc > 0 && disc > maxDisc {
		disc = maxDisc
	}
	if disc > orderAmount {
		disc = orderAmount
	}
	return disc, "Kode promo berhasil diterapkan"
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
	ServiceType       string           `json:"service_type"`
	CustomerID        string           `json:"customer_id"`
	StoreID           *string          `json:"store_id"`
	VehicleType       string           `json:"vehicle_type"`
	PaymentMethod     string           `json:"payment_method"` // CASH or QRIS
	PickupAddress     string           `json:"pickup_address"`
	PickupLat         float64          `json:"pickup_lat"`
	PickupLng         float64          `json:"pickup_lng"`
	DropoffAddress    string           `json:"dropoff_address"`
	DropoffLat        float64          `json:"dropoff_lat"`
	DropoffLng        float64          `json:"dropoff_lng"`
	ExtraStops        int              `json:"extra_stops"`
	ItemsSubtotal     int64            `json:"items_subtotal"`
	Items             []orderItemInput `json:"items"`
	TalanganEstAmount int64            `json:"talangan_est_amount"`
	PromoCode         string           `json:"promo_code"`
	Notes             string           `json:"notes"`
}

func (s *Server) handleOrders(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		s.handleListOrders(w, r)
	case http.MethodPost:
		s.handleCreateOrder(w, r)
	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) handleListOrders(w http.ResponseWriter, r *http.Request) {
	if s.db == nil {
		writeJSON(w, http.StatusOK, map[string]any{"orders": []any{}})
		return
	}
	customerID := strings.TrimSpace(r.URL.Query().Get("customer_id"))
	driverID := strings.TrimSpace(r.URL.Query().Get("driver_id"))
	storeID := strings.TrimSpace(r.URL.Query().Get("store_id"))
	statusParam := strings.TrimSpace(r.URL.Query().Get("status"))
	vehicleType := strings.ToUpper(strings.TrimSpace(r.URL.Query().Get("vehicle_type")))
	availableOnly := strings.EqualFold(strings.TrimSpace(r.URL.Query().Get("available")), "true")
	includeUnpaid := strings.EqualFold(strings.TrimSpace(r.URL.Query().Get("include_unpaid")), "true")
	claims, claimsErr := s.extractClaims(r)
	isAdmin := claimsErr == nil && strings.EqualFold(claims.Role, "ADMIN")
	// Scope authenticated customers strictly to their own orders to prevent cross-account leaks.
	if claimsErr == nil && strings.EqualFold(claims.Role, "CUSTOMER") {
		customerID = claims.UserID
	}

	query := `
		SELECT o.id, o.order_code, o.service_type, o.customer_id, u.name AS customer_name, COALESCE(u.phone, ''),
		       COALESCE(o.driver_id, ''), COALESCE(du.name, ''), COALESCE(du.phone, ''), COALESCE(du.avatar_url, ''),
		       COALESCE(d.vehicle_plate, ''), COALESCE(d.vehicle_brand, ''), COALESCE(d.rating_avg, 5.0),
		       COALESCE(o.store_id, ''), COALESCE(st.store_name, ''), COALESCE(st.address, ''),
		       o.vehicle_type, o.status, o.payment_method, o.payment_status,
		       o.pickup_address, o.pickup_lat, o.pickup_lng, o.dropoff_address, o.dropoff_lat, o.dropoff_lng,
		       o.distance_km, o.duration_min, o.extra_stops, o.delivery_fee, o.app_service_fee, o.items_subtotal,
		       o.talangan_est_amount, o.talangan_actual_amount, o.parking_fee, o.discount_amount,
		       o.platform_commission_driver, o.platform_commission_store, o.total_customer_pay,
		       COALESCE(o.promo_code, ''), COALESCE(o.notes, ''),
		       COALESCE(rt.driver_Score, 0), COALESCE(rt.store_score, 0), COALESCE(rt.comment, ''),
		       o.offer_expires_at, o.created_at
		FROM orders o
		JOIN users u ON u.id = o.customer_id
		LEFT JOIN drivers d ON d.id = o.driver_id
		LEFT JOIN users du ON du.id = d.user_id
		LEFT JOIN stores st ON st.id = o.store_id
		LEFT JOIN ratings rt ON rt.order_id = o.id
		WHERE 1=1
	`
	var args []any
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
		query += ` AND o.status = 'SEARCHING_DRIVER' AND o.driver_id IS NULL`
	}
	if !includeUnpaid && !isAdmin && customerID == "" {
		query += ` AND NOT (o.payment_method = 'QRIS' AND o.status = 'CREATED' AND o.payment_status <> 'PAID')`
	}
	query += ` ORDER BY o.created_at DESC LIMIT 100`

	rows, err := s.db.QueryContext(r.Context(), query, args...)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer rows.Close()

	var list []map[string]any
	var orderIDs []string
	for rows.Next() {
		var (
			id, code, sType, cID, cName, cPhone, dID, dName, dPhone, dAvatar, dPlate, dBrand                 string
			stID, stName, stAddr, vType, st, pMethod, pStat, pAddr, dAddr, promoCode, notes, ratingComment   string
			pLat, pLng, dLat, dLng, distKm, dRating                                                          float64
			durMin, extraStops, ratingDrv, ratingStore                                                       int
			delFee, appFee, itSub, talEst, talAct, parkFee, disc, commDrv, commSt, totalPay                  int64
			offerExp                                                                                         sql.NullTime
			createdAt                                                                                        time.Time
		)
		if err := rows.Scan(
			&id, &code, &sType, &cID, &cName, &cPhone, &dID, &dName, &dPhone, &dAvatar, &dPlate, &dBrand, &dRating,
			&stID, &stName, &stAddr, &vType, &st, &pMethod, &pStat,
			&pAddr, &pLat, &pLng, &dAddr, &dLat, &dLng, &distKm, &durMin, &extraStops, &delFee, &appFee, &itSub,
			&talEst, &talAct, &parkFee, &disc, &commDrv, &commSt, &totalPay,
			&promoCode, &notes, &ratingDrv, &ratingStore, &ratingComment, &offerExp, &createdAt,
		); err != nil {
			continue
		}
		var offerExpStr any
		if offerExp.Valid {
			offerExpStr = offerExp.Time.Format(time.RFC3339)
		}
		orderIDs = append(orderIDs, id)
		list = append(list, map[string]any{
			"id":                         id,
			"order_code":                 code,
			"service_type":               sType,
			"customer_id":                cID,
			"customer_name":              cName,
			"customer_phone":             cPhone,
			"driver_id":                  dID,
			"driver_name":                dName,
			"driver_phone":               dPhone,
			"driver_avatar_url":          dAvatar,
			"driver_vehicle_plate":       dPlate,
			"driver_vehicle_brand":       dBrand,
			"driver_rating":              dRating,
			"store_id":                   stID,
			"store_name":                 stName,
			"store_address":              stAddr,
			"vehicle_type":               vType,
			"status":                     st,
			"payment_method":             pMethod,
			"payment_status":             pStat,
			"pickup_address":             pAddr,
			"pickup_lat":                 pLat,
			"pickup_lng":                 pLng,
			"dropoff_address":            dAddr,
			"dropoff_lat":                dLat,
			"dropoff_lng":                dLng,
			"distance_km":                distKm,
			"duration_min":               durMin,
			"extra_stops":                extraStops,
			"delivery_fee":               delFee,
			"app_service_fee":            appFee,
			"service_fee":                appFee,
			"items_subtotal":             itSub,
			"talangan_est_amount":        talEst,
			"talangan_actual_amount":     talAct,
			"parking_fee":                parkFee,
			"discount_amount":            disc,
			"promo_code":                 promoCode,
			"notes":                      notes,
			"rating_driver_score":        ratingDrv,
			"rating_store_score":         ratingStore,
			"rating_comment":             ratingComment,
			"platform_commission_driver": commDrv,
			"platform_commission_store":  commSt,
			"total_customer_pay":         totalPay,
			"offer_expires_at":           offerExpStr,
			"created_at":                 createdAt.Format(time.RFC3339),
		})
	}
	rows.Close()
	itemsByOrder := s.fetchOrderItemsMap(r.Context(), orderIDs)
	for _, ord := range list {
		oid, _ := ord["id"].(string)
		if items, ok := itemsByOrder[oid]; ok {
			ord["items"] = items
		} else {
			ord["items"] = []map[string]any{}
		}
	}
	if list == nil {
		list = []map[string]any{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"orders": list})
}

func (s *Server) fetchOrderItemsMap(ctx context.Context, orderIDs []string) map[string][]map[string]any {
	out := map[string][]map[string]any{}
	if len(orderIDs) == 0 {
		return out
	}
	placeholders := make([]string, len(orderIDs))
	args := make([]any, len(orderIDs))
	for i, id := range orderIDs {
		placeholders[i] = "?"
		args[i] = id
	}
	rows, err := s.db.QueryContext(ctx, `
		SELECT id, order_id, COALESCE(menu_id, ''), item_name, unit_price, qty, subtotal, COALESCE(notes, '')
		FROM order_items
		WHERE order_id IN (`+strings.Join(placeholders, ",")+`)
	`, args...)
	if err != nil {
		return out
	}
	defer rows.Close()
	for rows.Next() {
		var (
			id, oID, mID, name, notes string
			unitPrice, subtotal       int64
			qty                       int
		)
		if rows.Scan(&id, &oID, &mID, &name, &unitPrice, &qty, &subtotal, &notes) == nil {
			out[oID] = append(out[oID], map[string]any{
				"id":         id,
				"menu_id":    mID,
				"item_name":  name,
				"unit_price": unitPrice,
				"qty":        qty,
				"subtotal":   subtotal,
				"notes":      notes,
			})
		}
	}
	return out
}

func (s *Server) handleCreateOrder(w http.ResponseWriter, r *http.Request) {
	var req createOrderRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	customerID := strings.TrimSpace(req.CustomerID)
	if customerID == "" {
		if claims, err := s.extractClaims(r); err == nil {
			customerID = claims.UserID
		}
	}
	if customerID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "customer_id is required"})
		return
	}

	serviceType, vehicleType := normalizeServiceAndVehicle(req.ServiceType, req.VehicleType)
	payMethod := strings.ToUpper(strings.TrimSpace(req.PaymentMethod))
	if payMethod != "QRIS" {
		payMethod = "CASH"
	}

	if strings.TrimSpace(req.PickupAddress) == "" || strings.TrimSpace(req.DropoffAddress) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "pickup_address and dropoff_address are required"})
		return
	}
	req.PickupAddress = strings.TrimSpace(req.PickupAddress)
	req.DropoffAddress = strings.TrimSpace(req.DropoffAddress)

	distanceKm, durationMin := s.estimateOSRMDistance(r.Context(), req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng)
	rule, err := s.loadPricingRule(r.Context(), serviceType)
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
		storePctZero := 0.0
		rule.StoreCommissionPct = storePctZero
	}

	storeIDStr := ""
	if req.StoreID != nil {
		storeIDStr = strings.TrimSpace(*req.StoreID)
	}
	grossAmount := deliveryFee + appServiceFee + itemsSubtotal + req.TalanganEstAmount
	discount, _ := s.calculatePromoDiscount(r.Context(), req.PromoCode, grossAmount, serviceType, storeIDStr)
	appliedPromoCode := ""
	if discount > 0 {
		appliedPromoCode = strings.ToUpper(strings.TrimSpace(req.PromoCode))
	}
	totalCustomerPay := grossAmount - discount
	if totalCustomerPay < 0 {
		totalCustomerPay = 0
	}

	split := finance.CalculateCommission5Pct5Pct(deliveryFee, itemsSubtotal, rule.DriverCommissionPct, rule.StoreCommissionPct)

	offerSec := s.getIntSetting(r.Context(), "driver_offer_seconds", s.offerSeconds)
	initialStatus, payStatus, offerExpiresAt := resolveInitialOrderStateForAmount(serviceType, payMethod, totalCustomerPay, time.Now(), offerSec)

	orderID := newUUIDv4()
	orderCode := fmt.Sprintf("ORD-%s", strings.ToUpper(orderID[:6]))

	var storeIDVal any = nil
	if req.StoreID != nil && strings.TrimSpace(*req.StoreID) != "" {
		storeIDVal = strings.TrimSpace(*req.StoreID)
	}

	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	if discount > 0 && appliedPromoCode != "" {
		res, pErr := tx.ExecContext(r.Context(), `
			UPDATE promotions
			SET used_count = used_count + 1
			WHERE code = ?
			  AND is_active = 1
			  AND (start_at IS NULL OR start_at <= NOW())
			  AND (end_at IS NULL OR end_at >= NOW())
			  AND (quota = 0 OR used_count < quota)
		`, appliedPromoCode)
		if pErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to apply promo: " + pErr.Error()})
			return
		}
		if aff, _ := res.RowsAffected(); aff == 0 {
			writeJSON(w, http.StatusConflict, map[string]any{"error": "Kuota kode promo sudah habis atau promo tidak lagi berlaku"})
			return
		}
	}

	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO orders (
			id, order_code, service_type, customer_id, store_id, vehicle_type,
			status, payment_method, payment_status,
			pickup_address, pickup_lat, pickup_lng, dropoff_address, dropoff_lat, dropoff_lng,
			distance_km, duration_min, extra_stops, delivery_fee, app_service_fee, items_subtotal,
			talangan_est_amount, discount_amount,
			platform_commission_driver, platform_commission_store, total_customer_pay,
			notes, promo_code, offer_expires_at
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`,
		orderID, orderCode, serviceType, customerID, storeIDVal, vehicleType,
		initialStatus, payMethod, payStatus,
		req.PickupAddress, req.PickupLat, req.PickupLng, req.DropoffAddress, req.DropoffLat, req.DropoffLng,
		distanceKm, durationMin, extraStops, deliveryFee, appServiceFee, itemsSubtotal,
		req.TalanganEstAmount, discount,
		split.DriverCommission, split.StoreCommission, totalCustomerPay,
		req.Notes, appliedPromoCode, offerExpiresAt,
	)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to create order: " + err.Error()})
		return
	}

	for _, it := range req.Items {
		qty := it.Qty
		if qty <= 0 {
			qty = 1
		}
		var mVal any = nil
		if it.MenuID != nil && strings.TrimSpace(*it.MenuID) != "" {
			mVal = strings.TrimSpace(*it.MenuID)
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO order_items (id, order_id, menu_id, item_name, unit_price, qty, subtotal, notes)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?)
		`, newUUIDv4(), orderID, mVal, it.ItemName, it.UnitPrice, qty, it.UnitPrice*int64(qty), it.Notes)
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
		"id":                         orderID,
		"order_code":                 orderCode,
		"service_type":               serviceType,
		"vehicle_type":               vehicleType,
		"status":                     initialStatus,
		"payment_method":             payMethod,
		"payment_status":             payStatus,
		"distance_km":                distanceKm,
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

	if payMethod == "QRIS" && totalCustomerPay > 0 {
		if qrisData, qErr := s.callPayGGenerate(r.Context(), orderID, customerID, totalCustomerPay); qErr == nil {
			resp["qris"] = qrisData
		}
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
		WHERE u.status = 'ACTIVE' AND d.is_online = 1 AND d.vehicle_type = ?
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

func (s *Server) callPayGGenerate(ctx context.Context, orderID, userID string, amount int64) (map[string]any, error) {
	payload, _ := json.Marshal(map[string]any{
		"purpose":  "ORDER_PAYMENT",
		"order_id": orderID,
		"user_id":  userID,
		"amount":   amount,
	})
	client := &http.Client{Timeout: 5 * time.Second}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.paygBaseURL+"/pay/qris/generate", bytes.NewReader(payload))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	var out map[string]any
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		return nil, err
	}
	return out, nil
}

func (s *Server) handleOrderSubtree(w http.ResponseWriter, r *http.Request) {
	trimmed := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/orders/"), "/")
	parts := strings.Split(trimmed, "/")
	if len(parts) == 0 || parts[0] == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "order id is required"})
		return
	}
	orderID := parts[0]

	if len(parts) == 1 && r.Method == http.MethodGet {
		s.handleGetOrderDetail(w, r, orderID)
		return
	}
	if len(parts) == 2 {
		if parts[1] == "messages" && (r.Method == http.MethodGet || r.Method == http.MethodPost) {
			s.handleOrderMessages(w, r, orderID)
			return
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
	var (
		id, code, sType, cID, cName, cPhone, dID, dName, dPhone, dAvatar, dPlate, dBrand string
		stID, stName, vType, st, pMethod, pStat, pAddr, dAddr, rPhoto, pPhoto, notes     string
		promoCode, ratingComment                                                         string
		pLat, pLng, dLat, dLng, distKm, dRating                                          float64
		durMin, extraStops, ratingDrv, ratingStore                                       int
		delFee, appFee, itSub, talEst, talAct, parkFee, disc, cDrv, cSt, tot             int64
		createdAt                                                                        time.Time
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT o.id, o.order_code, o.service_type, o.customer_id, COALESCE(u.name, ''), COALESCE(u.phone, ''),
		       COALESCE(o.driver_id, ''), COALESCE(du.name, ''), COALESCE(du.phone, ''), COALESCE(du.avatar_url, ''),
		       COALESCE(d.vehicle_plate, ''), COALESCE(d.vehicle_brand, ''), COALESCE(d.rating_avg, 5.0),
		       COALESCE(o.store_id, ''), COALESCE(st.store_name, ''),
		       o.vehicle_type, o.status, o.payment_method, o.payment_status,
		       o.pickup_address, o.pickup_lat, o.pickup_lng, o.dropoff_address, o.dropoff_lat, o.dropoff_lng,
		       o.distance_km, o.duration_min, o.extra_stops, o.delivery_fee, o.app_service_fee, o.items_subtotal,
		       o.talangan_est_amount, o.talangan_actual_amount, o.parking_fee, o.discount_amount,
		       o.platform_commission_driver, o.platform_commission_store, o.total_customer_pay,
		       COALESCE(o.receipt_photo_url, ''), COALESCE(o.parking_photo_url, ''), COALESCE(o.notes, ''),
		       COALESCE(o.promo_code, ''), COALESCE(rt.driver_Score, 0), COALESCE(rt.store_score, 0), COALESCE(rt.comment, ''),
		       o.created_at
		FROM orders o
		LEFT JOIN users u ON u.id = o.customer_id
		LEFT JOIN drivers d ON d.id = o.driver_id
		LEFT JOIN users du ON du.id = d.user_id
		LEFT JOIN stores st ON st.id = o.store_id
		LEFT JOIN ratings rt ON rt.order_id = o.id
		WHERE o.id = ?
	`, orderID).Scan(
		&id, &code, &sType, &cID, &cName, &cPhone, &dID, &dName, &dPhone, &dAvatar, &dPlate, &dBrand, &dRating,
		&stID, &stName, &vType, &st, &pMethod, &pStat,
		&pAddr, &pLat, &pLng, &dAddr, &dLat, &dLng, &distKm, &durMin, &extraStops, &delFee, &appFee, &itSub,
		&talEst, &talAct, &parkFee, &disc, &cDrv, &cSt, &tot, &rPhoto, &pPhoto, &notes,
		&promoCode, &ratingDrv, &ratingStore, &ratingComment, &createdAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	itemsMap := s.fetchOrderItemsMap(r.Context(), []string{id})
	items := itemsMap[id]
	if items == nil {
		items = []map[string]any{}
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"order": map[string]any{
			"id":                         id,
			"order_code":                 code,
			"service_type":               sType,
			"customer_id":                cID,
			"customer_name":              cName,
			"customer_phone":             cPhone,
			"driver_id":                  dID,
			"driver_name":                dName,
			"driver_phone":               dPhone,
			"driver_avatar_url":          dAvatar,
			"driver_vehicle_plate":       dPlate,
			"driver_vehicle_brand":       dBrand,
			"driver_rating":              dRating,
			"store_id":                   stID,
			"store_name":                 stName,
			"vehicle_type":               vType,
			"status":                     st,
			"payment_method":             pMethod,
			"payment_status":             pStat,
			"pickup_address":             pAddr,
			"pickup_lat":                 pLat,
			"pickup_lng":                 pLng,
			"dropoff_address":            dAddr,
			"dropoff_lat":                dLat,
			"dropoff_lng":                dLng,
			"distance_km":                distKm,
			"duration_min":               durMin,
			"extra_stops":                extraStops,
			"delivery_fee":               delFee,
			"app_service_fee":            appFee,
			"service_fee":                appFee,
			"items_subtotal":             itSub,
			"talangan_est_amount":        talEst,
			"talangan_actual_amount":     talAct,
			"parking_fee":                parkFee,
			"discount_amount":            disc,
			"promo_code":                 promoCode,
			"platform_commission_driver": cDrv,
			"platform_commission_store":  cSt,
			"total_customer_pay":         tot,
			"receipt_photo_url":          rPhoto,
			"parking_photo_url":          pPhoto,
			"notes":                      notes,
			"rating_driver_score":        ratingDrv,
			"rating_store_score":         ratingStore,
			"rating_comment":             ratingComment,
			"created_at":                 createdAt.Format(time.RFC3339),
			"items":                      items,
		},
	})
}

func (s *Server) handleStoreConfirmOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	offerSec := s.getIntSetting(r.Context(), "driver_offer_seconds", s.offerSeconds)
	offerExpiresAt := time.Now().Add(time.Duration(offerSec) * time.Second)

	res, err := s.db.ExecContext(r.Context(), `
		UPDATE orders
		SET status = 'SEARCHING_DRIVER', offer_expires_at = ?
		WHERE id = ?
		  AND status IN ('WAITING_STORE_CONFIRM', 'STORE_PREPARING')
		  AND (payment_method <> 'QRIS' OR payment_status = 'PAID')
	`, offerExpiresAt, orderID)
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
		body.Reason = "Stok menu sedang habis di toko"
	}
	_, err := s.db.ExecContext(r.Context(), `
		UPDATE orders SET status = 'CANCELLED', cancel_reason = ? WHERE id = ?
	`, body.Reason, orderID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": orderID, "status": "CANCELLED", "cancel_reason": body.Reason})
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

	driverID := strings.TrimSpace(body.DriverID)
	if driverID == "" && strings.TrimSpace(body.UserID) != "" {
		_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, strings.TrimSpace(body.UserID)).Scan(&driverID)
	}
	if driverID == "" {
		if claims, err := s.extractClaims(r); err == nil {
			_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&driverID)
		}
	}
	if driverID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "driver_id is required"})
		return
	}

	var (
		orderVehicleType string
		paymentMethod    string
		talanganEst      int64
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT vehicle_type, payment_method, talangan_est_amount FROM orders WHERE id = ?
	`, orderID).Scan(&orderVehicleType, &paymentMethod, &talanganEst)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	// Verify driver vehicle match, cash float, and negative balance tolerance
	var (
		driverVehicle string
		cashFloat     int64
		walletBalance int64
	)
	err = s.db.QueryRowContext(r.Context(), `
		SELECT d.vehicle_type, d.cash_float_amount, COALESCE(w.balance, 0)
		FROM drivers d
		LEFT JOIN wallets w ON w.owner_type = 'DRIVER' AND w.owner_id = d.id
		WHERE d.id = ?
	`, driverID).Scan(&driverVehicle, &cashFloat, &walletBalance)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Driver profile not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if driverVehicle != orderVehicleType {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": fmt.Sprintf("Jenis kendaraan driver (%s) tidak cocok dengan pesanan (%s)", driverVehicle, orderVehicleType)})
		return
	}
	if paymentMethod == "CASH" {
		negLimit := s.getInt64Setting(r.Context(), "driver_negative_balance_limit", s.negativeBalanceLimit)
		if cErr := finance.CheckDriverCashEligibility(walletBalance, negLimit); cErr != nil {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": cErr.Error()})
			return
		}
	}
	if talanganEst > 0 && cashFloat < talanganEst {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Modal kas driver tidak mencukupi estimasi talangan FlexSend"})
		return
	}

	// Atomic Conditional UPDATE on MySQL InnoDB row-level lock
	res, err := s.db.ExecContext(r.Context(), `
		UPDATE orders
		SET driver_id = ?,
		    status = 'DRIVER_ASSIGNED',
		    accepted_at = NOW()
		WHERE id = ?
		  AND status = 'SEARCHING_DRIVER'
		  AND driver_id IS NULL
	`, driverID, orderID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	rowsAffected, _ := res.RowsAffected()
	if rowsAffected == 0 {
		writeJSON(w, http.StatusConflict, map[string]any{
			"error": "Maaf, pesanan ini baru saja diambil driver lain",
			"code":  "ORDER_ALREADY_TAKEN",
		})
		return
	}

	s.clearAllDriverOffersAsync(orderID)
	s.pingOrderRTDBAsync(orderID, "DRIVER_ASSIGNED", driverID, "", "", 0, nil)
	writeJSON(w, http.StatusOK, map[string]any{
		"id":          orderID,
		"driver_id":   driverID,
		"status":      "DRIVER_ASSIGNED",
		"accepted_at": time.Now().Format(time.RFC3339),
	})
}

func (s *Server) handleRejectDriverOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		DriverID string `json:"driver_id"`
	}
	_ = json.NewDecoder(r.Body).Decode(&body)
	driverID := strings.TrimSpace(body.DriverID)
	if driverID == "" {
		if claims, err := s.extractClaims(r); err == nil {
			_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&driverID)
		}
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
		"status":             "SEARCHING_DRIVER",
	})
}

func normalizeOrderStatusTransition(raw string) string {
	st := strings.ToUpper(strings.TrimSpace(raw))
	switch st {
	case "DRIVER_AT_STORE":
		return "DRIVER_AT_PICKUP"
	case "DRIVER_PICKED_UP":
		return "IN_TRANSIT"
	default:
		return st
	}
}

func (s *Server) handleUpdateOrderStatus(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		Status       string `json:"status"`
		CancelReason string `json:"cancel_reason"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	st := normalizeOrderStatusTransition(body.Status)
	switch st {
	case "STORE_PREPARING", "SEARCHING_DRIVER", "DRIVER_ASSIGNED", "DRIVER_AT_PICKUP", "IN_TRANSIT", "DELIVERED", "CANCELLED":
	default:
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid order status transition"})
		return
	}
	_, err := s.db.ExecContext(r.Context(), `
		UPDATE orders SET status = ?, cancel_reason = COALESCE(NULLIF(?, ''), cancel_reason) WHERE id = ?
	`, st, body.CancelReason, orderID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	s.pingOrderRTDBAsync(orderID, st, "", "", "", 0, nil)
	writeJSON(w, http.StatusOK, map[string]any{"id": orderID, "status": st})
}

func (s *Server) handleFlexSendReceipt(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		TalanganActualAmount int64  `json:"talangan_actual_amount"`
		ParkingFee           int64  `json:"parking_fee"`
		ReceiptPhotoURL      string `json:"receipt_photo_url"`
		ParkingPhotoURL      string `json:"parking_photo_url"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if body.TalanganActualAmount < 0 || body.ParkingFee < 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "amounts cannot be negative"})
		return
	}

	var deliveryFee, appFee, itemsSub, disc int64
	err := s.db.QueryRowContext(r.Context(), `
		SELECT delivery_fee, app_service_fee, items_subtotal, discount_amount FROM orders WHERE id = ?
	`, orderID).Scan(&deliveryFee, &appFee, &itemsSub, &disc)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}

	newTotal := deliveryFee + appFee + itemsSub + body.TalanganActualAmount + body.ParkingFee - disc
	if newTotal < 0 {
		newTotal = 0
	}

	_, err = s.db.ExecContext(r.Context(), `
		UPDATE orders
		SET talangan_actual_amount = ?, parking_fee = ?, receipt_photo_url = ?, parking_photo_url = ?, total_customer_pay = ?
		WHERE id = ?
	`, body.TalanganActualAmount, body.ParkingFee, body.ReceiptPhotoURL, body.ParkingPhotoURL, newTotal, orderID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if s.firebase != nil {
		go func(id string, talangan, parking, total int64) {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.PingLiveOrder(ctx, id, map[string]any{
				"talangan_actual_amount": talangan,
				"parking_fee":            parking,
				"total_customer_pay":     total,
			})
		}(orderID, body.TalanganActualAmount, body.ParkingFee, newTotal)
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"id":                     orderID,
		"talangan_actual_amount": body.TalanganActualAmount,
		"parking_fee":            body.ParkingFee,
		"total_customer_pay":     newTotal,
		"receipt_photo_url":      body.ReceiptPhotoURL,
		"parking_photo_url":      body.ParkingPhotoURL,
	})
}

func (s *Server) handleCompleteOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	var (
		orderCode      string
		serviceType    string
		driverID       sql.NullString
		storeID        sql.NullString
		status         string
		paymentMethod  string
		deliveryFee    int64
		itemsSubtotal  int64
		talanganActual int64
		parkingFee     int64
	)

	err = tx.QueryRowContext(r.Context(), `
		SELECT order_code, service_type, driver_id, store_id, status, payment_method,
		       delivery_fee, items_subtotal, talangan_actual_amount, parking_fee
		FROM orders WHERE id = ? FOR UPDATE
	`, orderID).Scan(
		&orderCode, &serviceType, &driverID, &storeID, &status, &paymentMethod,
		&deliveryFee, &itemsSubtotal, &talanganActual, &parkingFee,
	)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if status == "COMPLETED" {
		_ = tx.Commit()
		writeJSON(w, http.StatusOK, map[string]any{"id": orderID, "status": "COMPLETED", "idempotent": true})
		return
	}

	rule, err := s.loadPricingRule(r.Context(), serviceType)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if serviceType != "FLEX_FOOD" {
		rule.StoreCommissionPct = 0
	}
	split := finance.CalculateCommission5Pct5Pct(deliveryFee, itemsSubtotal, rule.DriverCommissionPct, rule.StoreCommissionPct)

	_, err = tx.ExecContext(r.Context(), `
		UPDATE orders
		SET status = 'COMPLETED',
		    payment_status = 'PAID',
		    platform_commission_driver = ?,
		    platform_commission_store = ?,
		    completed_at = NOW()
		WHERE id = ?
	`, split.DriverCommission, split.StoreCommission, orderID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	var driverBalanceAfter *int64
	var storeBalanceAfter *int64

	if driverID.Valid && driverID.String != "" {
		_, _ = tx.ExecContext(r.Context(), `UPDATE drivers SET total_trips = total_trips + 1 WHERE id = ?`, driverID.String)
		wID, balBefore, wErr := s.getOrCreateWalletTx(r.Context(), tx, "DRIVER", driverID.String)
		if wErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": wErr.Error()})
			return
		}

		if paymentMethod == "QRIS" {
			// Credit full delivery_fee (+ talangan + parking reimbursement) then deduct 5% commission
			reimburse := talanganActual + parkingFee
			earnAmount := deliveryFee + reimburse
			midBal := balBefore + earnAmount
			afterBal := midBal - split.DriverCommission

			_, err = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, afterBal, wID)
			if err != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
				return
			}
			_, _ = tx.ExecContext(r.Context(), `
				INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
				VALUES (?, ?, 'ORDER_EARNING', ?, ?, ?, 'ORDER', ?, ?)
			`, newUUIDv4(), wID, earnAmount, balBefore, midBal, orderID, fmt.Sprintf("Pendapatan Ongkir QRIS %s", orderCode))
			if split.DriverCommission > 0 {
				_, _ = tx.ExecContext(r.Context(), `
					INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
					VALUES (?, ?, 'COMMISSION_DEDUCT', ?, ?, ?, 'ORDER', ?, ?)
				`, newUUIDv4(), wID, -split.DriverCommission, midBal, afterBal, orderID, fmt.Sprintf("Potongan Komisi Platform 5%% (%s)", orderCode))
			}
			driverBalanceAfter = &afterBal
		} else {
			// CASH order: driver collects cash from customer; deduct 5% driver commission from driver's wallet (can go negative down to -20000).
			afterBal := balBefore - split.DriverCommission
			_, err = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, afterBal, wID)
			if err != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
				return
			}
			if split.DriverCommission > 0 {
				_, _ = tx.ExecContext(r.Context(), `
					INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
					VALUES (?, ?, 'COMMISSION_DEDUCT', ?, ?, ?, 'ORDER', ?, ?)
				`, newUUIDv4(), wID, -split.DriverCommission, balBefore, afterBal, orderID, fmt.Sprintf("Potongan Komisi Tunai 5%% (%s)", orderCode))
			}
			driverBalanceAfter = &afterBal
		}
	}

	if serviceType == "FLEX_FOOD" && storeID.Valid && storeID.String != "" && itemsSubtotal > 0 {
		wID, balBefore, wErr := s.getOrCreateWalletTx(r.Context(), tx, "STORE", storeID.String)
		if wErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": wErr.Error()})
			return
		}
		if paymentMethod == "QRIS" {
			midBal := balBefore + itemsSubtotal
			afterBal := midBal - split.StoreCommission
			_, err = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, afterBal, wID)
			if err != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
				return
			}
			_, _ = tx.ExecContext(r.Context(), `
				INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
				VALUES (?, ?, 'ORDER_EARNING', ?, ?, ?, 'ORDER', ?, ?)
			`, newUUIDv4(), wID, itemsSubtotal, balBefore, midBal, orderID, fmt.Sprintf("Penjualan Menu FlexFood QRIS (%s)", orderCode))
			if split.StoreCommission > 0 {
				_, _ = tx.ExecContext(r.Context(), `
					INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
					VALUES (?, ?, 'COMMISSION_DEDUCT', ?, ?, ?, 'ORDER', ?, ?)
				`, newUUIDv4(), wID, -split.StoreCommission, midBal, afterBal, orderID, fmt.Sprintf("Potongan Komisi Toko 5%% (%s)", orderCode))
			}
			storeBalanceAfter = &afterBal
		} else {
			// Cash order: deduct 5% store commission from store wallet
			afterBal := balBefore - split.StoreCommission
			_, _ = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, afterBal, wID)
			if split.StoreCommission > 0 {
				_, _ = tx.ExecContext(r.Context(), `
					INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
					VALUES (?, ?, 'COMMISSION_DEDUCT', ?, ?, ?, 'ORDER', ?, ?)
				`, newUUIDv4(), wID, -split.StoreCommission, balBefore, afterBal, orderID, fmt.Sprintf("Potongan Komisi Toko Tunai 5%% (%s)", orderCode))
			}
			storeBalanceAfter = &afterBal
		}
	}

	// Credit platform wallet with total commission earned
	if split.PlatformTotalShare > 0 {
		var platWalletID string
		var platBal int64
		if err := tx.QueryRowContext(r.Context(), `SELECT id, balance FROM wallets WHERE owner_type = 'PLATFORM' LIMIT 1 FOR UPDATE`).Scan(&platWalletID, &platBal); err == nil {
			newPlatBal := platBal + split.PlatformTotalShare
			_, _ = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, newPlatBal, platWalletID)
			_, _ = tx.ExecContext(r.Context(), `
				INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
				VALUES (?, ?, 'ORDER_EARNING', ?, ?, ?, 'ORDER', ?, ?)
			`, newUUIDv4(), platWalletID, split.PlatformTotalShare, platBal, newPlatBal, orderID, fmt.Sprintf("Pendapatan Komisi Platform (%s)", orderCode))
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

func (s *Server) pingOrderRTDBAsync(orderID, status, driverID, pickupAddr, dropoffAddr string, totalPay int64, offerDriverIDs []string) {
	if s.firebase == nil || orderID == "" {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		defer cancel()
		payload := map[string]any{"status": status}
		if driverID != "" {
			payload["driver_id"] = driverID
		}
		_ = s.firebase.PingLiveOrder(ctx, orderID, payload)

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

func (s *Server) handleInternalQRISPaid(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	secret := strings.TrimSpace(r.Header.Get("X-PayG-Secret"))
	if s.paygWebhookSecret != "" && secret != s.paygWebhookSecret {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized internal webhook"})
		return
	}
	var body struct {
		OrderID     string `json:"order_id"`
		UserID      string `json:"user_id"`
		ReferenceID string `json:"reference_id"`
		Purpose     string `json:"purpose"`
		Amount      int64  `json:"amount"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	purpose := strings.ToUpper(strings.TrimSpace(body.Purpose))
	oID := strings.TrimSpace(body.OrderID)
	uID := strings.TrimSpace(body.UserID)

	if purpose == "DRIVER_TOPUP" && uID != "" {
		targetUserID := uID
		if s.db != nil {
			var resolved string
			if s.db.QueryRowContext(r.Context(), `SELECT id FROM users WHERE id = ? LIMIT 1`, uID).Scan(&resolved) != nil {
				if s.db.QueryRowContext(r.Context(), `SELECT user_id FROM drivers WHERE id = ? LIMIT 1`, uID).Scan(&resolved) == nil && resolved != "" {
					targetUserID = resolved
				}
			}
		}
		s.notifyUserAsync(
			targetUserID,
			"Top-Up Saldo Berhasil",
			fmt.Sprintf("Top-Up QRIS Rp %d telah masuk ke dompet deposit Anda.", body.Amount),
			"",
			"",
		)
		writeJSON(w, http.StatusOK, map[string]any{"ok": true, "purpose": "DRIVER_TOPUP"})
		return
	}

	if oID == "" {
		writeJSON(w, http.StatusOK, map[string]any{"ok": true})
		return
	}

	if s.db == nil {
		if s.firebase != nil {
			go func(id string) {
				ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
				defer cancel()
				_ = s.firebase.PingLiveOrder(ctx, id, map[string]any{"payment_status": "PAID"})
			}(oID)
		}
		writeJSON(w, http.StatusOK, map[string]any{"ok": true, "order_id": oID})
		return
	}

	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	var (
		orderCode, sType, vType, custID, curStatus, pAddr, dAddr string
		storeID                                                  sql.NullString
		talEst, totalPay                                         int64
	)
	err = tx.QueryRowContext(r.Context(), `
		SELECT order_code, service_type, vehicle_type, customer_id, store_id, status,
		       talangan_est_amount, pickup_address, dropoff_address, total_customer_pay
		FROM orders WHERE id = ? FOR UPDATE
	`, oID).Scan(&orderCode, &sType, &vType, &custID, &storeID, &curStatus, &talEst, &pAddr, &dAddr, &totalPay)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
			return
		}
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	nextStatus := curStatus
	if curStatus == "CREATED" {
		if sType == "FLEX_FOOD" {
			nextStatus = "WAITING_STORE_CONFIRM"
			_, err = tx.ExecContext(r.Context(), `
				UPDATE orders SET status = 'WAITING_STORE_CONFIRM', payment_status = 'PAID' WHERE id = ?
			`, oID)
		} else {
			nextStatus = "SEARCHING_DRIVER"
			offerSec := s.getIntSetting(r.Context(), "driver_offer_seconds", s.offerSeconds)
			offerExpiresAt := time.Now().Add(time.Duration(offerSec) * time.Second)
			_, err = tx.ExecContext(r.Context(), `
				UPDATE orders SET status = 'SEARCHING_DRIVER', payment_status = 'PAID', offer_expires_at = ? WHERE id = ?
			`, offerExpiresAt, oID)
		}
	} else {
		_, err = tx.ExecContext(r.Context(), `UPDATE orders SET payment_status = 'PAID' WHERE id = ?`, oID)
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	var eligibleDrivers []string
	if nextStatus == "SEARCHING_DRIVER" && curStatus == "CREATED" {
		eligibleDrivers = s.findEligibleDrivers(r.Context(), vType, "QRIS", talEst)
	}

	if s.firebase != nil {
		go func(id, st, pAddress, dAddress string, tot int64, drivers []string) {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.PingLiveOrder(ctx, id, map[string]any{
				"status":         st,
				"payment_status": "PAID",
			})
			if st == "SEARCHING_DRIVER" && len(drivers) > 0 {
				offerPayload := map[string]any{
					"order_id":           id,
					"status":             st,
					"pickup_address":     pAddress,
					"dropoff_address":    dAddress,
					"total_customer_pay": tot,
				}
				for _, dID := range drivers {
					_ = s.firebase.BroadcastOrderOffer(ctx, dID, id, offerPayload)
				}
			}
		}(oID, nextStatus, pAddr, dAddr, totalPay, eligibleDrivers)
	}

	if curStatus == "CREATED" {
		if nextStatus == "WAITING_STORE_CONFIRM" && storeID.Valid && storeID.String != "" {
			s.notifyStoreOwnerAsync(storeID.String, "Pesanan Baru (QRIS Lunas)", fmt.Sprintf("Pesanan %s sudah dibayar via QRIS dan menunggu konfirmasi toko.", orderCode))
			s.notifyUserAsync(custID, "Pembayaran QRIS Berhasil", fmt.Sprintf("Pembayaran pesanan %s lunas dan diteruskan ke mitra toko.", orderCode), "", "")
		} else if nextStatus == "SEARCHING_DRIVER" {
			s.notifyUserAsync(custID, "Pembayaran QRIS Berhasil", fmt.Sprintf("Pembayaran pesanan %s lunas. Sistem sedang mencari driver terdekat.", orderCode), "", "")
			if len(eligibleDrivers) > 0 {
				s.notifyDriversAsync(eligibleDrivers, "Tawaran Order QRIS Lunas", fmt.Sprintf("Order %s siap diambil (%s).", orderCode, pAddr))
			}
		}
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"order_id":       oID,
		"status":         nextStatus,
		"payment_status": "PAID",
	})
}

func (s *Server) handleOrderMessages(w http.ResponseWriter, r *http.Request, orderID string) {
	switch r.Method {
	case http.MethodGet:
		if s.db == nil {
			writeJSON(w, http.StatusOK, map[string]any{"messages": []any{}})
			return
		}
		rows, err := s.db.QueryContext(r.Context(), `
			SELECT id, order_id, sender_id, sender_role, sender_name, message_text, created_at
			FROM order_messages
			WHERE order_id = ?
			ORDER BY created_at ASC
			LIMIT 200
		`, orderID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer rows.Close()

		var msgs []map[string]any
		for rows.Next() {
			var (
				id, oID, sID, sRole, sName, text string
				createdAt                        time.Time
			)
			if rows.Scan(&id, &oID, &sID, &sRole, &sName, &text, &createdAt) == nil {
				msgs = append(msgs, map[string]any{
					"id":           id,
					"order_id":     oID,
					"sender_id":    sID,
					"sender_role":  sRole,
					"sender_name":  sName,
					"message":      text,
					"message_text": text,
					"created_at":   createdAt.Format(time.RFC3339),
					"timestamp":    createdAt.UnixMilli(),
				})
			}
		}
		if msgs == nil {
			msgs = []map[string]any{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"messages": msgs})

	case http.MethodPost:
		var body struct {
			SenderID   string `json:"sender_id"`
			SenderRole string `json:"sender_role"`
			SenderName string `json:"sender_name"`
			Message    string `json:"message"`
			Text       string `json:"text"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		msgText := strings.TrimSpace(body.Message)
		if msgText == "" {
			msgText = strings.TrimSpace(body.Text)
		}
		if msgText == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "message is required"})
			return
		}
		senderID := strings.TrimSpace(body.SenderID)
		senderRole := strings.ToUpper(strings.TrimSpace(body.SenderRole))
		senderName := strings.TrimSpace(body.SenderName)
		if claims, err := s.extractClaims(r); err == nil {
			if senderID == "" {
				senderID = claims.UserID
			}
			if senderRole == "" {
				senderRole = strings.ToUpper(claims.Role)
			}
			if senderName == "" {
				senderName = claims.Name
			}
		}
		if senderID == "" {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "sender_id or Bearer token is required"})
			return
		}
		if senderRole != "DRIVER" && senderRole != "STORE" && senderRole != "ADMIN" {
			senderRole = "CUSTOMER"
		}
		if senderName == "" {
			senderName = senderRole
		}

		msgID := newUUIDv4()
		now := time.Now()
		if s.db != nil {
			_, err := s.db.ExecContext(r.Context(), `
				INSERT INTO order_messages (id, order_id, sender_id, sender_role, sender_name, message_text, created_at)
				VALUES (?, ?, ?, ?, ?, ?, ?)
			`, msgID, orderID, senderID, senderRole, senderName, msgText, now)
			if err != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
				return
			}
		}

		payload := map[string]any{
			"id":           msgID,
			"order_id":     orderID,
			"sender_id":    senderID,
			"sender_role":  senderRole,
			"sender_name":  senderName,
			"message":      msgText,
			"message_text": msgText,
			"created_at":   now.Format(time.RFC3339),
			"timestamp":    now.UnixMilli(),
		}
		if s.firebase != nil {
			go func(oID, mID string, data map[string]any) {
				ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
				defer cancel()
				_ = s.firebase.SetRTDB(ctx, "order_chats/"+oID+"/"+mID, data)
			}(orderID, msgID, payload)
		}
		writeJSON(w, http.StatusCreated, map[string]any{"message": payload})

	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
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

func (s *Server) handleOrderRating(w http.ResponseWriter, r *http.Request, orderID string) {
	var body struct {
		CustomerID  string `json:"customer_id"`
		DriverScore *int   `json:"driver_score"`
		StoreScore  *int   `json:"store_score"`
		Comment     string `json:"comment"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	var customerID string
	var driverID, storeID sql.NullString
	err := s.db.QueryRowContext(r.Context(), `
		SELECT customer_id, driver_id, store_id FROM orders WHERE id = ?
	`, orderID).Scan(&customerID, &driverID, &storeID)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	var dScore, sScore any
	if body.DriverScore != nil && *body.DriverScore >= 1 && *body.DriverScore <= 5 {
		dScore = *body.DriverScore
	}
	if body.StoreScore != nil && *body.StoreScore >= 1 && *body.StoreScore <= 5 {
		sScore = *body.StoreScore
	}

	ratingID := newUUIDv4()
	var dVal, stVal any
	if driverID.Valid {
		dVal = driverID.String
	}
	if storeID.Valid {
		stVal = storeID.String
	}

	_, err = s.db.ExecContext(r.Context(), `
		INSERT INTO ratings (id, order_id, customer_id, driver_id, store_id, driver_Score, store_score, comment)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)
		ON DUPLICATE KEY UPDATE driver_Score = VALUES(driver_Score), store_score = VALUES(store_score), comment = VALUES(comment)
	`, ratingID, orderID, customerID, dVal, stVal, dScore, sScore, body.Comment)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if driverID.Valid && driverID.String != "" {
		_, _ = s.db.ExecContext(r.Context(), `
			UPDATE drivers SET rating_avg = COALESCE((SELECT ROUND(AVG(driver_Score), 2) FROM ratings WHERE driver_id = ? AND driver_Score IS NOT NULL), 5.00)
			WHERE id = ?
		`, driverID.String, driverID.String)
	}
	if storeID.Valid && storeID.String != "" {
		_, _ = s.db.ExecContext(r.Context(), `
			UPDATE stores SET rating_avg = COALESCE((SELECT ROUND(AVG(store_score), 2) FROM ratings WHERE store_id = ? AND store_score IS NOT NULL), 5.00)
			WHERE id = ?
		`, storeID.String, storeID.String)
	}

	writeJSON(w, http.StatusCreated, map[string]any{"id": ratingID, "order_id": orderID, "saved": true})
}

