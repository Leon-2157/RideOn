package main

import (
	"net/http"
	"path"
	"strings"
)

func publicUploadFile(relative string) bool {
	if path.Clean(relative) != relative || strings.Contains(relative, `\`) {
		return false
	}
	p := strings.Split(relative, "/")
	if len(p) < 2 || !legacyStoredName.MatchString(p[len(p)-1]) {
		return false
	}
	switch p[0] {
	case "wisata", "promo-RideOn":
		return len(p) == 2
	case "platform":
		return len(p) == 3 && (p[1] == "beranda" || p[1] == "wisata" || p[1] == "promo")
	case "restoran":
		if len(p) == 3 {
			// Old registrations put the business document at this level too.
			return p[2] == "logo.png" || p[2] == "banner.png"
		}
		if len(p) == 4 {
			return p[2] == "promo" || (p[2] == "profil" && managedMediaName.MatchString(p[3]))
		}
		if p[2] != "menu" {
			return false
		}
		if len(p) == 5 {
			return p[3] == "food" || p[3] == "drink" || p[3] == "cemilan"
		}
		return len(p) == 6 && (p[3] == "makanan" || p[3] == "minuman" || p[3] == "cemilan")
	default:
		return false
	}
}

func (s *Server) servePublicUpload(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	name := strings.TrimPrefix(r.URL.Path, publicUploadPrefix)
	if !publicUploadFile(name) {
		http.NotFound(w, r)
		return
	}
	f, err := openMediaFile(s.uploadsDir, path.Dir(name), path.Base(name))
	if err != nil {
		http.NotFound(w, r)
		return
	}
	defer f.Close()
	info, err := f.Stat()
	if err != nil {
		http.NotFound(w, r)
		return
	}
	w.Header().Set("X-Content-Type-Options", "nosniff")
	http.ServeContent(w, r, path.Base(name), info.ModTime(), f)
}
