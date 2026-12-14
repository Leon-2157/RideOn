package actions

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"fmt"
	"regexp"
	"strings"
)

const (
	MarkerCreateTicket = "[ACTION:CREATE_TICKET]"
	MarkerCancelOrder  = "[ACTION:CANCEL_ORDER]"
)

type ActionRecord struct {
	Type      string `json:"type"`
	Status    string `json:"status"`
	TargetID  string `json:"target_id,omitempty"`
	OrderCode string `json:"order_code,omitempty"`
	Message   string `json:"message"`
}

var orderCodeRegex = regexp.MustCompile(`(?i)\bORD-[A-Z0-9]{4,12}\b`)

// EvaluateAndExecute runs verified, strictly bounded backend actions requested
// by the user or marked by the AI reply: creating an escalation support ticket
// or cancelling the caller's own order when still CREATED or SEARCHING_DRIVER.
func EvaluateAndExecute(ctx context.Context, db *sql.DB, verifiedUserID, sessionID, appRole, userMessage, aiReply string) (string, []ActionRecord) {
	cleaned := aiReply
	createTicket := strings.Contains(cleaned, MarkerCreateTicket) || WantsSupportEscalation(userMessage)
	cancelOrder := strings.Contains(cleaned, MarkerCancelOrder) || WantsOrderCancel(userMessage)

	cleaned = strings.ReplaceAll(cleaned, MarkerCreateTicket, "")
	cleaned = strings.ReplaceAll(cleaned, MarkerCancelOrder, "")
	cleaned = strings.TrimSpace(cleaned)

	var records []ActionRecord
	if db == nil {
		return cleaned, records
	}

	if cancelOrder {
		rec, note := executeSafeOrderCancel(ctx, db, verifiedUserID, userMessage)
		if rec != nil {
			records = append(records, *rec)
		}
		if note != "" {
			cleaned = appendNote(cleaned, note)
		}
	}

	if createTicket {
		rec, note := executeCreateSupportTicket(ctx, db, verifiedUserID, sessionID, appRole, userMessage)
		if rec != nil {
			records = append(records, *rec)
		}
		if note != "" {
			cleaned = appendNote(cleaned, note)
		}
	}

	return cleaned, records
}

// WantsSupportEscalation detects explicit user requests to escalate an issue to human CS / Admin.
func WantsSupportEscalation(msg string) bool {
	low := strings.ToLower(strings.TrimSpace(msg))
	if low == "" {
		return false
	}
	keywords := []string{
		"eskalasi",
		"buat tiket",
		"buatkan tiket",
		"tiket bantuan",
		"lapor admin",
		"laporkan ke admin",
		"hubungkan ke cs",
		"hubungkan ke admin",
		"cs manusia",
		"komplain",
		"keluhan",
	}
	for _, kw := range keywords {
		if strings.Contains(low, kw) {
			return true
		}
	}
	return false
}

// WantsOrderCancel detects explicit user requests to cancel an active order.
func WantsOrderCancel(msg string) bool {
	low := strings.ToLower(strings.TrimSpace(msg))
	if low == "" {
		return false
	}
	keywords := []string{
		"batalkan pesanan",
		"batalkan order",
		"batal pesanan",
		"batal order",
		"cancel order",
		"cancel pesanan",
		"tolong cancel",
	}
	for _, kw := range keywords {
		if strings.Contains(low, kw) {
			return true
		}
	}
	return false
}

func executeCreateSupportTicket(ctx context.Context, db *sql.DB, verifiedUserID, sessionID, appRole, userMessage string) (*ActionRecord, string) {
	channel := "IN_APP"
	if strings.EqualFold(strings.TrimSpace(appRole), "WHATSAPP") || strings.HasPrefix(sessionID, "wa-") {
		channel = "WHATSAPP"
	}

	contact := strings.TrimPrefix(sessionID, "wa-")
	if contact == "" {
		contact = "in-app-user"
	}
	var userVal any
	if verifiedUserID != "" {
		userVal = verifiedUserID
		var email, phone sql.NullString
		if err := db.QueryRowContext(ctx, `SELECT email, phone FROM users WHERE id = ? LIMIT 1`, verifiedUserID).Scan(&email, &phone); err == nil {
			if email.Valid && strings.TrimSpace(email.String) != "" {
				contact = strings.TrimSpace(email.String)
			} else if phone.Valid && strings.TrimSpace(phone.String) != "" {
				contact = strings.TrimSpace(phone.String)
			}
		}
	}

	ticketID := newUUIDv4()
	subject := fmt.Sprintf("Eskalasi CS AI (%s)", strings.ToUpper(strings.TrimSpace(appRole)))
	if len(subject) > 250 {
		subject = subject[:250]
	}

	_, err := db.ExecContext(ctx, `
		INSERT INTO support_tickets (id, user_id, channel, sender_contact, subject, body, status)
		VALUES (?, ?, ?, ?, ?, ?, 'OPEN')
	`, ticketID, userVal, channel, contact, subject, strings.TrimSpace(userMessage))
	if err != nil {
		return &ActionRecord{
			Type:    "create_support_ticket",
			Status:  "failed",
			Message: err.Error(),
		}, ""
	}

	return &ActionRecord{
		Type:     "create_support_ticket",
		Status:   "executed",
		TargetID: ticketID,
		Message:  "Tiket bantuan CS dibuat untuk ditindaklanjuti Admin",
	}, fmt.Sprintf("[Sistem] Tiket Bantuan #%s telah dibuat dan diteruskan ke Tim Admin.", strings.ToUpper(ticketID[:8]))
}

