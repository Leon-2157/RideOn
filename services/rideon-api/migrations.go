package main

import (
	"context"
	"database/sql"
	"log"
	"strings"
	"time"
)

func ensureSchemaMigrations(db *sql.DB) {
	if db == nil {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	alterStmts := []string{
		`ALTER TABLE pricing_rules ADD COLUMN base_distance_km DECIMAL(5,2) NOT NULL DEFAULT 2.00 AFTER base_fare`,
		`ALTER TABLE pricing_rules ADD COLUMN extra_stop_fee BIGINT NOT NULL DEFAULT 0 AFTER min_fare`,
		`ALTER TABLE orders ADD COLUMN app_service_fee BIGINT NOT NULL DEFAULT 0 AFTER delivery_fee`,
		`ALTER TABLE orders ADD COLUMN extra_stops INT NOT NULL DEFAULT 0 AFTER duration_min`,
		`ALTER TABLE registrations MODIFY COLUMN applicant_role ENUM('CUSTOMER', 'DRIVER', 'STORE') NOT NULL`,
		`CREATE TABLE IF NOT EXISTS user_addresses (
			id VARCHAR(36) NOT NULL,
			user_id VARCHAR(36) NOT NULL,
			label VARCHAR(64) NOT NULL DEFAULT 'Rumah',
			address TEXT NOT NULL,
			note VARCHAR(255) DEFAULT NULL,
			lat DECIMAL(10,7) NOT NULL DEFAULT 0,
			lng DECIMAL(10,7) NOT NULL DEFAULT 0,
			is_primary TINYINT(1) NOT NULL DEFAULT 0,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_user_addresses_user (user_id, is_primary),
			CONSTRAINT fk_user_addresses_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS order_messages (
			id VARCHAR(36) NOT NULL,
			order_id VARCHAR(36) NOT NULL,
			sender_user_id VARCHAR(36) NOT NULL,
			sender_role ENUM('CUSTOMER', 'DRIVER', 'STORE', 'ADMIN') NOT NULL DEFAULT 'CUSTOMER',
			sender_name VARCHAR(191) NOT NULL DEFAULT '',
			message_text TEXT NOT NULL,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_order_messages_order_created (order_id, created_at),
			CONSTRAINT fk_order_messages_order FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE,
			CONSTRAINT fk_order_messages_sender FOREIGN KEY (sender_user_id) REFERENCES users (id) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS tourism_destinations (
			id VARCHAR(36) NOT NULL,
			title VARCHAR(191) NOT NULL,
			subtitle VARCHAR(191) DEFAULT NULL,
			location_label VARCHAR(191) DEFAULT NULL,
			description TEXT DEFAULT NULL,
			image_url VARCHAR(512) DEFAULT NULL,
			lat DECIMAL(10,7) NOT NULL DEFAULT 0,
			lng DECIMAL(10,7) NOT NULL DEFAULT 0,
			is_bestseller TINYINT(1) NOT NULL DEFAULT 1,
			sort_order INT NOT NULL DEFAULT 0,
			is_active TINYINT(1) NOT NULL DEFAULT 1,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_tourism_active_sort (is_active, sort_order)
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`ALTER TABLE store_menus ADD COLUMN customization_json TEXT DEFAULT NULL AFTER photo_url`,
		`ALTER TABLE promotions ADD COLUMN service_type VARCHAR(32) NOT NULL DEFAULT 'ALL' AFTER description`,
		`ALTER TABLE promotions ADD COLUMN store_id VARCHAR(36) DEFAULT NULL AFTER service_type`,
		`ALTER TABLE promotions ADD COLUMN banner_url VARCHAR(512) DEFAULT NULL AFTER store_id`,
	}

	for _, stmt := range alterStmts {
		if _, err := db.ExecContext(ctx, stmt); err != nil {
			msg := strings.ToLower(err.Error())
			if !strings.Contains(msg, "duplicate column") && !strings.Contains(msg, "1060") {
				log.Printf("[RIDEON-API] schema migration warning: %v", err)
			}
		}
	}

	// Upgrade legacy default seeder rows only when still untouched (platform_fee_fixed = 0),
	// so any custom rates saved via Web Admin remain intact.
	legacyUpgrades := []struct {
		serviceName                                           string
		oldBaseFare                                           int64
		baseFare, perKm, minFare, extraStopFee, appFee int64
	}{
		{serviceName: "RIDE_MOTOR", oldBaseFare: 5000, baseFare: 8000, perKm: 2500, minFare: 8000, extraStopFee: 0, appFee: 2000},
		{serviceName: "RIDE_MOBIL", oldBaseFare: 12000, baseFare: 15000, perKm: 4000, minFare: 15000, extraStopFee: 0, appFee: 3000},
		{serviceName: "FLEX_FOOD", oldBaseFare: 5000, baseFare: 6000, perKm: 2000, minFare: 6000, extraStopFee: 0, appFee: 2000},
		{serviceName: "FLEX_SEND", oldBaseFare: 6000, baseFare: 8000, perKm: 2500, minFare: 8000, extraStopFee: 3000, appFee: 2000},
	}
	for _, u := range legacyUpgrades {
		_, _ = db.ExecContext(ctx, `
			UPDATE pricing_rules
			SET base_fare = ?, base_distance_km = 2.00, per_km_fare = ?, min_fare = ?, extra_stop_fee = ?, platform_fee_fixed = ?
			WHERE service_type = ? AND base_fare = ? AND platform_fee_fixed = 0
		`, u.baseFare, u.perKm, u.minFare, u.extraStopFee, u.appFee, u.serviceName, u.oldBaseFare)
	}
}
