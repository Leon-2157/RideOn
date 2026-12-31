package main

import (
	"net/http"
	"strings"
)

// A rating belongs to the order. Count each order once even when the same
// dish was purchased with different toppings. Never expose private comments.
const menuReviewOrders = `
 FROM ratings r
 JOIN orders o ON o.id = r.order_id
 JOIN store_menus m ON m.id = ? AND m.store_id = r.store_id
 JOIN stores st ON st.id = m.store_id
 JOIN users u ON u.id = st.user_id
 WHERE m.is_available = 1 AND u.status = 'ACTIVE'
 AND o.service_type = 'FLEX_FOOD' AND o.status IN ('DELIVERED', 'COMPLETED')
 AND r.store_score BETWEEN 1 AND 5
 AND EXISTS (SELECT 1 FROM order_items oi WHERE oi.order_id = r.order_id AND oi.menu_id = m.id)`

func (s *Server) handleMenuReviews(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, 405, map[string]any{"error": "Method not allowed"})
		return
	}
	id := strings.TrimSpace(r.URL.Query().Get("menu_id"))
	if id == "" || len(id) > 36 {
		writeJSON(w, 400, map[string]any{"error": "menu_id tidak valid"})
		return
	}
	fail := func() { writeJSON(w, 500, map[string]any{"error": "Ulasan belum dapat dimuat."}) }
	var avg float64
	var count int
	if err := s.db.QueryRowContext(r.Context(), "SELECT COALESCE(AVG(r.store_score),0), COUNT(*)"+menuReviewOrders, id).Scan(&avg, &count); err != nil {
		fail()
		return
	}
	reviews := []map[string]any{}
	if count > 0 {
		rows, err := s.db.QueryContext(r.Context(), "SELECT r.store_score, r.public_food_review"+menuReviewOrders+`
 AND NULLIF(TRIM(r.public_food_review),'') IS NOT NULL
 ORDER BY r.created_at DESC, r.id DESC LIMIT 10`, id)
		if err != nil {
			fail()
			return
		}
		defer rows.Close()
		for rows.Next() {
			var score int
			var comment string
			if err := rows.Scan(&score, &comment); err != nil {
				fail()
				return
			}
			reviews = append(reviews, map[string]any{"score": score, "comment": comment})
		}
		if rows.Err() != nil {
			fail()
			return
		}
	}
	writeJSON(w, 200, map[string]any{"average": avg, "count": count, "reviews": reviews})
}
