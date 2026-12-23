package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"math"
	"net/http"
	"os"
	"time"
)

const (
	driverLeaseMS = 45000
	gpsMaxAgeMS   = 120000
	// Legacy online flags have no proof that the driver is still connected.
	driverLeaseSQL   = `tracking_heartbeat_ms > (UNIX_TIMESTAMP(NOW(3))*1000 - 45000)`
	trackingStatuses = `('DRIVER_ASSIGNED','DRIVER_AT_PICKUP','IN_TRANSIT')`
)

func ensureDriverTrackingSchema(db *sql.DB) error {
	for _, column := range []struct{ name, typ string }{
		{"tracking_heartbeat_ms", "BIGINT NULL"}, {"tracking_position_ms", "BIGINT NULL"},
		{"tracking_order_id", "VARCHAR(36) NULL"}, {"tracking_lat", "DECIMAL(10,7) NULL"}, {"tracking_lng", "DECIMAL(10,7) NULL"},
	} {
		var n int
		if err := db.QueryRow(`SELECT COUNT(*) FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name='drivers' AND column_name=?`, column.name).Scan(&n); err != nil {
			return err
		}
		if n == 0 {
			if _, err := db.Exec(`ALTER TABLE drivers ADD COLUMN ` + column.name + ` ` + column.typ); err != nil {
				return err
			}
		}
	}
	return nil
}

func trackingStatus(status string) bool {
	return status == "DRIVER_ASSIGNED" || status == "DRIVER_AT_PICKUP" || status == "IN_TRANSIT"
}

func trackingTime(ms int64) string { return time.UnixMilli(ms).UTC().Format(time.RFC3339Nano) }

func (s *Server) handleOrderTracking(w http.ResponseWriter, r *http.Request, orderID string) {
	role, owner := s.orderActor(w, r)
	if role == "" {
		return
	}
	if role != "CUSTOMER" {
		authError(w, 403, "Pelacakan hanya tersedia untuk pemilik pesanan")
		return
	}
	var driver, status, positionOrder string
	var version, assignedMS int64
	var online, active bool
	var heartbeat, observed sql.NullInt64
	var lat, lng sql.NullFloat64
	err := s.db.QueryRowContext(r.Context(), `SELECT o.status,o.order_version,COALESCE(o.driver_id,''),
	  COALESCE(CAST(UNIX_TIMESTAMP(o.accepted_at)*1000 AS SIGNED),0),
	  COALESCE(d.is_online,0),COALESCE(u.status='ACTIVE',0),d.tracking_heartbeat_ms,d.tracking_position_ms,
	  COALESCE(d.tracking_order_id,''),d.tracking_lat,d.tracking_lng
	  FROM orders o LEFT JOIN drivers d ON o.driver_id=d.id LEFT JOIN users u ON u.id=d.user_id
	  WHERE o.id=? AND o.customer_id=?`, orderID, owner).
		Scan(&status, &version, &driver, &assignedMS, &online, &active, &heartbeat, &observed, &positionOrder, &lat, &lng)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 404, "Pesanan tidak ditemukan")
		return
	}
	if err != nil {
		authError(w, 503, "Pelacakan tidak tersedia")
		return
	}
	now := time.Now().UnixMilli()
	out := map[string]any{"order_id": orderID, "customer_id": owner, "driver_id": driver,
		"order_version": version, "status": status, "server_time": trackingTime(now), "presence": "UNKNOWN"}
	if driver != "" && trackingStatus(status) && heartbeat.Valid {
		until := heartbeat.Int64 + driverLeaseMS
		switch {
		case online && active && until > now:
			out["presence"] = "ONLINE"
			out["presence_expires_at"] = trackingTime(until)
			expires := min(until, observed.Int64+gpsMaxAgeMS)
			if positionOrder == orderID && assignedMS > 0 && observed.Valid && observed.Int64 >= assignedMS &&
				observed.Int64 <= now && lat.Valid && lng.Valid {
				if expires <= now {
					out["location_status"] = "STALE"
				} else {
					out["location"] = map[string]any{"lat": lat.Float64, "lng": lng.Float64,
						"observed_at": trackingTime(observed.Int64), "expires_at": trackingTime(expires)}
				}
			}
		default:
			out["presence"] = "OFFLINE"
			out["presence_expires_at"] = trackingTime(now + driverLeaseMS)
		}
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, 200, out)
}

type driverFix struct {
	OrderID    string    `json:"order_id"`
	Lat        *float64  `json:"lat"`
	Lng        *float64  `json:"lng"`
	Accuracy   *float64  `json:"accuracy_m"`
	ObservedAt time.Time `json:"observed_at"`
}

