package main

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io"
	"log"
	"mime/multipart"
	"net/http"
	"os"
	"path/filepath"
	"strings"
)

const (
	privateMediaPath       = "/v1/media/private"
	privateMediaMaxFile    = 10 << 20
	privateMediaMaxBody    = privateMediaMaxFile + (64 << 10)
	registrationTTLSeconds = 30 * 60
)

var errPrivateMediaReference = errors.New("invalid, expired, or unrelated private media reference")

func ensurePrivateMediaSchema(db *sql.DB) error {
	_, err := db.Exec(`CREATE TABLE IF NOT EXISTS private_media (
		id CHAR(64) CHARACTER SET ascii COLLATE ascii_bin PRIMARY KEY,
		purpose VARCHAR(32) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
		owner_user_id VARCHAR(36) NULL,
		entity_id VARCHAR(36) NULL,
		content_type VARCHAR(32) NOT NULL,
		expires_at DATETIME NULL,
		INDEX idx_private_media_expiry (expires_at)
	) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4`)
	return err
}

func registrationMediaCategory(category string) string {
	switch category = strings.ToLower(strings.TrimSpace(category)); category {
	case "driver_ktp", "ktp":
		return "driver_ktp"
	case "driver_sim", "sim":
		return "driver_sim"
	case "driver_stnk", "stnk":
		return "driver_stnk"
	case "driver_skck", "driver_bank":
		return category
	case "store", "store_doc", "store_docs", "business_doc":
		return "business_doc"
	default:
		return ""
	}
}

func privateMediaCategory(category string) string {
	switch category = strings.ToLower(strings.TrimSpace(category)); category {
	case "avatar", "profil", "profile":
		return "avatar"
	case "order_receipt", "order_parking", "talangan_goods", "talangan_receipt", "talangan_donation":
		return category
	default:
		return ""
	}
}

// Resolve existing ancestors too, so a missing directory under a symlink into
// the public tree cannot pass the separation check.
func resolveMediaDirectory(p string) (string, error) {
	resolved, err := filepath.EvalSymlinks(p)
	if !errors.Is(err, os.ErrNotExist) {
		return resolved, err
	}
	if _, statErr := os.Lstat(p); !errors.Is(statErr, os.ErrNotExist) {
		return "", err // includes dangling symlinks
	}
	parent := filepath.Dir(p)
	if parent == p {
		return "", err
	}
	parent, err = resolveMediaDirectory(parent)
	if err != nil {
		return "", err
	}
	return filepath.Join(parent, filepath.Base(p)), nil
}

func (s *Server) privateMediaRoot() (string, error) {
	private, err := filepath.Abs(getEnv("PRIVATE_UPLOADS_DIR", "/app/private_uploads"))
	if err != nil {
		return "", err
	}
	public := s.uploadsDir
	if public == "" {
		public = getEnv("UPLOADS_DIR", "/app/uploads")
	}
	public, err = filepath.Abs(public)
	if err != nil {
		return "", err
	}
	private, err = resolveMediaDirectory(private)
	if err != nil {
		return "", err
	}
	public, err = resolveMediaDirectory(public)
	if err != nil {
		return "", err
	}
	contains := func(root, p string) bool {
		rel, err := filepath.Rel(root, p)
		return err == nil && rel != ".." && !strings.HasPrefix(rel, ".."+string(filepath.Separator))
	}
	if contains(public, private) || contains(private, public) {
		return "", errors.New("private and public upload roots must be separate")
	}
	return private, nil
}

func validPrivateMediaID(id string) bool {
	if len(id) != 64 {
		return false
	}
	for _, c := range id {
		if !(c >= '0' && c <= '9' || c >= 'a' && c <= 'f') {
			return false
		}
	}
	return true
}

func privateMediaIDFromURL(url string) string {
	id, ok := strings.CutPrefix(url, privateMediaPath+"/")
	if !ok || !validPrivateMediaID(id) {
		return ""
	}
	return id
}

// The store client returns the absolute full_url from its upload response.
// Canonicalize only this server's URL, then let redemption check purpose and expiry.
func (s *Server) registrationMediaReference(raw string) string {
	raw = strings.TrimSpace(raw)
	if base := strings.TrimRight(s.publicBaseURL, "/"); base != "" {
		if relative, ok := strings.CutPrefix(raw, base); ok && privateMediaIDFromURL(relative) != "" {
			return relative
		}
	}
	return raw
}

