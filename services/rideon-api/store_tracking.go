package main

import "context"

// Use one query for the authenticated store, including multi-store stops.
// Recheck the status and driver in case the order changed during the list request.
func (s *Server) attachStoreDriverLocations(ctx context.Context, storeID string, orders []map[string]any) {
	active := make(map[string]map[string]any)
	for _, o := range orders {
		if o["service_type"] != "FLEX_FOOD" || o["driver_id"] == "" {
			continue
		}
		switch o["status"] {
		case "DRIVER_ASSIGNED", "DRIVER_AT_PICKUP", "IN_TRANSIT":
			if id, ok := o["id"].(string); ok {
				active[id] = o
			}
		}
	}
	if len(active) == 0 {
		return
	}
	rows, err := s.db.QueryContext(ctx, `
 SELECT o.id, d.id, d.last_lat, d.last_lng, UNIX_TIMESTAMP(d.location_updated_at)
 FROM orders o JOIN drivers d ON d.id=o.driver_id
 WHERE o.service_type='FLEX_FOOD'
 AND o.status IN ('DRIVER_ASSIGNED','DRIVER_AT_PICKUP','IN_TRANSIT')
 AND (o.store_id=? OR EXISTS (SELECT 1 FROM order_store_stops oss WHERE oss.order_id=o.id AND oss.store_id=?))
 AND d.is_online=1 AND d.location_updated_at >= NOW() - INTERVAL 5 MINUTE
 AND d.last_lat IS NOT NULL AND d.last_lng IS NOT NULL`, storeID, storeID)
	if err != nil {
		return
	}
	defer rows.Close()
	for rows.Next() {
		var orderID, driverID string
		var lat, lng float64
		var at int64
		if rows.Scan(&orderID, &driverID, &lat, &lng, &at) != nil {
			continue
		}
		if o := active[orderID]; o != nil && o["driver_id"] == driverID {
			o["driver_location"] = map[string]any{"driver_id": driverID, "lat": lat, "lng": lng, "updated_at": at * 1000}
		}
	}
}
