package main

import (
	"bytes"
	"context"
	"crypto/sha512"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"html"
	"io"
	"log"
	"net/http"
	"net/url"
	"strings"
	"time"
)

type midtransSnapRequest struct {
	TransactionDetails midtransTxDetails        `json:"transaction_details"`
	ItemDetails        []midtransItemDetail     `json:"item_details,omitempty"`
	CustomerDetails    *midtransCustomerDetails `json:"customer_details,omitempty"`
	EnabledPayments    []string                 `json:"enabled_payments,omitempty"`
	Expiry             *midtransExpiry          `json:"expiry,omitempty"`
	Callbacks          *midtransCallbacks       `json:"callbacks,omitempty"`
}

type midtransTxDetails struct {
	OrderID     string `json:"order_id"`
	GrossAmount int64  `json:"gross_amount"`
}

type midtransItemDetail struct {
	ID       string `json:"id"`
	Price    int64  `json:"price"`
	Quantity int    `json:"quantity"`
	Name     string `json:"name"`
}

type midtransCustomerDetails struct {
	FirstName string `json:"first_name,omitempty"`
	Email     string `json:"email,omitempty"`
	Phone     string `json:"phone,omitempty"`
}

type midtransExpiry struct {
	Unit     string `json:"unit"`
	Duration int    `json:"duration"`
}

type midtransCallbacks struct {
	Finish string `json:"finish,omitempty"`
}

type midtransCoreExpiry struct {
	ExpiryDuration int    `json:"expiry_duration"`
	Unit           string `json:"unit"`
}

type midtransCoreBankTransfer struct {
	Bank string `json:"bank"`
}

type midtransCoreEchannel struct {
	BillInfo1 string `json:"bill_info1"`
	BillInfo2 string `json:"bill_info2"`
}

type midtransCoreChargeRequest struct {
	PaymentType        string                    `json:"payment_type"`
	TransactionDetails midtransTxDetails         `json:"transaction_details"`
	ItemDetails        []midtransItemDetail      `json:"item_details,omitempty"`
	CustomerDetails    *midtransCustomerDetails  `json:"customer_details,omitempty"`
	BankTransfer       *midtransCoreBankTransfer `json:"bank_transfer,omitempty"`
	Echannel           *midtransCoreEchannel     `json:"echannel,omitempty"`
	CustomExpiry       *midtransCoreExpiry       `json:"custom_expiry,omitempty"`
}

type midtransCoreVANumber struct {
	Bank     string `json:"bank"`
	VANumber string `json:"va_number"`
}

type midtransCoreChargeResponse struct {
	StatusCode        string                 `json:"status_code"`
	StatusMessage     string                 `json:"status_message"`
	TransactionID     string                 `json:"transaction_id"`
	OrderID           string                 `json:"order_id"`
	PaymentType       string                 `json:"payment_type"`
	TransactionStatus string                 `json:"transaction_status"`
	VANumbers         []midtransCoreVANumber `json:"va_numbers"`
	PermataVANumber   string                 `json:"permata_va_number"`
	BillKey           string                 `json:"bill_key"`
	BillerCode        string                 `json:"biller_code"`
	ErrorMessages     []string               `json:"error_messages"`
}

type midtransSnapResponse struct {
	Token         string   `json:"token"`
	RedirectURL   string   `json:"redirect_url"`
	ErrorMessages []string `json:"error_messages"`
}

type midtransNotification struct {
	TransactionTime   string `json:"transaction_time"`
	TransactionStatus string `json:"transaction_status"`
	TransactionID     string `json:"transaction_id"`
	StatusMessage     string `json:"status_message"`
	StatusCode        string `json:"status_code"`
	SignatureKey      string `json:"signature_key"`
	PaymentType       string `json:"payment_type"`
	OrderID           string `json:"order_id"`
	MerchantID        string `json:"merchant_id"`
	GrossAmount       string `json:"gross_amount"`
	FraudStatus       string `json:"fraud_status"`
	Currency          string `json:"currency"`
}

