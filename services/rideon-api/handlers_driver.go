package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"
)

func (s *Server) handleDriverSubtree(w http.ResponseWriter, r *http.Request) {
	path := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/drivers/"), "/")
	parts := strings.Split(path, "/")
	switch {
	case len(parts) == 1 && parts[0] != "" && r.Method == http.MethodGet:
		s.handleGetDriverProfile(w, r, parts[0])
	case len(parts) == 2 && parts[1] == "status" && (r.Method == http.MethodPatch || r.Method == http.MethodPut || r.Method == http.MethodPost):
		s.handleUpdateDriverStatus(w, r, parts[0])
	case len(parts) == 2 && parts[1] == "tracking" && r.Method == http.MethodPost:
		s.handleDriverTracking(w, r, parts[0])
	default:
		authError(w, 404, "Endpoint tidak ditemukan")
	}
}

func (s *Server) handleGetDriverProfile(w http.ResponseWriter, r *http.Request, driverID string) {
	claims, err := s.extractClaims(r)
	if err != nil {
		authError(w, 401, "Masuk untuk membaca profil driver")
		return
	}
	var id, owner, name, email, phone, status, vehicle, brand, plate string
	var online bool
	var cash, trips, balance int64
	var rating float64
	err = s.db.QueryRowContext(r.Context(), `SELECT d.id,d.user_id,u.name,COALESCE(u.email,''),COALESCE(u.phone,''),u.status,
	 d.vehicle_type,d.vehicle_brand,d.vehicle_plate,COALESCE(d.is_online=1 AND d.`+driverLeaseSQL+` AND u.status='ACTIVE',0),
	 d.cash_float_amount,d.total_trips,d.rating_avg,COALESCE(w.balance,0)
	 FROM drivers d JOIN users u ON u.id=d.user_id LEFT JOIN wallets w ON w.owner_type='DRIVER' AND w.owner_id=d.id
	 WHERE (d.id=? OR d.user_id=?) AND (?='ADMIN' OR d.user_id=?) LIMIT 1`, driverID, driverID, claims.Role, claims.UserID).
		Scan(&id, &owner, &name, &email, &phone, &status, &vehicle, &brand, &plate, &online, &cash, &trips, &rating, &balance)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 404, "Driver tidak ditemukan")
		return
	}
	if err != nil {
		authError(w, 503, "Profil driver tidak tersedia")
		return
	}
	writeJSON(w, 200, map[string]any{"driver": map[string]any{
		"id": id, "user_id": owner, "name": name, "email": email, "phone": phone, "user_status": status, "vehicle_type": vehicle,
		"vehicle_brand": brand, "vehicle_plate": plate, "is_online": online, "cash_float_amount": cash, "total_trips": trips, "rating_avg": rating, "wallet_balance": balance,
	}})
}

