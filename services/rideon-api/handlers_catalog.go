package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"sort"
	"strings"
	"time"
)

func catalogStoreRatingColumns(storeID string) string {
	verified := ` FROM ratings rt JOIN orders o ON o.id=rt.order_id
		WHERE rt.store_id=` + storeID + ` AND rt.verified_at IS NOT NULL AND rt.store_score BETWEEN 1 AND 5
		AND o.store_id=rt.store_id AND o.customer_id=rt.customer_id AND o.service_type='FLEX_FOOD' AND ` + rateableOrderSQL
	return `COALESCE((SELECT ROUND(AVG(rt.store_score),2)` + verified + `),0), (SELECT COUNT(*)` + verified + `)`
}

func catalogWeekStart(now time.Time) time.Time {
	local := now.In(time.FixedZone("WIB", 7*60*60))
	daysSinceMonday := (int(local.Weekday()) + 6) % 7
	midnight := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, local.Location())
	return midnight.AddDate(0, 0, -daysSinceMonday)
}

func (s *Server) handleStores(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}

	if s.db == nil {
		writeMediaError(w, errMediaNoDB)
		return
	}
	rows, err := s.db.QueryContext(r.Context(), `
		SELECT st.id, st.user_id, st.store_name, st.category, COALESCE(st.description, ''),
		       st.address, st.lat, st.lng, COALESCE(st.banner_url, ''), COALESCE(st.logo_url, ''),
		       st.is_open, st.open_time, st.close_time, `+catalogStoreRatingColumns("st.id")+`, u.status, COALESCE(c.code, 0), COALESCE(c.slug, '')
		FROM stores st
		JOIN users u ON u.id = st.user_id
		LEFT JOIN store_media_codes c ON c.entity_id = st.id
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
			id, userID, storeName, cat, desc, addr, banner, logo, openT, closeT, uStatus string
			lat, lng, ratingAvg                                                          float64
			isOpen, ratingCount                                                          int
		)
		var identity mediaIdentity
		if err := rows.Scan(&id, &userID, &storeName, &cat, &desc, &addr, &lat, &lng, &banner, &logo, &isOpen, &openT, &closeT, &ratingAvg, &ratingCount, &uStatus, &identity.code, &identity.slug); err != nil {
			writeMediaError(w, err)
			return
		}
		stores = append(stores, map[string]any{
			"media_identity": identity,
			"id":             id,
			"user_id":        userID,
			"store_name":     storeName,
			"category":       cat,
			"description":    desc,
			"address":        addr,
			"lat":            lat,
			"lng":            lng,
			"banner_url":     banner,
			"logo_url":       logo,
			"is_open":        storeOpen(isOpen == 1, openT, closeT, time.Now()), "manual_open": isOpen == 1,
			"open_time":  openT,
			"close_time": closeT,
			"rating_avg": ratingAvg, "rating_count": ratingCount,
			"status": uStatus,
		})
	}
	if err := rows.Err(); err != nil {
		writeMediaError(w, err)
		return
	}
	rows.Close()
	if err := s.addCatalogIdentities(r.Context(), mediaStore, stores); err != nil {
		writeMediaError(w, err)
		return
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
	if s.db == nil {
		writeMediaError(w, errMediaNoDB)
		return
	}
	var (
		id, userID, storeName, cat, desc, addr, banner, logo, openT, closeT string
		lat, lng, ratingAvg                                                 float64
		isOpen, ratingCount                                                 int
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT id, user_id, store_name, category, COALESCE(description, ''), address, lat, lng,
		       COALESCE(banner_url, ''), COALESCE(logo_url, ''), is_open, open_time, close_time, `+catalogStoreRatingColumns("stores.id")+`
		FROM stores WHERE id = ? AND EXISTS (SELECT 1 FROM users WHERE users.id=stores.user_id AND users.status='ACTIVE')
	`, storeID).Scan(&id, &userID, &storeName, &cat, &desc, &addr, &lat, &lng, &banner, &logo, &isOpen, &openT, &closeT, &ratingAvg, &ratingCount)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Store not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	identity, err := ensureMediaIdentity(r.Context(), s.db, mediaStore, id)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	menus, err := s.fetchMenusForStore(r, id)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"store": map[string]any{
			"code":        identity.displayCode(),
			"slug":        identity.slug,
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
			"is_open":     storeOpen(isOpen == 1, openT, closeT, time.Now()), "manual_open": isOpen == 1,
			"open_time":  openT,
			"close_time": closeT,
			"rating_avg": ratingAvg, "rating_count": ratingCount,
			"menus": menus,
		},
	})
}

