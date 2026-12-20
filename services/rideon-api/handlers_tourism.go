package main

import (
	"database/sql"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"
)

func (s *Server) handleTourism(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	s.listTourismDestinations(w, r, true)
}

func (s *Server) handleAdminTourism(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		s.listTourismDestinations(w, r, false)
	case http.MethodPost:
		var in struct {
			Title         string  `json:"title"`
			Subtitle      string  `json:"subtitle"`
			LocationLabel string  `json:"location_label"`
			Description   string  `json:"description"`
			ImageURL      string  `json:"image_url"`
			Lat           float64 `json:"lat"`
			Lng           float64 `json:"lng"`
			IsBestseller  *bool   `json:"is_bestseller"`
			SortOrder     int     `json:"sort_order"`
			IsActive      *bool   `json:"is_active"`
		}
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		title := strings.TrimSpace(in.Title)
		if title == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "title is required"})
			return
		}
		isBest := 1
		if in.IsBestseller != nil && !*in.IsBestseller {
			isBest = 0
		}
		isActive := 1
		if in.IsActive != nil && !*in.IsActive {
			isActive = 0
		}
		id := newUUIDv4()
		if s.db != nil {
			_, err := s.db.ExecContext(r.Context(), `
				INSERT INTO tourism_destinations (id, title, subtitle, location_label, description, image_url, lat, lng, is_bestseller, sort_order, is_active)
				VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
			`, id, title, strings.TrimSpace(in.Subtitle), strings.TrimSpace(in.LocationLabel), strings.TrimSpace(in.Description), strings.TrimSpace(in.ImageURL), in.Lat, in.Lng, isBest, in.SortOrder, isActive)
			if err != nil {
				writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
				return
			}
		}
		writeJSON(w, http.StatusCreated, map[string]any{
			"id":             id,
			"title":          title,
			"subtitle":       strings.TrimSpace(in.Subtitle),
			"location_label": strings.TrimSpace(in.LocationLabel),
			"description":    strings.TrimSpace(in.Description),
			"image_url":      strings.TrimSpace(in.ImageURL),
			"lat":            in.Lat,
			"lng":            in.Lng,
			"is_bestseller":  isBest == 1,
			"sort_order":     in.SortOrder,
			"is_active":      isActive == 1,
		})
	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) handleAdminTourismByID(w http.ResponseWriter, r *http.Request) {
	id := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/admin/tourism/"), "/")
	if id == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "tourism id is required"})
		return
	}
	switch r.Method {
	case http.MethodDelete:
		if s.db == nil {
			writeJSON(w, http.StatusOK, map[string]any{"id": id, "deleted": true})
			return
		}
		res, err := s.db.ExecContext(r.Context(), `DELETE FROM tourism_destinations WHERE id = ?`, id)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		if aff, _ := res.RowsAffected(); aff == 0 {
			writeJSON(w, http.StatusNotFound, map[string]any{"error": "Destination not found"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"id": id, "deleted": true})

	case http.MethodPut, http.MethodPatch:
		var in struct {
			Title         *string  `json:"title"`
			Subtitle      *string  `json:"subtitle"`
			LocationLabel *string  `json:"location_label"`
			Description   *string  `json:"description"`
			ImageURL      *string  `json:"image_url"`
			Lat           *float64 `json:"lat"`
			Lng           *float64 `json:"lng"`
			IsBestseller  *bool    `json:"is_bestseller"`
			SortOrder     *int     `json:"sort_order"`
			IsActive      *bool    `json:"is_active"`
		}
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		if s.db == nil {
			writeJSON(w, http.StatusOK, map[string]any{"id": id, "updated": true})
			return
		}
		var (
			title, subtitle, locLabel, desc, img string
			lat, lng                             float64
			isBest, sortOrder, isActive          int
		)
		err := s.db.QueryRowContext(r.Context(), `
			SELECT title, COALESCE(subtitle, ''), COALESCE(location_label, ''), COALESCE(description, ''),
			       COALESCE(image_url, ''), lat, lng, is_bestseller, sort_order, is_active
			FROM tourism_destinations WHERE id = ?
		`, id).Scan(&title, &subtitle, &locLabel, &desc, &img, &lat, &lng, &isBest, &sortOrder, &isActive)
		if errors.Is(err, sql.ErrNoRows) {
			writeJSON(w, http.StatusNotFound, map[string]any{"error": "Destination not found"})
			return
		}
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}

		if in.Title != nil && strings.TrimSpace(*in.Title) != "" {
			title = strings.TrimSpace(*in.Title)
		}
		if in.Subtitle != nil {
			subtitle = strings.TrimSpace(*in.Subtitle)
		}
		if in.LocationLabel != nil {
			locLabel = strings.TrimSpace(*in.LocationLabel)
		}
		if in.Description != nil {
			desc = strings.TrimSpace(*in.Description)
		}
		if in.ImageURL != nil {
			img = strings.TrimSpace(*in.ImageURL)
		}
		if in.Lat != nil {
			lat = *in.Lat
		}
		if in.Lng != nil {
			lng = *in.Lng
		}
		if in.IsBestseller != nil {
			if *in.IsBestseller {
				isBest = 1
			} else {
				isBest = 0
			}
		}
		if in.SortOrder != nil {
			sortOrder = *in.SortOrder
		}
		if in.IsActive != nil {
			if *in.IsActive {
				isActive = 1
			} else {
				isActive = 0
			}
		}

		_, err = s.db.ExecContext(r.Context(), `
			UPDATE tourism_destinations
			SET title = ?, subtitle = ?, location_label = ?, description = ?, image_url = ?,
			    lat = ?, lng = ?, is_bestseller = ?, sort_order = ?, is_active = ?
			WHERE id = ?
		`, title, subtitle, locLabel, desc, img, lat, lng, isBest, sortOrder, isActive, id)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{"id": id, "updated": true})

	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func (s *Server) listTourismDestinations(w http.ResponseWriter, r *http.Request, activeOnly bool) {
	if s.db == nil {
		writeJSON(w, http.StatusOK, map[string]any{"destinations": []map[string]any{}, "tourism": []map[string]any{}})
		return
	}
	query := `
		SELECT id, title, COALESCE(subtitle, ''), COALESCE(location_label, ''), COALESCE(description, ''),
		       COALESCE(image_url, ''), lat, lng, is_bestseller, sort_order, is_active, created_at
		FROM tourism_destinations
	`
	if activeOnly {
		query += ` WHERE is_active = 1`
	}
	query += ` ORDER BY sort_order ASC, created_at DESC`

	rows, err := s.db.QueryContext(r.Context(), query)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer rows.Close()

	list := []map[string]any{}
	for rows.Next() {
		var (
			id, title, subtitle, locLabel, desc, img string
			lat, lng                                 float64
			isBest, sortOrder, isActive              int
			createdAt                                time.Time
		)
		if err := rows.Scan(&id, &title, &subtitle, &locLabel, &desc, &img, &lat, &lng, &isBest, &sortOrder, &isActive, &createdAt); err != nil {
			continue
		}
		list = append(list, map[string]any{
			"id":             id,
			"title":          title,
			"subtitle":       subtitle,
			"location_label": locLabel,
			"description":    desc,
			"image_url":      img,
			"lat":            lat,
			"lng":            lng,
			"is_bestseller":  isBest == 1,
			"sort_order":     sortOrder,
			"is_active":      isActive == 1,
			"created_at":     createdAt.Format(time.RFC3339),
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"destinations": list,
		"tourism":      list,
	})
}

