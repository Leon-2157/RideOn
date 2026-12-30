package main

import (
	"bytes"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

type nearbyTourismCacheEntry struct {
	Items     []map[string]any
	ExpiresAt time.Time
}

var (
	nearbyTourismCacheMu sync.RWMutex
	nearbyTourismCache   = map[string]nearbyTourismCacheEntry{}
)

type tourismCandidate struct {
	ID            string
	Title         string
	Subtitle      string
	LocationLabel string
	Description   string
	ImageURL      string
	WikipediaTag  string
	Lat           float64
	Lng           float64
	DistanceKm    float64
}

func haversineKmTourism(lat1, lng1, lat2, lng2 float64) float64 {
	const r = 6371.0
	dLat := (lat2 - lat1) * math.Pi / 180.0
	dLng := (lng2 - lng1) * math.Pi / 180.0
	a := math.Sin(dLat/2)*math.Sin(dLat/2) +
		math.Cos(lat1*math.Pi/180.0)*math.Cos(lat2*math.Pi/180.0)*
			math.Sin(dLng/2)*math.Sin(dLng/2)
	c := 2 * math.Atan2(math.Sqrt(a), math.Sqrt(1-a))
	return math.Round(r*c*10) / 10
}

func formatTourismDistance(km float64) string {
	if km < 1 {
		return fmt.Sprintf("%d m dari lokasimu", int(math.Round(km*1000)))
	}
	return fmt.Sprintf("%.1f km dari lokasimu", km)
}

func osmCategorySubtitle(tags map[string]string) string {
	if t := strings.ToLower(tags["tourism"]); t != "" {
		switch t {
		case "attraction":
			return "Atraksi Wisata"
		case "viewpoint":
			return "Spot Panorama"
		case "museum":
			return "Museum"
		case "theme_park":
			return "Taman Rekreasi"
		case "zoo":
			return "Kebun Binatang"
		case "gallery":
			return "Galeri"
		case "camp_site":
			return "Area Camping"
		case "picnic_site":
			return "Area Piknik"
		}
	}
	if n := strings.ToLower(tags["natural"]); n != "" {
		switch n {
		case "beach":
			return "Pantai"
		case "waterfall":
			return "Air Terjun"
		case "peak":
			return "Gunung / Bukit"
		}
	}
	if l := strings.ToLower(tags["leisure"]); l != "" {
		switch l {
		case "park":
			return "Taman"
		case "nature_reserve":
			return "Cagar Alam"
		}
	}
	if h := strings.ToLower(tags["historic"]); h != "" {
		return "Wisata Sejarah"
	}
	if strings.EqualFold(tags["amenity"], "place_of_worship") {
		return "Wisata Religi"
	}
	return "Destinasi Wisata"
}

func (s *Server) handleNearbyTourism(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	lat, latErr := strconv.ParseFloat(strings.TrimSpace(r.URL.Query().Get("lat")), 64)
	lng, lngErr := strconv.ParseFloat(strings.TrimSpace(r.URL.Query().Get("lng")), 64)
	if latErr != nil || lngErr != nil || (lat == 0 && lng == 0) {
		s.listTourismDestinations(w, r, true)
		return
	}

	radiusKm := 20.0
	if rk, err := strconv.ParseFloat(strings.TrimSpace(r.URL.Query().Get("radius_km")), 64); err == nil && rk > 0 {
		radiusKm = rk
	}
	if radiusKm < 5 {
		radiusKm = 5
	} else if radiusKm > 50 {
		radiusKm = 50
	}
	limit := 6
	if lv, err := strconv.Atoi(strings.TrimSpace(r.URL.Query().Get("limit"))); err == nil && lv > 0 {
		limit = lv
	}
	if limit > 12 {
		limit = 12
	}

	serpApiKey := strings.TrimSpace(getEnv("SERPAPI_API_KEY", ""))
	googleKey := strings.TrimSpace(getEnv("GOOGLE_PLACES_API_KEY", ""))
	providerTag := "osm"
	if serpApiKey != "" {
		providerTag = "serp"
	} else if googleKey != "" {
		providerTag = "gp"
	}
	cacheKey := fmt.Sprintf("v5:%s:%.1f:%.1f:%.0f:%d:%s", providerTag, math.Round(lat*5)/5, math.Round(lng*5)/5, radiusKm, limit, strings.ToLower(q))
	nearbyTourismCacheMu.RLock()
	if entry, ok := nearbyTourismCache[cacheKey]; ok && time.Now().Before(entry.ExpiresAt) {
		nearbyTourismCacheMu.RUnlock()
		writeJSON(w, http.StatusOK, map[string]any{
			"destinations": entry.Items,
			"tourism":      entry.Items,
			"source":       "cache",
		})
		return
	}
	nearbyTourismCacheMu.RUnlock()

	if serpApiKey != "" {
		spItems, spErr := s.fetchSerpApiGoogleMapsTourism(r, serpApiKey, lat, lng, q, limit)
		if spErr == nil && len(spItems) > 0 {
			nearbyTourismCacheMu.Lock()
			nearbyTourismCache[cacheKey] = nearbyTourismCacheEntry{
				Items:     spItems,
				ExpiresAt: time.Now().Add(30 * 24 * time.Hour),
			}
			nearbyTourismCacheMu.Unlock()
			writeJSON(w, http.StatusOK, map[string]any{
				"destinations": spItems,
				"tourism":      spItems,
				"source":       "google_maps_serpapi",
			})
			return
		}
	}

	if googleKey != "" {
		gpItems, gpErr := s.fetchGooglePlacesTourism(r, googleKey, lat, lng, radiusKm, q, limit)
		if gpErr == nil && len(gpItems) > 0 {
			nearbyTourismCacheMu.Lock()
			nearbyTourismCache[cacheKey] = nearbyTourismCacheEntry{
				Items:     gpItems,
				ExpiresAt: time.Now().Add(6 * time.Hour),
			}
			nearbyTourismCacheMu.Unlock()
			writeJSON(w, http.StatusOK, map[string]any{
				"destinations": gpItems,
				"tourism":      gpItems,
				"source":       "google_places",
			})
			return
		}
	}

	var candidates []tourismCandidate
	source := "osm_nearby"
	dbRadius := radiusKm
	if q != "" {
		source = "osm_search"
		if dbRadius < 60 {
			dbRadius = 60
		}
		candidates = s.searchTourismNominatim(r, lat, lng, q, dbRadius, 18)
	} else {
		candidates = s.searchTourismOverpass(r, lat, lng, radiusKm, 25)
		if len(candidates) == 0 {
			source = "osm_search_fallback"
			candidates = s.searchTourismNominatim(r, lat, lng, "wisata", radiusKm, 18)
		}
	}

	// Always merge active curated/community destinations from MySQL `tourism_destinations`.
	dbItems := s.loadDBTourismCandidates(r, lat, lng, dbRadius, q)
	if len(dbItems) > 0 {
		seenTitle := make(map[string]bool, len(dbItems))
		merged := make([]tourismCandidate, 0, len(dbItems)+len(candidates))
		for _, d := range dbItems {
			seenTitle[strings.ToLower(strings.TrimSpace(d.Title))] = true
			merged = append(merged, d)
		}
		for _, c := range candidates {
			if !seenTitle[strings.ToLower(strings.TrimSpace(c.Title))] {
				merged = append(merged, c)
			}
		}
		candidates = merged
		if source == "osm_nearby" {
			source = "hybrid_db_osm"
		}
	}

	if len(candidates) == 0 {
		writeJSON(w, http.StatusOK, map[string]any{
			"destinations": []map[string]any{},
			"tourism":      []map[string]any{},
			"source":       source,
		})
		return
	}

	// Strictly drop anything outside radius (wider 60 km when user explicitly searches).
	maxDist := radiusKm + 2
	if q != "" && maxDist < 60 {
		maxDist = 60
	}
	filtered := make([]tourismCandidate, 0, len(candidates))
	for _, c := range candidates {
		if c.DistanceKm <= maxDist {
			filtered = append(filtered, c)
		}
	}
	candidates = filtered

	sort.Slice(candidates, func(i, j int) bool {
		return candidates[i].DistanceKm < candidates[j].DistanceKm
	})
	// Check up to 16 closest candidates to find the best ones WITH verified photos.
	if len(candidates) > 16 {
		candidates = candidates[:16]
	}

	// Enrich photos & short descriptions concurrently from Wikipedia with strict coordinate/title verification.
	var wg sync.WaitGroup
	for i := range candidates {
		wg.Add(1)
		go func(idx int) {
			defer wg.Done()
			img, desc := fetchVerifiedWikipediaSummaryAndImage(
				candidates[idx].Title,
				candidates[idx].WikipediaTag,
				candidates[idx].Lat,
				candidates[idx].Lng,
			)
			if img != "" && !isBadTourismImageURL(img) {
				candidates[idx].ImageURL = img
			}
			if desc != "" && candidates[idx].Description == "" {
				candidates[idx].Description = desc
			}
		}(i)
	}
	wg.Wait()

	// Merge any real community/admin uploaded photos stored in MySQL `tourism_destinations`.
	s.applySavedTourismPhotos(r, candidates)

	// Diversify recommendations across categories (Pantai, Bukit/Gunung, Air Terjun, Taman, Wisata Sejarah, Atraksi Wisata)
	// so `Terdekat` isn't filled with beaches only.
	finalItems := diversifyTourismByCategory(candidates, limit)

	list := make([]map[string]any, 0, len(finalItems))
	for i, c := range finalItems {
		desc := c.Description
		if desc == "" {
			desc = fmt.Sprintf("%s berjarak %.1f km dari lokasi Anda.", c.Subtitle, c.DistanceKm)
		}
		list = append(list, map[string]any{
			"id":             c.ID,
			"title":          c.Title,
			"subtitle":       c.Subtitle,
			"location_label": c.LocationLabel,
			"description":    desc,
			"image_url":      c.ImageURL,
			"lat":            c.Lat,
			"lng":            c.Lng,
			"is_bestseller":  i < 2,
			"sort_order":     i,
			"is_active":      true,
			"distance_km":    c.DistanceKm,
		})
	}

	nearbyTourismCacheMu.Lock()
	nearbyTourismCache[cacheKey] = nearbyTourismCacheEntry{
		Items:     list,
		ExpiresAt: time.Now().Add(6 * time.Hour),
	}
	nearbyTourismCacheMu.Unlock()

	writeJSON(w, http.StatusOK, map[string]any{
		"destinations": list,
		"tourism":      list,
		"source":       source,
	})
}

func (s *Server) fetchSerpApiGoogleMapsTourism(r *http.Request, apiKey string, lat, lng float64, q string, limit int) ([]map[string]any, error) {
	if limit < 1 {
		limit = 6
	}
	if limit > 12 {
		limit = 12
	}
	searchQ := strings.TrimSpace(q)
	if searchQ == "" {
		searchQ = "tempat wisata"
	}
	ll := fmt.Sprintf("@%.5f,%.5f,12z", lat, lng)
	apiURL := fmt.Sprintf(
		"https://serpapi.com/search.json?engine=google_maps&type=search&hl=id&gl=id&q=%s&ll=%s&api_key=%s",
		url.QueryEscape(searchQ),
		url.QueryEscape(ll),
		url.QueryEscape(apiKey),
	)
	client := &http.Client{Timeout: 10 * time.Second}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, apiURL, nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("serpapi HTTP %d", resp.StatusCode)
	}

	var parsed struct {
		LocalResults []struct {
			PlaceID        string  `json:"place_id"`
			Title          string  `json:"title"`
			Type           string  `json:"type"`
			Address        string  `json:"address"`
			Description    string  `json:"description"`
			Thumbnail      string  `json:"thumbnail"`
			Rating         float64 `json:"rating"`
			Reviews        int     `json:"reviews"`
			GpsCoordinates struct {
				Latitude  float64 `json:"latitude"`
				Longitude float64 `json:"longitude"`
			} `json:"gps_coordinates"`
		} `json:"local_results"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&parsed); err != nil {
		return nil, err
	}

	// Build candidate list and compute real distances.
	type spItem struct {
		id, title, subtitle, desc, thumb, address string
		lat, lng, dist, rating                    float64
	}
	items := make([]spItem, 0, len(parsed.LocalResults))
	for _, lr := range parsed.LocalResults {
		title := strings.TrimSpace(lr.Title)
		if title == "" {
			continue
		}
		pLat := lr.GpsCoordinates.Latitude
		pLng := lr.GpsCoordinates.Longitude
		if pLat == 0 && pLng == 0 {
			continue
		}
		dist := haversineKmTourism(lat, lng, pLat, pLng)
		if dist > 65 {
			continue
		}
		// Elimination system: drop destinations rated below 3.0 stars (and unrated places on default feed).
		if lr.Rating > 0 && lr.Rating < 3.0 {
			continue
		}
		if strings.TrimSpace(q) == "" && lr.Rating < 3.0 {
			continue
		}
		subtitle := strings.TrimSpace(lr.Type)
		if subtitle == "" {
			subtitle = "Destinasi Wisata"
		}
		desc := strings.TrimSpace(lr.Description)
		if desc == "" {
			desc = strings.TrimSpace(lr.Address)
		}
		id := strings.TrimSpace(lr.PlaceID)
		if id == "" {
			id = fmt.Sprintf("sp-%d", len(items))
		}
		if len(id) > 36 {
			id = id[:36]
		}
		items = append(items, spItem{
			id:       id,
			title:    title,
			subtitle: subtitle,
			desc:     desc,
			thumb:    strings.TrimSpace(lr.Thumbnail),
			address:  strings.TrimSpace(lr.Address),
			lat:      pLat,
			lng:      pLng,
			dist:     dist,
			rating:   lr.Rating,
		})
	}
	sort.Slice(items, func(i, j int) bool {
		return items[i].dist < items[j].dist
	})

	// Diversify by type on default nearby view so `Terdekat` has a variety of places.
	out := make([]map[string]any, 0, limit)
	used := make([]bool, len(items))
	seenType := map[string]bool{}
	appendItem := func(it spItem, idx int) {
		locLabel := formatTourismDistance(it.dist)
		if it.rating > 0 {
			locLabel = fmt.Sprintf("%s · ★ %.1f", locLabel, it.rating)
		}
		desc := it.desc
		if desc == "" {
			desc = fmt.Sprintf("%s berjarak %.1f km dari lokasi Anda.", it.subtitle, it.dist)
		}
		out = append(out, map[string]any{
			"id":             it.id,
			"title":          it.title,
			"subtitle":       it.subtitle,
			"location_label": locLabel,
			"description":    desc,
			"image_url":      it.thumb,
			"lat":            it.lat,
			"lng":            it.lng,
			"is_bestseller":  it.rating >= 4.4 || idx < 2,
			"sort_order":     idx,
			"is_active":      true,
			"distance_km":    it.dist,
			"rating":         it.rating,
		})
	}
	if strings.TrimSpace(q) == "" {
		for i, it := range items {
			if len(out) >= limit {
				break
			}
			tKey := strings.ToLower(it.subtitle)
			if !seenType[tKey] && it.thumb != "" {
				seenType[tKey] = true
				used[i] = true
				appendItem(it, len(out))
			}
		}
	}
	for i, it := range items {
		if len(out) >= limit {
			break
		}
		if !used[i] {
			used[i] = true
			appendItem(it, len(out))
		}
	}
	return out, nil
}

func (s *Server) fetchGooglePlacesTourism(r *http.Request, apiKey string, lat, lng, radiusKm float64, q string, limit int) ([]map[string]any, error) {
	if limit < 1 {
		limit = 6
	}
	if limit > 20 {
		limit = 20
	}
	var (
		endpoint string
		bodyMap  map[string]any
	)
	if q != "" {
		endpoint = "https://places.googleapis.com/v1/places:searchText"
		bodyMap = map[string]any{
			"textQuery":      q + " wisata",
			"languageCode":   "id",
			"maxResultCount": limit,
			"locationBias": map[string]any{
				"circle": map[string]any{
					"center": map[string]any{"latitude": lat, "longitude": lng},
					"radius": radiusKm * 1000.0,
				},
			},
		}
	} else {
		endpoint = "https://places.googleapis.com/v1/places:searchNearby"
		bodyMap = map[string]any{
			"includedTypes":  []string{"tourist_attraction", "beach", "park", "museum", "national_park", "monument", "amusement_park", "zoo"},
			"languageCode":   "id",
			"maxResultCount": limit,
			"rankPreference": "DISTANCE",
			"locationRestriction": map[string]any{
				"circle": map[string]any{
					"center": map[string]any{"latitude": lat, "longitude": lng},
					"radius": radiusKm * 1000.0,
				},
			},
		}
	}

	rawBody, err := json.Marshal(bodyMap)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodPost, endpoint, bytes.NewReader(rawBody))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-Goog-Api-Key", apiKey)
	req.Header.Set("X-Goog-FieldMask", "places.id,places.displayName,places.formattedAddress,places.location,places.rating,places.userRatingCount,places.primaryTypeDisplayName,places.editorialSummary,places.photos")

	client := &http.Client{Timeout: 8 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("google places HTTP %d", resp.StatusCode)
	}

	var parsed struct {
		Places []struct {
			ID               string `json:"id"`
			FormattedAddress string `json:"formattedAddress"`
			DisplayName      struct {
				Text string `json:"text"`
			} `json:"displayName"`
			PrimaryTypeDisplayName struct {
				Text string `json:"text"`
			} `json:"primaryTypeDisplayName"`
			EditorialSummary struct {
				Text string `json:"text"`
			} `json:"editorialSummary"`
			Location struct {
				Latitude  float64 `json:"latitude"`
				Longitude float64 `json:"longitude"`
			} `json:"location"`
			Rating          float64 `json:"rating"`
			UserRatingCount int     `json:"userRatingCount"`
			Photos          []struct {
				Name string `json:"name"`
			} `json:"photos"`
		} `json:"places"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&parsed); err != nil {
		return nil, err
	}

	baseURL := strings.TrimRight(s.publicBaseURL, "/")
	out := make([]map[string]any, 0, len(parsed.Places))
	for i, p := range parsed.Places {
		title := strings.TrimSpace(p.DisplayName.Text)
		if title == "" {
			continue
		}
		imgURL := ""
		if len(p.Photos) > 0 && strings.TrimSpace(p.Photos[0].Name) != "" {
			imgURL = baseURL + "/v1/tourism/photo?ref=" + url.QueryEscape(strings.TrimSpace(p.Photos[0].Name))
		}
		if q == "" && imgURL == "" {
			continue
		}
		if p.Rating > 0 && p.Rating < 3.0 {
			continue
		}
		if q == "" && p.Rating < 3.0 {
			continue
		}
		dist := haversineKmTourism(lat, lng, p.Location.Latitude, p.Location.Longitude)
		subtitle := strings.TrimSpace(p.PrimaryTypeDisplayName.Text)
		if subtitle == "" {
			subtitle = "Destinasi Wisata"
		}
		locLabel := formatTourismDistance(dist)
		if p.Rating > 0 {
			locLabel = fmt.Sprintf("%s · ★ %.1f", locLabel, p.Rating)
		}
		desc := strings.TrimSpace(p.EditorialSummary.Text)
		if desc == "" {
			desc = strings.TrimSpace(p.FormattedAddress)
		}
		if desc == "" {
			desc = fmt.Sprintf("%s berjarak %.1f km dari lokasi Anda.", subtitle, dist)
		}
		out = append(out, map[string]any{
			"id":             "gp-" + p.ID,
			"title":          title,
			"subtitle":       subtitle,
			"location_label": locLabel,
			"description":    desc,
			"image_url":      imgURL,
			"lat":            p.Location.Latitude,
			"lng":            p.Location.Longitude,
			"is_bestseller":  p.Rating >= 4.4 || i < 2,
			"sort_order":     i,
			"is_active":      true,
			"distance_km":    dist,
			"rating":         p.Rating,
		})
	}
	return out, nil
}

