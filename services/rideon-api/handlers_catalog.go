package main

import (
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"sort"
	"strings"
	"time"
)

func isStoreRegistrationDocURL(raw string) bool {
	lower := strings.ToLower(strings.TrimSpace(raw))
	if lower == "" {
		return false
	}
	return strings.Contains(lower, "/store_doc") ||
		strings.Contains(lower, "/driver_ktp") ||
		strings.Contains(lower, "/pending/") ||
		strings.Contains(lower, "ktp")
}

func (s *Server) handleStores(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}

	rows, err := s.db.QueryContext(r.Context(), `
		SELECT st.id, st.user_id, st.store_name, st.category, COALESCE(st.description, ''),
		       st.address, st.lat, st.lng, COALESCE(st.banner_url, ''), COALESCE(st.logo_url, ''),
		       COALESCE(u.avatar_url, ''), st.is_open, st.open_time, st.close_time, st.rating_avg, u.status
		FROM stores st
		JOIN users u ON u.id = st.user_id
		WHERE u.status = 'ACTIVE'
		ORDER BY st.is_open DESC, st.updated_at DESC
	`)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer rows.Close()

	var stores []map[string]any
	for rows.Next() {
		var (
			id, userID, storeName, cat, desc, addr, banner, logo, avatarURL, openT, closeT, uStatus string
			lat, lng, ratingAvg                                                                     float64
			isOpen                                                                                  int
		)
		if err := rows.Scan(&id, &userID, &storeName, &cat, &desc, &addr, &lat, &lng, &banner, &logo, &avatarURL, &isOpen, &openT, &closeT, &ratingAvg, &uStatus); err != nil {
			continue
		}
		if isStoreRegistrationDocURL(banner) {
			banner = ""
		}
		if strings.TrimSpace(logo) == "" && strings.TrimSpace(avatarURL) != "" {
			logo = avatarURL
		}
		stores = append(stores, map[string]any{
			"id":          id,
			"user_id":     userID,
			"store_name":  storeName,
			"category":    cat,
			"description": desc,
			"address":     addr,
			"lat":         lat,
			"lng":         lng,
			"banner_url":  banner,
			"logo_url":    logo,
			"avatar_url":  avatarURL,
			"is_open":     isOpen == 1,
			"open_time":   openT,
			"close_time":  closeT,
			"rating_avg":  ratingAvg,
			"status":      uStatus,
		})
	}
	if stores == nil {
		stores = []map[string]any{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"stores": stores})
}

func (s *Server) handleStoreSubtree(w http.ResponseWriter, r *http.Request) {
	trimmed := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/stores/"), "/")
	parts := strings.Split(trimmed, "/")
	if len(parts) == 0 || parts[0] == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "store id is required"})
		return
	}
	storeID := parts[0]

	if len(parts) == 1 && r.Method == http.MethodGet {
		s.handleGetStoreDetail(w, r, storeID)
		return
	}
	if len(parts) == 1 && (r.Method == http.MethodPut || r.Method == http.MethodPatch) {
		s.handleUpdateStoreProfile(w, r, storeID)
		return
	}
	if len(parts) == 2 && parts[1] == "status" && (r.Method == http.MethodPatch || r.Method == http.MethodPut || r.Method == http.MethodPost) {
		s.handlePatchStoreOpenStatus(w, r, storeID)
		return
	}
	if len(parts) == 2 && parts[1] == "menus" {
		if r.Method == http.MethodGet {
			s.handleGetStoreMenus(w, r, storeID)
			return
		}
		if r.Method == http.MethodPost {
			s.handleCreateStoreMenu(w, r, storeID)
			return
		}
	}
	if len(parts) == 3 && parts[1] == "menus" {
		menuID := parts[2]
		if r.Method == http.MethodPut {
			s.handleUpdateStoreMenu(w, r, storeID, menuID)
			return
		}
		if r.Method == http.MethodDelete {
			s.handleDeleteStoreMenu(w, r, storeID, menuID)
			return
		}
	}
	writeJSON(w, http.StatusNotFound, map[string]any{"error": "Endpoint not found"})
}

