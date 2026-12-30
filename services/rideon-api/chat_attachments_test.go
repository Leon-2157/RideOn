package main

import (
	"bytes"
	"database/sql/driver"
	"encoding/json"
	"mime/multipart"
	"net/http/httptest"
	"path/filepath"
	"rideon-api/internal/auth"
	"strings"
	"testing"
)

func TestChatAttachmentAndVoice(t *testing.T) {
	db, _ := openStubDB(t, []stubQueryRule{
		{match: "SELECT o.order_code, o.customer_id", columns: []string{"code", "customer", "driver", "store", "service"}, rows: [][]driver.Value{{"FD", "c", "d", "s", "FLEX_FOOD"}}},
		{match: "SELECT 1 FROM order_messages", columns: []string{"ok"}, rows: [][]driver.Value{{int64(1)}}},
	})
	s := &Server{db: db, jwtSecret: "test-secret", uploadsDir: filepath.Join(t.TempDir(), "uploads")}
	jwt := func(uid, role string) string {
		tok, err := auth.GenerateJWT(s.jwtSecret, 1, uid, role, "ACTIVE", "test@example.org", "Test")
		if err != nil {
			t.Fatal(err)
		}
		return "Bearer " + tok
	}
	for _, tc := range []struct {
		name, body, duration, label string
		code                        int
	}{
		{"bukti.pdf", "%PDF-1.4\nfile", "", "Lampiran: bukti.pdf", 201},
		{"voice.m4a", "\x00\x00\x00\x18ftypM4A data", "13", "Pesan suara: 00:13", 201},
		{"video.mp4", "\x00\x00\x00\x18ftypisomdata", "", "Lampiran: video.mp4", 201},
		{"foto.png", "\x89PNG\r\n\x1a\ndata", "", "Lampiran: foto.png", 201},
		{"bad.jpg", "invalid", "", "", 415},
		{"voice.m4a", "\x00\x00\x00\x18ftypM4A data", "130", "", 400},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var body bytes.Buffer
			writer := multipart.NewWriter(&body)
			if tc.duration != "" {
				writer.WriteField("voice_seconds", tc.duration)
			}
			f, err := writer.CreateFormFile("file", tc.name)
			if err != nil {
				t.Fatal(err)
			}
			f.Write([]byte(tc.body))
			writer.Close()
			req := httptest.NewRequest("POST", "/v1/orders/abc/messages", &body)
			req.Header.Set("Authorization", jwt("c", "CUSTOMER"))
			req.Header.Set("Content-Type", writer.FormDataContentType())
			rec := httptest.NewRecorder()
			s.handleOrderSubtree(rec, req)
			if rec.Code != tc.code {
				t.Fatalf("%d %s", rec.Code, rec.Body.String())
			}
			if tc.code != 201 {
				return
			}
			var data struct{ Message struct{ ID, Message string } }
			if err = json.Unmarshal(rec.Body.Bytes(), &data); err != nil || data.Message.Message != tc.label {
				t.Fatal(rec.Body.String())
			}
			for _, viewer := range []struct {
				uid, role string
				code      int
			}{{"d", "DRIVER", 200}, {"c", "CUSTOMER", 200}, {"other", "CUSTOMER", 403}, {"s", "STORE", 403}} {
				req = httptest.NewRequest("GET", "/v1/orders/abc/attachments/"+data.Message.ID, nil)
				req.Header.Set("Authorization", jwt(viewer.uid, viewer.role))
				rec = httptest.NewRecorder()
				s.handleOrderSubtree(rec, req)
				if rec.Code != viewer.code || (rec.Code == 200 && rec.Body.String() != tc.body) {
					t.Fatalf("download %s: %d", viewer.uid, rec.Code)
				}
			}
		})
	}
}

func TestGuardSearchCancellation(t *testing.T) {
	for _, tc := range []struct {
		driverID driver.Value
		status   string
		want     int
	}{
		{nil, "SEARCHING_DRIVER", 200},
		{"driver", "SEARCHING_DRIVER", 409},
		{"driver", "DRIVER_ASSIGNED", 409},
		{nil, "IN_TRANSIT", 409},
	} {
		db, state := openStubDB(t, []stubQueryRule{{
			match:   "FROM orders",
			columns: []string{"order_code", "service_type", "customer_id", "store_id", "driver_id", "status", "payment_method", "payment_status", "total_customer_pay"},
			rows:    [][]driver.Value{{"ORD-1", "FLEX_FOOD", "customer", nil, tc.driverID, tc.status, "CASH", "UNPAID", int64(10000)}},
		}})
		s := &Server{db: db}
		req := httptest.NewRequest("PATCH", "/", strings.NewReader(`{"status":"CANCELLED","only_if_unassigned":true}`))
		rec := httptest.NewRecorder()
		s.handleUpdateOrderStatus(rec, req, "order", &auth.Claims{Role: "CUSTOMER", UserID: "customer"}, &orderParticipants{CustomerUserID: "customer", ServiceType: "FLEX_FOOD"})
		if rec.Code != tc.want || (tc.want == 409 && len(state.executed) != 0) || (tc.want == 200 && len(state.executed) == 0) {
			t.Fatalf("%+v: got %d %s, updates %v", tc, rec.Code, rec.Body.String(), state.executed)
		}
	}
}
