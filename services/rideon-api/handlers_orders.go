package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"database/sql"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
<<<<<<< HEAD
	"maps"
=======
	"log"
>>>>>>> origin/main
	"math"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/go-sql-driver/mysql"

	"rideon-api/internal/auth"
	"rideon-api/internal/finance"
)

type orderItemInput struct {
	MenuID    *string `json:"menu_id"`
	StoreID   *string `json:"store_id"`
	ItemName  string  `json:"item_name"`
	UnitPrice int64   `json:"unit_price"`
	Qty       int     `json:"qty"`
	Notes     string  `json:"notes"`
}

type estimateOrderRequest struct {
	ServiceType       string           `json:"service_type"`
	VehicleType       string           `json:"vehicle_type"`
	PickupLat         float64          `json:"pickup_lat"`
	PickupLng         float64          `json:"pickup_lng"`
	DropoffLat        float64          `json:"dropoff_lat"`
	DropoffLng        float64          `json:"dropoff_lng"`
	ItemsSubtotal     int64            `json:"items_subtotal"`
	Items             []orderItemInput `json:"items"`
	TalanganEstAmount int64            `json:"talangan_est_amount"`
	ExtraStops        int              `json:"extra_stops"`
	PromoCode         string           `json:"promo_code"`
	VoucherIDs        []string         `json:"store_voucher_ids"`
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
	if len(req.VoucherIDs) > 0 && (len(req.Items) > 100 || len(req.VoucherIDs) > 3 || serviceType != "FLEX_FOOD") {
		writeJSON(w, 400, map[string]string{"error": "Hanya satu voucher per toko untuk maksimal tiga toko FlexFood"})
		return
	}
	distanceKm, durationMin := s.estimateOSRMDistance(r.Context(), req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng)

	rule, err := s.loadPricingRule(r.Context(), serviceType)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	appliedExtraStops := normalizedExtraStops(serviceType, req.ExtraStops)
	deliveryFee := calculateDeliveryFee(serviceType, distanceKm, rule, appliedExtraStops)
	var itemsSubtotal int64
	if len(req.Items) > 0 {
		for idx, it := range req.Items {
			qty := it.Qty
			if qty <= 0 {
				qty = 1
			}
			unitPrice := it.UnitPrice
			if serviceType == "FLEX_FOOD" && it.MenuID != nil && strings.TrimSpace(*it.MenuID) != "" {
				menuID := strings.TrimSpace(*it.MenuID)
				var dbPrice int64
				if pErr := s.db.QueryRowContext(r.Context(), `SELECT price FROM store_menus WHERE id = ? LIMIT 1`, menuID).Scan(&dbPrice); pErr == nil && dbPrice > 0 {
					if dbPrice > unitPrice {
						unitPrice = dbPrice
						req.Items[idx].UnitPrice = dbPrice
					}
				}
			}
			if unitPrice > 0 {
				itemsSubtotal += unitPrice * int64(qty)
			}
		}
	}
	if itemsSubtotal == 0 {
		itemsSubtotal = req.ItemsSubtotal
	}

	grossAmount := deliveryFee + itemsSubtotal + req.TalanganEstAmount
	var storeCut int64
	var cuts map[string]int64
	var subs map[string]int64
	if serviceType == "FLEX_FOOD" && (len(req.VoucherIDs) > 0 || req.PromoCode != "") {
		subs, err = s.voucherSubtotals(r.Context(), req.Items)
		if err != nil && len(req.VoucherIDs) > 0 {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
	}
	if len(req.VoucherIDs) > 0 {
		cuts, storeCut, err = voucherCuts(r.Context(), s.db, req.VoucherIDs, subs, false)
		if err != nil {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
	}
	appCut := s.orderPromoDiscount(r.Context(), req.PromoCode, serviceType, grossAmount, itemsSubtotal, storeCut, subs)
	discount := storeCut + appCut
	totalCustomerPay := grossAmount - discount
	if totalCustomerPay < 0 {
		totalCustomerPay = 0
	}

	split := finance.CalculateCommission5Pct5Pct(deliveryFee, itemsSubtotal-storeCut, rule.DriverCommissionPct, rule.StoreCommissionPct)

	writeJSON(w, http.StatusOK, map[string]any{
		"service_type":        serviceType,
		"vehicle_type":        vehicleType,
		"distance_km":         distanceKm,
		"duration_min":        durationMin,
		"base_distance_km":    rule.BaseDistanceKm,
		"extra_stops":         appliedExtraStops,
		"extra_stop_fee":      rule.ExtraStopFee,
		"app_fee":             rule.PlatformFeeFixed,
		"delivery_fee":        deliveryFee,
		"items_subtotal":      itemsSubtotal,
		"talangan_est_amount": req.TalanganEstAmount,
		"discount_amount":     discount,
		"store_discounts":     cuts, "app_discount": appCut, "promo_applied": appCut > 0,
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

func defaultPricingRule(serviceType string) pricingRuleRow {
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

func normalizedExtraStops(serviceType string, extraStops int) int {
	if serviceType != "FLEX_SEND" || extraStops <= 0 {
		return 0
	}
	return extraStops
}

func calculateDeliveryFee(serviceType string, distanceKm float64, rule pricingRuleRow, extraStops int) int64 {
	stops := normalizedExtraStops(serviceType, extraStops)
	return finance.CalculateDeliveryFee(
		distanceKm,
		rule.BaseDistanceKm,
		rule.BaseFare,
		rule.PerKmFare,
		rule.MinFare,
		rule.PlatformFeeFixed,
		rule.ExtraStopFee,
		stops,
	)
}

func (s *Server) loadPricingRule(ctx context.Context, serviceType string) (pricingRuleRow, error) {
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
		return defaultPricingRule(serviceType), nil
	}
	return row, err
}

func (s *Server) orderPromoDiscount(ctx context.Context, code, service string, gross, subtotal, storeCut int64, cart map[string]int64) int64 {
	base := gross
	if service == "FLEX_FOOD" {
		base = subtotal - storeCut
	}
	return s.calculatePromoDiscount(ctx, code, base, service, cart)
}

func (s *Server) calculatePromoDiscount(ctx context.Context, code string, orderAmount int64, service string, cart map[string]int64) int64 {
	code = strings.ToUpper(strings.TrimSpace(code))
	if code == "" {
		return 0
	}
	var (
		dType                      string
		dVal, minOrd, maxDisc      int64
		quota, used, active        int
		targetService, targetStore string
	)
	err := s.db.QueryRowContext(ctx, `
		SELECT discount_type, discount_value, min_order_amount, COALESCE(max_discount_amount, 0), quota, used_count, is_active,service_type,COALESCE(store_id,'')
		FROM promotions
		WHERE code = ? AND is_active = 1 AND start_at<=NOW() AND (end_at IS NULL OR end_at >= NOW())
		LIMIT 1
	`, code).Scan(&dType, &dVal, &minOrd, &maxDisc, &quota, &used, &active, &targetService, &targetStore)
	if service == "FLEX_FOOD" && ((targetService != "" && targetService != "ALL" && targetService != service) || (targetStore != "" && cart[targetStore] <= 0)) {
		return 0
	}
	if err != nil || active == 0 || orderAmount < minOrd || (quota > 0 && used >= quota) {
		return 0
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
	return disc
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

func isPrepaidGatewayMethod(m string) bool {
	up := strings.ToUpper(strings.TrimSpace(m))
	return up == "QRIS" || up == "BANK_TRANSFER"
}

func isNonCashPaymentMethod(m string) bool {
	up := strings.ToUpper(strings.TrimSpace(m))
	return up == "QRIS" || up == "BANK_TRANSFER" || up == "WALLET"
}

func (s *Server) ensurePaymentMethodSchema() {
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	for _, stmt := range []string{
		`ALTER TABLE orders MODIFY COLUMN payment_method ENUM('CASH','QRIS','BANK_TRANSFER','WALLET') NOT NULL DEFAULT 'CASH'`,
		`ALTER TABLE wallet_transactions MODIFY COLUMN tx_type ENUM('TOPUP_QRIS','ORDER_PAYMENT','ORDER_EARNING','COMMISSION_DEDUCT','WITHDRAWAL','TALANGAN_REIMBURSE','MANUAL_ADJUST') NOT NULL`,
	} {
		if _, err := s.db.ExecContext(ctx, stmt); err != nil {
			log.Printf("[RIDEON-API] payment schema check warning: %v", err)
		}
	}
}

type createOrderRequest struct {
	ServiceType       string           `json:"service_type"`
	CustomerID        string           `json:"customer_id"`
	StoreID           *string          `json:"store_id"`
	VehicleType       string           `json:"vehicle_type"`
	PaymentMethod     string           `json:"payment_method"` // CASH, QRIS, BANK_TRANSFER, WALLET
	BankCode          string           `json:"bank_code"`
	PickupAddress     string           `json:"pickup_address"`
	PickupLat         float64          `json:"pickup_lat"`
	PickupLng         float64          `json:"pickup_lng"`
	DropoffAddress    string           `json:"dropoff_address"`
	DropoffLat        float64          `json:"dropoff_lat"`
	DropoffLng        float64          `json:"dropoff_lng"`
	ItemsSubtotal     int64            `json:"items_subtotal"`
	Items             []orderItemInput `json:"items"`
	TalanganEstAmount int64            `json:"talangan_est_amount"`
	ExtraStops        int              `json:"extra_stops"`
	PromoCode         string           `json:"promo_code"`
	VoucherIDs        []string         `json:"store_voucher_ids"`
	ExpectedDiscount  *int64           `json:"expected_discount"`
	Notes             string           `json:"notes"`
	IdempotencyKey    string           `json:"idempotency_key"`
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
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	customerID := strings.TrimSpace(r.URL.Query().Get("customer_id"))
	driverID := strings.TrimSpace(r.URL.Query().Get("driver_id"))
	storeID := strings.TrimSpace(r.URL.Query().Get("store_id"))
	statusParam := strings.TrimSpace(r.URL.Query().Get("status"))
	vehicleType := strings.ToUpper(strings.TrimSpace(r.URL.Query().Get("vehicle_type")))
	availableOnly := strings.EqualFold(strings.TrimSpace(r.URL.Query().Get("available")), "true")

	if !strings.EqualFold(claims.Role, "ADMIN") {
		if strings.EqualFold(claims.Role, "CUSTOMER") {
			customerID = claims.UserID
			driverID = ""
			storeID = ""
			availableOnly = false
		} else if strings.EqualFold(claims.Role, "DRIVER") && availableOnly {
			var (
				myDriverID, drvUserStatus, drvVehicleType string
				drvCashFloat, drvBalance                  int64
			)
			drvErr := s.db.QueryRowContext(r.Context(), `
				SELECT drv.id, usr.status, drv.vehicle_type, drv.cash_float_amount, COALESCE(w.balance, 0)
				FROM drivers AS drv
				JOIN users AS usr ON usr.id = drv.user_id
				LEFT JOIN wallets AS w ON w.owner_type = 'DRIVER' AND w.owner_id = drv.id
				WHERE drv.user_id = ?
				LIMIT 1
			`, claims.UserID).Scan(&myDriverID, &drvUserStatus, &drvVehicleType, &drvCashFloat, &drvBalance)
			if drvErr == nil && myDriverID != "" {
				if drvUserStatus != "ACTIVE" {
					writeJSON(w, http.StatusOK, map[string]any{
						"orders":      []map[string]any{},
						"is_verified": false,
					})
					return
				}
				var activeOrderID, activeOrderCode string
				if aErr := s.db.QueryRowContext(r.Context(), `
					SELECT id, order_code FROM orders
					WHERE driver_id = ?
					  AND status IN ('DRIVER_ASSIGNED', 'DRIVER_AT_PICKUP', 'IN_TRANSIT', 'DELIVERED')
					ORDER BY created_at DESC
					LIMIT 1
				`, myDriverID).Scan(&activeOrderID, &activeOrderCode); aErr == nil && activeOrderID != "" {
					writeJSON(w, http.StatusOK, map[string]any{
						"orders":            []map[string]any{},
						"has_active_order":  true,
						"active_order_id":   activeOrderID,
						"active_order_code": activeOrderCode,
					})
					return
				}
				if vehicleType == "" && drvVehicleType != "" {
					vehicleType = strings.ToUpper(strings.TrimSpace(drvVehicleType))
				}
			}
		} else if strings.EqualFold(claims.Role, "DRIVER") && !availableOnly {
			var myDriverID string
			_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&myDriverID)
			if myDriverID != "" {
				driverID = myDriverID
			} else {
				driverID = "__none__"
			}
			customerID = ""
			storeID = ""
		} else if strings.EqualFold(claims.Role, "STORE") {
			var myStoreID string
			_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM stores WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&myStoreID)
			if myStoreID != "" {
				storeID = myStoreID
			} else {
				storeID = "__none__"
			}
			customerID = ""
			driverID = ""
			availableOnly = false
		}
	}

	query := `
		SELECT o.id, o.order_code, o.service_type, o.customer_id, u.name AS customer_name, COALESCE(u.phone, ''),
		       COALESCE(o.driver_id, ''), COALESCE(du.name, ''), COALESCE(d.user_id, ''), COALESCE(d.vehicle_plate, ''),
		       COALESCE(o.store_id, ''), COALESCE(st.store_name, ''), COALESCE(st.address, ''),
		       o.vehicle_type, o.status, o.payment_method, o.payment_status,
		       o.pickup_address, o.pickup_lat, o.pickup_lng, o.dropoff_address, o.dropoff_lat, o.dropoff_lng,
		       o.distance_km, o.duration_min, o.delivery_fee, o.items_subtotal,
		       o.talangan_est_amount, o.talangan_actual_amount, o.parking_fee, o.discount_amount,
		       o.platform_commission_driver, o.platform_commission_store, o.total_customer_pay,
		       COALESCE(o.cancel_reason, ''), o.offer_expires_at, o.searching_started_at, o.last_broadcast_at,
		       COALESCE(o.re_broadcast_count, 0), o.created_at,
		       COALESCE(rt.driver_score, 0), COALESCE(rt.store_score, 0)
		FROM orders o
		LEFT JOIN ratings rt ON rt.order_id = o.id
		JOIN users u ON u.id = o.customer_id
		LEFT JOIN drivers d ON d.id = o.driver_id
		LEFT JOIN users du ON du.id = d.user_id
		LEFT JOIN stores st ON st.id = o.store_id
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
		query += ` AND (o.store_id = ? OR EXISTS (SELECT 1 FROM order_store_stops oss WHERE oss.order_id = o.id AND oss.store_id = ?))`
		args = append(args, storeID, storeID)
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
	var (
		driverCashBlocked   bool
		driverWalletBalance int64
		driverNegLimit      int64
		driverInfoLoaded    bool
	)
	if availableOnly {
		searchTimeoutMin := s.getOrderSearchTimeoutMinutes(r.Context())
		query += ` AND o.status = 'SEARCHING_DRIVER' AND o.driver_id IS NULL AND COALESCE(o.searching_started_at, o.created_at) >= DATE_SUB(NOW(), INTERVAL ? MINUTE)`
		args = append(args, searchTimeoutMin)
		if strings.EqualFold(claims.Role, "DRIVER") {
			query += ` AND o.customer_id <> ?`
			args = append(args, claims.UserID)

			var dCashFloat, dBal int64
			if err := s.db.QueryRowContext(r.Context(), `
				SELECT drv.cash_float_amount, COALESCE(w.balance, 0)
				FROM drivers AS drv
				LEFT JOIN wallets AS w ON w.owner_type = 'DRIVER' AND w.owner_id = drv.id
				WHERE drv.user_id = ? LIMIT 1
			`, claims.UserID).Scan(&dCashFloat, &dBal); err == nil {
				driverInfoLoaded = true
				driverWalletBalance = dBal
				query += ` AND o.talangan_est_amount <= ?`
				args = append(args, dCashFloat)
				negLimit := s.getInt64Setting(r.Context(), "driver_negative_balance_limit", s.negativeBalanceLimit)
				driverNegLimit = negLimit
				if dBal <= -negLimit {
					driverCashBlocked = true
					query += ` AND o.payment_method <> 'CASH'`
				}
			}
		}
	}
	callerRole := strings.ToUpper(strings.TrimSpace(claims.Role))
	if storeID != "" || driverID != "" || availableOnly || callerRole == "STORE" || callerRole == "DRIVER" {
		query += ` AND NOT (o.payment_method IN ('QRIS', 'BANK_TRANSFER') AND o.payment_status <> 'PAID' AND o.status = 'CREATED')`
	}
	if availableOnly {
		query += ` ORDER BY COALESCE(o.searching_started_at, o.created_at) ASC LIMIT 100`
	} else {
		query += ` ORDER BY o.created_at DESC LIMIT 100`
	}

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
			id, code, sType, cID, cName, cPhone, dID, dName, dUID, dPlate, stID, stName, stAddr, vType, st, pMethod, pStat string
			pAddr, dAddr, cancelReason                                                                                     string
			pLat, pLng, dLat, dLng, distKm                                                                                 float64
			durMin, reBroadcastCount, driverScore, storeScore                                                              int
			delFee, itSub, talEst, talAct, parkFee, disc, commDrv, commSt, totalPay                                        int64
			offerExp, searchStart, lastBroadcast                                                                           sql.NullTime
			createdAt                                                                                                      time.Time
		)
		if err := rows.Scan(
			&id, &code, &sType, &cID, &cName, &cPhone, &dID, &dName, &dUID, &dPlate, &stID, &stName, &stAddr, &vType, &st, &pMethod, &pStat,
			&pAddr, &pLat, &pLng, &dAddr, &dLat, &dLng, &distKm, &durMin, &delFee, &itSub,
			&talEst, &talAct, &parkFee, &disc, &commDrv, &commSt, &totalPay,
			&cancelReason, &offerExp, &searchStart, &lastBroadcast, &reBroadcastCount, &createdAt, &driverScore, &storeScore,
		); err != nil {
			continue
		}
		var offerExpStr, searchStartStr, lastBroadcastStr any
		if offerExp.Valid {
			offerExpStr = offerExp.Time.Format(time.RFC3339)
		}
		if searchStart.Valid {
			searchStartStr = searchStart.Time.Format(time.RFC3339)
		}
		if lastBroadcast.Valid {
			lastBroadcastStr = lastBroadcast.Time.Format(time.RFC3339)
		}
		orderIDs = append(orderIDs, id)
		list = append(list, map[string]any{
			"id":                         id,
			"order_code":                 code,
			"rating_driver_score":        driverScore,
			"rating_store_score":         storeScore,
			"service_type":               sType,
			"customer_id":                cID,
			"customer_name":              cName,
			"customer_phone":             cPhone,
			"driver_id":                  dID,
			"driver_name":                dName,
			"driver_user_id":             dUID,
			"driver_vehicle_plate":       dPlate,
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
			"delivery_fee":               delFee,
			"items_subtotal":             itSub,
			"talangan_est_amount":        talEst,
			"talangan_actual_amount":     talAct,
			"parking_fee":                parkFee,
			"discount_amount":            disc,
			"platform_commission_driver": commDrv,
			"platform_commission_store":  commSt,
			"total_customer_pay":         totalPay,
			"cancel_reason":              cancelReason,
			"offer_expires_at":           offerExpStr,
			"searching_started_at":       searchStartStr,
			"last_broadcast_at":          lastBroadcastStr,
			"re_broadcast_count":         reBroadcastCount,
			"created_at":                 createdAt.Format(time.RFC3339),
		})
	}
	rows.Close()
	if callerRole == "STORE" && storeID != "" && storeID != "__none__" {
		s.attachStoreDriverLocations(r.Context(), storeID, list)
	}
	itemsByOrder := s.fetchOrderItemsMap(r.Context(), orderIDs)
	stopsByOrder := s.fetchOrderStopsMap(r.Context(), orderIDs)
	for _, ord := range list {
		oid, _ := ord["id"].(string)
		items := itemsByOrder[oid]
		if items == nil {
			items = []map[string]any{}
		}
		stops := stopsByOrder[oid]
		if stops == nil {
			stops = []map[string]any{}
		}
		ord["pickup_stops"] = stops
		if strings.EqualFold(claims.Role, "STORE") {
			for _, stop := range stops {
				if stop["store_id"] == storeID {
					ord["store_discount"] = stop["store_discount"]
					break
				}
			}
		}
		if strings.EqualFold(claims.Role, "STORE") && storeID != "" && len(stops) > 1 {
			// For multi-store orders, only show items belonging to this store and its own subtotal.
			var ownItems []map[string]any
			var ownSubtotal int64
			for _, it := range items {
				itStore, _ := it["store_id"].(string)
				if itStore == storeID || (itStore == "" && ord["store_id"] == storeID) {
					ownItems = append(ownItems, it)
					if sub, ok := it["subtotal"].(int64); ok {
						ownSubtotal += sub
					}
				}
			}
			if ownItems == nil {
				ownItems = []map[string]any{}
			}
			ord["items"] = ownItems
			if ownSubtotal > 0 {
				ord["store_items_subtotal"] = ownSubtotal
			}
		} else {
			ord["items"] = items
		}
	}
	if list == nil {
		list = []map[string]any{}
	}
	resp := map[string]any{"orders": list}
	if availableOnly && driverInfoLoaded {
		resp["cash_blocked"] = driverCashBlocked
		resp["wallet_balance"] = driverWalletBalance
		resp["negative_balance_limit"] = driverNegLimit
	}
	writeJSON(w, http.StatusOK, resp)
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
		SELECT id, order_id, COALESCE(menu_id, ''), COALESCE(store_id, ''), item_name, unit_price, qty, subtotal, COALESCE(notes, '')
		FROM order_items
		WHERE order_id IN (`+strings.Join(placeholders, ",")+`)
	`, args...)
	if err != nil {
		return out
	}
	defer rows.Close()
	for rows.Next() {
		var (
			id, oID, mID, sID, name, notes string
			unitPrice, subtotal            int64
			qty                            int
		)
		if rows.Scan(&id, &oID, &mID, &sID, &name, &unitPrice, &qty, &subtotal, &notes) == nil {
			out[oID] = append(out[oID], map[string]any{
				"id":         id,
				"menu_id":    mID,
				"store_id":   sID,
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

func (s *Server) fetchOrderStopsMap(ctx context.Context, orderIDs []string) map[string][]map[string]any {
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
		SELECT st.order_id, st.store_id, st.stop_order, st.store_name, st.address, st.lat, st.lng, st.subtotal, st.commission, st.net_earning, st.status, COALESCE(v.amount,0)
  FROM order_store_stops st LEFT JOIN order_vouchers v ON v.order_id=st.order_id AND v.store_id=st.store_id
  WHERE st.order_id IN (`+strings.Join(placeholders, ",")+`)
		ORDER BY stop_order ASC
	`, args...)
	if err != nil {
		return out
	}
	defer rows.Close()
	for rows.Next() {
		var (
			oID, sID, sName, addr, st     string
			stopOrder                     int
			lat, lng                      float64
			sub, comm, net, voucherAmount int64
		)
		if rows.Scan(&oID, &sID, &stopOrder, &sName, &addr, &lat, &lng, &sub, &comm, &net, &st, &voucherAmount) == nil {
			out[oID] = append(out[oID], map[string]any{
				"store_id":    sID,
				"stop_order":  stopOrder,
				"store_name":  sName,
				"address":     addr,
				"lat":         lat,
				"lng":         lng,
				"subtotal":    sub,
				"commission":  comm,
				"net_earning": net, "store_discount": voucherAmount,
				"status": st,
			})
		}
	}
	return out
}

func (s *Server) handleCreateOrder(w http.ResponseWriter, r *http.Request) {
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	var req createOrderRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	customerID := claims.UserID
	if strings.EqualFold(claims.Role, "ADMIN") && strings.TrimSpace(req.CustomerID) != "" {
		customerID = strings.TrimSpace(req.CustomerID)
	}
	if customerID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "customer_id is required"})
		return
	}

	serviceType, vehicleType := normalizeServiceAndVehicle(req.ServiceType, req.VehicleType)
	if len(req.VoucherIDs) > 0 && (len(req.Items) > 100 || len(req.VoucherIDs) > 3 || serviceType != "FLEX_FOOD") {
		writeJSON(w, 400, map[string]string{"error": "Hanya satu voucher per toko untuk maksimal tiga toko FlexFood"})
		return
	}
	payMethod := strings.ToUpper(strings.TrimSpace(req.PaymentMethod))
	switch payMethod {
	case "QRIS", "BANK_TRANSFER", "WALLET", "CASH":
	case "VA", "BANK", "TRANSFER_BANK":
		payMethod = "BANK_TRANSFER"
	case "DOMPET":
		payMethod = "WALLET"
	default:
		payMethod = "CASH"
	}

	if req.PickupLat == 0 {
		req.PickupLat = 5.2041
	}
	if req.PickupLng == 0 {
		req.PickupLng = 97.0638
	}
	if req.DropoffLat == 0 {
		req.DropoffLat = 5.2015
	}
	if req.DropoffLng == 0 {
		req.DropoffLng = 97.0619
	}
	if strings.TrimSpace(req.PickupAddress) == "" {
		req.PickupAddress = "Kampus Bukit Indah, Lhokseumawe"
	}
	if strings.TrimSpace(req.DropoffAddress) == "" {
		req.DropoffAddress = "Blang Pulo, Lhokseumawe"
	}

	distanceKm, durationMin := s.estimateOSRMDistance(r.Context(), req.PickupLat, req.PickupLng, req.DropoffLat, req.DropoffLng)
	rule, err := s.loadPricingRule(r.Context(), serviceType)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	appliedExtraStops := normalizedExtraStops(serviceType, req.ExtraStops)
	deliveryFee := calculateDeliveryFee(serviceType, distanceKm, rule, appliedExtraStops)
	type resolvedStoreStop struct {
		StoreID   string
		StoreName string
		Address   string
		Lat       float64
		Lng       float64
		DistKm    float64
		Subtotal  int64
	}
	storeSubtotals := map[string]int64{}
	var itemsSubtotal int64
	if len(req.Items) > 0 {
		for idx, it := range req.Items {
			qty := it.Qty
			if qty <= 0 {
				qty = 1
			}
			unitPrice := it.UnitPrice
			itemStoreID := ""
			if it.StoreID != nil {
				itemStoreID = strings.TrimSpace(*it.StoreID)
			}
			if serviceType == "FLEX_FOOD" && it.MenuID != nil && strings.TrimSpace(*it.MenuID) != "" {
				menuID := strings.TrimSpace(*it.MenuID)
				var (
					menuStoreID string
					menuName    string
					dbPrice     int64
					isAvail     int
					stock       int
				)
				if pErr := s.db.QueryRowContext(r.Context(), `
					SELECT store_id, name, price, is_available, stock FROM store_menus WHERE id = ? LIMIT 1
				`, menuID).Scan(&menuStoreID, &menuName, &dbPrice, &isAvail, &stock); pErr == nil {
					if isAvail == 0 || stock <= 0 || stock < qty {
						writeJSON(w, http.StatusConflict, map[string]any{
							"error": fmt.Sprintf("Menu \"%s\" sedang habis atau stok tidak mencukupi (tersisa %d).", menuName, stock),
							"code":  "OUT_OF_STOCK",
						})
						return
					}
					if dbPrice > unitPrice {
						unitPrice = dbPrice
						req.Items[idx].UnitPrice = dbPrice
					}
					if menuStoreID != "" {
						itemStoreID = menuStoreID
						sCopy := menuStoreID
						req.Items[idx].StoreID = &sCopy
					}
				}
			}
			if itemStoreID == "" && req.StoreID != nil {
				itemStoreID = strings.TrimSpace(*req.StoreID)
				if itemStoreID != "" {
					sCopy := itemStoreID
					req.Items[idx].StoreID = &sCopy
				}
			}
			if unitPrice > 0 {
				lineTotal := unitPrice * int64(qty)
				itemsSubtotal += lineTotal
				if serviceType == "FLEX_FOOD" && itemStoreID != "" {
					storeSubtotals[itemStoreID] += lineTotal
				}
			}
		}
	}
	if itemsSubtotal == 0 && serviceType != "FLEX_FOOD" {
		itemsSubtotal = req.ItemsSubtotal
	}
	if serviceType != "FLEX_FOOD" {
		storePctZero := 0.0
		rule.StoreCommissionPct = storePctZero
	}

	var orderedStops []resolvedStoreStop
	if serviceType == "FLEX_FOOD" {
		if len(storeSubtotals) == 0 && req.StoreID != nil && strings.TrimSpace(*req.StoreID) != "" {
			storeSubtotals[strings.TrimSpace(*req.StoreID)] = itemsSubtotal
		}
		if len(storeSubtotals) > 3 {
			writeJSON(w, http.StatusBadRequest, map[string]any{
				"error": "Maksimal 3 toko dalam satu pesanan.",
				"code":  "MAX_STORES_EXCEEDED",
			})
			return
		}
		for sid, sub := range storeSubtotals {
			var sName, sAddr string
			var sLat, sLng float64
			if sErr := s.db.QueryRowContext(r.Context(), `
				SELECT store_name, address, lat, lng FROM stores WHERE id = ? LIMIT 1
			`, sid).Scan(&sName, &sAddr, &sLat, &sLng); sErr == nil {
				dKm, _ := s.estimateOSRMDistance(r.Context(), sLat, sLng, req.DropoffLat, req.DropoffLng)
				orderedStops = append(orderedStops, resolvedStoreStop{
					StoreID:   sid,
					StoreName: sName,
					Address:   sAddr,
					Lat:       sLat,
					Lng:       sLng,
					DistKm:    dKm,
					Subtotal:  sub,
				})
			}
		}
		// Order stops farthest -> nearest from dropoff so driver collects along the route to customer.
		sort.Slice(orderedStops, func(i, j int) bool {
			return orderedStops[i].DistKm > orderedStops[j].DistKm
		})
		if len(orderedStops) > 0 {
			distanceKm = orderedStops[0].DistKm
			req.PickupAddress = orderedStops[0].Address
			req.PickupLat = orderedStops[0].Lat
			req.PickupLng = orderedStops[0].Lng
			if len(orderedStops) > 1 {
				var names []string
				for idx, st := range orderedStops {
					names = append(names, fmt.Sprintf("%d. %s", idx+1, st.StoreName))
				}
				req.PickupAddress = strings.Join(names, " → ")
			}
			firstStoreID := orderedStops[0].StoreID
			req.StoreID = &firstStoreID
		}
	}

	extraStoreCount := 0
	if serviceType == "FLEX_FOOD" && len(orderedStops) > 1 {
		extraStoreCount = len(orderedStops) - 1
		if extraStoreCount > 2 {
			extraStoreCount = 2
		}
		deliveryFee += int64(extraStoreCount) * 2000
	}

	grossAmount := deliveryFee + itemsSubtotal + req.TalanganEstAmount
	var storeCut int64
	var cuts map[string]int64
	if len(req.VoucherIDs) > 0 {
		subs, subErr := s.voucherSubtotals(r.Context(), req.Items)
		if subErr != nil || !maps.Equal(subs, storeSubtotals) {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
		cuts, storeCut, err = voucherCuts(r.Context(), s.db, req.VoucherIDs, subs, false)
		if err != nil {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
	}
	appCut := s.orderPromoDiscount(r.Context(), req.PromoCode, serviceType, grossAmount, itemsSubtotal, storeCut, storeSubtotals)
	discount := storeCut + appCut
	if !matchesVoucherQuote(req.ExpectedDiscount, len(req.VoucherIDs), req.PromoCode, storeCut, appCut) {
		writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
		return
	}
	totalCustomerPay := grossAmount - discount
	if totalCustomerPay < 0 {
		totalCustomerPay = 0
	}

	split := finance.CalculateCommission5Pct5Pct(deliveryFee, itemsSubtotal-storeCut, rule.DriverCommissionPct, rule.StoreCommissionPct)

	// Pre-payment gate: QRIS & BANK_TRANSFER orders stay CREATED (PENDING) until payg confirms payment.
	// CASH & WALLET orders dispatch immediately: FlexFood -> WAITING_STORE_CONFIRM; FlexRide/FlexSend -> SEARCHING_DRIVER.
	initialStatus := "SEARCHING_DRIVER"
	var offerExpiresAt any
	payStatus := "UNPAID"
	if isPrepaidGatewayMethod(payMethod) && totalCustomerPay > 0 {
		initialStatus = "CREATED"
		payStatus = "PENDING"
	} else {
		if payMethod == "WALLET" {
			payStatus = "PAID"
		}
		if serviceType == "FLEX_FOOD" {
			initialStatus = "WAITING_STORE_CONFIRM"
		} else {
			offerSec := s.getIntSetting(r.Context(), "driver_offer_seconds", s.offerSeconds)
			offerExpiresAt = time.Now().Add(time.Duration(offerSec) * time.Second)
		}
	}

	orderID := newUUIDv4()
	orderCode := fmt.Sprintf("ORD-%s", strings.ToUpper(orderID[:6]))

	var storeIDVal any = nil
	storeIDStr := ""
	if req.StoreID != nil && strings.TrimSpace(*req.StoreID) != "" {
		storeIDStr = strings.TrimSpace(*req.StoreID)
		storeIDVal = storeIDStr
	}

	// Idempotency check #1: explicit Idempotency-Key header or body field.
	idempKey := strings.TrimSpace(r.Header.Get("Idempotency-Key"))
	if idempKey == "" {
		idempKey = strings.TrimSpace(req.IdempotencyKey)
	}
	var idempVal any = nil
	if idempKey != "" {
		if len(idempKey) > 128 {
			idempKey = idempKey[:128]
		}
		idempVal = idempKey
		var existingID, existingCode, existingStatus string
		if eErr := s.db.QueryRowContext(r.Context(), `
			SELECT id, order_code, status FROM orders
			WHERE idempotency_key = ? AND customer_id = ?
			LIMIT 1
		`, idempKey, customerID).Scan(&existingID, &existingCode, &existingStatus); eErr == nil && existingID != "" {
			writeJSON(w, http.StatusOK, map[string]any{
				"id":         existingID,
				"order_code": existingCode,
				"status":     existingStatus,
				"idempotent": true,
				"total_pay":  totalCustomerPay,
			})
			return
		}
	}

	// Idempotency check #2: deduplicate identical checkout submitted within 15 seconds.
	var dupID, dupCode, dupStatus string
	if dErr := s.db.QueryRowContext(r.Context(), `
		SELECT id, order_code, status FROM orders
		WHERE customer_id = ?
		  AND service_type = ?
		  AND COALESCE(store_id, '') = ?
		  AND payment_method = ?
		  AND total_customer_pay = ?
          AND COALESCE(promo_code,'')=?
          AND COALESCE((SELECT GROUP_CONCAT(voucher_id ORDER BY voucher_id SEPARATOR ',') FROM order_vouchers WHERE order_id=orders.id),'')=?
          AND pickup_address = ?
		  AND dropoff_address = ?
		  AND status IN ('CREATED', 'WAITING_STORE_CONFIRM', 'SEARCHING_DRIVER')
		  AND created_at >= DATE_SUB(NOW(), INTERVAL 15 SECOND)
		ORDER BY created_at DESC
		LIMIT 1
	`, customerID, serviceType, storeIDStr, payMethod, totalCustomerPay, strings.ToUpper(strings.TrimSpace(req.PromoCode)), strings.Join(req.VoucherIDs, ","), req.PickupAddress, req.DropoffAddress).Scan(&dupID, &dupCode, &dupStatus); dErr == nil && dupID != "" {
		writeJSON(w, http.StatusOK, map[string]any{
			"id":         dupID,
			"order_code": dupCode,
			"status":     dupStatus,
			"idempotent": true,
			"total_pay":  totalCustomerPay,
		})
		return
	}

	var searchingStartedAt, lastBroadcastAt any
	if initialStatus == "SEARCHING_DRIVER" {
		now := time.Now()
		searchingStartedAt = now
		lastBroadcastAt = now
	}

	var opts *sql.TxOptions
	if len(req.VoucherIDs) > 0 {
		opts = &sql.TxOptions{Isolation: sql.LevelReadCommitted}
	}
	tx, err := s.db.BeginTx(r.Context(), opts)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()
	if len(req.VoucherIDs) > 0 {
		lockedCuts, amount, e := voucherCuts(r.Context(), tx, req.VoucherIDs, storeSubtotals, true)
		if e != nil || amount != storeCut {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
		if !maps.Equal(lockedCuts, cuts) {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
	}

<<<<<<< HEAD
	if serviceType == "FLEX_FOOD" && appCut > 0 {
		// Reserve limited app promotions in the same transaction as the store budget.
		result, e := tx.ExecContext(r.Context(), `UPDATE promotions SET used_count=used_count+1
 WHERE code=? AND is_active=1 AND start_at<=NOW() AND (end_at IS NULL OR end_at>=NOW())
 AND (quota=0 OR used_count<quota)`, strings.ToUpper(strings.TrimSpace(req.PromoCode)))
		if e != nil {
			writeJSON(w, 500, map[string]string{"error": "Gagal mencatat promo aplikasi"})
			return
		}
		if affected, e := result.RowsAffected(); e != nil || affected != 1 {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
	}
=======
	if payMethod == "WALLET" && totalCustomerPay > 0 {
		custWalletID, custBalBefore, wErr := s.getOrCreateWalletTx(r.Context(), tx, "CUSTOMER", customerID)
		if wErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "Gagal memeriksa saldo Dompet RideOn: " + wErr.Error()})
			return
		}
		if custBalBefore < totalCustomerPay {
			writeJSON(w, http.StatusPaymentRequired, map[string]any{
				"error":   fmt.Sprintf("Saldo Dompet RideOn tidak mencukupi (Saldo: Rp %d, Tagihan: Rp %d). Silakan top up terlebih dahulu.", custBalBefore, totalCustomerPay),
				"code":    "INSUFFICIENT_WALLET_BALANCE",
				"balance": custBalBefore,
				"needed":  totalCustomerPay,
			})
			return
		}
		custBalAfter := custBalBefore - totalCustomerPay
		if _, uErr := tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, custBalAfter, custWalletID); uErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "Gagal memotong saldo Dompet RideOn: " + uErr.Error()})
			return
		}
		if _, tErr := tx.ExecContext(r.Context(), `
			INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description, actor_user_id)
			VALUES (?, ?, 'ORDER_PAYMENT', ?, ?, ?, 'ORDER', ?, ?, ?)
		`, newUUIDv4(), custWalletID, -totalCustomerPay, custBalBefore, custBalAfter, orderID, fmt.Sprintf("Pembayaran Pesanan %s via Dompet RideOn", orderCode), customerID); tErr != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "Gagal mencatat transaksi Dompet RideOn: " + tErr.Error()})
			return
		}
	}

>>>>>>> origin/main
	_, err = tx.ExecContext(r.Context(), `
  INSERT INTO orders (
			id, order_code, idempotency_key, service_type, customer_id, store_id, vehicle_type,
			status, payment_method, payment_status,
			pickup_address, pickup_lat, pickup_lng, dropoff_address, dropoff_lat, dropoff_lng,
			distance_km, duration_min, delivery_fee, items_subtotal,
			talangan_est_amount, discount_amount,
			platform_commission_driver, platform_commission_store, total_customer_pay,
			notes, promo_code, offer_expires_at, searching_started_at, last_broadcast_at
		) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`,
		orderID, orderCode, idempVal, serviceType, customerID, storeIDVal, vehicleType,
		initialStatus, payMethod, payStatus,
		req.PickupAddress, req.PickupLat, req.PickupLng, req.DropoffAddress, req.DropoffLat, req.DropoffLng,
		distanceKm, durationMin, deliveryFee, itemsSubtotal,
		req.TalanganEstAmount, discount,
		split.DriverCommission, split.StoreCommission, totalCustomerPay,
		req.Notes, strings.ToUpper(strings.TrimSpace(req.PromoCode)), offerExpiresAt, searchingStartedAt, lastBroadcastAt,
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
		var mVal, itemStoreVal any = nil, storeIDVal
		if it.StoreID != nil && strings.TrimSpace(*it.StoreID) != "" {
			itemStoreVal = strings.TrimSpace(*it.StoreID)
		}
		if it.MenuID != nil && strings.TrimSpace(*it.MenuID) != "" {
			menuID := strings.TrimSpace(*it.MenuID)
			mVal = menuID
			if serviceType == "FLEX_FOOD" {
				res, decErr := tx.ExecContext(r.Context(), `
					UPDATE store_menus SET stock = stock - ?
					WHERE id = ? AND is_available = 1 AND stock >= ?
				`, qty, menuID, qty)
				if decErr != nil {
					writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to update menu stock: " + decErr.Error()})
					return
				}
				if aff, _ := res.RowsAffected(); aff == 0 {
					writeJSON(w, http.StatusConflict, map[string]any{
						"error": fmt.Sprintf("Menu \"%s\" sedang habis atau stok tidak mencukupi.", it.ItemName),
						"code":  "OUT_OF_STOCK",
					})
					return
				}
			}
		}
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO order_items (id, order_id, menu_id, store_id, item_name, unit_price, qty, subtotal, notes)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
		`, newUUIDv4(), orderID, mVal, itemStoreVal, it.ItemName, it.UnitPrice, qty, it.UnitPrice*int64(qty), it.Notes)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": "failed to insert order item: " + err.Error()})
			return
		}
	}
	for _, id := range req.VoucherIDs {
		var sid string
		if tx.QueryRowContext(r.Context(), "SELECT store_id FROM store_vouchers WHERE id=?", id).Scan(&sid) != nil {
			writeJSON(w, 409, map[string]string{"error": voucherChanged.Error()})
			return
		}
		if _, err = tx.ExecContext(r.Context(), "INSERT INTO order_vouchers(order_id,store_id,voucher_id,amount) VALUES(?,?,?,?)", orderID, sid, id, cuts[sid]); err != nil {
			writeJSON(w, 500, map[string]string{"error": "Gagal mencatat potongan toko"})
			return
		}
	}
	for idx, st := range orderedStops {
		_, err = tx.ExecContext(r.Context(), `
			INSERT INTO order_store_stops (id, order_id, store_id, stop_order, store_name, address, lat, lng, subtotal, status)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'WAITING_CONFIRM')
		`, newUUIDv4(), orderID, st.StoreID, idx+1, st.StoreName, st.Address, st.Lat, st.Lng, st.Subtotal)
		if err != nil {
			writeJSON(w, 500, map[string]string{"error": "Gagal menyimpan rincian toko"})
			return
		}
	}

	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	// Eligible candidate drivers are only broadcast immediately when the order is ready for dispatch.
	eligibleDrivers := []string{}
	if initialStatus == "SEARCHING_DRIVER" {
		eligibleDrivers = s.findEligibleDriversForOrder(
			r.Context(), orderCode, serviceType, vehicleType, payMethod, req.TalanganEstAmount,
			customerID, req.PickupLat, req.PickupLng,
		)
	}

	resp := map[string]any{
		"id":                  orderID,
		"order_code":          orderCode,
		"service_type":        serviceType,
		"vehicle_type":        vehicleType,
		"status":              initialStatus,
		"payment_method":      payMethod,
		"payment_status":      payStatus,
		"distance_km":         distanceKm,
		"duration_min":        durationMin,
		"base_distance_km":    rule.BaseDistanceKm,
		"extra_stops":         appliedExtraStops,
		"extra_stop_fee":      rule.ExtraStopFee,
		"app_fee":             rule.PlatformFeeFixed,
		"delivery_fee":        deliveryFee,
		"items_subtotal":      itemsSubtotal,
		"talangan_est_amount": req.TalanganEstAmount,
		"discount_amount":     discount,
		"store_discounts":     cuts, "app_discount": appCut, "promo_applied": appCut > 0,
		"platform_commission_driver": split.DriverCommission,
		"platform_commission_store":  split.StoreCommission,
		"total_customer_pay":         totalCustomerPay,
		"eligible_driver_ids":        eligibleDrivers,
	}

	if isPrepaidGatewayMethod(payMethod) && totalCustomerPay > 0 {
		if qrisData, qErr := s.callPayGGenerateWithChannelAndBank(r.Context(), orderID, customerID, totalCustomerPay, payMethod, req.BankCode); qErr == nil {
			resp["qris"] = qrisData
		}
		s.pingOrderRTDBAsync(orderID, initialStatus, "", req.PickupAddress, req.DropoffAddress, totalCustomerPay, nil)
	} else {
		s.pingOrderRTDBAsync(orderID, initialStatus, "", req.PickupAddress, req.DropoffAddress, totalCustomerPay, eligibleDrivers)
		if initialStatus == "WAITING_STORE_CONFIRM" && req.StoreID != nil && strings.TrimSpace(*req.StoreID) != "" {
			s.notifyStoreNewOrderAsync(r.Context(), strings.TrimSpace(*req.StoreID), orderCode, totalCustomerPay)
		} else if initialStatus == "SEARCHING_DRIVER" && len(eligibleDrivers) > 0 {
			s.notifyDriversOfferAsync(r.Context(), eligibleDrivers, orderCode, req.PickupAddress, totalCustomerPay)
		}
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
		WHERE u.status = 'ACTIVE'
		  AND d.is_online = 1
		  AND d.vehicle_type = ?
		  AND NOT EXISTS (
		    SELECT 1 FROM orders ao
		    WHERE ao.driver_id = d.id
		      AND ao.status IN ('DRIVER_ASSIGNED', 'DRIVER_AT_PICKUP', 'IN_TRANSIT', 'DELIVERED')
		  )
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

func (s *Server) handlePayOrderWithWallet(w http.ResponseWriter, r *http.Request, orderID string, claims *auth.Claims) {
	var body struct {
		Amount int64 `json:"amount"`
	}
	_ = json.NewDecoder(r.Body).Decode(&body)

	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	var orderCode, customerID, curStatus, payStatus string
	var totalPay int64
	err = tx.QueryRowContext(r.Context(), `
		SELECT order_code, customer_id, status, payment_status, total_customer_pay
		FROM orders WHERE id = ? FOR UPDATE
	`, orderID).Scan(&orderCode, &customerID, &curStatus, &payStatus, &totalPay)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if !strings.EqualFold(claims.Role, "ADMIN") && customerID != claims.UserID {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return
	}
	if strings.EqualFold(payStatus, "PAID") {
		_ = tx.Commit()
		writeJSON(w, http.StatusOK, map[string]any{"status": "PAID", "payment_method": "WALLET", "idempotent": true})
		return
	}
	chargeAmt := totalPay
	if body.Amount > chargeAmt {
		chargeAmt = body.Amount
	}
	if chargeAmt <= 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Nominal pembayaran tidak valid"})
		return
	}

	custWalletID, custBalBefore, wErr := s.getOrCreateWalletTx(r.Context(), tx, "CUSTOMER", customerID)
	if wErr != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": wErr.Error()})
		return
	}
	if custBalBefore < chargeAmt {
		writeJSON(w, http.StatusPaymentRequired, map[string]any{
			"error":   fmt.Sprintf("Saldo Dompet RideOn tidak mencukupi (Saldo: Rp %d, Tagihan: Rp %d). Silakan top up terlebih dahulu.", custBalBefore, chargeAmt),
			"code":    "INSUFFICIENT_WALLET_BALANCE",
			"balance": custBalBefore,
			"needed":  chargeAmt,
		})
		return
	}
	custBalAfter := custBalBefore - chargeAmt
	if _, err := tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, custBalAfter, custWalletID); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if _, err := tx.ExecContext(r.Context(), `
		INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description, actor_user_id)
		VALUES (?, ?, 'ORDER_PAYMENT', ?, ?, ?, 'ORDER', ?, ?, ?)
	`, newUUIDv4(), custWalletID, -chargeAmt, custBalBefore, custBalAfter, orderID, fmt.Sprintf("Pembayaran Pesanan %s via Dompet RideOn", orderCode), customerID); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if _, err := tx.ExecContext(r.Context(), `UPDATE orders SET payment_method = 'WALLET', payment_status = 'PAID', total_customer_pay = ? WHERE id = ?`, chargeAmt, orderID); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if s.firebase != nil {
		go func(oID, st string) {
			fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{"status": st, "payment_status": "PAID", "payment_method": "WALLET"})
		}(orderID, curStatus)
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"order_id":       orderID,
		"payment_method": "WALLET",
		"payment_status": "PAID",
		"amount":         chargeAmt,
		"balance_after":  custBalAfter,
	})
}

func (s *Server) callPayGGenerate(ctx context.Context, orderID, userID string, amount int64) (map[string]any, error) {
	return s.callPayGGenerateWithChannel(ctx, orderID, userID, amount, "")
}

func (s *Server) callPayGGenerateWithChannel(ctx context.Context, orderID, userID string, amount int64, channel string) (map[string]any, error) {
	return s.callPayGGenerateWithChannelAndBank(ctx, orderID, userID, amount, channel, "")
}

func (s *Server) callPayGGenerateWithChannelAndBank(ctx context.Context, orderID, userID string, amount int64, channel, bankCode string) (map[string]any, error) {
	bodyMap := map[string]any{
		"purpose":  "ORDER_PAYMENT",
		"channel":  channel,
		"order_id": orderID,
		"user_id":  userID,
		"amount":   amount,
	}
	if strings.TrimSpace(bankCode) != "" {
		bodyMap["bank_code"] = strings.TrimSpace(bankCode)
	}
	payload, _ := json.Marshal(bodyMap)
	client := &http.Client{Timeout: 12 * time.Second}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, s.paygBaseURL+"/pay/qris/generate", bytes.NewReader(payload))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	if s.paygWebhookSecret != "" {
		req.Header.Set("X-PayG-Secret", s.paygWebhookSecret)
	}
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
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	trimmed := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/orders/"), "/")
	parts := strings.Split(trimmed, "/")
	if len(parts) == 0 || parts[0] == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "order id is required"})
		return
	}
	orderID := parts[0]

	if len(parts) == 3 && parts[1] == "attachments" && r.Method == http.MethodGet {
		s.serveChatAttachment(w, r, orderID, parts[2], claims)
		return
	}
	if len(parts) == 1 && r.Method == http.MethodGet {
		participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
		if pErr != nil {
			writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
			return
		}
		if !participants.allowsUser(claims.UserID, claims.Role) {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
			return
		}
		pin := ""
		if claims.UserID == participants.DriverUserID && strings.EqualFold(claims.Role, "DRIVER") && participants.ServiceType == "FLEX_FOOD" {
			pin = s.foodPickupPIN(orderID, participants.DriverUserID)
		}
		s.handleGetOrderDetail(w, r, orderID, pin)
		return
	}
	if len(parts) == 2 {
		if parts[1] == "messages" {
			if r.Method == http.MethodGet {
				s.handleGetOrderMessages(w, r, orderID)
				return
			}
			if r.Method == http.MethodPost {
				s.handlePostOrderMessage(w, r, orderID)
				return
			}
		}
		if parts[1] == "status" && (r.Method == http.MethodPost || r.Method == http.MethodPatch) {
			participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
			if pErr != nil {
				writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
				return
			}
			if !participants.allowsUser(claims.UserID, claims.Role) {
				writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
				return
			}
			s.handleUpdateOrderStatus(w, r, orderID, claims, participants)
			return
		}
		if r.Method == http.MethodPost {
			switch parts[1] {
			case "pay-wallet":
				s.handlePayOrderWithWallet(w, r, orderID, claims)
				return
			case "store-confirm", "accept-store":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !strings.EqualFold(claims.Role, "ADMIN") && !participants.hasStoreUser(claims.UserID) {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				s.handleStoreConfirmOrder(w, r, orderID)
			case "store-reject":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !strings.EqualFold(claims.Role, "ADMIN") && !participants.hasStoreUser(claims.UserID) {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				s.handleStoreRejectOrder(w, r, orderID)
			case "rebroadcast", "retry-search", "search-courier":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !strings.EqualFold(claims.Role, "ADMIN") &&
					!participants.hasStoreUser(claims.UserID) &&
					claims.UserID != participants.CustomerUserID {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				s.handleRebroadcastOrder(w, r, orderID)
			case "store-cancel", "cancel":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !strings.EqualFold(claims.Role, "ADMIN") &&
					!participants.hasStoreUser(claims.UserID) &&
					claims.UserID != participants.CustomerUserID {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				var body struct {
					Reason string `json:"reason"`
				}
				_ = json.NewDecoder(r.Body).Decode(&body)
				reason := strings.TrimSpace(body.Reason)
				if reason == "" {
					if participants.hasStoreUser(claims.UserID) {
						reason = "Pesanan dibatalkan oleh toko (belum ada kurir yang mengambil)"
					} else {
						reason = "Pesanan dibatalkan"
					}
				}
				allowed := []string{"CREATED", "WAITING_STORE_CONFIRM", "STORE_PREPARING", "SEARCHING_DRIVER"}
				if strings.EqualFold(claims.Role, "ADMIN") {
					allowed = []string{"CREATED", "WAITING_STORE_CONFIRM", "STORE_PREPARING", "SEARCHING_DRIVER", "DRIVER_ASSIGNED", "DRIVER_AT_PICKUP", "IN_TRANSIT", "DELIVERED"}
				}
				res, stCode, cErr := s.cancelAndRefundOrderTx(r.Context(), orderID, reason, claims.UserID, claims.Role, claims.Name, allowed)
				if cErr != nil {
					writeJSON(w, stCode, map[string]any{"error": cErr.Error()})
					return
				}
				writeJSON(w, http.StatusOK, map[string]any{
					"ok":             true,
					"id":             res.OrderID,
					"order_code":     res.OrderCode,
					"status":         "CANCELLED",
					"payment_status": res.PaymentStatus,
					"refunded":       res.Refunded,
					"refund_amount":  res.RefundAmount,
					"cancel_reason":  reason,
				})
			case "accept-driver", "driver-accept":
				if !strings.EqualFold(claims.Role, "ADMIN") && !strings.EqualFold(claims.Role, "DRIVER") {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				s.handleAcceptDriverOrder(w, r, orderID)
			case "driver-reject":
				if !strings.EqualFold(claims.Role, "ADMIN") && !strings.EqualFold(claims.Role, "DRIVER") {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				s.handleRejectDriverOrder(w, r, orderID)
			case "flexsend-receipt":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !strings.EqualFold(claims.Role, "ADMIN") && claims.UserID != participants.DriverUserID {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				s.handleFlexSendReceipt(w, r, orderID)
			case "complete":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !strings.EqualFold(claims.Role, "ADMIN") &&
					claims.UserID != participants.DriverUserID &&
					claims.UserID != participants.CustomerUserID {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: hanya driver, customer terkait, atau admin yang dapat menyelesaikan order"})
					return
				}
				s.handleCompleteOrder(w, r, orderID)
			case "rating":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !strings.EqualFold(claims.Role, "ADMIN") && claims.UserID != participants.CustomerUserID {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				s.handleOrderRating(w, r, orderID)
			case "call-ring":
				participants, statusCode, pErr := s.resolveOrderParticipants(r.Context(), orderID)
				if pErr != nil {
					writeJSON(w, statusCode, map[string]any{"error": pErr.Error()})
					return
				}
				if !participants.allowsUser(claims.UserID, claims.Role) {
					writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
					return
				}
				var body struct {
					Action     string `json:"action"` // RING | END
					TargetRole string `json:"target_role"`
				}
				_ = json.NewDecoder(r.Body).Decode(&body)
				action := strings.ToUpper(strings.TrimSpace(body.Action))
				if action == "" {
					action = "RING"
				}
				targetRole := strings.ToUpper(strings.TrimSpace(body.TargetRole))
				var targetUserID string
				callerRole := strings.ToUpper(strings.TrimSpace(claims.Role))
				switch {
				case claims.UserID == participants.CustomerUserID:
					callerRole = "CUSTOMER"
					if targetRole == "STORE" && participants.StoreUserID != "" {
						targetUserID = participants.StoreUserID
					} else {
						targetUserID = participants.DriverUserID
					}
				case participants.hasStoreUser(claims.UserID) || callerRole == "STORE" || callerRole == "MERCHANT":
					callerRole = "STORE"
					if targetRole == "CUSTOMER" && participants.CustomerUserID != "" {
						targetUserID = participants.CustomerUserID
					} else {
						targetUserID = participants.DriverUserID
					}
				default:
					callerRole = "DRIVER"
					if targetRole == "STORE" && participants.StoreUserID != "" {
						targetUserID = participants.StoreUserID
					} else {
						targetUserID = participants.CustomerUserID
					}
				}
				var callerName string
				if callerRole == "STORE" {
					_ = s.db.QueryRowContext(r.Context(), `SELECT COALESCE(store_name, '') FROM stores WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&callerName)
				}
				if strings.TrimSpace(callerName) == "" {
					_ = s.db.QueryRowContext(r.Context(), `SELECT COALESCE(name, '') FROM users WHERE id = ? LIMIT 1`, claims.UserID).Scan(&callerName)
				}
				if strings.TrimSpace(callerName) == "" {
					switch callerRole {
					case "DRIVER":
						callerName = "Mitra Driver RideOn"
					case "STORE":
						callerName = "Mitra Toko RideOn"
					default:
						callerName = "Pelanggan RideOn"
					}
				}
				if targetUserID != "" && s.firebase != nil {
					go func(uid, oid, cID, cName, cRole, act string) {
						ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
						defer cancel()
						var tok sql.NullString
						_ = s.db.QueryRowContext(ctx, `SELECT fcm_token FROM users WHERE id = ? LIMIT 1`, uid).Scan(&tok)
						if tok.Valid && strings.TrimSpace(tok.String) != "" {
							_ = s.firebase.SendFCMDataHighPriority(ctx, strings.TrimSpace(tok.String), map[string]string{
								"type":        "INCOMING_CALL",
								"action":      act,
								"order_id":    oid,
								"room_id":     oid,
								"caller_id":   cID,
								"caller_name": cName,
								"caller_role": cRole,
							})
						}
					}(targetUserID, orderID, claims.UserID, callerName, callerRole, action)
				}
				writeJSON(w, http.StatusOK, map[string]any{
					"ok":             true,
					"action":         action,
					"caller_role":    callerRole,
					"target_user_id": targetUserID,
				})
			default:
				writeJSON(w, http.StatusNotFound, map[string]any{"error": "Unknown order action"})
			}
			return
		}
	}
	writeJSON(w, http.StatusNotFound, map[string]any{"error": "Endpoint not found"})
}

func (s *Server) handleGetOrderDetail(w http.ResponseWriter, r *http.Request, orderID, pickupPIN string) {
	var (
		id, code, sType, cID, cName, cPhone, dID, dName, dPhone, dAvatar, dPlate, dBrand string
		stID, stName, vType, st, pMethod, pStat                                          string
		pAddr, dAddr, rPhoto, pPhoto, notes, cancelReason                                string
		pLat, pLng, dLat, dLng, distKm, dRating                                          float64
		durMin, reBroadcastCount, driverScore, storeScore                                int
		delFee, itSub, talEst, talAct, parkFee, disc, cDrv, cSt, tot                     int64
		searchStart, lastBroadcast                                                       sql.NullTime
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT o.id, o.order_code, o.service_type, o.customer_id, COALESCE(u.name, ''), COALESCE(u.phone, ''),
		       COALESCE(o.driver_id, ''), COALESCE(du.name, ''), COALESCE(du.phone, ''), COALESCE(du.avatar_url, ''),
		       COALESCE(d.vehicle_plate, ''), COALESCE(d.vehicle_brand, ''), COALESCE(d.rating_avg, 5.0),
		       COALESCE(o.store_id, ''), COALESCE(st.store_name, ''),
		       o.vehicle_type, o.status, o.payment_method, o.payment_status,
		       o.pickup_address, o.pickup_lat, o.pickup_lng, o.dropoff_address, o.dropoff_lat, o.dropoff_lng,
		       o.distance_km, o.duration_min, o.delivery_fee, o.items_subtotal,
		       o.talangan_est_amount, o.talangan_actual_amount, o.parking_fee, o.discount_amount,
		       o.platform_commission_driver, o.platform_commission_store, o.total_customer_pay,
		       COALESCE(o.receipt_photo_url, ''), COALESCE(o.parking_photo_url, ''), COALESCE(o.notes, ''),
		       COALESCE(o.cancel_reason, ''), o.searching_started_at, o.last_broadcast_at, COALESCE(o.re_broadcast_count, 0),
		       COALESCE(rt.driver_score, 0), COALESCE(rt.store_score, 0)
		FROM orders o
		LEFT JOIN ratings rt ON rt.order_id = o.id
		LEFT JOIN users u ON u.id = o.customer_id
		LEFT JOIN drivers d ON d.id = o.driver_id
		LEFT JOIN users du ON du.id = d.user_id
		LEFT JOIN stores st ON st.id = o.store_id
		WHERE o.id = ?
	`, orderID).Scan(
		&id, &code, &sType, &cID, &cName, &cPhone,
		&dID, &dName, &dPhone, &dAvatar, &dPlate, &dBrand, &dRating,
		&stID, &stName, &vType, &st, &pMethod, &pStat,
		&pAddr, &pLat, &pLng, &dAddr, &dLat, &dLng, &distKm, &durMin, &delFee, &itSub,
		&talEst, &talAct, &parkFee, &disc, &cDrv, &cSt, &tot, &rPhoto, &pPhoto, &notes,
		&cancelReason, &searchStart, &lastBroadcast, &reBroadcastCount, &driverScore, &storeScore,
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
	var searchStartStr, lastBroadcastStr any
	if searchStart.Valid {
		searchStartStr = searchStart.Time.Format(time.RFC3339)
	}
	if lastBroadcast.Valid {
		lastBroadcastStr = lastBroadcast.Time.Format(time.RFC3339)
	}

	if st != "DRIVER_ASSIGNED" && st != "DRIVER_AT_PICKUP" {
		pickupPIN = ""
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, map[string]any{
		"order": map[string]any{
			"pickup_pin":                 pickupPIN,
			"id":                         id,
			"order_code":                 code,
			"rating_driver_score":        driverScore,
			"rating_store_score":         storeScore,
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
			"delivery_fee":               delFee,
			"items_subtotal":             itSub,
			"talangan_est_amount":        talEst,
			"talangan_actual_amount":     talAct,
			"parking_fee":                parkFee,
			"discount_amount":            disc,
			"platform_commission_driver": cDrv,
			"platform_commission_store":  cSt,
			"total_customer_pay":         tot,
			"receipt_photo_url":          rPhoto,
			"parking_photo_url":          pPhoto,
			"notes":                      notes,
			"cancel_reason":              cancelReason,
			"searching_started_at":       searchStartStr,
			"last_broadcast_at":          lastBroadcastStr,
			"re_broadcast_count":         reBroadcastCount,
			"items":                      items,
		},
	})
}

func (s *Server) handleStoreConfirmOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	offerSec := s.getIntSetting(r.Context(), "driver_offer_seconds", s.offerSeconds)
	offerExpiresAt := time.Now().Add(time.Duration(offerSec) * time.Second)

	res, err := s.db.ExecContext(r.Context(), `
		UPDATE orders
		SET status = 'SEARCHING_DRIVER',
		    offer_expires_at = ?,
		    searching_started_at = COALESCE(searching_started_at, NOW()),
		    last_broadcast_at = NOW()
		WHERE id = ? AND status IN ('CREATED', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING')
		  AND NOT (payment_method IN ('QRIS', 'BANK_TRANSFER') AND payment_status <> 'PAID')
	`, offerExpiresAt, orderID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	affected, _ := res.RowsAffected()
	if affected == 0 {
		writeJSON(w, http.StatusConflict, map[string]any{"error": "Order tidak dalam status menunggu konfirmasi toko"})
		return
	}
	eligibleDrivers, _, _ := s.broadcastOrderToDrivers(r.Context(), orderID, false, true)
	writeJSON(w, http.StatusOK, map[string]any{
		"id":                     orderID,
		"status":                 "SEARCHING_DRIVER",
		"offer_expires_at":       offerExpiresAt.Format(time.RFC3339),
		"eligible_driver_ids":    eligibleDrivers,
		"eligible_drivers_count": len(eligibleDrivers),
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
	claims, _ := s.extractClaims(r)
	actorID, actorRole, actorName := "", "STORE", "Mitra Toko"
	if claims != nil {
		actorID, actorRole, actorName = claims.UserID, claims.Role, claims.Name
	}
	res, statusCode, err := s.cancelAndRefundOrderTx(
		r.Context(),
		orderID,
		body.Reason,
		actorID,
		actorRole,
		actorName,
		[]string{"CREATED", "WAITING_STORE_CONFIRM", "STORE_PREPARING", "SEARCHING_DRIVER"},
	)
	if err != nil {
		writeJSON(w, statusCode, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"id":              orderID,
		"status":          "CANCELLED",
		"payment_status":  res.PaymentStatus,
		"refunded":        res.Refunded,
		"refund_amount":   res.RefundAmount,
		"refunded_amount": res.RefundAmount,
		"cancel_reason":   body.Reason,
	})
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

	var driverID string
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	if strings.EqualFold(claims.Role, "ADMIN") {
		driverID = strings.TrimSpace(body.DriverID)
		if driverID == "" && strings.TrimSpace(body.UserID) != "" {
			_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, strings.TrimSpace(body.UserID)).Scan(&driverID)
		}
	} else {
		_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&driverID)
	}
	if driverID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "driver_id is required"})
		return
	}

	var (
		orderCustomerID  string
		orderVehicleType string
		paymentMethod    string
		talanganEst      int64
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT customer_id, vehicle_type, payment_method, talangan_est_amount FROM orders WHERE id = ?
	`, orderID).Scan(&orderCustomerID, &orderVehicleType, &paymentMethod, &talanganEst)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	// Verify driver vehicle match, self-order guard, cash float, and negative balance tolerance
	var (
		driverUserID  string
		driverVehicle string
		cashFloat     int64
		walletBalance int64
	)
	err = s.db.QueryRowContext(r.Context(), `
		SELECT d.user_id, d.vehicle_type, d.cash_float_amount, COALESCE(w.balance, 0)
		FROM drivers d
		LEFT JOIN wallets w ON w.owner_type = 'DRIVER' AND w.owner_id = d.id
		WHERE d.id = ?
	`, driverID).Scan(&driverUserID, &driverVehicle, &cashFloat, &walletBalance)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Driver profile not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if orderCustomerID != "" && driverUserID == orderCustomerID {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Driver tidak dapat mengambil pesanan miliknya sendiri"})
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

	// Single-active-order guard: driver cannot accept another order while holding an unfinished one
	var activeOrderCount int
	if err := s.db.QueryRowContext(r.Context(), `
		SELECT COUNT(*) FROM orders
		WHERE driver_id = ?
		  AND status IN ('DRIVER_ASSIGNED', 'DRIVER_AT_PICKUP', 'IN_TRANSIT', 'DELIVERED')
	`, driverID).Scan(&activeOrderCount); err == nil && activeOrderCount > 0 {
		writeJSON(w, http.StatusConflict, map[string]any{
			"error": "Anda masih memiliki pesanan aktif yang belum selesai. Selesaikan pesanan saat ini terlebih dahulu.",
			"code":  "DRIVER_HAS_ACTIVE_ORDER",
		})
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
	var driverID string
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	if strings.EqualFold(claims.Role, "ADMIN") {
		driverID = strings.TrimSpace(body.DriverID)
	} else {
		_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&driverID)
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
	case "READY_FOR_PICKUP":
		return "SEARCHING_DRIVER"
	default:
		return st
	}
}

// The cashier receives the PIN from the assigned driver, never from the store API.
func (s *Server) foodPickupPIN(orderID, driverUserID string) string {
	mac := hmac.New(sha256.New, []byte(s.jwtSecret))
	fmt.Fprintf(mac, "flexfood-pickup:v1:%s:%s", orderID, driverUserID)
	return fmt.Sprintf("%04d", 1000+binary.BigEndian.Uint32(mac.Sum(nil))%9000)
}

func (s *Server) handleUpdateOrderStatus(w http.ResponseWriter, r *http.Request, orderID string, claims *auth.Claims, participants *orderParticipants) {
	var body struct {
		OnlyIfUnassigned bool   `json:"only_if_unassigned"`
		PickupPIN        string `json:"pickup_pin"`
		Status           string `json:"status"`
		CancelReason     string `json:"cancel_reason"`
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
	food := participants.ServiceType == "FLEX_FOOD"
	cashier := claims.UserID == participants.StoreUserID && strings.EqualFold(claims.Role, "STORE")
	allowed := strings.EqualFold(claims.Role, "ADMIN") || (food && cashier && st == "IN_TRANSIT")
	if !allowed && claims.UserID == participants.CustomerUserID && st == "CANCELLED" {
		allowed = true
	}
	if !allowed && participants.hasStoreUser(claims.UserID) {
		if st == "STORE_PREPARING" || st == "SEARCHING_DRIVER" || st == "CANCELLED" {
			allowed = true
		}
	}
	if !allowed && claims.UserID == participants.DriverUserID {
		if st == "DRIVER_ASSIGNED" || st == "DRIVER_AT_PICKUP" || st == "IN_TRANSIT" || st == "DELIVERED" || st == "CANCELLED" {
			allowed = true
		}
	}
	if !allowed {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: status transition not allowed for role"})
		return
	}
	if st == "CANCELLED" {
		reason := strings.TrimSpace(body.CancelReason)
		if reason == "" {
			reason = "Pesanan dibatalkan"
		}
		allowedCancel := []string{"CREATED", "WAITING_STORE_CONFIRM", "STORE_PREPARING", "SEARCHING_DRIVER", "DRIVER_ASSIGNED", "DRIVER_AT_PICKUP"}
		if strings.EqualFold(claims.Role, "ADMIN") {
			allowedCancel = append(allowedCancel, "IN_TRANSIT", "DELIVERED")
		}
		if body.OnlyIfUnassigned {
			allowedCancel = []string{"CREATED", "WAITING_STORE_CONFIRM", "STORE_PREPARING", "COOKING", "SEARCHING_DRIVER"}
		}
		res, stCode, cErr := s.cancelAndRefundOrderWithGuardTx(r.Context(), orderID, reason, claims.UserID, claims.Role, claims.Name, allowedCancel, body.OnlyIfUnassigned)
		if cErr != nil {
			writeJSON(w, stCode, map[string]any{"error": cErr.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"id":              res.OrderID,
			"status":          "CANCELLED",
			"payment_status":  res.PaymentStatus,
			"refunded":        res.Refunded,
			"refund_amount":   res.RefundAmount,
			"refunded_amount": res.RefundAmount,
			"cancel_reason":   reason,
		})
		return
	}
	if st == "SEARCHING_DRIVER" {
		query := `
			UPDATE orders
			SET status = 'SEARCHING_DRIVER',
			    searching_started_at = COALESCE(searching_started_at, NOW()),
			    cancel_reason = COALESCE(NULLIF(?, ''), cancel_reason)
			WHERE id = ? AND driver_id IS NULL
		`
		if food {
			query += ` AND status IN ('CREATED','WAITING_STORE_CONFIRM','STORE_PREPARING','SEARCHING_DRIVER')`
		}
		res, err := s.db.ExecContext(r.Context(), query, body.CancelReason, orderID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		if food {
			if aff, aErr := res.RowsAffected(); aErr != nil || aff != 1 {
				writeJSON(w, http.StatusConflict, map[string]any{"error": "Status pesanan berubah. Muat ulang pesanan."})
				return
			}
		}
		eligible, seq, _ := s.broadcastOrderToDrivers(r.Context(), orderID, true, true)
		writeJSON(w, http.StatusOK, map[string]any{
			"id":                     orderID,
			"status":                 st,
			"eligible_drivers":       len(eligible),
			"eligible_drivers_count": len(eligible),
			"re_broadcast_count":     seq,
		})
		return
	}
	query := "UPDATE orders SET status = ?, cancel_reason = COALESCE(NULLIF(?, ''), cancel_reason) WHERE id = ?"
	args := []any{st, body.CancelReason, orderID}
	if food && st == "IN_TRANSIT" {
		if !cashier || participants.DriverUserID == "" {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Hanya kasir toko yang dapat memverifikasi pengambilan"})
			return
		}
		if !hmac.Equal([]byte(body.PickupPIN), []byte(s.foodPickupPIN(orderID, participants.DriverUserID))) {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "PIN pengambilan salah"})
			return
		}
		query += " AND driver_id IN (SELECT id FROM drivers WHERE user_id = ?) AND status IN ('DRIVER_ASSIGNED','DRIVER_AT_PICKUP')"
		args = append(args, participants.DriverUserID)
	} else if food && st == "DELIVERED" {
		query += " AND status = 'IN_TRANSIT'"
	} else if food && st == "STORE_PREPARING" {
		query += " AND driver_id IS NULL AND status IN ('CREATED','WAITING_STORE_CONFIRM','STORE_PREPARING','SEARCHING_DRIVER')"
	} else if food && (st == "DRIVER_ASSIGNED" || st == "DRIVER_AT_PICKUP") {
		query += " AND status IN ('DRIVER_ASSIGNED','DRIVER_AT_PICKUP')"
	}
	result, err := s.db.ExecContext(r.Context(), query, args...)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if food {
		if rows, err := result.RowsAffected(); err != nil || rows != 1 {
			writeJSON(w, http.StatusConflict, map[string]any{"error": "Status pesanan berubah. Muat ulang pesanan."})
			return
		}
	}
	s.pingOrderRTDBAsync(orderID, st, "", "", "", 0, nil)
	writeJSON(w, http.StatusOK, map[string]any{
		"id":     orderID,
		"status": st,
	})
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

	var deliveryFee, itemsSub, disc int64
	err := s.db.QueryRowContext(r.Context(), `
		SELECT delivery_fee, items_subtotal, discount_amount FROM orders WHERE id = ?
	`, orderID).Scan(&deliveryFee, &itemsSub, &disc)
	if err != nil {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Order not found"})
		return
	}

	newTotal := deliveryFee + itemsSub + body.TalanganActualAmount + body.ParkingFee - disc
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
		paymentStatus  string
		deliveryFee    int64
		itemsSubtotal  int64
		totalDiscount  int64
		talanganActual int64
		parkingFee     int64
	)

	err = tx.QueryRowContext(r.Context(), `
		SELECT order_code, service_type, driver_id, store_id, status, payment_method, payment_status,
		       delivery_fee, items_subtotal, talangan_actual_amount, parking_fee,discount_amount
		FROM orders WHERE id = ? FOR UPDATE
	`, orderID).Scan(
		&orderCode, &serviceType, &driverID, &storeID, &status, &paymentMethod, &paymentStatus,
		&deliveryFee, &itemsSubtotal, &talanganActual, &parkingFee, &totalDiscount,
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
	if serviceType == "FLEX_FOOD" && status != "IN_TRANSIT" && status != "DELIVERED" {
		writeJSON(w, http.StatusConflict, map[string]any{"error": "Pengambilan makanan belum diverifikasi kasir"})
		return
	}
	if status == "CANCELLED" || status == "CREATED" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Order belum aktif atau sudah dibatalkan"})
		return
	}
	if isPrepaidGatewayMethod(paymentMethod) && !strings.EqualFold(paymentStatus, "PAID") {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Pembayaran non-tunai belum lunas"})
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
	var storeCut, appSubsidy int64
	if serviceType == "FLEX_FOOD" {
		if err = tx.QueryRowContext(r.Context(), "SELECT COALESCE(SUM(amount),0) FROM order_vouchers WHERE order_id=?", orderID).Scan(&storeCut); err != nil {
			writeJSON(w, 500, map[string]string{"error": "Gagal menghitung diskon toko"})
			return
		}
		appSubsidy = totalDiscount - storeCut
		if appSubsidy < 0 || storeCut > itemsSubtotal {
			writeJSON(w, 500, map[string]string{"error": "Pembagian diskon tidak sesuai"})
			return
		}
	}
	split := finance.CalculateCommission5Pct5Pct(deliveryFee, itemsSubtotal-storeCut, rule.DriverCommissionPct, rule.StoreCommissionPct)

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

		if isNonCashPaymentMethod(paymentMethod) {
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
			// A cash driver advances the net store bill and collects the discounted customer total.
			if appSubsidy > 0 {
				if err = recordFoodSubsidy(r.Context(), tx, wID, orderID, balBefore, appSubsidy); err != nil {
					writeJSON(w, 500, map[string]string{"error": "Gagal mengganti potongan aplikasi ke pengemudi"})
					return
				}
				balBefore += appSubsidy
			}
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

	if serviceType == "FLEX_FOOD" && itemsSubtotal > 0 {
		type stopRow struct {
			id       string
			storeID  string
			subtotal int64
		}
		var stops []stopRow
		if stRows, qErr := tx.QueryContext(r.Context(), `
			SELECT st.id, st.store_id, st.subtotal-COALESCE(v.amount,0) FROM order_store_stops st LEFT JOIN order_vouchers v ON v.order_id=st.order_id AND v.store_id=st.store_id WHERE st.order_id = ? ORDER BY st.stop_order ASC
		`, orderID); qErr == nil {
			for stRows.Next() {
				var sr stopRow
				if err := stRows.Scan(&sr.id, &sr.storeID, &sr.subtotal); err != nil {
					stRows.Close()
					writeJSON(w, 500, map[string]string{"error": "Gagal membaca subtotal toko"})
					return
				}
				if sr.storeID != "" {
					stops = append(stops, sr)
				}
			}
			stRows.Close()
			if stRows.Err() != nil {
				writeJSON(w, 500, map[string]string{"error": "Gagal membaca rincian toko"})
				return
			}
		} else {
			writeJSON(w, 500, map[string]string{"error": "Gagal memuat rincian toko"})
			return
		}
		if len(stops) == 0 && storeCut > 0 {
			writeJSON(w, 500, map[string]string{"error": "Rincian voucher toko tidak lengkap"})
			return
		}
		if len(stops) == 0 && storeID.Valid && storeID.String != "" {
			stops = append(stops, stopRow{id: "", storeID: storeID.String, subtotal: itemsSubtotal - storeCut})
		}

		var totalStoreComm int64
		for _, sr := range stops {
			if sr.subtotal < 0 {
				writeJSON(w, 500, map[string]string{"error": "Potongan melebihi subtotal toko"})
				return
			}
			stComm := int64(math.Round(float64(sr.subtotal) * (rule.StoreCommissionPct / 100.0)))
			stNet := sr.subtotal - stComm
			totalStoreComm += stComm

			wID, balBefore, wErr := s.getOrCreateWalletTx(r.Context(), tx, "STORE", sr.storeID)
			if wErr != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"error": wErr.Error()})
				return
			}
			if isNonCashPaymentMethod(paymentMethod) {
				midBal := balBefore + sr.subtotal
				afterBal := midBal - stComm
				_, err = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, afterBal, wID)
				if err != nil {
					writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
					return
				}
				_, _ = tx.ExecContext(r.Context(), `
					INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
					VALUES (?, ?, 'ORDER_EARNING', ?, ?, ?, 'ORDER', ?, ?)
				`, newUUIDv4(), wID, sr.subtotal, balBefore, midBal, orderID, fmt.Sprintf("Penjualan Menu FlexFood QRIS (%s)", orderCode))
				if stComm > 0 {
					_, _ = tx.ExecContext(r.Context(), `
						INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
						VALUES (?, ?, 'COMMISSION_DEDUCT', ?, ?, ?, 'ORDER', ?, ?)
					`, newUUIDv4(), wID, -stComm, midBal, afterBal, orderID, fmt.Sprintf("Potongan Komisi Toko 5%% (%s)", orderCode))
				}
				if storeBalanceAfter == nil {
					b := afterBal
					storeBalanceAfter = &b
				}
			} else {
				afterBal := balBefore - stComm
				_, _ = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, afterBal, wID)
				if stComm > 0 {
					_, _ = tx.ExecContext(r.Context(), `
						INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
						VALUES (?, ?, 'COMMISSION_DEDUCT', ?, ?, ?, 'ORDER', ?, ?)
					`, newUUIDv4(), wID, -stComm, balBefore, afterBal, orderID, fmt.Sprintf("Potongan Komisi Toko Tunai 5%% (%s)", orderCode))
				}
				if storeBalanceAfter == nil {
					b := afterBal
					storeBalanceAfter = &b
				}
			}
			if sr.id != "" {
				_, _ = tx.ExecContext(r.Context(), `
					UPDATE order_store_stops SET commission = ?, net_earning = ?, status = 'COMPLETED' WHERE id = ?
				`, stComm, stNet, sr.id)
			}
		}
		if len(stops) > 1 || storeCut > 0 {
			split.StoreCommission = totalStoreComm
			split.StoreNetEarning = itemsSubtotal - storeCut - totalStoreComm
			split.PlatformTotalShare = split.DriverCommission + totalStoreComm
			_, _ = tx.ExecContext(r.Context(), `UPDATE orders SET platform_commission_store = ? WHERE id = ?`, totalStoreComm, orderID)
		}
	}

	// Credit platform wallet with total commission earned
	if split.PlatformTotalShare > 0 || appSubsidy > 0 {
		var platWalletID string
		var platBal int64
		if err := tx.QueryRowContext(r.Context(), `SELECT id, balance FROM wallets WHERE owner_type = 'PLATFORM' LIMIT 1 FOR UPDATE`).Scan(&platWalletID, &platBal); err == nil {
			if split.PlatformTotalShare > 0 {
				newPlatBal := platBal + split.PlatformTotalShare
				if _, err = tx.ExecContext(r.Context(), "UPDATE wallets SET balance=? WHERE id=?", newPlatBal, platWalletID); err != nil {
					writeJSON(w, 500, map[string]string{"error": "Gagal mencatat saldo platform"})
					return
				}
				if _, err = tx.ExecContext(r.Context(), `
 INSERT INTO wallet_transactions (id,wallet_id,tx_type,amount,balance_before,balance_after,reference_type,reference_id,description)
 VALUES (?,?,'ORDER_EARNING',?,?,?,'ORDER',?,?)`, newUUIDv4(), platWalletID, split.PlatformTotalShare, platBal, newPlatBal, orderID, fmt.Sprintf("Pendapatan Komisi Platform (%s)", orderCode)); err != nil {
					writeJSON(w, 500, map[string]string{"error": "Gagal mencatat komisi platform"})
					return
				}
				platBal = newPlatBal
			}
			if appSubsidy > 0 {
				if err = recordFoodSubsidy(r.Context(), tx, platWalletID, orderID, platBal, -appSubsidy); err != nil {
					writeJSON(w, 500, map[string]string{"error": "Gagal mencatat subsidi aplikasi"})
					return
				}
			}
		} else if appSubsidy > 0 {
			writeJSON(w, 500, map[string]string{"error": "Dompet platform tidak tersedia"})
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
		OrderID            string `json:"order_id"`
		ReferenceID        string `json:"reference_id"`
		Purpose            string `json:"purpose"`
		UserID             string `json:"user_id"`
		Amount             int64  `json:"amount"`
		WalletBalanceAfter *int64 `json:"wallet_balance_after"`
		JustConfirmed      bool   `json:"just_confirmed"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	purpose := strings.ToUpper(strings.TrimSpace(body.Purpose))
	orderID := strings.TrimSpace(body.OrderID)
	if purpose == "CUSTOMER_TOPUP" {
		s.processCustomerTopupPaid(r.Context(), strings.TrimSpace(body.UserID), strings.TrimSpace(body.ReferenceID), body.Amount, body.WalletBalanceAfter)
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":           true,
			"purpose":      "CUSTOMER_TOPUP",
			"reference_id": strings.TrimSpace(body.ReferenceID),
		})
		return
	}
	if purpose == "STORE_TOPUP" {
		s.processStoreTopupPaid(r.Context(), strings.TrimSpace(body.UserID), strings.TrimSpace(body.ReferenceID), body.Amount, body.WalletBalanceAfter)
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":           true,
			"purpose":      "STORE_TOPUP",
			"reference_id": strings.TrimSpace(body.ReferenceID),
		})
		return
	}
	if purpose == "DRIVER_TOPUP" || (orderID == "" && strings.TrimSpace(body.UserID) != "") {
		s.processDriverTopupPaid(r.Context(), strings.TrimSpace(body.UserID), strings.TrimSpace(body.ReferenceID), body.Amount, body.WalletBalanceAfter)
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":           true,
			"purpose":      "DRIVER_TOPUP",
			"reference_id": strings.TrimSpace(body.ReferenceID),
		})
		return
	}

	if orderID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "order_id or user_id is required"})
		return
	}

	nextStatus, statusCode, err := s.processOrderPaymentPaid(r.Context(), orderID, body.JustConfirmed)
	if err != nil {
		writeJSON(w, statusCode, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":             true,
		"purpose":        "ORDER_PAYMENT",
		"order_id":       orderID,
		"status":         nextStatus,
		"payment_status": "PAID",
	})
}

func (s *Server) processCustomerTopupPaid(ctx context.Context, userID, referenceID string, amount int64, walletBalanceAfter *int64) {
	if userID == "" {
		return
	}
	var currentBal int64
	_ = s.db.QueryRowContext(ctx, `
		SELECT COALESCE(balance, 0) FROM wallets WHERE owner_type = 'CUSTOMER' AND owner_id = ? LIMIT 1
	`, userID).Scan(&currentBal)
	finalBal := currentBal
	if walletBalanceAfter != nil {
		finalBal = *walletBalanceAfter
	}
	bodyMsg := fmt.Sprintf("Top-up Saldo Dompet RideOn sebesar Rp %d berhasil masuk. Saldo Anda kini Rp %d.", amount, finalBal)
	if amount <= 0 {
		bodyMsg = "Top-up Saldo Dompet RideOn Anda telah terkonfirmasi lunas."
	}
	s.notifyUserAsync(
		userID,
		"Top-Up Saldo RideOn Berhasil",
		bodyMsg,
		"Top-Up Saldo Dompet RideOn Berhasil",
		fmt.Sprintf("<p>%s</p><p>Referensi: <strong>%s</strong></p>", bodyMsg, referenceID),
	)
}

func (s *Server) processStoreTopupPaid(ctx context.Context, userOrStoreID, referenceID string, amount int64, walletBalanceAfter *int64) {
	if userOrStoreID == "" {
		return
	}
	var storeUserID string
	var currentBal int64
	err := s.db.QueryRowContext(ctx, `
		SELECT st.user_id, COALESCE(w.balance, 0)
		FROM stores st
		LEFT JOIN wallets w ON w.owner_type = 'STORE' AND w.owner_id = st.id
		WHERE st.user_id = ? OR st.id = ?
		LIMIT 1
	`, userOrStoreID, userOrStoreID).Scan(&storeUserID, &currentBal)

	targetUserID := userOrStoreID
	if err == nil && storeUserID != "" {
		targetUserID = storeUserID
	}

	finalBal := currentBal
	if walletBalanceAfter != nil {
		finalBal = *walletBalanceAfter
	}

	bodyMsg := fmt.Sprintf("Top-up saldo toko QRIS sebesar Rp %d berhasil masuk. Saldo aktif toko Anda kini Rp %d.", amount, finalBal)
	if amount <= 0 {
		bodyMsg = "Top-up saldo toko QRIS Anda telah terkonfirmasi lunas."
	}
	s.notifyUserAsync(
		targetUserID,
		"Top-Up Saldo Toko QRIS Berhasil",
		bodyMsg,
		"Top-Up Saldo Toko RideOn Berhasil",
		fmt.Sprintf("<p>%s</p><p>Referensi: <strong>%s</strong></p>", bodyMsg, referenceID),
	)
}

func (s *Server) processDriverTopupPaid(ctx context.Context, userOrDriverID, referenceID string, amount int64, walletBalanceAfter *int64) {
	if userOrDriverID == "" {
		return
	}
	var driverID, driverUserID string
	var currentBal int64
	err := s.db.QueryRowContext(ctx, `
		SELECT d.id, d.user_id, COALESCE(w.balance, 0)
		FROM drivers d
		LEFT JOIN wallets w ON w.owner_type = 'DRIVER' AND w.owner_id = d.id
		WHERE d.user_id = ? OR d.id = ?
		LIMIT 1
	`, userOrDriverID, userOrDriverID).Scan(&driverID, &driverUserID, &currentBal)

	targetUserID := userOrDriverID
	if err == nil && driverUserID != "" {
		targetUserID = driverUserID
	}

	finalBal := currentBal
	if walletBalanceAfter != nil {
		finalBal = *walletBalanceAfter
	}

	bodyMsg := fmt.Sprintf("Top-up saldo QRIS sebesar Rp %d berhasil masuk. Saldo dompet Anda kini Rp %d.", amount, finalBal)
	if amount <= 0 {
		bodyMsg = "Top-up saldo QRIS Anda telah terkonfirmasi lunas."
	}
	s.notifyUserAsync(
		targetUserID,
		"Top-Up Saldo QRIS Berhasil",
		bodyMsg,
		"Top-Up Saldo RideOn Berhasil",
		fmt.Sprintf("<p>%s</p><p>Referensi: <strong>%s</strong></p>", bodyMsg, referenceID),
	)
	s.sendWhatsAppToUserAsync(targetUserID, bodyMsg)
	s.notifyPaymentReceiverAsync(ctx, fmt.Sprintf("[RideOn PayG] Top-Up Driver QRIS lunas Rp %d (Ref: %s).", amount, referenceID))

	if s.firebase != nil && driverID != "" {
		go func(dID string, bal int64, ref string) {
			fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.PatchRTDB(fbCtx, "driver_wallets/"+dID, map[string]any{
				"balance":      bal,
				"reference_id": ref,
				"updated_at":   time.Now().Format(time.RFC3339),
			})
		}(driverID, finalBal, referenceID)
	}
}

func (s *Server) processOrderPaymentPaid(ctx context.Context, orderID string, justConfirmed bool) (string, int, error) {
	var (
		orderCode, serviceType, customerID, vehicleType, currentStatus string
		storeID                                                        sql.NullString
		pickupAddr, dropoffAddr                                        string
		talanganEst, totalPay                                          int64
	)
	err := s.db.QueryRowContext(ctx, `
		SELECT order_code, service_type, customer_id, store_id, vehicle_type, status,
		       pickup_address, dropoff_address, talangan_est_amount, total_customer_pay
		FROM orders WHERE id = ? LIMIT 1
	`, orderID).Scan(
		&orderCode, &serviceType, &customerID, &storeID, &vehicleType, &currentStatus,
		&pickupAddr, &dropoffAddr, &talanganEst, &totalPay,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return "", http.StatusNotFound, errors.New("order not found")
	}
	if err != nil {
		return "", http.StatusInternalServerError, err
	}

	if currentStatus != "CREATED" {
		if !justConfirmed {
			_, _ = s.db.ExecContext(ctx, `UPDATE orders SET payment_status = 'PAID', payment_method = CASE WHEN payment_method = 'BANK_TRANSFER' THEN 'BANK_TRANSFER' ELSE 'QRIS' END WHERE id = ? AND (payment_status <> 'PAID' OR payment_method NOT IN ('QRIS', 'BANK_TRANSFER'))`, orderID)
			if s.firebase != nil {
				go func(oID, st string) {
					fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
					defer cancel()
					_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{"status": st, "payment_status": "PAID"})
				}(orderID, currentStatus)
			}
			return currentStatus, http.StatusOK, nil
		}

		_, _ = s.db.ExecContext(ctx, `UPDATE orders SET payment_status = 'PAID', payment_method = CASE WHEN payment_method = 'BANK_TRANSFER' THEN 'BANK_TRANSFER' ELSE 'QRIS' END WHERE id = ?`, orderID)
		if serviceType == "FLEX_FOOD" && currentStatus == "WAITING_STORE_CONFIRM" {
			if s.firebase != nil {
				go func(oID string) {
					fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
					defer cancel()
					_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{
						"status":         "WAITING_STORE_CONFIRM",
						"payment_status": "PAID",
					})
				}(orderID)
			}
			s.notifyUserAsync(
				customerID,
				"Pembayaran QRIS Lunas",
				fmt.Sprintf("Pembayaran pesanan %s telah diterima dan diteruskan ke mitra toko.", orderCode),
				"", "",
			)
			s.sendWhatsAppToUserAsync(customerID, fmt.Sprintf("Pembayaran QRIS pesanan %s (Rp %d) lunas dan diteruskan ke mitra toko.", orderCode, totalPay))
			if storeID.Valid && storeID.String != "" {
				s.notifyStoreNewOrderAsync(ctx, storeID.String, orderCode, totalPay)
			}
			s.notifyPaymentReceiverAsync(ctx, fmt.Sprintf("[RideOn PayG] Pembayaran QRIS FlexFood %s lunas Rp %d.", orderCode, totalPay))
			return currentStatus, http.StatusOK, nil
		}
		if serviceType != "FLEX_FOOD" && currentStatus == "SEARCHING_DRIVER" {
			offerSec := s.getIntSetting(ctx, "driver_offer_seconds", s.offerSeconds)
			offerExpiresAt := time.Now().Add(time.Duration(offerSec) * time.Second)
			_, _ = s.db.ExecContext(ctx, `
				UPDATE orders
				SET offer_expires_at = COALESCE(offer_expires_at, ?),
				    searching_started_at = COALESCE(searching_started_at, NOW()),
				    last_broadcast_at = NOW()
				WHERE id = ?
			`, offerExpiresAt, orderID)

			eligibleDrivers := s.findEligibleDrivers(ctx, vehicleType, "QRIS", talanganEst)
			if s.firebase != nil {
				go func(oID, pAddr, dAddr string, pay int64, drivers []string) {
					fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
					defer cancel()
					_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{
						"status":         "SEARCHING_DRIVER",
						"payment_status": "PAID",
					})
					offerPayload := map[string]any{
						"order_id":           oID,
						"status":             "SEARCHING_DRIVER",
						"pickup_address":     pAddr,
						"dropoff_address":    dAddr,
						"total_customer_pay": pay,
					}
					for _, dID := range drivers {
						_ = s.firebase.BroadcastOrderOffer(fbCtx, dID, oID, offerPayload)
					}
				}(orderID, pickupAddr, dropoffAddr, totalPay, eligibleDrivers)
			}
			s.notifyUserAsync(
				customerID,
				"Pembayaran QRIS Lunas",
				fmt.Sprintf("Pembayaran pesanan %s lunas. Sedang mencari driver terdekat.", orderCode),
				"", "",
			)
			s.sendWhatsAppToUserAsync(customerID, fmt.Sprintf("Pembayaran QRIS pesanan %s (Rp %d) lunas. Sedang mencari driver terdekat.", orderCode, totalPay))
			if len(eligibleDrivers) > 0 {
				s.notifyDriversOfferAsync(ctx, eligibleDrivers, orderCode, pickupAddr, totalPay)
			}
			s.notifyPaymentReceiverAsync(ctx, fmt.Sprintf("[RideOn PayG] Pembayaran QRIS %s (%s) lunas Rp %d.", orderCode, serviceType, totalPay))
			return currentStatus, http.StatusOK, nil
		}
		if s.firebase != nil {
			go func(oID, st string) {
				fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
				defer cancel()
				_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{"status": st, "payment_status": "PAID"})
			}(orderID, currentStatus)
		}
		return currentStatus, http.StatusOK, nil
	}

	if serviceType == "FLEX_FOOD" {
		_, err = s.db.ExecContext(ctx, `
			UPDATE orders
			SET status = 'WAITING_STORE_CONFIRM', payment_status = 'PAID', payment_method = 'QRIS'
			WHERE id = ? AND status = 'CREATED'
		`, orderID)
		if err != nil {
			return "", http.StatusInternalServerError, err
		}

		if s.firebase != nil {
			go func(oID string) {
				fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
				defer cancel()
				_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{
					"status":         "WAITING_STORE_CONFIRM",
					"payment_status": "PAID",
				})
			}(orderID)
		}
		s.notifyUserAsync(
			customerID,
			"Pembayaran QRIS Lunas",
			fmt.Sprintf("Pembayaran pesanan %s telah diterima dan diteruskan ke mitra toko.", orderCode),
			"", "",
		)
		s.sendWhatsAppToUserAsync(customerID, fmt.Sprintf("Pembayaran QRIS pesanan %s (Rp %d) lunas dan diteruskan ke mitra toko.", orderCode, totalPay))
		if storeID.Valid && storeID.String != "" {
			s.notifyStoreNewOrderAsync(ctx, storeID.String, orderCode, totalPay)
		}
		s.notifyPaymentReceiverAsync(ctx, fmt.Sprintf("[RideOn PayG] Pembayaran QRIS FlexFood %s lunas Rp %d.", orderCode, totalPay))
		return "WAITING_STORE_CONFIRM", http.StatusOK, nil
	}

	offerSec := s.getIntSetting(ctx, "driver_offer_seconds", s.offerSeconds)
	offerExpiresAt := time.Now().Add(time.Duration(offerSec) * time.Second)
	_, err = s.db.ExecContext(ctx, `
		UPDATE orders
		SET status = 'SEARCHING_DRIVER',
		    payment_status = 'PAID',
		    payment_method = 'QRIS',
		    offer_expires_at = ?,
		    searching_started_at = COALESCE(searching_started_at, NOW()),
		    last_broadcast_at = NOW()
		WHERE id = ? AND status = 'CREATED'
	`, offerExpiresAt, orderID)
	if err != nil {
		return "", http.StatusInternalServerError, err
	}

	eligibleDrivers := s.findEligibleDrivers(ctx, vehicleType, "QRIS", talanganEst)
	if s.firebase != nil {
		go func(oID, pAddr, dAddr string, pay int64, drivers []string) {
			fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{
				"status":         "SEARCHING_DRIVER",
				"payment_status": "PAID",
			})
			offerPayload := map[string]any{
				"order_id":           oID,
				"status":             "SEARCHING_DRIVER",
				"pickup_address":     pAddr,
				"dropoff_address":    dAddr,
				"total_customer_pay": pay,
			}
			for _, dID := range drivers {
				_ = s.firebase.BroadcastOrderOffer(fbCtx, dID, oID, offerPayload)
			}
		}(orderID, pickupAddr, dropoffAddr, totalPay, eligibleDrivers)
	}
	s.notifyUserAsync(
		customerID,
		"Pembayaran QRIS Lunas",
		fmt.Sprintf("Pembayaran pesanan %s lunas. Sedang mencari driver terdekat.", orderCode),
		"", "",
	)
	s.sendWhatsAppToUserAsync(customerID, fmt.Sprintf("Pembayaran QRIS pesanan %s (Rp %d) lunas. Sedang mencari driver terdekat.", orderCode, totalPay))
	if len(eligibleDrivers) > 0 {
		s.notifyDriversOfferAsync(ctx, eligibleDrivers, orderCode, pickupAddr, totalPay)
	}
	s.notifyPaymentReceiverAsync(ctx, fmt.Sprintf("[RideOn PayG] Pembayaran QRIS %s (%s) lunas Rp %d.", orderCode, serviceType, totalPay))
	return "SEARCHING_DRIVER", http.StatusOK, nil
}