func (s *Server) handleGetStoreDetail(w http.ResponseWriter, r *http.Request, storeID string) {
	var (
		id, userID, storeName, cat, desc, addr, banner, logo, avatarURL, openT, closeT string
		lat, lng, ratingAvg                                                            float64
		isOpen                                                                         int
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT st.id, st.user_id, st.store_name, st.category, COALESCE(st.description, ''), st.address, st.lat, st.lng,
		       COALESCE(st.banner_url, ''), COALESCE(st.logo_url, ''), COALESCE(u.avatar_url, ''),
		       st.is_open, st.open_time, st.close_time, st.rating_avg
		FROM stores st
		JOIN users u ON u.id = st.user_id
		WHERE st.id = ?
	`, storeID).Scan(&id, &userID, &storeName, &cat, &desc, &addr, &lat, &lng, &banner, &logo, &avatarURL, &isOpen, &openT, &closeT, &ratingAvg)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Store not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if isStoreRegistrationDocURL(banner) {
		banner = ""
	}
	if strings.TrimSpace(logo) == "" && strings.TrimSpace(avatarURL) != "" {
		logo = avatarURL
	}

	menus := s.fetchMenusForStore(r, storeID)
	writeJSON(w, http.StatusOK, map[string]any{
		"store": map[string]any{
			"id":          id,
			"user_id":     userID,
			"store_name":  storeName,
			"category":    cat,
			"description": desc,
			"address":     addr,
			"lat":         lat,
			"lng":         lng,
			"banner_url":  banner,
			"logo_url":    logo,
			"avatar_url":  avatarURL,
			"is_open":     isOpen == 1,
			"open_time":   openT,
			"close_time":  closeT,
			"rating_avg":  ratingAvg,
			"menus":       menus,
		},
	})
}

func parseToppingsJSON(raw string) map[string]int64 {
	raw = strings.TrimSpace(raw)
	if raw == "" || raw == "{}" || raw == "null" {
		return map[string]int64{}
	}
	var structured struct {
		Addons []struct {
			Label string `json:"label"`
			Name  string `json:"name"`
			Price int64  `json:"price"`
		} `json:"addons"`
	}
	if err := json.Unmarshal([]byte(raw), &structured); err == nil && len(structured.Addons) > 0 {
		out := make(map[string]int64, len(structured.Addons))
		for _, a := range structured.Addons {
			lbl := strings.TrimSpace(a.Label)
			if lbl == "" {
				lbl = strings.TrimSpace(a.Name)
			}
			if lbl != "" {
				p := a.Price
				if p < 0 {
					p = 0
				}
				out[lbl] = p
			}
		}
		return out
	}
	var out map[string]int64
	if err := json.Unmarshal([]byte(raw), &out); err != nil || out == nil {
		return map[string]int64{}
	}
	return out
}

func normalizeCustomizationJSON(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" || trimmed == "{}" || trimmed == "null" {
		return ""
	}
	var obj map[string]any
	if err := json.Unmarshal([]byte(trimmed), &obj); err != nil || len(obj) == 0 {
		return ""
	}
	if _, hasVG := obj["variant_group"]; hasVG {
		return trimmed
	}
	if _, hasAddons := obj["addons"]; hasAddons {
		return trimmed
	}
	var legacy map[string]int64
	if err := json.Unmarshal([]byte(trimmed), &legacy); err != nil || len(legacy) == 0 {
		return ""
	}
	keys := make([]string, 0, len(legacy))
	for k := range legacy {
		if strings.TrimSpace(k) != "" {
			keys = append(keys, k)
		}
	}
	if len(keys) == 0 {
		return ""
	}
	sort.Strings(keys)
	addons := make([]map[string]any, 0, len(keys))
	for _, k := range keys {
		p := legacy[k]
		if p < 0 {
			p = 0
		}
		addons = append(addons, map[string]any{
			"label": strings.TrimSpace(k),
			"price": p,
		})
	}
	encoded, err := json.Marshal(map[string]any{"addons": addons})
	if err != nil {
		return ""
	}
	return string(encoded)
}

func (s *Server) fetchMenusForStore(r *http.Request, storeID string) []map[string]any {
	rows, err := s.db.QueryContext(r.Context(), `
		SELECT id, store_id, name, COALESCE(description, ''), category, price, COALESCE(photo_url, ''), COALESCE(customization_json, ''), is_available, stock
		FROM store_menus
		WHERE store_id = ?
		ORDER BY updated_at DESC, created_at DESC
	`, storeID)
	if err != nil {
		return []map[string]any{}
	}
	defer rows.Close()

	var menus []map[string]any
	for rows.Next() {
		var (
			id, sID, name, desc, cat, photo, customJSON string
			price                                       int64
			isAvail, stock                              int
		)
		if err := rows.Scan(&id, &sID, &name, &desc, &cat, &price, &photo, &customJSON, &isAvail, &stock); err != nil {
			continue
		}
		normCustom := normalizeCustomizationJSON(customJSON)
		menus = append(menus, map[string]any{
			"id":                 id,
			"store_id":           sID,
			"name":               name,
			"description":        desc,
			"category":           cat,
			"price":              price,
			"photo_url":          photo,
			"customization_json": normCustom,
			"toppings":           parseToppingsJSON(normCustom),
			"is_available":       isAvail == 1,
			"stock":              stock,
		})
	}
	if menus == nil {
		menus = []map[string]any{}
	}
	return menus
}

func (s *Server) handleGetStoreMenus(w http.ResponseWriter, r *http.Request, storeID string) {
	writeJSON(w, http.StatusOK, map[string]any{"menus": s.fetchMenusForStore(r, storeID)})
}

func (s *Server) handlePublicMenus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	cat := strings.TrimSpace(r.URL.Query().Get("category"))
	storeID := strings.TrimSpace(r.URL.Query().Get("store_id"))

	var where []string
	var args []any
	where = append(where, "u.status = 'ACTIVE'", "m.is_available = 1")
	if q != "" {
		like := "%" + q + "%"
		where = append(where, "(m.name LIKE ? OR COALESCE(m.description, '') LIKE ? OR m.category LIKE ? OR st.store_name LIKE ?)")
		args = append(args, like, like, like, like)
	}
	if cat != "" && !strings.EqualFold(cat, "Semua") {
		where = append(where, "m.category = ?")
		args = append(args, cat)
	}
	if storeID != "" {
		where = append(where, "m.store_id = ?")
		args = append(args, storeID)
	}

	query := `
		SELECT m.id, m.store_id, m.name, COALESCE(m.description, ''), m.category, m.price,
		       COALESCE(m.photo_url, ''), COALESCE(m.customization_json, ''), m.is_available, m.stock,
		       st.store_name, st.address, st.lat, st.lng, st.is_open, st.rating_avg,
		       COALESCE((SELECT SUM(oi.qty) FROM order_items oi JOIN orders o ON o.id = oi.order_id WHERE oi.menu_id = m.id AND o.status = 'COMPLETED'), 0) AS sold_count
		FROM store_menus m
		JOIN stores st ON st.id = m.store_id
		JOIN users u ON u.id = st.user_id
		WHERE ` + strings.Join(where, " AND ") + `
		ORDER BY st.is_open DESC, sold_count DESC, m.updated_at DESC, m.created_at DESC
		LIMIT 100
	`
	rows, err := s.db.QueryContext(r.Context(), query, args...)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer rows.Close()

	var menus []map[string]any
	for rows.Next() {
		var (
			id, sID, name, desc, category, photo, customJSON, storeName, storeAddr string
			price, soldCount                                                       int64
			isAvail, stock, isOpen                                                 int
			lat, lng, ratingAvg                                                    float64
		)
		if err := rows.Scan(&id, &sID, &name, &desc, &category, &price, &photo, &customJSON, &isAvail, &stock, &storeName, &storeAddr, &lat, &lng, &isOpen, &ratingAvg, &soldCount); err != nil {
			continue
		}
		normCustom := normalizeCustomizationJSON(customJSON)
		menus = append(menus, map[string]any{
			"id":                 id,
			"store_id":           sID,
			"name":               name,
			"description":        desc,
			"category":           category,
			"price":              price,
			"photo_url":          photo,
			"customization_json": normCustom,
			"toppings":           parseToppingsJSON(normCustom),
			"is_available":       isAvail == 1,
			"stock":              stock,
			"store_name":         storeName,
			"store_address":      storeAddr,
			"store_lat":          lat,
			"store_lng":          lng,
			"store_is_open":      isOpen == 1,
			"rating_avg":         ratingAvg,
			"sold_count":         soldCount,
		})
	}
	if menus == nil {
		menus = []map[string]any{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"menus": menus})
}

type menuInput struct {
	Name              string           `json:"name"`
	Description       string           `json:"description"`
	Category          string           `json:"category"`
	Price             int64            `json:"price"`
	PhotoURL          *string          `json:"photo_url"`
	Toppings          map[string]int64 `json:"toppings"`
	CustomizationJSON *string          `json:"customization_json"`
	IsAvailable       *bool            `json:"is_available"`
	Stock             *int             `json:"stock"`
}

func (s *Server) authorizeStoreOwner(w http.ResponseWriter, r *http.Request, storeID string) bool {
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return false
	}
	if strings.EqualFold(claims.Role, "ADMIN") {
		var exists int
		_ = s.db.QueryRowContext(r.Context(), `SELECT COUNT(*) FROM stores WHERE id = ?`, storeID).Scan(&exists)
		if exists == 0 {
			writeJSON(w, http.StatusNotFound, map[string]any{"error": "Toko tidak ditemukan. Silakan login ulang atau lengkapi profil toko."})
			return false
		}
		return true
	}
	var count int
	_ = s.db.QueryRowContext(r.Context(), `SELECT COUNT(*) FROM stores WHERE id = ? AND user_id = ?`, storeID, claims.UserID).Scan(&count)
	if count == 0 {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return false
	}
	return true
}

func (s *Server) handleCreateStoreMenu(w http.ResponseWriter, r *http.Request, storeID string) {
	if !s.authorizeStoreOwner(w, r, storeID) {
		return
	}
	var storeExists int
	_ = s.db.QueryRowContext(r.Context(), `SELECT COUNT(*) FROM stores WHERE id = ?`, storeID).Scan(&storeExists)
	if storeExists == 0 {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Profil toko tidak ditemukan di database. Silakan muat ulang sesi toko."})
		return
	}
	var in menuInput
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	name := strings.TrimSpace(in.Name)
	if name == "" || in.Price <= 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "name and positive price are required"})
		return
	}
	cat := strings.TrimSpace(in.Category)
	if cat == "" {
		cat = "Makanan Utama"
	}
	isAvail := 1
	if in.IsAvailable != nil && !*in.IsAvailable {
		isAvail = 0
	}
	stock := 100
	if in.Stock != nil && *in.Stock >= 0 {
		stock = *in.Stock
	}
	var photoVal any = nil
	if in.PhotoURL != nil && strings.TrimSpace(*in.PhotoURL) != "" {
		photoVal = strings.TrimSpace(*in.PhotoURL)
	}
	var customVal any = nil
	customOut := ""
	if in.CustomizationJSON != nil {
		customOut = normalizeCustomizationJSON(*in.CustomizationJSON)
		if customOut != "" {
			customVal = customOut
		}
	} else if len(in.Toppings) > 0 {
		if raw, mErr := json.Marshal(in.Toppings); mErr == nil {
			customOut = normalizeCustomizationJSON(string(raw))
			if customOut != "" {
				customVal = customOut
			}
		}
	}

	menuID := newUUIDv4()
	_, err := s.db.ExecContext(r.Context(), `
		INSERT INTO store_menus (id, store_id, name, description, category, price, photo_url, customization_json, is_available, stock)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, menuID, storeID, name, in.Description, cat, in.Price, photoVal, customVal, isAvail, stock)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"id":                 menuID,
		"store_id":           storeID,
		"name":               name,
		"description":        in.Description,
		"category":           cat,
		"price":              in.Price,
		"photo_url":          photoVal,
		"customization_json": customOut,
		"toppings":           parseToppingsJSON(customOut),
		"is_available":       isAvail == 1,
		"stock":              stock,
	})
}

