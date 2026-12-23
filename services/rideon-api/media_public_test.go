package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"errors"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"rideon-api/internal/auth"
)

func TestPublicMediaGalleryPlan(t *testing.T) {
	old := []menuImage{{ID: "a", ImageURL: "/old/a.jpg"}, {ID: "b", ImageURL: "/old/b.jpg"}}
	id := func(s string) *string { return &s }
	upload := func(i int) *int { return &i }
	images, err := planMenuGallery([]galleryChoice{{ID: id("b")}, {Upload: upload(0)}, {ID: id("a")}}, old, 1)
	if err != nil || len(images) != 3 || images[0].ID != "b" || images[1].ID != "" || images[2].ID != "a" {
		t.Fatalf("plan = %+v, %v", images, err)
	}
	images[1] = menuImage{ID: "new", ImageURL: "/new.png"}
	gallery := describeGallery(images)
	if gallery.PhotoURL != old[1].ImageURL || gallery.ImageCount != 3 || !images[0].IsPrimary || images[1].IsPrimary || images[2].SortOrder != 2 {
		t.Fatalf("gallery = %+v", gallery)
	}
	cleared, err := planMenuGallery([]galleryChoice{}, old, 0)
	if got := describeGallery(cleared); err != nil || got.PhotoURL != "" || got.ImageCount != 0 || got.Images == nil {
		t.Fatalf("cleared = %+v, %v", got, err)
	}
	for _, tc := range []struct {
		name    string
		choices []galleryChoice
		files   int
	}{
		{"foreign id", []galleryChoice{{ID: id("other-menu")}}, 0},
		{"duplicate id", []galleryChoice{{ID: id("a")}, {ID: id("a")}}, 0},
		{"duplicate upload", []galleryChoice{{Upload: upload(0)}, {Upload: upload(0)}}, 1},
		{"out of range", []galleryChoice{{Upload: upload(1)}}, 1},
		{"negative index", []galleryChoice{{Upload: upload(-1)}}, 1},
		{"unused upload", []galleryChoice{{ID: id("a")}}, 1},
		{"ambiguous entry", []galleryChoice{{ID: id("a"), Upload: upload(0)}}, 1},
		{"six images", make([]galleryChoice, 6), 0},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := planMenuGallery(tc.choices, old, tc.files); err == nil {
				t.Fatal("accepted invalid gallery")
			}
		})
	}
	five := make([]galleryChoice, 5)
	for i := range five {
		five[i].Upload = upload(i)
	}
	if _, err := planMenuGallery(five, nil, 5); err != nil {
		t.Fatalf("rejected five images: %v", err)
	}
}

func TestPublicMediaRoleAndOwner(t *testing.T) {
	st := mediaStoreRecord{userID: "owner", role: "STORE", status: "ACTIVE"}
	owner := auth.Claims{UserID: "owner", Role: "STORE"}
	if !st.allowed(&owner, false) || st.allowed(&auth.Claims{UserID: "other", Role: "STORE"}, false) || st.allowed(&auth.Claims{UserID: "owner", Role: "CUSTOMER"}, false) {
		t.Fatal("store ownership or role check failed")
	}
	st.status = "SUSPENDED"
	if st.allowed(&owner, false) {
		t.Fatal("inactive owner accepted")
	}
	st.status, st.role = "ACTIVE", "CUSTOMER"
	if st.allowed(&owner, false) {
		t.Fatal("stale store JWT accepted")
	}

	s := &Server{jwtSecret: "media-test-secret"}
	for _, tc := range []struct {
		method, endpoint, role string
		status                 int
	}{
		{"POST", "/v1/media/stores/one/logo", "", 401},
		{"PUT", "/v1/media/menus/one/images", "CUSTOMER", 403},
		{"POST", "/v1/media/platform/promo", "STORE", 403},
		{"POST", "/v1/media/stores/one/banner", "STORE", 503},
		{"POST", "/v1/media/platform/beranda", "ADMIN", 503},
		{"GET", "/v1/media/platform/beranda", "", 503},
		{"GET", "/v1/media/platform/wisata", "", 405},
		{"POST", "/v1/media/platform/private", "", 404},
		{"POST", "/v1/media/stores/../logo", "", 404},
	} {
		req := httptest.NewRequest(tc.method, tc.endpoint, nil)
		if tc.role != "" {
			setMediaTestToken(t, s, req, "user", tc.role)
		}
		w := httptest.NewRecorder()
		s.handlePublicMedia(w, req)
		if w.Code != tc.status {
			t.Errorf("%s %s (%s): got %d, want %d (%s)", tc.method, tc.endpoint, tc.role, w.Code, tc.status, w.Body)
		}
	}
}

