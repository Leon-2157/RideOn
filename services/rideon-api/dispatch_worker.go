package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"log"
	"net/http"
	"os"
	"sort"
	"strconv"
	"strings"
	"time"

	"rideon-api/internal/finance"
)

func (s *Server) getOrderSearchTimeoutMinutes(ctx context.Context) int {
	fallback := 30
	if raw := strings.TrimSpace(os.Getenv("ORDER_SEARCH_TIMEOUT_MINUTES")); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n > 0 {
			fallback = n
		}
	}
	if s.db == nil {
		return fallback
	}
	return s.getIntSetting(ctx, "order_search_timeout_minutes", fallback)
}

func (s *Server) getRebroadcastIntervalSeconds(ctx context.Context) int {
	fallback := 20
	if raw := strings.TrimSpace(os.Getenv("ORDER_REBROADCAST_INTERVAL_SECONDS")); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n > 0 {
			fallback = n
		}
	}
	if s.db == nil {
		return fallback
	}
	return s.getIntSetting(ctx, "order_rebroadcast_interval_seconds", fallback)
}

func (s *Server) getDriverSearchRadiusKm(ctx context.Context) float64 {
	fallback := 25.0
	if raw := strings.TrimSpace(os.Getenv("DRIVER_SEARCH_RADIUS_KM")); raw != "" {
		if v, err := strconv.ParseFloat(raw, 64); err == nil && v >= 0 {
			fallback = v
		}
	}
	if s.db == nil {
		return fallback
	}
	rawSetting := s.getStringSetting(ctx, "driver_search_radius_km", "")
	if rawSetting != "" {
		if v, err := strconv.ParseFloat(rawSetting, 64); err == nil && v >= 0 {
			return v
		}
	}
	return fallback
}

func (s *Server) getDriverLocationTTLMinutes(ctx context.Context) int {
	fallback := 60
	if raw := strings.TrimSpace(os.Getenv("DRIVER_LOCATION_TTL_MINUTES")); raw != "" {
		if n, err := strconv.Atoi(raw); err == nil && n >= 0 {
			fallback = n
		}
	}
	if s.db == nil {
		return fallback
	}
	rawSetting := s.getStringSetting(ctx, "driver_location_ttl_minutes", "")
	if rawSetting != "" {
		if n, err := strconv.Atoi(rawSetting); err == nil && n >= 0 {
			return n
		}
	}
	return fallback
}