func parsePrivateMediaForm(w http.ResponseWriter, r *http.Request) bool {
	if r.ContentLength > privateMediaMaxBody {
		writePrivateMediaError(w, http.StatusRequestEntityTooLarge, "upload exceeds the size limit")
		return false
	}
	if r.MultipartForm != nil {
		return true // legacy dispatcher can call this helper before routing
	}
	r.Body = http.MaxBytesReader(w, r.Body, privateMediaMaxBody)
	// Keep bounded uploads out of the process's shared temporary directory.
	if err := r.ParseMultipartForm(privateMediaMaxBody); err != nil {
		var limitErr *http.MaxBytesError
		if errors.As(err, &limitErr) || errors.Is(err, multipart.ErrMessageTooLarge) {
			writePrivateMediaError(w, http.StatusRequestEntityTooLarge, "upload exceeds the size limit")
		} else {
			writePrivateMediaError(w, http.StatusBadRequest, "invalid multipart form")
		}
		return false
	}
	return true
}

func privateMediaFormCategory(form *multipart.Form) string {
	if values := form.Value["category"]; len(values) == 1 && strings.TrimSpace(values[0]) != "" {
		return values[0]
	} else if len(values) > 1 {
		return ""
	}
	if values := form.Value["sub_path"]; len(values) == 1 {
		return values[0]
	}
	return ""
}

func privateMediaImageType(file multipart.File) (string, error) {
	cfg, format, err := image.DecodeConfig(file)
	if err != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > 8192 || cfg.Height > 8192 || int64(cfg.Width)*int64(cfg.Height) > 25_000_000 {
		return "", errors.New("expected a JPEG or PNG with valid dimensions")
	}
	switch format {
	case "jpeg", "png":
		return "image/" + format, nil
	default:
		return "", errors.New("expected a JPEG or PNG")
	}
}

func savePrivateMedia(root, id string, file io.Reader, size int64) error {
	if err := os.MkdirAll(root, 0700); err != nil {
		return err
	}
	p := filepath.Join(root, id)
	out, err := os.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return err
	}
	n, copyErr := io.Copy(out, io.LimitReader(file, privateMediaMaxFile+1))
	closeErr := out.Close()
	writeErr := errors.Join(copyErr, closeErr)
	if n != size {
		writeErr = errors.Join(writeErr, fmt.Errorf("private media write: got %d bytes, expected %d", n, size))
	}
	if writeErr != nil {
		_ = os.Remove(p)
	}
	return writeErr
}

func writePrivateMediaError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, map[string]any{"error": message})
}

func privateMediaServerError(w http.ResponseWriter, err error) {
	log.Printf("[private media] %v", err)
	writePrivateMediaError(w, http.StatusInternalServerError, "private media is unavailable")
}

type privateMediaActor struct {
	userID string
	role   string
	status string
}

func (s *Server) authenticatePrivateMedia(w http.ResponseWriter, r *http.Request) (privateMediaActor, bool) {
	claims, err := s.extractClaims(r)
	if err != nil || claims.UserID == "" {
		writePrivateMediaError(w, http.StatusUnauthorized, "valid bearer token required")
		return privateMediaActor{}, false
	}
	actor := privateMediaActor{userID: claims.UserID}
	err = s.db.QueryRowContext(r.Context(), `SELECT role, status FROM users WHERE id = ?`, actor.userID).Scan(&actor.role, &actor.status)
	if errors.Is(err, sql.ErrNoRows) || (err == nil && actor.status != "ACTIVE" && actor.status != "PENDING_APPROVAL") {
		writePrivateMediaError(w, http.StatusForbidden, "account is not allowed to access private media")
		return privateMediaActor{}, false
	}
	if err != nil {
		privateMediaServerError(w, err)
		return privateMediaActor{}, false
	}
	return actor, true
}

func (a privateMediaActor) isAdmin() bool  { return a.role == "ADMIN" && a.status == "ACTIVE" }
func (a privateMediaActor) isDriver() bool { return a.role == "DRIVER" && a.status == "ACTIVE" }

