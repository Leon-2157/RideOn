package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"image"
	"image/jpeg"
	"image/png"
	"io"
	"log"
	"mime/multipart"
	"net/http"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strings"

	"golang.org/x/image/draw"
	_ "golang.org/x/image/webp"

	"rideon-api/internal/auth"
)

const (
	maxMenuImages      = 5
	maxMediaFileBytes  = 5 << 20
	maxMediaDimension  = 4096
	maxMediaPixels     = 12_000_000
	menuThumbnailSize  = 480
	homeBannerSetting  = "media.home_banner_url"
	publicUploadPrefix = "/uploads/"
)

var (
	errMediaForbidden = errors.New("media access denied")
	errMediaNoDB      = errors.New("media database unavailable")
	errMediaImage     = mediaInputError{"file must be a valid JPEG, PNG, or static WebP within the image limits"}
	errMediaSize      = mediaInputError{"image exceeds the 5 MiB limit"}
	legacyMenuName    = regexp.MustCompile(`^[0-9]+-[a-f0-9]{8}\.[a-z0-9]{1,10}$`)
	legacyStoredName  = regexp.MustCompile(`(?i)^[a-z0-9_-][a-z0-9_.-]*\.(jpe?g|png|webp)$`)
	legacyStoreSlug   = regexp.MustCompile(`^[a-zA-Z0-9-]+$`)
	managedMediaName  = regexp.MustCompile(`^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}\.(jpg|png|webp)$`)
	mediaIDPattern    = regexp.MustCompile(`^[a-zA-Z0-9_-]{1,36}$`)
)

type mediaInputError struct{ message string }

func (e mediaInputError) Error() string { return e.message }

func writeMediaError(w http.ResponseWriter, err error) {
	var input mediaInputError
	var tooLarge *http.MaxBytesError
	status, message := http.StatusInternalServerError, "Public media operation failed"
	switch {
	case errors.As(err, &tooLarge), errors.Is(err, errMediaSize):
		status, message = http.StatusRequestEntityTooLarge, "Upload exceeds the size limit"
	case errors.As(err, &input):
		status, message = http.StatusBadRequest, input.Error()
	case errors.Is(err, sql.ErrNoRows):
		status, message = http.StatusNotFound, "Media target not found"
	case errors.Is(err, errMediaForbidden):
		status, message = http.StatusForbidden, err.Error()
	case errors.Is(err, errMediaNoDB):
		status, message = http.StatusServiceUnavailable, err.Error()
	default:
		log.Printf("[RIDEON-API] public media: %v", err)
	}
	writeJSON(w, status, map[string]any{"error": message})
}

type mediaEntity bool

const (
	mediaStore mediaEntity = false
	mediaMenu  mediaEntity = true
)

func (kind mediaEntity) codesTable() string {
	if kind == mediaMenu {
		return "menu_media_codes"
	}
	return "store_media_codes"
}

type mediaSQL interface {
	ExecContext(context.Context, string, ...any) (sql.Result, error)
	QueryRowContext(context.Context, string, ...any) *sql.Row
}

type mediaIdentity struct {
	code uint64
	slug string
}

func (i mediaIdentity) displayCode() string { return fmt.Sprintf("%06d", i.code) }
func (i mediaIdentity) folder() string      { return i.displayCode() + "." + i.slug }

func seedMediaIdentity(ctx context.Context, db mediaSQL, kind mediaEntity, id string) error {
	entity, name := "stores", "store_name"
	if kind == mediaMenu {
		entity, name = "store_menus", "name"
	}
	codes := kind.codesTable()
	query := `INSERT INTO ` + codes + ` (entity_id, slug)
		SELECT e.id, COALESCE(NULLIF(TRIM(BOTH '-' FROM LEFT(REGEXP_REPLACE(LOWER(e.` + name + `) COLLATE utf8mb4_bin, '[^a-z0-9]+', '-', 1, 0, 'c'), 80)), ''), 'item')
		FROM ` + entity + ` e`
	var args []any
	if id == "" {
		query += ` LEFT JOIN ` + codes + ` c ON c.entity_id = e.id WHERE c.entity_id IS NULL`
	} else {
		query += ` WHERE e.id = ?`
		args = append(args, id)
	}
	_, err := db.ExecContext(ctx, query+` ORDER BY e.id ON DUPLICATE KEY UPDATE code = `+codes+`.code`, args...)
	return err
}