func (s *Server) handleTourismPhoto(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	apiKey := strings.TrimSpace(getEnv("GOOGLE_PLACES_API_KEY", ""))
	if apiKey == "" {
		http.NotFound(w, r)
		return
	}
	ref := strings.TrimSpace(r.URL.Query().Get("ref"))
	if !strings.HasPrefix(ref, "places/") || !strings.Contains(ref, "/photos/") || strings.Contains(ref, "..") {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "invalid photo reference"})
		return
	}
	mediaURL := fmt.Sprintf("https://places.googleapis.com/v1/%s/media?maxWidthPx=900&key=%s", ref, url.QueryEscape(apiKey))
	client := &http.Client{Timeout: 8 * time.Second}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, mediaURL, nil)
	if err != nil {
		http.Error(w, "failed to prepare request", http.StatusInternalServerError)
		return
	}
	resp, err := client.Do(req)
	if err != nil {
		http.Error(w, "failed to fetch photo", http.StatusBadGateway)
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		http.Error(w, "photo unavailable", resp.StatusCode)
		return
	}
	if ct := resp.Header.Get("Content-Type"); ct != "" {
		w.Header().Set("Content-Type", ct)
	}
	w.Header().Set("Cache-Control", "public, max-age=86400")
	_, _ = io.Copy(w, resp.Body)
}

