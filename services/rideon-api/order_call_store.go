package main

import (
	"crypto/rand"
	"encoding/hex"
	"net/http"
	"sync"
	"time"
)

const (
	callDBTimeout    = 2 * time.Second
	callPrepareTTL   = 30 * time.Second
	callRingTTL      = 45 * time.Second
	callAnsweringTTL = 30 * time.Second
	callAnsweredTTL  = 5 * time.Minute
	callTerminalTTL  = 15 * time.Second
	maxOrderCalls    = 128
)

type orderCallPair struct {
	orderID, customerID, driverID, driverUserID string
	assignedAt, customerSession, driverSession  int64
}

func (p orderCallPair) permits(role, userID string, version int64) bool {
	switch role {
	case "CUSTOMER":
		return p.customerID == userID && p.customerSession == version
	case "DRIVER":
		return p.driverUserID == userID && p.driverSession == version
	}
	return false
}

type orderCallStore struct {
	mu      sync.Mutex
	entries map[string]*orderCallAttempt // one attempt per order, single QA process
	clock   func() time.Time
}

type orderCallAttempt struct {
	pair               orderCallPair
	id, caller, status string
	created, deadline  time.Time
	offer, answer      *orderCallDescription
	timer              *time.Timer
}

type orderCallView struct {
	OrderID     string                `json:"order_id"`
	CustomerID  string                `json:"customer_id"`
	DriverID    string                `json:"driver_id"`
	ID          string                `json:"call_id"`
	Caller      string                `json:"caller_role"`
	Status      string                `json:"status"`
	CreatedMS   int64                 `json:"created_at_ms"`
	ExpiresMS   int64                 `json:"expires_at_ms"`
	ServerMS    int64                 `json:"server_time_ms"`
	Description *orderCallDescription `json:"description,omitempty"`
}

func (st *orderCallStore) now() time.Time {
	if st.clock != nil {
		return st.clock()
	}
	return time.Now()
}

func (a *orderCallAttempt) view(role string, now time.Time) *orderCallView {
	v := &orderCallView{OrderID: a.pair.orderID, CustomerID: a.pair.customerID,
		DriverID: a.pair.driverID, ID: a.id, Caller: a.caller, Status: a.status,
		CreatedMS: a.created.UnixMilli(), ExpiresMS: a.deadline.UnixMilli(), ServerMS: now.UnixMilli()}
	// Do not disclose SDP/address candidates just to show a ring notification.
	if a.status == "ANSWERING" && a.caller != role {
		v.Description = a.offer
	}
	if a.status == "ANSWERED" && a.caller == role {
		v.Description = a.answer
	}
	return v
}

func (a *orderCallAttempt) terminal() bool {
	return a.status == "ENDED" || a.status == "REJECTED" || a.status == "EXPIRED"
}

func (st *orderCallStore) dropLocked(key string) {
	if a := st.entries[key]; a != nil {
		a.timer.Stop()
		delete(st.entries, key)
	}
}

func (st *orderCallStore) drop(key string) {
	st.mu.Lock()
	defer st.mu.Unlock()
	st.dropLocked(key)
}

func (st *orderCallStore) advance(a *orderCallAttempt, status string, now time.Time, ttl time.Duration) {
	a.status, a.deadline = status, now.Add(ttl)
	if a.terminal() {
		a.offer, a.answer = nil, nil
	}
	if a.timer != nil {
		a.timer.Stop()
	}
	a.timer = time.AfterFunc(ttl, func() {
		st.mu.Lock()
		defer st.mu.Unlock()
		if st.entries[a.pair.orderID] == a {
			st.expire(a, st.now())
		}
	})
}

func (st *orderCallStore) expire(a *orderCallAttempt, now time.Time) {
	if a.deadline.After(now) {
		return
	}
	if a.terminal() {
		st.dropLocked(a.pair.orderID)
	} else {
		st.advance(a, "EXPIRED", now, callTerminalTTL)
	}
}

func (st *orderCallStore) apply(pair orderCallPair, role string, req orderCallRequest) (*orderCallView, int) {
	st.mu.Lock()
	defer st.mu.Unlock()
	now := st.now()
	key := pair.orderID
	if a := st.entries[key]; a != nil {
		if a.pair != pair {
			st.dropLocked(key)
		} else {
			st.expire(a, now)
		}
	}
	a := st.entries[key]
	if req.Action == "start" {
		if a != nil && !a.terminal() {
			return nil, http.StatusConflict
		}
		if a == nil && len(st.entries) >= maxOrderCalls {
			return nil, http.StatusServiceUnavailable
		}
		var nonce [16]byte
		if _, err := rand.Read(nonce[:]); err != nil {
			return nil, http.StatusServiceUnavailable
		}
		st.dropLocked(key)
		a = &orderCallAttempt{pair: pair, id: hex.EncodeToString(nonce[:]), caller: role, created: now}
		st.entries[key] = a
		st.advance(a, "PREPARING", now, callPrepareTTL)
		return a.view(role, now), http.StatusOK
	}
	if req.ID == "" {
		if a == nil || a.caller == role || a.status != "RINGING" {
			return nil, http.StatusOK
		}
		return a.view(role, now), http.StatusOK
	}
	if a == nil || a.id != req.ID {
		return nil, http.StatusConflict
	}
	caller := a.caller == role
	switch {
	case req.Action == "": // Exact-attempt read (including terminal tombstones).
	case req.Action == "offer" && caller && a.status == "PREPARING":
		a.offer = req.Description
		st.advance(a, "RINGING", now, callRingTTL)
	case req.Action == "accept" && !caller && a.status == "RINGING":
		st.advance(a, "ANSWERING", now, callAnsweringTTL)
	case req.Action == "answer" && !caller && a.status == "ANSWERING":
		a.offer, a.answer = nil, req.Description
		// SDP exchange says nothing about whether the peers are connected.
		st.advance(a, "ANSWERED", now, callAnsweredTTL)
	case req.Action == "reject" && !caller && a.status == "RINGING":
		st.advance(a, "REJECTED", now, callTerminalTTL)
	case req.Action == "end" && !a.terminal():
		st.advance(a, "ENDED", now, callTerminalTTL)
	case req.Action == "end": // Idempotent; never overwrite another terminal reason.
	default:
		return nil, http.StatusConflict
	}
	return a.view(role, now), http.StatusOK
}