func ensureMediaIdentity(ctx context.Context, db mediaSQL, kind mediaEntity, id string) (mediaIdentity, error) {
	query := `SELECT code, slug FROM ` + kind.codesTable() + ` WHERE entity_id = ?`
	var identity mediaIdentity
	err := db.QueryRowContext(ctx, query, id).Scan(&identity.code, &identity.slug)
	if errors.Is(err, sql.ErrNoRows) {
		if err := seedMediaIdentity(ctx, db, kind, id); err != nil {
			return identity, err
		}
		err = db.QueryRowContext(ctx, query, id).Scan(&identity.code, &identity.slug)
	}
	return identity, err
}

func menuCategory(raw string) string {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "makanan", "makanan utama":
		return "Makanan"
	case "minuman":
		return "Minuman"
	case "cemilan", "camilan":
		return "Cemilan"
	default:
		return ""
	}
}

func catalogMenuCategory(raw string) string {
	if category := menuCategory(raw); category != "" {
		return category
	}
	return raw
}

func menuMediaDir(store, menu mediaIdentity, category string) string {
	category = menuCategory(category)
	if category == "" {
		category = "Makanan" // Preserve media access on pre-standardization categories.
	}
	return path.Join("restoran", store.folder(), "menu", strings.ToLower(category), menu.folder())
}

type mediaStoreRecord struct {
	id, name, userID, role, status, logo, banner string
}

func (st mediaStoreRecord) allowed(claims *auth.Claims, admin bool) bool {
	return st.role == "STORE" && st.status == "ACTIVE" &&
		(admin || (claims.Role == "STORE" && st.userID == claims.UserID))
}

const mediaStoreColumns = `st.id, st.store_name, st.user_id, u.role, u.status, COALESCE(st.logo_url, ''), COALESCE(st.banner_url, '')`

func (st *mediaStoreRecord) fields() []any {
	return []any{&st.id, &st.name, &st.userID, &st.role, &st.status, &st.logo, &st.banner}
}

func lockMediaStore(ctx context.Context, tx *sql.Tx, id string) (mediaStoreRecord, error) {
	var st mediaStoreRecord
	err := tx.QueryRowContext(ctx, `SELECT `+mediaStoreColumns+`
		FROM stores st JOIN users u ON u.id = st.user_id WHERE st.id = ? FOR UPDATE`, id).Scan(st.fields()...)
	return st, err
}

func lockOwnedMediaStore(ctx context.Context, tx *sql.Tx, id string, claims *auth.Claims) (mediaStoreRecord, error) {
	st, err := lockMediaStore(ctx, tx, id)
	if err == nil && !st.allowed(claims, claims.Role == "ADMIN") {
		err = errMediaForbidden
	}
	return st, err
}

func authorizeMediaAdmin(ctx context.Context, tx *sql.Tx, claims *auth.Claims) error {
	var role, status string
	err := tx.QueryRowContext(ctx, `SELECT role, status FROM users WHERE id = ? FOR SHARE`, claims.UserID).Scan(&role, &status)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && (role != "ADMIN" || status != "ACTIVE")) {
		return errMediaForbidden
	}
	return err
}

func (s *Server) mediaWriter(w http.ResponseWriter, r *http.Request, adminOnly bool) *auth.Claims {
	claims, err := s.extractClaims(r)
	if err != nil || claims.UserID == "" {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Bearer token required"})
		return nil
	}
	if claims.Role != "ADMIN" && (adminOnly || claims.Role != "STORE") {
		writeMediaError(w, errMediaForbidden)
		return nil
	}
	if s.db == nil {
		writeMediaError(w, errMediaNoDB)
		return nil
	}
	return claims
}

func (s *Server) beginMediaWrite(ctx context.Context, claims *auth.Claims) (*sql.Tx, error) {
	// Avoid gap locks when two requests lazily assign the same identity.
	tx, err := s.db.BeginTx(ctx, &sql.TxOptions{Isolation: sql.LevelReadCommitted})
	if err == nil && claims.Role == "ADMIN" {
		if err = authorizeMediaAdmin(ctx, tx, claims); err != nil {
			_ = tx.Rollback()
		}
	}
	return tx, err
}