func isNoisyTourismName(name string) bool {
	lower := strings.ToLower(strings.TrimSpace(name))
	if len(lower) < 4 {
		return true
	}
	for _, bad := range []string{"kantin", "cafeteria", "kafe ", "cafe ", "kantor", "spbu", "pos ", "gerbang", "parkir", "toilet", "musholla", "warung", "toko ", "pt ", "cv ", "smp ", "sma ", "sdn ", "smk ", "tk "} {
		if strings.Contains(lower, bad) {
			return true
		}
	}
	return false
}

func isBadTourismImageURL(raw string) bool {
	lower := strings.ToLower(raw)
	for _, bad := range []string{"flag", "coat_of_arms", "lambang", "logo", "icon", "map", "peta", "locator", "gevechten", "sketch", "diagram", ".svg"} {
		if strings.Contains(lower, bad) {
			return true
		}
	}
	return false
}

func (s *Server) searchTourismOverpass(r *http.Request, lat, lng, radiusKm float64, maxItems int) []tourismCandidate {
	radiusM := int(radiusKm * 1000)
	// Focus on real tourist spots; allow natural=peak only when name explicitly mentions gunung/bukit.
	query := fmt.Sprintf(`[out:json][timeout:6];(
		nwr["tourism"~"^(attraction|viewpoint|museum|theme_park|zoo|gallery|camp_site|picnic_site)$"]["name"](around:%d,%.5f,%.5f);
		nwr["natural"~"^(beach|waterfall)$"]["name"](around:%d,%.5f,%.5f);
		nwr["natural"="peak"]["name"~"(Gunung|Bukit|Mount)",i](around:%d,%.5f,%.5f);
		nwr["leisure"~"^(park|nature_reserve)$"]["name"](around:%d,%.5f,%.5f);
		nwr["historic"~"^(monument|memorial|castle|ruins)$"]["name"](around:%d,%.5f,%.5f);
	);out center %d;`, radiusM, lat, lng, radiusM, lat, lng, radiusM, lat, lng, radiusM, lat, lng, radiusM, lat, lng, maxItems*2)

	endpoint := "https://overpass-api.de/api/interpreter?data=" + url.QueryEscape(query)
	client := &http.Client{Timeout: 7 * time.Second}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, endpoint, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("User-Agent", "RideOnApp/1.0 (+https://rideon.my.id)")
	resp, err := client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return nil
	}
	defer resp.Body.Close()

	var parsed struct {
		Elements []struct {
			Type   string            `json:"type"`
			ID     int64             `json:"id"`
			Lat    float64           `json:"lat"`
			Lon    float64           `json:"lon"`
			Center *struct {
				Lat float64 `json:"lat"`
				Lon float64 `json:"lon"`
			} `json:"center"`
			Tags map[string]string `json:"tags"`
		} `json:"elements"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&parsed); err != nil {
		return nil
	}

	seen := map[string]bool{}
	out := make([]tourismCandidate, 0, len(parsed.Elements))
	for _, el := range parsed.Elements {
		name := strings.TrimSpace(el.Tags["name"])
		if name == "" || isNoisyTourismName(name) {
			continue
		}
		key := strings.ToLower(name)
		if seen[key] {
			continue
		}
		eLat, eLng := el.Lat, el.Lon
		if (eLat == 0 && eLng == 0) && el.Center != nil {
			eLat, eLng = el.Center.Lat, el.Center.Lon
		}
		if eLat == 0 && eLng == 0 {
			continue
		}
		seen[key] = true
		dist := haversineKmTourism(lat, lng, eLat, eLng)
		out = append(out, tourismCandidate{
			ID:            fmt.Sprintf("osm-%s-%d", el.Type, el.ID),
			Title:         name,
			Subtitle:      osmCategorySubtitle(el.Tags),
			LocationLabel: formatTourismDistance(dist),
			Description:   strings.TrimSpace(el.Tags["description"]),
			WikipediaTag:  strings.TrimSpace(el.Tags["wikipedia"]),
			Lat:           eLat,
			Lng:           eLng,
			DistanceKm:    dist,
		})
	}
	return out
}

func (s *Server) searchTourismNominatim(r *http.Request, lat, lng float64, q string, radiusKm float64, maxItems int) []tourismCandidate {
	base := strings.TrimRight(getEnv("NOMINATIM_BASE_URL", "https://nominatim.openstreetmap.org"), "/")
	delta := radiusKm / 111.0
	if delta < 0.15 {
		delta = 0.15
	}
	u := fmt.Sprintf("%s/search?format=jsonv2&addressdetails=1&extratags=1&limit=%d&q=%s&viewbox=%.5f,%.5f,%.5f,%.5f&bounded=1",
		base, maxItems, url.QueryEscape(q), lng-delta, lat+delta, lng+delta, lat-delta)

	client := &http.Client{Timeout: 7 * time.Second}
	req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, u, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("User-Agent", "RideOnApp/1.0 (+https://rideon.my.id)")
	req.Header.Set("Accept-Language", "id")
	resp, err := client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return nil
	}
	defer resp.Body.Close()

	var rows []struct {
		PlaceID     int64             `json:"place_id"`
		Name        string            `json:"name"`
		DisplayName string            `json:"display_name"`
		Class       string            `json:"class"`
		Type        string            `json:"type"`
		Lat         string            `json:"lat"`
		Lon         string            `json:"lon"`
		Extratags   map[string]string `json:"extratags"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&rows); err != nil {
		return nil
	}

	seen := map[string]bool{}
	out := make([]tourismCandidate, 0, len(rows))
	for _, row := range rows {
		title := strings.TrimSpace(row.Name)
		if title == "" {
			parts := strings.Split(row.DisplayName, ",")
			title = strings.TrimSpace(parts[0])
		}
		if title == "" || isNoisyTourismName(title) {
			continue
		}
		key := strings.ToLower(title)
		if seen[key] {
			continue
		}
		eLat, err1 := strconv.ParseFloat(row.Lat, 64)
		eLng, err2 := strconv.ParseFloat(row.Lon, 64)
		if err1 != nil || err2 != nil {
			continue
		}
		seen[key] = true
		dist := haversineKmTourism(lat, lng, eLat, eLng)
		tags := map[string]string{
			row.Class: row.Type,
		}
		wiki := ""
		if row.Extratags != nil {
			wiki = strings.TrimSpace(row.Extratags["wikipedia"])
		}
		out = append(out, tourismCandidate{
			ID:            fmt.Sprintf("nom-%d", row.PlaceID),
			Title:         title,
			Subtitle:      osmCategorySubtitle(tags),
			LocationLabel: formatTourismDistance(dist),
			Description:   "",
			WikipediaTag:  wiki,
			Lat:           eLat,
			Lng:           eLng,
			DistanceKm:    dist,
		})
	}
	return out
}

