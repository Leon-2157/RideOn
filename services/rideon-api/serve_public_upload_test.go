package main

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"testing"
)

func TestPublicUploadOnlyServesCatalogFiles(t *testing.T) {
	root := t.TempDir()
	srv := &Server{uploadsDir: root}
	for _, tc := range []struct {
		name string
		want int
	}{
		{"restoran/legacy-store/logo.png", http.StatusOK},
		{"restoran/legacy-store/doc-verifikasi.png", http.StatusNotFound},
		{"restoran/000001.toko/menu/minuman/000001.kopi/foto.webp", http.StatusOK},
		{"platform/beranda/rideon-demo.webp", http.StatusOK},
		{"driver/000001/dokumen/ktp.png", http.StatusNotFound},
		{"customer/000001/profil/avatar.png", http.StatusNotFound},
		{"pending/doc.png", http.StatusNotFound},
		{"talangan/bukti.png", http.StatusNotFound},
	} {
		t.Run(tc.name, func(t *testing.T) {
			file := filepath.Join(root, tc.name)
			if err := os.MkdirAll(filepath.Dir(file), 0755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(file, []byte("fixture"), 0644); err != nil {
				t.Fatal(err)
			}
			res := httptest.NewRecorder()
			srv.servePublicUpload(res, httptest.NewRequest(http.MethodGet, "/uploads/"+tc.name, nil))
			if res.Code != tc.want {
				t.Fatalf("got %d, want %d", res.Code, tc.want)
			}
		})
	}
	if err := os.Symlink(filepath.Join(root, "pending/doc.png"), filepath.Join(root, "platform/beranda/link.png")); err != nil {
		t.Fatal(err)
	}
	for _, name := range []string{"platform/beranda/", "platform/beranda/link.png"} {
		res := httptest.NewRecorder()
		srv.servePublicUpload(res, httptest.NewRequest(http.MethodGet, "/uploads/"+name, nil))
		if res.Code != http.StatusNotFound {
			t.Fatalf("%s: got %d", name, res.Code)
		}
	}
}
