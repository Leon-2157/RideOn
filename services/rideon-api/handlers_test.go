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
		"ready_for_pickup": "SEARCHING_DRIVER",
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
	km, min, source := s.estimateOSRMDistance(context.Background(), 0, 0, 5.20, 97.06)
	if km != 0 || min != 0 || source != "" {
		t.Fatalf("zero coords gave (%.2f, %d), want no quote", km, min)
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

func TestOrderPaymentDoesNotFollowRedirectOrReturnFailureAsQRIS(t *testing.T) {
	t.Setenv("APP_ENV", "qa")
	t.Setenv("RIDEON_STAGE3_QA", "1")
	target := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Error("unexpected cross-service redirect")
	}))
	defer target.Close()
	for _, code := range []int{307, 503} {
		gateway := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Location", target.URL)
			w.Header().Set("X-RideOn-Payment-Contract", "order-simulator-v1")
			writeJSON(w, code, map[string]any{"error": "unavailable"})
		}))
		s := &Server{paygBaseURL: gateway.URL, paygWebhookSecret: newUUIDv4()}
		var data paygAttempt
		status, err := s.paymentGateway(context.Background(), "POST", "/pay/qris/generate", nil, &data)
		gateway.Close()
		if err == nil || status != code || data.ID != "" {
			t.Fatalf("PayG %d returned QRIS", code)
		}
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
	token := func(role string) string {
		t.Helper()
		jwt, err := auth.GenerateJWT(s.jwtSecret, 1, "u1", role, "ACTIVE", "", "QA")
		if err != nil {
			t.Fatal(err)
		}
		return jwt
	}
	const valid = `{"client_message_id":"synthetic-msg-0001","driver_id":"d-1","message":"QA"}`
	for _, tc := range []struct {
		name, method, jwt, body string
		want                    int
	}{
		{"anonymous GET", "GET", "", "", 401},
		{"spoofed sender", "POST", "", `{"sender_id":"u1","sender_role":"DRIVER","message":"QA"}`, 401},
		{"bad token", "GET", "invalid-token", "", 401},
		{"not a participant role", "GET", token("ADMIN"), "", 403},
		{"missing key", "POST", token("CUSTOMER"), `{"driver_id":"d-1","message":"QA"}`, 400},
		{"missing driver", "POST", token("CUSTOMER"), `{"client_message_id":"synthetic-msg-0001","message":"QA"}`, 400},
		{"blank text", "POST", token("DRIVER"), strings.Replace(valid, `"QA"`, `"  "`, 1), 400},
		{"oversized text", "POST", token("DRIVER"), strings.Replace(valid, "QA", strings.Repeat("a", 2001), 1), 400},
		{"trailing JSON", "POST", token("DRIVER"), valid + `{}`, 400},
		{"storage down GET", "GET", token("CUSTOMER"), "", 503},
		{"storage down POST", "POST", token("DRIVER"), valid, 503},
		{"unsupported method", "DELETE", token("CUSTOMER"), "", 405},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest(tc.method, "/v1/orders/ord-1/messages", strings.NewReader(tc.body))
			if tc.jwt != "" {
				r.Header.Set("Authorization", "Bearer "+tc.jwt)
			}
			w := httptest.NewRecorder()
			s.handleOrderSubtree(w, r)
			if w.Code != tc.want || w.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("status=%d, want %d, headers=%v, body=%s", w.Code, tc.want, w.Header(), w.Body)
			}
		})
	}
}

