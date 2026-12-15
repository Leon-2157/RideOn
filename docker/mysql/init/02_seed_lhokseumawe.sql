SET NAMES utf8mb4;
SET time_zone = '+07:00';

USE `rideon_db`;

-- Seed data katalog real bergaya Figma untuk ekosistem RideOn (Lhokseumawe & Aceh Utara).
-- Admin bcrypt hash = RideOnAdmin2026!, demo user hash = RideOnDemo2026!, store PIN & password hash = 123456.
-- Tabel transaksi (user_favorites, orders, order_messages) sengaja dibiarkan KOSONG (0 baris).

INSERT INTO `users` (`id`, `email`, `phone`, `password_hash`, `google_uid`, `firebase_uid`, `name`, `role`, `status`, `avatar_url`)
VALUES
  ('00000000-0000-4000-8000-000000000001', 'admin@rideons.app', '628116700001', '$2a$10$qnJjbPYAegfYJ9fCFFsdOOCAu0TH3gPoSpawhQVnd6glJnRJyOS.C', NULL, 'fb-admin-001', 'Super Admin RideOn Lhokseumawe', 'ADMIN', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000101', 'cut.meutia@mhs.unimal.ac.id', '6285260000101', '$2a$10$1/.S653HA4u2t7Way9X7LuKyBQF6roqnSEB6rCPo4cYLLreY1XhN2', NULL, 'fb-cust-101', 'Cut Meutia Sari', 'CUSTOMER', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000102', 'teuku.ryan@mhs.unimal.ac.id', '6285260000102', '$2a$10$1/.S653HA4u2t7Way9X7LuKyBQF6roqnSEB6rCPo4cYLLreY1XhN2', NULL, 'fb-cust-102', 'Teuku Ryan Alfarizi', 'CUSTOMER', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000201', 'zulkifli.motor@rideons.app', '6285260000201', '$2a$10$1/.S653HA4u2t7Way9X7LuKyBQF6roqnSEB6rCPo4cYLLreY1XhN2', NULL, 'fb-drv-201', 'Zulkifli Gampong Blang Pulo', 'DRIVER', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000202', 'hendrik.motor@rideons.app', '6285260000202', '$2a$10$1/.S653HA4u2t7Way9X7LuKyBQF6roqnSEB6rCPo4cYLLreY1XhN2', NULL, 'fb-drv-202', 'Hendrik Saputra Bukit Indah', 'DRIVER', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000203', 'muhammad.mobil@rideons.app', '6285260000203', '$2a$10$1/.S653HA4u2t7Way9X7LuKyBQF6roqnSEB6rCPo4cYLLreY1XhN2', NULL, 'fb-drv-203', 'Muhammad Rizal Reuleut', 'DRIVER', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000204', 'syahrul.mobil@rideons.app', '6285260000204', '$2a$10$1/.S653HA4u2t7Way9X7LuKyBQF6roqnSEB6rCPo4cYLLreY1XhN2', NULL, 'fb-drv-204', 'Syahrul Ramadhan Muara Batu', 'DRIVER', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000205', 'fauzi.pending@rideons.app', '6285260000205', '$2a$10$1/.S653HA4u2t7Way9X7LuKyBQF6roqnSEB6rCPo4cYLLreY1XhN2', NULL, 'fb-drv-205', 'Ahmad Fauzi Krueng Geukueh', 'DRIVER', 'PENDING_APPROVAL', NULL),
  ('00000000-0000-4000-8000-000000000301', 'bankucity@gmail.com', '6285260000301', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-301', 'Pengelola Banku City Resto & Cafe', 'STORE', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000302', 'baksopakde@gmail.com', '6285260000302', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-302', 'Pak De Bakso Urat', 'STORE', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000303', 'kebabturki@gmail.com', '6285260000303', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-303', 'Chef Istanbul Kebab Turki', 'STORE', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000304', 'padangsiujang@gmail.com', '6285260000304', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-304', 'Uda Ujang Padang', 'STORE', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000305', 'ayammadusolo@gmail.com', '6285260000305', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-305', 'Mas Solo Ayam Bakar Madu', 'STORE', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000306', 'pempekcekmolek@gmail.com', '6285260000306', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-306', 'Cek Molek Pempek Palembang', 'STORE', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000307', 'mieaceh@gmail.com', '6285260000307', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-307', 'Mie Aceh & Martabak Bukit Indah', 'STORE', 'ACTIVE', NULL),
  ('00000000-0000-4000-8000-000000000308', 'warkopsanger@gmail.com', '6285260000308', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', NULL, 'fb-str-308', 'Warkop Sanger & Kopi Khop Blang Pulo', 'STORE', 'ACTIVE', NULL)
ON DUPLICATE KEY UPDATE
  `email` = VALUES(`email`),
  `name` = VALUES(`name`),
  `password_hash` = VALUES(`password_hash`),
  `role` = VALUES(`role`),
  `status` = VALUES(`status`);

INSERT INTO `drivers` (`id`, `user_id`, `vehicle_type`, `vehicle_brand`, `vehicle_plate`, `ktp_number`, `sim_number`, `is_online`, `cash_float_amount`, `last_lat`, `last_lng`, `rating_avg`, `total_trips`, `approved_by`, `approved_at`)
VALUES
  ('10000000-0000-4000-8000-000000000201', '00000000-0000-4000-8000-000000000201', 'MOTOR', 'Honda Beat Street Hitam', 'BL 4512 N', '1173011205950001', '950511730001', 1, 150000, 5.2039000, 97.0642000, 4.92, 87, '00000000-0000-4000-8000-000000000001', NOW()),
  ('10000000-0000-4000-8000-000000000202', '00000000-0000-4000-8000-000000000202', 'MOTOR', 'Yamaha NMAX Merah', 'BL 3819 NA', '1173011808970002', '970811730002', 1, 200000, 5.2012000, 97.0615000, 4.88, 64, '00000000-0000-4000-8000-000000000001', NOW()),
  ('10000000-0000-4000-8000-000000000203', '00000000-0000-4000-8000-000000000203', 'MOBIL', 'Toyota Avanza Veloz Putih', 'BL 1284 K', '1108022103900003', '900311080003', 1, 300000, 5.2215000, 96.9531000, 4.95, 112, '00000000-0000-4000-8000-000000000001', NOW()),
  ('10000000-0000-4000-8000-000000000204', '00000000-0000-4000-8000-000000000204', 'MOBIL', 'Daihatsu Sigra Silver', 'BL 1892 Z', '1108020511920004', '921111080004', 1, 250000, 5.2398000, 96.9310000, 4.85, 53, '00000000-0000-4000-8000-000000000001', NOW()),
  ('10000000-0000-4000-8000-000000000205', '00000000-0000-4000-8000-000000000205', 'MOTOR', 'Honda Vario 160 Hitam', 'BL 5521 NB', '1108031407990005', '990711080005', 0, 100000, 5.2340000, 97.0220000, 5.00, 0, NULL, NULL)
ON DUPLICATE KEY UPDATE
  `vehicle_type` = VALUES(`vehicle_type`),
  `is_online` = VALUES(`is_online`),
  `cash_float_amount` = VALUES(`cash_float_amount`),
  `last_lat` = VALUES(`last_lat`),
  `last_lng` = VALUES(`last_lng`);

INSERT INTO `stores` (`id`, `user_id`, `store_name`, `category`, `description`, `address`, `lat`, `lng`, `banner_url`, `logo_url`, `is_open`, `open_time`, `close_time`, `pin_hash`, `rating_avg`, `approved_by`, `approved_at`)
VALUES
  ('20000000-0000-4000-8000-000000000301', '00000000-0000-4000-8000-000000000301', 'Banku City Resto & Cafe', 'Aneka Nasi, Burger & Kopi', 'Resto & Cafe modern favorit pelanggan dengan Es Kopi Susu Gula Aren, Nasi Goreng spesial, dan Burger Daging.', 'Jl. Kampus Unimal Bukit Indah, Blang Pulo, Kec. Muara Satu, Kota Lhokseumawe', 5.2041000, 97.0638000, '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/logo.png', 1, '08:00', '23:00', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.90, '00000000-0000-4000-8000-000000000001', NOW()),
  ('20000000-0000-4000-8000-000000000302', '00000000-0000-4000-8000-000000000302', 'Bakso Urat & Bakso Bakar Pak De', 'Bakso & Mie', 'Spesialis Bakso Urat kuah kaldu sapi gurih, Bakso Bakar bumbu kecap pedas, dan Mie Ayam Mang Joni.', 'Jl. Medan - Banda Aceh, Gampong Blang Pulo, Kec. Muara Satu, Kota Lhokseumawe', 5.2015000, 97.0619000, '/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/logo.png', 1, '09:00', '22:30', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.92, '00000000-0000-4000-8000-000000000001', NOW()),
  ('20000000-0000-4000-8000-000000000303', '00000000-0000-4000-8000-000000000303', 'Kebab Turki Istanbul Express', 'Cepat Saji', 'Kebab daging panggang rempah khas Turki dengan tortilla lembut dan saus keju spesial.', 'Lorong Merpati II, Bukit Indah, Blang Pulo, Kota Lhokseumawe', 5.2052000, 97.0651000, '/uploads/restoran/20000000-0000-4000-8000-000000000303.Kebab-Turki-Istanbul-Express/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000303.Kebab-Turki-Istanbul-Express/logo.png', 1, '10:00', '23:00', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.80, '00000000-0000-4000-8000-000000000001', NOW()),
  ('20000000-0000-4000-8000-000000000304', '00000000-0000-4000-8000-000000000304', 'Warung Padang Si Ujang', 'Ayam & Nasi', 'Masakan Minang otentik dengan Rendang Sapi empuk bumbu rempah pilihan dan sambal ijo segar.', 'Jl. Kampus Unimal Reuleut Timu, Kec. Muara Batu, Kab. Aceh Utara', 5.2218000, 96.9535000, '/uploads/restoran/20000000-0000-4000-8000-000000000304.Warung-Padang-Si-Ujang/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000304.Warung-Padang-Si-Ujang/logo.png', 1, '08:00', '21:30', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.90, '00000000-0000-4000-8000-000000000001', NOW()),
  ('20000000-0000-4000-8000-000000000305', '00000000-0000-4000-8000-000000000305', 'Ayam Bakar Madu Solo Juara', 'Ayam & Nasi', 'Nasi Ayam Bakar olesan madu asli lengkap dengan lalapan segar dan sambal terasi rumahan.', 'Jl. Darussalam Blang Pulo, Kec. Muara Satu, Kota Lhokseumawe', 5.2028000, 97.0627000, '/uploads/restoran/20000000-0000-4000-8000-000000000305.Ayam-Bakar-Madu-Solo-Juara/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000305.Ayam-Bakar-Madu-Solo-Juara/logo.png', 1, '10:00', '22:00', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.88, '00000000-0000-4000-8000-000000000001', NOW()),
  ('20000000-0000-4000-8000-000000000306', '00000000-0000-4000-8000-000000000306', 'Pempek Cek Molek', 'Cepat Saji', 'Pempek ikan tenggiri asli khas Palembang disajikan dengan cuko asam pedas manis segar.', 'Simpang Pasar Krueng Mane, Kec. Muara Batu, Kab. Aceh Utara', 5.2401000, 96.9308000, '/uploads/restoran/20000000-0000-4000-8000-000000000306.Pempek-Cek-Molek/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000306.Pempek-Cek-Molek/logo.png', 1, '10:00', '22:00', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.91, '00000000-0000-4000-8000-000000000001', NOW()),
  ('20000000-0000-4000-8000-000000000307', '00000000-0000-4000-8000-000000000307', 'Mie Aceh & Martabak Bukit Indah', 'Aneka Mie & Martabak', 'Kuliner khas Aceh otentik dengan Mie Aceh Goreng kaya rempah dan Martabak Telur kuah cuka gurih.', 'Jl. Kampus Unimal Bukit Indah, Blang Pulo, Kec. Muara Satu, Kota Lhokseumawe', 5.2045000, 97.0645000, '/uploads/restoran/20000000-0000-4000-8000-000000000307.Mie-Aceh-Martabak-Bukit-Indah/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000307.Mie-Aceh-Martabak-Bukit-Indah/logo.png', 1, '11:00', '23:30', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.93, '00000000-0000-4000-8000-000000000001', NOW()),
  ('20000000-0000-4000-8000-000000000308', '00000000-0000-4000-8000-000000000308', 'Warkop Sanger & Kopi Khop Blang Pulo', 'Kopi & Cemilan', 'Warkop legendaris tempat santai mahasiswa & warga, sedia Kopi Sanger dingin khas Aceh dan Donat coklat empuk.', 'Jl. Medan - Banda Aceh, Blang Pulo, Kec. Muara Satu, Kota Lhokseumawe', 5.2020000, 97.0625000, '/uploads/restoran/20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo/banner.png', '/uploads/restoran/20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo/logo.png', 1, '07:00', '24:00', '$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2', 4.89, '00000000-0000-4000-8000-000000000001', NOW())
ON DUPLICATE KEY UPDATE
  `store_name` = VALUES(`store_name`),
  `category` = VALUES(`category`),
  `description` = VALUES(`description`),
  `banner_url` = VALUES(`banner_url`),
  `logo_url` = VALUES(`logo_url`),
  `pin_hash` = VALUES(`pin_hash`),
  `is_open` = VALUES(`is_open`),
  `lat` = VALUES(`lat`),
  `lng` = VALUES(`lng`);

INSERT INTO `registrations` (`id`, `user_id`, `applicant_role`, `status`, `payload_json`, `reviewed_by`, `reviewed_at`)
VALUES
  ('30000000-0000-4000-8000-000000000201', '00000000-0000-4000-8000-000000000201', 'DRIVER', 'APPROVED', JSON_OBJECT('vehicle_type', 'MOTOR', 'vehicle_brand', 'Honda Beat Street Hitam', 'vehicle_plate', 'BL 4512 N', 'area', 'Blang Pulo'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000202', '00000000-0000-4000-8000-000000000202', 'DRIVER', 'APPROVED', JSON_OBJECT('vehicle_type', 'MOTOR', 'vehicle_brand', 'Yamaha NMAX Merah', 'vehicle_plate', 'BL 3819 NA', 'area', 'Bukit Indah'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000203', '00000000-0000-4000-8000-000000000203', 'DRIVER', 'APPROVED', JSON_OBJECT('vehicle_type', 'MOBIL', 'vehicle_brand', 'Toyota Avanza Veloz Putih', 'vehicle_plate', 'BL 1284 K', 'area', 'Reuleut'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000204', '00000000-0000-4000-8000-000000000204', 'DRIVER', 'APPROVED', JSON_OBJECT('vehicle_type', 'MOBIL', 'vehicle_brand', 'Daihatsu Sigra Silver', 'vehicle_plate', 'BL 1892 Z', 'area', 'Muara Batu'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000205', '00000000-0000-4000-8000-000000000205', 'DRIVER', 'PENDING', JSON_OBJECT('vehicle_type', 'MOTOR', 'vehicle_brand', 'Honda Vario 160 Hitam', 'vehicle_plate', 'BL 5521 NB', 'area', 'Krueng Geukueh'), NULL, NULL),
  ('30000000-0000-4000-8000-000000000301', '00000000-0000-4000-8000-000000000301', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Banku City Resto & Cafe', 'area', 'Bukit Indah'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000302', '00000000-0000-4000-8000-000000000302', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Bakso Urat & Bakso Bakar Pak De', 'area', 'Blang Pulo'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000303', '00000000-0000-4000-8000-000000000303', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Kebab Turki Istanbul Express', 'area', 'Bukit Indah'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000304', '00000000-0000-4000-8000-000000000304', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Warung Padang Si Ujang', 'area', 'Reuleut'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000305', '00000000-0000-4000-8000-000000000305', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Ayam Bakar Madu Solo Juara', 'area', 'Blang Pulo'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000306', '00000000-0000-4000-8000-000000000306', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Pempek Cek Molek', 'area', 'Muara Batu'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000307', '00000000-0000-4000-8000-000000000307', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Mie Aceh & Martabak Bukit Indah', 'area', 'Bukit Indah'), '00000000-0000-4000-8000-000000000001', NOW()),
  ('30000000-0000-4000-8000-000000000308', '00000000-0000-4000-8000-000000000308', 'STORE', 'APPROVED', JSON_OBJECT('store_name', 'Warkop Sanger & Kopi Khop Blang Pulo', 'area', 'Blang Pulo'), '00000000-0000-4000-8000-000000000001', NOW())
ON DUPLICATE KEY UPDATE
  `status` = VALUES(`status`),
  `payload_json` = VALUES(`payload_json`);

-- Driver wallets start at balance = 0 (tolerance down to -20000 for cash commissions).
INSERT INTO `wallets` (`id`, `owner_type`, `owner_id`, `balance`, `bank_name`, `bank_account_number`, `bank_account_holder`)
VALUES
  ('40000000-0000-4000-8000-000000000001', 'PLATFORM', '00000000-0000-4000-8000-000000000001', 0, 'Bank Aceh Syariah', '01001020009991', 'PT RideOn Lhokseumawe Nusantara'),
  ('40000000-0000-4000-8000-000000000101', 'CUSTOMER', '00000000-0000-4000-8000-000000000101', 0, 'BSI (Bank Syariah Indonesia)', '7182930101', 'Cut Meutia Sari'),
  ('40000000-0000-4000-8000-000000000102', 'CUSTOMER', '00000000-0000-4000-8000-000000000102', 0, 'BSI (Bank Syariah Indonesia)', '7182930102', 'Teuku Ryan Alfarizi'),
  ('40000000-0000-4000-8000-000000000201', 'DRIVER', '10000000-0000-4000-8000-000000000201', 0, 'Bank Aceh Syariah', '0300203000201', 'Zulkifli'),
  ('40000000-0000-4000-8000-000000000202', 'DRIVER', '10000000-0000-4000-8000-000000000202', 0, 'BSI (Bank Syariah Indonesia)', '7182930202', 'Hendrik Saputra'),
  ('40000000-0000-4000-8000-000000000203', 'DRIVER', '10000000-0000-4000-8000-000000000203', 0, 'Bank Aceh Syariah', '0300203000203', 'Muhammad Rizal'),
  ('40000000-0000-4000-8000-000000000204', 'DRIVER', '10000000-0000-4000-8000-000000000204', 0, 'BSI (Bank Syariah Indonesia)', '7182930204', 'Syahrul Ramadhan'),
  ('40000000-0000-4000-8000-000000000205', 'DRIVER', '10000000-0000-4000-8000-000000000205', 0, 'Bank Aceh Syariah', '0300203000205', 'Ahmad Fauzi'),
  ('40000000-0000-4000-8000-000000000301', 'STORE', '20000000-0000-4000-8000-000000000301', 0, 'Bank Aceh Syariah', '0300204000301', 'Banku City Resto & Cafe'),
  ('40000000-0000-4000-8000-000000000302', 'STORE', '20000000-0000-4000-8000-000000000302', 0, 'BSI (Bank Syariah Indonesia)', '7182940302', 'Bakso Urat Pak De'),
  ('40000000-0000-4000-8000-000000000303', 'STORE', '20000000-0000-4000-8000-000000000303', 0, 'BSI (Bank Syariah Indonesia)', '7182940303', 'Kebab Turki Istanbul'),
  ('40000000-0000-4000-8000-000000000304', 'STORE', '20000000-0000-4000-8000-000000000304', 0, 'Bank Aceh Syariah', '0300204000304', 'Warung Padang Si Ujang'),
  ('40000000-0000-4000-8000-000000000305', 'STORE', '20000000-0000-4000-8000-000000000305', 0, 'BSI (Bank Syariah Indonesia)', '7182940305', 'Ayam Bakar Madu Solo'),
  ('40000000-0000-4000-8000-000000000306', 'STORE', '20000000-0000-4000-8000-000000000306', 0, 'BSI (Bank Syariah Indonesia)', '7182940306', 'Pempek Cek Molek'),
  ('40000000-0000-4000-8000-000000000307', 'STORE', '20000000-0000-4000-8000-000000000307', 0, 'Bank Aceh Syariah', '0300204000307', 'Mie Aceh & Martabak Bukit Indah'),
  ('40000000-0000-4000-8000-000000000308', 'STORE', '20000000-0000-4000-8000-000000000308', 0, 'BSI (Bank Syariah Indonesia)', '7182940308', 'Warkop Sanger Blang Pulo')
ON DUPLICATE KEY UPDATE
  `bank_name` = VALUES(`bank_name`),
  `bank_account_number` = VALUES(`bank_account_number`),
  `bank_account_holder` = VALUES(`bank_account_holder`);

INSERT INTO `store_menus` (`id`, `store_id`, `name`, `description`, `category`, `price`, `photo_url`, `customization_json`, `is_available`, `stock`)
VALUES
  ('50000000-0000-4000-8000-000000000101', '20000000-0000-4000-8000-000000000301', 'Es Kopi Susu Gula Aren', 'Perpaduan espresso arabika, susu segar, dan gula aren murni dingin menyegarkan.', 'Minuman', 15000, '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/drink/es_kopi_susu_gula_aren.png', '{"variant_group":{"title":"Variant","required":true,"options":[{"label":"Original","price":0},{"label":"Less Sugar","price":0}]},"addons":[]}', 1, 150),
  ('50000000-0000-4000-8000-000000000102', '20000000-0000-4000-8000-000000000301', 'Nasi Goreng', 'Nasi goreng telur mata sapi bumbu rempah khas Banku City.', 'Makanan', 10000, '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/food/nasi_goreng.png', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Level 1 (Tidak Pedas)","price":0},{"label":"Level 2 (Pedas Sedang)","price":0},{"label":"Level 3 (Pedas Banget)","price":0}]},"addons":[{"label":"Tambah Telur Dadar","price":4000},{"label":"Ekstra Kerupuk Kaleng","price":2000}]}', 1, 100),
  ('50000000-0000-4000-8000-000000000103', '20000000-0000-4000-8000-000000000301', 'Burger Daging', 'Burger patty daging sapi panggang juicy dengan keju cheddar dan sayuran segar.', 'Cemilan', 19000, '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/cemilan/burger_daging.jpg', NULL, 1, 80),
  ('50000000-0000-4000-8000-000000000104', '20000000-0000-4000-8000-000000000301', 'Es Teh Manis', 'Teh melati seduh segar disajikan dingin dengan es batu kristal.', 'Minuman', 6000, '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/drink/es_teh_manis.jpg', '{"variant_group":{"title":"Variant","required":true,"options":[{"label":"Original","price":0},{"label":"Less Sugar","price":0}]},"addons":[]}', 1, 200),
  ('50000000-0000-4000-8000-000000000201', '20000000-0000-4000-8000-000000000302', 'Bakso Urat', 'Bakso urat sapi kenyal ukuran jumbo dengan kuah kaldu gurih dan mie kuning.', 'Makanan', 25000, '/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/menu/food/bakso_urat.png', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Level 1 (Tidak Pedas)","price":0},{"label":"Level 2 (Pedas Sedang)","price":0},{"label":"Level 3 (Pedas Banget)","price":0}]},"addons":[{"label":"Tambah Telur Dadar","price":4000},{"label":"Ekstra Kerupuk Kaleng","price":2000}]}', 1, 90),
  ('50000000-0000-4000-8000-000000000202', '20000000-0000-4000-8000-000000000302', 'Bakso Bakar', 'Tusuk bakso sapi bakar olesan kecap manis pedas smokey.', 'Makanan', 13000, '/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/menu/food/bakso_bakar.png', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Level 1 (Tidak Pedas)","price":0},{"label":"Level 2 (Pedas Sedang)","price":0},{"label":"Level 3 (Pedas Banget)","price":0}]},"addons":[{"label":"Ekstra Kerupuk Kaleng","price":2000}]}', 1, 110),
  ('50000000-0000-4000-8000-000000000203', '20000000-0000-4000-8000-000000000302', 'Mie Ayam Mang Joni', 'Mie ayam kenyal topping ayam kecap manis, sawi hijau, dan pangsit renyah.', 'Makanan', 14000, '/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/menu/food/mie_ayam.jpg', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Level 1 (Tidak Pedas)","price":0},{"label":"Level 2 (Pedas Sedang)","price":0},{"label":"Level 3 (Pedas Banget)","price":0}]},"addons":[{"label":"Tambah Telur Dadar","price":4000},{"label":"Ekstra Kerupuk Kaleng","price":2000}]}', 1, 95),
  ('50000000-0000-4000-8000-000000000301', '20000000-0000-4000-8000-000000000303', 'Kebab Turki', 'Kebab daging sapi rempah Turki porsi besar dengan selada dan saus mayones.', 'Makanan', 37000, '/uploads/restoran/20000000-0000-4000-8000-000000000303.Kebab-Turki-Istanbul-Express/menu/food/kebab_turki.png', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Level 1 (Tidak Pedas)","price":0},{"label":"Level 2 (Pedas Sedang)","price":0},{"label":"Level 3 (Pedas Banget)","price":0}]},"addons":[]}', 1, 80),
  ('50000000-0000-4000-8000-000000000401', '20000000-0000-4000-8000-000000000304', 'Rendang Si Ujang', 'Rendang daging sapi khas Padang bumbu pekat lengkap dengan nasi hangat dan sambal ijo.', 'Makanan', 48000, '/uploads/restoran/20000000-0000-4000-8000-000000000304.Warung-Padang-Si-Ujang/menu/food/rendang_si_ujang.png', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Level 1 (Tidak Pedas)","price":0},{"label":"Level 2 (Pedas Sedang)","price":0},{"label":"Level 3 (Pedas Banget)","price":0}]},"addons":[{"label":"Tambah Telur Dadar","price":4000},{"label":"Ekstra Kerupuk Kaleng","price":2000}]}', 1, 70),
  ('50000000-0000-4000-8000-000000000501', '20000000-0000-4000-8000-000000000305', 'Nasi Ayam Bakar', 'Nasi ayam bakar madu bumbu meresap lengkap dengan lalapan dan sambal.', 'Makanan', 19000, '/uploads/restoran/20000000-0000-4000-8000-000000000305.Ayam-Bakar-Madu-Solo-Juara/menu/food/nasi_ayam_bakar.png', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Level 1 (Tidak Pedas)","price":0},{"label":"Level 2 (Pedas Sedang)","price":0},{"label":"Level 3 (Pedas Banget)","price":0}]},"addons":[{"label":"Tambah Telur Dadar","price":4000},{"label":"Ekstra Kerupuk Kaleng","price":2000}]}', 1, 100),
  ('50000000-0000-4000-8000-000000000601', '20000000-0000-4000-8000-000000000306', 'Pempek Palembang', 'Paket pempek kapal selam dan lenjer ikan tenggiri asli dengan kuah cuko pedas manis.', 'Makanan', 60000, '/uploads/restoran/20000000-0000-4000-8000-000000000306.Pempek-Cek-Molek/menu/food/pempek_palembang.jpg', NULL, 1, 60),
  ('50000000-0000-4000-8000-000000000701', '20000000-0000-4000-8000-000000000307', 'Mie Aceh Goreng', 'Mie Aceh goreng rempah basah khas Bukit Indah dengan irisan daging sapi dan acar timun segar.', 'Makanan', 18000, '/uploads/restoran/20000000-0000-4000-8000-000000000307.Mie-Aceh-Martabak-Bukit-Indah/menu/food/mie_aceh_goreng.jpg', '{"variant_group":{"title":"Tingkat Kepedasan","required":true,"options":[{"label":"Sedang","price":0},{"label":"Pedas","price":0},{"label":"Pedas Banget","price":0}]},"addons":[{"label":"Telur Mata Sapi","price":4000},{"label":"Kerupuk Emping","price":5000}]}', 1, 85),
  ('50000000-0000-4000-8000-000000000702', '20000000-0000-4000-8000-000000000307', 'Martabak Telur Aceh', 'Martabak telur renyah kulit tipis disajikan dengan kuah cuka bumbu rempah khas Aceh.', 'Makanan', 20000, '/uploads/restoran/20000000-0000-4000-8000-000000000307.Mie-Aceh-Martabak-Bukit-Indah/menu/food/martabak_telur_aceh.jpg', '{"variant_group":{"title":"Level Pedas Kuah Cuka","required":true,"options":[{"label":"Sedang","price":0},{"label":"Pedas","price":0}]},"addons":[]}', 1, 75),
  ('50000000-0000-4000-8000-000000000801', '20000000-0000-4000-8000-000000000308', 'Kopi Sanger Dingin', 'Racikan kopi arabika khas Aceh dengan susu kental manis ditarik buih lembut disajikan dengan es batu kristal.', 'Minuman', 12000, '/uploads/restoran/20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo/menu/drink/kopi_sanger.jpg', '{"variant_group":{"title":"Pilihan Penyajian","required":true,"options":[{"label":"Dingin (Es)","price":0},{"label":"Panas","price":0}]},"addons":[]}', 1, 200),
  ('50000000-0000-4000-8000-000000000802', '20000000-0000-4000-8000-000000000308', 'Donat Coklat Klasik', 'Donat kampung empuk dengan taburan meses coklat manis gurih teman setia secangkir sanger.', 'Cemilan', 8000, '/uploads/restoran/20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo/menu/cemilan/donat.png', NULL, 1, 90)
ON DUPLICATE KEY UPDATE
  `store_id` = VALUES(`store_id`),
  `name` = VALUES(`name`),
  `description` = VALUES(`description`),
  `category` = VALUES(`category`),
  `price` = VALUES(`price`),
  `photo_url` = VALUES(`photo_url`),
  `customization_json` = VALUES(`customization_json`),
  `is_available` = VALUES(`is_available`),
  `stock` = VALUES(`stock`);

-- 5% driver commission and 5% store commission for FlexFood; 5% driver commission for Ride & FlexSend.
INSERT INTO `pricing_rules` (`id`, `service_type`, `base_fare`, `base_distance_km`, `per_km_fare`, `min_fare`, `extra_stop_fee`, `driver_commission_pct`, `store_commission_pct`, `platform_fee_fixed`, `is_active`)
VALUES
  ('60000000-0000-4000-8000-000000000001', 'RIDE_MOTOR', 8000, 2.00, 2500, 8000, 0, 5.00, 0.00, 2000, 1),
  ('60000000-0000-4000-8000-000000000002', 'RIDE_MOBIL', 15000, 2.00, 4000, 15000, 0, 5.00, 0.00, 3000, 1),
  ('60000000-0000-4000-8000-000000000003', 'FLEX_FOOD', 6000, 2.00, 2000, 6000, 0, 5.00, 5.00, 2000, 1),
  ('60000000-0000-4000-8000-000000000004', 'FLEX_SEND', 8000, 2.00, 2500, 8000, 3000, 5.00, 0.00, 2000, 1)
ON DUPLICATE KEY UPDATE
  `base_fare` = VALUES(`base_fare`),
  `base_distance_km` = VALUES(`base_distance_km`),
  `per_km_fare` = VALUES(`per_km_fare`),
  `min_fare` = VALUES(`min_fare`),
  `extra_stop_fee` = VALUES(`extra_stop_fee`),
  `driver_commission_pct` = VALUES(`driver_commission_pct`),
  `store_commission_pct` = VALUES(`store_commission_pct`),
  `platform_fee_fixed` = VALUES(`platform_fee_fixed`);

INSERT INTO `promotions` (`id`, `code`, `title`, `description`, `service_type`, `store_id`, `banner_url`, `discount_type`, `discount_value`, `min_order_amount`, `max_discount_amount`, `quota`, `used_count`, `start_at`, `end_at`, `is_active`)
VALUES
  ('70000000-0000-4000-8000-000000000001', 'BANKU20', 'Diskon 20% Banku City Resto & Cafe', 'Potongan 20% hingga Rp 15.000 khusus pesanan FlexFood di Banku City Resto & Cafe (termasuk Es Kopi Susu Gula Aren & Nasi Goreng). Minimal transaksi Rp 20.000.', 'FLEX_FOOD', '20000000-0000-4000-8000-000000000301', '/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/promo/banku20.jpg', 'PERCENTAGE', 20, 20000, 15000, 300, 0, NOW(), DATE_ADD(NOW(), INTERVAL 180 DAY), 1),
  ('70000000-0000-4000-8000-000000000002', 'FLEXRIDEHEMAT', 'Diskon Perjalanan FlexRide Rp 5.000', 'Potongan langsung Rp 5.000 untuk perjalanan FlexRide Motor & Mobil di seluruh area layanan. Minimal transaksi Rp 10.000.', 'FLEX_RIDE', NULL, '/uploads/promo-RideOn/flexride_hemat.jpg', 'FIXED', 5000, 10000, 5000, 500, 0, NOW(), DATE_ADD(NOW(), INTERVAL 180 DAY), 1),
  ('70000000-0000-4000-8000-000000000003', 'FLEXSENDAMAN', 'Promo Ongkir Titip Beli FlexSend', 'Potongan ongkir Rp 4.000 untuk layanan titip beli barang & dokumen FlexSend. Minimal transaksi Rp 15.000.', 'FLEX_SEND', NULL, '/uploads/promo-RideOn/flexsend_aman.jpg', 'FIXED', 4000, 15000, 4000, 200, 0, NOW(), DATE_ADD(NOW(), INTERVAL 180 DAY), 1)
ON DUPLICATE KEY UPDATE
  `code` = VALUES(`code`),
  `title` = VALUES(`title`),
  `description` = VALUES(`description`),
  `service_type` = VALUES(`service_type`),
  `store_id` = VALUES(`store_id`),
  `banner_url` = VALUES(`banner_url`),
  `discount_type` = VALUES(`discount_type`),
  `discount_value` = VALUES(`discount_value`),
  `min_order_amount` = VALUES(`min_order_amount`),
  `max_discount_amount` = VALUES(`max_discount_amount`),
  `is_active` = VALUES(`is_active`);

INSERT INTO `tourism_destinations` (`id`, `title`, `subtitle`, `location_label`, `description`, `image_url`, `lat`, `lng`, `is_bestseller`, `sort_order`, `is_active`)
VALUES
  ('85000000-0000-4000-8000-000000000001', 'Gunung Rinjani', 'Pendakian & Ojek Gunung Basecamp', 'Lombok, Nusa Tenggara Barat', 'Jangan salah, kami sedia Ojek Gunung! Hemat waktu dan tenaga dari basecamp ke POS 2. Pesan sekarang dan nikmati perjalanan aman bersama driver profesional kami.', '/uploads/wisata/wisata_rinjani.png', -8.4113000, 116.4574000, 1, 1, 1),
  ('85000000-0000-4000-8000-000000000002', 'Ranu Kumbolo', 'Danau Ketinggian Taman Nasional Semeru', 'Lumajang, Jawa Timur', 'Pesona magis Ranu Kumbolo menantimu! Bebaskan penatmu dan nikmati syahdunya berkemah di surga Semeru. Siapkan ranselmu dan rencanakan pendakianmu sekarang.', '/uploads/wisata/wisata_ranukumbolo.png', -8.0510000, 112.9219000, 1, 2, 1),
  ('85000000-0000-4000-8000-000000000003', 'Banda Neira', 'Wisata Bahari & Sejarah Maluku', 'Maluku Tengah, Maluku', 'Banda Neira, kepingan surga di Maluku! Nikmati pesona bawah laut eksotis dan kekayaan sejarah yang mendunia. Wujudkan liburan impianmu sekarang.', '/uploads/wisata/wisata_bandaneira.png', -4.5256000, 129.8992000, 1, 3, 1)
ON DUPLICATE KEY UPDATE
  `title` = VALUES(`title`),
  `subtitle` = VALUES(`subtitle`),
  `location_label` = VALUES(`location_label`),
  `description` = VALUES(`description`),
  `image_url` = VALUES(`image_url`),
  `lat` = VALUES(`lat`),
  `lng` = VALUES(`lng`),
  `is_bestseller` = VALUES(`is_bestseller`),
  `sort_order` = VALUES(`sort_order`),
  `is_active` = VALUES(`is_active`);

-- Neutral provider slots configured via Web Admin; inactive until API keys are entered.
INSERT INTO `ai_providers` (`id`, `display_name`, `adapter_type`, `base_url`, `api_key_encrypted`, `model_name`, `system_prompt`, `temperature`, `max_tokens`, `priority_order`, `is_active`)
VALUES
  ('90000000-0000-4000-8000-000000000001', 'Provider Utama', 'openai_compatible', 'https://api.example.com/v1', '', 'ganti-dengan-nama-model', 'Anda adalah asisten layanan ekosistem RideOn Lhokseumawe & Aceh Utara. Jawab dengan sopan, ringkas, dan jelas dalam Bahasa Indonesia.', 0.70, 1024, 1, 0),
  ('90000000-0000-4000-8000-000000000002', 'Provider Cadangan', 'gemini_native', 'https://generativelanguage.googleapis.com/v1beta', '', 'gemini-flash-lite-latest', 'Anda adalah asisten layanan ekosistem RideOn Lhokseumawe & Aceh Utara. Jawab dengan sopan, ringkas, dan jelas dalam Bahasa Indonesia.', 0.70, 1024, 2, 0)
ON DUPLICATE KEY UPDATE
  `display_name` = VALUES(`display_name`),
  `adapter_type` = VALUES(`adapter_type`),
  `base_url` = VALUES(`base_url`),
  `model_name` = VALUES(`model_name`),
  `priority_order` = VALUES(`priority_order`);

INSERT INTO `system_settings` (`key`, `value`)
VALUES
  ('driver_offer_seconds', '16'),
  ('driver_negative_balance_limit', '20000'),
  ('withdraw_admin_fee', '2000'),
  ('qris_expire_minutes', '15'),
  ('payg_static_qris', '')
ON DUPLICATE KEY UPDATE
  `value` = VALUES(`value`);
