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

// ExplicitAction allows clients or internal callers to invoke an allowed safe action explicitly.
type ExplicitAction struct {
	Type    string `json:"type"`
	OrderID string `json:"order_id"`
	Subject string `json:"subject"`
	Body    string `json:"body"`
}

// ExecutedAction reports the outcome of a safe action requested by the AI or caller.
type ExecutedAction struct {
	Type     string `json:"type"`
	Status   string `json:"status"`
	TargetID string `json:"target_id,omitempty"`
	Detail   string `json:"detail"`
}

var actionDirectiveRe = regexp.MustCompile(`(?is)\[ACTION:([^\]]+)\]`)

// ExecuteSafeActions parses optional [ACTION:...] directives from aiReply (or explicit reqAction),
// executes only whitelisted non-financial actions against MySQL, and strips directive tags from reply.
func ExecuteSafeActions(
	ctx context.Context,
	db *sql.DB,
	userID string,
	appRole string,
	userMessage string,
	aiReply string,
	reqAction *ExplicitAction,
) (string, []ExecutedAction) {
	var parsed []*ExplicitAction
	cleaned := actionDirectiveRe.ReplaceAllStringFunc(aiReply, func(match string) string {
		sub := actionDirectiveRe.FindStringSubmatch(match)
		if len(sub) == 2 {
			if act := parseDirective(sub[1], userMessage); act != nil {
				parsed = append(parsed, act)
			}
		}
		return ""
	})
	cleaned = strings.TrimSpace(cleaned)

	if reqAction != nil && strings.TrimSpace(reqAction.Type) != "" {
		parsed = append(parsed, reqAction)
	}

	if len(parsed) == 0 {
		return cleaned, nil
	}

	var results []ExecutedAction
	for _, act := range parsed {
		kind := strings.ToLower(strings.TrimSpace(act.Type))
		switch kind {
		case "cancel_order":
			results = append(results, cancelEarlyOrder(ctx, db, userID, act.OrderID))
		case "create_ticket":
			results = append(results, createSupportTicket(ctx, db, userID, appRole, act.OrderID, act.Subject, firstNonEmpty(act.Body, userMessage)))
		default:
			results = append(results, ExecutedAction{
				Type:   kind,
				Status: "rejected",
				Detail: "Aksi tidak diizinkan oleh Safe Action Boundary",
			})
		}
	}
	return cleaned, results
}

func parseDirective(raw, fallbackBody string) *ExplicitAction {
	parts := strings.Split(raw, "|")
	if len(parts) == 0 {
		return nil
	}
	cmd := strings.ToUpper(strings.TrimSpace(parts[0]))
	act := &ExplicitAction{Body: fallbackBody}
	for _, part := range parts[1:] {
		k, v, ok := strings.Cut(part, "=")
		if !ok {
			continue
		}
		key := strings.ToLower(strings.TrimSpace(k))
		val := strings.TrimSpace(v)
		switch key {
		case "order", "order_id", "code":
			act.OrderID = val
		case "subject", "title":
			act.Subject = val
		case "body", "desc", "reason":
			act.Body = val
		}
	}
	switch cmd {
	case "CANCEL_ORDER":
		act.Type = "cancel_order"
	case "CREATE_TICKET":
		act.Type = "create_ticket"
	default:
		act.Type = strings.ToLower(cmd)
	}
	return act
}

