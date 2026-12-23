package main

import (
	"context"
	"database/sql"
	"time"
)

const orderViewedDriverRating = `(SELECT ROUND(AVG(rr.driver_score),2)
	FROM ratings rr JOIN orders o ON o.id=rr.order_id AND o.customer_id=rr.customer_id AND o.driver_id=rr.driver_id
	WHERE rr.driver_id=d.id AND rr.verified_at IS NOT NULL AND rr.driver_score BETWEEN 1 AND 5 AND ` + rateableOrderSQL + `)`

// The order, eligibility and payment evidence come from the same SQL statement.
// Items are immutable checkout lines and are loaded together for the whole page.
const orderViewSelect = `SELECT o.id,o.order_code,o.service_type,o.customer_id,COALESCE(u.name,''),COALESCE(u.phone,''),
	COALESCE(o.driver_id,''),COALESCE(du.name,''),COALESCE(du.phone,''),COALESCE(du.avatar_url,''),
	COALESCE(d.vehicle_plate,''),COALESCE(d.vehicle_brand,''),
	CASE WHEN (o.` + activeOrderSQL + `) THEN ` + orderViewedDriverRating + ` END,
	o.driver_snapshot_id,o.driver_name_snapshot,o.driver_plate_snapshot,o.driver_brand_snapshot,
	COALESCE(o.store_id,''),COALESCE(st.store_name,''),COALESCE(st.address,''),COALESCE(st.logo_url,''),o.store_snapshot,
	o.vehicle_type,o.status,o.payment_method,o.payment_status,
	o.pickup_address,o.pickup_lat,o.pickup_lng,o.dropoff_address,o.dropoff_lat,o.dropoff_lng,
	o.distance_km,o.duration_min,o.extra_stops,o.delivery_fee,o.app_service_fee,o.items_subtotal,
	o.talangan_est_amount,o.talangan_actual_amount,o.parking_fee,o.discount_amount,
	o.platform_commission_driver,o.platform_commission_store,o.total_customer_pay,
	COALESCE(o.promo_code,''),COALESCE(o.notes,''),COALESCE(o.receipt_photo_url,''),COALESCE(o.parking_photo_url,''),
	COALESCE(o.pickup_code,''),o.offer_expires_at,o.created_at,o.completed_at,o.order_version,COALESCE(o.idempotency_key,''),
	(o.` + activeOrderSQL + `),` + orderZeroDueSQL + `,` + rateableOrderSQL + `,` + orderRatingColumns + shoppingColumns

const orderViewFrom = ` FROM orders o
	JOIN users u ON u.id=o.customer_id
	LEFT JOIN drivers d ON d.id=o.driver_id
	LEFT JOIN users du ON du.id=d.user_id
	LEFT JOIN stores st ON st.id=o.store_id
	LEFT JOIN ratings rt ON rt.order_id=o.id`

const refundCaseFrom = ` FROM order_refund_cases c
	LEFT JOIN order_refund_operations op ON op.payment_event_id=c.payment_event_id
	LEFT JOIN order_payment_inbox p ON p.event_id=c.payment_event_id AND p.order_id=c.order_id`

// A case label alone isn't proof. Read legacy full operations or an entirely
// confirmed set of parts, never a mixture, even when QA writers are disabled.
const refundCaseState = `CASE
	WHEN c.state IN ('PROCESSING','REVIEW') THEN c.state
	WHEN p.environment IN ('qa','test') AND p.received_amount>0 AND (
		(c.state='SUCCESS_SIMULATED' AND op.amount=p.received_amount AND NULLIF(op.simulator_reference,'') IS NOT NULL
		 AND op.confirmed_at IS NOT NULL AND NOT EXISTS(SELECT 1 FROM order_refund_parts rp WHERE rp.payment_event_id=c.payment_event_id))
		OR (op.payment_event_id IS NULL AND c.state IN ('PARTIAL_SIMULATED','SUCCESS_SIMULATED') AND
			(SELECT COUNT(*)>0 AND COUNT(*)=COUNT(IF(` + confirmedPartSQL + `,1,NULL)) AND MAX(rp.amount)<p.received_amount
			 AND IF(c.state='SUCCESS_SIMULATED',SUM(rp.amount)=p.received_amount,SUM(rp.amount)<p.received_amount)
			 FROM order_refund_parts rp WHERE rp.payment_event_id=c.payment_event_id))
	) THEN c.state ELSE 'UNKNOWN' END`

