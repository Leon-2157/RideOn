package main

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"rideon-api/internal/auth"
)

func TestNormalizeOrderStatusTransition(t *testing.T) {
	cases := map[string]string{
		"driver_at_store":  "DRIVER_AT_PICKUP",
		"DRIVER_AT_STORE":  "DRIVER_AT_PICKUP",
		"driver_picked_up": "IN_TRANSIT",
		"DRIVER_PICKED_UP": "IN_TRANSIT",
		"delivered":        "DELIVERED",
	}
	for in, want := range cases {
		if got := normalizeOrderStatusTransition(in); got != want {
			t.Fatalf("normalizeOrderStatusTransition(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestIsWAEscalationMessage(t *testing.T) {
	if !isWAEscalationMessage("Halo admin, saya mau komplain pesanan saya gagal") {
		t.Fatal("expected komplain message to trigger escalation")
	}
	if isWAEscalationMessage("Jam berapa Mie Aceh Bukit Indah buka hari ini?") {
		t.Fatal("expected normal inquiry not to trigger escalation ticket")
	}
}

func TestRejectDriverOrderReturnsOKWithoutCancelling(t *testing.T) {
	s := &Server{}
	req := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-123/driver-reject", nil)
	rec := httptest.NewRecorder()
	s.handleRejectDriverOrder(rec, req, "ord-123")
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 OK, got %d: %s", rec.Code, rec.Body.String())
	}
}

func TestEffectiveExtraStops(t *testing.T) {
	if got := effectiveExtraStops("FLEX_SEND", 2); got != 2 {
		t.Fatalf("FLEX_SEND extraStops = %d, want 2", got)
	}
	if got := effectiveExtraStops("RIDE_MOTOR", 3); got != 0 {
		t.Fatalf("RIDE_MOTOR extraStops = %d, want 0", got)
	}
}

func TestEstimateOSRMZeroCoordGuard(t *testing.T) {
	s := &Server{}
	km, min := s.estimateOSRMDistance(context.Background(), 0, 0, 5.20, 97.06)
	if km != 1.0 || min != 5 {
		t.Fatalf("zero coords gave (%.2f, %d), want (1.0, 5)", km, min)
	}
}

func TestCreateOrderRequiresPickupAndDropoffAddresses(t *testing.T) {
	s := &Server{}
	req := httptest.NewRequest(http.MethodPost, "/v1/orders", bytes.NewBufferString(`{
		"service_type":"RIDE_MOTOR",
		"customer_id":"cust-1",
		"pickup_address":"",
		"dropoff_address":"Tujuan"
	}`))
	rec := httptest.NewRecorder()
	s.handleCreateOrder(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("empty pickup_address status = %d, want 400", rec.Code)
	}
}

func TestPromotionsPostRequiresAdmin(t *testing.T) {
	s := &Server{jwtSecret: "test-secret-key-min-32-characters"}
	req := httptest.NewRequest(http.MethodPost, "/v1/promotions", bytes.NewBufferString(`{"code":"TEST","title":"Promo","discount_value":1000}`))
	rec := httptest.NewRecorder()
	s.handlePromotions(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("POST /v1/promotions without auth status = %d, want 401", rec.Code)
	}
}

func TestResolveInitialOrderState(t *testing.T) {
	now := time.Unix(1700000000, 0)
	st, pay, exp := resolveInitialOrderState("FLEX_FOOD", "QRIS", now, 16)
	if st != "CREATED" || pay != "PENDING" || exp != nil {
		t.Fatalf("FLEX_FOOD QRIS = (%s, %s, %v), want (CREATED, PENDING, nil)", st, pay, exp)
	}
	st, pay, exp = resolveInitialOrderState("RIDE_MOTOR", "QRIS", now, 16)
	if st != "CREATED" || pay != "PENDING" || exp != nil {
		t.Fatalf("RIDE_MOTOR QRIS = (%s, %s, %v), want (CREATED, PENDING, nil)", st, pay, exp)
	}
	st, pay, exp = resolveInitialOrderState("FLEX_FOOD", "CASH", now, 16)
	if st != "WAITING_STORE_CONFIRM" || pay != "UNPAID" || exp != nil {
		t.Fatalf("FLEX_FOOD CASH = (%s, %s, %v), want (WAITING_STORE_CONFIRM, UNPAID, nil)", st, pay, exp)
	}
	st, pay, exp = resolveInitialOrderState("RIDE_MOTOR", "CASH", now, 16)
	if st != "SEARCHING_DRIVER" || pay != "UNPAID" || exp == nil {
		t.Fatalf("RIDE_MOTOR CASH = (%s, %s, %v), want (SEARCHING_DRIVER, UNPAID, non-nil)", st, pay, exp)
	}
}

func TestInternalQRISPaidSecretAndTopup(t *testing.T) {
	s := &Server{paygWebhookSecret: "secret-123"}

	badReq := httptest.NewRequest(http.MethodPost, "/v1/internal/qris-paid", bytes.NewBufferString(`{}`))
	badRec := httptest.NewRecorder()
	s.handleInternalQRISPaid(badRec, badReq)
	if badRec.Code != http.StatusUnauthorized {
		t.Fatalf("bad webhook secret status = %d, want 401", badRec.Code)
	}

	topupReq := httptest.NewRequest(http.MethodPost, "/v1/internal/qris-paid", bytes.NewBufferString(`{
		"user_id":"drv-user-1",
		"reference_id":"PAYG-TOPUP-1",
		"purpose":"DRIVER_TOPUP",
		"amount":50123
	}`))
	topupReq.Header.Set("X-PayG-Secret", "secret-123")
	topupRec := httptest.NewRecorder()
	s.handleInternalQRISPaid(topupRec, topupReq)
	if topupRec.Code != http.StatusOK {
		t.Fatalf("valid DRIVER_TOPUP status = %d: %s", topupRec.Code, topupRec.Body.String())
	}
	var parsed map[string]any
	_ = json.NewDecoder(topupRec.Body).Decode(&parsed)
	if parsed["purpose"] != "DRIVER_TOPUP" {
		t.Fatalf("expected DRIVER_TOPUP response, got %+v", parsed)
	}
}

func TestOrderMessagesContract(t *testing.T) {
	s := &Server{jwtSecret: "test-secret-key-min-32-characters"}

	getReq := httptest.NewRequest(http.MethodGet, "/v1/orders/ord-1/messages", nil)
	getRec := httptest.NewRecorder()
	s.handleOrderSubtree(getRec, getReq)
	if getRec.Code != http.StatusOK {
		t.Fatalf("GET messages status = %d, want 200", getRec.Code)
	}

	emptyPost := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-1/messages", bytes.NewBufferString(`{"sender_id":"u1","message":"  "}`))
	emptyRec := httptest.NewRecorder()
	s.handleOrderSubtree(emptyRec, emptyPost)
	if emptyRec.Code != http.StatusBadRequest {
		t.Fatalf("empty message status = %d, want 400", emptyRec.Code)
	}

	okPost := httptest.NewRequest(http.MethodPost, "/v1/orders/ord-1/messages", bytes.NewBufferString(`{"sender_id":"u1","sender_role":"DRIVER","sender_name":"Zulkifli","message":"Saya sudah di titik jemput"}`))
	okRec := httptest.NewRecorder()
	s.handleOrderSubtree(okRec, okPost)
	if okRec.Code != http.StatusCreated {
		t.Fatalf("valid message status = %d, want 201: %s", okRec.Code, okRec.Body.String())
	}
	var msgResp map[string]map[string]any
	if err := json.NewDecoder(okRec.Body).Decode(&msgResp); err != nil {
		t.Fatalf("decode message response: %v", err)
	}
	ts, ok := msgResp["message"]["timestamp"].(float64)
	if !ok || ts <= 0 {
		t.Fatalf("expected positive unix-ms timestamp in message payload, got %#v", msgResp["message"]["timestamp"])
	}
}

func TestFlexSendEstimateDoesNotDoubleCountItemsSubtotal(t *testing.T) {
	s := &Server{}
	req := httptest.NewRequest(http.MethodPost, "/v1/orders/estimate", bytes.NewBufferString(`{
		"service_type": "FLEX_SEND",
		"vehicle_type": "MOTOR",
		"pickup_lat": 0,
		"pickup_lng": 0,
		"dropoff_lat": 0,
		"dropoff_lng": 0,
		"extra_stops": 1,
		"talangan_est_amount": 50000,
		"items": [
			{"item_name": "Daging Sapi", "unit_price": 50000, "qty": 1}
		]
	}`))
	rec := httptest.NewRecorder()
	s.handleOrderEstimate(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("estimate status = %d: %s", rec.Code, rec.Body.String())
	}
	var resp map[string]any
	if err := json.NewDecoder(rec.Body).Decode(&resp); err != nil {
		t.Fatalf("decode estimate response: %v", err)
	}
	if got := int64(resp["items_subtotal"].(float64)); got != 0 {
		t.Fatalf("FLEX_SEND items_subtotal = %d, want 0 (cost tracked in talangan_est_amount)", got)
	}
	if got := int64(resp["extra_stop_fee"].(float64)); got != 3000 {
		t.Fatalf("FLEX_SEND extra_stop_fee = %d, want 3000", got)
	}
	// base 8000 + extra_stop 3000 + platform 2000 + talangan 50000 = 63000
	if got := int64(resp["total_customer_pay"].(float64)); got != 63000 {
		t.Fatalf("FLEX_SEND total_customer_pay = %d, want 63000", got)
	}
}

func TestResolveInitialOrderStateZeroTotalQRIS(t *testing.T) {
	now := time.Unix(1700000000, 0)
	st, pay, exp := resolveInitialOrderStateForAmount("FLEX_FOOD", "QRIS", 0, now, 16)
	if st != "WAITING_STORE_CONFIRM" || pay != "PAID" || exp != nil {
		t.Fatalf("zero-total FLEX_FOOD QRIS = (%s, %s, %v), want (WAITING_STORE_CONFIRM, PAID, nil)", st, pay, exp)
	}
	st, pay, exp = resolveInitialOrderStateForAmount("RIDE_MOTOR", "QRIS", 0, now, 16)
	if st != "SEARCHING_DRIVER" || pay != "PAID" || exp == nil {
		t.Fatalf("zero-total RIDE_MOTOR QRIS = (%s, %s, %v), want (SEARCHING_DRIVER, PAID, non-nil)", st, pay, exp)
	}
}

func TestPromoServiceMatchingAndNormalization(t *testing.T) {
	if got := normalizePromoServiceType("flex_food"); got != "FLEX_FOOD" {
		t.Fatalf("normalizePromoServiceType = %q, want FLEX_FOOD", got)
	}
	if got := normalizePromoServiceType("invalid"); got != "ALL" {
		t.Fatalf("normalizePromoServiceType invalid = %q, want ALL", got)
	}
	if !promoServiceMatches("FLEX_RIDE", "RIDE_MOTOR") || !promoServiceMatches("FLEX_RIDE", "RIDE_MOBIL") {
		t.Fatal("FLEX_RIDE promo should match RIDE_MOTOR and RIDE_MOBIL")
	}
	if promoServiceMatches("FLEX_FOOD", "RIDE_MOTOR") {
		t.Fatal("FLEX_FOOD promo should not match RIDE_MOTOR")
	}
	if !promoServiceMatches("ALL", "FLEX_SEND") {
		t.Fatal("ALL promo should match FLEX_SEND")
	}
}

func TestTourismAndUserProfileHasPassword(t *testing.T) {
	s := &Server{jwtSecret: "test-secret-key-min-32-characters"}

	getReq := httptest.NewRequest(http.MethodGet, "/v1/tourism", nil)
	getRec := httptest.NewRecorder()
	s.handleTourism(getRec, getReq)
	if getRec.Code != http.StatusOK {
		t.Fatalf("GET /v1/tourism status = %d, want 200", getRec.Code)
	}

	postReq := httptest.NewRequest(http.MethodPost, "/v1/admin/tourism", bytes.NewBufferString(`{
		"title":"Gunung Rinjani",
		"location_label":"Lombok, NTB",
		"description":"Wisata pendakian",
		"lat":-8.4113,
		"lng":116.4574
	}`))
	postRec := httptest.NewRecorder()
	s.handleAdminTourism(postRec, postReq)
	if postRec.Code != http.StatusCreated {
		t.Fatalf("POST /v1/admin/tourism status = %d, want 201: %s", postRec.Code, postRec.Body.String())
	}

	pFalse := s.buildUserProfile(context.Background(), "u1", "a@b.com", "", "Google User", "CUSTOMER", "ACTIVE", "", false)
	if pFalse["has_password"] != false {
		t.Fatalf("expected has_password=false, got %v", pFalse["has_password"])
	}
	pTrue := s.buildUserProfile(context.Background(), "u2", "b@b.com", "628123", "Email User", "CUSTOMER", "ACTIVE", "", true)
	if pTrue["has_password"] != true {
		t.Fatalf("expected has_password=true, got %v", pTrue["has_password"])
	}
}

func TestPromotionsOrdersAndVerifyPasswordGuards(t *testing.T) {
	s := &Server{jwtSecret: "test-secret-key-min-32-characters"}

	// GET /v1/promotions and GET /v1/orders should not panic when db is nil.
	for _, path := range []string{"/v1/promotions", "/v1/admin/promotions"} {
		rec := httptest.NewRecorder()
		s.handlePromotions(rec, httptest.NewRequest(http.MethodGet, path, nil))
		if rec.Code != http.StatusOK {
			t.Fatalf("GET %s status = %d, want 200", path, rec.Code)
		}
	}

	ordRec := httptest.NewRecorder()
	s.handleOrders(ordRec, httptest.NewRequest(http.MethodGet, "/v1/orders", nil))
	if ordRec.Code != http.StatusOK {
		t.Fatalf("GET /v1/orders nil-db status = %d, want 200", ordRec.Code)
	}

	// Verify password rejects missing JWT and rejects GET method.
	getVP := httptest.NewRecorder()
	s.handleAuthVerifyPassword(getVP, httptest.NewRequest(http.MethodGet, "/v1/auth/verify-password", nil))
	if getVP.Code != http.StatusMethodNotAllowed {
		t.Fatalf("GET /v1/auth/verify-password status = %d, want 405", getVP.Code)
	}
	unauthVP := httptest.NewRecorder()
	s.handleAuthVerifyPassword(unauthVP, httptest.NewRequest(http.MethodPost, "/v1/auth/verify-password", bytes.NewBufferString(`{"password":"abc"}`)))
	if unauthVP.Code != http.StatusUnauthorized {
		t.Fatalf("POST /v1/auth/verify-password unauth status = %d, want 401", unauthVP.Code)
	}
}

func TestSeedSQLInvariants(t *testing.T) {
	seedPath := filepath.Join("..", "..", "docker", "mysql", "init", "02_seed_lhokseumawe.sql")
	raw, err := os.ReadFile(seedPath)
	if err != nil {
		t.Fatalf("read seed sql: %v", err)
	}
	sqlText := string(raw)

	// Transaction tables must remain empty (0 rows) in the seed file.
	for _, forbidden := range []string{
		"INSERT INTO `user_favorites`",
		"INSERT INTO user_favorites",
		"INSERT INTO `orders`",
		"INSERT INTO orders",
		"INSERT INTO `order_messages`",
		"INSERT INTO order_messages",
	} {
		if strings.Contains(sqlText, forbidden) {
			t.Fatalf("seed SQL must not insert rows via %q", forbidden)
		}
	}

	if strings.Contains(sqlText, "assets/images/") {
		t.Fatal("seed SQL must have zero assets/images/ entries in C5")
	}
	if !strings.Contains(sqlText, "Es Kopi Susu Gula Aren") || !strings.Contains(sqlText, "/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/drink/es_kopi_susu_gula_aren.png") {
		t.Fatal("seed SQL must include Es Kopi Susu Gula Aren with /uploads/restoran/ URL")
	}

	// Every customization_json literal must be valid JSON matching the expected schema.
	re := regexp.MustCompile(`'\{"variant_group":[^']+\}'`)
	matches := re.FindAllString(sqlText, -1)
	if len(matches) < 8 {
		t.Fatalf("expected at least 8 customization_json entries in seed SQL, found %d", len(matches))
	}
	type opt struct {
		Label string `json:"label"`
		Price int    `json:"price"`
	}
	type customSchema struct {
		VariantGroup struct {
			Title    string `json:"title"`
			Required bool   `json:"required"`
			Options  []opt  `json:"options"`
		} `json:"variant_group"`
		Addons []opt `json:"addons"`
	}
	for i, m := range matches {
		js := strings.Trim(m, "'")
		var parsed customSchema
		if err := json.Unmarshal([]byte(js), &parsed); err != nil {
			t.Fatalf("customization_json #%d invalid JSON: %v (%s)", i+1, err, js)
		}
		if strings.TrimSpace(parsed.VariantGroup.Title) == "" || len(parsed.VariantGroup.Options) == 0 {
			t.Fatalf("customization_json #%d missing variant_group title or options: %s", i+1, js)
		}
	}
}

func TestSlugifyFolderName(t *testing.T) {
	tests := []struct {
		input string
		want  string
	}{
		{"Taufiq Ganteng", "Taufiq-Ganteng"},
		{"Banku City Resto & Cafe", "Banku-City-Resto-Cafe"},
		{"Bakso Urat & Bakso Bakar Pak De", "Bakso-Urat-Bakso-Bakar-Pak-De"},
		{"Warkop Sanger & Kopi Khop (Blang Pulo)", "Warkop-Sanger-Kopi-Khop-Blang-Pulo"},
		{"", "unknown"},
		{"   ---   ", "unknown"},
		{"@#$%^", "unknown"},
	}
	for _, tc := range tests {
		got := slugifyFolderName(tc.input)
		if got != tc.want {
			t.Errorf("slugifyFolderName(%q) = %q, want %q", tc.input, got, tc.want)
		}
	}
}

func TestResolveUploadSubdir(t *testing.T) {
	s := &Server{}

	if got := s.resolveUploadSubdir(context.Background(), nil, "profil"); got != "pending" {
		t.Errorf("resolveUploadSubdir(nil) = %q, want pending", got)
	}

	custClaims := &auth.Claims{UserID: "cust-1", Role: "CUSTOMER", Name: "Cut Meutia"}
	if got := s.resolveUploadSubdir(context.Background(), custClaims, "profil"); got != "customer/cust-1.Cut-Meutia/profil" {
		t.Errorf("customer profil subdir = %q, want customer/cust-1.Cut-Meutia/profil", got)
	}

	drvClaims := &auth.Claims{UserID: "drv-1", Role: "DRIVER", Name: "Zulkifli"}
	if got := s.resolveUploadSubdir(context.Background(), drvClaims, "driver_ktp"); got != "driver/drv-1.Zulkifli/dokumen" {
		t.Errorf("driver doc subdir = %q, want driver/drv-1.Zulkifli/dokumen", got)
	}
	if got := s.resolveUploadSubdir(context.Background(), drvClaims, "talangan"); got != "talangan" {
		t.Errorf("driver talangan subdir = %q, want talangan", got)
	}
	if got := s.resolveUploadSubdir(context.Background(), drvClaims, "profil"); got != "driver/drv-1.Zulkifli/profil" {
		t.Errorf("driver profil subdir = %q, want driver/drv-1.Zulkifli/profil", got)
	}

	storeClaims := &auth.Claims{UserID: "str-1", Role: "STORE", Name: "Banku City"}
	if got := s.resolveUploadSubdir(context.Background(), storeClaims, "menu/drink"); got != "restoran/str-1.Banku-City/menu/drink" {
		t.Errorf("store drink subdir = %q, want restoran/str-1.Banku-City/menu/drink", got)
	}
	if got := s.resolveUploadSubdir(context.Background(), storeClaims, "cemilan"); got != "restoran/str-1.Banku-City/menu/cemilan" {
		t.Errorf("store cemilan subdir = %q, want restoran/str-1.Banku-City/menu/cemilan", got)
	}
	if got := s.resolveUploadSubdir(context.Background(), storeClaims, "menu"); got != "restoran/str-1.Banku-City/menu/food" {
		t.Errorf("store food default subdir = %q, want restoran/str-1.Banku-City/menu/food", got)
	}
	if got := s.resolveUploadSubdir(context.Background(), storeClaims, "promo"); got != "restoran/str-1.Banku-City/promo" {
		t.Errorf("store promo subdir = %q, want restoran/str-1.Banku-City/promo", got)
	}

	adminClaims := &auth.Claims{UserID: "adm-1", Role: "ADMIN", Name: "Super Admin"}
	if got := s.resolveUploadSubdir(context.Background(), adminClaims, "wisata"); got != "wisata" {
		t.Errorf("admin wisata subdir = %q, want wisata", got)
	}
	if got := s.resolveUploadSubdir(context.Background(), adminClaims, "promo"); got != "promo-RideOn" {
		t.Errorf("admin promo subdir = %q, want promo-RideOn", got)
	}
}

func TestPromotePendingUpload(t *testing.T) {
	tempDir := t.TempDir()
	s := &Server{uploadsDir: tempDir}

	pendingDir := filepath.Join(tempDir, "pending")
	if err := os.MkdirAll(pendingDir, 0755); err != nil {
		t.Fatalf("failed to create pending dir: %v", err)
	}

	testFileName := "test-doc.jpg"
	testFilePath := filepath.Join(pendingDir, testFileName)
	if err := os.WriteFile(testFilePath, []byte("fake image content"), 0644); err != nil {
		t.Fatalf("failed to write test file: %v", err)
	}

	rawURL := "/uploads/pending/" + testFileName
	targetSubdir := "driver/drv-1.Zulkifli/dokumen"
	promotedURL := s.promotePendingUpload(rawURL, targetSubdir, "ktp")

	expectedURL := "/uploads/driver/drv-1.Zulkifli/dokumen/ktp-" + testFileName
	if promotedURL != expectedURL {
		t.Fatalf("promotePendingUpload() = %q, want %q", promotedURL, expectedURL)
	}

	promotedPath := filepath.Join(tempDir, "driver", "drv-1.Zulkifli", "dokumen", "ktp-"+testFileName)
	if _, err := os.Stat(promotedPath); err != nil {
		t.Fatalf("expected promoted file to exist at %q: %v", promotedPath, err)
	}
	if _, err := os.Stat(testFilePath); !os.IsNotExist(err) {
		t.Fatalf("expected source file in pending to be moved, but still exists")
	}

	externalURL := "https://example.com/photo.png"
	if got := s.promotePendingUpload(externalURL, targetSubdir, "ktp"); got != externalURL {
		t.Fatalf("promotePendingUpload(external) = %q, want %q", got, externalURL)
	}
}


