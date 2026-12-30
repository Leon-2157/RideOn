-- Script SQL Aman untuk Membersihkan Pesanan Terbengkalai di Status SEARCHING_DRIVER
-- (Contoh kasus: ORD-7B0BD5 atau pesanan > 30 menit tanpa kurir).
--
-- CARA PAKAI:
-- 1. Jalankan STEP 1 terlebih dahulu untuk melihat daftar pesanan yang terdampak.
-- 2. Gunakan endpoint API resmi yang lebih aman (sudah otomatis refund QRIS + kembalikan stok + RTDB + notifikasi):
--      POST /v1/admin/orders/cleanup-stale
--      Body JSON: { "order_codes": ["ORD-7B0BD5"] }   -- atau { "older_than_minutes": 30 }
-- 3. Jika ingin membersihkan langsung via MySQL CLI, jalankan blok STEP 2 (dalam transaksi).

-- ============================================================
-- STEP 1: PREVIEW PESANAN TERBENGKALAI
-- ============================================================
SELECT
    o.id,
    o.order_code,
    o.service_type,
    o.status,
    o.payment_method,
    o.payment_status,
    o.total_customer_pay,
    o.customer_id,
    o.store_id,
    o.driver_id,
    o.created_at,
    o.offer_expires_at,
    TIMESTAMPDIFF(MINUTE, COALESCE(o.searching_started_at, o.created_at), NOW()) AS waiting_minutes
FROM orders o
WHERE o.status IN ('SEARCHING_DRIVER', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING')
  AND o.driver_id IS NULL
  AND (
      o.order_code = 'ORD-7B0BD5'
      OR COALESCE(o.searching_started_at, o.created_at) < DATE_SUB(NOW(), INTERVAL 30 MINUTE)
  )
ORDER BY o.created_at ASC;

-- ============================================================
-- STEP 2: EKSEKUSI PEMBERSIHAN TRANSAKSIONAL (AMAN & IDEMPOTEN)
-- ============================================================
START TRANSACTION;

-- 2a. Buat wallet CUSTOMER jika belum ada untuk order QRIS PAID yang akan di-refund
INSERT INTO wallets (id, owner_type, owner_id, balance)
SELECT UUID(), 'CUSTOMER', o.customer_id, 0
FROM orders o
LEFT JOIN wallets w ON w.owner_type = 'CUSTOMER' AND w.owner_id = o.customer_id
WHERE o.status IN ('SEARCHING_DRIVER', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING')
  AND o.driver_id IS NULL
  AND o.payment_status = 'PAID'
  AND o.total_customer_pay > 0
  AND (
      o.order_code = 'ORD-7B0BD5'
      OR COALESCE(o.searching_started_at, o.created_at) < DATE_SUB(NOW(), INTERVAL 30 MINUTE)
  )
  AND w.id IS NULL
GROUP BY o.customer_id;

-- 2b. Catat mutasi refund QRIS PAID yang belum pernah di-refund ke wallet_transactions
INSERT INTO wallet_transactions (
    id, wallet_id, tx_type, amount, balance_before, balance_after,
    reference_type, reference_id, description
)
SELECT
    UUID(),
    w.id,
    'MANUAL_ADJUST',
    o.total_customer_pay,
    w.balance,
    w.balance + o.total_customer_pay,
    'ORDER_REFUND',
    o.id,
    CONCAT('Refund Pesanan Terbengkalai ', o.order_code)
FROM orders o
JOIN wallets w ON w.owner_type = 'CUSTOMER' AND w.owner_id = o.customer_id
LEFT JOIN wallet_transactions wt
    ON wt.reference_type = 'ORDER_REFUND' AND wt.reference_id = o.id
WHERE o.status IN ('SEARCHING_DRIVER', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING')
  AND o.driver_id IS NULL
  AND o.payment_status = 'PAID'
  AND o.total_customer_pay > 0
  AND wt.id IS NULL
  AND (
      o.order_code = 'ORD-7B0BD5'
      OR COALESCE(o.searching_started_at, o.created_at) < DATE_SUB(NOW(), INTERVAL 30 MINUTE)
  );

-- 2c. Tambahkan saldo refund ke wallet customer (hanya sekali per order)
UPDATE wallets w
JOIN (
    SELECT o.customer_id, SUM(o.total_customer_pay) AS refund_total
    FROM orders o
    WHERE o.status IN ('SEARCHING_DRIVER', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING')
      AND o.driver_id IS NULL
      AND o.payment_status = 'PAID'
      AND o.total_customer_pay > 0
      AND (
          o.order_code = 'ORD-7B0BD5'
          OR COALESCE(o.searching_started_at, o.created_at) < DATE_SUB(NOW(), INTERVAL 30 MINUTE)
      )
    GROUP BY o.customer_id
) r ON r.customer_id = w.owner_id AND w.owner_type = 'CUSTOMER'
SET w.balance = w.balance + r.refund_total;

-- 2d. Kembalikan stok menu FlexFood untuk order yang dibersihkan
UPDATE store_menus sm
JOIN (
    SELECT oi.menu_id, SUM(oi.qty) AS restore_qty
    FROM order_items oi
    JOIN orders o ON o.id = oi.order_id
    WHERE o.service_type = 'FLEX_FOOD'
      AND o.status IN ('SEARCHING_DRIVER', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING')
      AND o.driver_id IS NULL
      AND oi.menu_id IS NOT NULL
      AND oi.menu_id <> ''
      AND (
          o.order_code = 'ORD-7B0BD5'
          OR COALESCE(o.searching_started_at, o.created_at) < DATE_SUB(NOW(), INTERVAL 30 MINUTE)
      )
    GROUP BY oi.menu_id
) s ON s.menu_id = sm.id
SET sm.stock = sm.stock + s.restore_qty;

-- 2e. Ubah status order terbengkalai menjadi CANCELLED dan payment_status PAID -> REFUNDED
UPDATE orders o
SET
    o.status = 'CANCELLED',
    o.payment_status = CASE WHEN o.payment_status = 'PAID' THEN 'REFUNDED' ELSE o.payment_status END,
    o.cancel_reason = 'Pesanan kedaluwarsa/dibersihkan: tidak ada kurir yang mengambil'
WHERE o.status IN ('SEARCHING_DRIVER', 'WAITING_STORE_CONFIRM', 'STORE_PREPARING')
  AND o.driver_id IS NULL
  AND (
      o.order_code = 'ORD-7B0BD5'
      OR COALESCE(o.searching_started_at, o.created_at) < DATE_SUB(NOW(), INTERVAL 30 MINUTE)
  );

-- 2f. Sinkronkan status stop toko
UPDATE order_store_stops oss
JOIN orders o ON o.id = oss.order_id
SET oss.status = 'CANCELLED'
WHERE o.status = 'CANCELLED'
  AND oss.status <> 'CANCELLED';

COMMIT;