func (s *Server) handlePublicMedia(w http.ResponseWriter, r *http.Request) {
	const base = "/v1/media/"
	parts := strings.Split(strings.TrimPrefix(r.URL.Path, base), "/")
	if strings.HasPrefix(r.URL.Path, base) {
		switch {
		case len(parts) == 3 && parts[0] == "stores" && mediaIDPattern.MatchString(parts[1]) && (parts[2] == "logo" || parts[2] == "banner"):
			if mediaMethod(w, r, http.MethodPost) {
				s.handleStoreMedia(w, r, parts[1], parts[2])
			}
			return
		case len(parts) == 3 && parts[0] == "menus" && mediaIDPattern.MatchString(parts[1]) && parts[2] == "images":
			if mediaMethod(w, r, http.MethodPut) {
				s.handleMenuMedia(w, r, parts[1])
			}
			return
		case len(parts) == 2 && parts[0] == "platform" && (parts[1] == "promo" || parts[1] == "wisata" || parts[1] == "beranda"):
			methods := []string{http.MethodPost}
			if parts[1] == "beranda" {
				methods = append(methods, http.MethodGet)
			}
			if mediaMethod(w, r, methods...) {
				if r.Method == http.MethodGet {
					s.handleHomeBanner(w, r)
				} else {
					s.handlePlatformMedia(w, r, parts[1])
				}
			}
			return
		}
	}
	writeJSON(w, http.StatusNotFound, map[string]any{"error": "Endpoint not found"})
}

func mediaMethod(w http.ResponseWriter, r *http.Request, allow ...string) bool {
	for _, method := range allow {
		if r.Method == method {
			return true
		}
	}
	w.Header().Set("Allow", strings.Join(allow, ", "))
	writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	return false
}

func parseMediaForm(w http.ResponseWriter, r *http.Request, maxFiles int) (*multipart.Form, error) {
	r.Body = http.MaxBytesReader(w, r.Body, int64(maxFiles*maxMediaFileBytes)+(64<<10))
	if err := r.ParseMultipartForm(1 << 20); err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) || errors.Is(err, multipart.ErrMessageTooLarge) {
			return nil, errMediaSize
		}
		return nil, mediaInputError{"Invalid multipart form"}
	}
	return r.MultipartForm, nil
}

func singleMediaFile(form *multipart.Form) (*multipart.FileHeader, error) {
	if len(form.File["file"]) != 1 || len(form.File) != 1 || len(form.Value) != 0 {
		return nil, mediaInputError{"Exactly one file is required"}
	}
	return form.File["file"][0], nil
}

func (s *Server) handleStoreMedia(w http.ResponseWriter, r *http.Request, id, kind string) {
	claims := s.mediaWriter(w, r, false)
	if claims == nil {
		return
	}
	form, err := parseMediaForm(w, r, 1)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer form.RemoveAll()
	header, err := singleMediaFile(form)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	ctx := r.Context()
	tx, err := s.beginMediaWrite(ctx, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer tx.Rollback()
	st, err := lockOwnedMediaStore(ctx, tx, id, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	identity, err := ensureMediaIdentity(ctx, tx, mediaStore, st.id)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	files := mediaWrites{root: s.uploadsDir}
	defer files.cleanup()
	url, err := files.upload(path.Join("restoran", identity.folder(), "profil"), header)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	column := "logo_url"
	if kind == "banner" {
		column = "banner_url"
		st.banner = url
	} else {
		st.logo = url
	}
	if _, err := tx.ExecContext(ctx, `UPDATE stores SET `+column+` = ? WHERE id = ?`, url, st.id); err != nil {
		writeMediaError(w, err)
		return
	}
	if err := files.commit(tx); err != nil {
		writeMediaError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"url": url, "logo_url": st.logo, "banner_url": st.banner})
}

func (s *Server) handlePlatformMedia(w http.ResponseWriter, r *http.Request, kind string) {
	claims := s.mediaWriter(w, r, true)
	if claims == nil {
		return
	}
	form, err := parseMediaForm(w, r, 1)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer form.RemoveAll()
	header, err := singleMediaFile(form)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	ctx := r.Context()
	tx, err := s.beginMediaWrite(ctx, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer tx.Rollback()
	files := mediaWrites{root: s.uploadsDir}
	defer files.cleanup()
	url, err := files.upload(path.Join("platform", kind), header)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	if kind == "beranda" {
		_, err = tx.ExecContext(ctx, "INSERT INTO system_settings (`key`, `value`) VALUES (?, ?) ON DUPLICATE KEY UPDATE `value` = ?", homeBannerSetting, url, url)
		if err != nil {
			writeMediaError(w, err)
			return
		}
	}
	if err := files.commit(tx); err != nil {
		writeMediaError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"url": url})
}

func (s *Server) handleHomeBanner(w http.ResponseWriter, r *http.Request) {
	if s.db == nil {
		writeMediaError(w, errMediaNoDB)
		return
	}
	var url string
	err := s.db.QueryRowContext(r.Context(), "SELECT `value` FROM system_settings WHERE `key` = ?", homeBannerSetting).Scan(&url)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		writeMediaError(w, err)
		return
	}
	if !managedMediaURL(url, "platform/beranda") {
		url = ""
	}
	w.Header().Set("Cache-Control", "no-cache")
	writeJSON(w, http.StatusOK, map[string]any{"image_url": url})
}