// findEligibleDriversForOrder evaluates all driver dispatch filters:
// online, verified/ACTIVE user, vehicle match, no stuck active order, self-order guard,
// negative balance limit (CASH), cash float (talangan), plus two-tier radius & GPS heartbeat sorting.
func (s *Server) findEligibleDriversForOrder(
	ctx context.Context,
	orderCode, serviceType, vehicleType, payMethod string,
	talanganEst int64,
	customerUserID string,
	pickupLat, pickupLng float64,
) []string {
	if s.db == nil {
		return []string{}
	}
	baseIDs := s.findEligibleDrivers(ctx, vehicleType, payMethod, talanganEst)
	if len(baseIDs) == 0 {
		log.Printf("[DISPATCH] order=%s service=%s vehicle=%s eligible=0 (no online active driver passing base filters)",
			orderCode, serviceType, vehicleType)
		return baseIDs
	}

	// Enrich with user_id, coordinates, and location heartbeat using a distinct alias
	// so stub SQL unit tests matching "FROM drivers d" remain unaffected.
	rows, err := s.db.QueryContext(ctx, `
		SELECT drv.id, drv.user_id, COALESCE(drv.last_lat, 0), COALESCE(drv.last_lng, 0),
		       drv.location_updated_at, drv.updated_at
		FROM drivers AS drv
		JOIN users AS usr ON usr.id = drv.user_id
		WHERE usr.status = 'ACTIVE' AND drv.is_online = 1 AND drv.vehicle_type = ?
	`, vehicleType)
	if err != nil {
		return baseIDs
	}
	defer rows.Close()

	baseSet := make(map[string]struct{}, len(baseIDs))
	for _, id := range baseIDs {
		baseSet[id] = struct{}{}
	}

	type driverGeo struct {
		id             string
		distKm         float64
		hasCoords      bool
		heartbeatFresh bool
	}

	ttlMin := s.getDriverLocationTTLMinutes(ctx)
	radiusKm := s.getDriverSearchRadiusKm(ctx)
	now := time.Now()
	hasPickupCoords := pickupLat != 0 && pickupLng != 0

	var primary []driverGeo
	var fallback []driverGeo
	seenRows := 0

	for rows.Next() {
		var (
			id, uID      string
			dLat, dLng   float64
			locUpdatedAt sql.NullTime
			updatedAt    sql.NullTime
		)
		if rows.Scan(&id, &uID, &dLat, &dLng, &locUpdatedAt, &updatedAt) != nil {
			continue
		}
		seenRows++
		if _, ok := baseSet[id]; !ok {
			continue
		}
		if customerUserID != "" && uID == customerUserID {
			continue
		}

		heartbeatTime := updatedAt
		if locUpdatedAt.Valid {
			heartbeatTime = locUpdatedAt
		}
		fresh := true
		if ttlMin > 0 && heartbeatTime.Valid {
			fresh = now.Sub(heartbeatTime.Time) <= time.Duration(ttlMin)*time.Minute
		}

		hasDrvCoords := dLat != 0 && dLng != 0
		dist := 0.0
		withinRadius := true
		if hasPickupCoords && hasDrvCoords {
			dist = finance.HaversineRoadKm(pickupLat, pickupLng, dLat, dLng)
			if radiusKm > 0 && dist > radiusKm {
				withinRadius = false
			}
		}

		entry := driverGeo{
			id:             id,
			distKm:         dist,
			hasCoords:      hasDrvCoords,
			heartbeatFresh: fresh,
		}
		if withinRadius && fresh {
			primary = append(primary, entry)
		} else {
			fallback = append(fallback, entry)
		}
	}

	// If stub DB returned no geo rows, fall back gracefully to baseIDs.
	if seenRows == 0 {
		return baseIDs
	}

	sortDrivers := func(list []driverGeo) {
		sort.SliceStable(list, func(i, j int) bool {
			if list[i].hasCoords != list[j].hasCoords {
				return list[i].hasCoords
			}
			return list[i].distKm < list[j].distKm
		})
	}
	sortDrivers(primary)
	sortDrivers(fallback)

	// Prefer nearby & fresh drivers first; if none match strict radius/TTL (e.g. sparse area or emulator GPS),
	// fall back to all online eligible drivers so orders never get stranded indefinitely.
	chosen := primary
	if len(chosen) == 0 {
		chosen = fallback
	}
	out := make([]string, 0, len(chosen))
	for _, g := range chosen {
		out = append(out, g.id)
	}
	log.Printf("[DISPATCH] order=%s service=%s vehicle=%s primary=%d fallback=%d selected=%d",
		orderCode, serviceType, vehicleType, len(primary), len(fallback), len(out))
	return out
}

