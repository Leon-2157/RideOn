package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"image"
	"image/png"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/go-sql-driver/mysql"
	"rideon-api/internal/auth"
)

func privateTestPNG(t *testing.T) []byte {
	t.Helper()
	var b bytes.Buffer
	if err := png.Encode(&b, image.NewRGBA(image.Rect(0, 0, 3, 2))); err != nil {
		t.Fatal(err)
	}
	return b.Bytes()
}

func privateTestUpload(t *testing.T, path, token, category, entity string, data []byte) *http.Request {
	t.Helper()
	var body bytes.Buffer
	form := multipart.NewWriter(&body)
	for key, val := range map[string]string{"category": category, "entity_id": entity} {
		if err := form.WriteField(key, val); err != nil {
			t.Fatal(err)
		}
	}
	// The name and multipart MIME are deliberately unrelated to the file type.
	file, err := form.CreateFormFile("file", "not-an-image.txt")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := file.Write(data); err != nil {
		t.Fatal(err)
	}
	if err := form.Close(); err != nil {
		t.Fatal(err)
	}
	r := httptest.NewRequest(http.MethodPost, path, &body)
	r.Header.Set("Content-Type", form.FormDataContentType())
	if token != "" {
		r.Header.Set("Authorization", "Bearer "+token)
	}
	return r
}

func privateTestCall(t *testing.T, handler http.HandlerFunc, r *http.Request, want int) *httptest.ResponseRecorder {
	t.Helper()
	w := httptest.NewRecorder()
	handler(w, r)
	if w.Code != want {
		t.Fatalf("%s %s: status %d, want %d: %s", r.Method, r.URL.Path, w.Code, want, w.Body)
	}
	return w
}

func TestPrivateMediaRejectsUnsafeRequests(t *testing.T) {
	s := &Server{jwtSecret: "test-key"}
	imageBytes := privateTestPNG(t)
	privateTestCall(t, s.handlePrivateMedia, privateTestUpload(t, privateMediaPath, "", "avatar", "", imageBytes), http.StatusUnauthorized)
	privateTestCall(t, s.handlePrivateMedia, httptest.NewRequest(http.MethodGet, privateMediaPath+"/../secret", nil), http.StatusNotFound)
	privateTestCall(t, s.handleRegistrationMedia, privateTestUpload(t, "/v1/upload", "invalid", "driver_ktp", "", imageBytes), http.StatusBadRequest)
	privateTestCall(t, s.handleRegistrationMedia, privateTestUpload(t, "/v1/upload", "", "avatar", "", imageBytes), http.StatusBadRequest)
	privateTestCall(t, s.handleRegistrationMedia, privateTestUpload(t, "/v1/upload", "", "driver_ktp", "unexpected", imageBytes), http.StatusBadRequest)
	privateTestCall(t, s.handleRegistrationMedia, privateTestUpload(t, "/v1/upload", "", "store", "", []byte("<svg></svg>")), http.StatusUnsupportedMediaType)
	tooLarge := privateTestUpload(t, "/v1/upload", "", "driver_ktp", "", imageBytes)
	tooLarge.ContentLength = privateMediaMaxBody + 1
	privateTestCall(t, s.handleRegistrationMedia, tooLarge, http.StatusRequestEntityTooLarge)
	for _, ref := range []string{"/uploads/pending/file.png", "http://example.test" + privateMediaPath + "/" + strings.Repeat("a", 64),
		privateMediaPath + "/" + strings.Repeat("a", 64) + "/anything", privateMediaPath + "/" + strings.Repeat("A", 64)} {
		if privateMediaIDFromURL(ref) != "" {
			t.Errorf("accepted invalid private media reference %q", ref)
		}
	}
}

func TestRegistrationMediaOptionalDriverCategories(t *testing.T) {
	for _, purpose := range []string{"driver_skck", "driver_bank"} {
		if got := registrationMediaCategory(" " + strings.ToUpper(purpose) + " "); got != purpose {
			t.Errorf("registration category = %q, want %q", got, purpose)
		}
		if got := privateMediaCategory(purpose); got != "" {
			t.Errorf("registration-only category %q accepted for authenticated uploads", purpose)
		}
	}
}