func (s *Server) handlePrivateMedia(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	switch r.URL.Path {
	case privateMediaPath, privateMediaPath + "/", "/v1/upload":
		if r.Method != http.MethodPost {
			w.Header().Set("Allow", "POST")
			writePrivateMediaError(w, http.StatusMethodNotAllowed, "method not allowed")
			return
		}
		if actor, ok := s.authenticatePrivateMedia(w, r); ok {
			s.uploadPrivateMedia(w, r, &actor)
		}
	default:
		id := privateMediaIDFromURL(r.URL.Path)
		if id == "" {
			writePrivateMediaError(w, http.StatusNotFound, "private media not found")
			return
		}
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			w.Header().Set("Allow", "GET, HEAD")
			writePrivateMediaError(w, http.StatusMethodNotAllowed, "method not allowed")
			return
		}
		if actor, ok := s.authenticatePrivateMedia(w, r); ok {
			s.servePrivateMedia(w, r, actor, id)
		}
	}
}

func (s *Server) handleRegistrationMedia(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", "POST")
		writePrivateMediaError(w, http.StatusMethodNotAllowed, "method not allowed")
		return
	}
	if len(r.Header.Values("Authorization")) != 0 {
		writePrivateMediaError(w, http.StatusBadRequest, "registration media requires an unauthenticated request")
		return
	}
	s.uploadPrivateMedia(w, r, nil)
}

func (s *Server) uploadPrivateMedia(w http.ResponseWriter, r *http.Request, actor *privateMediaActor) {
	if !parsePrivateMediaForm(w, r) {
		return
	}
	form := r.MultipartForm
	defer form.RemoveAll()
	category := privateMediaFormCategory(form)
	purpose := registrationMediaCategory(category)
	if actor != nil {
		purpose = privateMediaCategory(category)
	}
	if purpose == "" {
		writePrivateMediaError(w, http.StatusBadRequest, "unsupported media category")
		return
	}
	var entityID string
	if ids := form.Value["entity_id"]; len(ids) > 0 {
		entityID = strings.TrimSpace(ids[0])
		if len(ids) != 1 || len(entityID) > 36 {
			writePrivateMediaError(w, http.StatusBadRequest, "invalid entity_id")
			return
		}
	}
	if (actor == nil || purpose == "avatar") && entityID != "" {
		writePrivateMediaError(w, http.StatusBadRequest, "entity_id is not allowed for this category")
		return
	}
	if actor != nil && purpose != "avatar" {
		if entityID == "" {
			writePrivateMediaError(w, http.StatusBadRequest, "entity_id is required for this category")
			return
		}
		if !actor.isDriver() {
			writePrivateMediaError(w, http.StatusForbidden, "only the assigned driver may upload evidence")
			return
		}
	}
	if len(form.File) != 1 || len(form.File["file"]) != 1 {
		writePrivateMediaError(w, http.StatusBadRequest, "exactly one file field is required")
		return
	}
	header := form.File["file"][0]
	if header.Size > privateMediaMaxFile {
		writePrivateMediaError(w, http.StatusRequestEntityTooLarge, "upload exceeds the size limit")
		return
	}
	file, err := header.Open()
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	defer file.Close()
	contentType, err := privateMediaImageType(file)
	if err != nil {
		writePrivateMediaError(w, http.StatusUnsupportedMediaType, err.Error())
		return
	}
	if _, err := file.Seek(0, io.SeekStart); err != nil {
		privateMediaServerError(w, err)
		return
	}
	root, err := s.privateMediaRoot()
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	var key [32]byte
	if _, err := rand.Read(key[:]); err != nil {
		privateMediaServerError(w, err)
		return
	}
	id := hex.EncodeToString(key[:])
	mediaURL := privateMediaPath + "/" + id
	ctx := r.Context()
	if actor == nil {
		if err := s.cleanupExpiredRegistrationMedia(ctx, root); err != nil {
			log.Printf("[private media] staging cleanup: %v", err)
		}
	}
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	defer tx.Rollback()
	if actor != nil && purpose != "avatar" {
		if purpose == "talangan_donation" {
			err = lockDonationClaim(ctx, tx, entityID, actor.userID)
		} else {
			_, err = lockMediaOrderDriver(ctx, tx, entityID, actor.userID)
		}
		if errors.Is(err, sql.ErrNoRows) {
			writePrivateMediaError(w, http.StatusNotFound, "eligible order or claim not found")
			return
		}
		if err != nil {
			privateMediaServerError(w, err)
			return
		}
	}
	if err := savePrivateMedia(root, id, file, header.Size); err != nil {
		privateMediaServerError(w, err)
		return
	}
	keepFile := false
	defer func() {
		if !keepFile {
			_ = os.Remove(filepath.Join(root, id))
		}
	}()
	if actor == nil {
		_, err = tx.ExecContext(ctx, `INSERT INTO private_media (id, purpose, content_type, expires_at)
			VALUES (?, ?, ?, TIMESTAMPADD(SECOND, ?, UTC_TIMESTAMP()))`, id, purpose, contentType, registrationTTLSeconds)
	} else {
		_, err = tx.ExecContext(ctx, `INSERT INTO private_media (id, purpose, owner_user_id, entity_id, content_type)
			VALUES (?, ?, ?, NULLIF(?, ''), ?)`, id, purpose, actor.userID, entityID, contentType)
		if err == nil && purpose == "avatar" {
			_, err = tx.ExecContext(ctx, `UPDATE users SET avatar_url = ? WHERE id = ?`, mediaURL, actor.userID)
		}
	}
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	// A lost connection during commit can leave the outcome unknown. Retain the
	// file rather than risk deleting bytes that a committed row points to.
	keepFile = true
	if err := tx.Commit(); err != nil {
		privateMediaServerError(w, err)
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{
		"url": mediaURL, "full_url": strings.TrimRight(s.publicBaseURL, "/") + mediaURL,
		"category": purpose, "size_byte": header.Size,
	})
}