func mediaTestPNG(t *testing.T, width, height int) []byte {
	t.Helper()
	img := image.NewNRGBA(image.Rect(0, 0, width, height))
	img.SetNRGBA(0, 0, color.NRGBA{R: 255, A: 127})
	var b bytes.Buffer
	if err := png.Encode(&b, img); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

const mediaTestLosslessWebP = "UklGRhwAAABXRUJQVlA4TA8AAAAvAUAAEAcQ/Y/+BSKi/wEA"

func TestPublicMediaImageSafety(t *testing.T) {
	root := t.TempDir()
	files := mediaWrites{root: root}
	defer files.cleanup()
	dir := "platform/promo"
	payload := []byte("<script>trailing payload</script>")
	valid := append(mediaTestPNG(t, 2, 2), payload...)
	url, err := files.prepare(dir, bytes.NewReader(valid))
	if err != nil || !managedMediaURL(url, dir) || !strings.HasSuffix(url, ".png") {
		t.Fatalf("png upload = %q, %v", url, err)
	}
	output, err := os.ReadFile(filepath.Join(root, strings.TrimPrefix(url, publicUploadPrefix)))
	if err != nil || bytes.Contains(output, payload) || http.DetectContentType(output) != "image/png" {
		t.Fatalf("unexpected image output: %v", err)
	}
	other, err := files.prepare(dir, bytes.NewReader(valid))
	if err != nil || other == url {
		t.Fatalf("version reused: %q, %v", other, err)
	}
	var jpg bytes.Buffer
	if err := jpeg.Encode(&jpg, image.NewRGBA(image.Rect(0, 0, 2, 2)), nil); err != nil {
		t.Fatal(err)
	}
	if url, err := files.prepare(dir, &jpg); err != nil || !strings.HasSuffix(url, ".jpg") {
		t.Fatalf("JPEG upload = %q, %v", url, err)
	}
	webpFixtures := []string{
		mediaTestLosslessWebP, // lossless with alpha
		"UklGRlwAAABXRUJQVlA4WAoAAAAQAAAAAQAAAQAAQUxQSAUAAAAAf39/fwBWUDggMAAAANABAJ0BKgIAAgACADQloAJ0ugH4AAOwAP7wxAv/ILlhdcjX/yA/5Af8gP/48gAAAA==", // extended lossy with alpha
		"UklGRjwAAABXRUJQVlA4IDAAAADQAQCdASoCAAIAAgA0JaACdLoB+AADsAD+8MQL/yC5YXXI1/8gP+QH/ID/+PIAAAA=",                                             // simple lossy
	}
	for _, fixture := range webpFixtures {
		webp, err := base64.StdEncoding.DecodeString(fixture)
		if err != nil {
			t.Fatal(err)
		}
		if url, err := files.prepare(dir, bytes.NewReader(webp)); err != nil || !strings.HasSuffix(url, ".webp") {
			t.Fatalf("WebP upload = %q, %v", url, err)
		}
	}
	webp, err := base64.StdEncoding.DecodeString(webpFixtures[0])
	if err != nil {
		t.Fatal(err)
	}
	bogusWebP := bytes.Clone(webp)
	binary.LittleEndian.PutUint32(bogusWebP[21:25], uint32(maxMediaDimension))
	// Valid RIFF framing and VP8L dimensions, but not enough pixel data to decode.
	badPixels := append(bytes.Clone(webp[:25]), 0)
	binary.LittleEndian.PutUint32(badPixels[4:8], uint32(len(badPixels)-8))
	binary.LittleEndian.PutUint32(badPixels[16:20], 6)
	if _, err := cleanStaticWebP(badPixels); err != nil {
		t.Fatalf("corrupt-pixel fixture must pass container validation: %v", err)
	}
	for _, tc := range []struct {
		name string
		data []byte
		want error
	}{
		{"text", []byte("<svg onload='alert(1)'>"), errMediaImage},
		{"truncated png", valid[:40], errMediaImage},
		{"wide png", mediaTestPNG(t, maxMediaDimension+1, 1), errMediaImage},
		{"wide webp", bogusWebP, errMediaImage},
		{"trailing webp", append(bytes.Clone(webp), payload...), errMediaImage},
		{"corrupt webp pixels", badPixels, errMediaImage},
		{"oversized", make([]byte, maxMediaFileBytes+1), errMediaSize},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := files.prepare(dir, bytes.NewReader(tc.data)); !errors.Is(err, tc.want) {
				t.Fatalf("got %v, want %v", err, tc.want)
			}
		})
	}
	if _, err := files.prepare("../private", bytes.NewReader(valid)); err == nil {
		t.Fatal("accepted traversal")
	}
	if err := os.Symlink(t.TempDir(), filepath.Join(root, "restoran")); err != nil {
		t.Fatal(err)
	}
	if _, err := files.prepare("restoran/foo/profil", bytes.NewReader(valid)); err == nil {
		t.Fatal("followed a directory symlink")
	}
}

