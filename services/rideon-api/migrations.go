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
		`ALTER TABLE ratings ADD COLUMN public_food_review VARCHAR(300) DEFAULT NULL`,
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
		`ALTER TABLE order_messages ADD COLUMN is_read TINYINT(1) NOT NULL DEFAULT 0 AFTER message_text`,
		`ALTER TABLE order_messages ADD COLUMN read_at TIMESTAMP NULL DEFAULT NULL AFTER is_read`,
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
		`ALTER TABLE users MODIFY COLUMN role ENUM('CUSTOMER', 'DRIVER', 'STORE', 'ADMIN', 'OWNER') NOT NULL DEFAULT 'CUSTOMER'`,
		`ALTER TABLE wallet_transactions ADD COLUMN actor_user_id VARCHAR(36) DEFAULT NULL AFTER description`,
		`ALTER TABLE wallet_transactions ADD COLUMN approved_by VARCHAR(36) DEFAULT NULL AFTER actor_user_id`,
		`ALTER TABLE support_tickets ADD COLUMN driver_id VARCHAR(36) DEFAULT NULL AFTER order_id`,
		`ALTER TABLE support_tickets ADD COLUMN category ENUM('KETERLAMBATAN', 'BARANG_TIDAK_SESUAI', 'SELISIH_BIAYA', 'LAYANAN_KURIR', 'AKUN_APLIKASI', 'LAINNYA') NOT NULL DEFAULT 'LAINNYA' AFTER channel`,
		`CREATE TABLE IF NOT EXISTS driver_schedules (
			id VARCHAR(36) NOT NULL,
			driver_id VARCHAR(36) NOT NULL,
			day_of_week TINYINT NOT NULL,
			shift_name VARCHAR(64) NOT NULL DEFAULT 'Reguler',
			start_time VARCHAR(8) NOT NULL DEFAULT '08:00',
			end_time VARCHAR(8) NOT NULL DEFAULT '21:00',
			is_active TINYINT(1) NOT NULL DEFAULT 1,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			UNIQUE KEY uk_driver_schedules_driver_day (driver_id, day_of_week),
			CONSTRAINT fk_driver_schedules_driver FOREIGN KEY (driver_id) REFERENCES drivers (id) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS driver_attendance_logs (
			id VARCHAR(36) NOT NULL,
			driver_id VARCHAR(36) NOT NULL,
			attendance_date DATE NOT NULL,
			online_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			offline_at TIMESTAMP NULL DEFAULT NULL,
			duration_minutes INT NOT NULL DEFAULT 0,
			status ENUM('HADIR', 'TERLAMBAT', 'IZIN', 'ALPHA') NOT NULL DEFAULT 'HADIR',
			notes VARCHAR(255) DEFAULT NULL,
			recorded_by VARCHAR(36) DEFAULT NULL,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_driver_attendance_driver_date (driver_id, attendance_date),
			KEY idx_driver_attendance_date_status (attendance_date, status),
			CONSTRAINT fk_driver_attendance_driver FOREIGN KEY (driver_id) REFERENCES drivers (id) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`ALTER TABLE stores ADD COLUMN ktp_number VARCHAR(32) DEFAULT NULL AFTER user_id`,
		`ALTER TABLE stores ADD UNIQUE INDEX uk_stores_ktp_number (ktp_number)`,
		`CREATE TABLE IF NOT EXISTS audit_logs (
			id VARCHAR(36) NOT NULL,
			actor_user_id VARCHAR(36) DEFAULT NULL,
			actor_role VARCHAR(32) NOT NULL,
			actor_name VARCHAR(191) NOT NULL,
			action VARCHAR(64) NOT NULL,
			entity_type VARCHAR(64) NOT NULL,
			entity_id VARCHAR(64) NOT NULL,
			before_json TEXT DEFAULT NULL,
			after_json TEXT DEFAULT NULL,
			reason TEXT DEFAULT NULL,
			evidence_url VARCHAR(512) DEFAULT NULL,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_audit_logs_entity (entity_type, entity_id),
			KEY idx_audit_logs_actor_created (actor_user_id, created_at)
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`ALTER TABLE users DROP INDEX uk_users_email`,
		`ALTER TABLE users DROP INDEX uk_users_phone`,
		`ALTER TABLE users DROP INDEX uk_users_google_uid`,
		`ALTER TABLE users DROP INDEX uk_users_firebase_uid`,
		`ALTER TABLE users ADD UNIQUE KEY uk_users_email_role (email, role)`,
		`ALTER TABLE users ADD UNIQUE KEY uk_users_phone_role (phone, role)`,
		`ALTER TABLE users ADD UNIQUE KEY uk_users_google_uid_role (google_uid, role)`,
		`ALTER TABLE users ADD UNIQUE KEY uk_users_firebase_uid_role (firebase_uid, role)`,
		`ALTER TABLE orders ADD COLUMN idempotency_key VARCHAR(128) DEFAULT NULL AFTER order_code`,
		`ALTER TABLE orders ADD UNIQUE KEY uk_orders_idempotency_key (idempotency_key)`,
		`ALTER TABLE order_items ADD COLUMN store_id VARCHAR(36) DEFAULT NULL AFTER menu_id`,
		`ALTER TABLE order_items ADD INDEX idx_order_items_store_id (store_id)`,
		`CREATE TABLE IF NOT EXISTS order_store_stops (
			id VARCHAR(36) NOT NULL,
			order_id VARCHAR(36) NOT NULL,
			store_id VARCHAR(36) NOT NULL,
			stop_order INT NOT NULL DEFAULT 1,
			store_name VARCHAR(191) NOT NULL DEFAULT '',
			address VARCHAR(512) NOT NULL DEFAULT '',
			lat DECIMAL(10,7) NOT NULL DEFAULT 0,
			lng DECIMAL(10,7) NOT NULL DEFAULT 0,
			subtotal BIGINT NOT NULL DEFAULT 0,
			commission BIGINT NOT NULL DEFAULT 0,
			net_earning BIGINT NOT NULL DEFAULT 0,
			status VARCHAR(32) NOT NULL DEFAULT 'WAITING_CONFIRM',
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			UNIQUE KEY uk_order_store_stops (order_id, store_id),
			KEY idx_order_store_stops_store (store_id, status),
			CONSTRAINT fk_order_store_stops_order FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`CREATE TABLE IF NOT EXISTS tourism_reviews (
			id VARCHAR(36) NOT NULL,
			place_id VARCHAR(191) NOT NULL,
			user_id VARCHAR(36) NOT NULL,
			user_name VARCHAR(191) NOT NULL DEFAULT 'Pengunjung RideOn',
			rating TINYINT NOT NULL DEFAULT 5,
			comment TEXT DEFAULT NULL,
			photo_url VARCHAR(512) DEFAULT NULL,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_tourism_reviews_place (place_id, created_at)
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`,
		`ALTER TABLE orders ADD COLUMN searching_started_at TIMESTAMP NULL DEFAULT NULL AFTER offer_expires_at`,
		`ALTER TABLE orders ADD COLUMN last_broadcast_at TIMESTAMP NULL DEFAULT NULL AFTER searching_started_at`,
		`ALTER TABLE orders ADD COLUMN re_broadcast_count INT NOT NULL DEFAULT 0 AFTER last_broadcast_at`,
		`ALTER TABLE drivers ADD COLUMN location_updated_at TIMESTAMP NULL DEFAULT NULL AFTER last_lng`,
		`ALTER TABLE drivers ADD COLUMN vehicle_model VARCHAR(100) DEFAULT NULL AFTER vehicle_brand`,
		`ALTER TABLE drivers ADD COLUMN vehicle_color VARCHAR(50) DEFAULT NULL AFTER vehicle_plate`,
		`ALTER TABLE drivers ADD COLUMN vehicle_year VARCHAR(10) DEFAULT NULL AFTER vehicle_color`,
		`ALTER TABLE drivers ADD COLUMN vehicle_photo_url VARCHAR(512) DEFAULT NULL AFTER vehicle_year`,
		`ALTER TABLE qris_transactions MODIFY COLUMN purpose ENUM('ORDER_PAYMENT', 'DRIVER_TOPUP', 'STORE_TOPUP', 'CUSTOMER_TOPUP') NOT NULL`,
	}

	for _, stmt := range alterStmts {
		if _, err := db.ExecContext(ctx, stmt); err != nil {
			msg := strings.ToLower(err.Error())
			if !strings.Contains(msg, "duplicate column") && !strings.Contains(msg, "duplicate key name") && !strings.Contains(msg, "can't drop") && !strings.Contains(msg, "1060") && !strings.Contains(msg, "1061") && !strings.Contains(msg, "1091") {
				log.Printf("[RIDEON-API] schema migration warning: %v", err)
			}
		}
	}

	// Backfill searching_started_at for existing SEARCHING_DRIVER orders so timeout and radar listing stay accurate.
	_, _ = db.ExecContext(ctx, `
		UPDATE orders
		SET searching_started_at = COALESCE(offer_expires_at, updated_at, created_at)
		WHERE status = 'SEARCHING_DRIVER' AND searching_started_at IS NULL
	`)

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