func cancelEarlyOrder(ctx context.Context, db *sql.DB, userID, orderRef string) ExecutedAction {
	userID = strings.TrimSpace(userID)
	orderRef = strings.TrimSpace(orderRef)
	if db == nil || userID == "" || orderRef == "" {
		return ExecutedAction{
			Type:   "cancel_order",
			Status: "rejected",
			Detail: "user_id dan order_id wajib valid untuk pembatalan pesanan",
		}
	}

	var id, code, curStatus string
	err := db.QueryRowContext(ctx, `
		SELECT id, order_code, status
		FROM orders
		WHERE (id = ? OR order_code = ?) AND customer_id = ?
		LIMIT 1
	`, orderRef, orderRef, userID).Scan(&id, &code, &curStatus)
	if err != nil {
		return ExecutedAction{
			Type:   "cancel_order",
			Status: "rejected",
			Detail: "Pesanan tidak ditemukan atau bukan milik akun ini",
		}
	}

	// Only pre-dispatch / unpaid states may be cancelled automatically via AI chat.
	if curStatus != "CREATED" && curStatus != "SEARCHING_DRIVER" {
		return ExecutedAction{
			Type:     "cancel_order",
			Status:   "rejected",
			TargetID: id,
			Detail:   fmt.Sprintf("Pesanan %s berstatus %s sehingga tidak dapat dibatalkan otomatis via AI", code, curStatus),
		}
	}

	res, err := db.ExecContext(ctx, `
		UPDATE orders
		SET status = 'CANCELLED', cancel_reason = 'Dibatalkan melalui Asisten CS AI'
		WHERE id = ? AND customer_id = ? AND status IN ('CREATED', 'SEARCHING_DRIVER')
	`, id, userID)
	if err != nil {
		return ExecutedAction{
			Type:     "cancel_order",
			Status:   "error",
			TargetID: id,
			Detail:   err.Error(),
		}
	}
	aff, _ := res.RowsAffected()
	if aff == 0 {
		return ExecutedAction{
			Type:     "cancel_order",
			Status:   "rejected",
			TargetID: id,
			Detail:   "Status pesanan berubah sebelum dibatalkan",
		}
	}
	return ExecutedAction{
		Type:     "cancel_order",
		Status:   "executed",
		TargetID: id,
		Detail:   fmt.Sprintf("Pesanan %s berhasil dibatalkan", code),
	}
}

func createSupportTicket(ctx context.Context, db *sql.DB, userID, appRole, orderRef, subject, body string) ExecutedAction {
	userID = strings.TrimSpace(userID)
	if db == nil || userID == "" {
		return ExecutedAction{
			Type:   "create_ticket",
			Status: "rejected",
			Detail: "user_id diperlukan untuk membuat tiket bantuan",
		}
	}

	subject = strings.TrimSpace(subject)
	if subject == "" {
		subject = fmt.Sprintf("Eskalasi CS AI (%s)", strings.ToUpper(strings.TrimSpace(appRole)))
	}
	body = strings.TrimSpace(body)
	if body == "" {
		body = subject
	}

	contact := "user@rideons.app"
	_ = db.QueryRowContext(ctx, `
		SELECT COALESCE(NULLIF(email, ''), NULLIF(phone, ''), 'user@rideons.app')
		FROM users WHERE id = ? LIMIT 1
	`, userID).Scan(&contact)

	channel := "IN_APP"
	if strings.EqualFold(strings.TrimSpace(appRole), "WHATSAPP") {
		channel = "WHATSAPP"
	}

	var resolvedOrderID any
	if ref := strings.TrimSpace(orderRef); ref != "" {
		var oid string
		if db.QueryRowContext(ctx, `SELECT id FROM orders WHERE id = ? OR order_code = ? LIMIT 1`, ref, ref).Scan(&oid) == nil {
			resolvedOrderID = oid
		}
	}

	ticketID := newUUIDv4()
	_, err := db.ExecContext(ctx, `
		INSERT INTO support_tickets (id, user_id, order_id, channel, sender_contact, subject, body, status)
		VALUES (?, ?, ?, ?, ?, ?, ?, 'OPEN')
	`, ticketID, userID, resolvedOrderID, channel, contact, subject, body)
	if err != nil {
		return ExecutedAction{
			Type:   "create_ticket",
			Status: "error",
			Detail: err.Error(),
		}
	}
	return ExecutedAction{
		Type:     "create_ticket",
		Status:   "executed",
		TargetID: ticketID,
		Detail:   subject,
	}
}

func firstNonEmpty(a, b string) string {
	if strings.TrimSpace(a) != "" {
		return strings.TrimSpace(a)
	}
	return strings.TrimSpace(b)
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