func lockMediaOrderDriver(ctx context.Context, tx *sql.Tx, orderID, userID string) (string, error) {
	var driverID string
	err := tx.QueryRowContext(ctx, `SELECT d.id FROM orders o JOIN drivers d ON d.id = o.driver_id
		JOIN users u ON u.id = d.user_id
		WHERE o.id = ? AND u.id = ? AND u.role = 'DRIVER' AND u.status = 'ACTIVE' FOR UPDATE`, orderID, userID).Scan(&driverID)
	return driverID, err
}

func lockDonationClaim(ctx context.Context, tx *sql.Tx, claimID, userID string) error {
	var id string
	return tx.QueryRowContext(ctx, `SELECT tc.id FROM talangan_claims tc JOIN drivers d ON d.id = tc.driver_id
		JOIN users u ON u.id = d.user_id
		WHERE tc.id = ? AND u.id = ? AND u.role = 'DRIVER' AND u.status = 'ACTIVE'
		AND tc.status = 'APPROVED_FOR_DONATION' FOR UPDATE`, claimID, userID).Scan(&id)
}

// Called in the registration transaction: setting the owner consumes the
// receipt, and a failed registration rolls the consumption back.
func redeemRegistrationMedia(ctx context.Context, tx *sql.Tx, url, purpose, userID string) (string, error) {
	url = strings.TrimSpace(url)
	if url == "" {
		return "", nil
	}
	id := privateMediaIDFromURL(url)
	if id == "" {
		return "", errPrivateMediaReference
	}
	result, err := tx.ExecContext(ctx, `UPDATE private_media SET owner_user_id = ?, expires_at = NULL
		WHERE id = ? AND purpose = ? AND owner_user_id IS NULL AND expires_at > UTC_TIMESTAMP()`, userID, id, purpose)
	if err != nil {
		return "", err
	}
	n, err := result.RowsAffected()
	if err != nil {
		return "", err
	}
	if n != 1 {
		return "", errPrivateMediaReference
	}
	return url, nil
}

// Use from evidence-consuming endpoints before storing an uploaded URL.
func validatePrivateMediaReference(ctx context.Context, tx *sql.Tx, url, purpose, userID, entityID string) error {
	id := privateMediaIDFromURL(url)
	if id == "" {
		return errPrivateMediaReference
	}
	var found string
	err := tx.QueryRowContext(ctx, `SELECT id FROM private_media WHERE id = ? AND purpose = ?
		AND owner_user_id = ? AND entity_id = ? AND expires_at IS NULL`, id, purpose, userID, entityID).Scan(&found)
	if errors.Is(err, sql.ErrNoRows) {
		return errPrivateMediaReference
	}
	return err
}