func (s *Server) isMidtransActive() bool {
	return s.midtransEnabled && strings.TrimSpace(s.midtransServerKey) != ""
}

func (s *Server) midtransGatewayName() string {
	if s.midtransIsProduction {
		return "midtrans_production"
	}
	return "midtrans_sandbox"
}

func (s *Server) midtransSnapBaseURL() string {
	if s.midtransSnapURLOverride != "" {
		return strings.TrimRight(s.midtransSnapURLOverride, "/")
	}
	if s.midtransIsProduction {
		return "https://app.midtrans.com"
	}
	return "https://app.sandbox.midtrans.com"
}

func (s *Server) midtransCoreBaseURL() string {
	if s.midtransCoreURLOverride != "" {
		return strings.TrimRight(s.midtransCoreURLOverride, "/")
	}
	if s.midtransIsProduction {
		return "https://api.midtrans.com"
	}
	return "https://api.sandbox.midtrans.com"
}

func (s *Server) midtransBasicAuthHeader() string {
	token := base64.StdEncoding.EncodeToString([]byte(strings.TrimSpace(s.midtransServerKey) + ":"))
	return "Basic " + token
}

func (s *Server) midtransPurposeLabel(purpose string) string {
	switch strings.ToUpper(strings.TrimSpace(purpose)) {
	case "ORDER_PAYMENT":
		return "Pembayaran Pesanan RideOn"
	case "CUSTOMER_TOPUP":
		return "Top Up Dompet RideOn"
	case "DRIVER_TOPUP":
		return "Top Up Saldo Driver RideOn"
	case "STORE_TOPUP":
		return "Top Up Saldo Toko RideOn"
	default:
		return "Pembayaran RideOn"
	}
}

func (s *Server) lookupCustomerDetails(ctx context.Context, userID string) *midtransCustomerDetails {
	if s.db == nil || strings.TrimSpace(userID) == "" {
		return nil
	}
	var name, email, phone string
	err := s.db.QueryRowContext(ctx, `
		SELECT COALESCE(name, ''), COALESCE(email, ''), COALESCE(phone, '')
		FROM users WHERE id = ? LIMIT 1
	`, strings.TrimSpace(userID)).Scan(&name, &email, &phone)
	if err != nil {
		return nil
	}
	name = strings.TrimSpace(name)
	email = strings.TrimSpace(email)
	phone = strings.TrimSpace(phone)
	if name == "" && email == "" && phone == "" {
		return nil
	}
	if len(name) > 50 {
		name = name[:50]
	}
	return &midtransCustomerDetails{
		FirstName: name,
		Email:     email,
		Phone:     phone,
	}
}

func midtransEnabledPaymentsForChannel(channel string) []string {
	switch strings.ToUpper(strings.TrimSpace(channel)) {
	case "BANK_TRANSFER", "VA", "BANK":
		return []string{"bca_va", "bni_va", "bri_va", "echannel", "permata_va", "cimb_va", "other_va"}
	case "QRIS":
		return []string{"other_qris", "gopay", "shopeepay"}
	default:
		return nil
	}
}

func (s *Server) createMidtransSnapTransaction(ctx context.Context, refID, purpose, userID string, amount int64, expireMin int) (string, string, error) {
	return s.createMidtransSnapTransactionWithChannel(ctx, refID, purpose, "", userID, amount, expireMin)
}