func (s *Server) handleUpdateDriverStatus(w http.ResponseWriter, r *http.Request, driverID string) {
	claims, err := s.extractClaims(r)
	if err != nil {
		authError(w, 401, "Masuk untuk memperbarui status driver")
		return
	}
	var body struct {
		IsOnline        *bool    `json:"is_online"`
		CashFloatAmount *int64   `json:"cash_float_amount"`
		LastLat         *float64 `json:"last_lat"`
		LastLng         *float64 `json:"last_lng"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&body) != nil || (body.CashFloatAmount != nil && *body.CashFloatAmount < 0) {
		authError(w, 400, "Status atau jumlah talangan tidak valid")
		return
	}
	if body.LastLat != nil || body.LastLng != nil {
		authError(w, 422, "Lokasi perlu waktu GPS dan penugasan aktif")
		return
	}
	ctx := r.Context()
	if !s.activeSession(ctx, claims) {
		authError(w, 403, "Akun tidak aktif")
		return
	}
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err != nil {
		authError(w, 503, "Status driver tidak tersedia")
		return
	}
	defer tx.Rollback()
	var id, owner, status string
	var online bool
	var cash int64
	var heartbeat sql.NullInt64
	err = tx.QueryRowContext(ctx, `SELECT d.id,d.user_id,u.status,d.is_online,d.cash_float_amount,d.tracking_heartbeat_ms
	 FROM drivers d JOIN users u ON u.id=d.user_id WHERE d.id=? OR d.user_id=? LIMIT 1 FOR UPDATE`, driverID, driverID).
		Scan(&id, &owner, &status, &online, &cash, &heartbeat)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 404, "Driver tidak ditemukan")
		return
	}
	if err != nil {
		authError(w, 503, "Status driver tidak tersedia")
		return
	}
	if claims.Role != "ADMIN" && claims.Role != "OWNER" && (claims.Role != "DRIVER" || claims.UserID != owner) {
		authError(w, 403, "Driver tidak sesuai")
		return
	}
	if status != "ACTIVE" {
		authError(w, 403, "Akun driver masih dalam proses verifikasi Admin")
		return
	}
	wasOnline := online
	clear := body.IsOnline != nil && (!*body.IsOnline || !online)
	now := time.Now().UnixMilli()
	if body.IsOnline != nil {
		online = *body.IsOnline
		heartbeat = sql.NullInt64{Int64: now, Valid: true}
	}
	if body.CashFloatAmount != nil {
		cash = *body.CashFloatAmount
	}
	_, err = tx.ExecContext(ctx, `UPDATE drivers SET is_online=?,cash_float_amount=?,tracking_heartbeat_ms=?,
	 tracking_order_id=IF(?,NULL,tracking_order_id),tracking_position_ms=IF(?,NULL,tracking_position_ms),
	 tracking_lat=IF(?,NULL,tracking_lat),tracking_lng=IF(?,NULL,tracking_lng) WHERE id=?`, online, cash, heartbeat, clear, clear, clear, clear, id)
	if err != nil || tx.Commit() != nil {
		authError(w, 503, "Gagal menyimpan status driver")
		return
	}
	if !wasOnline && online {
		s.recordDriverOnlineSession(ctx, id)
	} else if wasOnline && !online {
		s.recordDriverOfflineSession(ctx, id)
	}
	writeJSON(w, 200, map[string]any{"id": id, "is_online": online && heartbeat.Valid && heartbeat.Int64+driverLeaseMS > now, "cash_float_amount": cash, "status": status})
}

func (s *Server) recordDriverOnlineSession(ctx context.Context, driverID string) {
	now := time.Now()
	isoWeekday := int(now.Weekday())
	if isoWeekday == 0 {
		isoWeekday = 7
	}
	status := "HADIR"
	var schedStart string
	if err := s.db.QueryRowContext(ctx, `
		SELECT start_time FROM driver_schedules
		WHERE driver_id = ? AND day_of_week = ? AND is_active = 1
		LIMIT 1
	`, driverID, isoWeekday).Scan(&schedStart); err == nil && schedStart != "" {
		if parsed, pErr := time.Parse("15:04", schedStart); pErr == nil {
			deadline := time.Date(now.Year(), now.Month(), now.Day(), parsed.Hour(), parsed.Minute(), 0, 0, now.Location()).Add(15 * time.Minute)
			if now.After(deadline) {
				status = "TERLAMBAT"
			}
		}
	}
	_, _ = s.db.ExecContext(ctx, `
		INSERT INTO driver_attendance_logs (id, driver_id, attendance_date, online_at, status, notes)
		VALUES (?, ?, CURDATE(), NOW(), ?, 'Auto check-in dari Radar Driver')
	`, newUUIDv4(), driverID, status)
}

func (s *Server) recordDriverOfflineSession(ctx context.Context, driverID string) {
	_, _ = s.db.ExecContext(ctx, `
		UPDATE driver_attendance_logs
		SET offline_at = NOW(),
		    duration_minutes = GREATEST(0, TIMESTAMPDIFF(MINUTE, online_at, NOW()))
		WHERE driver_id = ? AND offline_at IS NULL
		ORDER BY online_at DESC
		LIMIT 1
	`, driverID)
}