// JSON aggregation keeps the gallery and compatibility photo_url in the same read snapshot.
const catalogGalleryColumns = `COALESCE(c.code, 0), COALESCE(c.slug, ''), COALESCE((
	SELECT JSON_ARRAYAGG(JSON_OBJECT('id', i.id, 'image_url', i.image_url, 'sort_order', i.sort_order))
	FROM store_menu_images i WHERE i.menu_id = m.id
), JSON_ARRAY())`

func catalogGallery(raw []byte, legacyPhoto string) (menuGallery, error) {
	var images []menuImage
	if err := json.Unmarshal(raw, &images); err != nil {
		return menuGallery{}, err
	}
	sort.Slice(images, func(i, j int) bool { return images[i].SortOrder < images[j].SortOrder })
	gallery := describeGallery(images)
	if len(images) == 0 && legacyPhoto != "" {
		// A legacy seed imported after startup has a primary URL but not a gallery ID yet.
		gallery.PhotoURL, gallery.ImageCount = legacyPhoto, 1
	}
	return gallery, nil
}

func (s *Server) withCatalogGallery(record map[string]any, gallery menuGallery) map[string]any {
	s.addGalleryThumbnails(&gallery)
	record["photo_url"] = gallery.PhotoURL
	record["image_count"] = gallery.ImageCount
	record["images"] = gallery.Images
	if gallery.ThumbnailURL != "" {
		record["thumbnail_url"] = gallery.ThumbnailURL
	}
	return record
}

func (s *Server) addCatalogIdentities(ctx context.Context, kind mediaEntity, records []map[string]any) error {
	for _, record := range records {
		identity := record["media_identity"].(mediaIdentity)
		delete(record, "media_identity")
		if identity.code == 0 {
			var err error
			identity, err = ensureMediaIdentity(ctx, s.db, kind, record["id"].(string))
			if err != nil {
				return err
			}
		}
		record["code"], record["slug"] = identity.displayCode(), identity.slug
	}
	return nil
}

func (s *Server) fetchMenusForStore(r *http.Request, storeID string) ([]map[string]any, error) {
	menus := []map[string]any{}
	if s.db == nil {
		return nil, errMediaNoDB
	}
	rows, err := s.db.QueryContext(r.Context(), `
		SELECT m.id, m.store_id, m.name, COALESCE(m.description, ''), m.category, m.price,
		       COALESCE(m.photo_url, ''), COALESCE(m.customization_json, ''), m.is_available, m.stock, `+catalogGalleryColumns+`
		FROM store_menus m LEFT JOIN menu_media_codes c ON c.entity_id = m.id
		WHERE m.store_id = ?
		ORDER BY m.updated_at DESC, m.created_at DESC
	`, storeID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	for rows.Next() {
		var (
			id, sID, name, desc, cat, photo, customJSON string
			price                                       int64
			isAvail, stock                              int
		)
		var identity mediaIdentity
		var rawGallery []byte
		if err := rows.Scan(&id, &sID, &name, &desc, &cat, &price, &photo, &customJSON, &isAvail, &stock, &identity.code, &identity.slug, &rawGallery); err != nil {
			return nil, err
		}
		gallery, err := catalogGallery(rawGallery, photo)
		if err != nil {
			return nil, err
		}
		var customOut any
		if strings.TrimSpace(customJSON) != "" {
			customOut = customJSON
		}
		menus = append(menus, s.withCatalogGallery(map[string]any{
			"id":                 id,
			"store_id":           sID,
			"name":               name,
			"description":        desc,
			"category":           catalogMenuCategory(cat),
			"price":              price,
			"media_identity":     identity,
			"customization_json": customOut,
			"is_available":       isAvail == 1,
			"stock":              stock,
		}, gallery))
	}
	if err := rows.Err(); err != nil {
		return nil, err
	}
	rows.Close()
	return menus, s.addCatalogIdentities(r.Context(), mediaMenu, menus)
}

func (s *Server) handleGetStoreMenus(w http.ResponseWriter, r *http.Request, storeID string) {
	menus, err := s.fetchMenusForStore(r, storeID)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"menus": menus})
}