type menuImage struct {
	ID           string `json:"id"`
	ImageURL     string `json:"image_url"`
	ThumbnailURL string `json:"thumbnail_url,omitempty"`
	SortOrder    int    `json:"sort_order"`
	IsPrimary    bool   `json:"is_primary"`
}

type menuGallery struct {
	PhotoURL     string      `json:"photo_url"`
	ThumbnailURL string      `json:"thumbnail_url,omitempty"`
	ImageCount   int         `json:"image_count"`
	Images       []menuImage `json:"images"`
}

func describeGallery(images []menuImage) menuGallery {
	if images == nil {
		images = []menuImage{}
	}
	result := menuGallery{Images: images, ImageCount: len(images)}
	if len(images) > 0 {
		result.PhotoURL = images[0].ImageURL
	}
	for i := range images {
		images[i].SortOrder = i
		images[i].IsPrimary = i == 0
	}
	return result
}

// Only advertise derivatives that exist; old and migrated gallery rows need no schema change.
func (s *Server) addGalleryThumbnails(gallery *menuGallery) {
	for i := range gallery.Images {
		gallery.Images[i].ThumbnailURL = existingMenuThumbnail(s.uploadsDir, gallery.Images[i].ImageURL)
	}
	if len(gallery.Images) > 0 {
		gallery.ThumbnailURL = gallery.Images[0].ThumbnailURL
	}
}

func readMenuGallery(ctx context.Context, tx *sql.Tx, menuID string) ([]menuImage, error) {
	rows, err := tx.QueryContext(ctx, `SELECT id, image_url FROM store_menu_images WHERE menu_id = ? ORDER BY sort_order`, menuID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var images []menuImage
	for rows.Next() {
		var img menuImage
		if err := rows.Scan(&img.ID, &img.ImageURL); err != nil {
			return nil, err
		}
		images = append(images, img)
	}
	return images, rows.Err()
}

// Callers hold the menu row lock. Reinsert retained IDs to avoid unique-position collisions on swaps.
func replaceMenuGallery(ctx context.Context, tx *sql.Tx, menuID string, images []menuImage) (menuGallery, error) {
	gallery := describeGallery(images)
	if _, err := tx.ExecContext(ctx, `DELETE FROM store_menu_images WHERE menu_id = ?`, menuID); err != nil {
		return gallery, err
	}
	for _, img := range gallery.Images {
		if _, err := tx.ExecContext(ctx, `INSERT INTO store_menu_images (id, menu_id, image_url, sort_order) VALUES (?, ?, ?, ?)`, img.ID, menuID, img.ImageURL, img.SortOrder); err != nil {
			return gallery, err
		}
	}
	_, err := tx.ExecContext(ctx, `UPDATE store_menus SET photo_url = NULLIF(?, '') WHERE id = ?`, gallery.PhotoURL, menuID)
	return gallery, err
}

type galleryChoice struct {
	ID     *string `json:"id"`
	Upload *int    `json:"upload"`
}

func parseGalleryChoices(form *multipart.Form) ([]galleryChoice, error) {
	if len(form.Value) != 1 || len(form.Value["images"]) != 1 || len(form.File) > 1 || (len(form.File) == 1 && form.File["file"] == nil) {
		return nil, mediaInputError{"Expected images JSON and optional file parts"}
	}
	raw := form.Value["images"][0]
	if len(raw) > 4096 {
		return nil, mediaInputError{"Invalid images list"}
	}
	var choices []galleryChoice
	dec := json.NewDecoder(strings.NewReader(raw))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&choices); err != nil || choices == nil || dec.Decode(new(any)) != io.EOF {
		return nil, mediaInputError{"images must be a JSON array of id or upload entries"}
	}
	return choices, nil
}

