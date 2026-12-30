package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

	"rideon-api/internal/auth"
)

func (s *Server) ownsWallet(ctx context.Context, userID, ownerType, ownerID string) bool {
	if ownerType == "CUSTOMER" || ownerType == "USER" {
		return ownerID == userID
	}
	var count int
	if ownerType == "DRIVER" {
		_ = s.db.QueryRowContext(ctx, `SELECT COUNT(*) FROM drivers WHERE id = ? AND user_id = ?`, ownerID, userID).Scan(&count)
		return count > 0
	}
	if ownerType == "STORE" {
		_ = s.db.QueryRowContext(ctx, `SELECT COUNT(*) FROM stores WHERE id = ? AND user_id = ?`, ownerID, userID).Scan(&count)
		return count > 0
	}
	return false
}

func (s *Server) handleWalletsSubtree(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	trimmed := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/wallets/"), "/")
	parts := strings.Split(trimmed, "/")
	if len(parts) < 2 || parts[0] == "" || parts[1] == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "path must be /v1/wallets/:ownerType/:ownerId"})
		return
	}
	ownerType := strings.ToUpper(parts[0])
	ownerID := parts[1]
	if !strings.EqualFold(claims.Role, "ADMIN") && !s.ownsWallet(r.Context(), claims.UserID, ownerType, ownerID) {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return
	}

	var (
		walletID, bankName, bankAcc, bankHolder string
		balance                                 int64
	)
	err := s.db.QueryRowContext(r.Context(), `
		SELECT id, balance, COALESCE(bank_name, ''), COALESCE(bank_account_number, ''), COALESCE(bank_account_holder, '')
		FROM wallets
		WHERE owner_type = ? AND owner_id = ?
		LIMIT 1
	`, ownerType, ownerID).Scan(&walletID, &balance, &bankName, &bankAcc, &bankHolder)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Wallet not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	rows, err := s.db.QueryContext(r.Context(), `
		SELECT wt.id, wt.tx_type, wt.amount, wt.balance_before, wt.balance_after,
		       COALESCE(wt.reference_type, ''), COALESCE(wt.reference_id, ''), wt.description, wt.created_at,
		       COALESCE(wd.status, ''), COALESCE(wd.transfer_proof_url, ''), COALESCE(wd.admin_notes, ''),
		       wd.processed_at, COALESCE(wd.bank_name, ''), COALESCE(wd.bank_account_number, '')
		FROM wallet_transactions wt
		LEFT JOIN withdrawals wd ON wt.reference_type = 'WITHDRAWAL' AND wt.reference_id = wd.id
		WHERE wt.wallet_id = ?
		ORDER BY wt.created_at DESC
		LIMIT 50
	`, walletID)
	var txs []map[string]any
	if err == nil {
		defer rows.Close()
		for rows.Next() {
			var (
				id, txType, refType, refID, desc                 string
				wdStatus, wdProof, wdNotes, wdBank, wdAccNumber string
				amt, bBefore, bAfter                             int64
				createdAt                                        time.Time
				wdProcessedAt                                    sql.NullTime
			)
			if rows.Scan(
				&id, &txType, &amt, &bBefore, &bAfter,
				&refType, &refID, &desc, &createdAt,
				&wdStatus, &wdProof, &wdNotes, &wdProcessedAt, &wdBank, &wdAccNumber,
			) == nil {
				item := map[string]any{
					"id":             id,
					"tx_type":        txType,
					"amount":         amt,
					"balance_before": bBefore,
					"balance_after":  bAfter,
					"reference_type": refType,
					"reference_id":   refID,
					"description":    desc,
					"created_at":     createdAt.Format(time.RFC3339),
				}
				if wdStatus != "" {
					item["withdrawal_status"] = wdStatus
					if wdProof != "" {
						item["transfer_proof_url"] = wdProof
					}
					if wdNotes != "" {
						item["admin_notes"] = wdNotes
					}
					if wdProcessedAt.Valid {
						item["processed_at"] = wdProcessedAt.Time.Format(time.RFC3339)
					}
					if wdBank != "" {
						item["bank_name"] = wdBank
					}
					if wdAccNumber != "" {
						item["bank_account_number"] = wdAccNumber
					}
				}
				txs = append(txs, item)
			}
		}
	}
	if txs == nil {
		txs = []map[string]any{}
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"wallet": map[string]any{
			"id":                  walletID,
			"owner_type":          ownerType,
			"owner_id":            ownerID,
			"balance":             balance,
			"bank_name":           bankName,
			"bank_account_number": bankAcc,
			"bank_account_holder": bankHolder,
			"transactions":        txs,
		},
	})
}