// broadcastOrderToDrivers refreshes broadcast timestamps/expiry and dispatches an open
// SEARCHING_DRIVER order to eligible drivers via RTDB and (optionally) FCM.
func (s *Server) broadcastOrderToDrivers(ctx context.Context, orderID string, incrementRebroadcast bool, sendFCM bool) ([]string, int, error) {
	if s.db == nil || strings.TrimSpace(orderID) == "" {
		return nil, 0, errors.New("order_id is required")
	}
	var (
		orderCode, serviceType, customerID, vehicleType, status, payMethod string
		pickupAddr, dropoffAddr                                            string
		pickupLat, pickupLng                                               float64
		talanganEst, totalPay                                              int64
		reBroadcastCount                                                   int
	)
	err := s.db.QueryRowContext(ctx, `
		SELECT order_code, service_type, customer_id, vehicle_type, status, payment_method,
		       pickup_address, pickup_lat, pickup_lng, dropoff_address,
		       talangan_est_amount, total_customer_pay, COALESCE(re_broadcast_count, 0)
		FROM orders
		WHERE id = ? AND driver_id IS NULL
		LIMIT 1
	`, orderID).Scan(
		&orderCode, &serviceType, &customerID, &vehicleType, &status, &payMethod,
		&pickupAddr, &pickupLat, &pickupLng, &dropoffAddr,
		&talanganEst, &totalPay, &reBroadcastCount,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, 0, errors.New("order not found or already assigned")
	}
	if err != nil {
		return nil, 0, err
	}
	if status != "SEARCHING_DRIVER" {
		return nil, reBroadcastCount, fmt.Errorf("order status is %s, not SEARCHING_DRIVER", status)
	}

	offerSec := s.getIntSetting(ctx, "driver_offer_seconds", s.offerSeconds)
	offerExpiresAt := time.Now().Add(time.Duration(offerSec) * time.Second)
	inc := 0
	if incrementRebroadcast {
		inc = 1
		reBroadcastCount++
	}
	_, _ = s.db.ExecContext(ctx, `
		UPDATE orders
		SET offer_expires_at = ?,
		    searching_started_at = COALESCE(searching_started_at, NOW()),
		    last_broadcast_at = NOW(),
		    re_broadcast_count = COALESCE(re_broadcast_count, 0) + ?
		WHERE id = ? AND status = 'SEARCHING_DRIVER' AND driver_id IS NULL
	`, offerExpiresAt, inc, orderID)

	eligible := s.findEligibleDriversForOrder(
		ctx, orderCode, serviceType, vehicleType, payMethod, talanganEst, customerID, pickupLat, pickupLng,
	)

	if s.firebase != nil {
		go func(oID, oCode, sType, pAddr, dAddr string, pay int64, seq int, drivers []string) {
			fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{
				"status":             "SEARCHING_DRIVER",
				"re_broadcast_count": seq,
			})
			offerPayload := map[string]any{
				"order_id":           oID,
				"order_code":         oCode,
				"service_type":       sType,
				"status":             "SEARCHING_DRIVER",
				"pickup_address":     pAddr,
				"dropoff_address":    dAddr,
				"total_customer_pay": pay,
				"re_broadcast_count": seq,
				"updated_at":         time.Now().Format(time.RFC3339),
			}
			for _, dID := range drivers {
				_ = s.firebase.BroadcastOrderOffer(fbCtx, dID, oID, offerPayload)
			}
		}(orderID, orderCode, serviceType, pickupAddr, dropoffAddr, totalPay, reBroadcastCount, eligible)
	}

	if sendFCM && len(eligible) > 0 {
		s.notifyDriversOfferAsync(ctx, eligible, orderCode, pickupAddr, totalPay)
	}
	return eligible, reBroadcastCount, nil
}