func TestPublicMediaMenuThumbnails(t *testing.T) {
	s := &Server{uploadsDir: t.TempDir()}
	files := mediaWrites{root: s.uploadsDir}
	defer files.cleanup()
	dir := "restoran/000001.warung/menu/makanan/000001.nasi"
	var jpg bytes.Buffer
	if err := jpeg.Encode(&jpg, image.NewRGBA(image.Rect(0, 0, 250, 1000)), nil); err != nil {
		t.Fatal(err)
	}
	webp, err := base64.StdEncoding.DecodeString(mediaTestLosslessWebP)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		format, sourceExt, thumbExt string
		data                        []byte
		fullWidth, fullHeight       int
		thumbWidth, thumbHeight     int
		alpha                       bool
	}{
		{"png", ".png", ".png", mediaTestPNG(t, 960, 320), 960, 320, 480, 160, true},
		{"jpeg", ".jpg", ".jpg", jpg.Bytes(), 250, 1000, 120, 480, false},
		{"webp", ".webp", ".png", webp, 2, 2, 2, 2, true},
	} {
		t.Run(tc.format, func(t *testing.T) {
			source, err := files.prepare(dir, bytes.NewReader(tc.data))
			if err != nil || !strings.HasSuffix(source, tc.sourceExt) {
				t.Fatalf("source = %q, %v", source, err)
			}
			thumb := existingMenuThumbnail(s.uploadsDir, source)
			if thumb == "" || thumb != menuThumbnailURL(source) || !strings.HasSuffix(thumb, ".thumb-v1"+tc.thumbExt) {
				t.Fatalf("thumbnail = %q, source = %q", thumb, source)
			}
			for _, asset := range []struct {
				url, format   string
				width, height int
			}{
				{source, tc.format, tc.fullWidth, tc.fullHeight},
				{thumb, map[string]string{".png": "png", ".jpg": "jpeg"}[tc.thumbExt], tc.thumbWidth, tc.thumbHeight},
			} {
				w := httptest.NewRecorder()
				s.servePublicUpload(w, httptest.NewRequest("GET", asset.url, nil))
				if w.Code != 200 || w.Header().Get("Content-Type") != "image/"+asset.format {
					t.Fatalf("serve %s: %d %s", asset.url, w.Code, w.Header())
				}
				img, format, err := image.Decode(w.Body)
				if err != nil || format != asset.format || img.Bounds().Dx() != asset.width || img.Bounds().Dy() != asset.height {
					t.Fatalf("decode %s: %v, %s, %v", asset.url, img, format, err)
				}
				if _, _, _, a := img.At(0, 0).RGBA(); tc.alpha && a == 0xffff {
					t.Fatalf("lost alpha in %s", asset.url)
				}
			}
			payload := s.withCatalogGallery(map[string]any{}, describeGallery([]menuImage{{ImageURL: source}}))
			if payload["thumbnail_url"] != thumb || payload["images"].([]menuImage)[0].ThumbnailURL != thumb {
				t.Fatalf("unexpected thumbnail fields: %+v", payload)
			}
			if err := os.Remove(filepath.Join(s.uploadsDir, strings.TrimPrefix(thumb, publicUploadPrefix))); err != nil {
				t.Fatal(err)
			}
			payload = s.withCatalogGallery(map[string]any{}, describeGallery([]menuImage{{ImageURL: source}}))
			if _, ok := payload["thumbnail_url"]; ok || payload["images"].([]menuImage)[0].ThumbnailURL != "" || payload["photo_url"] != source {
				t.Fatalf("advertised missing thumbnail: %+v", payload)
			}
		})
	}
}