func (s *Server) servePrivateMedia(w http.ResponseWriter, r *http.Request, actor privateMediaActor, id string) {
	var purpose, owner, entity, contentType string
	err := s.db.QueryRowContext(r.Context(), `SELECT purpose, owner_user_id, COALESCE(entity_id, ''), content_type
		FROM private_media WHERE id = ? AND owner_user_id IS NOT NULL AND expires_at IS NULL`, id).
		Scan(&purpose, &owner, &entity, &contentType)
	if errors.Is(err, sql.ErrNoRows) {
		writePrivateMediaError(w, http.StatusNotFound, "private media not found")
		return
	}
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	allowed := actor.userID == owner || actor.isAdmin()
	if !allowed && actor.status == "ACTIVE" && (purpose == "order_receipt" || purpose == "order_parking") {
		// Draft uploads are not shared until the matching order field points to
		// them. The access check follows the current assignment, not the uploader.
		err = s.db.QueryRowContext(r.Context(), `SELECT EXISTS (
			SELECT 1 FROM orders o LEFT JOIN drivers d ON d.id = o.driver_id
			WHERE o.id = ? AND (o.customer_id = ? OR d.user_id = ?)
			AND (CASE WHEN ? = 'order_receipt' THEN o.receipt_photo_url ELSE o.parking_photo_url END = ?
 OR JSON_CONTAINS(o.receipts,JSON_OBJECT(IF(?='order_receipt','receipt_photo_url','parking_photo_url'),?)))
		)`, entity, actor.userID, actor.userID, purpose, privateMediaPath+"/"+id, purpose, privateMediaPath+"/"+id).Scan(&allowed)
		if err != nil {
			privateMediaServerError(w, err)
			return
		}
	}
	if !allowed && actor.status == "ACTIVE" && purpose == "avatar" {
		err = s.db.QueryRowContext(r.Context(), `SELECT EXISTS (
			SELECT 1 FROM orders o JOIN drivers d ON d.id = o.driver_id JOIN users u ON u.id = d.user_id
			WHERE o.customer_id = ? AND d.user_id = ? AND u.avatar_url = ?
			AND o.status IN ('DRIVER_ASSIGNED', 'DRIVER_AT_PICKUP', 'IN_TRANSIT', 'DELIVERED')
		)`, actor.userID, owner, privateMediaPath+"/"+id).Scan(&allowed)
		if err != nil {
			privateMediaServerError(w, err)
			return
		}
	}
	if !allowed || (contentType != "image/jpeg" && contentType != "image/png") {
		writePrivateMediaError(w, http.StatusNotFound, "private media not found")
		return
	}
	root, err := s.privateMediaRoot()
	if err != nil {
		privateMediaServerError(w, err)
		return
	}
	p := filepath.Join(root, id)
	info, err := os.Lstat(p)
	if err != nil || !info.Mode().IsRegular() {
		writePrivateMediaError(w, http.StatusNotFound, "private media not found")
		return
	}
	file, err := os.Open(p)
	if err != nil {
		writePrivateMediaError(w, http.StatusNotFound, "private media not found")
		return
	}
	defer file.Close()
	if opened, err := file.Stat(); err != nil || !os.SameFile(info, opened) {
		writePrivateMediaError(w, http.StatusNotFound, "private media not found")
		return
	}
	w.Header().Set("Content-Type", contentType)
	w.Header().Set("X-Content-Type-Options", "nosniff")
	http.ServeContent(w, r, id, info.ModTime(), file)
}

// Bounded opportunistic cleanup; never touches attached media or public files.
func (s *Server) cleanupExpiredRegistrationMedia(ctx context.Context, root string) error {
	rows, err := s.db.QueryContext(ctx, `SELECT id FROM private_media
		WHERE expires_at <= UTC_TIMESTAMP() AND owner_user_id IS NULL ORDER BY expires_at LIMIT 32`)
	if err != nil {
		return err
	}
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return err
		}
		if validPrivateMediaID(id) {
			ids = append(ids, id)
		}
	}
	if err := rows.Err(); err != nil {
		return err
	}
	for _, id := range ids {
		res, err := s.db.ExecContext(ctx, `DELETE FROM private_media
			WHERE id = ? AND expires_at <= UTC_TIMESTAMP() AND owner_user_id IS NULL`, id)
		if err != nil {
			return err
		}
		n, err := res.RowsAffected()
		if err != nil {
			return err
		}
		if n == 1 {
			if err := os.Remove(filepath.Join(root, id)); err != nil && !errors.Is(err, os.ErrNotExist) {
				return err
			}
		}
	}
	return nil
}