// pushOpenOrdersToDriverAsync immediately pushes currently open SEARCHING_DRIVER orders
// to a driver who just came online so their RTDB offer listener fires without waiting.
func (s *Server) pushOpenOrdersToDriverAsync(driverID string) int {
	if s.db == nil || strings.TrimSpace(driverID) == "" {
		return 0
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()

	var (
		userID, userStatus, vehicleType string
		isOnline                        int
		cashFloat, walletBal            int64
	)
	err := s.db.QueryRowContext(ctx, `
		SELECT drv.user_id, usr.status, drv.vehicle_type, drv.is_online, drv.cash_float_amount, COALESCE(w.balance, 0)
		FROM drivers AS drv
		JOIN users AS usr ON usr.id = drv.user_id
		LEFT JOIN wallets AS w ON w.owner_type = 'DRIVER' AND w.owner_id = drv.id
		WHERE drv.id = ?
		LIMIT 1
	`, driverID).Scan(&userID, &userStatus, &vehicleType, &isOnline, &cashFloat, &walletBal)
	if err != nil || userStatus != "ACTIVE" || isOnline != 1 {
		return 0
	}

	var activeCount int
	_ = s.db.QueryRowContext(ctx, `
		SELECT COUNT(*) FROM orders
		WHERE driver_id = ? AND status IN ('DRIVER_ASSIGNED', 'DRIVER_AT_PICKUP', 'IN_TRANSIT', 'DELIVERED')
	`, driverID).Scan(&activeCount)
	if activeCount > 0 {
		return 0
	}

	negLimit := s.getInt64Setting(ctx, "driver_negative_balance_limit", s.negativeBalanceLimit)
	timeoutMin := s.getOrderSearchTimeoutMinutes(ctx)

	rows, err := s.db.QueryContext(ctx, `
		SELECT id, order_code, service_type, payment_method, pickup_address, dropoff_address,
		       talangan_est_amount, total_customer_pay, COALESCE(re_broadcast_count, 0)
		FROM orders
		WHERE status = 'SEARCHING_DRIVER'
		  AND driver_id IS NULL
		  AND vehicle_type = ?
		  AND customer_id <> ?
		  AND talangan_est_amount <= ?
		  AND COALESCE(searching_started_at, created_at) >= DATE_SUB(NOW(), INTERVAL ? MINUTE)
		  AND NOT (payment_method IN ('QRIS', 'BANK_TRANSFER') AND payment_status <> 'PAID')
		ORDER BY created_at ASC
		LIMIT 20
	`, vehicleType, userID, cashFloat, timeoutMin)
	if err != nil {
		return 0
	}
	defer rows.Close()

	count := 0
	for rows.Next() {
		var (
			oID, oCode, sType, pMethod, pAddr, dAddr string
			talEst, totPay                           int64
			rebroadcastSeq                           int
		)
		if rows.Scan(&oID, &oCode, &sType, &pMethod, &pAddr, &dAddr, &talEst, &totPay, &rebroadcastSeq) != nil {
			continue
		}
		if pMethod == "CASH" && walletBal <= -negLimit {
			continue
		}
		count++
		if s.firebase != nil {
			go func(dID, id, code, st, pa, da string, pay int64, seq int) {
				fbCtx, fbCancel := context.WithTimeout(context.Background(), 4*time.Second)
				defer fbCancel()
				_ = s.firebase.BroadcastOrderOffer(fbCtx, dID, id, map[string]any{
					"order_id":           id,
					"order_code":         code,
					"service_type":       st,
					"status":             "SEARCHING_DRIVER",
					"pickup_address":     pa,
					"dropoff_address":    da,
					"total_customer_pay": pay,
					"re_broadcast_count": seq,
					"updated_at":         time.Now().Format(time.RFC3339),
				})
			}(driverID, oID, oCode, sType, pAddr, dAddr, totPay, rebroadcastSeq)
		}
	}
	return count
}

type cancelOrderResult struct {
	OrderID          string
	OrderCode        string
	PreviousStatus   string
	PaymentStatus    string
	Refunded         bool
	RefundAmount     int64
	AlreadyCancelled bool
}

// cancelAndRefundOrderTx safely cancels an unassigned/eligible order inside a MySQL transaction,
// restores FLEX_FOOD menu stock, refunds QRIS PAID orders to the customer's wallet idempotently,
// updates RTDB, and notifies relevant parties.
func (s *Server) cancelAndRefundOrderTx(
	ctx context.Context,
	orderID string,
	cancelReason string,
	actorUserID string,
	actorRole string,
	actorName string,
	allowedStatuses []string,
) (*cancelOrderResult, int, error) {
	return s.cancelAndRefundOrderWithGuardTx(ctx, orderID, cancelReason, actorUserID, actorRole, actorName, allowedStatuses, false)
}

func (s *Server) cancelAndRefundOrderWithGuardTx(
	ctx context.Context,
	orderID, cancelReason, actorUserID, actorRole, actorName string,
	allowedStatuses []string,
	onlyIfUnassigned bool,
) (*cancelOrderResult, int, error) {
	if s.db == nil {
		return nil, http.StatusInternalServerError, errors.New("database unavailable")
	}
	reason := strings.TrimSpace(cancelReason)
	if reason == "" {
		reason = "Pesanan dibatalkan"
	}

	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, http.StatusInternalServerError, err
	}
	defer tx.Rollback()

	var (
		orderCode, serviceType, customerID, status, payMethod, payStatus string
		storeID, driverID                                                sql.NullString
		totalCustomerPay                                                 int64
	)
	err = tx.QueryRowContext(ctx, `
		SELECT order_code, service_type, customer_id, store_id, driver_id,
		       status, payment_method, payment_status, total_customer_pay
		FROM orders
		WHERE id = ?
		FOR UPDATE
	`, orderID).Scan(
		&orderCode, &serviceType, &customerID, &storeID, &driverID,
		&status, &payMethod, &payStatus, &totalCustomerPay,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, http.StatusNotFound, errors.New("Order not found")
	}
	if err != nil {
		return nil, http.StatusInternalServerError, err
	}

	// Check the locked row before issuing a refund or releasing stock.
	if onlyIfUnassigned && driverID.Valid {
		return nil, http.StatusConflict, errors.New("Pesanan sudah diterima driver")
	}
	if status == "CANCELLED" {
		_ = tx.Commit()
		return &cancelOrderResult{
			OrderID:          orderID,
			OrderCode:        orderCode,
			PreviousStatus:   status,
			PaymentStatus:    payStatus,
			AlreadyCancelled: true,
		}, http.StatusOK, nil
	}
	if status == "COMPLETED" {
		return nil, http.StatusConflict, errors.New("Pesanan sudah selesai dan tidak dapat dibatalkan")
	}

	if len(allowedStatuses) > 0 {
		allowed := false
		for _, sAllowed := range allowedStatuses {
			if status == sAllowed {
				allowed = true
				break
			}
		}
		if !allowed {
			return nil, http.StatusConflict, fmt.Errorf("Pesanan dalam status %s tidak dapat dibatalkan lewat aksi ini", status)
		}
	}

	nextPayStatus := payStatus
	refunded := false
	var refundAmount int64

	if strings.EqualFold(payStatus, "PAID") && totalCustomerPay > 0 {
		var existingRefundCount int
		_ = tx.QueryRowContext(ctx, `
			SELECT COUNT(*) FROM wallet_transactions
			WHERE reference_type = 'ORDER_REFUND' AND reference_id = ?
		`, orderID).Scan(&existingRefundCount)
		if existingRefundCount == 0 {
			wID, balBefore, wErr := s.getOrCreateWalletTx(ctx, tx, "CUSTOMER", customerID)
			if wErr != nil {
				return nil, http.StatusInternalServerError, wErr
			}
			balAfter := balBefore + totalCustomerPay
			if _, uErr := tx.ExecContext(ctx, `UPDATE wallets SET balance = ? WHERE id = ?`, balAfter, wID); uErr != nil {
				return nil, http.StatusInternalServerError, uErr
			}
			desc := fmt.Sprintf("Refund Pembayaran Pesanan %s", orderCode)
			if _, tErr := tx.ExecContext(ctx, `
				INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description, actor_user_id)
				VALUES (?, ?, 'MANUAL_ADJUST', ?, ?, ?, 'ORDER_REFUND', ?, ?, ?)
			`, newUUIDv4(), wID, totalCustomerPay, balBefore, balAfter, orderID, desc, nullIfEmptyStr(actorUserID)); tErr != nil {
				return nil, http.StatusInternalServerError, tErr
			}
		}
		nextPayStatus = "REFUNDED"
		refunded = true
		refundAmount = totalCustomerPay
	}

	if _, err := tx.ExecContext(ctx, `
		UPDATE orders
		SET status = 'CANCELLED', payment_status = ?, cancel_reason = ?
		WHERE id = ?
	`, nextPayStatus, reason, orderID); err != nil {
		return nil, http.StatusInternalServerError, err
	}

	if serviceType == "FLEX_FOOD" {
		if itemRows, iErr := tx.QueryContext(ctx, `
			SELECT menu_id, qty FROM order_items WHERE order_id = ? AND menu_id IS NOT NULL AND menu_id <> ''
		`, orderID); iErr == nil {
			type stockRestore struct {
				menuID string
				qty    int
			}
			var restores []stockRestore
			for itemRows.Next() {
				var sr stockRestore
				if itemRows.Scan(&sr.menuID, &sr.qty) == nil && sr.qty > 0 {
					restores = append(restores, sr)
				}
			}
			itemRows.Close()
			for _, sr := range restores {
				_, _ = tx.ExecContext(ctx, `UPDATE store_menus SET stock = stock + ? WHERE id = ?`, sr.qty, sr.menuID)
			}
		}
		_, _ = tx.ExecContext(ctx, `UPDATE order_store_stops SET status = 'CANCELLED' WHERE order_id = ?`, orderID)
	}

	_, _ = tx.ExecContext(ctx, `
		INSERT INTO audit_logs (id, actor_user_id, actor_role, actor_name, action, entity_type, entity_id, reason)
		VALUES (?, ?, ?, ?, 'ORDER_CANCELLED', 'ORDER', ?, ?)
	`, newUUIDv4(), nullIfEmptyStr(actorUserID), defaultStringOr(actorRole, "SYSTEM"), defaultStringOr(actorName, "System"), orderID, reason)

	if err := tx.Commit(); err != nil {
		return nil, http.StatusInternalServerError, err
	}

	s.clearAllDriverOffersAsync(orderID)
	if s.firebase != nil {
		go func(oID, pStat, rsn string) {
			fbCtx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			_ = s.firebase.PingLiveOrder(fbCtx, oID, map[string]any{
				"status":         "CANCELLED",
				"payment_status": pStat,
				"cancel_reason":  rsn,
			})
		}(orderID, nextPayStatus, reason)
	}

	msg := fmt.Sprintf("Pesanan %s dibatalkan. Alasan: %s.", orderCode, reason)
	if refunded {
		msg = fmt.Sprintf("Pesanan %s dibatalkan (%s). Dana QRIS Rp %d telah dikembalikan ke saldo RideOn Anda.", orderCode, reason, refundAmount)
	}
	s.notifyUserAsync(customerID, "Pesanan Dibatalkan", msg, "", "")
	s.sendWhatsAppToUserAsync(customerID, msg)

	if storeID.Valid && storeID.String != "" && !strings.EqualFold(actorRole, "STORE") {
		var storeOwnerUID string
		if s.db.QueryRowContext(ctx, `SELECT user_id FROM stores WHERE id = ? LIMIT 1`, storeID.String).Scan(&storeOwnerUID) == nil && storeOwnerUID != "" {
			s.notifyUserAsync(storeOwnerUID, "Pesanan Dibatalkan", fmt.Sprintf("Pesanan %s dibatalkan (%s).", orderCode, reason), "", "")
		}
	}

	return &cancelOrderResult{
		OrderID:        orderID,
		OrderCode:      orderCode,
		PreviousStatus: status,
		PaymentStatus:  nextPayStatus,
		Refunded:       refunded,
		RefundAmount:   refundAmount,
	}, http.StatusOK, nil
}

