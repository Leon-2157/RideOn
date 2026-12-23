package main

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/go-sql-driver/mysql"
)

func ensurePublicMediaSchema(db *sql.DB) error {
	if db == nil {
		return errors.New("public media migration requires a database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()

	// Keep the UUID relationships unchanged. Identity rows are not reused on deletion.
	for _, table := range []string{"store_media_codes", "menu_media_codes"} {
		_, err := db.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS `+table+` (
			code BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
			entity_id VARCHAR(36) NOT NULL UNIQUE,
			slug VARCHAR(80) NOT NULL
		) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`)
		if err != nil {
			return fmt.Errorf("create %s: %w", table, err)
		}
	}
	if _, err := db.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS store_menu_images (
		id VARCHAR(36) NOT NULL PRIMARY KEY,
		menu_id VARCHAR(36) NOT NULL,
		image_url VARCHAR(512) NOT NULL,
		sort_order TINYINT UNSIGNED NOT NULL,
		UNIQUE KEY uq_store_menu_image_order (menu_id, sort_order),
		CONSTRAINT fk_store_menu_images_menu FOREIGN KEY (menu_id) REFERENCES store_menus (id) ON DELETE CASCADE
	) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci`); err != nil {
		return fmt.Errorf("create store_menu_images: %w", err)
	}
	for _, kind := range []mediaEntity{mediaStore, mediaMenu} {
		if err := seedMediaIdentity(ctx, db, kind, ""); err != nil {
			return fmt.Errorf("backfill %s: %w", kind.codesTable(), err)
		}
	}
	// A cleared gallery has a NULL photo_url, so re-running never restores deleted images.
	if _, err := db.ExecContext(ctx, `INSERT INTO store_menu_images (id, menu_id, image_url, sort_order)
		SELECT UUID(), m.id, m.photo_url, 0 FROM store_menus m
		WHERE TRIM(COALESCE(m.photo_url, '')) <> ''
		AND NOT EXISTS (SELECT 1 FROM store_menu_images i WHERE i.menu_id = m.id)
		ON DUPLICATE KEY UPDATE store_menu_images.id = store_menu_images.id`); err != nil {
		return fmt.Errorf("backfill menu galleries: %w", err)
	}
	return nil
}

func ensureSchemaMigrations(db *sql.DB) error {
	if db == nil {
		return errors.New("schema migration requires a database")
	}
	if err := ensureOrderChatSchema(db); err != nil {
		return fmt.Errorf("chat: %w", err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()

	alterStmts := []string{
		`ALTER TABLE pricing_rules ADD COLUMN base_distance_km DECIMAL(5,2) NOT NULL DEFAULT 2.00 AFTER base_fare`,
		`ALTER TABLE pricing_rules ADD COLUMN extra_stop_fee BIGINT NOT NULL DEFAULT 0 AFTER min_fare`,
		`ALTER TABLE orders ADD COLUMN app_service_fee BIGINT NOT NULL DEFAULT 0 AFTER delivery_fee`,
		`ALTER TABLE orders ADD COLUMN extra_stops INT NOT NULL DEFAULT 0 AFTER duration_min`,

		`CREATE TABLE IF NOT EXISTS user_addresses (
			id VARCHAR(36) NOT NULL,
			user_id VARCHAR(36) NOT NULL,
			label VARCHAR(64) NOT NULL DEFAULT 'Rumah',
			address TEXT NOT NULL,
			note VARCHAR(255) DEFAULT NULL,
			lat DECIMAL(10,7) NOT NULL DEFAULT 0,
			lng DECIMAL(10,7) NOT NULL DEFAULT 0,
			is_default TINYINT(1) NOT NULL DEFAULT 0,
			created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
			updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
			PRIMARY KEY (id),
			KEY idx_user_addresses_user_default (user_id, is_default),
			CONSTRAINT fk_user_addresses_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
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
	}

	var roleType string
	if err := db.QueryRowContext(ctx, `SELECT COLUMN_TYPE FROM information_schema.columns
		WHERE table_schema=DATABASE() AND table_name='registrations' AND column_name='applicant_role'`).Scan(&roleType); err != nil {
		return fmt.Errorf("registration role: %w", err)
	}
	switch roleType {
	case "enum('DRIVER','STORE')":
		alterStmts = append(alterStmts, `ALTER TABLE registrations MODIFY COLUMN applicant_role ENUM('CUSTOMER','DRIVER','STORE') NOT NULL`)
	case "enum('CUSTOMER','DRIVER','STORE')":
	default:
		return errors.New("review unknown registration role schema before migration")
	}
	for i, stmt := range alterStmts {
		if _, err := db.ExecContext(ctx, stmt); err != nil {
			var sqlErr *mysql.MySQLError
			if !strings.Contains(stmt, " ADD COLUMN ") || !errors.As(err, &sqlErr) || sqlErr.Number != 1060 {
				return fmt.Errorf("schema step %d: %w", i+1, err)
			}
		}
	}
	// Do not rewrite existing fares: a base fare and zero fee do not identify an untouched seed.
	return reconcileLegacyColumn(ctx, db, "user_addresses", "is_primary", "is_default")
}

// Legacy OTP rows lack owner and purpose binding and cannot authorize account changes.
func ensureAuthSchema(db *sql.DB) error {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	for _, column := range []string{
		"email_verified BOOLEAN NOT NULL DEFAULT FALSE",
		"phone_verified BOOLEAN NOT NULL DEFAULT FALSE",
		"terms_version VARCHAR(32) DEFAULT NULL",
		"privacy_version VARCHAR(32) DEFAULT NULL",
		"session_version BIGINT NOT NULL DEFAULT 0",
	} {
		name, _, _ := strings.Cut(column, " ")
		var exists bool
		if err := db.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name='users' AND column_name=?)`, name).Scan(&exists); err != nil {
			return err
		}
		if !exists {
			if _, err := db.ExecContext(ctx, "ALTER TABLE users ADD COLUMN "+column); err != nil {
				return err
			}
		}
	}
	_, err := db.ExecContext(ctx, `CREATE TABLE IF NOT EXISTS auth_challenges (
  target VARCHAR(191) NOT NULL,
  channel ENUM('EMAIL','WHATSAPP') NOT NULL,
  purpose ENUM('REGISTER','RESET_PASSWORD','UPDATE_CONTACT') NOT NULL,
  owner_id VARCHAR(36) NOT NULL,
  session_version BIGINT NOT NULL,
  otp_hash VARCHAR(255) DEFAULT NULL,
  attempts INT NOT NULL DEFAULT 0,
  token_hash BINARY(32) DEFAULT NULL,
  expires_at TIMESTAMP NOT NULL,
  PRIMARY KEY (target, channel, purpose, owner_id, session_version)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin`)
	return err
}

// Preserve legacy values without guessing which data is authoritative when both columns exist.
func reconcileLegacyColumn(ctx context.Context, db *sql.DB, table, legacy, current string) error {
	var oldCount, newCount int
	if err := db.QueryRowContext(ctx, `SELECT COUNT(CASE WHEN column_name=? THEN 1 END),COUNT(CASE WHEN column_name=? THEN 1 END)
		FROM information_schema.columns WHERE table_schema=DATABASE() AND table_name=?`, legacy, current, table).Scan(&oldCount, &newCount); err != nil {
		return fmt.Errorf("inspect %s: %w", table, err)
	}
	if oldCount == 1 && newCount == 0 {
		if _, err := db.ExecContext(ctx, "ALTER TABLE "+table+" RENAME COLUMN "+legacy+" TO "+current); err != nil {
			return fmt.Errorf("rename %s.%s: %w", table, legacy, err)
		}
		return nil
	}
	if oldCount != 0 || newCount != 1 {
		return fmt.Errorf("review %s.%s and %s before migration", table, legacy, current)
	}
	return nil
}