func (s *Server) handleUpdateStoreMenu(w http.ResponseWriter, r *http.Request, storeID, menuID string) {
	if !s.authorizeStoreOwner(w, r, storeID) {
		return
	}
	var in menuInput
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	var (
		name, desc, cat, photo, customJSON string
		price                              int64
		isAvail, stock                     int
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT name, COALESCE(description, ''), category, price, COALESCE(photo_url, ''), COALESCE(customization_json, ''), is_available, stock
		FROM store_menus WHERE id = ? AND store_id = ?
	`, menuID, storeID).Scan(&name, &desc, &cat, &price, &photo, &customJSON, &isAvail, &stock)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Menu not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if strings.TrimSpace(in.Name) != "" {
		name = strings.TrimSpace(in.Name)
	}
	if in.Description != "" {
		desc = in.Description
	}
	if strings.TrimSpace(in.Category) != "" {
		cat = strings.TrimSpace(in.Category)
	}
	if in.Price > 0 {
		price = in.Price
	}
	if in.PhotoURL != nil {
		photo = strings.TrimSpace(*in.PhotoURL)
	}
	if in.CustomizationJSON != nil {
		customJSON = normalizeCustomizationJSON(*in.CustomizationJSON)
	} else if in.Toppings != nil {
		if raw, mErr := json.Marshal(in.Toppings); mErr == nil {
			customJSON = normalizeCustomizationJSON(string(raw))
		}
	}
	if in.IsAvailable != nil {
		if *in.IsAvailable {
			isAvail = 1
		} else {
			isAvail = 0
		}
	}
	if in.Stock != nil && *in.Stock >= 0 {
		stock = *in.Stock
	}

	var customVal any = nil
	if customJSON != "" {
		customVal = customJSON
	}
	_, err = s.db.ExecContext(r.Context(), `
		UPDATE store_menus
		SET name = ?, description = ?, category = ?, price = ?, photo_url = ?, customization_json = ?, is_available = ?, stock = ?
		WHERE id = ? AND store_id = ?
	`, name, desc, cat, price, photo, customVal, isAvail, stock, menuID, storeID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	normCustom := normalizeCustomizationJSON(customJSON)
	writeJSON(w, http.StatusOK, map[string]any{
		"id":                 menuID,
		"store_id":           storeID,
		"name":               name,
		"description":        desc,
		"category":           cat,
		"price":              price,
		"photo_url":          photo,
		"customization_json": normCustom,
		"toppings":           parseToppingsJSON(normCustom),
		"is_available":       isAvail == 1,
		"stock":              stock,
	})
}

func (s *Server) handleDeleteStoreMenu(w http.ResponseWriter, r *http.Request, storeID, menuID string) {
	if !s.authorizeStoreOwner(w, r, storeID) {
		return
	}
	_, err := s.db.ExecContext(r.Context(), `DELETE FROM store_menus WHERE id = ? AND store_id = ?`, menuID, storeID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"deleted": true, "id": menuID})
}

func (s *Server) handleUpdateStoreProfile(w http.ResponseWriter, r *http.Request, storeID string) {
	if !s.authorizeStoreOwner(w, r, storeID) {
		return
	}
	var in struct {
		StoreName   *string  `json:"store_name"`
		Description *string  `json:"description"`
		Address     *string  `json:"address"`
		Lat         *float64 `json:"lat"`
		Lng         *float64 `json:"lng"`
		OpenTime    *string  `json:"open_time"`
		CloseTime   *string  `json:"close_time"`
		BannerURL   *string  `json:"banner_url"`
	}
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	var curName, curDesc, curAddr, curOpen, curClose, curBanner string
	var curLat, curLng float64
	err := s.db.QueryRowContext(r.Context(), `
		SELECT store_name, COALESCE(description, ''), address, lat, lng, open_time, close_time, COALESCE(banner_url, '')
		FROM stores WHERE id = ? LIMIT 1
	`, storeID).Scan(&curName, &curDesc, &curAddr, &curLat, &curLng, &curOpen, &curClose, &curBanner)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Store not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if in.StoreName != nil && strings.TrimSpace(*in.StoreName) != "" {
		curName = strings.TrimSpace(*in.StoreName)
	}
	if in.Description != nil {
		curDesc = strings.TrimSpace(*in.Description)
	}
	if in.Address != nil && strings.TrimSpace(*in.Address) != "" {
		curAddr = strings.TrimSpace(*in.Address)
	}
	if in.Lat != nil && *in.Lat != 0 {
		curLat = *in.Lat
	}
	if in.Lng != nil && *in.Lng != 0 {
		curLng = *in.Lng
	}
	if in.OpenTime != nil && strings.TrimSpace(*in.OpenTime) != "" {
		curOpen = strings.TrimSpace(*in.OpenTime)
	}
	if in.CloseTime != nil && strings.TrimSpace(*in.CloseTime) != "" {
		curClose = strings.TrimSpace(*in.CloseTime)
	}
	if in.BannerURL != nil {
		curBanner = strings.TrimSpace(*in.BannerURL)
	}
	if _, err := s.db.ExecContext(r.Context(), `
		UPDATE stores SET store_name = ?, description = ?, address = ?, lat = ?, lng = ?, open_time = ?, close_time = ?, banner_url = ?
		WHERE id = ?
	`, curName, curDesc, curAddr, curLat, curLng, curOpen, curClose, curBanner, storeID); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"id":         storeID,
		"store_name": curName,
		"address":    curAddr,
		"lat":        curLat,
		"lng":        curLng,
		"open_time":  curOpen,
		"close_time": curClose,
		"banner_url": curBanner,
	})
}

func (s *Server) handlePatchStoreOpenStatus(w http.ResponseWriter, r *http.Request, storeID string) {
	if !s.authorizeStoreOwner(w, r, storeID) {
		return
	}
	var userStatus string
	err := s.db.QueryRowContext(r.Context(), `
		SELECT u.status
		FROM stores st
		JOIN users u ON u.id = st.user_id
		WHERE st.id = ?
		LIMIT 1
	`, storeID).Scan(&userStatus)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Store not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if userStatus != "ACTIVE" {
		writeJSON(w, http.StatusForbidden, map[string]any{
			"error":  "Akun toko masih dalam proses verifikasi Admin",
			"status": userStatus,
		})
		return
	}

	var body struct {
		IsOpen bool `json:"is_open"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	val := 0
	if body.IsOpen {
		val = 1
	}
	_, err = s.db.ExecContext(r.Context(), `UPDATE stores SET is_open = ? WHERE id = ?`, val, storeID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": storeID, "is_open": body.IsOpen})
}

func (s *Server) handlePromotions(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		rows, err := s.db.QueryContext(r.Context(), `
			SELECT id, code, title, COALESCE(description, ''), COALESCE(banner_url, ''), discount_type, discount_value,
			       min_order_amount, COALESCE(max_discount_amount, 0), quota, used_count, is_active,
                   service_type,COALESCE(store_id,''),start_at<=NOW() AND (end_at IS NULL OR end_at>=NOW())
			FROM promotions
			ORDER BY is_active DESC, created_at DESC
		`)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer rows.Close()
		var list []map[string]any
		for rows.Next() {
			var (
				id, code, title, desc, bannerURL, dType, targetService, targetStore string
				varInWindow                                                         bool
				dVal, minOrd, maxDisc                   int64
				quota, usedCount, isActive              int
			)
			if err := rows.Scan(&id, &code, &title, &desc, &bannerURL, &dType, &dVal, &minOrd, &maxDisc, &quota, &usedCount, &isActive, &targetService, &targetStore, &varInWindow); err != nil {
				continue
			}
			list = append(list, map[string]any{
				"id":                  id,
				"code":                code,
				"title":               title,
				"description":         desc,
				"banner_url":          bannerURL,
				"discount_type":       dType,
				"discount_value":      dVal,
				"min_order_amount":    minOrd,
				"max_discount_amount": maxDisc,
				"quota":               quota,
				"used_count":          usedCount,
				"is_active":           isActive == 1,
				"in_window":           varInWindow, "service_type": targetService, "store_id": targetStore,
			})
		}
		writeJSON(w, http.StatusOK, map[string]any{"promotions": list})

	case http.MethodPost:
		claims, cErr := s.extractClaims(r)
		if cErr != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
			return
		}
		if !strings.EqualFold(claims.Role, "ADMIN") {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
			return
		}
		var in struct {
			Code              string `json:"code"`
			Title             string `json:"title"`
			Description       string `json:"description"`
			BannerURL         string `json:"banner_url"`
			DiscountType      string `json:"discount_type"`
			DiscountValue     int64  `json:"discount_value"`
			MinOrderAmount    int64  `json:"min_order_amount"`
			MaxDiscountAmount int64  `json:"max_discount_amount"`
			Quota             int    `json:"quota"`
		}
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		code := strings.ToUpper(strings.TrimSpace(in.Code))
		title := strings.TrimSpace(in.Title)
		if code == "" || title == "" || in.DiscountValue <= 0 {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "code, title, and positive discount_value are required"})
			return
		}
		dType := strings.ToUpper(strings.TrimSpace(in.DiscountType))
		if dType != "PERCENTAGE" {
			dType = "FIXED"
		}
		if in.Quota <= 0 {
			in.Quota = 100
		}
		bannerURL := strings.TrimSpace(in.BannerURL)
		var bannerVal any
		if bannerURL != "" {
			bannerVal = bannerURL
		}
		id := newUUIDv4()
		_, err := s.db.ExecContext(r.Context(), `
			INSERT INTO promotions (id, code, title, description, banner_url, discount_type, discount_value, min_order_amount, max_discount_amount, quota, used_count, start_at, end_at, is_active)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, NOW(), DATE_ADD(NOW(), INTERVAL 90 DAY), 1)
		`, id, code, title, in.Description, bannerVal, dType, in.DiscountValue, in.MinOrderAmount, in.MaxDiscountAmount, in.Quota)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]any{"id": id, "code": code, "title": title, "banner_url": bannerURL})

	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) handlePromotionByID(w http.ResponseWriter, r *http.Request) {
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	if !strings.EqualFold(claims.Role, "ADMIN") {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return
	}
	id := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/promotions/"), "/")
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "promotion id is required"})
		return
	}
	if r.Method == http.MethodDelete {
		res, err := s.db.ExecContext(r.Context(), `DELETE FROM promotions WHERE id = ?`, id)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		if aff, _ := res.RowsAffected(); aff == 0 {
			writeJSON(w, http.StatusNotFound, map[string]any{"error": "Promotion not found"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"id": id, "deleted": true})
		return
	}
	if r.Method != http.MethodPut {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var in struct {
		Title         *string `json:"title"`
		DiscountValue *int64  `json:"discount_value"`
		BannerURL     *string `json:"banner_url"`
		IsActive      *bool   `json:"is_active"`
	}
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if in.Title != nil {
		_, _ = s.db.ExecContext(r.Context(), `UPDATE promotions SET title = ? WHERE id = ?`, *in.Title, id)
	}
	if in.DiscountValue != nil {
		_, _ = s.db.ExecContext(r.Context(), `UPDATE promotions SET discount_value = ? WHERE id = ?`, *in.DiscountValue, id)
	}
	if in.BannerURL != nil {
		trimmed := strings.TrimSpace(*in.BannerURL)
		if trimmed == "" {
			_, _ = s.db.ExecContext(r.Context(), `UPDATE promotions SET banner_url = NULL WHERE id = ?`, id)
		} else {
			_, _ = s.db.ExecContext(r.Context(), `UPDATE promotions SET banner_url = ? WHERE id = ?`, trimmed, id)
		}
	}
	if in.IsActive != nil {
		val := 0
		if *in.IsActive {
			val = 1
		}
		_, _ = s.db.ExecContext(r.Context(), `UPDATE promotions SET is_active = ? WHERE id = ?`, val, id)
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": id, "updated": true})
}

func (s *Server) handleFavorites(w http.ResponseWriter, r *http.Request) {
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	userID := claims.UserID
	if strings.EqualFold(claims.Role, "ADMIN") {
		if q := strings.TrimSpace(r.URL.Query().Get("user_id")); q != "" {
			userID = q
		}
	}

	switch r.Method {
	case http.MethodGet:
		if userID == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "user_id or Bearer token is required"})
			return
		}
		rows, err := s.db.QueryContext(r.Context(), `
			SELECT id, user_id, target_type, COALESCE(store_id, ''), COALESCE(menu_id, ''), created_at
			FROM user_favorites WHERE user_id = ? ORDER BY created_at DESC
		`, userID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer rows.Close()
		var favs []map[string]any
		for rows.Next() {
			var (
				id, uID, tType, sID, mID string
				createdAt                time.Time
			)
			if err := rows.Scan(&id, &uID, &tType, &sID, &mID, &createdAt); err != nil {
				continue
			}
			favs = append(favs, map[string]any{
				"id":          id,
				"user_id":     uID,
				"target_type": tType,
				"store_id":    sID,
				"menu_id":     mID,
				"created_at":  createdAt.Format(time.RFC3339),
			})
		}
		if favs == nil {
			favs = []map[string]any{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"favorites": favs})

	case http.MethodPost:
		var in struct {
			UserID     string  `json:"user_id"`
			TargetType string  `json:"target_type"`
			StoreID    *string `json:"store_id"`
			MenuID     *string `json:"menu_id"`
		}
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		if strings.EqualFold(claims.Role, "ADMIN") && in.UserID != "" {
			userID = strings.TrimSpace(in.UserID)
		}
		tType := strings.ToUpper(strings.TrimSpace(in.TargetType))
		if userID == "" || (tType != "STORE" && tType != "MENU") {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "user_id and target_type (STORE or MENU) are required"})
			return
		}
		sID := ""
		if in.StoreID != nil {
			sID = strings.TrimSpace(*in.StoreID)
		}
		mID := ""
		if in.MenuID != nil {
			mID = strings.TrimSpace(*in.MenuID)
		}

		// Handler-level deduplication because MySQL unique index does not deduplicate NULL columns.
		var existingID string
		err := s.db.QueryRowContext(r.Context(), `
			SELECT id FROM user_favorites
			WHERE user_id = ? AND target_type = ? AND COALESCE(store_id, '') = ? AND COALESCE(menu_id, '') = ?
			LIMIT 1
		`, userID, tType, sID, mID).Scan(&existingID)
		if err == nil && existingID != "" {
			writeJSON(w, http.StatusOK, map[string]any{"id": existingID, "duplicate": true})
			return
		}

		var sVal, mVal any
		if sID != "" {
			sVal = sID
		}
		if mID != "" {
			mVal = mID
		}
		id := newUUIDv4()
		_, err = s.db.ExecContext(r.Context(), `
			INSERT INTO user_favorites (id, user_id, target_type, store_id, menu_id)
			VALUES (?, ?, ?, ?, ?)
		`, id, userID, tType, sVal, mVal)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]any{"id": id, "user_id": userID, "target_type": tType})

	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) handleFavoriteByID(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodDelete {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	id := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/favorites/"), "/")
	var res sql.Result
	var err error
	if strings.EqualFold(claims.Role, "ADMIN") {
		res, err = s.db.ExecContext(r.Context(), `DELETE FROM user_favorites WHERE id = ?`, id)
	} else {
		res, err = s.db.ExecContext(r.Context(), `DELETE FROM user_favorites WHERE id = ? AND user_id = ?`, id, claims.UserID)
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if aff, _ := res.RowsAffected(); aff == 0 {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Favorite not found"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"deleted": true, "id": id})
}