func (s *Server) createMidtransSnapTransactionWithChannel(ctx context.Context, refID, purpose, channel, userID string, amount int64, expireMin int) (string, string, error) {
	if !s.isMidtransActive() {
		return "", "", errors.New("midtrans is not configured")
	}
	if expireMin <= 0 {
		expireMin = 30
	}

	itemName := s.midtransPurposeLabel(purpose)
	if len(itemName) > 50 {
		itemName = itemName[:50]
	}

	buildReq := func(enabled []string) midtransSnapRequest {
		p := midtransSnapRequest{
			TransactionDetails: midtransTxDetails{
				OrderID:     refID,
				GrossAmount: amount,
			},
			ItemDetails: []midtransItemDetail{
				{
					ID:       strings.ToUpper(strings.TrimSpace(purpose)),
					Price:    amount,
					Quantity: 1,
					Name:     itemName,
				},
			},
			CustomerDetails: s.lookupCustomerDetails(ctx, userID),
			EnabledPayments: enabled,
			Expiry: &midtransExpiry{
				Unit:     "minutes",
				Duration: expireMin,
			},
		}
		if base := strings.TrimRight(strings.TrimSpace(s.publicBaseURL), "/"); base != "" {
			p.Callbacks = &midtransCallbacks{
				Finish: base + "/pay/midtrans/finish",
			}
		}
		return p
	}

	doCall := func(payload midtransSnapRequest) (string, string, int, error) {
		rawBody, err := json.Marshal(payload)
		if err != nil {
			return "", "", 0, err
		}
		endpoint := s.midtransSnapBaseURL() + "/snap/v1/transactions"
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(rawBody))
		if err != nil {
			return "", "", 0, err
		}
		req.Header.Set("Accept", "application/json")
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Authorization", s.midtransBasicAuthHeader())

		client := &http.Client{Timeout: 10 * time.Second}
		resp, err := client.Do(req)
		if err != nil {
			return "", "", 0, fmt.Errorf("midtrans snap request failed: %w", err)
		}
		defer resp.Body.Close()

		respBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 16*1024))
		var out midtransSnapResponse
		_ = json.Unmarshal(respBytes, &out)

		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			if len(out.ErrorMessages) > 0 {
				return "", "", resp.StatusCode, fmt.Errorf("midtrans snap error (%d): %s", resp.StatusCode, strings.Join(out.ErrorMessages, "; "))
			}
			return "", "", resp.StatusCode, fmt.Errorf("midtrans snap error (%d): %s", resp.StatusCode, strings.TrimSpace(string(respBytes)))
		}
		if strings.TrimSpace(out.Token) == "" || strings.TrimSpace(out.RedirectURL) == "" {
			return "", "", resp.StatusCode, errors.New("midtrans snap returned empty token or redirect_url")
		}
		return strings.TrimSpace(out.Token), strings.TrimSpace(out.RedirectURL), resp.StatusCode, nil
	}

	preferred := midtransEnabledPaymentsForChannel(channel)
	tok, redir, stCode, err := doCall(buildReq(preferred))
	if err != nil && len(preferred) > 0 && stCode == http.StatusBadRequest {
		log.Printf("[PAYG][MIDTRANS] channel filter %v rejected (%v), retrying with all active Snap channels", preferred, err)
		tok, redir, _, err = doCall(buildReq(nil))
	}
	return tok, redir, err
}

func normalizeMidtransVABank(bankCode, channel string) string {
	raw := strings.ToLower(strings.TrimSpace(bankCode))
	if raw == "" {
		ch := strings.ToUpper(strings.TrimSpace(channel))
		for _, prefix := range []string{"BANK_TRANSFER:", "VA_", "VA:", "BANK_"} {
			if strings.HasPrefix(ch, prefix) {
				raw = strings.ToLower(strings.TrimSpace(strings.TrimPrefix(ch, prefix)))
				break
			}
		}
	}
	raw = strings.TrimSuffix(raw, "_va")
	switch raw {
	case "bca", "bni", "bri", "mandiri", "permata", "cimb":
		return raw
	case "echannel":
		return "mandiri"
	default:
		return ""
	}
}