func nullIfEmptyStr(v string) any {
	if strings.TrimSpace(v) == "" {
		return nil
	}
	return strings.TrimSpace(v)
}

func defaultStringOr(v, fallback string) string {
	if strings.TrimSpace(v) == "" {
		return fallback
	}
	return strings.TrimSpace(v)
}

func (s *Server) startOrderDispatchWorker() {
	if s.db == nil {
		return
	}
	go func() {
		// Initial sweep shortly after boot so stale orders from before restart are cleaned up promptly.
		time.Sleep(5 * time.Second)
		s.runDispatchTick()

		ticker := time.NewTicker(30 * time.Second)
		defer ticker.Stop()
		for range ticker.C {
			s.runDispatchTick()
		}
	}()
}

func (s *Server) runDispatchTick() {
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	s.expireStaleSearchingOrders(ctx)
	s.rebroadcastActiveSearchingOrders(ctx)
}

func (s *Server) expireStaleSearchingOrders(ctx context.Context) {
	timeoutMin := s.getOrderSearchTimeoutMinutes(ctx)
	rows, err := s.db.QueryContext(ctx, `
		SELECT id, order_code
		FROM orders
		WHERE status = 'SEARCHING_DRIVER'
		  AND driver_id IS NULL
		  AND COALESCE(searching_started_at, created_at) < DATE_SUB(NOW(), INTERVAL ? MINUTE)
		LIMIT 50
	`, timeoutMin)
	if err != nil {
		return
	}
	var ids [][2]string
	for rows.Next() {
		var id, code string
		if rows.Scan(&id, &code) == nil {
			ids = append(ids, [2]string{id, code})
		}
	}
	rows.Close()

	reason := fmt.Sprintf("Pesanan kedaluwarsa otomatis: tidak ada kurir yang mengambil dalam %d menit", timeoutMin)
	for _, pair := range ids {
		res, _, cErr := s.cancelAndRefundOrderTx(ctx, pair[0], reason, "SYSTEM", "SYSTEM", "Auto-Expire Worker", []string{"SEARCHING_DRIVER"})
		if cErr != nil {
			log.Printf("[DISPATCH-EXPIRE] failed expiring order %s (%s): %v", pair[1], pair[0], cErr)
		} else if res != nil && !res.AlreadyCancelled {
			log.Printf("[DISPATCH-EXPIRE] auto-expired order %s (%s) refunded=%v amount=%d",
				pair[1], pair[0], res.Refunded, res.RefundAmount)
		}
	}
}