// An extra REVIEW payment may have been refunded while a legacy cancelled
// order still lacks a case for the original paid receipt. Never infer the latter.
// Preserve the historical receipt codes, prioritizing unresolved cases first.
const orderEvidenceSelect = `,cash.amount,cash.received_at,qr.received_amount,qr.received_at,
	(SELECT CASE
		WHEN p.user_id<>o.customer_id THEN 3
		WHEN c.state='SUCCESS_SIMULATED' AND o.status='CANCELLED' AND o.payment_status='PAID' AND NOT ` + orderZeroDueSQL + `
			AND NOT EXISTS(SELECT 1 FROM order_refund_cases paid WHERE paid.payment_event_id=qr.event_id AND paid.order_id=o.id) THEN 3
		ELSE FIELD(` + refundCaseState + `,'SUCCESS_SIMULATED','REVIEW','UNKNOWN','PROCESSING','PARTIAL_SIMULATED')
	 END AS refund_priority ` + refundCaseFrom + ` WHERE c.order_id=o.id ORDER BY FIELD(refund_priority,4,3,2,5,1) LIMIT 1)`

const orderEvidenceJoins = `
	LEFT JOIN order_cash_receipts cash ON o.payment_method='CASH' AND cash.order_id=o.id
		AND (o.driver_id IS NULL OR cash.driver_id=o.driver_id) AND cash.amount=o.total_customer_pay AND cash.amount>0
	LEFT JOIN order_payment_inbox qr ON o.payment_method='QRIS' AND qr.event_id=(
		SELECT p.event_id FROM order_payment_inbox p
		WHERE p.order_id=o.id AND p.disposition='APPLIED' AND p.user_id=o.customer_id
			AND p.environment IN ('qa','test') AND p.base_amount=o.total_customer_pay AND p.base_amount>0
			AND p.received_amount=p.payable_amount AND p.payable_amount>p.base_amount
		ORDER BY p.processed_at,p.event_id LIMIT 1)`

func orderViewQuery(evidence bool) string {
	if evidence {
		return orderViewSelect + orderEvidenceSelect + orderViewFrom + orderEvidenceJoins
	}
	return orderViewSelect + orderViewFrom
}

type orderView struct {
	id, code, service, customer, customerName, customerPhone                  string
	driver, driverName, driverPhone, driverAvatar, driverPlate, driverBrand   string
	driverRating                                                              *float64
	snapshotDriver, snapshotName, snapshotPlate, snapshotBrand, snapshotStore sql.NullString
	store, storeName, storeAddress, storeLogo                                 string
	vehicle, status, method, paid, pickup, dropoff                            string
	pickupLat, pickupLng, dropoffLat, dropoffLng, distance                    float64
	duration, stops                                                           int
	delivery, fee, subtotal, estimate, actual, parking, discount              int64
	driverCommission, storeCommission, total, version                         int64
	promo, notes, receiptPhoto, parkingPhoto, pickupCode, intent              string
	expires, completed                                                        sql.NullTime
	created                                                                   time.Time
	active, zeroDue, rateable                                                 bool
	rating                                                                    orderRating
	shopping                                                                  shoppingSnapshot
	cash, qr, refundRank                                                      sql.NullInt64
	cashAt, qrAt                                                              sql.NullTime
}