func (s *Server) createMidtransCoreVATransaction(ctx context.Context, refID, purpose, bankCode, userID string, amount int64, expireMin int) (vaBank, vaNumber, billerCode string, err error) {
	if !s.isMidtransActive() {
		return "", "", "", errors.New("midtrans is not configured")
	}
	bank := normalizeMidtransVABank(bankCode, "")
	if bank == "" {
		return "", "", "", fmt.Errorf("bank %q tidak didukung untuk Virtual Account", bankCode)
	}
	if expireMin <= 0 {
		expireMin = 30
	}

	itemName := s.midtransPurposeLabel(purpose)
	if len(itemName) > 50 {
		itemName = itemName[:50]
	}

	reqBody := midtransCoreChargeRequest{
		TransactionDetails: midtransTxDetails{
			OrderID:     refID,
			GrossAmount: amount,
		},
		ItemDetails: []midtransItemDetail{
			{
				ID:       strings.ToUpper(strings.TrimSpace(purpose)),
				Price:    amount,
				Quantity: 1,
				Name:     itemName,
			},
		},
		CustomerDetails: s.lookupCustomerDetails(ctx, userID),
		CustomExpiry: &midtransCoreExpiry{
			ExpiryDuration: expireMin,
			Unit:           "minute",
		},
	}

	switch bank {
	case "mandiri":
		reqBody.PaymentType = "echannel"
		reqBody.Echannel = &midtransCoreEchannel{
			BillInfo1: "Pembayaran:",
			BillInfo2: itemName,
		}
	case "permata":
		reqBody.PaymentType = "permata"
	default:
		reqBody.PaymentType = "bank_transfer"
		reqBody.BankTransfer = &midtransCoreBankTransfer{
			Bank: bank,
		}
	}

	rawBody, err := json.Marshal(reqBody)
	if err != nil {
		return "", "", "", err
	}
	endpoint := s.midtransCoreBaseURL() + "/v2/charge"
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, bytes.NewReader(rawBody))
	if err != nil {
		return "", "", "", err
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", s.midtransBasicAuthHeader())

	client := &http.Client{Timeout: 12 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return "", "", "", fmt.Errorf("midtrans core va request failed: %w", err)
	}
	defer resp.Body.Close()

	respBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 16*1024))
	var out midtransCoreChargeResponse
	if uErr := json.Unmarshal(respBytes, &out); uErr != nil {
		return "", "", "", fmt.Errorf("midtrans core va invalid response: %w", uErr)
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 || (out.StatusCode != "" && !strings.HasPrefix(out.StatusCode, "2")) {
		msg := out.StatusMessage
		if len(out.ErrorMessages) > 0 {
			msg = strings.Join(out.ErrorMessages, "; ")
		}
		if msg == "" {
			msg = strings.TrimSpace(string(respBytes))
		}
		return "", "", "", fmt.Errorf("midtrans core va error (%d/%s): %s", resp.StatusCode, out.StatusCode, msg)
	}

	vaBank = strings.ToUpper(bank)
	switch bank {
	case "mandiri":
		vaNumber = strings.TrimSpace(out.BillKey)
		billerCode = strings.TrimSpace(out.BillerCode)
	case "permata":
		vaNumber = strings.TrimSpace(out.PermataVANumber)
	default:
		if len(out.VANumbers) > 0 {
			vaNumber = strings.TrimSpace(out.VANumbers[0].VANumber)
			if b := strings.TrimSpace(out.VANumbers[0].Bank); b != "" {
				vaBank = strings.ToUpper(b)
			}
		}
	}

	if vaNumber == "" {
		return "", "", "", fmt.Errorf("midtrans core va returned empty va_number for bank %s", vaBank)
	}
	return vaBank, vaNumber, billerCode, nil
}

func (s *Server) fetchMidtransTransactionStatus(ctx context.Context, refID string) (*midtransNotification, error) {
	if !s.isMidtransActive() || strings.TrimSpace(refID) == "" {
		return nil, errors.New("midtrans status check unavailable")
	}
	endpoint := s.midtransCoreBaseURL() + "/v2/" + url.PathEscape(strings.TrimSpace(refID)) + "/status"
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("Authorization", s.midtransBasicAuthHeader())

	client := &http.Client{Timeout: 5 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	respBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 16*1024))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("midtrans status api returned %d", resp.StatusCode)
	}
	var statusResp midtransNotification
	if err := json.Unmarshal(respBytes, &statusResp); err != nil {
		return nil, err
	}
	return &statusResp, nil
}