func TestPublicMediaLegacyImportAndMove(t *testing.T) {
	root := t.TempDir()
	st := mediaStoreRecord{id: "store-id", name: "Warung RideOn"}
	legacyDir := "restoran/store-id.Warung-RideOn/menu/food"
	legacyName := "1712345678-0123abcd.jpg"
	if err := os.MkdirAll(filepath.Join(root, legacyDir), 0755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, legacyDir, legacyName), mediaTestPNG(t, 2, 2), 0644); err != nil {
		t.Fatal(err)
	}
	files := mediaWrites{root: root}
	defer files.cleanup()
	store := mediaIdentity{1, "warung-rideon"}
	menu := mediaIdentity{1000000, "nasi"}
	oldDir := menuMediaDir(store, menu, "Makanan Utama")
	newDir := menuMediaDir(store, menu, "Camilan")
	if oldDir != "restoran/000001.warung-rideon/menu/makanan/1000000.nasi" || !strings.Contains(newDir, "/cemilan/") {
		t.Fatalf("managed dirs: %s, %s", oldDir, newDir)
	}
	legacy := publicUploadPrefix + legacyDir + "/" + legacyName
	url, err := files.importLegacyMenuPhoto(st, oldDir, legacy)
	if err != nil || !managedMediaURL(url, oldDir) || !strings.HasSuffix(url, ".png") {
		t.Fatalf("legacy import = %q, %v", url, err)
	}
	for _, input := range []string{"https://example.org/image.png", "/uploads/platform/promo/source.png", strings.Replace(legacy, "store-id", "other-id", 1), legacy + "?x=1", "/uploads/restoran/store-id.Warung-RideOn/menu/food/../" + legacyName} {
		if _, err := files.importLegacyMenuPhoto(st, oldDir, input); err == nil {
			t.Errorf("accepted %q", input)
		}
	}
	images := []menuImage{{ID: "stable", ImageURL: url}, {ID: "seed", ImageURL: legacy}, {ID: "external", ImageURL: "https://example.com/legacy.png"}}
	moved, err := files.moveMenuImages(st, images, oldDir, newDir)
	if err != nil || !moved || images[0].ID != "stable" || !managedMediaURL(images[0].ImageURL, newDir) || images[1].ID != "seed" || !managedMediaURL(images[1].ImageURL, newDir) || images[2].ImageURL != "https://example.com/legacy.png" {
		t.Fatalf("move = %+v, %t, %v", images, moved, err)
	}
	if _, err := os.Stat(filepath.Join(root, strings.TrimPrefix(url, publicUploadPrefix))); err != nil {
		t.Fatalf("previous managed URL was removed: %v", err)
	}
	if existingMenuThumbnail(root, url) == "" || existingMenuThumbnail(root, images[0].ImageURL) == "" || existingMenuThumbnail(root, images[1].ImageURL) == "" || existingMenuThumbnail(root, legacy) != "" {
		t.Fatal("move did not preserve and publish the expected thumbnails")
	}
}