func scanOrderView(row interface{ Scan(...any) error }, evidence bool) (o orderView, err error) {
	fields := []any{&o.id, &o.code, &o.service, &o.customer, &o.customerName, &o.customerPhone,
		&o.driver, &o.driverName, &o.driverPhone, &o.driverAvatar, &o.driverPlate, &o.driverBrand, &o.driverRating,
		&o.snapshotDriver, &o.snapshotName, &o.snapshotPlate, &o.snapshotBrand,
		&o.store, &o.storeName, &o.storeAddress, &o.storeLogo, &o.snapshotStore,
		&o.vehicle, &o.status, &o.method, &o.paid, &o.pickup, &o.pickupLat, &o.pickupLng, &o.dropoff, &o.dropoffLat, &o.dropoffLng,
		&o.distance, &o.duration, &o.stops, &o.delivery, &o.fee, &o.subtotal, &o.estimate, &o.actual, &o.parking, &o.discount,
		&o.driverCommission, &o.storeCommission, &o.total, &o.promo, &o.notes, &o.receiptPhoto, &o.parkingPhoto,
		&o.pickupCode, &o.expires, &o.created, &o.completed, &o.version, &o.intent, &o.active, &o.zeroDue, &o.rateable}
	fields = append(fields, o.rating.destinations()...)
	fields = append(fields, &o.shopping.locations, &o.shopping.receipts, &o.shopping.status, &o.shopping.proposed, &o.shopping.fee)
	if evidence {
		fields = append(fields, &o.cash, &o.cashAt, &o.qr, &o.qrAt, &o.refundRank)
	}
	err = row.Scan(fields...)
	return
}

func (s *Server) readOrderViews(ctx context.Context, evidence bool, query string, args ...any) ([]orderView, error) {
	rows, err := s.db.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var views []orderView
	for rows.Next() {
		o, err := scanOrderView(rows, evidence)
		if err != nil {
			return nil, err
		}
		views = append(views, o)
	}
	return views, rows.Err()
}

func (s *Server) orderViewPayloads(ctx context.Context, orders []orderView, role string, receipt bool) ([]map[string]any, error) {
	ids := make([]string, len(orders))
	for i, o := range orders {
		ids[i] = o.id
	}
	itemsByOrder, err := s.fetchOrderItemsMap(ctx, ids)
	if err != nil {
		return nil, err
	}
	out := make([]map[string]any, 0, len(orders))
	for _, o := range orders {
		items := itemsByOrder[o.id]
		if items == nil {
			items = []map[string]any{}
		}
		view := o.fields(role, receipt)
		view["items"] = items
		out = append(out, view)
	}
	return out, nil
}

func orderViewTime(t sql.NullTime) any {
	if t.Valid && !t.Time.IsZero() {
		return t.Time.Format(time.RFC3339Nano)
	}
	return nil
}