// fetchVerifiedWikipediaSummaryAndImage only accepts a Wikipedia result when:
// 1. It has coordinates within 35 km of the OSM place, OR
// 2. Its Wikipedia page was explicitly tagged on the OSM element (`wikipedia`), OR
// 3. Its normalized page title closely matches the place name AND doesn't point to a far-away coordinate.
func fetchVerifiedWikipediaSummaryAndImage(title, wikiTag string, osmLat, osmLng float64) (string, string) {
	client := &http.Client{Timeout: 3500 * time.Millisecond}
	if wikiTag != "" {
		lang := "id"
		pageTitle := wikiTag
		if parts := strings.SplitN(wikiTag, ":", 2); len(parts) == 2 {
			lang = strings.ToLower(strings.TrimSpace(parts[0]))
			pageTitle = strings.TrimSpace(parts[1])
		}
		if lang == "id" || lang == "en" {
			apiURL := fmt.Sprintf("https://%s.wikipedia.org/api/rest_v1/page/summary/%s", lang, url.PathEscape(strings.ReplaceAll(pageTitle, " ", "_")))
			req, err := http.NewRequest(http.MethodGet, apiURL, nil)
			if err == nil {
				req.Header.Set("User-Agent", "RideOnApp/1.0 (+https://rideon.my.id)")
				if resp, dErr := client.Do(req); dErr == nil {
					defer resp.Body.Close()
					if resp.StatusCode == http.StatusOK {
						var parsed struct {
							Extract     string `json:"extract"`
							Coordinates *struct {
								Lat float64 `json:"lat"`
								Lon float64 `json:"lon"`
							} `json:"coordinates"`
							Thumbnail struct {
								Source string `json:"source"`
							} `json:"thumbnail"`
						}
						if json.NewDecoder(resp.Body).Decode(&parsed) == nil {
							if parsed.Coordinates != nil && haversineKmTourism(osmLat, osmLng, parsed.Coordinates.Lat, parsed.Coordinates.Lon) > 35 {
								return "", ""
							}
							return strings.TrimSpace(parsed.Thumbnail.Source), strings.TrimSpace(parsed.Extract)
						}
					}
				}
			}
		}
	}

	searchURL := fmt.Sprintf(
		"https://id.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=%s&gsrlimit=3&prop=coordinates|pageimages|extracts&piprop=thumbnail&pithumbsize=800&exintro=1&explaintext=1&exsentences=2&format=json",
		url.QueryEscape(title),
	)
	req, err := http.NewRequest(http.MethodGet, searchURL, nil)
	if err != nil {
		return "", ""
	}
	req.Header.Set("User-Agent", "RideOnApp/1.0 (+https://rideon.my.id)")
	resp, err := client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return "", ""
	}
	defer resp.Body.Close()

	var parsed struct {
		Query struct {
			Pages map[string]struct {
				Title       string `json:"title"`
				Extract     string `json:"extract"`
				Coordinates []struct {
					Lat float64 `json:"lat"`
					Lon float64 `json:"lon"`
				} `json:"coordinates"`
				Thumbnail struct {
					Source string `json:"source"`
				} `json:"thumbnail"`
			} `json:"pages"`
		} `json:"query"`
	}
	if json.NewDecoder(resp.Body).Decode(&parsed) != nil {
		return "", ""
	}
	normTarget := strings.ToLower(strings.TrimSpace(title))
	targetIsAdmin := strings.HasPrefix(normTarget, "kota ") || strings.HasPrefix(normTarget, "kabupaten ") || strings.HasPrefix(normTarget, "kecamatan ")
	for _, p := range parsed.Query.Pages {
		pageTitle := strings.ToLower(strings.TrimSpace(p.Title))
		// Never match a generic city/regency/village article for a specific tourist spot.
		if !targetIsAdmin {
			if strings.HasPrefix(pageTitle, "kota ") || strings.HasPrefix(pageTitle, "kabupaten ") ||
				strings.HasPrefix(pageTitle, "kecamatan ") || strings.HasPrefix(pageTitle, "provinsi ") ||
				strings.HasPrefix(pageTitle, "gampong ") || strings.HasPrefix(pageTitle, "desa ") ||
				strings.HasPrefix(pageTitle, "kelurahan ") || pageTitle == "aceh utara" {
				continue
			}
		}
		// Reject if Wikipedia page title doesn't actually refer to this place name.
		titleMatches := pageTitle == normTarget || strings.Contains(pageTitle, normTarget) || strings.Contains(normTarget, pageTitle)
		if !titleMatches {
			continue
		}
		// Reject if Wikipedia coordinates are > 35 km away (e.g. Bangka Belitung vs Lhokseumawe).
		if len(p.Coordinates) > 0 && haversineKmTourism(osmLat, osmLng, p.Coordinates[0].Lat, p.Coordinates[0].Lon) > 35 {
			continue
		}
		img := strings.TrimSpace(p.Thumbnail.Source)
		if isBadTourismImageURL(img) {
			img = ""
		}
		return img, strings.TrimSpace(p.Extract)
	}
	return "", ""
}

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