func (s *Server) notifyStoreNewOrderAsync(ctx context.Context, storeID, orderCode string, totalPay int64) {
	if strings.TrimSpace(storeID) == "" {
		return
	}
	var ownerUserID string
	if err := s.db.QueryRowContext(ctx, `SELECT user_id FROM stores WHERE id = ? LIMIT 1`, storeID).Scan(&ownerUserID); err == nil && ownerUserID != "" {
		s.notifyUserAsync(
			ownerUserID,
			"Pesanan Baru Masuk",
			fmt.Sprintf("Pesanan %s (Rp %d) sudah lunas dan menunggu konfirmasi toko Anda.", orderCode, totalPay),
			"", "",
		)
		s.sendWhatsAppToUserAsync(ownerUserID, fmt.Sprintf("Pesanan baru %s (Rp %d) masuk dan menunggu konfirmasi toko Anda.", orderCode, totalPay))
	}
}

func (s *Server) notifyDriversOfferAsync(ctx context.Context, driverIDs []string, orderCode, pickupAddr string, totalPay int64) {
	for _, dID := range driverIDs {
		var driverUserID string
		if err := s.db.QueryRowContext(ctx, `SELECT user_id FROM drivers WHERE id = ? LIMIT 1`, dID).Scan(&driverUserID); err == nil && driverUserID != "" {
			s.notifyUserAsync(
				driverUserID,
				"Tawaran Pesanan Baru",
				fmt.Sprintf("Pesanan %s di %s (Rp %d). Segera buka radar driver!", orderCode, pickupAddr, totalPay),
				"", "",
			)
		}
	}
}