func computeMidtransSignature(orderID, statusCode, grossAmount, secretKey string) string {
	sum := sha512.Sum512([]byte(orderID + statusCode + grossAmount + secretKey))
	return hex.EncodeToString(sum[:])
}

func (s *Server) verifyMidtransSignature(n midtransNotification) bool {
	given := strings.ToLower(strings.TrimSpace(n.SignatureKey))
	if given == "" {
		return false
	}
	candidates := []string{}
	if k := strings.TrimSpace(s.midtransSignatureKey); k != "" {
		candidates = append(candidates, k)
	}
	if k := strings.TrimSpace(s.midtransServerKey); k != "" && k != strings.TrimSpace(s.midtransSignatureKey) {
		candidates = append(candidates, k)
	}
	for _, key := range candidates {
		expected := computeMidtransSignature(n.OrderID, n.StatusCode, n.GrossAmount, key)
		if subtle.ConstantTimeCompare([]byte(given), []byte(expected)) == 1 {
			return true
		}
	}
	return false
}

func isMidtransPaidStatus(txStatus, fraudStatus string) bool {
	st := strings.ToLower(strings.TrimSpace(txStatus))
	fr := strings.ToLower(strings.TrimSpace(fraudStatus))
	if st == "settlement" {
		return true
	}
	if st == "capture" && (fr == "" || fr == "accept") {
		return true
	}
	return false
}

func isMidtransTerminalFailureStatus(txStatus string) bool {
	switch strings.ToLower(strings.TrimSpace(txStatus)) {
	case "expire", "cancel", "deny", "failure":
		return true
	default:
		return false
	}
}

func (s *Server) handleMidtransWebhook(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	var notif midtransNotification
	if err := json.NewDecoder(r.Body).Decode(&notif); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	if strings.TrimSpace(notif.OrderID) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "order_id is required"})
		return
	}
	if strings.HasPrefix(strings.ToLower(strings.TrimSpace(notif.OrderID)), "payment_notif_test_") {
		log.Printf("[PAYG][MIDTRANS] test notification ping received order_id=%s", notif.OrderID)
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":           true,
			"test":         true,
			"reference_id": notif.OrderID,
		})
		return
	}
	if !s.verifyMidtransSignature(notif) {
		log.Printf("[PAYG][MIDTRANS] invalid webhook signature for order_id=%s", notif.OrderID)
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Invalid Midtrans signature"})
		return
	}

	txStatus := strings.ToLower(strings.TrimSpace(notif.TransactionStatus))
	paymentType := strings.TrimSpace(notif.PaymentType)
	if paymentType == "" {
		paymentType = "snap"
	}
	log.Printf("[PAYG][MIDTRANS] webhook order_id=%s status=%s fraud=%s type=%s amount=%s",
		notif.OrderID, txStatus, notif.FraudStatus, paymentType, notif.GrossAmount)

	if isMidtransPaidStatus(notif.TransactionStatus, notif.FraudStatus) {
		s.confirmQRISByRef(w, r, notif.OrderID, "midtrans:"+paymentType)
		return
	}

	if isMidtransTerminalFailureStatus(notif.TransactionStatus) {
		_, _ = s.db.ExecContext(r.Context(), `
			UPDATE qris_transactions
			SET status = 'EXPIRED'
			WHERE reference_id = ? AND status = 'PENDING'
		`, strings.TrimSpace(notif.OrderID))
		writeJSON(w, http.StatusOK, map[string]any{
			"ok":           true,
			"reference_id": notif.OrderID,
			"status":       "EXPIRED",
		})
		return
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"ok":           true,
		"reference_id": notif.OrderID,
		"status":       strings.ToUpper(defaultString(txStatus, "PENDING")),
	})
}

