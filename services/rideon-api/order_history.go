package main

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"
)

const orderHistoryDefaultLimit = 20
const orderHistoryMaxLimit = 100

type orderHistoryFilter struct {
	owner, scope, service string
	limit                 int
	before                orderHistoryCursor
}

type orderHistoryCursor struct {
	Owner, Scope, Service, ID string
	Created                   time.Time
}

func parseOrderHistoryFilter(values url.Values, owner string) (orderHistoryFilter, error) {
	f := orderHistoryFilter{
		owner: owner, scope: strings.ToUpper(strings.TrimSpace(values.Get("scope"))),
		service: strings.ToUpper(strings.TrimSpace(values.Get("service"))), limit: orderHistoryDefaultLimit,
	}
	switch f.scope {
	case "":
		f.scope = "ALL"
	case "ALL", "ACTIVE", "HISTORY":
	default:
		return f, errors.New("Scope riwayat tidak valid")
	}
	switch f.service {
	case "", "FLEX_RIDE", "FLEX_FOOD", "FLEX_SEND":
	default:
		return f, errors.New("Layanan riwayat tidak valid")
	}
	if values.Has("limit") {
		n, err := strconv.Atoi(values.Get("limit"))
		if err != nil || n < 1 || n > orderHistoryMaxLimit {
			return f, errors.New("Limit riwayat harus antara 1 dan 100")
		}
		f.limit = n
	}
	if raw := values.Get("cursor"); raw != "" {
		if len(raw) > 1024 {
			return f, errors.New("Cursor riwayat tidak valid")
		}
		decoded, err := base64.RawURLEncoding.DecodeString(raw)
		if err != nil || json.Unmarshal(decoded, &f.before) != nil || f.before.Created.IsZero() ||
			f.before.ID == "" || utf8.RuneCountInString(f.before.ID) > 36 || f.before.Owner != f.owner ||
			f.before.Scope != f.scope || f.before.Service != f.service {
			return f, errors.New("Cursor riwayat tidak valid untuk filter atau sesi ini")
		}
	}
	return f, nil
}

func (f orderHistoryFilter) cursor(last orderView) (string, error) {
	raw, err := json.Marshal(orderHistoryCursor{
		Owner: f.owner, Scope: f.scope, Service: f.service, ID: last.id, Created: last.created,
	})
	return base64.RawURLEncoding.EncodeToString(raw), err
}

func (f orderHistoryFilter) query() (string, []any) {
	q, args := orderViewQuery(true)+` WHERE o.customer_id=?`, []any{f.owner}
	switch f.scope {
	case "ACTIVE":
		q += ` AND o.` + activeOrderSQL
	case "HISTORY":
		q += ` AND NOT (o.` + activeOrderSQL + `)`
	}
	switch f.service {
	case "FLEX_RIDE":
		q += ` AND o.service_type IN ('RIDE_MOTOR','RIDE_MOBIL')`
	case "FLEX_FOOD", "FLEX_SEND":
		q += ` AND o.service_type=?`
		args = append(args, f.service)
	}
	if f.before.ID != "" {
		q += ` AND (o.created_at < ? OR (o.created_at = ? AND o.id < ?))`
		// Compare the original MySQL wall time, preserving fractional seconds and
		// avoiding a time-zone conversion between decoding the cursor and binding it.
		created := f.before.Created.Format("2006-01-02 15:04:05.999999")
		args = append(args, created, created, f.before.ID)
	}
	return q + ` ORDER BY o.created_at DESC, o.id DESC LIMIT ?`, append(args, f.limit+1)
}

func (s *Server) handleOrderHistory(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	owner, ok := s.orderCustomer(w, r)
	if !ok {
		return
	}
	filter, err := parseOrderHistoryFilter(r.URL.Query(), owner)
	if err != nil {
		authError(w, 400, err.Error())
		return
	}
	q, args := filter.query()
	ctx := r.Context()
	views, err := s.readOrderViews(ctx, true, q, args...)
	if err != nil {
		authError(w, 500, "Gagal membaca riwayat pesanan")
		return
	}
	var next any
	if len(views) > filter.limit {
		views = views[:filter.limit]
		cursor, err := filter.cursor(views[len(views)-1])
		if err != nil {
			authError(w, 500, "Gagal membaca halaman riwayat berikutnya")
			return
		}
		next = cursor
	}
	orders, err := s.orderViewPayloads(ctx, views, "CUSTOMER", true)
	if err != nil {
		authError(w, 500, "Gagal membaca rincian pesanan")
		return
	}
	writeJSON(w, 200, map[string]any{"orders": orders, "next_cursor": next})
}