func executeSafeOrderCancel(ctx context.Context, db *sql.DB, verifiedUserID, userMessage string) (*ActionRecord, string) {
	if strings.TrimSpace(verifiedUserID) == "" {
		return &ActionRecord{
			Type:    "cancel_order",
			Status:  "rejected",
			Message: "Identitas pengguna belum terverifikasi untuk membatalkan pesanan",
		}, "[Sistem] Pembatalan pesanan otomatis memerlukan sesi akun yang terverifikasi."
	}

	requestedCode := strings.ToUpper(orderCodeRegex.FindString(userMessage))
	var orderID, orderCode, status string
	var err error
	if requestedCode != "" {
		err = db.QueryRowContext(ctx, `
			SELECT id, order_code, status
			FROM orders
			WHERE order_code = ? AND customer_id = ?
			LIMIT 1
		`, requestedCode, verifiedUserID).Scan(&orderID, &orderCode, &status)
	} else {
		err = db.QueryRowContext(ctx, `
			SELECT id, order_code, status
			FROM orders
			WHERE customer_id = ? AND status NOT IN ('COMPLETED', 'CANCELLED')
			ORDER BY created_at DESC
			LIMIT 1
		`, verifiedUserID).Scan(&orderID, &orderCode, &status)
	}

	if err != nil {
		return &ActionRecord{
			Type:      "cancel_order",
			Status:    "not_found",
			OrderCode: requestedCode,
			Message:   "Pesanan aktif milik pengguna tidak ditemukan",
		}, "[Sistem] Tidak ditemukan pesanan aktif milik akun Anda yang dapat dibatalkan."
	}

	if status != "CREATED" && status != "SEARCHING_DRIVER" {
		return &ActionRecord{
			Type:      "cancel_order",
			Status:    "rejected",
			TargetID:  orderID,
			OrderCode: orderCode,
			Message:   fmt.Sprintf("Pesanan %s berstatus %s sehingga tidak dapat dibatalkan otomatis", orderCode, status),
		}, fmt.Sprintf("[Sistem] Pesanan %s sudah berstatus %s dan tidak dapat dibatalkan otomatis oleh AI.", orderCode, status)
	}

	res, uErr := db.ExecContext(ctx, `
		UPDATE orders
		SET status = 'CANCELLED', cancel_reason = 'Dibatalkan melalui Asisten AI RideOn', updated_at = NOW()
		WHERE id = ? AND customer_id = ? AND status IN ('CREATED', 'SEARCHING_DRIVER')
	`, orderID, verifiedUserID)
	if uErr != nil {
		return &ActionRecord{
			Type:      "cancel_order",
			Status:    "failed",
			TargetID:  orderID,
			OrderCode: orderCode,
			Message:   uErr.Error(),
		}, ""
	}
	if affected, _ := res.RowsAffected(); affected == 0 {
		return &ActionRecord{
			Type:      "cancel_order",
			Status:    "rejected",
			TargetID:  orderID,
			OrderCode: orderCode,
			Message:   "Status pesanan sudah berubah sebelum pembatalan diproses",
		}, fmt.Sprintf("[Sistem] Pesanan %s sudah diproses lebih lanjut dan tidak dapat dibatalkan otomatis.", orderCode)
	}

	return &ActionRecord{
		Type:      "cancel_order",
		Status:    "executed",
		TargetID:  orderID,
		OrderCode: orderCode,
		Message:   fmt.Sprintf("Pesanan %s berhasil dibatalkan", orderCode),
	}, fmt.Sprintf("[Sistem] Pesanan %s (status sebelumnya: %s) telah berhasil dibatalkan.", orderCode, status)
}

func appendNote(base, note string) string {
	if strings.TrimSpace(base) == "" {
		return note
	}
	return base + "\n\n" + note
}

func newUUIDv4() string {
	var b [16]byte
	_, _ = rand.Read(b[:])
	b[6] = (b[6] & 0x0f) | 0x40
	b[8] = (b[8] & 0x3f) | 0x80
	return fmt.Sprintf("%s-%s-%s-%s-%s",
		hex.EncodeToString(b[0:4]),
		hex.EncodeToString(b[4:6]),
		hex.EncodeToString(b[6:8]),
		hex.EncodeToString(b[8:10]),
		hex.EncodeToString(b[10:16]),
	)
}