func (s *Server) handlePublicMenus(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if s.db == nil {
		writeMediaError(w, errMediaNoDB)
		return
	}
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	cat := strings.TrimSpace(r.URL.Query().Get("category"))
	storeID := strings.TrimSpace(r.URL.Query().Get("store_id"))

	var where []string
	var args []any
	where = append(where, "u.status = 'ACTIVE'")
	if ids := strings.TrimSpace(r.URL.Query().Get("ids")); ids != "" {
		parts := strings.Split(ids, ",")
		if len(parts) > 50 {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Too many menu IDs"})
			return
		}
		where = append(where, "m.id IN (?"+strings.Repeat(",?", len(parts)-1)+")")
		for _, id := range parts {
			args = append(args, strings.TrimSpace(id))
		}
	} else {
		where = append(where, "m.is_available = 1")
	}
	if q != "" {
		like := "%" + strings.NewReplacer("!", "!!", "%", "!%", "_", "!_").Replace(q) + "%"
		match := `(m.name LIKE ? ESCAPE '!' OR COALESCE(m.description, '') LIKE ? ESCAPE '!' OR m.category LIKE ? ESCAPE '!' OR st.store_name LIKE ? ESCAPE '!'`
		args = append(args, like, like, like, like)
		switch menuCategory(q) {
		case "Makanan":
			match += " OR LOWER(TRIM(m.category)) IN ('makanan', 'makanan utama')"
		case "Cemilan":
			match += " OR LOWER(TRIM(m.category)) IN ('cemilan', 'camilan')"
		}
		where = append(where, match+")")
	}
	if cat != "" && !strings.EqualFold(cat, "Semua") {
		switch menuCategory(cat) {
		case "Makanan":
			where = append(where, "LOWER(TRIM(m.category)) IN ('makanan', 'makanan utama')")
		case "Cemilan":
			where = append(where, "LOWER(TRIM(m.category)) IN ('cemilan', 'camilan')")
		default:
			where = append(where, "LOWER(TRIM(m.category)) = LOWER(?)")
			args = append(args, cat)
		}
	}
	if storeID != "" {
		where = append(where, "m.store_id = ?")
		args = append(args, storeID)
	}

	sales := "0"
	orderBy := "m.updated_at DESC, m.id ASC"
	now := time.Now()
	if r.URL.Query().Get("sort") == "weekly" {
		// Only backed, settled Food orders count. Old PAID flags alone are not evidence.
		sales = `COALESCE((SELECT SUM(oi.qty) FROM order_items oi JOIN orders o ON o.id=oi.order_id
			WHERE oi.menu_id=m.id AND o.store_id=m.store_id AND o.service_type='FLEX_FOOD'
			AND o.status='COMPLETED' AND o.payment_status='PAID' AND o.total_customer_pay>0
			AND o.completed_at>=FROM_UNIXTIME(?) AND o.completed_at<=FROM_UNIXTIME(?)
			AND EXISTS (SELECT 1 FROM order_settlement_posts sp WHERE sp.order_id=o.id)),0)`
		args = append([]any{catalogWeekStart(now).Unix(), now.Unix()}, args...)
		orderBy = "sold_count DESC, m.id ASC"
	}

	query := `
		SELECT m.id, m.store_id, m.name, COALESCE(m.description, ''), m.category, m.price,
		       COALESCE(m.photo_url, ''), COALESCE(m.customization_json, ''), m.is_available, m.stock,
		       st.store_name, st.address, st.lat, st.lng, st.is_open,st.open_time,st.close_time, ` + catalogStoreRatingColumns("st.id") + `,
		       ` + sales + ` AS sold_count,
		       ` + catalogGalleryColumns + `
		FROM store_menus m
		JOIN stores st ON st.id = m.store_id
		JOIN users u ON u.id = st.user_id
		LEFT JOIN menu_media_codes c ON c.entity_id = m.id
		WHERE ` + strings.Join(where, " AND ") + `
		ORDER BY ` + orderBy + `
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
			openT, closeT                                                          string
			isAvail, stock, isOpen, ratingCount                                    int
			lat, lng, ratingAvg                                                    float64
		)
		var identity mediaIdentity
		var rawGallery []byte
		if err := rows.Scan(&id, &sID, &name, &desc, &category, &price, &photo, &customJSON, &isAvail, &stock, &storeName, &storeAddr, &lat, &lng, &isOpen, &openT, &closeT, &ratingAvg, &ratingCount, &soldCount, &identity.code, &identity.slug, &rawGallery); err != nil {
			writeMediaError(w, err)
			return
		}
		gallery, err := catalogGallery(rawGallery, photo)
		if err != nil {
			writeMediaError(w, err)
			return
		}
		var customOut any
		if strings.TrimSpace(customJSON) != "" {
			customOut = customJSON
		}
		menus = append(menus, s.withCatalogGallery(map[string]any{
			"id":                 id,
			"store_id":           sID,
			"name":               name,
			"description":        desc,
			"category":           catalogMenuCategory(category),
			"price":              price,
			"media_identity":     identity,
			"customization_json": customOut,
			"is_available":       isAvail == 1,
			"stock":              stock,
			"store_name":         storeName,
			"store_address":      storeAddr,
			"store_lat":          lat,
			"store_lng":          lng,
			"store_is_open":      storeOpen(isOpen == 1, openT, closeT, now),
			"store_rating_avg":   ratingAvg,
			"store_rating_count": ratingCount,
			"rating_avg":         ratingAvg,
			"sold_count":         soldCount,
		}, gallery))
	}
	if err := rows.Err(); err != nil {
		writeMediaError(w, err)
		return
	}
	rows.Close()
	if err := s.addCatalogIdentities(r.Context(), mediaMenu, menus); err != nil {
		writeMediaError(w, err)
		return
	}
	if menus == nil {
		menus = []map[string]any{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"menus": menus})
}

type menuInput struct {
	Name              string  `json:"name"`
	Description       string  `json:"description"`
	Category          string  `json:"category"`
	Price             int64   `json:"price"`
	PhotoURL          *string `json:"photo_url"`
	CustomizationJSON *string `json:"customization_json"`
	IsAvailable       *bool   `json:"is_available"`
	Stock             *int    `json:"stock"`
}

func (s *Server) handleCreateStoreMenu(w http.ResponseWriter, r *http.Request, storeID string) {
	claims := s.mediaWriter(w, r, false)
	if claims == nil {
		return
	}
	var in menuInput
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if !validMenuEdit(in) {
		authError(w, 400, "Stok, harga atau opsi tidak valid")
		return
	}
	name := strings.TrimSpace(in.Name)
	if name == "" || in.Price <= 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "name and positive price are required"})
		return
	}
	cat := menuCategory(in.Category)
	if strings.TrimSpace(in.Category) == "" {
		cat = "Makanan"
	} else if cat == "" {
		writeMediaError(w, mediaInputError{"category must be Makanan, Minuman, or Cemilan"})
		return
	}
	isAvail := 1
	if in.IsAvailable != nil && !*in.IsAvailable {
		isAvail = 0
	}
	stock := 100
	if in.Stock != nil && *in.Stock >= 0 {
		stock = *in.Stock
	}
	var customVal any = nil
	if in.CustomizationJSON != nil && strings.TrimSpace(*in.CustomizationJSON) != "" {
		customVal = strings.TrimSpace(*in.CustomizationJSON)
	}

	ctx := r.Context()
	tx, err := s.beginMediaWrite(ctx, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer tx.Rollback()
	st, err := lockOwnedMediaStore(ctx, tx, storeID, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	storeCode, err := ensureMediaIdentity(ctx, tx, mediaStore, st.id)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	menuID := newUUIDv4()
	_, err = tx.ExecContext(ctx, `
		INSERT INTO store_menus (id, store_id, name, description, category, price, customization_json, is_available, stock)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
	`, menuID, st.id, name, in.Description, cat, in.Price, customVal, isAvail, stock)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	menuCode, err := ensureMediaIdentity(ctx, tx, mediaMenu, menuID)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	files := mediaWrites{root: s.uploadsDir}
	defer files.cleanup()
	gallery := describeGallery(nil)
	if in.PhotoURL != nil && strings.TrimSpace(*in.PhotoURL) != "" {
		url, err := files.importLegacyMenuPhoto(st, menuMediaDir(storeCode, menuCode, cat), strings.TrimSpace(*in.PhotoURL))
		if err != nil {
			writeMediaError(w, err)
			return
		}
		gallery, err = replaceMenuGallery(ctx, tx, menuID, []menuImage{{ID: newUUIDv4(), ImageURL: url}})
		if err != nil {
			writeMediaError(w, err)
			return
		}
	}
	if err := files.commit(tx); err != nil {
		writeMediaError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, s.withCatalogGallery(map[string]any{
		"id":                 menuID,
		"store_id":           st.id,
		"code":               menuCode.displayCode(),
		"slug":               menuCode.slug,
		"name":               name,
		"description":        in.Description,
		"category":           cat,
		"price":              in.Price,
		"customization_json": customVal,
		"is_available":       isAvail == 1,
		"stock":              stock,
	}, gallery))
}

func (s *Server) handleUpdateStoreMenu(w http.ResponseWriter, r *http.Request, storeID, menuID string) {
	claims := s.mediaWriter(w, r, false)
	if claims == nil {
		return
	}
	var in menuInput
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if !validMenuEdit(in) {
		authError(w, 400, "Stok, harga atau opsi tidak valid")
		return
	}

	ctx := r.Context()
	tx, err := s.beginMediaWrite(ctx, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer tx.Rollback()
	st, err := lockOwnedMediaStore(ctx, tx, storeID, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	var (
		id, name, desc, oldCat, storedPhoto, customJSON string
		price                                           int64
		isAvail, stock                                  int
	)
	err = tx.QueryRowContext(ctx, `
		SELECT id, name, COALESCE(description, ''), category, price, COALESCE(photo_url, ''), COALESCE(customization_json, ''), is_available, stock
		FROM store_menus WHERE id = ? AND store_id = ? FOR UPDATE
	`, menuID, st.id).Scan(&id, &name, &desc, &oldCat, &price, &storedPhoto, &customJSON, &isAvail, &stock)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	storeCode, err := ensureMediaIdentity(ctx, tx, mediaStore, st.id)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	menuCode, err := ensureMediaIdentity(ctx, tx, mediaMenu, id)
	if err != nil {
		writeMediaError(w, err)
		return
	}

	if strings.TrimSpace(in.Name) != "" {
		name = strings.TrimSpace(in.Name)
	}
	if in.Description != "" {
		desc = in.Description
	}
	cat := catalogMenuCategory(oldCat)
	if strings.TrimSpace(in.Category) != "" {
		if normalized := menuCategory(in.Category); normalized != "" {
			cat = normalized
		} else if strings.TrimSpace(in.Category) != oldCat {
			writeMediaError(w, mediaInputError{"category must be Makanan, Minuman, or Cemilan"})
			return
		}
	}
	if in.Price > 0 {
		price = in.Price
	}
	if in.CustomizationJSON != nil {
		customJSON = strings.TrimSpace(*in.CustomizationJSON)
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

	images, err := readMenuGallery(ctx, tx, id)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	changed := false
	photo := storedPhoto
	if len(images) == 0 && photo != "" {
		images = []menuImage{{ID: newUUIDv4(), ImageURL: photo}}
		changed = true
	}
	if len(images) > 0 {
		photo = images[0].ImageURL
	}
	files := mediaWrites{root: s.uploadsDir}
	defer files.cleanup()
	from, to := menuMediaDir(storeCode, menuCode, oldCat), menuMediaDir(storeCode, menuCode, cat)
	if in.PhotoURL != nil && strings.TrimSpace(*in.PhotoURL) != photo {
		updated := strings.TrimSpace(*in.PhotoURL)
		changed = true
		if updated == "" {
			images = nil
		} else {
			url, err := files.importLegacyMenuPhoto(st, to, updated)
			if err != nil {
				writeMediaError(w, err)
				return
			}
			img := menuImage{ID: newUUIDv4(), ImageURL: url}
			if len(images) == 0 {
				images = append(images, img)
			} else {
				images[0] = img
			}
		}
	}
	moved, err := files.moveMenuImages(st, images, from, to)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	gallery := describeGallery(images)
	if changed || moved || gallery.PhotoURL != storedPhoto {
		gallery, err = replaceMenuGallery(ctx, tx, id, images)
		if err != nil {
			writeMediaError(w, err)
			return
		}
	}
	_, err = tx.ExecContext(ctx, `
		UPDATE store_menus
		SET name = ?, description = ?, category = ?, price = ?, customization_json = ?, is_available = ?, stock = ?
		WHERE id = ?
	`, name, desc, cat, price, customVal, isAvail, stock, id)
	if err == nil {
		err = files.commit(tx)
	}
	if err != nil {
		writeMediaError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, s.withCatalogGallery(map[string]any{
		"id":                 id,
		"store_id":           st.id,
		"code":               menuCode.displayCode(),
		"slug":               menuCode.slug,
		"name":               name,
		"description":        desc,
		"category":           cat,
		"price":              price,
		"customization_json": customVal,
		"is_available":       isAvail == 1,
		"stock":              stock,
	}, gallery))
}

func (s *Server) handleDeleteStoreMenu(w http.ResponseWriter, r *http.Request, storeID, menuID string) {
	claims := s.mediaWriter(w, r, false)
	if claims == nil {
		return
	}
	ctx := r.Context()
	tx, err := s.beginMediaWrite(ctx, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer tx.Rollback()
	st, err := lockOwnedMediaStore(ctx, tx, storeID, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	var held bool
	if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM order_items i JOIN orders o ON o.id=i.order_id WHERE i.menu_id=? AND o.stock_state='RESERVED')`, menuID).Scan(&held); err != nil || held {
		authError(w, 409, "Menu masih dipesan. Nonaktifkan tanpa menghapus.")
		return
	}
	result, err := tx.ExecContext(ctx, `DELETE FROM store_menus WHERE id = ? AND store_id = ?`, menuID, st.id)
	if err == nil {
		var count int64
		count, err = result.RowsAffected()
		if err == nil && count == 0 {
			err = sql.ErrNoRows
		}
	}
	if err == nil {
		err = tx.Commit()
	}
	if err != nil {
		writeMediaError(w, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"deleted": true, "id": menuID})
}