func (s *Server) loadDBTourismCandidates(r *http.Request, lat, lng, radiusKm float64, q string) []tourismCandidate {
	if s.db == nil {
		return nil
	}
	rows, err := s.db.QueryContext(r.Context(), `
		SELECT id, title, COALESCE(subtitle, ''), COALESCE(description, ''), COALESCE(image_url, ''), lat, lng
		FROM tourism_destinations
		WHERE is_active = 1
	`)
	if err != nil {
		return nil
	}
	defer rows.Close()

	normQ := strings.ToLower(strings.TrimSpace(q))
	out := make([]tourismCandidate, 0, 8)
	for rows.Next() {
		var id, title, subtitle, desc, img string
		var dLat, dLng float64
		if err := rows.Scan(&id, &title, &subtitle, &desc, &img, &dLat, &dLng); err != nil {
			continue
		}
		if dLat == 0 && dLng == 0 {
			continue
		}
		dist := haversineKmTourism(lat, lng, dLat, dLng)
		if dist > radiusKm {
			continue
		}
		if normQ != "" {
			hay := strings.ToLower(title + " " + subtitle + " " + desc)
			matched := true
			for _, tok := range strings.Fields(normQ) {
				if !strings.Contains(hay, tok) {
					matched = false
					break
				}
			}
			if !matched {
				continue
			}
		}
		if subtitle == "" {
			subtitle = "Destinasi Wisata"
		}
		out = append(out, tourismCandidate{
			ID:            id,
			Title:         title,
			Subtitle:      subtitle,
			LocationLabel: formatTourismDistance(dist),
			Description:   desc,
			ImageURL:      img,
			Lat:           dLat,
			Lng:           dLng,
			DistanceKm:    dist,
		})
	}
	return out
}