func (s *Server) syncMidtransStatusIfNeeded(ctx context.Context, r *http.Request, refID, gateway string) (string, bool) {
	if !s.isMidtransActive() || !strings.HasPrefix(strings.ToLower(strings.TrimSpace(gateway)), "midtrans") {
		return "", false
	}
	mtStatus, err := s.fetchMidtransTransactionStatus(ctx, refID)
	if err != nil || mtStatus == nil {
		return "", false
	}
	if isMidtransPaidStatus(mtStatus.TransactionStatus, mtStatus.FraudStatus) {
		verifiedBy := "midtrans-sync"
		if pt := strings.TrimSpace(mtStatus.PaymentType); pt != "" {
			verifiedBy = "midtrans:" + pt
		}
		if _, err := s.confirmQRISByRefInternal(ctx, r, refID, verifiedBy); err == nil {
			return "PAID", true
		}
		return "", false
	}
	if isMidtransTerminalFailureStatus(mtStatus.TransactionStatus) {
		_, _ = s.db.ExecContext(ctx, `
			UPDATE qris_transactions SET status = 'EXPIRED'
			WHERE reference_id = ? AND status = 'PENDING'
		`, strings.TrimSpace(refID))
		return "EXPIRED", true
	}
	return "", false
}

func (s *Server) handleMidtransRedirectPage(w http.ResponseWriter, r *http.Request) {
	path := strings.ToLower(r.URL.Path)
	orderID := html.EscapeString(strings.TrimSpace(r.URL.Query().Get("order_id")))
	txStatus := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("transaction_status")))

	title := "Pembayaran Diproses"
	subtitle := "Silakan kembali ke aplikasi RideOn. Status pembayaran Anda akan otomatis terbarui."
	accent := "#6B48FC"

	if strings.Contains(path, "error") || txStatus == "deny" || txStatus == "cancel" || txStatus == "expire" {
		title = "Pembayaran Belum Selesai"
		subtitle = "Transaksi dibatalkan atau kedaluwarsa. Silakan kembali ke aplikasi RideOn untuk mencoba lagi."
		accent = "#DC2626"
	} else if strings.Contains(path, "unfinish") || txStatus == "pending" {
		title = "Menunggu Penyelesaian Pembayaran"
		subtitle = "Selesaikan pembayaran Anda lalu kembali ke aplikasi RideOn dan tekan Cek Status."
		accent = "#D97706"
	} else if txStatus == "settlement" || txStatus == "capture" {
		title = "Pembayaran Berhasil!"
		subtitle = "Terima kasih! Kembali ke aplikasi RideOn, transaksi Anda sudah dikonfirmasi."
		accent = "#10B981"
	}

	refLine := ""
	if orderID != "" {
		refLine = `<p style="margin-top:12px;font-size:12px;color:#6B6680;">Ref: ` + orderID + `</p>`
	}

	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.WriteHeader(http.StatusOK)
	_, _ = fmt.Fprintf(w, `<!DOCTYPE html>
<html lang="id">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>RideOn Payment - %s</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; background: #F7F6FC; margin: 0; display: flex; align-items: center; justify-content: center; min-height: 100vh; padding: 20px; }
    .card { background: #fff; border-radius: 20px; padding: 28px 24px; max-width: 400px; width: 100%%; text-align: center; box-shadow: 0 10px 30px rgba(23,21,43,0.08); }
    .badge { display: inline-block; background: %s1A; color: %s; padding: 6px 14px; border-radius: 999px; font-size: 12px; font-weight: 700; margin-bottom: 14px; }
    h1 { font-size: 20px; color: #17152B; margin: 0 0 10px; }
    p { font-size: 14px; color: #4B4763; line-height: 1.5; margin: 0; }
    .btn { display: inline-block; margin-top: 20px; background: %s; color: #fff; text-decoration: none; padding: 12px 24px; border-radius: 12px; font-weight: 600; font-size: 14px; border: none; cursor: pointer; }
  </style>
</head>
<body>
  <div class="card">
    <div class="badge">RideOn × Midtrans Sandbox</div>
    <h1>%s</h1>
    <p>%s</p>
    %s
    <button class="btn" onclick="window.close()">Kembali ke Aplikasi RideOn</button>
  </div>
</body>
</html>`, title, accent, accent, accent, title, subtitle, refLine)
}