func (o orderView) fields(role string, receipt bool) map[string]any {
	if role != "CUSTOMER" {
		o.intent = ""
	}
	if !o.active {
		o.driverName, o.driverPhone, o.driverAvatar, o.driverPlate, o.driverBrand, o.driverRating = "", "", "", "", "", nil
		o.storeName, o.storeAddress, o.storeLogo = "", "", ""
	}
	if o.snapshotDriver.Valid && (o.snapshotDriver.String == o.driver || (!o.active && o.driver == "")) {
		o.driverName, o.driverPlate, o.driverBrand = o.snapshotName.String, o.snapshotPlate.String, o.snapshotBrand.String
	}
	if o.snapshotStore.Valid {
		o.storeName, o.storeAddress = o.snapshotStore.String, o.pickup
	} else if o.service == "FLEX_FOOD" && (receipt || !o.active) {
		o.storeAddress = o.pickup
	}

	out := map[string]any{
		"id": o.id, "order_code": o.code, "service_type": o.service, "order_version": o.version, "idempotency_key": o.intent,
		"customer_id": o.customer, "customer_name": o.customerName, "customer_phone": o.customerPhone,
		"driver_id": o.driver, "driver_name": o.driverName, "driver_phone": o.driverPhone, "driver_avatar_url": o.driverAvatar,
		"driver_vehicle_plate": o.driverPlate, "driver_vehicle_brand": o.driverBrand, "driver_rating": o.driverRating,
		"store_id": o.store, "store_name": o.storeName, "store_address": o.storeAddress, "store_logo_url": o.storeLogo,
		"vehicle_type": o.vehicle, "status": o.status, "payment_method": o.method, "payment_status": o.paid,
		"pickup_address": o.pickup, "pickup_lat": o.pickupLat, "pickup_lng": o.pickupLng,
		"dropoff_address": o.dropoff, "dropoff_lat": o.dropoffLat, "dropoff_lng": o.dropoffLng,
		"distance_km": o.distance, "duration_min": o.duration, "extra_stops": o.stops,
		"delivery_fee": o.delivery, "app_service_fee": o.fee, "service_fee": o.fee, "items_subtotal": o.subtotal,
		"talangan_est_amount": o.estimate, "talangan_actual_amount": o.actual, "parking_fee": o.parking,
		"discount_amount": o.discount, "promo_code": o.promo, "notes": o.notes,
		"platform_commission_driver": o.driverCommission, "platform_commission_store": o.storeCommission, "total_customer_pay": o.total,
		"created_at": o.created.Format(time.RFC3339Nano), "offer_expires_at": orderViewTime(o.expires),
	}
	if o.service == "FLEX_SEND" {
		for k, v := range o.shopping.fields() {
			out[k] = v
		}
	}
	if !receipt {
		if role != "STORE" || !(o.status == "DRIVER_AT_PICKUP" || o.status == "DRIVER_ASSIGNED" || o.status == "SEARCHING_DRIVER") {
			o.pickupCode = ""
		}
		out["pickup_code"] = o.pickupCode
		out["rating_driver_score"], out["rating_store_score"], out["rating_comment"] = o.rating.driver.Int64, o.rating.store.Int64, o.rating.comment
		return out
	}

	out["completed_at"] = orderViewTime(o.completed)
	out["receipt_photo_url"], out["parking_photo_url"] = o.receiptPhoto, o.parkingPhoto
	if o.shopping.fee.Valid {
		out["extra_stop_fee"] = o.shopping.fee.Int64
	}
	if o.zeroDue {
		out["payment_outcome"] = "ZERO_DUE"
	}
	out["refund_status"] = o.refundStatus()
	if o.cash.Valid {
		out["payment_evidence"] = map[string]any{"source": "CASH_RECEIPT", "received_amount": o.cash.Int64, "received_at": orderViewTime(o.cashAt)}
	} else if o.qr.Valid {
		// Inbox timestamps are stored as UTC DATETIME, not local-session TIMESTAMP.
		at := o.qrAt.Time
		at = time.Date(at.Year(), at.Month(), at.Day(), at.Hour(), at.Minute(), at.Second(), at.Nanosecond(), time.UTC)
		out["payment_evidence"] = map[string]any{"source": "QRIS_INBOX", "base_amount": o.total,
			"received_amount": o.qr.Int64, "unique_code": o.qr.Int64 - o.total, "received_at": at.Format(time.RFC3339Nano), "simulated": true}
	}
	if role == "CUSTOMER" {
		o.rating.addFields(out)
		driver, store := ratingTargets(o.rateable && !o.rating.id.Valid, o.service, o.driver, o.store)
		out["can_rate"], out["can_rate_driver"], out["can_rate_store"] = driver || store, driver, store
		if o.service == "FLEX_SEND" {
			reported := o.shopping.status.String == "PENDING_APPROVAL" || o.shopping.status.String == "CONFIRMED"
			out["actual_reported"] = reported
			if !reported {
				// A legacy nonzero amount can be shown as recorded, but a default zero is
				// unknown without a C06 report. Do not substitute the estimate.
				if o.actual == 0 {
					out["talangan_actual_amount"] = nil
				}
				if o.parking == 0 {
					out["parking_fee"] = nil
				}
			}
		}
	} else {
		out["rating_driver_score"], out["rating_store_score"], out["rating_comment"] = o.rating.driver.Int64, o.rating.store.Int64, o.rating.comment
	}
	return out
}

func (o orderView) refundStatus() any {
	switch o.refundRank.Int64 {
	case 1:
		return "SUCCESS_SIMULATED"
	case 2:
		return "REVIEW"
	case 3:
		return "UNKNOWN"
	case 4:
		return "PROCESSING"
	case 5:
		return "PARTIAL_SIMULATED"
	}
	if o.paid == "REFUNDED" || (o.status == "CANCELLED" && o.paid == "PAID" && !o.zeroDue) {
		return "UNKNOWN"
	}
	return nil
}
