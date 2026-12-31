package main

import (
	"context"
	"database/sql/driver"
	"strings"
	"testing"
)

func TestStoreDriverLocations(t *testing.T) {
	db, state := openStubDB(t, []stubQueryRule{{
		match:   "SELECT o.id, d.id, d.last_lat",
		columns: []string{"order", "driver", "lat", "lng", "at"},
		rows: [][]driver.Value{
			{"active", "d", 5.1, 97.1, int64(1800000000)},
			{"reassigned", "old", 5.1, 97.1, int64(1800000000)},
			{"done", "d", 5.1, 97.1, int64(1800000000)},
		},
	}})
	s := &Server{db: db}
	orders := []map[string]any{
		{"id": "active", "driver_id": "d", "service_type": "FLEX_FOOD", "status": "DRIVER_ASSIGNED"},
		{"id": "reassigned", "driver_id": "d", "service_type": "FLEX_FOOD", "status": "IN_TRANSIT"},
		{"id": "done", "driver_id": "d", "service_type": "FLEX_FOOD", "status": "COMPLETED"},
	}
	s.attachStoreDriverLocations(context.Background(), "store", orders[2:])
	if len(state.queried) != 0 {
		t.Fatal("queried a closed order")
	}
	s.attachStoreDriverLocations(context.Background(), "store", orders)
	if len(state.queried) != 1 || !strings.Contains(state.queried[0], "oss.store_id=?") || !strings.Contains(state.queried[0], "o.store_id=?") {
		t.Fatal("missing store filter")
	}
	fix, ok := orders[0]["driver_location"].(map[string]any)
	if !ok || fix["updated_at"] != int64(1800000000000) || fix["lat"] != 5.1 {
		t.Fatalf("wrong fix: %v", fix)
	}
	for _, o := range orders[1:] {
		if o["driver_location"] != nil {
			t.Fatal("unrelated position returned")
		}
	}
}