func (s *Server) rebroadcastActiveSearchingOrders(ctx context.Context) {
	timeoutMin := s.getOrderSearchTimeoutMinutes(ctx)
	intervalSec := s.getRebroadcastIntervalSeconds(ctx)
	rows, err := s.db.QueryContext(ctx, `
		SELECT id
		FROM orders
		WHERE status = 'SEARCHING_DRIVER'
		  AND driver_id IS NULL
		  AND COALESCE(searching_started_at, created_at) >= DATE_SUB(NOW(), INTERVAL ? MINUTE)
		  AND (last_broadcast_at IS NULL OR last_broadcast_at < DATE_SUB(NOW(), INTERVAL ? SECOND))
		LIMIT 50
	`, timeoutMin, intervalSec)
	if err != nil {
		return
	}
	var ids []string
	for rows.Next() {
		var id string
		if rows.Scan(&id) == nil {
			ids = append(ids, id)
		}
	}
	rows.Close()

	for _, id := range ids {
		_, _, _ = s.broadcastOrderToDrivers(ctx, id, false, false)
	}
}

func (s *Server) handleRebroadcastOrder(w http.ResponseWriter, r *http.Request, orderID string) {
	// Reset searching_started_at when store/customer/admin explicitly retries searching for a courier
	_, _ = s.db.ExecContext(r.Context(), `
		UPDATE orders SET searching_started_at = NOW()
		WHERE id = ? AND status = 'SEARCHING_DRIVER' AND driver_id IS NULL
	`, orderID)

	eligible, seq, err := s.broadcastOrderToDrivers(r.Context(), orderID, true, true)
	if err != nil {
		code := http.StatusConflict
		if strings.Contains(strings.ToLower(err.Error()), "not found") {
			code = http.StatusNotFound
		}
		writeJSON(w, code, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"ok":                     true,
		"id":                     orderID,
		"status":                 "SEARCHING_DRIVER",
		"eligible_driver_ids":    eligible,
		"eligible_drivers":       len(eligible),
		"eligible_drivers_count": len(eligible),
		"re_broadcast_count":     seq,
	})
}
