package main

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"rideon-api/internal/auth"
)

const maxChatBytes = 12 << 20

var chatID = regexp.MustCompile("^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$")
var unsafeFilename = regexp.MustCompile("[^a-zA-Z0-9 ._()-]")

func (p *orderParticipants) canExchangeFiles(c *auth.Claims) bool {
	return p.DriverUserID != "" && c.UserID != "" &&
		((c.Role == "CUSTOMER" && c.UserID == p.CustomerUserID) ||
			(c.Role == "DRIVER" && c.UserID == p.DriverUserID))
}

// Keep attachments outside the public uploads directory. Only server-created
// message IDs are used as filenames, never a path supplied by the sender.
func (s *Server) chatDir() string {
	return filepath.Join(filepath.Dir(filepath.Clean(s.uploadsDir)), "order-chat")
}

func validChatFile(ext string, header []byte) bool {
	typ := http.DetectContentType(header)
	switch ext {
	case ".jpg", ".jpeg":
		return typ == "image/jpeg"
	case ".png":
		return typ == "image/png"
	case ".webp":
		return typ == "image/webp"
	case ".pdf":
		return typ == "application/pdf"
	case ".mp4", ".mov", ".m4a":
		if len(header) < 12 || string(header[4:8]) != "ftyp" {
			return false
		}
		switch string(header[8:12]) {
		case "isom", "iso2", "mp41", "mp42", "M4A ", "M4V ", "qt  ", "avc1":
			return true
		}
	}
	return false
}

func (s *Server) receiveAttachment(w http.ResponseWriter, r *http.Request, id string) (string, bool) {
	fail := func(status int, msg string) (string, bool) {
		writeJSON(w, status, map[string]any{"error": msg})
		return "", false
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxChatBytes+(64<<10))
	if err := r.ParseMultipartForm(512 << 10); err != nil {
		return fail(413, "Lampiran tidak valid atau melebihi 12 MB.")
	}
	defer r.MultipartForm.RemoveAll()
	f, h, err := r.FormFile("file")
	if err != nil {
		return fail(400, "Pilih file terlebih dahulu.")
	}
	defer f.Close()
	if h.Size <= 0 || h.Size > maxChatBytes {
		return fail(413, "Ukuran lampiran harus antara 1 byte dan 12 MB.")
	}
	name := strings.TrimSpace(unsafeFilename.ReplaceAllString(h.Filename, "_"))
	ext := strings.ToLower(filepath.Ext(name))
	header := make([]byte, 512)
	n, _ := io.ReadFull(f, header)
	if !validChatFile(ext, header[:n]) {
		return fail(415, "Gunakan JPG, PNG, WebP, MP4, MOV, M4A, atau PDF.")
	}
	if len(name) > 100 {
		name = name[:90] + ext
	}
	label := "Lampiran: " + name
	if raw := r.FormValue("voice_seconds"); raw != "" {
		seconds, err := strconv.Atoi(raw)
		if ext != ".m4a" || err != nil || seconds < 1 || seconds > 120 {
			return fail(400, "Durasi pesan suara tidak valid.")
		}
		label = fmt.Sprintf("Pesan suara: %02d:%02d", seconds/60, seconds%60)
	}
	if _, err = f.Seek(0, io.SeekStart); err != nil {
		return fail(500, "Gagal membaca lampiran.")
	}
	if err = os.MkdirAll(s.chatDir(), 0700); err != nil {
		return fail(500, "Penyimpanan lampiran tidak tersedia.")
	}
	path := filepath.Join(s.chatDir(), id)
	out, err := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return fail(500, "Gagal menyimpan lampiran.")
	}
	written, copyErr := io.Copy(out, f)
	if err = out.Close(); err != nil || copyErr != nil || written != h.Size {
		os.Remove(path)
		return fail(500, "Gagal menyimpan lampiran.")
	}
	return label, true
}

func (s *Server) serveChatAttachment(w http.ResponseWriter, r *http.Request, orderID, id string, c *auth.Claims) {
	if !chatID.MatchString(id) {
		http.NotFound(w, r)
		return
	}
	p, code, err := s.resolveOrderParticipants(r.Context(), orderID)
	if err != nil {
		writeJSON(w, code, map[string]any{"error": err.Error()})
		return
	}
	if !p.canExchangeFiles(c) {
		http.Error(w, "Forbidden", 403)
		return
	}
	// History can include earlier orders for the same customer and driver.
	var allowed int
	err = s.db.QueryRowContext(r.Context(), `SELECT 1 FROM order_messages m
 JOIN orders source_order ON source_order.id=m.order_id
 JOIN orders current_order ON current_order.customer_id=source_order.customer_id
 AND current_order.driver_id=source_order.driver_id
 WHERE current_order.id=? AND m.id=?`, orderID, id).Scan(&allowed)
	if err != nil || allowed != 1 {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("Content-Type", "application/octet-stream")
	w.Header().Set("Content-Disposition", "attachment")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	http.ServeFile(w, r, filepath.Join(s.chatDir(), id))
}