func (s *Server) applySavedTourismPhotos(r *http.Request, items []tourismCandidate) {
	if s.db == nil || len(items) == 0 {
		return
	}
	placeholders := make([]string, len(items))
	args := make([]any, len(items))
	idxByID := make(map[string]int, len(items))
	for i, it := range items {
		placeholders[i] = "?"
		args[i] = it.ID
		idxByID[it.ID] = i
	}
	query := "SELECT id, COALESCE(image_url, ''), COALESCE(description, '') FROM tourism_destinations WHERE id IN (" + strings.Join(placeholders, ",") + ")"
	rows, err := s.db.QueryContext(r.Context(), query, args...)
	if err != nil {
		return
	}
	defer rows.Close()
	for rows.Next() {
		var id, img, desc string
		if err := rows.Scan(&id, &img, &desc); err != nil {
			continue
		}
		if idx, ok := idxByID[id]; ok {
			if strings.TrimSpace(img) != "" {
				items[idx].ImageURL = strings.TrimSpace(img)
			}
			if strings.TrimSpace(desc) != "" && items[idx].Description == "" {
				items[idx].Description = strings.TrimSpace(desc)
			}
		}
	}
}

func diversifyTourismByCategory(candidates []tourismCandidate, limit int) []tourismCandidate {
	if len(candidates) <= limit {
		return candidates
	}
	// Prefer items that already have a real photo within the same category ordering.
	sorted := make([]tourismCandidate, len(candidates))
	copy(sorted, candidates)
	sort.SliceStable(sorted, func(i, j int) bool {
		hi := strings.TrimSpace(sorted[i].ImageURL) != ""
		hj := strings.TrimSpace(sorted[j].ImageURL) != ""
		if hi != hj {
			return hi
		}
		return sorted[i].DistanceKm < sorted[j].DistanceKm
	})

	picked := make([]tourismCandidate, 0, limit)
	used := make([]bool, len(sorted))
	seenCat := map[string]bool{}

	// Pass 1: one closest item per distinct category (e.g. Pantai, Gunung / Bukit, Air Terjun, Taman, Wisata Sejarah, Atraksi Wisata).
	for i, c := range sorted {
		if len(picked) >= limit {
			break
		}
		cat := strings.ToLower(strings.TrimSpace(c.Subtitle))
		if !seenCat[cat] {
			seenCat[cat] = true
			used[i] = true
			picked = append(picked, c)
		}
	}
	// Pass 2: fill remaining slots with closest unused items.
	for i, c := range sorted {
		if len(picked) >= limit {
			break
		}
		if !used[i] {
			used[i] = true
			picked = append(picked, c)
		}
	}
	return picked
}

func (s *Server) handleSubmitTourismPhoto(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if _, err := s.extractClaims(r); err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Silakan masuk terlebih dahulu untuk mengunggah foto wisata."})
		return
	}
	var in struct {
		ID            string  `json:"id"`
		Title         string  `json:"title"`
		Subtitle      string  `json:"subtitle"`
		LocationLabel string  `json:"location_label"`
		Description   string  `json:"description"`
		ImageURL      string  `json:"image_url"`
		Lat           float64 `json:"lat"`
		Lng           float64 `json:"lng"`
	}
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	id := strings.TrimSpace(in.ID)
	img := strings.TrimSpace(in.ImageURL)
	title := strings.TrimSpace(in.Title)
	if id == "" || img == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "id and image_url are required"})
		return
	}
	if len(id) > 36 {
		id = id[:36]
	}
	if title == "" {
		title = "Destinasi Wisata"
	}
	if s.db != nil {
		_, err := s.db.ExecContext(r.Context(), `
			INSERT INTO tourism_destinations (id, title, subtitle, location_label, description, image_url, lat, lng, is_bestseller, sort_order, is_active)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0, 50, 1)
			ON DUPLICATE KEY UPDATE
				image_url = VALUES(image_url),
				updated_at = NOW()
		`, id, title, strings.TrimSpace(in.Subtitle), strings.TrimSpace(in.LocationLabel), strings.TrimSpace(in.Description), img, in.Lat, in.Lng)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}

	// Clear nearby cache so every customer sees the new real photo immediately.
	nearbyTourismCacheMu.Lock()
	nearbyTourismCache = map[string]nearbyTourismCacheEntry{}
	nearbyTourismCacheMu.Unlock()

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":        true,
		"id":        id,
		"image_url": img,
	})
}