type orderParticipants struct {
	ServiceType    string
	OrderCode      string
	CustomerUserID string
	DriverUserID   string
	StoreUserID    string
	StoreUserIDs   []string
}

func (s *Server) resolveOrderParticipants(ctx context.Context, orderID string) (*orderParticipants, int, error) {
	var (
		code, custID, serviceType string
		drvUID                    sql.NullString
		strUID                    sql.NullString
	)
	err := s.db.QueryRowContext(ctx, `
		SELECT o.order_code, o.customer_id, d.user_id, st.user_id, o.service_type
		FROM orders o
		LEFT JOIN drivers d ON d.id = o.driver_id
		LEFT JOIN stores st ON st.id = o.store_id
		WHERE o.id = ?
		LIMIT 1
	`, orderID).Scan(&code, &custID, &drvUID, &strUID, &serviceType)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, http.StatusNotFound, errors.New("Order not found")
	}
	if err != nil {
		return nil, http.StatusInternalServerError, err
	}
	var storeUIDs []string
	if strUID.Valid && strings.TrimSpace(strUID.String) != "" {
		storeUIDs = append(storeUIDs, strings.TrimSpace(strUID.String))
	}
	if rows, sErr := s.db.QueryContext(ctx, `
		SELECT DISTINCT st.user_id
		FROM order_store_stops oss
		JOIN stores st ON st.id = oss.store_id
		WHERE oss.order_id = ? AND st.user_id IS NOT NULL AND st.user_id <> ''
	`, orderID); sErr == nil {
		for rows.Next() {
			var uid string
			if rows.Scan(&uid) == nil && strings.TrimSpace(uid) != "" {
				uid = strings.TrimSpace(uid)
				found := false
				for _, existing := range storeUIDs {
					if existing == uid {
						found = true
						break
					}
				}
				if !found {
					storeUIDs = append(storeUIDs, uid)
				}
			}
		}
		rows.Close()
	}
	return &orderParticipants{
		ServiceType:    serviceType,
		OrderCode:      code,
		CustomerUserID: custID,
		DriverUserID:   drvUID.String,
		StoreUserID:    strUID.String,
		StoreUserIDs:   storeUIDs,
	}, http.StatusOK, nil
}