func (f *driverFix) valid(now int64) bool {
	if f.OrderID == "" || len(f.OrderID) > 36 || f.Lat == nil || f.Lng == nil || f.Accuracy == nil {
		return false
	}
	ms := f.ObservedAt.UnixMilli()
	return math.Abs(*f.Lat) <= 90 && math.Abs(*f.Lng) <= 180 && (*f.Lat != 0 || *f.Lng != 0) &&
		*f.Accuracy > 0 && *f.Accuracy <= 50 && ms <= now && ms > now-gpsMaxAgeMS
}

func (s *Server) handleDriverTracking(w http.ResponseWriter, r *http.Request, driverID string) {
	role, actor := s.orderActor(w, r)
	if role == "" {
		return
	}
	if role != "DRIVER" || actor != driverID {
		authError(w, 403, "Driver tidak sesuai")
		return
	}
	var body struct {
		Location *driverFix `json:"location"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&body) != nil {
		authError(w, 400, "Format pelacakan tidak valid")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		authError(w, 503, "Pelacakan tidak tersedia")
		return
	}
	defer tx.Rollback()
	var online bool
	var last sql.NullInt64
	var lastOrder string
	err = tx.QueryRowContext(ctx, `SELECT d.is_online AND u.status='ACTIVE',d.tracking_position_ms,COALESCE(d.tracking_order_id,'')
	 FROM drivers d JOIN users u ON u.id=d.user_id WHERE d.id=? FOR UPDATE`, driverID).Scan(&online, &last, &lastOrder)
	if err != nil {
		authError(w, 503, "Pelacakan tidak tersedia")
		return
	}
	if !online {
		authError(w, 409, "Aktifkan status online dari Radar")
		return
	}
	now := time.Now().UnixMilli()
	var stored bool
	if fix := body.Location; fix != nil {
		if !fix.valid(now) {
			authError(w, 422, "Lokasi tidak mutakhir atau tidak akurat")
			return
		}
		ms := fix.ObservedAt.UnixMilli()
		var valid bool
		err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM orders WHERE id=? AND driver_id=?
		  AND status IN `+trackingStatuses+` AND accepted_at IS NOT NULL AND UNIX_TIMESTAMP(accepted_at)*1000<=?)`, fix.OrderID, driverID, ms).Scan(&valid)
		if err != nil {
			authError(w, 503, "Pelacakan tidak tersedia")
			return
		}
		if !valid {
			authError(w, 409, "Penugasan tidak cocok dengan lokasi")
			return
		}
		if !last.Valid || lastOrder != fix.OrderID || ms > last.Int64 {
			_, err = tx.ExecContext(ctx, `UPDATE drivers SET tracking_order_id=?,tracking_position_ms=?,tracking_lat=?,tracking_lng=? WHERE id=?`, fix.OrderID, ms, *fix.Lat, *fix.Lng, driverID)
			if err != nil {
				authError(w, 503, "Pelacakan tidak tersedia")
				return
			}
			stored = true
		}
	}
	if _, err = tx.ExecContext(ctx, `UPDATE drivers SET tracking_heartbeat_ms=? WHERE id=?`, now, driverID); err != nil || tx.Commit() != nil {
		authError(w, 503, "Pelacakan tidak tersedia")
		return
	}
	if stored && s.scopedOrderHintsEnabled() {
		go func(id string) {
			ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
			defer cancel()
			s.publishOrderTrackingHint(ctx, id)
		}(body.Location.OrderID)
	}
	writeJSON(w, 200, map[string]any{"presence_expires_at": trackingTime(now + driverLeaseMS), "location_updated": stored})
}

func (s *Server) scopedOrderHintsEnabled() bool {
	return os.Getenv("APP_ENV") == "production" && os.Getenv("ENABLE_SCOPED_ORDER_HINTS") == "true" && s.firebase.IsEnabled()
}

// Publish only invalidation metadata. Firebase clients never use this to authorize a read or apply a status.
func (s *Server) publishOrderTrackingHint(ctx context.Context, orderID string) {
	if !s.scopedOrderHintsEnabled() {
		return
	}
	var owner, driver string
	var version int64
	if s.db.QueryRowContext(ctx, `SELECT customer_id,COALESCE(driver_id,''),order_version FROM orders WHERE id=?`, orderID).Scan(&owner, &driver, &version) != nil {
		return
	}
	_ = s.firebase.SetRTDB(ctx, "order_tracking_hints/"+owner+"/"+orderID, map[string]any{
		"customer_id": owner, "order_id": orderID, "driver_id": driver, "order_version": version, "emitted_at": time.Now().UnixMilli(),
	})
}
