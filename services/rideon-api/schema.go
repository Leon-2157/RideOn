package main

import (
	"context"
	"database/sql"
	"log"
	"strings"
	"time"
)

// ensureRideOnSchema performs idempotent, backward-compatible runtime migrations
// for existing MySQL volumes so new columns, enums, and tables exist at startup.
func ensureRideOnSchema(db *sql.DB) {
	if db == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	// 1. Add pricing_rules.base_distance_km and pricing_rules.extra_stop_fee if missing.
	addedPricingCols := false
	if !columnExists(ctx, db, "pricing_rules", "base_distance_km") {
		if _, err := db.ExecContext(ctx, `
			ALTER TABLE pricing_rules
			ADD COLUMN base_distance_km DECIMAL(5,2) NOT NULL DEFAULT 2.00 AFTER base_fare
		`); err != nil {
			log.Printf("[SCHEMA] warning adding pricing_rules.base_distance_km: %v", err)
		} else {
			addedPricingCols = true
		}
	}
	if !columnExists(ctx, db, "pricing_rules", "extra_stop_fee") {
		if _, err := db.ExecContext(ctx, `
			ALTER TABLE pricing_rules
			ADD COLUMN extra_stop_fee BIGINT NOT NULL DEFAULT 0 AFTER min_fare
		`); err != nil {
			log.Printf("[SCHEMA] warning adding pricing_rules.extra_stop_fee: %v", err)
		} else {
			addedPricingCols = true
		}
	}

	// Sync Blueprint 8.5 default pricing_rules if columns were just added or legacy zero-fee defaults are still present.
	if addedPricingCols {
		syncBlueprintPricingDefaults(ctx, db)
	}

	// 2. Extend registrations.applicant_role ENUM to include 'CUSTOMER'.
	var colType string
	_ = db.QueryRowContext(ctx, `
		SELECT COLUMN_TYPE FROM INFORMATION_SCHEMA.COLUMNS
		WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'registrations' AND COLUMN_NAME = 'applicant_role'
		LIMIT 1
	`).Scan(&colType)
	if colType != "" && !strings.Contains(strings.ToUpper(colType), "'CUSTOMER'") {
		if _, err := db.ExecContext(ctx, `
			ALTER TABLE registrations
			MODIFY COLUMN applicant_role ENUM('CUSTOMER', 'DRIVER', 'STORE') NOT NULL
		`); err != nil {
			log.Printf("[SCHEMA] warning altering registrations.applicant_role: %v", err)
		}
	}

	// 3. Create user_addresses table for saved customer addresses (replacing Firestore savedAddress).
	if _, err := db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS user_addresses (
			id VARCHAR(36) NOT NULL,
			user_id VARCHAR(36) NOT NULL,
			label VARCHAR(64) NOT NULL DEFAULT 'Rumah',
			address TEXT NOT NULL,
			lat DECIMAL(10,7) NOT NULL,
			lng DECIMAL(10,7) NOT NULL,
			note VARCHAR(255) DEFAULT NULL,
			is_primary TINYINT(1) NOT NULL DEFAULT 0,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_user_addresses_user (user_id, is_primary),
			CONSTRAINT fk_user_addresses_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
	`); err != nil {
		log.Printf("[SCHEMA] warning creating user_addresses: %v", err)
	}

	// 4. Create order_messages table for Customer <-> Driver/Store chat persistence & RTDB bridge.
	if _, err := db.ExecContext(ctx, `
		CREATE TABLE IF NOT EXISTS order_messages (
			id VARCHAR(36) NOT NULL,
			order_id VARCHAR(36) NOT NULL,
			sender_user_id VARCHAR(36) NOT NULL,
			sender_role ENUM('CUSTOMER', 'DRIVER', 'STORE', 'ADMIN') NOT NULL DEFAULT 'CUSTOMER',
			sender_name VARCHAR(191) NOT NULL,
			message_text TEXT NOT NULL,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_order_messages_order_created (order_id, created_at),
			CONSTRAINT fk_order_messages_order FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
			CONSTRAINT fk_order_messages_sender FOREIGN KEY (sender_user_id) REFERENCES users (id) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
	`); err != nil {
		log.Printf("[SCHEMA] warning creating order_messages: %v", err)
	}
}

func columnExists(ctx context.Context, db *sql.DB, tableName, colName string) bool {
	var cnt int
	err := db.QueryRowContext(ctx, `
		SELECT COUNT(*) FROM INFORMATION_SCHEMA.COLUMNS
		WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = ? AND COLUMN_NAME = ?
	`, tableName, colName).Scan(&cnt)
	return err == nil && cnt > 0
}

func syncBlueprintPricingDefaults(ctx context.Context, db *sql.DB) {
	updates := []struct {
		serviceType string
		baseFare    int64
		perKmFare   int64
		minFare     int64
		extraStop   int64
		appFee      int64
	}{
		{"RIDE_MOTOR", 8000, 2500, 8000, 0, 2000},
		{"RIDE_MOBIL", 15000, 4000, 15000, 0, 3000},
		{"FLEX_FOOD", 6000, 2000, 6000, 0, 2000},
		{"FLEX_SEND", 8000, 2500, 8000, 3000, 2000},
	}
	for _, u := range updates {
		_, _ = db.ExecContext(ctx, `
			UPDATE pricing_rules
			SET base_fare = ?, base_distance_km = 2.00, per_km_fare = ?, min_fare = ?,
			    extra_stop_fee = ?, platform_fee_fixed = ?
			WHERE service_type = ? AND platform_fee_fixed = 0
		`, u.baseFare, u.perKmFare, u.minFare, u.extraStop, u.appFee, u.serviceType)
	}
}