func TestFlexSendEstimateDoesNotDoubleCountItemsSubtotal(t *testing.T) {
	s := &Server{}
	req := httptest.NewRequest(http.MethodPost, "/v1/orders/estimate", bytes.NewBufferString(`{
		"service_type": "FLEX_SEND",
		"vehicle_type": "MOTOR",
		"pickup_lat": 5.1,
		"pickup_lng": 97,
		"dropoff_lat": 5.101,
		"dropoff_lng": 97,
		"extra_stops": 1,"pickup_address":"A","shopping_locations":[{"name":"A","lat":5.1,"lng":97},{"name":"B","lat":5.1005,"lng":97}],
 "talangan_est_amount": 50000,
		"items": [
			{"item_name":"Beras","unit_price":25000,"qty":1,"unit":"kg","location_index":0},{"item_name":"Beras","unit_price":25000,"qty":1,"unit":"pak","location_index":1}
		]
	}`))
	rec := httptest.NewRecorder()
	s.estimateWithPricing(rec, req, func(context.Context, string) (pricingRuleRow, error) {
		return pricingRuleRow{BaseFare: 8000, BaseDistanceKm: 2, MinFare: 8000, PerKmFare: 2500, ExtraStopFee: 3000, PlatformFeeFixed: 2000}, nil
	}, historicalFixtureGate)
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
	if getRec.Code != http.StatusServiceUnavailable {
		t.Fatalf("GET /v1/tourism status = %d, want 503", getRec.Code)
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
	if postRec.Code != http.StatusServiceUnavailable {
		t.Fatalf("POST /v1/admin/tourism status = %d, want 503: %s", postRec.Code, postRec.Body.String())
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
		if rec.Code != http.StatusServiceUnavailable {
			t.Fatalf("GET %s status = %d, want 503", path, rec.Code)
		}
	}

	ordRec := httptest.NewRecorder()
	s.handleOrders(ordRec, httptest.NewRequest(http.MethodGet, "/v1/orders", nil))
	if ordRec.Code != http.StatusServiceUnavailable {
		t.Fatalf("GET /v1/orders nil-db status = %d, want 503 rather than a false empty list", ordRec.Code)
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

func TestCustomerActionsRequireRESTSession(t *testing.T) {
	s := &Server{}
	for _, c := range []struct {
		method, path, body string
		handler            http.HandlerFunc
	}{
		{"POST", "/v1/orders", `{"customer_id":"A","pickup_address":"start","dropoff_address":"finish"}`, s.handleCreateOrder},
		{"GET", "/v1/favorites?user_id=A", "", s.handleFavorites},
		{"POST", "/v1/favorites", `{"user_id":"A"}`, s.handleFavorites},
		{"DELETE", "/v1/favorites/1", "", s.handleFavoriteByID},
	} {
		rec := httptest.NewRecorder()
		c.handler(rec, httptest.NewRequest(c.method, c.path, bytes.NewBufferString(c.body)))
		if rec.Code != 401 {
			t.Errorf("%s: got %d", c.path, rec.Code)
		}
	}
}

func TestSendTwoWaySupportEmailUnconfiguredReturnsError(t *testing.T) {
	s := &Server{}
	prov, err := s.sendTwoWaySupportEmail("user@example.com", "Test", "<p>Hi</p>")
	if err == nil {
		t.Fatalf("expected error when email provider unconfigured, got nil (prov=%q)", prov)
	}
	if prov != "" {
		t.Fatalf("expected empty provider when unconfigured, got %q", prov)
	}
}

func TestIntegratedPublicRoutes(t *testing.T) {
	s := &Server{publicBaseURL: "https://api.example.test"}
	routes := s.routes()
	for _, tc := range []struct{ app, want string }{
		{"store", "toko"}, {"driver", "driver"}, {"unrecognized", "customer"},
	} {
		w := httptest.NewRecorder()
		routes.ServeHTTP(w, httptest.NewRequest("GET", "/v1/app-version?app="+tc.app, nil))
		var got struct {
			App         string
			MinBuild    int    `json:"min_build"`
			LatestBuild int    `json:"latest_build"`
			UpdateURL   string `json:"update_url"`
		}
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || got.App != tc.want || got.MinBuild != 1 || got.LatestBuild < got.MinBuild || got.UpdateURL == "" {
			t.Fatalf("app %s: HTTP %d %s", tc.app, w.Code, w.Body)
		}
	}
	for _, tc := range []struct {
		method, path string
		want         int
	}{
		{"POST", "/v1/app-version", 405},
		{"GET", "/v1/orders/synthetic/messages", 401},
		{"GET", "/v1/orders/synthetic/tracking", 401},
		{"POST", "/v1/drivers/synthetic/tracking", 401},
		{"GET", "/v1/orders/synthetic/payment", 503},
		{"POST", "/v1/webhooks/wa", 401},
		{"POST", "/v1/promotions", 401},
		{"GET", "/v1/admin/pricing-rules", 401},
		{"GET", "/uploads/pending/document.png", 404},
	} {
		w := httptest.NewRecorder()
		routes.ServeHTTP(w, httptest.NewRequest(tc.method, tc.path, nil))
		if w.Code != tc.want {
			t.Errorf("%s %s: HTTP %d, want %d", tc.method, tc.path, w.Code, tc.want)
		}
	}
	if got := registrationMediaCategory("store_docs"); got != "business_doc" {
		t.Fatalf("store KTP purpose = %q", got)
	}
	ref := privateMediaPath + "/" + strings.Repeat("a", 64)
	if got := s.registrationMediaReference(s.publicBaseURL + ref); got != ref {
		t.Fatal("store registration could not redeem the upload's full_url")
	}
	for _, invalid := range []string{s.publicBaseURL + ".invalid" + ref, s.publicBaseURL + ref + "?unexpected=1"} {
		if privateMediaIDFromURL(s.registrationMediaReference(invalid)) != "" {
			t.Fatal("non-canonical document URL accepted")
		}
	}
	w := httptest.NewRecorder()
	routes.ServeHTTP(w, privateTestUpload(t, "/v1/upload", "", "store_docs", "", []byte("not an image")))
	if w.Code != http.StatusUnsupportedMediaType {
		t.Fatalf("store KTP upload did not reach private image validation: %d %s", w.Code, w.Body)
	}
}

func TestTeamGoogleTokenInfoRequiresConfiguredAudience(t *testing.T) {
	now := time.Unix(1000, 0)
	valid := googleTokenInfo{Subject: "synthetic-subject", Email: "test@example.test", EmailVerified: "true", Audience: "app-web", Issuer: "https://accounts.google.com", Expires: "1001"}
	if (&Server{}).acceptGoogleTokenInfo(valid, now) {
		t.Fatal("accepted a token with no configured audience")
	}
	s := &Server{googleWebClientID: "app-web"}
	if !s.acceptGoogleTokenInfo(valid, now) {
		t.Fatal("rejected verified Google metadata for the configured audience")
	}
	for _, edit := range []func(*googleTokenInfo){
		func(info *googleTokenInfo) { info.Audience = "different-app" },
		func(info *googleTokenInfo) { info.Issuer = "https://example.test" },
		func(info *googleTokenInfo) { info.Expires = "1000" },
		func(info *googleTokenInfo) { info.EmailVerified = "false" },
	} {
		candidate := valid
		edit(&candidate)
		if s.acceptGoogleTokenInfo(candidate, now) {
			t.Fatal("accepted invalid Google token metadata")
		}
	}
}
