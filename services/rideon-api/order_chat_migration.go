package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	"github.com/go-sql-driver/mysql"
)

func ensureOrderChatSchema(db *sql.DB) error {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	if _, err := db.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS order_messages (
		id VARCHAR(36) NOT NULL,
		order_id VARCHAR(36) NOT NULL,
		sender_id VARCHAR(36) NOT NULL,
		sender_role VARCHAR(32) NOT NULL DEFAULT 'CUSTOMER',
		sender_name VARCHAR(191) NOT NULL DEFAULT '',
		message_text TEXT NOT NULL,
		created_at TIMESTAMP(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6),
		PRIMARY KEY (id),
		CONSTRAINT fk_order_messages_order FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
	) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`); err != nil {
		return err
	}

	if err := reconcileLegacyColumn(ctx, db, "order_messages", "sender_user_id", "sender_id"); err != nil {
		return err
	}

	// Legacy rows did not have an authenticated sender or recipient binding. Keep
	// their data but never infer an assignment from the order's present driver.
	for _, change := range []struct {
		ddl       string
		duplicate uint16
	}{
		{"ADD COLUMN chat_driver_id VARCHAR(36) NULL", 1060},
		{"ADD COLUMN client_message_id VARCHAR(96) CHARACTER SET ascii COLLATE ascii_bin NULL", 1060},
		{"ADD UNIQUE KEY uq_order_chat_client (order_id, sender_id, client_message_id)", 1061},
		{"ADD KEY idx_order_chat_thread (order_id, chat_driver_id, created_at, id)", 1061},
	} {
		if _, err := db.ExecContext(ctx, "ALTER TABLE order_messages "+change.ddl); err != nil {
			var e *mysql.MySQLError
			if !errors.As(err, &e) || e.Number != change.duplicate {
				return fmt.Errorf("order_messages %s: %w", change.ddl, err)
			}
		}
	}
	return nil
}