type tourismReviewsCacheEntry struct {
	Payload   map[string]any
	ExpiresAt time.Time
}

var (
	tourismReviewsCacheMu sync.RWMutex
	tourismReviewsCache   = map[string]tourismReviewsCacheEntry{}
)

func (s *Server) handleTourismReviews(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPost {
		s.handleSubmitTourismReview(w, r)
		return
	}
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	placeID := strings.TrimSpace(r.URL.Query().Get("place_id"))
	if placeID == "" {
		writeJSON(w, http.StatusOK, map[string]any{"reviews": []map[string]any{}})
		return
	}

	// 1. Load authentic RideOn community reviews from MySQL (always shown first).
	rideonReviews := []map[string]any{}
	if s.db != nil {
		rows, err := s.db.QueryContext(r.Context(), `
			SELECT id, user_name, rating, COALESCE(comment, ''), COALESCE(photo_url, ''), created_at
			FROM tourism_reviews
			WHERE place_id = ?
			ORDER BY created_at DESC
			LIMIT 20
		`, placeID)
		if err == nil {
			defer rows.Close()
			for rows.Next() {
				var id, name, comment, photo string
				var rating int
				var createdAt time.Time
				if err := rows.Scan(&id, &name, &rating, &comment, &photo, &createdAt); err != nil {
					continue
				}
				rideonReviews = append(rideonReviews, map[string]any{
					"id":        id,
					"author":    name,
					"avatar":    "",
					"rating":    float64(rating),
					"date":      createdAt.Format("02 Jan 2006"),
					"text":      comment,
					"photo_url": photo,
					"source":    "rideon",
				})
			}
		}
	}

	// 2. Load cached Google Maps reviews from SerpAPI for ChIJ place IDs.
	googleReviews := []map[string]any{}
	var gpRating float64
	var gpTotal int
	serpApiKey := strings.TrimSpace(getEnv("SERPAPI_API_KEY", ""))
	if strings.HasPrefix(placeID, "ChIJ") && serpApiKey != "" {
		tourismReviewsCacheMu.RLock()
		if entry, ok := tourismReviewsCache[placeID]; ok && time.Now().Before(entry.ExpiresAt) {
			tourismReviewsCacheMu.RUnlock()
			if raw, ok := entry.Payload["reviews"].([]map[string]any); ok {
				googleReviews = raw
			}
			if rt, ok := entry.Payload["rating"].(float64); ok {
				gpRating = rt
			}
			if tt, ok := entry.Payload["total_reviews"].(int); ok {
				gpTotal = tt
			}
		} else {
			tourismReviewsCacheMu.RUnlock()
			apiURL := fmt.Sprintf(
				"https://serpapi.com/search.json?engine=google_maps_reviews&hl=id&sort_by=qualityScore&place_id=%s&api_key=%s",
				url.QueryEscape(placeID),
				url.QueryEscape(serpApiKey),
			)
			client := &http.Client{Timeout: 10 * time.Second}
			if req, err := http.NewRequestWithContext(r.Context(), http.MethodGet, apiURL, nil); err == nil {
				if resp, err := client.Do(req); err == nil && resp.StatusCode >= 200 && resp.StatusCode < 300 {
					var parsed struct {
						PlaceInfo struct {
							Rating  float64 `json:"rating"`
							Reviews int     `json:"reviews"`
						} `json:"place_info"`
						Reviews []struct {
							Rating  float64 `json:"rating"`
							Date    string  `json:"date"`
							Snippet string  `json:"snippet"`
							User    struct {
								Name      string `json:"name"`
								Thumbnail string `json:"thumbnail"`
							} `json:"user"`
						} `json:"reviews"`
					}
					if json.NewDecoder(resp.Body).Decode(&parsed) == nil {
						gpRating = parsed.PlaceInfo.Rating
						gpTotal = parsed.PlaceInfo.Reviews
						for _, rv := range parsed.Reviews {
							if len(googleReviews) >= 5 {
								break
							}
							text := strings.TrimSpace(rv.Snippet)
							if text == "" {
								continue
							}
							googleReviews = append(googleReviews, map[string]any{
								"author":    strings.TrimSpace(rv.User.Name),
								"avatar":    strings.TrimSpace(rv.User.Thumbnail),
								"rating":    rv.Rating,
								"date":      strings.TrimSpace(rv.Date),
								"text":      text,
								"photo_url": "",
								"source":    "google_maps",
							})
						}
						cachePayload := map[string]any{
							"reviews":       googleReviews,
							"rating":        gpRating,
							"total_reviews": gpTotal,
						}
						tourismReviewsCacheMu.Lock()
						tourismReviewsCache[placeID] = tourismReviewsCacheEntry{
							Payload:   cachePayload,
							ExpiresAt: time.Now().Add(30 * 24 * time.Hour),
						}
						tourismReviewsCacheMu.Unlock()
					}
					resp.Body.Close()
				} else if resp != nil {
					resp.Body.Close()
				}
			}
		}
	}

	combined := make([]map[string]any, 0, len(rideonReviews)+len(googleReviews))
	combined = append(combined, rideonReviews...)
	combined = append(combined, googleReviews...)

	writeJSON(w, http.StatusOK, map[string]any{
		"reviews":       combined,
		"rating":        gpRating,
		"total_reviews": gpTotal + len(rideonReviews),
	})
}

func (s *Server) handleSubmitTourismReview(w http.ResponseWriter, r *http.Request) {
	claims, err := s.extractClaims(r)
	if err != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Silakan masuk terlebih dahulu untuk menulis ulasan."})
		return
	}
	var in struct {
		PlaceID  string `json:"place_id"`
		Rating   int    `json:"rating"`
		Comment  string `json:"comment"`
		PhotoURL string `json:"photo_url"`
	}
	if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	placeID := strings.TrimSpace(in.PlaceID)
	comment := strings.TrimSpace(in.Comment)
	photoURL := strings.TrimSpace(in.PhotoURL)
	if placeID == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "place_id is required"})
		return
	}
	if comment == "" && photoURL == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Tulis komentar atau tambahkan foto terlebih dahulu."})
		return
	}
	rating := in.Rating
	if rating < 1 || rating > 5 {
		rating = 5
	}
	userName := strings.TrimSpace(claims.Name)
	if userName == "" {
		userName = "Pengunjung RideOn"
	}
	id := newUUIDv4()
	if s.db != nil {
		_, err := s.db.ExecContext(r.Context(), `
			INSERT INTO tourism_reviews (id, place_id, user_id, user_name, rating, comment, photo_url)
			VALUES (?, ?, ?, ?, ?, ?, ?)
		`, id, placeID, claims.UserID, userName, rating, comment, photoURL)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"review": map[string]any{
			"id":        id,
			"author":    userName,
			"avatar":    "",
			"rating":    float64(rating),
			"date":      time.Now().Format("02 Jan 2006"),
			"text":      comment,
			"photo_url": photoURL,
			"source":    "rideon",
		},
	})
}