func (s *Server) handlePatchStoreOpenStatus(w http.ResponseWriter, r *http.Request, storeID string) {
	role, actor := s.orderActor(w, r)
	if role == "" {
		return
	}
	if role != "ADMIN" && (role != "STORE" || actor != storeID) {
		authError(w, 403, "Toko tidak sesuai")
		return
	}
	var userStatus, openT, closeT string
	err := s.db.QueryRowContext(r.Context(), `
		SELECT u.status,st.open_time,st.close_time
		FROM stores st
		JOIN users u ON u.id = st.user_id
		WHERE st.id = ?
		LIMIT 1
	`, storeID).Scan(&userStatus, &openT, &closeT)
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
	writeJSON(w, http.StatusOK, map[string]any{"id": storeID, "manual_open": body.IsOpen, "is_open": storeOpen(body.IsOpen, openT, closeT, time.Now())})
}

func normalizePromoServiceType(raw string) string {
	switch strings.ToUpper(strings.TrimSpace(raw)) {
	case "FLEX_FOOD", "FLEX_RIDE", "FLEX_SEND", "ALL":
		return strings.ToUpper(strings.TrimSpace(raw))
	default:
		return "ALL"
	}
}

func (s *Server) handlePromotions(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		if s.db == nil {
			writeMediaError(w, errMediaNoDB)
			return
		}
		isAdminPath := strings.HasPrefix(r.URL.Path, "/v1/admin/")
		query := `
			SELECT p.id, p.code, p.title, COALESCE(p.description, ''),
			       COALESCE(p.service_type, 'ALL'), COALESCE(p.store_id, ''), COALESCE(st.store_name, ''),
			       COALESCE(p.banner_url, ''), p.discount_type, p.discount_value,
			       p.min_order_amount, COALESCE(p.max_discount_amount, 0), p.quota, p.used_count,
			       p.start_at, p.end_at, p.is_active
			FROM promotions p
			LEFT JOIN stores st ON st.id = p.store_id
		`
		if !isAdminPath {
			query += `
			WHERE p.is_active = 1
			  AND (p.start_at IS NULL OR p.start_at <= NOW())
			  AND (p.end_at IS NULL OR p.end_at >= NOW())
			  AND (p.quota = 0 OR p.used_count < p.quota)
			  AND (p.store_id IS NULL OR EXISTS (SELECT 1 FROM users u WHERE u.id=st.user_id AND u.status='ACTIVE'))
			`
		}
		query += ` ORDER BY p.is_active DESC, p.created_at DESC`
		rows, err := s.db.QueryContext(r.Context(), query)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer rows.Close()
		list := []map[string]any{}
		for rows.Next() {
			var (
				id, code, title, desc, serviceType, storeID, storeName, bannerURL, dType string
				dVal, minOrd, maxDisc                                                    int64
				quota, usedCount, isActive                                               int
				startAt                                                                  time.Time
				endAt                                                                    sql.NullTime
			)
			if err := rows.Scan(&id, &code, &title, &desc, &serviceType, &storeID, &storeName, &bannerURL, &dType, &dVal, &minOrd, &maxDisc, &quota, &usedCount, &startAt, &endAt, &isActive); err != nil {
				writeMediaError(w, err)
				return
			}
			var storeIDOut any
			if storeID != "" {
				storeIDOut = storeID
			}
			var endAtOut any
			if endAt.Valid {
				endAtOut = endAt.Time.Format(time.RFC3339)
			}
			list = append(list, map[string]any{
				"id":                  id,
				"code":                code,
				"title":               title,
				"description":         desc,
				"service_type":        normalizePromoServiceType(serviceType),
				"store_id":            storeIDOut,
				"store_name":          storeName,
				"banner_url":          bannerURL,
				"discount_type":       dType,
				"discount_value":      dVal,
				"min_order_amount":    minOrd,
				"max_discount_amount": maxDisc,
				"quota":               quota,
				"used_count":          usedCount,
				"start_at":            startAt.Format(time.RFC3339),
				"end_at":              endAtOut,
				"is_active":           isActive == 1,
			})
		}
		if err := rows.Err(); err != nil {
			writeMediaError(w, err)
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"promotions": list})

	case http.MethodPost:
		if !s.checkAdminRequest(w, r) {
			return
		}
		var in struct {
			Code              string  `json:"code"`
			Title             string  `json:"title"`
			Description       string  `json:"description"`
			ServiceType       string  `json:"service_type"`
			StoreID           *string `json:"store_id"`
			BannerURL         string  `json:"banner_url"`
			DiscountType      string  `json:"discount_type"`
			DiscountValue     int64   `json:"discount_value"`
			MinOrderAmount    int64   `json:"min_order_amount"`
			MaxDiscountAmount int64   `json:"max_discount_amount"`
			Quota             int     `json:"quota"`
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
		serviceType := normalizePromoServiceType(in.ServiceType)
		var storeIDVal any = nil
		if in.StoreID != nil && strings.TrimSpace(*in.StoreID) != "" {
			storeIDVal = strings.TrimSpace(*in.StoreID)
			if serviceType == "ALL" {
				serviceType = "FLEX_FOOD"
			}
		}
		var bannerVal any = nil
		if strings.TrimSpace(in.BannerURL) != "" {
			bannerVal = strings.TrimSpace(in.BannerURL)
		}
		if in.Quota <= 0 {
			in.Quota = 100
		}
		id := newUUIDv4()
		_, err := s.db.ExecContext(r.Context(), `
			INSERT INTO promotions (id, code, title, description, service_type, store_id, banner_url, discount_type, discount_value, min_order_amount, max_discount_amount, quota, used_count, start_at, end_at, is_active)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, NOW(), DATE_ADD(NOW(), INTERVAL 90 DAY), 1)
		`, id, code, title, in.Description, serviceType, storeIDVal, bannerVal, dType, in.DiscountValue, in.MinOrderAmount, in.MaxDiscountAmount, in.Quota)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]any{
			"id":           id,
			"code":         code,
			"title":        title,
			"service_type": serviceType,
			"store_id":     storeIDVal,
			"banner_url":   bannerVal,
		})

	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) handlePromotionByID(w http.ResponseWriter, r *http.Request) {
	path := r.URL.Path
	path = strings.TrimPrefix(path, "/v1/admin/promotions/")
	path = strings.TrimPrefix(path, "/v1/promotions/")
	id := strings.Trim(path, "/")
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "promotion id is required"})
		return
	}
	if r.Method == http.MethodDelete {
		if !s.checkAdminRequest(w, r) {
			return
		}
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
	if r.Method != http.MethodPut && r.Method != http.MethodPatch {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if !s.checkAdminRequest(w, r) {
		return
	}
	var in struct {
		Title             *string `json:"title"`
		Description       *string `json:"description"`
		ServiceType       *string `json:"service_type"`
		StoreID           *string `json:"store_id"`
		BannerURL         *string `json:"banner_url"`
		DiscountValue     *int64  `json:"discount_value"`
		MinOrderAmount    *int64  `json:"min_order_amount"`
		MaxDiscountAmount *int64  `json:"max_discount_amount"`
		Quota             *int    `json:"quota"`
		IsActive          *bool   `json:"is_active"`
	}
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if s.db == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]any{"error": "database unavailable"})
		return
	}
	var exists int
	if err := s.db.QueryRowContext(r.Context(), `SELECT COUNT(*) FROM promotions WHERE id = ?`, id).Scan(&exists); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	if exists == 0 {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Promotion not found"})
		return
	}

	var sets []string
	var args []any
	if in.Title != nil {
		sets = append(sets, "title = ?")
		args = append(args, strings.TrimSpace(*in.Title))
	}
	if in.Description != nil {
		sets = append(sets, "description = ?")
		args = append(args, strings.TrimSpace(*in.Description))
	}
	serviceTypeSet := false
	if in.ServiceType != nil {
		st := normalizePromoServiceType(*in.ServiceType)
		if in.StoreID != nil && strings.TrimSpace(*in.StoreID) != "" && st == "ALL" {
			st = "FLEX_FOOD"
		}
		sets = append(sets, "service_type = ?")
		args = append(args, st)
		serviceTypeSet = true
	}
	if in.StoreID != nil {
		var sVal any = nil
		if strings.TrimSpace(*in.StoreID) != "" {
			sVal = strings.TrimSpace(*in.StoreID)
			if !serviceTypeSet {
				sets = append(sets, "service_type = 'FLEX_FOOD'")
			}
		}
		sets = append(sets, "store_id = ?")
		args = append(args, sVal)
	}
	if in.BannerURL != nil {
		var bVal any = nil
		if strings.TrimSpace(*in.BannerURL) != "" {
			bVal = strings.TrimSpace(*in.BannerURL)
		}
		sets = append(sets, "banner_url = ?")
		args = append(args, bVal)
	}
	if in.DiscountValue != nil {
		sets = append(sets, "discount_value = ?")
		args = append(args, *in.DiscountValue)
	}
	if in.MinOrderAmount != nil {
		sets = append(sets, "min_order_amount = ?")
		args = append(args, *in.MinOrderAmount)
	}
	if in.MaxDiscountAmount != nil {
		sets = append(sets, "max_discount_amount = ?")
		args = append(args, *in.MaxDiscountAmount)
	}
	if in.Quota != nil {
		sets = append(sets, "quota = ?")
		args = append(args, *in.Quota)
	}
	if in.IsActive != nil {
		val := 0
		if *in.IsActive {
			val = 1
		}
		sets = append(sets, "is_active = ?")
		args = append(args, val)
	}
	if len(sets) > 0 {
		args = append(args, id)
		if _, err := s.db.ExecContext(r.Context(), "UPDATE promotions SET "+strings.Join(sets, ", ")+" WHERE id = ?", args...); err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}
	writeJSON(w, http.StatusOK, map[string]any{"id": id, "updated": true})
}