func (p *orderParticipants) hasStoreUser(userID string) bool {
	if userID == "" {
		return false
	}
	if userID == p.StoreUserID {
		return true
	}
	for _, uid := range p.StoreUserIDs {
		if uid == userID {
			return true
		}
	}
	return false
}

func (p *orderParticipants) allowsUser(userID, role string) bool {
	if strings.EqualFold(role, "ADMIN") {
		return true
	}
	return userID != "" && (userID == p.CustomerUserID || userID == p.DriverUserID || p.hasStoreUser(userID))
}

func (s *Server) handleGetOrderMessages(w http.ResponseWriter, r *http.Request, orderID string) {
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": err.Error()})
		return
	}
	participants, code, pErr := s.resolveOrderParticipants(r.Context(), orderID)
	if pErr != nil {
		writeJSON(w, code, map[string]any{"error": pErr.Error()})
		return
	}
	if !participants.allowsUser(claims.UserID, claims.Role) {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: bukan peserta pesanan ini"})
		return
	}

	// Return merged WhatsApp/Gojek-style chat history across all orders for the same (customer_id, driver_id) pair.
	var pairCustomerID string
	var pairDriverID sql.NullString
	_ = s.db.QueryRowContext(r.Context(), `
		SELECT customer_id, driver_id FROM orders WHERE id = ?
	`, orderID).Scan(&pairCustomerID, &pairDriverID)

	// Mark incoming messages from the other participant as read and sync RTDB read receipts.
	var unreadIDs []struct {
		ID      string
		OrderID string
	}
	var unreadRows *sql.Rows
	if pairCustomerID != "" && pairDriverID.Valid && pairDriverID.String != "" {
		unreadRows, _ = s.db.QueryContext(r.Context(), `
			SELECT m.id, m.order_id
			FROM order_messages m
			JOIN orders o ON o.id = m.order_id
			WHERE o.customer_id = ? AND o.driver_id = ?
			  AND m.sender_user_id <> ? AND m.is_read = 0
		`, pairCustomerID, pairDriverID.String, claims.UserID)
	} else {
		unreadRows, _ = s.db.QueryContext(r.Context(), `
			SELECT id, order_id
			FROM order_messages
			WHERE order_id = ? AND sender_user_id <> ? AND is_read = 0
		`, orderID, claims.UserID)
	}
	if unreadRows != nil {
		for unreadRows.Next() {
			var u struct {
				ID      string
				OrderID string
			}
			if unreadRows.Scan(&u.ID, &u.OrderID) == nil {
				unreadIDs = append(unreadIDs, u)
			}
		}
		unreadRows.Close()
	}
	if len(unreadIDs) > 0 {
		if pairCustomerID != "" && pairDriverID.Valid && pairDriverID.String != "" {
			_, _ = s.db.ExecContext(r.Context(), `
				UPDATE order_messages m
				JOIN orders o ON o.id = m.order_id
				SET m.is_read = 1, m.read_at = NOW()
				WHERE o.customer_id = ? AND o.driver_id = ?
				  AND m.sender_user_id <> ? AND m.is_read = 0
			`, pairCustomerID, pairDriverID.String, claims.UserID)
		} else {
			_, _ = s.db.ExecContext(r.Context(), `
				UPDATE order_messages
				SET is_read = 1, read_at = NOW()
				WHERE order_id = ? AND sender_user_id <> ? AND is_read = 0
			`, orderID, claims.UserID)
		}
		if s.firebase != nil {
			readAtISO := time.Now().UTC().Format(time.RFC3339)
			go func(items []struct {
				ID      string
				OrderID string
			}, ts string) {
				fbCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
				defer cancel()
				for _, item := range items {
					_ = s.firebase.PatchRTDB(fbCtx, "order_chats/"+item.OrderID+"/"+item.ID, map[string]any{
						"is_read": true,
						"read_at": ts,
					})
				}
			}(unreadIDs, readAtISO)
		}
	}

	var rows *sql.Rows
	if pairCustomerID != "" && pairDriverID.Valid && pairDriverID.String != "" {
		rows, err = s.db.QueryContext(r.Context(), `
			SELECT m.id, m.order_id, m.sender_user_id, m.sender_role, m.sender_name, m.message_text, m.is_read, m.read_at, m.created_at
			FROM order_messages m
			JOIN orders o ON o.id = m.order_id
			WHERE o.customer_id = ? AND o.driver_id = ?
			ORDER BY m.created_at ASC
			LIMIT 200
		`, pairCustomerID, pairDriverID.String)
	} else {
		rows, err = s.db.QueryContext(r.Context(), `
			SELECT id, order_id, sender_user_id, sender_role, sender_name, message_text, is_read, read_at, created_at
			FROM order_messages
			WHERE order_id = ?
			ORDER BY created_at ASC
		`, orderID)
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer rows.Close()

	var list []map[string]any
	for rows.Next() {
		var (
			id, oID, sUID, sRole, sName, msg string
			isRead                           bool
			readAt                           sql.NullTime
			createdAt                        time.Time
		)
		if rows.Scan(&id, &oID, &sUID, &sRole, &sName, &msg, &isRead, &readAt, &createdAt) == nil {
			item := map[string]any{
				"id":             id,
				"order_id":       oID,
				"sender_user_id": sUID,
				"sender_role":    sRole,
				"sender_name":    sName,
				"message":        msg,
				"is_read":        isRead,
				"created_at":     createdAt.Format(time.RFC3339),
			}
			if readAt.Valid {
				item["read_at"] = readAt.Time.Format(time.RFC3339)
			}
			list = append(list, item)
		}
	}
	if list == nil {
		list = []map[string]any{}
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"order_id": orderID,
		"messages": list,
	})
}