type openverseCacheEntry struct {
	URLs      []string
	ExpiresAt time.Time
}

var (
	openverseCacheMu sync.RWMutex
	openverseCache   = map[string]openverseCacheEntry{}
)

func openverseQueryForPlace(subtitle, title, userQuery string) string {
	combined := strings.ToLower(subtitle + " " + title + " " + userQuery)
	switch {
	case strings.Contains(combined, "pantai") || strings.Contains(combined, "beach"):
		return "tropical beach indonesia"
	case strings.Contains(combined, "air terjun") || strings.Contains(combined, "waterfall"):
		return "waterfall indonesia nature"
	case strings.Contains(combined, "gunung") || strings.Contains(combined, "bukit") || strings.Contains(combined, "mountain"):
		return "mountain indonesia landscape"
	case strings.Contains(combined, "masjid") || strings.Contains(combined, "religi") || strings.Contains(combined, "mosque"):
		return "mosque indonesia architecture"
	case strings.Contains(combined, "museum") || strings.Contains(combined, "galeri"):
		return "museum indonesia"
	case strings.Contains(combined, "sejarah") || strings.Contains(combined, "tugu") || strings.Contains(combined, "monumen"):
		return "monument indonesia"
	case strings.Contains(combined, "waduk") || strings.Contains(combined, "danau") || strings.Contains(combined, "lake"):
		return "lake indonesia nature"
	case strings.Contains(combined, "taman") || strings.Contains(combined, "park"):
		return "city park indonesia green"
	default:
		return "indonesia tourism nature landscape"
	}
}

func fetchOpenverseCategoryPhotos(query string) []string {
	openverseCacheMu.RLock()
	if entry, ok := openverseCache[query]; ok && time.Now().Before(entry.ExpiresAt) {
		openverseCacheMu.RUnlock()
		return entry.URLs
	}
	openverseCacheMu.RUnlock()

	apiURL := fmt.Sprintf("https://api.openverse.org/v1/images/?q=%s&page_size=12&aspect_ratio=wide&mature=false", url.QueryEscape(query))
	client := &http.Client{Timeout: 5 * time.Second}
	req, err := http.NewRequest(http.MethodGet, apiURL, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("User-Agent", "RideOnApp/1.0 (+https://rideon.my.id)")
	resp, err := client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return nil
	}
	defer resp.Body.Close()

	var parsed struct {
		Results []struct {
			URL       string `json:"url"`
			Thumbnail string `json:"thumbnail"`
			Width     int    `json:"width"`
			Height    int    `json:"height"`
		} `json:"results"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&parsed); err != nil {
		return nil
	}

	urls := make([]string, 0, len(parsed.Results))
	for _, r := range parsed.Results {
		img := strings.TrimSpace(r.URL)
		if img == "" {
			img = strings.TrimSpace(r.Thumbnail)
		}
		if img == "" || isBadTourismImageURL(img) {
			continue
		}
		if strings.HasPrefix(img, "http://") || strings.HasPrefix(img, "https://") {
			urls = append(urls, img)
		}
	}

	if len(urls) > 0 {
		openverseCacheMu.Lock()
		openverseCache[query] = openverseCacheEntry{
			URLs:      urls,
			ExpiresAt: time.Now().Add(24 * time.Hour),
		}
		openverseCacheMu.Unlock()
	}
	return urls
}

func (s *Server) enrichTourismDescriptionsWithAI(r *http.Request, items []tourismCandidate) {
	if strings.TrimSpace(s.aiServiceURL) == "" || len(items) == 0 {
		return
	}
	missingIdx := make([]int, 0, len(items))
	lines := make([]string, 0, len(items))
	for i, it := range items {
		if strings.TrimSpace(it.Description) == "" {
			missingIdx = append(missingIdx, i)
			lines = append(lines, fmt.Sprintf("%d. %s (%s, %.1f km)", len(missingIdx), it.Title, it.Subtitle, it.DistanceKm))
		}
	}
	if len(missingIdx) == 0 {
		return
	}

	prompt := "Buatkan deskripsi singkat wisata (1 kalimat menarik dalam Bahasa Indonesia, tanpa mengarang fakta alamat provinsi lain) untuk tiap tempat berikut. Balas HANYA JSON array string berurutan sesuai nomor, tanpa markdown:\n" + strings.Join(lines, "\n")
	reqBody, _ := json.Marshal(map[string]any{
		"session_id": "tourism-desc-gen",
		"user_id":    "",
		"app_role":   "TOURISM",
		"message":    prompt,
	})
	client := &http.Client{Timeout: 8 * time.Second}
	aiReq, err := http.NewRequestWithContext(r.Context(), http.MethodPost, strings.TrimRight(s.aiServiceURL, "/")+"/ai/chat", bytes.NewReader(reqBody))
	if err != nil {
		return
	}
	aiReq.Header.Set("Content-Type", "application/json")
	if s.jwtSecret != "" {
		aiReq.Header.Set("X-Internal-Secret", s.jwtSecret)
	}
	resp, err := client.Do(aiReq)
	if err != nil || resp.StatusCode < 200 || resp.StatusCode >= 300 {
		if resp != nil {
			resp.Body.Close()
		}
		return
	}
	defer resp.Body.Close()

	var parsed struct {
		Reply string `json:"reply"`
	}
	if json.NewDecoder(resp.Body).Decode(&parsed) != nil {
		return
	}
	reply := strings.TrimSpace(parsed.Reply)
	start := strings.Index(reply, "[")
	end := strings.LastIndex(reply, "]")
	if start == -1 || end <= start {
		return
	}
	var descs []string
	if json.Unmarshal([]byte(reply[start:end+1]), &descs) != nil {
		return
	}
	for k, idx := range missingIdx {
		if k < len(descs) && strings.TrimSpace(descs[k]) != "" {
			items[idx].Description = strings.TrimSpace(descs[k])
		}
	}
}