func setMediaTestToken(t *testing.T, s *Server, r *http.Request, user, role string) {
	t.Helper()
	token, err := auth.GenerateJWT(s.jwtSecret, 1, user, role, "ACTIVE", "", "Test User")
	if err != nil {
		t.Fatal(err)
	}
	r.Header.Set("Authorization", "Bearer "+token)
}

func mediaMultipartRequest(t *testing.T, method, url, choices string, files ...[]byte) *http.Request {
	t.Helper()
	var body bytes.Buffer
	form := multipart.NewWriter(&body)
	if choices != "" {
		if err := form.WriteField("images", choices); err != nil {
			t.Fatal(err)
		}
	}
	for _, data := range files {
		part, err := form.CreateFormFile("file", "fake.webp")
		if err != nil {
			t.Fatal(err)
		}
		if _, err := part.Write(data); err != nil {
			t.Fatal(err)
		}
	}
	if err := form.Close(); err != nil {
		t.Fatal(err)
	}
	req := httptest.NewRequest(method, url, &body)
	req.Header.Set("Content-Type", form.FormDataContentType())
	return req
}

// Run only on a fresh MySQL container initialized with 01_schema.sql and the hostname below.
func TestPublicMediaDisposableMySQL(t *testing.T) {
	dsn := os.Getenv("RIDEON_PUBLIC_MEDIA_TEST_DSN")
	if dsn == "" {
		t.Skip("requires disposable MySQL (RIDEON_PUBLIC_MEDIA_TEST_DSN)")
	}
	db, err := sql.Open("mysql", dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	var hostname string
	for {
		err = db.QueryRowContext(ctx, `SELECT @@hostname`).Scan(&hostname)
		if err == nil || ctx.Err() != nil {
			break
		}
		time.Sleep(250 * time.Millisecond)
	}
	if err != nil || hostname != "rideon-media-stage12-db" {
		t.Fatalf("not the disposable media test DB (hostname %q): %v", hostname, err)
	}
	var userCount int
	if err := db.QueryRowContext(ctx, `SELECT COUNT(*) FROM users`).Scan(&userCount); err != nil || userCount != 0 {
		t.Fatalf("expected an empty disposable database; users=%d, error=%v", userCount, err)
	}
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.ExecContext(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec(`INSERT INTO users (id,name,role,status) VALUES ('owner','Owner','STORE','ACTIVE'), ('other','Other','STORE','ACTIVE'), ('admin','Admin','ADMIN','ACTIVE')`)
	exec(`INSERT INTO stores (id,user_id,store_name,address,lat,lng) VALUES ('store','owner','Old / Store','Address',0,0)`)
	exec(`INSERT INTO store_menus (id,store_id,name,category,price,photo_url) VALUES ('menu','store','Original Menu','Makanan Utama',1000,'/uploads/seed.jpg')`)
	for i := 0; i < 2; i++ {
		if err := ensurePublicMediaSchema(db); err != nil {
			t.Fatal(err)
		}
	}
	s := &Server{db: db, jwtSecret: "media-test-secret", uploadsDir: t.TempDir()}
	call := func(req *http.Request, user, role string, handler http.HandlerFunc, status int) []byte {
		t.Helper()
		if role != "" {
			setMediaTestToken(t, s, req, user, role)
		}
		w := httptest.NewRecorder()
		handler(w, req)
		if w.Code != status {
			t.Fatalf("%s %s returned %d, want %d: %s", req.Method, req.URL.Path, w.Code, status, w.Body)
		}
		return w.Body.Bytes()
	}
	catalog := func(endpoint string, handler http.HandlerFunc) (menuGallery, string, string) {
		t.Helper()
		var out struct {
			Menus []struct {
				menuGallery
				Code     string `json:"code"`
				Category string `json:"category"`
			} `json:"menus"`
		}
		body := call(httptest.NewRequest("GET", endpoint, nil), "", "", handler, 200)
		if err := json.Unmarshal(body, &out); err != nil || len(out.Menus) != 1 {
			t.Fatalf("catalog: %s, %v", body, err)
		}
		return out.Menus[0].menuGallery, out.Menus[0].Code, out.Menus[0].Category
	}
	seeded, code, category := catalog("/v1/menus?category=Makanan", s.handlePublicMenus)
	if seeded.ImageCount != 1 || seeded.PhotoURL != "/uploads/seed.jpg" || seeded.ThumbnailURL != "" || seeded.Images[0].ThumbnailURL != "" || seeded.Images[0].ID == "" || code == "" || category != "Makanan" {
		t.Fatalf("seeded = %+v, code=%q, category=%q", seeded, code, category)
	}
	// Registration is outside this handler's scope; first reads assign a new store's code.
	exec(`INSERT INTO stores (id,user_id,store_name,address,lat,lng) VALUES ('late-store','other','Late Store','Address',0,0)`)
	late := make(chan *httptest.ResponseRecorder, 4)
	for i := 0; i < cap(late); i++ {
		go func() {
			w := httptest.NewRecorder()
			s.handleStoreSubtree(w, httptest.NewRequest("GET", "/v1/stores/late-store", nil))
			late <- w
		}()
	}
	var lateCode string
	for i := 0; i < cap(late); i++ {
		w := <-late
		var out struct{ Store struct{ Code, Slug string } }
		if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil || w.Code != 200 || out.Store.Code == "" || out.Store.Slug != "late-store" || (lateCode != "" && lateCode != out.Store.Code) {
			t.Fatalf("concurrent store read: %d, %s, %v", w.Code, w.Body, err)
		}
		lateCode = out.Store.Code
	}
	img := mediaTestPNG(t, 2, 2)
	galleryEndpoint := "/v1/media/menus/menu/images"
	call(mediaMultipartRequest(t, "PUT", galleryEndpoint, "[]"), "other", "STORE", s.handlePublicMedia, 403)
	call(mediaMultipartRequest(t, "POST", "/v1/media/stores/store/logo", "", img), "other", "STORE", s.handlePublicMedia, 403)
	exec(`UPDATE users SET status = 'SUSPENDED' WHERE id = 'owner'`)
	call(mediaMultipartRequest(t, "POST", "/v1/media/stores/store/banner", "", img), "owner", "STORE", s.handlePublicMedia, 403)
	exec(`UPDATE users SET status = 'ACTIVE' WHERE id = 'owner'`)
	logoBody := call(mediaMultipartRequest(t, "POST", "/v1/media/stores/store/logo", "", img), "owner", "STORE", s.handlePublicMedia, 201)
	var logo map[string]string
	if err := json.Unmarshal(logoBody, &logo); err != nil || logo["url"] == "" || logo["url"] != logo["logo_url"] {
		t.Fatalf("logo: %s, %v", logoBody, err)
	}
	exec(`UPDATE stores SET store_name = 'Renamed Store' WHERE id = 'store'`)
	bannerBody := call(mediaMultipartRequest(t, "POST", "/v1/media/stores/store/banner", "", img), "admin", "ADMIN", s.handlePublicMedia, 201)
	var banner map[string]string
	if err := json.Unmarshal(bannerBody, &banner); err != nil || banner["logo_url"] != logo["url"] || banner["banner_url"] == logo["url"] || filepath.Dir(banner["banner_url"]) != filepath.Dir(logo["url"]) {
		t.Fatalf("banner: %s, %v", bannerBody, err)
	}
	exec(`INSERT INTO orders (id,order_code,service_type,customer_id,store_id,pickup_address,pickup_lat,pickup_lng,dropoff_address,dropoff_lat,dropoff_lng)
		VALUES ('order','TEST-ORDER','FLEX_FOOD','other','store','Store',0,0,'Customer',0,0)`)
	for _, orderURL := range []string{"/v1/orders?store_id=store", "/v1/orders/order"} {
		handler := s.handleOrders
		if orderURL == "/v1/orders/order" {
			handler = s.handleOrderSubtree
		}
		payload := call(httptest.NewRequest("GET", orderURL, nil), "owner", "STORE", handler, 200)
		if !bytes.Contains(payload, []byte(`"store_logo_url":"`+logo["url"]+`"`)) {
			t.Fatalf("order is missing the current store logo: %s", payload)
		}
	}
	choose := `[{"upload":0},{"id":"` + seeded.Images[0].ID + `"},{"upload":1}]`
	body := call(mediaMultipartRequest(t, "PUT", galleryEndpoint, choose, img, img), "owner", "STORE", s.handlePublicMedia, 200)
	var added menuGallery
	if err := json.Unmarshal(body, &added); err != nil || len(added.Images) != 3 || !added.Images[0].IsPrimary || added.PhotoURL != added.Images[0].ImageURL || added.ThumbnailURL == "" || added.ThumbnailURL != added.Images[0].ThumbnailURL || added.Images[1].ThumbnailURL != "" || added.Images[2].ThumbnailURL == "" {
		t.Fatalf("add: %s, %v", body, err)
	}
	call(mediaMultipartRequest(t, "PUT", galleryEndpoint, `[{"id":"not-this-menu"}]`), "owner", "STORE", s.handlePublicMedia, 400)
	reorder := `[{"id":"` + added.Images[2].ID + `"},{"id":"` + added.Images[0].ID + `"}]`
	call(mediaMultipartRequest(t, "PUT", galleryEndpoint, reorder), "owner", "STORE", s.handlePublicMedia, 200)
	storeEndpoint := "/v1/stores/store/menus"
	got, _, _ := catalog(storeEndpoint, s.handleStoreSubtree)
	if got.ImageCount != 2 || got.PhotoURL != added.Images[2].ImageURL || !got.Images[0].IsPrimary || got.Images[1].ID != added.Images[0].ID || got.ThumbnailURL != added.Images[2].ThumbnailURL {
		t.Fatalf("reorder: %+v", got)
	}
	call(httptest.NewRequest("PUT", storeEndpoint+"/menu", strings.NewReader(`{"name":"Renamed Menu","category":"Camilan"}`)), "owner", "STORE", s.handleStoreSubtree, 200)
	moved, newCode, newCategory := catalog("/v1/menus?category=Camilan", s.handlePublicMenus)
	if moved.ImageCount != 2 || code != newCode || newCategory != "Cemilan" || moved.Images[0].ID != got.Images[0].ID || !strings.Contains(moved.PhotoURL, "/menu/cemilan/"+code+".original-menu/") || moved.ThumbnailURL == "" || moved.ThumbnailURL != menuThumbnailURL(moved.PhotoURL) {
		t.Fatalf("category move: %+v, %q, %q", moved, newCode, newCategory)
	}
	call(httptest.NewRequest("GET", moved.ThumbnailURL, nil), "", "", s.servePublicUpload, 200)
	// Fail the gallery insert after the replacement source and thumbnail were published.
	// The transaction must retain the old rows and cleanup must remove both new files.
	dir := filepath.Dir(filepath.Join(s.uploadsDir, strings.TrimPrefix(moved.PhotoURL, publicUploadPrefix)))
	before, err := os.ReadDir(dir)
	if err != nil || len(before) != 4 {
		t.Fatalf("expected two source/thumbnail pairs: %v, %v", before, err)
	}
	exec(`CREATE TRIGGER reject_media_test_insert BEFORE INSERT ON store_menu_images
		FOR EACH ROW SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'media test rollback'`)
	call(mediaMultipartRequest(t, "PUT", galleryEndpoint, `[{"upload":0}]`, img), "owner", "STORE", s.handlePublicMedia, 500)
	exec(`DROP TRIGGER reject_media_test_insert`)
	after, err := os.ReadDir(dir)
	if err != nil || len(after) != len(before) {
		t.Fatalf("file rollback: before=%v after=%v error=%v", before, after, err)
	}
	for i := range before {
		if before[i].Name() != after[i].Name() {
			t.Fatalf("file rollback changed %q to %q", before[i].Name(), after[i].Name())
		}
	}
	rolledBack, _, _ := catalog(storeEndpoint, s.handleStoreSubtree)
	if rolledBack.ImageCount != 2 || rolledBack.PhotoURL != moved.PhotoURL || rolledBack.ThumbnailURL != moved.ThumbnailURL || rolledBack.Images[0].ID != moved.Images[0].ID {
		t.Fatalf("gallery rollback: %+v", rolledBack)
	}
	call(mediaMultipartRequest(t, "PUT", galleryEndpoint, "[]"), "owner", "STORE", s.handlePublicMedia, 200)
	if err := ensurePublicMediaSchema(db); err != nil {
		t.Fatal(err)
	}
	cleared, _, _ := catalog(storeEndpoint, s.handleStoreSubtree)
	if cleared.ImageCount != 0 || cleared.PhotoURL != "" || cleared.ThumbnailURL != "" || cleared.Images == nil {
		t.Fatalf("clear did not persist: %+v", cleared)
	}
	create := call(httptest.NewRequest("POST", storeEndpoint, strings.NewReader(`{"name":"New Menu","price":2000}`)), "owner", "STORE", s.handleStoreSubtree, 201)
	var newMenu struct{ ID, Code, Slug string }
	if err := json.Unmarshal(create, &newMenu); err != nil || newMenu.Code == "" || newMenu.Code == code || newMenu.Slug != "new-menu" || newMenu.ID == "" {
		t.Fatalf("create: %s, %v", create, err)
	}
	call(httptest.NewRequest("PUT", storeEndpoint+"/"+newMenu.ID, strings.NewReader(`{"photo_url":"https://example.com/file.png"}`)), "owner", "STORE", s.handleStoreSubtree, 400)
	call(httptest.NewRequest("DELETE", storeEndpoint+"/"+newMenu.ID, nil), "other", "STORE", s.handleStoreSubtree, 403)
	call(httptest.NewRequest("DELETE", storeEndpoint+"/"+newMenu.ID, nil), "owner", "STORE", s.handleStoreSubtree, 200)
	homeEndpoint := "/v1/media/platform/beranda"
	call(mediaMultipartRequest(t, "POST", homeEndpoint, "", img), "owner", "STORE", s.handlePublicMedia, 403)
	var home, posted map[string]string
	post := call(mediaMultipartRequest(t, "POST", homeEndpoint, "", img), "admin", "ADMIN", s.handlePublicMedia, 201)
	get := call(httptest.NewRequest("GET", homeEndpoint, nil), "", "", s.handlePublicMedia, 200)
	if json.Unmarshal(post, &posted) != nil || json.Unmarshal(get, &home) != nil || posted["url"] == "" || home["image_url"] != posted["url"] {
		t.Fatalf("home banner: POST=%s GET=%s", post, get)
	}
}
