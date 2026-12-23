package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"regexp"
	"time"

	"github.com/go-sql-driver/mysql"
	"rideon-api/internal/auth"
)

func ensureCustomerPushSchema(db *sql.DB) error {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	// Keep revoked rows as fences; deleting them would admit delayed registrations.
	_, err := db.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS customer_push_devices (
		device_hash BINARY(32) PRIMARY KEY,
		revision BIGINT NOT NULL DEFAULT 0,
		token VARBINARY(1024) NULL,
		owner_id VARCHAR(36) NULL,
		session_hash BINARY(32) NULL,
		session_version BIGINT NULL,
		session_expires_at BIGINT NULL,
		UNIQUE KEY uq_customer_push_token (token),
		KEY idx_customer_push_owner (owner_id)
	) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`)
	return err
}

type customerPushRequest struct {
	DeviceKey string `json:"device_key"`
	Revision  int64  `json:"revision"`
	Token     string `json:"token"`
}

var (
	pushDeviceKeyPattern = regexp.MustCompile(`^[0-9a-f]{64}$`)
	pushTokenPattern     = regexp.MustCompile(`^[!-~]+$`)
	pushOrderIDPattern   = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)
)

func readCustomerPushRequest(w http.ResponseWriter, r *http.Request) (customerPushRequest, [32]byte, bool) {
	var body customerPushRequest
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF || !pushDeviceKeyPattern.MatchString(body.DeviceKey) {
		authError(w, http.StatusBadRequest, "Registrasi perangkat tidak valid")
		return customerPushRequest{}, [32]byte{}, false
	}
	raw, _ := hex.DecodeString(body.DeviceKey)
	return body, sha256.Sum256(raw), true
}

func pushUnavailable(w http.ResponseWriter) {
	authError(w, http.StatusServiceUnavailable, "Registrasi perangkat belum tersedia")
}

func (s *Server) handleCustomerPushDevice(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost && r.Method != http.MethodPut {
		w.Header().Set("Allow", "POST, PUT")
		authError(w, http.StatusMethodNotAllowed, "Method not allowed")
		return
	}
	bearer, err := requestBearer(r)
	if err != nil {
		authError(w, http.StatusUnauthorized, "Sesi tidak valid")
		return
	}
	claims, err := auth.VerifyJWT(bearer, s.jwtSecret)
	if err != nil || claims.Status != "ACTIVE" {
		authError(w, http.StatusUnauthorized, "Sesi tidak valid")
		return
	}
	if claims.Role != "CUSTOMER" {
		authError(w, http.StatusForbidden, "Hanya untuk customer")
		return
	}
	body, device, ok := readCustomerPushRequest(w, r)
	if !ok {
		return
	}
	provision := r.Method == http.MethodPost
	if provision && (body.Revision != 0 || body.Token != "") ||
		!provision && (body.Revision < 1 || len(body.Token) > 1024 || !pushTokenPattern.MatchString(body.Token)) {
		authError(w, http.StatusBadRequest, "Registrasi perangkat tidak valid")
		return
	}
	if s.db == nil {
		pushUnavailable(w)
		return
	}
	ctx := r.Context()
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		pushUnavailable(w)
		return
	}
	defer tx.Rollback()
	var version int64
	err = tx.QueryRowContext(ctx, `SELECT session_version FROM users WHERE id=? AND role='CUSTOMER' AND status='ACTIVE' FOR UPDATE`, claims.UserID).Scan(&version)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		pushUnavailable(w)
		return
	}
	if err != nil || version != claims.SessionVersion || time.Now().Unix() >= claims.Exp {
		authError(w, http.StatusUnauthorized, "Sesi tidak valid")
		return
	}
	if provision {
		_, err = tx.ExecContext(ctx, `INSERT INTO customer_push_devices(device_hash) VALUES (?) ON DUPLICATE KEY UPDATE device_hash=device_hash`, device[:])
	} else {
		session := sha256.Sum256([]byte(bearer))
		var revision int64
		var token, sessionHash []byte
		err = tx.QueryRowContext(ctx, `SELECT revision,token,session_hash FROM customer_push_devices WHERE device_hash=? FOR UPDATE`, device[:]).Scan(&revision, &token, &sessionHash)
		if errors.Is(err, sql.ErrNoRows) {
			authError(w, http.StatusNotFound, "Perangkat belum disiapkan")
			return
		}
		if err != nil {
			pushUnavailable(w)
			return
		}
		if body.Revision < revision || (body.Revision == revision &&
			(!bytes.Equal(sessionHash, session[:]) || string(token) != body.Token)) {
			authError(w, http.StatusConflict, "Registrasi perangkat sudah berubah")
			return
		}
		if body.Revision > revision {
			_, err = tx.ExecContext(ctx, `UPDATE customer_push_devices SET revision=?,token=?,owner_id=?,session_hash=?,session_version=?,session_expires_at=? WHERE device_hash=?`,
				body.Revision, []byte(body.Token), claims.UserID, session[:], claims.SessionVersion, claims.Exp, device[:])
		}
	}
	var dbErr *mysql.MySQLError
	if errors.As(err, &dbErr) && dbErr.Number == 1062 {
		// A different installation cannot take over a token. The same installation
		// can replace its account or token by advancing its revision.
		authError(w, http.StatusConflict, "Token sudah terikat ke perangkat lain")
		return
	}
	if err != nil || tx.Commit() != nil {
		pushUnavailable(w)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) handleCustomerPushRevoke(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		w.Header().Set("Allow", "POST")
		authError(w, http.StatusMethodNotAllowed, "Method not allowed")
		return
	}
	body, device, ok := readCustomerPushRequest(w, r)
	if !ok {
		return
	}
	if body.Revision < 1 || body.Token != "" {
		authError(w, http.StatusBadRequest, "Pemutusan perangkat tidak valid")
		return
	}
	// The random installation key allows cleanup after local logout, without a JWT.
	// Only authenticated provisioning can create rows; an unknown key is a no-op.
	if s.db == nil {
		pushUnavailable(w)
		return
	}
	_, err := s.db.ExecContext(r.Context(), `UPDATE customer_push_devices
		SET revision=?,token=NULL,owner_id=NULL,session_hash=NULL,session_version=NULL,session_expires_at=NULL
		WHERE device_hash=? AND revision<?`, body.Revision, device[:], body.Revision)
	if err != nil {
		pushUnavailable(w)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

const customerOrderPushFrom = ` FROM orders o
	JOIN users u ON u.id=o.customer_id AND u.role='CUSTOMER' AND u.status='ACTIVE'
	JOIN customer_push_devices d ON d.owner_id=u.id AND d.session_version=u.session_version
	WHERE o.id=? AND d.token IS NOT NULL AND d.session_expires_at>UNIX_TIMESTAMP()`

func (s *Server) customerOrderPushTokens(ctx context.Context, orderID string) ([]string, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT d.token`+customerOrderPushFrom, orderID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var tokens []string
	for rows.Next() {
		var token string
		if err := rows.Scan(&token); err != nil {
			return nil, err
		}
		tokens = append(tokens, token)
	}
	return tokens, rows.Err()
}

func customerOrderPushEnvelope(orderID string) (title, body string, data map[string]string) {
	if !pushOrderIDPattern.MatchString(orderID) {
		return "", "", nil
	}
	return "RideOn", "Buka RideOn untuk melihat pembaruan.", map[string]string{"type": "order_update", "order_id": orderID}
}

// notifyCustomerOrderPushAsync is for committed, customer-visible order transitions only.
// No private content goes to Firebase or the OS. The app resolves the opaque route over REST.
func (s *Server) notifyCustomerOrderPushAsync(orderID string) {
	if s.db == nil || s.firebase == nil || !s.firebase.IsEnabled() {
		return
	}
	title, body, data := customerOrderPushEnvelope(orderID)
	if data == nil {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		tokens, err := s.customerOrderPushTokens(ctx, orderID)
		if err != nil {
			return
		}
		for _, token := range tokens {
			// Recheck after earlier sends: the installation may have changed owners.
			var current bool
			if s.db.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1`+customerOrderPushFrom+` AND d.token=?)`, orderID, []byte(token)).Scan(&current) == nil && current {
				_ = s.firebase.SendFCM(ctx, token, title, body, data)
			}
		}
	}()
}