func (s *Server) handleFavorites(w http.ResponseWriter, r *http.Request) {
	claims, err := s.extractClaims(r)
	if err != nil {
		authError(w, 401, "Sesi diperlukan")
		return
	}
	if s.db == nil {
		writeMediaError(w, errMediaNoDB)
		return
	}
	userID := claims.UserID
	if claims.Role == "ADMIN" && r.URL.Query().Get("user_id") != "" {
		userID = r.URL.Query().Get("user_id")
	}
	switch r.Method {
	case http.MethodGet:
		if userID == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "user_id or Bearer token is required"})
			return
		}
		rows, err := s.db.QueryContext(r.Context(), `
			SELECT id, user_id, target_type, COALESCE(store_id, ''), COALESCE(menu_id, ''), created_at
			FROM user_favorites WHERE user_id = ? ORDER BY created_at DESC, id DESC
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
				writeMediaError(w, err)
				return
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
		if err := rows.Err(); err != nil {
			writeMediaError(w, err)
			return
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
		if in.UserID != "" && claims.Role == "ADMIN" {
			userID = strings.TrimSpace(in.UserID)
		}
		tType := strings.ToUpper(strings.TrimSpace(in.TargetType))
		if userID == "" || (tType != "STORE" && tType != "MENU") {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "user_id and target_type (STORE or MENU) are required"})
			return
		}
		ctx := r.Context()
		tx, err := s.db.BeginTx(ctx, nil)
		if err != nil {
			writeMediaError(w, err)
			return
		}
		defer tx.Rollback()
		// A nullable unique key alone cannot serialize two devices favoriting the same store.
		var status string
		err = tx.QueryRowContext(ctx, `SELECT status FROM users WHERE id=? FOR UPDATE`, userID).Scan(&status)
		if errors.Is(err, sql.ErrNoRows) || err == nil && status != "ACTIVE" {
			authError(w, 401, "Sesi pengguna tidak valid")
			return
		}
		if err != nil {
			writeMediaError(w, err)
			return
		}
		sID, mID := "", ""
		if in.StoreID != nil {
			sID = strings.TrimSpace(*in.StoreID)
		}
		if in.MenuID != nil {
			mID = strings.TrimSpace(*in.MenuID)
		}
		var existingID string
		if tType == "MENU" {
			if mID == "" {
				authError(w, 400, "ID menu diperlukan")
				return
			}
			var store string
			err = tx.QueryRowContext(ctx, `SELECT m.store_id FROM store_menus m JOIN stores st ON st.id=m.store_id
				JOIN users u ON u.id=st.user_id WHERE m.id=? AND u.status='ACTIVE' AND m.is_available=1`, mID).Scan(&store)
			if errors.Is(err, sql.ErrNoRows) || err == nil && sID != "" && sID != store {
				authError(w, 404, "Menu tidak tersedia di restoran ini")
				return
			}
			if err != nil {
				writeMediaError(w, err)
				return
			}
			sID = store
			err = tx.QueryRowContext(ctx, `SELECT id FROM user_favorites WHERE user_id=? AND target_type='MENU' AND menu_id=? ORDER BY created_at DESC,id DESC LIMIT 1`, userID, mID).Scan(&existingID)
		} else {
			if sID == "" || mID != "" {
				authError(w, 400, "ID restoran diperlukan tanpa ID menu")
				return
			}
			var exists bool
			err = tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM stores st JOIN users u ON u.id=st.user_id WHERE st.id=? AND u.status='ACTIVE')`, sID).Scan(&exists)
			if err != nil {
				writeMediaError(w, err)
				return
			}
			if !exists {
				authError(w, 404, "Restoran tidak tersedia")
				return
			}
			err = tx.QueryRowContext(ctx, `SELECT id FROM user_favorites WHERE user_id=? AND target_type='STORE' AND store_id=? ORDER BY created_at DESC,id DESC LIMIT 1`, userID, sID).Scan(&existingID)
		}
		if err == nil {
			writeJSON(w, http.StatusOK, map[string]any{"id": existingID, "duplicate": true})
			return
		}
		if !errors.Is(err, sql.ErrNoRows) {
			writeMediaError(w, err)
			return
		}
		id := newUUIDv4()
		if _, err = tx.ExecContext(ctx, `INSERT INTO user_favorites (id,user_id,target_type,store_id,menu_id)
			VALUES (?,?,?,?,NULLIF(?,''))`, id, userID, tType, sID, mID); err != nil {
			writeMediaError(w, err)
			return
		}
		if err = tx.Commit(); err != nil {
			writeMediaError(w, err)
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
	id := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/favorites/"), "/")
	claims, err := s.extractClaims(r)
	if err != nil {
		authError(w, 401, "Sesi diperlukan")
		return
	}
	if s.db == nil {
		writeMediaError(w, errMediaNoDB)
		return
	}
	result, err := s.db.ExecContext(r.Context(), `DELETE FROM user_favorites WHERE id = ? AND user_id = ?`, id, claims.UserID)
	if err == nil {
		if n, _ := result.RowsAffected(); n != 1 {
			authError(w, 404, "Favorit tidak ditemukan")
			return
		}
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"deleted": true, "id": id})
}