type withdrawalCreateRequest struct {
	OwnerType         string `json:"owner_type"` // DRIVER or STORE
	OwnerID           string `json:"owner_id"`
	RequesterUserID   string `json:"requester_user_id"`
	Amount            int64  `json:"amount"`
	BankName          string `json:"bank_name"`
	BankAccountNumber string `json:"bank_account_number"`
	BankAccountHolder string `json:"bank_account_holder"`
	Pin               string `json:"pin"` // 6-digit PIN for STORE
}

func (s *Server) handleWithdrawals(w http.ResponseWriter, r *http.Request) {
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	if r.Method == http.MethodGet {
		query := `
			SELECT w.id, w.wallet_id, w.requester_user_id, u.name, w.amount, w.admin_fee, w.net_amount,
			       w.bank_name, w.bank_account_number, w.bank_account_holder, w.status, w.created_at
			FROM withdrawals w
			JOIN users u ON u.id = w.requester_user_id
		`
		var args []any
		if !strings.EqualFold(claims.Role, "ADMIN") {
			query += ` WHERE w.requester_user_id = ?`
			args = append(args, claims.UserID)
		}
		query += ` ORDER BY w.created_at DESC LIMIT 50`
		rows, err := s.db.QueryContext(r.Context(), query, args...)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer rows.Close()
		var list []map[string]any
		for rows.Next() {
			var (
				id, wID, uID, uName, bName, bAcc, bHolder, st string
				amt, fee, net                                 int64
				createdAt                                     time.Time
			)
			if rows.Scan(&id, &wID, &uID, &uName, &amt, &fee, &net, &bName, &bAcc, &bHolder, &st, &createdAt) == nil {
				list = append(list, map[string]any{
					"id":                  id,
					"wallet_id":           wID,
					"requester_user_id":   uID,
					"requester_name":      uName,
					"amount":              amt,
					"admin_fee":           fee,
					"net_amount":          net,
					"bank_name":           bName,
					"bank_account_number": bAcc,
					"bank_account_holder": bHolder,
					"status":              st,
					"created_at":          createdAt.Format(time.RFC3339),
				})
			}
		}
		if list == nil {
			list = []map[string]any{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"withdrawals": list})
		return
	}

	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}

	var req withdrawalCreateRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}

	ownerType := strings.ToUpper(strings.TrimSpace(req.OwnerType))
	if ownerType != "STORE" && ownerType != "CUSTOMER" {
		ownerType = "DRIVER"
	}
	ownerID := strings.TrimSpace(req.OwnerID)
	requesterID := claims.UserID
	if strings.EqualFold(claims.Role, "ADMIN") && strings.TrimSpace(req.RequesterUserID) != "" {
		requesterID = strings.TrimSpace(req.RequesterUserID)
	}
	if ownerID == "" || requesterID == "" || req.Amount <= 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "owner_id, requester_user_id, and positive amount are required"})
		return
	}
	if !strings.EqualFold(claims.Role, "ADMIN") && !s.ownsWallet(r.Context(), claims.UserID, ownerType, ownerID) {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return
	}

	if ownerType == "STORE" {
		var pinHash sql.NullString
		_ = s.db.QueryRowContext(r.Context(), `SELECT pin_hash FROM stores WHERE id = ?`, ownerID).Scan(&pinHash)
		if !pinHash.Valid || strings.TrimSpace(pinHash.String) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "PIN pencairan toko belum diatur"})
			return
		}
		if strings.TrimSpace(req.Pin) == "" || !auth.CheckPassword(pinHash.String, strings.TrimSpace(req.Pin)) {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "PIN pencairan saldo toko tidak sesuai"})
			return
		}
	}

	adminFee := s.getInt64Setting(r.Context(), "withdraw_admin_fee", s.withdrawAdminFee)
	if req.Amount <= adminFee {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": fmt.Sprintf("Nominal penarikan harus lebih besar dari biaya admin Rp %d", adminFee)})
		return
	}
	netAmount := req.Amount - adminFee

	tx, err := s.db.BeginTx(r.Context(), nil)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	defer tx.Rollback()

	var (
		walletID, bName, bAcc, bHolder string
		balance                        int64
	)
	err = tx.QueryRowContext(r.Context(), `
		SELECT id, balance, COALESCE(bank_name, 'BSI'), COALESCE(bank_account_number, '-'), COALESCE(bank_account_holder, '-')
		FROM wallets WHERE owner_type = ? AND owner_id = ? FOR UPDATE
	`, ownerType, ownerID).Scan(&walletID, &balance, &bName, &bAcc, &bHolder)
	if errors.Is(err, sql.ErrNoRows) {
		writeJSON(w, http.StatusNotFound, map[string]any{"error": "Wallet not found"})
		return
	}
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if balance < req.Amount {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Saldo dompet tidak mencukupi untuk penarikan"})
		return
	}

	if strings.TrimSpace(req.BankName) != "" {
		bName = strings.TrimSpace(req.BankName)
	}
	if strings.TrimSpace(req.BankAccountNumber) != "" {
		bAcc = strings.TrimSpace(req.BankAccountNumber)
	}
	if strings.TrimSpace(req.BankAccountHolder) != "" {
		bHolder = strings.TrimSpace(req.BankAccountHolder)
	}

	afterBal := balance - req.Amount
	_, err = tx.ExecContext(r.Context(), `UPDATE wallets SET balance = ? WHERE id = ?`, afterBal, walletID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	wdID := newUUIDv4()
	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO withdrawals (id, wallet_id, requester_user_id, amount, admin_fee, net_amount, bank_name, bank_account_number, bank_account_holder, status)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'PENDING')
	`, wdID, walletID, requesterID, req.Amount, adminFee, netAmount, bName, bAcc, bHolder)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	_, err = tx.ExecContext(r.Context(), `
		INSERT INTO wallet_transactions (id, wallet_id, tx_type, amount, balance_before, balance_after, reference_type, reference_id, description)
		VALUES (?, ?, 'WITHDRAWAL', ?, ?, ?, 'WITHDRAWAL', ?, ?)
	`, newUUIDv4(), walletID, -req.Amount, balance, afterBal, wdID, fmt.Sprintf("Pengajuan Tarik Saldo ke %s (%s)", bName, bAcc))
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	if err := tx.Commit(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}

	writeJSON(w, http.StatusCreated, map[string]any{
		"id":             wdID,
		"wallet_id":      walletID,
		"amount":         req.Amount,
		"admin_fee":      adminFee,
		"net_amount":     netAmount,
		"status":         "PENDING",
		"wallet_balance": afterBal,
	})
}

type talanganCreateRequest struct {
	OrderID         string `json:"order_id"`
	DriverID        string `json:"driver_id"`
	ClaimedAmount   int64  `json:"claimed_amount"`
	GoodsPhotoURL   string `json:"goods_photo_url"`
	ReceiptPhotoURL string `json:"receipt_photo_url"`
}

func (s *Server) handleTalanganClaims(w http.ResponseWriter, r *http.Request) {
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	if r.Method == http.MethodGet {
		query := `
			SELECT tc.id, tc.order_id, o.order_code, tc.driver_id, u.name AS driver_name,
			       tc.claimed_amount, tc.goods_photo_url, tc.receipt_photo_url, tc.status,
			       COALESCE(tc.orphanage_name, ''), COALESCE(tc.donation_photo_url, ''), tc.created_at
			FROM talangan_claims tc
			JOIN orders o ON o.id = tc.order_id
			JOIN drivers d ON d.id = tc.driver_id
			JOIN users u ON u.id = d.user_id
		`
		var args []any
		if !strings.EqualFold(claims.Role, "ADMIN") {
			query += ` WHERE d.user_id = ?`
			args = append(args, claims.UserID)
		}
		query += ` ORDER BY tc.created_at DESC`
		rows, err := s.db.QueryContext(r.Context(), query, args...)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer rows.Close()
		var list []map[string]any
		for rows.Next() {
			var (
				id, oID, oCode, dID, dName, gPhoto, rPhoto, st, orph, dPhoto string
				amt                                                          int64
				createdAt                                                    time.Time
			)
			if rows.Scan(&id, &oID, &oCode, &dID, &dName, &amt, &gPhoto, &rPhoto, &st, &orph, &dPhoto, &createdAt) == nil {
				list = append(list, map[string]any{
					"id":                 id,
					"order_id":           oID,
					"order_code":         oCode,
					"driver_id":          dID,
					"driver_name":        dName,
					"claimed_amount":     amt,
					"goods_photo_url":    gPhoto,
					"receipt_photo_url":  rPhoto,
					"status":             st,
					"orphanage_name":     orph,
					"donation_photo_url": dPhoto,
					"created_at":         createdAt.Format(time.RFC3339),
				})
			}
		}
		if list == nil {
			list = []map[string]any{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"talangan_claims": list})
		return
	}

	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if !strings.EqualFold(claims.Role, "ADMIN") && !strings.EqualFold(claims.Role, "DRIVER") {
		writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
		return
	}

	var req talanganCreateRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
		return
	}
	orderID := strings.TrimSpace(req.OrderID)
	resolvedDriverID := strings.TrimSpace(req.DriverID)
	if !strings.EqualFold(claims.Role, "ADMIN") {
		var callerDriverID string
		_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM drivers WHERE user_id = ? LIMIT 1`, claims.UserID).Scan(&callerDriverID)
		if callerDriverID == "" {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: akun driver tidak ditemukan"})
			return
		}
		if resolvedDriverID != "" && resolvedDriverID != callerDriverID {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: bukan pemilik klaim talangan"})
			return
		}
		resolvedDriverID = callerDriverID
	}
	if orderID == "" || resolvedDriverID == "" || req.ClaimedAmount <= 0 {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "order_id, driver_id, and positive claimed_amount are required"})
		return
	}
	if !strings.EqualFold(claims.Role, "ADMIN") {
		var orderCount int
		_ = s.db.QueryRowContext(r.Context(), `SELECT COUNT(*) FROM orders WHERE id = ? AND driver_id = ?`, orderID, resolvedDriverID).Scan(&orderCount)
		if orderCount == 0 {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden: order bukan milik driver ini"})
			return
		}
	}
	gPhoto := strings.TrimSpace(req.GoodsPhotoURL)
	if gPhoto == "" {
		gPhoto = "/uploads/talangan/goods-placeholder.jpg"
	}
	rPhoto := strings.TrimSpace(req.ReceiptPhotoURL)
	if rPhoto == "" {
		rPhoto = "/uploads/talangan/receipt-placeholder.jpg"
	}

	id := newUUIDv4()
	_, err := s.db.ExecContext(r.Context(), `
		INSERT INTO talangan_claims (id, order_id, driver_id, claimed_amount, goods_photo_url, receipt_photo_url, status)
		VALUES (?, ?, ?, ?, ?, ?, 'SUBMITTED_STEP1')
	`, id, orderID, resolvedDriverID, req.ClaimedAmount, gPhoto, rPhoto)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
		return
	}
	_, _ = s.db.ExecContext(r.Context(), `UPDATE orders SET status = 'TALANGAN_CLAIMED' WHERE id = ?`, orderID)

	writeJSON(w, http.StatusCreated, map[string]any{
		"id":                id,
		"order_id":          orderID,
		"driver_id":         resolvedDriverID,
		"claimed_amount":    req.ClaimedAmount,
		"goods_photo_url":   gPhoto,
		"receipt_photo_url": rPhoto,
		"status":            "SUBMITTED_STEP1",
	})
}