func planMenuGallery(choices []galleryChoice, current []menuImage, fileCount int) ([]menuImage, error) {
	if len(choices) > maxMenuImages || fileCount > maxMenuImages {
		return nil, mediaInputError{"A menu may have at most five images"}
	}
	byID := make(map[string]menuImage, len(current))
	for _, img := range current {
		byID[img.ID] = img
	}
	result := make([]menuImage, len(choices))
	usedFiles := make(map[int]bool, fileCount)
	for i, choice := range choices {
		switch {
		case choice.ID != nil && choice.Upload == nil:
			img, ok := byID[*choice.ID]
			if !ok {
				return nil, mediaInputError{"Image ID must belong to this menu and appear only once"}
			}
			delete(byID, *choice.ID)
			result[i] = img
		case choice.ID == nil && choice.Upload != nil:
			index := *choice.Upload
			if index < 0 || index >= fileCount || usedFiles[index] {
				return nil, mediaInputError{"Upload index must reference a unique file part"}
			}
			usedFiles[index] = true
		default:
			return nil, mediaInputError{"Each image requires exactly one id or upload index"}
		}
	}
	if len(usedFiles) != fileCount {
		return nil, mediaInputError{"Each file part must be referenced in images"}
	}
	return result, nil
}

func (s *Server) handleMenuMedia(w http.ResponseWriter, r *http.Request, menuID string) {
	claims := s.mediaWriter(w, r, false)
	if claims == nil {
		return
	}
	form, err := parseMediaForm(w, r, maxMenuImages)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer form.RemoveAll()
	choices, err := parseGalleryChoices(form)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	ctx := r.Context()
	tx, err := s.beginMediaWrite(ctx, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	defer tx.Rollback()
	var storeID, id, category string
	if err := tx.QueryRowContext(ctx, `SELECT store_id FROM store_menus WHERE id = ?`, menuID).Scan(&storeID); err != nil {
		writeMediaError(w, err)
		return
	}
	st, err := lockOwnedMediaStore(ctx, tx, storeID, claims)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	if err := tx.QueryRowContext(ctx, `SELECT id, category FROM store_menus WHERE id = ? AND store_id = ? FOR UPDATE`, menuID, st.id).Scan(&id, &category); err != nil {
		writeMediaError(w, err)
		return
	}
	current, err := readMenuGallery(ctx, tx, id)
	if err != nil {
		writeMediaError(w, err)
		return
	}
	headers := form.File["file"]
	images, err := planMenuGallery(choices, current, len(headers))
	if err != nil {
		writeMediaError(w, err)
		return
	}
	files := mediaWrites{root: s.uploadsDir}
	defer files.cleanup()
	if len(headers) > 0 {
		dir, err := mediaMenuDirectory(ctx, tx, st.id, id, category)
		if err != nil {
			writeMediaError(w, err)
			return
		}
		for i, choice := range choices {
			if choice.Upload == nil {
				continue
			}
			url, err := files.upload(dir, headers[*choice.Upload])
			if err != nil {
				writeMediaError(w, err)
				return
			}
			images[i] = menuImage{ID: newUUIDv4(), ImageURL: url}
		}
	}
	gallery, err := replaceMenuGallery(ctx, tx, id, images)
	if err == nil {
		err = files.commit(tx)
	}
	if err != nil {
		writeMediaError(w, err)
		return
	}
	s.addGalleryThumbnails(&gallery)
	writeJSON(w, http.StatusOK, gallery)
}

func mediaMenuDirectory(ctx context.Context, tx *sql.Tx, storeID, menuID, category string) (string, error) {
	store, err := ensureMediaIdentity(ctx, tx, mediaStore, storeID)
	if err != nil {
		return "", err
	}
	menu, err := ensureMediaIdentity(ctx, tx, mediaMenu, menuID)
	if err != nil {
		return "", err
	}
	return menuMediaDir(store, menu, category), nil
}

// Writes publish unique filenames before the DB commit. Old versions remain served during migration.
// An ambiguous commit error must not remove a file the committed transaction may reference.
type mediaWrites struct {
	root  string
	paths []string
}

func (m *mediaWrites) cleanup() {
	for _, filename := range m.paths {
		_ = os.Remove(filename)
	}
}

func (m *mediaWrites) commit(tx *sql.Tx) error {
	m.paths = nil
	return tx.Commit()
}

func (m *mediaWrites) upload(dir string, header *multipart.FileHeader) (string, error) {
	if header.Size > maxMediaFileBytes {
		return "", errMediaSize
	}
	file, err := header.Open()
	if err != nil {
		return "", err
	}
	defer file.Close()
	return m.prepare(dir, file)
}

func (m *mediaWrites) prepare(dir string, src io.Reader) (string, error) {
	data, err := io.ReadAll(io.LimitReader(src, maxMediaFileBytes+1))
	if err != nil {
		return "", err
	}
	if len(data) > maxMediaFileBytes {
		return "", errMediaSize
	}
	if len(data) >= 12 && string(data[:4]) == "RIFF" && string(data[8:12]) == "WEBP" {
		data, err = cleanStaticWebP(data)
		if err != nil {
			return "", err
		}
	}
	config, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || (format != "jpeg" && format != "png" && format != "webp") || !boundedMediaDimensions(config.Width, config.Height) {
		return "", errMediaImage
	}
	img, decodedFormat, err := image.Decode(bytes.NewReader(data))
	if err != nil || decodedFormat != format || img.Bounds().Dx() != config.Width || img.Bounds().Dy() != config.Height {
		return "", errMediaImage
	}
	var extension string
	var encode func(io.Writer) error
	switch format {
	case "jpeg":
		extension = ".jpg"
		encode = func(w io.Writer) error { return jpeg.Encode(w, img, &jpeg.Options{Quality: 88}) }
	case "png":
		extension = ".png"
		encode = func(w io.Writer) error { return png.Encode(w, img) }
	case "webp":
		extension = ".webp"
		encode = func(w io.Writer) error { _, err := w.Write(data); return err }
	}
	url, err := m.publish(dir, newUUIDv4()+extension, encode)
	if err != nil {
		return "", err
	}
	if thumb := menuThumbnailURL(url); thumb != "" {
		if _, err := m.publish(dir, path.Base(thumb), func(w io.Writer) error {
			return encodeMenuThumbnail(w, img, path.Ext(thumb))
		}); err != nil {
			return "", err
		}
	}
	return url, nil
}

func encodeMenuThumbnail(w io.Writer, img image.Image, extension string) error {
	bounds := img.Bounds()
	width, height := bounds.Dx(), bounds.Dy()
	if longest := max(width, height); longest > menuThumbnailSize {
		width = max(1, width*menuThumbnailSize/longest)
		height = max(1, height*menuThumbnailSize/longest)
		scaled := image.NewNRGBA(image.Rect(0, 0, width, height))
		draw.BiLinear.Scale(scaled, scaled.Bounds(), img, bounds, draw.Src, nil)
		img = scaled
	}
	if extension == ".jpg" {
		return jpeg.Encode(w, img, &jpeg.Options{Quality: 82})
	}
	return png.Encode(w, img)
}

func menuThumbnailURL(sourceURL string) string {
	rel, ok := strings.CutPrefix(sourceURL, publicUploadPrefix)
	dir, name := path.Split(rel)
	if !ok || !strings.HasPrefix(dir, "restoran/") || strings.Count(dir, "/") != 5 || !managedMediaName.MatchString(name) || !publicUploadFile(rel) {
		return ""
	}
	sourceExt := path.Ext(name)
	extension := ".png"
	if sourceExt == ".jpg" {
		extension = ".jpg"
	}
	return publicUploadPrefix + dir + strings.TrimSuffix(name, sourceExt) + ".thumb-v1" + extension
}

func existingMenuThumbnail(root, sourceURL string) string {
	url := menuThumbnailURL(sourceURL)
	if url == "" {
		return ""
	}
	dir, err := mediaDirectory(root, path.Dir(strings.TrimPrefix(url, publicUploadPrefix)), false)
	if err != nil {
		return ""
	}
	info, err := os.Lstat(filepath.Join(dir, path.Base(url)))
	if err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
		return ""
	}
	return url
}

