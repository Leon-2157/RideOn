package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	"io"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"unicode/utf8"
)

type shoppingLocation struct {
	Name  string  `json:"name"`
	Lat   float64 `json:"lat"`
	Lng   float64 `json:"lng"`
	Notes string  `json:"notes"`
}
type shoppingReceipt struct {
	Index      *int   `json:"location_index"`
	Actual     *int64 `json:"actual_amount"`
	Parking    *int64 `json:"parking_fee"`
	ReceiptURL string `json:"receipt_photo_url"`
	ParkingURL string `json:"parking_photo_url"`
	Notes      string `json:"notes"`
}

func validShopping(stops []shoppingLocation, items []orderItemInput, pickup string, lat, lng float64, extra int, estimate int64) bool {
	if len(stops) < 1 || len(stops) > 3 || extra != len(stops)-1 || len(items) > 100 || stops[0].Name != pickup || lat != stops[0].Lat || lng != stops[0].Lng {
		return false
	}
	seen := map[int]bool{}
	var sum int64
	for _, item := range items {
		if item.MenuID != nil || item.LocationIndex == nil || *item.LocationIndex < 0 || *item.LocationIndex >= len(stops) || strings.TrimSpace(item.Unit) == "" || utf8.RuneCountInString(item.Unit) > 32 || strings.TrimSpace(item.ItemName) == "" || utf8.RuneCountInString(item.ItemName) > 191 || utf8.RuneCountInString(item.Notes) > 255 || item.Variant != "" || len(item.Addons) > 0 || item.Qty <= 0 || item.Qty > 999 || item.UnitPrice < 0 || item.UnitPrice > 100000000 {
			return false
		}
		seen[*item.LocationIndex] = true
		sum += item.UnitPrice * int64(item.Qty)
	}
	for _, stop := range stops {
		if strings.TrimSpace(stop.Name) == "" || len(stop.Name) > 512 || len(stop.Notes) > 1024 {
			return false
		}
	}
	return len(seen) == len(stops) && estimate == sum
}
func (s *Server) orderRoute(ctx context.Context, stops []shoppingLocation, lat, lng, endLat, endLng float64) (float64, int, string) {
	if len(stops) == 0 {
		return s.estimateOSRMDistance(ctx, lat, lng, endLat, endLng)
	}
	source := "route"
	var km float64
	var minutes int
	for i, from := range stops {
		a, b := endLat, endLng
		if i+1 < len(stops) {
			a, b = stops[i+1].Lat, stops[i+1].Lng
		}
		if !validRideInputs("FLEX_SEND", "MOTOR", from.Lat, from.Lng, a, b, 0, 0, 0) {
			return 0, 0, ""
		}
		distance, duration, kind := s.estimateOSRMDistance(ctx, from.Lat, from.Lng, a, b)
		if kind != "route" {
			source = "approximate"
		}
		km += distance
		minutes += duration
	}
	return math.Round(km*100) / 100, minutes, source
}
func jsonValue(v any) string { raw, _ := json.Marshal(v); return string(raw) }

// Keep old rows in the same flat JSON array: the private media ACL uses
// JSON_CONTAINS on orders.receipts. Never accept archive tags from the driver.
type storedReceipt struct {
	shoppingReceipt
	RejectedVersion int64  `json:"rejected_version,omitempty"`
	RejectedTotal   *int64 `json:"rejected_total,omitempty"`
}

func splitReceipts(raw []byte) (current []shoppingReceipt, history []storedReceipt, err error) {
	var rows []storedReceipt
	if err = json.Unmarshal(raw, &rows); err != nil {
		return nil, nil, err
	}
	for _, row := range rows {
		if row.RejectedVersion > 0 {
			history = append(history, row)
		} else {
			current = append(current, row.shoppingReceipt)
		}
	}
	return current, history, nil
}

// Read the evidence and its version in the same SELECT, not a second poll.
const shoppingColumns = `,o.shopping_locations,o.receipts,o.receipt_status,o.proposed_total,o.extra_stop_fee`

type shoppingSnapshot struct {
	locations, receipts []byte
	status              sql.NullString
	proposed, fee       sql.NullInt64
}