func (s *Server) handleTalanganClaimSubtree(w http.ResponseWriter, r *http.Request) {
	claims, cErr := s.extractClaims(r)
	if cErr != nil {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
		return
	}
	trimmed := strings.Trim(strings.TrimPrefix(r.URL.Path, "/v1/talangan-claims/"), "/")
	parts := strings.Split(trimmed, "/")
	if len(parts) < 2 || parts[0] == "" {
		writeJSON(w, http.StatusBadRequest, map[string]any{"error": "claim id and action are required"})
		return
	}
	claimID := parts[0]
	action := parts[1]

	if !strings.EqualFold(claims.Role, "ADMIN") {
		var ownerUserID string
		_ = s.db.QueryRowContext(r.Context(), `SELECT d.user_id FROM talangan_claims tc JOIN drivers d ON d.id = tc.driver_id WHERE tc.id = ? LIMIT 1`, claimID).Scan(&ownerUserID)
		if ownerUserID != claims.UserID {
			writeJSON(w, http.StatusForbidden, map[string]any{"error": "Forbidden"})
			return
		}
	}

	if action == "donate" && (r.Method == http.MethodPut || r.Method == http.MethodPost) {
		var body struct {
			OrphanageName    string `json:"orphanage_name"`
			DonationPhotoURL string `json:"donation_photo_url"`
		}
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		if strings.TrimSpace(body.OrphanageName) == "" {
			body.OrphanageName = "Panti Asuhan Muhammadiyah Lhokseumawe"
		}
		if strings.TrimSpace(body.DonationPhotoURL) == "" {
			body.DonationPhotoURL = "/uploads/talangan/donation-proof.jpg"
		}
		_, err := s.db.ExecContext(r.Context(), `
			UPDATE talangan_claims
			SET orphanage_name = ?, donation_photo_url = ?, status = 'APPROVED_FOR_DONATION'
			WHERE id = ?
		`, body.OrphanageName, body.DonationPhotoURL, claimID)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, map[string]any{
			"id":                 claimID,
			"orphanage_name":     body.OrphanageName,
			"donation_photo_url": body.DonationPhotoURL,
			"status":             "APPROVED_FOR_DONATION",
		})
		return
	}
	writeJSON(w, http.StatusNotFound, map[string]any{"error": "Endpoint not found"})
}