func boundedMediaDimensions(w, h int) bool {
	return w > 0 && h > 0 && w <= maxMediaDimension && h <= maxMediaDimension && w*h <= maxMediaPixels
}

// Reject animated or inconsistent containers before full decoding and strip metadata
// from the retained WebP source. The compressed VP8/VP8L pixels are not re-encoded.
func cleanStaticWebP(data []byte) ([]byte, error) {
	if len(data) < 20 || string(data[:4]) != "RIFF" || string(data[8:12]) != "WEBP" || uint64(binary.LittleEndian.Uint32(data[4:8]))+8 != uint64(len(data)) {
		return nil, errMediaImage
	}
	var extended, alpha, frame []byte
	var format string
	var width, height int
	for offset := 12; offset < len(data); {
		if len(data)-offset < 8 {
			return nil, errMediaImage
		}
		size := uint64(binary.LittleEndian.Uint32(data[offset+4 : offset+8]))
		padded := size + size%2
		if padded > uint64(len(data)-offset-8) {
			return nil, errMediaImage
		}
		chunk := data[offset+8 : offset+8+int(size)]
		record := data[offset : offset+8+int(padded)]
		if size%2 != 0 && record[len(record)-1] != 0 {
			return nil, errMediaImage
		}
		tag := string(record[:4])
		switch tag {
		case "VP8X":
			if offset != 12 || len(chunk) != 10 || chunk[0]&0xc3 != 0 || chunk[1]|chunk[2]|chunk[3] != 0 {
				return nil, errMediaImage
			}
			extended = chunk
		case "ALPH":
			if extended == nil || extended[0]&0x10 == 0 || alpha != nil || frame != nil || len(chunk) < 2 || chunk[0]&0xc0 != 0 || chunk[0]&3 > 1 {
				return nil, errMediaImage
			}
			alpha = record
		case "VP8 ", "VP8L":
			if frame != nil {
				return nil, errMediaImage
			}
			frame, format = record, tag
			if tag == "VP8 " {
				if len(chunk) < 11 || chunk[0]&1 != 0 || !bytes.Equal(chunk[3:6], []byte{0x9d, 0x01, 0x2a}) {
					return nil, errMediaImage
				}
				partition := (int(chunk[0]) | int(chunk[1])<<8 | int(chunk[2])<<16) >> 5
				if partition == 0 || partition > len(chunk)-10 {
					return nil, errMediaImage
				}
				width = int(binary.LittleEndian.Uint16(chunk[6:8]) & 0x3fff)
				height = int(binary.LittleEndian.Uint16(chunk[8:10]) & 0x3fff)
			} else {
				if len(chunk) < 6 || chunk[0] != 0x2f || alpha != nil {
					return nil, errMediaImage
				}
				bits := binary.LittleEndian.Uint32(chunk[1:5])
				if bits>>29 != 0 {
					return nil, errMediaImage
				}
				width, height = int(bits&0x3fff)+1, int(bits>>14&0x3fff)+1
			}
		case "ICCP", "EXIF", "XMP ":
			if extended == nil {
				return nil, errMediaImage
			}
		default:
			return nil, errMediaImage
		}
		offset += len(record)
	}
	if frame == nil || !boundedMediaDimensions(width, height) {
		return nil, errMediaImage
	}
	uint24 := func(b []byte) int { return int(b[0]) | int(b[1])<<8 | int(b[2])<<16 }
	if extended != nil && (uint24(extended[4:7])+1 != width || uint24(extended[7:10])+1 != height ||
		(format == "VP8 " && (extended[0]&0x10 != 0) != (alpha != nil))) {
		return nil, errMediaImage
	}
	out := make([]byte, 12, len(data))
	copy(out, data[:12])
	if alpha != nil {
		out = append(out, 'V', 'P', '8', 'X', 10, 0, 0, 0, 0x10, 0, 0, 0)
		out = append(out, extended[4:]...)
		out = append(out, alpha...)
	}
	out = append(out, frame...)
	binary.LittleEndian.PutUint32(out[4:8], uint32(len(out)-8))
	return out, nil
}