func (s *Server) handlePostOrderMessage(w http.ResponseWriter, r *http.Request, orderID string) {
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": err.Error()})
		return
	}
	participants, code, pErr := s.resolveOrderParticipants(r.Context(), orderID)
	if pErr != nil {
		writeJSON(w, code, map[string]any{"error": pErr.Error()})
		return
	}
	if !participants.allowsUser(claims.UserID, claims.Role) {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: bukan peserta pesanan ini"})
		return
	}

	msgID := newUUIDv4()
	attachment := strings.HasPrefix(r.Header.Get("Content-Type"), "multipart/form-data")
	var text string
	if attachment {
		if !participants.canExchangeFiles(claims) {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Lampiran hanya untuk customer dan driver pesanan."})
			return
		}
		var ok bool
		text, ok = s.receiveAttachment(w, r, msgID)
		if !ok {
			return
		}
	} else {
		var body struct {
			Message     string `json:"message"`
			MessageText string `json:"message_text"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		text = strings.TrimSpace(body.Message)
		if text == "" {
			text = strings.TrimSpace(body.MessageText)
		}
		if text == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "message is required"})
			return
		}

		if strings.HasPrefix(text, "Lampiran: ") || strings.HasPrefix(text, "Pesan suara: ") {
			text = "Teks: " + text
		}
	}

	senderRole := strings.ToUpper(strings.TrimSpace(claims.Role))
	switch senderRole {
	case "CUSTOMER", "DRIVER", "STORE", "ADMIN":
	default:
		senderRole = "CUSTOMER"
	}
	senderName := strings.TrimSpace(claims.Name)
	if senderName == "" {
		_ = s.db.QueryRowContext(r.Context(), `SELECT name FROM users WHERE id = ? LIMIT 1`, claims.UserID).Scan(&senderName)
	}
	if senderName == "" {
		senderName = senderRole
	}

	now := time.Now()
	_, err = s.db.ExecContext(r.Context(), `
		INSERT INTO order_messages (id, order_id, sender_user_id, sender_role, sender_name, message_text, created_at)
		VALUES (?, ?, ?, ?, ?, ?, ?)
	`, msgID, orderID, claims.UserID, senderRole, senderName, text, now)
	if err != nil {
		if attachment {
			_ = os.Remove(filepath.Join(s.chatDir(), msgID))
		}
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	msgPayload := map[string]any{
		"id":             msgID,
		"order_id":       orderID,
		"sender_user_id": claims.UserID,
		"sender_role":    senderRole,
		"sender_name":    senderName,
		"message":        text,
		"is_read":        false,
		"created_at":     now.Format(time.RFC3339),
	}

	if s.firebase != nil {
		go func(oID, mID string, payload map[string]any) {
			fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.SetRTDB(fbCtx, "order_chats/"+oID+"/"+mID, payload)
		}(orderID, msgID, msgPayload)
	}

	if senderRole == "CUSTOMER" && participants.DriverUserID != "" {
		s.notifyUserAsync(participants.DriverUserID, "Pesan dari Customer", senderName+": "+text, "", "")
	} else if senderRole == "DRIVER" && participants.CustomerUserID != "" {
		s.notifyUserAsync(participants.CustomerUserID, "Pesan dari Driver", senderName+": "+text, "", "")
	}

	writeJSON(w, http.StatusCreated, map[string]any{"message": msgPayload})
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
		CustomerID   string `json:"customer_id"`
		DriverScore  *int   `json:"driver_score"`
		StoreScore   *int   `json:"store_score"`
		PublicReview string `json:"public_food_review"`
		Comment      string `json:"comment"`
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

	if dScore == nil && sScore == nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Pilih rating 1 sampai 5."})
		return
	}

	review := strings.TrimSpace(body.PublicReview)
	if len([]rune(review)) > 300 || (review != "" && sScore == nil) {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Ulasan makanan memerlukan rating restoran dan maksimal 300 karakter."})
		return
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
		INSERT INTO ratings (id, order_id, customer_id, driver_id, store_id, driver_Score, store_score, comment, public_food_review)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULLIF(?, ''))
	`, ratingID, orderID, customerID, dVal, stVal, dScore, sScore, body.Comment, review)
	if err != nil {
		var dbErr *mysql.MySQLError
		if errors.As(err, &dbErr) && dbErr.Number == 1062 {
			writeJSON(w, http.StatusConflict, map[string]any{"error": "Pesanan ini sudah diberi rating."})
			return
		}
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