func (s shoppingSnapshot) fields() map[string]any {
	data := map[string]any{"actual_reported": s.status.Valid, "receipt_status": nil, "proposed_total": nil}
	if s.locations != nil {
		data["shopping_locations"] = json.RawMessage(s.locations)
	}
	if s.receipts != nil {
		current, history, err := splitReceipts(s.receipts)
		if err == nil && len(history) > 0 {
			data["receipts"] = current
			data["receipt_history"] = history
		} else {
			data["receipts"] = json.RawMessage(s.receipts)
		}
	}
	if s.status.Valid {
		data["receipt_status"] = s.status.String
	}
	if s.proposed.Valid {
		data["proposed_total"] = s.proposed.Int64
	}
	if s.fee.Valid {
		data["extra_stop_fee"] = s.fee.Int64
	}
	return data
}
func (s *Server) handleFlexSendReceipt(w http.ResponseWriter, r *http.Request, id string) {
	var body struct {
		Receipts []shoppingReceipt `json:"receipts"`
		Version  *int64            `json:"order_version"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil || len(body.Receipts) == 0 || len(body.Receipts) > 3 {
		authError(w, 400, "Isi satu nota per lokasi")
		return
	}
	actor, ok := s.authenticatePrivateMedia(w, r)
	if !ok {
		return
	}
	if !actor.isDriver() {
		authError(w, 403, "Hanya driver yang ditugaskan")
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	defer tx.Rollback()
	if _, err = lockMediaOrderDriver(ctx, tx, id, actor.userID); err != nil {
		authError(w, 403, "Periksa penugasan")
		return
	}
	var count int
	var delivery, service, discount, estimate, total int64
	var status, receiptStatus string
	var version int64
	var previousTotal sql.NullInt64
	var existing []byte
	err = tx.QueryRowContext(ctx, `SELECT JSON_LENGTH(shopping_locations),delivery_fee,app_service_fee,discount_amount,
		talangan_est_amount,total_customer_pay,status,receipts,COALESCE(receipt_status,''),order_version,proposed_total
		FROM orders WHERE id=? AND service_type='FLEX_SEND' AND payment_method='CASH' AND payment_status='UNPAID'`, id).
		Scan(&count, &delivery, &service, &discount, &estimate, &total, &status, &existing, &receiptStatus, &version, &previousTotal)
	if err != nil || count != len(body.Receipts) {
		authError(w, 409, "Periksa jumlah lokasi dan status nota")
		return
	}
	if status != "DRIVER_AT_PICKUP" || (body.Version != nil && *body.Version != version) {
		authError(w, 409, "Periksa status dan versi pesanan terbaru")
		return
	}
	revision := receiptStatus == "REJECTED"
	payload := jsonValue(body.Receipts)
	if len(existing) > 0 || receiptStatus != "" {
		old, history, err := splitReceipts(existing)
		if err != nil || len(old) != count {
			authError(w, 409, "Nota sebelumnya tidak dapat diverifikasi")
			return
		}
		same := jsonValue(old) == payload
		// Legacy first submissions did not include a version. A replay must
		// never turn a rejection into a new proposal.
		if same && !revision && body.Version == nil && len(history) == 0 {
			writeJSON(w, 200, map[string]any{"id": id, "idempotent": true, "order_version": version})
			return
		}
		if !revision || !simulationEnabled() || body.Version == nil || !previousTotal.Valid || same {
			authError(w, 409, "Periksa penolakan dan perubahan nota terbaru")
			return
		}
		stored := make([]storedReceipt, 0, len(history)+2*count)
		for _, row := range body.Receipts {
			stored = append(stored, storedReceipt{shoppingReceipt: row})
		}
		for _, row := range old {
			stored = append(stored, storedReceipt{row, version, &previousTotal.Int64})
		}
		payload = jsonValue(append(stored, history...))
	}
	actual, parking, review, valid := s.checkSendReceipts(ctx, tx, id, actor.userID, body.Receipts)
	if !valid {
		authError(w, 400, "Periksa urutan, nominal dan bukti privat tiap lokasi")
		return
	}
	proposed := max(int64(0), delivery+service+actual+parking-discount)
	state := "CONFIRMED"
	var pending any
	if revision || actual > estimate || parking > 0 || review {
		state = "PENDING_APPROVAL"
		pending = proposed
	} else {
		total = proposed
	}
	first := body.Receipts[0]
	res, err := tx.ExecContext(ctx, `UPDATE orders SET receipts=?,receipt_status=?,proposed_total=?,talangan_actual_amount=?,parking_fee=?,
		total_customer_pay=?,receipt_photo_url=NULLIF(?,''),parking_photo_url=NULLIF(?,''),order_version=order_version+1
		WHERE id=? AND order_version=? AND (receipt_status IS NULL OR receipt_status='REJECTED') AND status='DRIVER_AT_PICKUP'`,
		payload, state, pending, actual, parking, total, first.ReceiptURL, first.ParkingURL, id, version)
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	if n, _ := res.RowsAffected(); n != 1 || tx.Commit() != nil {
		authError(w, 409, "Periksa ulang nota")
		return
	}
	writeJSON(w, 200, map[string]any{"id": id, "order_version": version + 1, "receipt_status": state, "total_customer_pay": total, "proposed_total": pending, "actual_reported": true, "talangan_actual_amount": actual, "parking_fee": parking})
}

// A valid upload reference alone does not prove that the image is still
// readable. Check the bounded image before accepting or approving a proposal.
func (s *Server) readableSendProof(url string) bool {
	root, err := s.privateMediaRoot()
	id := privateMediaIDFromURL(url)
	if err != nil || id == "" {
		return false
	}
	path := filepath.Join(root, id)
	info, err := os.Lstat(path)
	if err != nil || !info.Mode().IsRegular() || info.Size() > privateMediaMaxFile {
		return false
	}
	file, err := os.Open(path)
	if err != nil {
		return false
	}
	defer file.Close()
	if opened, err := file.Stat(); err != nil || !os.SameFile(info, opened) {
		return false
	}
	if _, err := privateMediaImageType(file); err != nil {
		return false
	}
	if _, err := file.Seek(0, io.SeekStart); err != nil {
		return false
	}
	_, _, err = image.Decode(io.LimitReader(file, privateMediaMaxFile))
	return err == nil
}

func (s *Server) checkSendReceipts(ctx context.Context, tx *sql.Tx, id, driverUser string, rows []shoppingReceipt) (actual, parking int64, review, valid bool) {
	seen := map[string]bool{}
	for i, row := range rows {
		if row.Index == nil || *row.Index != i || row.Actual == nil || row.Parking == nil || *row.Actual < 0 || *row.Actual > 1000000000 || *row.Parking < 0 || *row.Parking > 100000000 || len(row.Notes) > 1024 {
			return 0, 0, false, false
		}
		actual += *row.Actual
		parking += *row.Parking
		review = review || strings.TrimSpace(row.Notes) != ""
		for _, p := range []struct {
			url, purpose string
			amount       int64
		}{{row.ReceiptURL, "order_receipt", *row.Actual}, {row.ParkingURL, "order_parking", *row.Parking}} {
			if p.amount == 0 && p.url == "" {
				continue
			}
			if seen[p.url] || validatePrivateMediaReference(ctx, tx, p.url, p.purpose, driverUser, id) != nil || !s.readableSendProof(p.url) {
				return 0, 0, false, false
			}
			seen[p.url] = true
		}
	}
	return actual, parking, review, len(rows) > 0 && len(rows) <= 3
}

type receiptDecision struct {
	Version int64  `json:"order_version"`
	Total   *int64 `json:"proposed_total"`
}

func (d *receiptDecision) read(w http.ResponseWriter, r *http.Request) bool {
	if json.NewDecoder(r.Body).Decode(d) != nil || d.Total == nil || *d.Total < 0 || d.Version < 1 {
		authError(w, 400, "Periksa versi dan total")
		return false
	}
	return true
}

func (s *Server) approveReceipt(w http.ResponseWriter, r *http.Request, id string) {
	s.decideReceipt(w, r, id, true)
}

func (s *Server) decideReceipt(w http.ResponseWriter, r *http.Request, id string, approve bool) {
	if !approve && !simulationEnabled() {
		authError(w, 403, "Penolakan nota hanya tersedia di QA")
		return
	}
	owner, ok := s.orderCustomer(w, r)
	var body receiptDecision
	if !ok || !body.read(w, r) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	defer tx.Rollback()
	var raw []byte
	var driverUser string
	var count int
	var actual, parking, base int64
	var eligible bool
	err = tx.QueryRowContext(ctx, `SELECT o.receipts,COALESCE(d.user_id,''),COALESCE(JSON_LENGTH(o.shopping_locations),0),
		o.talangan_actual_amount,o.parking_fee,o.delivery_fee+o.app_service_fee-o.discount_amount,
		COALESCE(o.service_type='FLEX_SEND' AND o.status='DRIVER_AT_PICKUP' AND o.payment_method='CASH' AND o.payment_status='UNPAID'
		 AND o.receipt_status='PENDING_APPROVAL' AND o.order_version=? AND o.proposed_total=?,0)
		FROM orders o LEFT JOIN drivers d ON d.id=o.driver_id WHERE o.id=? AND o.customer_id=? FOR UPDATE`,
		body.Version, *body.Total, id, owner).Scan(&raw, &driverUser, &count, &actual, &parking, &base, &eligible)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 403, "Pesanan bukan milik akun ini")
		return
	}
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	if !eligible {
		authError(w, 409, "Periksa kembali nota terbaru")
		return
	}
	// Rejection must remain possible even if a proof has become unreadable.
	change := `receipt_status='REJECTED'`
	if approve {
		rows, _, err := splitReceipts(raw)
		a, p, _, valid := s.checkSendReceipts(ctx, tx, id, driverUser, rows)
		if err != nil || len(rows) != count || !valid || a != actual || p != parking || max(int64(0), base+a+p) != *body.Total {
			authError(w, 409, "Bukti atau total tidak sesuai. Periksa atau tolak nota.")
			return
		}
		change = `total_customer_pay=proposed_total,proposed_total=NULL,receipt_status='CONFIRMED'`
	}
	_, err = tx.ExecContext(ctx, `UPDATE orders SET `+change+`,order_version=order_version+1 WHERE id=?`, id)
	if err != nil || tx.Commit() != nil {
		authError(w, 500, "Keputusan nota belum terkonfirmasi")
		return
	}
	s.handleGetOrderDetail(w, r, id)
}

// An explicit QA request, not a deadline. Lock the order to deduplicate retries
// per requester and version, without changing the proposal or sharing proofs.
func (s *Server) escalateReceipt(w http.ResponseWriter, r *http.Request, id string) {
	if !simulationEnabled() {
		authError(w, 403, "Bantuan nota hanya tersedia di QA")
		return
	}
	claims := s.ticketClaims(w, r)
	var body receiptDecision
	if claims == nil || !body.read(w, r) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	defer tx.Rollback()
	var eligible bool
	err = tx.QueryRowContext(ctx, `SELECT COALESCE(o.service_type='FLEX_SEND' AND o.status='DRIVER_AT_PICKUP'
		AND o.payment_method='CASH' AND o.payment_status='UNPAID' AND o.receipt_status IN ('PENDING_APPROVAL','REJECTED')
		AND o.order_version=? AND o.proposed_total=?,0) FROM orders o LEFT JOIN drivers d ON d.id=o.driver_id
		WHERE o.id=? AND ((?='CUSTOMER' AND o.customer_id=?) OR (?='DRIVER' AND d.user_id=?)) FOR UPDATE`,
		body.Version, *body.Total, id, claims.Role, claims.UserID, claims.Role, claims.UserID).Scan(&eligible)
	if errors.Is(err, sql.ErrNoRows) {
		authError(w, 403, "Periksa pemilik atau penugasan pesanan")
		return
	}
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	if !eligible {
		authError(w, 409, "Periksa kembali nota terbaru")
		return
	}
	subject := fmt.Sprintf("QA FlexSend: tinjau nota versi %d", body.Version)
	var ticket string
	err = tx.QueryRowContext(ctx, `SELECT id FROM support_tickets WHERE order_id=? AND user_id=? AND channel='IN_APP' AND subject=? LIMIT 1`, id, claims.UserID, subject).Scan(&ticket)
	if errors.Is(err, sql.ErrNoRows) {
		ticket = newUUIDv4()
		_, err = tx.ExecContext(ctx, `INSERT INTO support_tickets (id,user_id,order_id,channel,sender_contact,subject,body,status)
			VALUES (?,?,?,'IN_APP','',?,'Mohon periksa kendala persetujuan nota FlexSend. Tidak ada otorisasi biaya.','OPEN')`, ticket, claims.UserID, id, subject)
	}
	if err != nil || tx.Commit() != nil {
		authError(w, 503, "Tiket nota belum terkonfirmasi")
		return
	}
	writeJSON(w, 200, map[string]any{"id": id, "order_version": body.Version, "ticket_id": ticket})
}