func (s *Server) handleSupportTickets(w http.ResponseWriter, r *http.Request) {
	switch r.Method {
	case http.MethodGet:
		claims, cErr := s.extractClaims(r)
		if cErr != nil {
			writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized"})
			return
		}
		query := `
			SELECT t.id, COALESCE(t.user_id, ''), COALESCE(u.name, 'Pengguna RideOn'),
			       COALESCE(t.order_id, ''), COALESCE(t.driver_id, ''), t.channel, COALESCE(t.category, 'LAINNYA'),
			       t.sender_contact, t.subject, t.body, t.status, COALESCE(t.admin_reply, ''), t.created_at
			FROM support_tickets t
			LEFT JOIN users u ON u.id = t.user_id
		`
		var args []any
		if !strings.EqualFold(claims.Role, "ADMIN") {
			query += ` WHERE t.user_id = ?`
			args = append(args, claims.UserID)
		}
		query += ` ORDER BY t.created_at DESC LIMIT 100`
		rows, err := s.db.QueryContext(r.Context(), query, args...)
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		defer rows.Close()
		var list []map[string]any
		for rows.Next() {
			var (
				id, uID, uName, oID, dID, ch, cat, contact, subj, body, st, reply string
				createdAt                                                         time.Time
			)
			if rows.Scan(&id, &uID, &uName, &oID, &dID, &ch, &cat, &contact, &subj, &body, &st, &reply, &createdAt) == nil {
				list = append(list, map[string]any{
					"id":             id,
					"user_id":        uID,
					"user_name":      uName,
					"order_id":       oID,
					"driver_id":      dID,
					"channel":        ch,
					"category":       cat,
					"sender_contact": contact,
					"subject":        subj,
					"body":           body,
					"status":         st,
					"admin_reply":    reply,
					"created_at":     createdAt.Format(time.RFC3339),
				})
			}
		}
		if list == nil {
			list = []map[string]any{}
		}
		writeJSON(w, http.StatusOK, map[string]any{"support_tickets": list})

	case http.MethodPost:
		var in struct {
			UserID        *string `json:"user_id"`
			OrderID       *string `json:"order_id"`
			DriverID      *string `json:"driver_id"`
			Channel       string  `json:"channel"`
			Category      string  `json:"category"`
			SenderContact string  `json:"sender_contact"`
			Subject       string  `json:"subject"`
			Body          string  `json:"body"`
		}
		if err := json.NewDecoder(r.Body).Decode(&in); err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "Invalid JSON body"})
			return
		}
		if strings.TrimSpace(in.Subject) == "" || strings.TrimSpace(in.Body) == "" {
			writeJSON(w, http.StatusBadRequest, map[string]any{"error": "subject and body are required"})
			return
		}
		ch := strings.ToUpper(strings.TrimSpace(in.Channel))
		if ch != "EMAIL" && ch != "WHATSAPP" {
			ch = "IN_APP"
		}
		cat := strings.ToUpper(strings.TrimSpace(in.Category))
		switch cat {
		case "KETERLAMBATAN", "BARANG_TIDAK_SESUAI", "SELISIH_BIAYA", "LAYANAN_KURIR", "AKUN_APLIKASI", "LAINNYA":
		default:
			cat = "LAINNYA"
		}
		contact := strings.TrimSpace(in.SenderContact)
		if contact == "" {
			contact = "user@rideon.my.id"
		}
		var uVal, oVal, dVal any
		if in.UserID != nil && strings.TrimSpace(*in.UserID) != "" {
			uVal = strings.TrimSpace(*in.UserID)
		}
		if in.OrderID != nil && strings.TrimSpace(*in.OrderID) != "" {
			oVal = strings.TrimSpace(*in.OrderID)
		}
		if in.DriverID != nil && strings.TrimSpace(*in.DriverID) != "" {
			dVal = strings.TrimSpace(*in.DriverID)
		}

		id := newUUIDv4()
		_, err := s.db.ExecContext(r.Context(), `
			INSERT INTO support_tickets (id, user_id, order_id, driver_id, channel, category, sender_contact, subject, body, status)
			VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 'OPEN')
		`, id, uVal, oVal, dVal, ch, cat, contact, strings.TrimSpace(in.Subject), strings.TrimSpace(in.Body))
		if err != nil {
			writeJSON(w, http.StatusInternalServerError, map[string]any{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusCreated, map[string]any{
			"id":       id,
			"channel":  ch,
			"category": cat,
			"subject":  in.Subject,
			"status":   "OPEN",
		})

	default:
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
	}
}