func TestPrivateMediaStorageIsolation(t *testing.T) {
	root := t.TempDir()
	public := filepath.Join(root, "uploads")
	if err := os.Mkdir(public, 0755); err != nil {
		t.Fatal(err)
	}
	s := &Server{uploadsDir: public}
	alias := filepath.Join(root, "alias")
	if err := os.Symlink(public, alias); err != nil {
		t.Fatal(err)
	}
	for _, invalid := range []string{root, public, filepath.Join(public, "private"), filepath.Join(alias, "private")} {
		t.Setenv("PRIVATE_UPLOADS_DIR", invalid)
		if _, err := s.privateMediaRoot(); err == nil {
			t.Errorf("accepted overlapping private root %q", invalid)
		}
	}
	private := filepath.Join(root, "private")
	t.Setenv("PRIVATE_UPLOADS_DIR", private)
	got, err := s.privateMediaRoot()
	if err != nil || got != private {
		t.Fatalf("private root = %q, %v", got, err)
	}
	id := strings.Repeat("a", 64)
	if err := savePrivateMedia(private, id, strings.NewReader("test"), 4); err != nil {
		t.Fatal(err)
	}
	info, err := os.Stat(filepath.Join(private, id))
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatalf("private file not created with mode 0600: %v, %v", info, err)
	}
	if err := savePrivateMedia(private, id, strings.NewReader("overwrite"), 9); err == nil {
		t.Fatal("allowed overwriting a private file")
	}
	publicFiles := http.StripPrefix("/uploads/", http.FileServer(http.Dir(public)))
	privateTestCall(t, publicFiles.ServeHTTP, httptest.NewRequest(http.MethodGet, "/uploads/"+id, nil), http.StatusNotFound)
}

// The opt-in suite only talks to a daemon it starts with a new datadir and
// Unix socket. It never uses the application or developer database settings.
func startPrivateMediaTestDB(t *testing.T) *sql.DB {
	t.Helper()
	if os.Getenv("RIDEON_TEST_PRIVATE_MEDIA_MYSQL") != "1" {
		t.Skip("set RIDEON_TEST_PRIVATE_MEDIA_MYSQL=1 to run with an isolated MariaDB instance")
	}
	me, err := user.Current()
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	data := filepath.Join(dir, "db")
	socket := filepath.Join(dir, "db.sock")
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "mariadb-install-db", "--no-defaults", "--datadir="+data,
		"--skip-test-db", "--auth-root-authentication-method=normal", "--user="+me.Username).CombinedOutput()
	if err != nil {
		t.Fatalf("initialize isolated database: %v\n%s", err, out)
	}
	logPath := filepath.Join(dir, "mariadb.log")
	cmd := exec.Command("mariadbd", "--no-defaults", "--skip-networking", "--datadir="+data,
		"--socket="+socket, "--pid-file="+filepath.Join(dir, "db.pid"), "--log-error="+logPath, "--user="+me.Username)
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
	})
	cfg := mysql.NewConfig()
	cfg.User, cfg.Net, cfg.Addr = "root", "unix", socket
	cfg.MultiStatements, cfg.ParseTime = true, true
	db, err := sql.Open("mysql", cfg.FormatDSN())
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for {
		if err := db.PingContext(ctx); err == nil {
			break
		} else if ctx.Err() != nil {
			dbLog, _ := os.ReadFile(logPath)
			t.Fatalf("start isolated database: %v\n%s", err, dbLog)
		}
		time.Sleep(25 * time.Millisecond)
	}
	schema, err := os.ReadFile("../../docker/mysql/init/01_schema.sql")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(string(schema)); err != nil {
		t.Fatalf("apply schema: %v", err)
	}
	cfg.DBName = "rideon_db"
	db, err = sql.Open("mysql", cfg.FormatDSN())
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = db.Close() })
	for i := 0; i < 2; i++ {
		if err := ensurePrivateMediaSchema(db); err != nil {
			t.Fatalf("apply private media schema: %v", err)
		}
	}
	return db
}

