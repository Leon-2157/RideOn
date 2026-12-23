package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strings"
)

const maxCallSDP = 24 * 1024

var (
	callOrderID   = regexp.MustCompile(`^[a-zA-Z0-9_-]{1,36}$`)
	callAttemptID = regexp.MustCompile(`^[a-f0-9]{32}$`)
	qaOrderCalls  = orderCallStore{entries: make(map[string]*orderCallAttempt)}
)

// This is signaling only. It does not dispatch push notifications or perform media I/O.
func (s *Server) handleOrderCall(w http.ResponseWriter, r *http.Request, orderID string) {
	w.Header().Set("Cache-Control", "no-store")
	if os.Getenv("APP_ENV") != "qa" || os.Getenv("RIDEON_C09_CALL_QA") != "1" {
		writeCallError(w, http.StatusNotFound)
		return
	}
	if r.Method != http.MethodGet && r.Method != http.MethodPost {
		w.Header().Set("Allow", "GET, POST")
		writeCallError(w, http.StatusMethodNotAllowed)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), callDBTimeout)
	defer cancel()
	r = r.WithContext(ctx)
	claims, err := s.extractClaims(r)
	if err != nil || claims.UserID == "" {
		writeCallError(w, http.StatusUnauthorized)
		return
	}
	if claims.Role != "CUSTOMER" && claims.Role != "DRIVER" {
		writeCallError(w, http.StatusForbidden)
		return
	}
	request, ok := decodeOrderCall(w, r)
	if !ok || !callOrderID.MatchString(orderID) {
		writeCallError(w, http.StatusBadRequest)
		return
	}
	if s.db == nil {
		writeCallError(w, http.StatusServiceUnavailable)
		return
	}

	// Hold the order row through the in-memory operation so completion or a
	// transfer cannot race an authorization check with publication of signaling.
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		writeCallError(w, http.StatusServiceUnavailable)
		return
	}
	defer tx.Rollback()
	var pair orderCallPair
	var state, service, customerRole, customerStatus, driverRole, driverStatus string
	err = tx.QueryRowContext(ctx, `SELECT o.id, o.customer_id, d.id, d.user_id,
		COALESCE(UNIX_TIMESTAMP(o.accepted_at), 0),
		c.session_version, u.session_version, o.status, o.service_type,
		c.role, c.status, u.role, u.status
		FROM orders o JOIN users c ON c.id=o.customer_id
		JOIN drivers d ON d.id=o.driver_id JOIN users u ON u.id=d.user_id
		WHERE o.id=? FOR UPDATE`, orderID).Scan(&pair.orderID, &pair.customerID,
		&pair.driverID, &pair.driverUserID, &pair.assignedAt,
		&pair.customerSession, &pair.driverSession, &state, &service,
		&customerRole, &customerStatus, &driverRole, &driverStatus)
	if errors.Is(err, sql.ErrNoRows) {
		writeCallError(w, http.StatusForbidden)
		return
	}
	if err != nil || ctx.Err() != nil {
		writeCallError(w, http.StatusServiceUnavailable)
		return
	}
	if pair.orderID != orderID || !pair.permits(claims.Role, claims.UserID, claims.SessionVersion) {
		writeCallError(w, http.StatusForbidden)
		return
	}
	if customerRole != "CUSTOMER" || customerStatus != "ACTIVE" || driverRole != "DRIVER" || driverStatus != "ACTIVE" || !callableOrder(service, state) {
		qaOrderCalls.drop(orderID)
		writeCallError(w, http.StatusForbidden)
		return
	}
	view, code := qaOrderCalls.apply(pair, claims.Role, request)
	// There are no database mutations; release the lock before writing the response.
	_ = tx.Rollback()
	if code != http.StatusOK {
		writeCallError(w, code)
		return
	}
	writeJSON(w, code, map[string]any{"call": view})
}

func callableOrder(service, status string) bool {
	switch service {
	case "FLEX_FOOD", "RIDE_MOTOR", "RIDE_MOBIL", "FLEX_SEND":
	default:
		return false
	}
	switch status {
	case "DRIVER_ASSIGNED", "DRIVER_AT_PICKUP", "IN_TRANSIT", "DELIVERED":
		return true
	}
	return false
}

type orderCallRequest struct {
	Action      string                `json:"action"`
	ID          string                `json:"call_id"`
	Description *orderCallDescription `json:"description"`
}

type orderCallDescription struct {
	Type string `json:"type"`
	SDP  string `json:"sdp"`
}

func decodeOrderCall(w http.ResponseWriter, r *http.Request) (orderCallRequest, bool) {
	q, err := url.ParseQuery(r.URL.RawQuery)
	if err != nil {
		return orderCallRequest{}, false
	}
	if r.Method == http.MethodGet {
		if len(q) == 0 {
			return orderCallRequest{}, true
		}
		ids := q["call_id"]
		if len(q) == 1 && len(ids) == 1 && callAttemptID.MatchString(ids[0]) {
			return orderCallRequest{ID: ids[0]}, true
		}
		return orderCallRequest{}, false
	}
	var request orderCallRequest
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 32*1024))
	d.DisallowUnknownFields()
	if len(q) != 0 || d.Decode(&request) != nil || d.Decode(new(any)) != io.EOF {
		return request, false
	}
	if request.Action == "start" {
		return request, request.ID == "" && request.Description == nil
	}
	if !callAttemptID.MatchString(request.ID) {
		return request, false
	}
	switch request.Action {
	case "offer", "answer":
		desc := request.Description
		return request, desc != nil && desc.Type == request.Action && len(desc.SDP) <= maxCallSDP && strings.TrimSpace(desc.SDP) != ""
	case "accept", "reject", "end":
		return request, request.Description == nil
	}
	return request, false
}

func writeCallError(w http.ResponseWriter, code int) {
	message := "Call signaling unavailable"
	switch code {
	case http.StatusUnauthorized:
		message = "Valid session required"
	case http.StatusForbidden:
		message = "No active call access for this order"
	case http.StatusConflict:
		message = "Call attempt no longer available or already in progress"
	case http.StatusBadRequest:
		message = "Invalid call request"
	}
	writeJSON(w, code, map[string]any{"error": message})
}