func mediaDirectory(root, dir string, create bool) (string, error) {
	if root == "" || !filepath.IsLocal(dir) || dir == "." || path.Clean(dir) != dir || strings.Contains(dir, `\`) {
		return "", errors.New("invalid media directory")
	}
	for _, segment := range strings.Split(dir, "/") {
		root = filepath.Join(root, segment)
		if create {
			if err := os.Mkdir(root, 0755); err != nil && !errors.Is(err, os.ErrExist) {
				return "", err
			}
		}
		info, err := os.Lstat(root)
		if err != nil {
			return "", err
		}
		if !info.IsDir() {
			return "", errors.New("media directory must not be a symlink or a file")
		}
	}
	return root, nil
}

func (m *mediaWrites) publish(dir, name string, write func(io.Writer) error) (string, error) {
	target, err := mediaDirectory(m.root, dir, true)
	if err != nil {
		return "", err
	}
	tmp, err := os.CreateTemp(target, ".media-*")
	if err != nil {
		return "", err
	}
	defer os.Remove(tmp.Name())
	if err := write(tmp); err != nil {
		_ = tmp.Close()
		return "", err
	}
	if err := tmp.Chmod(0644); err != nil {
		_ = tmp.Close()
		return "", err
	}
	if err := tmp.Close(); err != nil {
		return "", err
	}
	filename := filepath.Join(target, name)
	if err := os.Rename(tmp.Name(), filename); err != nil {
		return "", err
	}
	m.paths = append(m.paths, filename)
	return publicUploadPrefix + path.Join(dir, name), nil
}

func openMediaFile(root, dir, name string) (*os.File, error) {
	target, err := mediaDirectory(root, dir, false)
	if err != nil {
		return nil, err
	}
	file := filepath.Join(target, name)
	info, err := os.Lstat(file)
	if err != nil {
		return nil, err
	}
	if !info.Mode().IsRegular() {
		return nil, errors.New("media source must be a regular file")
	}
	return os.Open(file)
}

func managedMediaURL(url, dir string) bool {
	name, ok := strings.CutPrefix(url, publicUploadPrefix+dir+"/")
	return ok && managedMediaName.MatchString(name)
}

func (m *mediaWrites) importLegacyMenuPhoto(st mediaStoreRecord, dir, url string) (string, error) {
	invalid := mediaInputError{"Use the menu images endpoint or a legacy upload from this store"}
	prefix := publicUploadPrefix + path.Join("restoran", st.id+"."+slugifyFolderName(st.name), "menu") + "/"
	rel, ok := strings.CutPrefix(url, prefix)
	category, name, split := strings.Cut(rel, "/")
	if !ok || !split || !legacyMenuName.MatchString(name) || (category != "food" && category != "drink" && category != "cemilan") {
		return "", invalid
	}
	src, err := openMediaFile(m.root, strings.TrimPrefix(prefix, publicUploadPrefix)+category, name)
	if err != nil {
		return "", invalid
	}
	defer src.Close()
	return m.prepare(dir, src)
}

func (m *mediaWrites) moveMenuImages(st mediaStoreRecord, images []menuImage, from, to string) (bool, error) {
	changed := false
	if from == to {
		return changed, nil
	}
	for i, img := range images {
		name := path.Base(img.ImageURL)
		var url string
		var err error
		if managedMediaURL(img.ImageURL, from) {
			var src *os.File
			src, err = openMediaFile(m.root, from, name)
			if err != nil {
				return false, err
			}
			url, err = m.publish(to, newUUIDv4()+path.Ext(name), func(w io.Writer) error { _, err := io.Copy(w, src); return err })
			_ = src.Close()
			if err == nil {
				err = m.moveMenuThumbnail(img.ImageURL, url, from, to)
			}
		} else {
			url, err = m.copyStoredLegacyPhoto(st, to, img.ImageURL)
		}
		if err != nil {
			return false, err
		}
		if url != "" {
			images[i].ImageURL = url
			changed = true
		}
	}
	return changed, nil
}

func (m *mediaWrites) moveMenuThumbnail(fromURL, toURL, fromDir, toDir string) error {
	oldThumb := existingMenuThumbnail(m.root, fromURL)
	newThumb := menuThumbnailURL(toURL)
	if oldThumb == "" || newThumb == "" {
		return nil
	}
	src, err := openMediaFile(m.root, fromDir, path.Base(oldThumb))
	if err != nil {
		return err
	}
	defer src.Close()
	_, err = m.publish(toDir, path.Base(newThumb), func(w io.Writer) error { _, err := io.Copy(w, src); return err })
	return err
}

// Only already-stored, local, same-store menu assets are eligible for a legacy move.
// Shared, external, or unavailable references remain unchanged.
func (m *mediaWrites) copyStoredLegacyPhoto(st mediaStoreRecord, to, url string) (string, error) {
	rel, ok := strings.CutPrefix(url, publicUploadPrefix+"restoran/")
	parts := strings.Split(rel, "/")
	if !ok || len(parts) != 4 || parts[1] != "menu" || !legacyStoredName.MatchString(parts[3]) {
		return "", nil
	}
	slug, ok := strings.CutPrefix(parts[0], st.id+".")
	if !ok || !legacyStoreSlug.MatchString(slug) || (parts[2] != "food" && parts[2] != "drink" && parts[2] != "cemilan") {
		return "", nil
	}
	src, err := openMediaFile(m.root, path.Join("restoran", parts[0], parts[1], parts[2]), parts[3])
	if err != nil {
		return "", nil
	}
	defer src.Close()
	newURL, err := m.prepare(to, src)
	var invalid mediaInputError
	if errors.As(err, &invalid) {
		return "", nil
	}
	return newURL, err
}