func TestPrivateMediaIntegration(t *testing.T) {
	db := startPrivateMediaTestDB(t)
	s := &Server{db: db, jwtSecret: "private-media-test-secret", jwtExpiresHours: 1, uploadsDir: t.TempDir()}
	private := t.TempDir()
	t.Setenv("PRIVATE_UPLOADS_DIR", private)
	pngBytes := privateTestPNG(t)
	execSQL := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(query, args...); err != nil {
			t.Fatal(err)
		}
	}
	token := func(id, role string) string {
		t.Helper()
		tok, err := auth.GenerateJWT(s.jwtSecret, 1, id, role, "ACTIVE", "", "test")
		if err != nil {
			t.Fatal(err)
		}
		return tok
	}
	request := func(handler http.HandlerFunc, method, path, tok string, payload any, want int) *httptest.ResponseRecorder {
		t.Helper()
		var body io.Reader
		if payload != nil {
			data, err := json.Marshal(payload)
			if err != nil {
				t.Fatal(err)
			}
			body = bytes.NewReader(data)
		}
		r := httptest.NewRequest(method, path, body)
		if tok != "" {
			r.Header.Set("Authorization", "Bearer "+tok)
		}
		return privateTestCall(t, handler, r, want)
	}
	jsonField := func(w *httptest.ResponseRecorder, key string) string {
		t.Helper()
		var fields map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &fields); err != nil {
			t.Fatal(err)
		}
		v, ok := fields[key].(string)
		if !ok || v == "" {
			t.Fatalf("response missing %s: %v", key, fields)
		}
		return v
	}
	stage := func(category string) string {
		t.Helper()
		r := privateTestUpload(t, "/v1/upload", "", category, "", pngBytes)
		return jsonField(privateTestCall(t, s.handleRegistrationMedia, r, http.StatusCreated), "url")
	}
	upload := func(tok, category, entity string) string {
		t.Helper()
		r := privateTestUpload(t, privateMediaPath, tok, category, entity, pngBytes)
		return jsonField(privateTestCall(t, s.handlePrivateMedia, r, http.StatusCreated), "url")
	}
	get := func(url, tok string, want int) *httptest.ResponseRecorder {
		t.Helper()
		return request(s.handlePrivateMedia, http.MethodGet, url, tok, nil, want)
	}
	assertImage := func(w *httptest.ResponseRecorder) {
		t.Helper()
		if !bytes.Equal(w.Body.Bytes(), pngBytes) || w.Header().Get("Content-Type") != "image/png" || w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatalf("incorrect private media response: %v", w.Header())
		}
	}

	execSQL(`INSERT INTO users (id, name, role) VALUES ('admin', 'Admin', 'ADMIN'),
		('buyer', 'Buyer', 'CUSTOMER'), ('other', 'Other', 'CUSTOMER'), ('other-driver', 'Other driver', 'DRIVER')`)
	admin, buyer, other := token("admin", "ADMIN"), token("buyer", "CUSTOMER"), token("other", "CUSTOMER")
	storeDoc := stage("store")
	get(storeDoc, "", http.StatusUnauthorized)
	get(storeDoc, admin, http.StatusNotFound)
	get(storeDoc, buyer, http.StatusNotFound)
	reg := map[string]any{"role": "STORE", "name": "Test Store", "email": "owner@example.test", "password": "test-pass",
		"address": "Test address", "business_doc_url": storeDoc}
	regResponse := request(s.handleRegister, http.MethodPost, "/v1/auth/register", "", reg, http.StatusCreated)
	owner := jsonField(regResponse, "token")
	var banner sql.NullString
	var attached string
	if err := db.QueryRow(`SELECT st.banner_url, JSON_UNQUOTE(JSON_EXTRACT(r.payload_json, '$.business_doc_url'))
		FROM stores st JOIN registrations r ON r.user_id = st.user_id WHERE r.applicant_role = 'STORE'`).Scan(&banner, &attached); err != nil {
		t.Fatal(err)
	}
	if banner.Valid || attached != storeDoc {
		t.Fatalf("store doc attachment incorrect: banner=%v, doc=%q", banner, attached)
	}
	assertImage(get(storeDoc, owner, http.StatusOK))
	assertImage(get(storeDoc, admin, http.StatusOK))
	get(storeDoc, token("other", "ADMIN"), http.StatusNotFound) // stale admin JWT role
	reg["email"] = "reuse@example.test"
	request(s.handleRegister, http.MethodPost, "/v1/auth/register", "", reg, http.StatusBadRequest)
	reg["business_doc_url"] = "/uploads/pending/doc.png"
	request(s.handleRegister, http.MethodPost, "/v1/auth/register", "", reg, http.StatusBadRequest)

	ktp, sim := stage("driver_ktp"), stage("driver_sim")
	driverReg := map[string]any{"role": "DRIVER", "name": "Test Driver", "email": "driver@example.test", "password": "test-pass",
		"ktp_photo_url": ktp, "sim_photo_url": ktp}
	request(s.handleRegister, http.MethodPost, "/v1/auth/register", "", driverReg, http.StatusBadRequest)
	driverReg["sim_photo_url"] = sim // the earlier KTP redemption must have rolled back
	driverResp := request(s.handleRegister, http.MethodPost, "/v1/auth/register", "", driverReg, http.StatusCreated)
	driver := jsonField(driverResp, "token")
	assertImage(get(ktp, driver, http.StatusOK))
	var driverID, savedSIM string
	if err := db.QueryRow("SELECT id, sim_photo_url FROM drivers").Scan(&driverID, &savedSIM); err != nil || sim != savedSIM {
		t.Fatalf("driver SIM not attached: %q, %v", savedSIM, err)
	}
	expired := stage("business_doc")
	execSQL(`UPDATE private_media SET expires_at = TIMESTAMPADD(SECOND, -1, UTC_TIMESTAMP()) WHERE id = ?`, privateMediaIDFromURL(expired))
	reg["business_doc_url"] = expired
	request(s.handleRegister, http.MethodPost, "/v1/auth/register", "", reg, http.StatusBadRequest)
	_ = stage("business_doc") // opportunistically clears expired rows and files
	if _, err := os.Stat(filepath.Join(private, privateMediaIDFromURL(expired))); !os.IsNotExist(err) {
		t.Fatalf("expired staged bytes not cleaned up: %v", err)
	}

	avatar := upload(buyer, "profil", "")
	var avatarURL string
	if err := db.QueryRow(`SELECT avatar_url FROM users WHERE id = 'buyer'`).Scan(&avatarURL); err != nil || avatarURL != avatar {
		t.Fatalf("avatar not persisted: %q, %v", avatarURL, err)
	}
	assertImage(get(avatar, buyer, http.StatusOK))
	get(avatar, other, http.StatusNotFound)
	if w := request(s.handlePrivateMedia, http.MethodHead, avatar, buyer, nil, http.StatusOK); w.Body.Len() != 0 {
		t.Fatal("HEAD unexpectedly returned image bytes")
	}
	execSQL(`UPDATE users SET status = 'SUSPENDED' WHERE id = 'buyer'`)
	// The customer session guard rejects suspended accounts before media authorization.
	get(avatar, buyer, http.StatusUnauthorized)
	execSQL(`UPDATE users SET status = 'SUSPENDED' WHERE email = 'driver@example.test'`)
	get(ktp, driver, http.StatusForbidden)
	execSQL(`UPDATE users SET status = 'ACTIVE' WHERE id = 'buyer' OR email = 'driver@example.test'`)
	execSQL(`INSERT INTO orders (id, order_code, service_type, customer_id, driver_id, status, pickup_address, pickup_lat,
		pickup_lng, dropoff_address, dropoff_lat, dropoff_lng) VALUES
		('order', 'ORDER', 'FLEX_SEND', 'buyer', ?, 'DRIVER_ASSIGNED', 'a', 0, 0, 'b', 0, 0),
		('second-order', 'SECOND', 'FLEX_SEND', 'buyer', ?, 'DRIVER_ASSIGNED', 'a', 0, 0, 'b', 0, 0)`, driverID, driverID)
	otherDriver := token("other-driver", "DRIVER")
	privateTestCall(t, s.handlePrivateMedia, privateTestUpload(t, privateMediaPath, otherDriver, "order_receipt", "order", pngBytes), http.StatusNotFound)
	privateTestCall(t, s.handlePrivateMedia, privateTestUpload(t, privateMediaPath, driver, "order_receipt", "", pngBytes), http.StatusBadRequest)
	receipt, parking := upload(driver, "order_receipt", "order"), upload(driver, "order_parking", "order")
	assertImage(get(receipt, driver, http.StatusOK))
	get(receipt, buyer, http.StatusNotFound)
	execSQL(`UPDATE orders SET parking_photo_url = ? WHERE id = 'order'`, receipt)
	get(receipt, buyer, http.StatusNotFound) // only the matching-purpose field shares an upload
	execSQL(`UPDATE orders SET receipt_photo_url = ?, parking_photo_url = ? WHERE id = 'order'`, receipt, parking)
	assertImage(get(receipt, buyer, http.StatusOK))
	assertImage(get(parking, buyer, http.StatusOK))
	get(receipt, other, http.StatusNotFound)

	goods, claimReceipt := upload(driver, "talangan_goods", "order"), upload(driver, "talangan_receipt", "order")
	wrongOrderPhoto := upload(driver, "talangan_goods", "second-order")
	get(goods, buyer, http.StatusNotFound)
	claim := map[string]any{"order_id": "order", "driver_id": driverID, "claimed_amount": 100,
		"goods_photo_url": wrongOrderPhoto, "receipt_photo_url": claimReceipt}
	request(s.handleTalanganClaims, http.MethodPost, "/v1/talangan-claims", otherDriver, claim, http.StatusNotFound)
	request(s.handleTalanganClaims, http.MethodPost, "/v1/talangan-claims", driver, claim, http.StatusBadRequest)
	claim["goods_photo_url"] = goods
	claimID := jsonField(request(s.handleTalanganClaims, http.MethodPost, "/v1/talangan-claims", driver, claim, http.StatusCreated), "id")
	request(s.handleTalanganClaims, http.MethodGet, "/v1/talangan-claims", "", nil, http.StatusUnauthorized)
	if w := request(s.handleTalanganClaims, http.MethodGet, "/v1/talangan-claims", otherDriver, nil, http.StatusOK); strings.Contains(w.Body.String(), claimID) {
		t.Fatal("other driver saw an unrelated claim")
	}
	privateTestCall(t, s.handlePrivateMedia, privateTestUpload(t, privateMediaPath, driver, "talangan_donation", claimID, pngBytes), http.StatusNotFound)
	execSQL(`UPDATE talangan_claims SET status = 'APPROVED_FOR_DONATION' WHERE id = ?`, claimID)
	donation := upload(driver, "talangan_donation", claimID)
	donatePath := "/v1/talangan-claims/" + claimID + "/donate"
	body := map[string]any{"orphanage_name": "Test Charity", "donation_photo_url": donation}
	request(s.handleTalanganClaimSubtree, http.MethodPost, donatePath, otherDriver, body, http.StatusNotFound)
	request(s.handleTalanganClaimSubtree, http.MethodPost, donatePath, driver, body, http.StatusOK)
	assertImage(get(donation, admin, http.StatusOK))
	get(donation, otherDriver, http.StatusNotFound)

	{
		var savedSKCK, savedBank string
		readPayload := func(email string) {
			t.Helper()
			if err := db.QueryRow(`SELECT JSON_UNQUOTE(JSON_EXTRACT(r.payload_json, '$.skck_photo_url')),
				JSON_UNQUOTE(JSON_EXTRACT(r.payload_json, '$.bank_photo_url'))
				FROM registrations r JOIN users u ON u.id = r.user_id WHERE u.email = ?`, email).Scan(&savedSKCK, &savedBank); err != nil {
				t.Fatal(err)
			}
		}
		readPayload("driver@example.test") // the original registration omitted both fields
		if savedSKCK != "" || savedBank != "" {
			t.Fatalf("omitted optional documents unexpectedly attached: %q %q", savedSKCK, savedBank)
		}

		skck, bank, expiredBank := stage("driver_skck"), stage("driver_bank"), stage("driver_bank")
		get(skck, admin, http.StatusNotFound)
		get(bank, admin, http.StatusNotFound)
		const email = "driver-optional@example.test"
		optionalReg := map[string]any{"role": "DRIVER", "name": "Test Driver Optional", "email": email, "password": "test-pass",
			"ktp_photo_url": stage("driver_ktp"), "sim_photo_url": stage("driver_sim"), "stnk_photo_url": stage("driver_stnk")}
		execSQL(`UPDATE private_media SET expires_at = TIMESTAMPADD(SECOND, -1, UTC_TIMESTAMP()) WHERE id = ?`, privateMediaIDFromURL(expiredBank))
		register := func(want int) *httptest.ResponseRecorder {
			return request(s.handleRegister, http.MethodPost, "/v1/auth/register", "", optionalReg, want)
		}
		checkRejected := func(skckURL, bankURL, purpose string) {
			t.Helper()
			optionalReg["skck_photo_url"], optionalReg["bank_photo_url"] = skckURL, bankURL
			if got := jsonField(register(http.StatusBadRequest), "category"); got != purpose {
				t.Fatalf("rejected category = %q, want %q", got, purpose)
			}
		}
		checkRejected(bank, skck, "driver_skck")
		checkRejected(skck, skck, "driver_bank")
		checkRejected(skck, expiredBank, "driver_bank")
		optionalReg["skck_photo_url"], optionalReg["bank_photo_url"] = skck, bank
		newDriver := jsonField(register(http.StatusCreated), "token") // earlier redemptions rolled back
		readPayload(email)
		if savedSKCK != skck || savedBank != bank {
			t.Fatalf("optional documents not attached: %q %q", savedSKCK, savedBank)
		}
		for _, url := range []string{skck, bank} {
			assertImage(get(url, newDriver, http.StatusOK))
			assertImage(get(url, admin, http.StatusOK))
			get(url, driver, http.StatusNotFound)
		}
		optionalReg = map[string]any{"role": "DRIVER", "name": "Test Driver Replay", "email": "replay@example.test", "password": "test-pass",
			"ktp_photo_url": stage("driver_ktp"), "sim_photo_url": stage("driver_sim"), "stnk_photo_url": stage("driver_stnk")}
		checkRejected(skck, "", "driver_skck")
		checkRejected("", bank, "driver_bank")
	}
}