func isWAEscalationMessage(msg string) bool {
	lower := strings.ToLower(msg)
	for _, kw := range []string{"komplain", "cs", "admin", "bantuan", "keluhan", "penipuan", "batal", "refund", "gagal", "lapor", "talangan"} {
		if strings.Contains(lower, kw) {
			return true
		}
	}
	return false
}

func (s *Server) handleWAWebhook(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]any{"error": "Method not allowed"})
		return
	}
	if s.waGatewaySecret != "" && r.Header.Get("X-Gateway-Secret") != s.waGatewaySecret {
		writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Unauthorized: invalid gateway secret"})
		return
	}
	var payload struct {
		Sender  string `json:"sender"`
		From    string `json:"from"`
		Phone   string `json:"phone"`
		Name    string `json:"name"`
		Message string `json:"message"`
		Text    string `json:"text"`
		Body    string `json:"body"`
	}
	_ = json.NewDecoder(r.Body).Decode(&payload)

	sender := strings.TrimSpace(payload.Sender)
	if sender == "" {
		sender = strings.TrimSpace(payload.From)
	}
	if sender == "" {
		sender = strings.TrimSpace(payload.Phone)
	}
	msgText := strings.TrimSpace(payload.Message)
	if msgText == "" {
		msgText = strings.TrimSpace(payload.Text)
	}
	if msgText == "" {
		msgText = strings.TrimSpace(payload.Body)
	}

	if msgText == "" {
		writeJSON(w, http.StatusOK, map[string]any{"received": true, "ai_replied": false, "ticket_created": false})
		return
	}

	normSender := normalizePhone(sender)
	if normSender == "" {
		normSender = sender
	}

	var matchedUserID sql.NullString
	if normSender != "" {
		_ = s.db.QueryRowContext(r.Context(), `SELECT id FROM users WHERE phone = ? LIMIT 1`, normSender).Scan(&matchedUserID)
	}

	sessionID := "wa-" + normSender
	if len(sessionID) > 64 {
		sessionID = sessionID[:64]
	}

	aiReply := ""
	aiReplied := false
	client := &http.Client{Timeout: 8 * time.Second}
	aiReqBody, _ := json.Marshal(map[string]any{
		"session_id": sessionID,
		"user_id":    matchedUserID.String,
		"app_role":   "WHATSAPP",
		"message":    msgText,
	})
	if aiReq, err := http.NewRequestWithContext(r.Context(), http.MethodPost, s.aiServiceURL+"/ai/chat", bytes.NewReader(aiReqBody)); err == nil {
		aiReq.Header.Set("Content-Type", "application/json")
		if s.jwtSecret != "" {
			aiReq.Header.Set("X-Internal-Secret", s.jwtSecret)
		}
		if aiResp, dErr := client.Do(aiReq); dErr == nil {
			var parsed struct {
				Reply string `json:"reply"`
			}
			_ = json.NewDecoder(aiResp.Body).Decode(&parsed)
			aiResp.Body.Close()
			if strings.TrimSpace(parsed.Reply) != "" {
				aiReply = strings.TrimSpace(parsed.Reply)
			}
		}
	}

	if aiReply != "" && normSender != "" {
		waPayload, _ := json.Marshal(map[string]any{
			"target":  normSender,
			"message": aiReply,
		})
		if waReq, err := http.NewRequestWithContext(r.Context(), http.MethodPost, s.waGatewayURL+"/send", bytes.NewReader(waPayload)); err == nil {
			waReq.Header.Set("Content-Type", "application/json")
			waReq.Header.Set("X-Gateway-Secret", s.waGatewaySecret)
			if waResp, dErr := client.Do(waReq); dErr == nil {
				waResp.Body.Close()
				if waResp.StatusCode >= 200 && waResp.StatusCode < 300 {
					aiReplied = true
				}
			}
		}
	}

	ticketCreated := false
	if isWAEscalationMessage(msgText) {
		ctx := r.Context()
		senderLabel := strings.TrimSpace(payload.Name)
		if senderLabel == "" {
			senderLabel = normSender
		}
		subj := fmt.Sprintf("Pesan WhatsApp dari %s (%s)", senderLabel, normSender)
		var uVal any
		if matchedUserID.Valid && matchedUserID.String != "" {
			uVal = matchedUserID.String
		}
		if _, err := s.db.ExecContext(ctx, `
			INSERT INTO support_tickets (id, user_id, channel, sender_contact, subject, body, status)
			VALUES (?, ?, 'WHATSAPP', ?, ?, ?, 'OPEN')
		`, newUUIDv4(), uVal, normSender, subj, msgText); err == nil {
			ticketCreated = true
		}
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"received":       true,
		"ai_replied":     aiReplied,
		"ticket_created": ticketCreated,
		"reply":          aiReply,
	})
}

