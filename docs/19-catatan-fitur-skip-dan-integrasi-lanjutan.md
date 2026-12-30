# Catatan Fitur yang Di-Skip Sementara & Panduan Integrasi Lanjutan (`docs/19`)

Dokumen ini mencatat seluruh fitur lintas-aplikasi, opsi tampilan, dan langkah deployment yang **sengaja di-skip / ditunda sementara** selama kita memfokuskan pengerjaan dan pengujian manual pada **`apps/customer_app`** sesuai **[docs/18-audit-mendalam-customer-app-dan-sinkronisasi-data-real.md](file:///home/leon/Documents/Project/RideOn/docs/18-audit-mendalam-customer-app-dan-sinkronisasi-data-real.md)**.

---

## 1. [DI-SKIP SEMENTARA] UI Pengaturan Varian & Topping Menu di `apps/page_toko`

### Alasan Di-Skip Sementara
Fitur form pengaturan varian per-menu di `apps/page_toko` sedang/sudah dikerjakan secara terpisah oleh rekan tim Anda yang memegang bagian aplikasi Toko (`page_toko`). Oleh karena itu, kode `apps/page_toko` **tidak diubah** pada tahap ini agar tidak menimbulkan konflik Git (*merge conflict*) dengan pekerjaan rekan Anda.

### Kontrak Integrasi Database & API yang Sudah Disiapkan untuk `page_toko`
Agar `customer_app` (`FoodCustomizationSheet`) dan `page_toko` milik rekan Anda langsung tersambung secara otomatis saat digabungkan nanti, sisi Database MySQL, `rideon-api`, dan `customer_app` menyiapkan kolom **`customization_json`** pada tabel **`store_menus`**:

1. **Kolom Tabel `store_menus` (`docker/mysql/init/01_schema.sql` & `migrations.go`):**
   ```sql
   `customization_json` TEXT DEFAULT NULL
   ```
2. **Endpoint REST API (`services/rideon-api/handlers_catalog.go`):**
   - `GET /v1/menus` dan `GET /v1/stores/{id}` mengembalikan field `"customization_json"` (string JSON atau `null`) pada setiap objek menu.
   - `POST /v1/stores/{id}/menus` dan `PUT /v1/stores/{id}/menus/{menuId}` menerima field opsional `"customization_json"` (string JSON).
3. **Format Standar `customization_json`:**
   - **Contoh untuk Menu Minuman (memiliki Variant wajib, tanpa Tambahan Topping):**
     ```json
     {
       "variant_group": {
         "title": "Variant",
         "required": true,
         "options": [
           {"label": "Original", "price": 0},
           {"label": "Less Sugar", "price": 0}
         ]
       },
       "addons": []
     }
     ```
   - **Contoh untuk Menu Makanan (memiliki Tingkat Kepedasan wajib + Tambahan Topping opsional):**
     ```json
     {
       "variant_group": {
         "title": "Tingkat Kepedasan",
         "required": true,
         "options": [
           {"label": "Level 1 (Tidak Pedas)", "price": 0},
           {"label": "Level 2 (Pedas Sedang)", "price": 0},
           {"label": "Level 3 (Pedas Banget)", "price": 0}
         ]
       },
       "addons": [
         {"label": "Tambah Telur Dadar", "price": 4000},
         {"label": "Ekstra Kerupuk Kaleng", "price": 2000}
       ]
     }
     ```
   - **Contoh untuk Menu Tanpa Varian/Topping:**
     `customization_json` bernilai `null` atau `"{}"` -> `FoodCustomizationSheet` di `customer_app` hanya menampilkan **Catatan Khusus untuk Restoran/Dapur + Jumlah Porsi**.

### Yang Perlu Dilakukan Saat Menggabungkan `page_toko` Rekan Anda Nanti
- Pastikan form Tambah/Edit Menu di `apps/page_toko/lib/screens/menu/toko_menu_screen.dart` mengirimkan struktur JSON di atas ke field `customization_json` pada `TokoApiService.createMenu()` / `updateMenu()`.
- Saat order dibuat oleh `customer_app`, pilihan varian & topping otomatis tercatat di `order_items.notes` (contoh: `"Variant: Less Sugar • Kurangi es"`), sehingga halaman pesanan masuk di `page_toko` dan `driver_app` langsung menampilkan detail varian yang dipilih customer tanpa perlu mengubah skema tabel `order_items`.

---

## 2. [DI-SKIP SEMENTARA] Pembersihan Sisa Data Dummy Internal di `apps/page_toko` & `apps/driver_app`

Bagian-bagian di bawah ini **tidak disentuh sekarang** karena berada di luar aplikasi `customer_app`, dan baru akan dibersihkan setelah `customer_app` selesai diuji manual:

1. **Aplikasi Toko (`apps/page_toko`):**
   - `lib/screens/menu/toko_menu_screen.dart` & `lib/data/toko_state.dart`: inisialisasi `_menuItems` dan pesanan dummy lokal (`#FD-8921`, `Rian Pratama`) sebelum data API toko selesai dimuat.
   - `lib/screens/home/toko_home_screen.dart`: teks contoh pesanan di kartu informasi beranda.
   - `lib/screens/finance/toko_finance_screen.dart`: nilai default controller nomor rekening `'1420019283741'`.
2. **Aplikasi Driver (`apps/driver_app`):**
   - `lib/screens/activity/activity_list_screen.dart` (kondisi `if (!mounted || orders.isEmpty) return;`) & `activity_food_detail_screen.dart`: fallback daftar riwayat dummy ketika driver baru belum memiliki riwayat order.
   - `lib/screens/radar/radar_screen.dart` & `radar_flex_food_screen.dart`: fallback `_mockOrders`, plat default `'BK 4892 ABC'`, dan rincian item fallback `'2x Nasi Goreng Spesial'`.
   - `lib/screens/wallet/wallet_screen.dart` & `withdraw_screen.dart`: nomor rekening fallback `'8820-1928-34 a.n Joni Utama'`.

---

## 3. [DI-SKIP SEMENTARA] Implementasi Penuh Dark Mode di Seluruh Layar `customer_app`

### Alasan Di-Skip Sementara
Seluruh layar `customer_app` dirancang berdasarkan spesifikasi desain Figma **Light Lavender** (`#FFFFFF`, `#9F88FD -> #FFFFFF`, `#6B48FC`, `#17152B`, `#C7BCFE`, `#DCD7FF`). Mengubah ratusan warna background dan kartu ke palet Dark Mode sekarang berisiko merusak aturan konsistensi desain Figma 100%.

### Yang Dikerjakan Sekarang vs Yang Ditunda
- **Yang Dikerjakan Sekarang (`docs/18` Temuan I2):** Pilihan radio `"Ubah Tema"` (`Mode Terang`, `Mode Gelap`, `Ikuti Sistem`) di `PengaturanAkunScreen` disimpan secara persisten ke `SharedPreferences` (`customer_theme_preference`) sehingga pilihan user tidak ter-reset saat keluar halaman.
- **Yang Di-Skip Sementara:** Pembuatan `ThemeData.dark()` khusus dan penggantian warna statis `Colors.white` / `Color(0xFF17152B)` di seluruh widget `customer_app` apabila di masa depan tim memutuskan membuat desain Figma versi Dark Mode.

---

## 4. [DI-SKIP SEMENTARA] Deploy ke Server OCI (`168.110.209.168`) & Build Release `RideOn-Customer.apk`

Sesuai kesepakatan, langkah deploy dan build APK rilis **dihilangkan dari Tahap C1–C5 saat ini** agar Anda bisa mengetes seluruh fitur `customer_app` secara lokal terlebih dahulu menggunakan Docker di laptop.

### Checklist Saat Anda Siap Melakukan 1 Kali Deploy & Build APK Release Nanti
1. **Sync & Rebuild Service di VM OCI (`ubuntu@168.110.209.168:/opt/rideon`):**
   - `rsync` perubahan `services/rideon-api/`, `services/payg/`, `docker/mysql/init/01_schema.sql`, dan `apps/admin-RideOn/` ke `/opt/rideon/`.
   - Rebuild `.next` untuk `admin-RideOn` dan rekreasi container `rideon_rideon-api_1`, `rideon_payg_1`, `rideon_admin_1`, serta reload `rideon_nginx_1`.
2. **Migrasi Skema Produksi OCI (TANPA Seed Katalog Dummy Lokal):**
   - Pastikan migrasi skema otomatis (`migrations.go`) membentuk kolom `customization_json` pada `store_menus`, kolom `service_type`, `store_id`, `banner_url` pada `promotions`, serta tabel `tourism_destinations`.
   - **JANGAN menjalankan seeder katalog lokal (`02_seed_lhokseumawe.sql` / `docker/seed-uploads/`) ke MySQL produksi OCI** — database produksi OCI dibiarkan **100% real** (restoran & menu diisi nyata oleh mitra dari `page_toko`, promo & destinasi wisata dikelola dari Web Admin, dan akun real serta provider AI Gemini tetap terjaga).
3. **Build 1 Kali Release APK `RideOn-Customer.apk`:**
   - Jalankan `JAVA_HOME=/home/leon/.sdkman/candidates/java/21.0.4-tem flutter build apk --release --dart-define=API_BASE_URL=https://api.rideon.my.id` di `apps/customer_app` dan salin ke `~/Downloads/rideon-apk/RideOn-Customer.apk`.

---

---

## 5. [RENCANA PENGEMBANGAN] Peningkatan Pergerakan Driver Realtime di Map (`customer_app` & `driver_app`)

Saat ini sinkronisasi posisi GPS dasar (`Geolocator.getPositionStream` → Firebase RTDB `driver_locations/$driverId` → `customer_app`) dan polyline rute berbasis **OSRM** (`router.project-osrm.org`) sudah berjalan. Berikut 4 peningkatan yang dijadwalkan pada tahap pengembangan berikutnya:

1. **Animasi interpolasi halus (*smooth gliding*) di map**:
   - Pada [simulated_map_view.dart](file:///d:/RideOn/apps/customer_app/lib/features/flexride/presentation/modules/map/simulated_map_view.dart) (`customer_app`) dan [driver_live_map.dart](file:///d:/RideOn/apps/driver_app/lib/widgets/driver_live_map.dart) (`driver_app`), marker driver saat ini langsung berpindah (*snap*) ke koordinat `lat/lng` terbaru.
   - Tambahkan `AnimationController` / `Tween` interpolasi koordinat agar pergerakan ikon driver terlihat mulus di antara pembaruan GPS.
2. **Rotasi arah kendaraan (*heading/bearing*)**:
   - `driver_app` sudah mengirim nilai `heading` ke RTDB `driver_locations/$driverId`, namun `customer_app` belum membaca `raw['heading']` dan belum memutar ikon motor/mobil mengikuti arah jalan.
3. **Recalculate rute & ETA dinamis di `customer_app`**:
   - `driver_app` (`DriverLiveMap`) sudah meminta rute OSRM dengan waypoint `driver → pickup → dropoff` dan otomatis *re-fetch* saat posisi driver berubah.
   - `customer_app` (`SimulatedMapView`) saat ini masih hanya meminta rute `pickup → dropoff`; perlu ditingkatkan agar juga mengikuti posisi driver terkini ke titik jemput/tujuan beserta ETA dinamis.
4. **Background location tracking penuh di Android (`driver_app`)**:
   - [location_service.dart](file:///d:/RideOn/apps/driver_app/lib/services/location_service.dart) masih memakai stream GPS foreground standar.
   - Tambahkan *Android Foreground Service notification* agar pengiriman lokasi ke RTDB tetap aktif saat driver berpindah ke aplikasi navigasi eksternal (Google Maps) atau saat layar mati.

---

## 6. [RENCANA PENGEMBANGAN] Auto-Cancel Pencarian Kurir & Auto-Refund ke Wallet `CUSTOMER` (Opsi B)

Saat ini di `services/rideon-api/handlers_orders.go`, order `SEARCHING_DRIVER` hilang dari radar driver setelah 15 menit (`offer_expires_at >= NOW() - 15 MINUTE`), namun status order tetap `SEARCHING_DRIVER` (*stuck*) dan belum ada *auto-refund* untuk pesanan `QRIS (PAID)`. Fondasi database **`wallets` (`owner_type = 'CUSTOMER'`)** dan **`orders.payment_status = 'REFUNDED'`** sudah tersedia.

1. **Background worker auto-timeout di `services/rideon-api`**:
   - Ticker periodik (tiap 30–60 detik) memantau order `SEARCHING_DRIVER`:
     - Menit ke-3: perluas radius & *re-broadcast* ke seluruh driver online.
     - Menit ke-5–7: notifikasi ke toko & customer (opsi **Cari Ulang**, **Ambil Sendiri**, atau **Batalkan**).
     - Batas akhir (5/10 menit sesuai konfigurasi): ubah status ke `CANCELLED` (`cancel_reason: "Tidak ada kurir yang tersedia"`) dan push update ke RTDB `live_orders/$orderId`.
2. **Auto-refund atomic & idempotent ke Wallet `CUSTOMER`**:
   - Jika order yang dibatalkan memiliki `payment_status = 'PAID'`, kreditkan `total_customer_pay` ke `wallets` (`owner_type = 'CUSTOMER'`), catat `wallet_transactions` bertipe **`REFUND_ORDER`**, dan ubah `orders.payment_status = 'REFUNDED'` dalam satu transaksi SQL.
   - Kirim notifikasi push ke customer bahwa dana telah dikembalikan ke Saldo Refund.
3. **Kontrol manual di `apps/page_toko` (`Detail Pesanan`)**:
   - Tambahkan timer pencarian kurir saat status `SEARCHING_DRIVER` serta tombol **Cari Ulang** dan **Batalkan (Kurir Tidak Ada)**.
4. **Tampilan Wallet / Dompet Utama di `apps/customer_app` (Tab Tengah Navbar)**:
   - Lokasi utama: **tab tengah `Dompet`** pada bottom navigation 5-tab simetris (`Beranda` | `Favorite` | **`Dompet`** | `Aktivitas` | `Chat`).
   - Fitur di halaman `Dompet`: kartu **Saldo RideOn**, tombol **Top Up QRIS** (`CUSTOMER_TOPUP`), tombol **Tarik Saldo** (`POST /v1/withdrawals` `owner_type: CUSTOMER`), daftar **Riwayat Transaksi & Refund** (`REFUND_ORDER`, `TOPUP_QRIS`, `WITHDRAWAL`), serta banner info pembayaran 1-klik pakai saldo.
   - Lokasi pendukung: **banner "Dana Dikembalikan ke Saldo Dompet"** pada detail order batal (`RangkumanAktivitasScreen`).

> [!NOTE]
> Lihat dokumen **[docs/20_revisi.md](file:///home/leon/Documents/Project/RideOn/docs/20_revisi.md)** untuk arsitektur direktori `uploads/`, katalog 8 toko & 15 menu, serta kredensial akun seed `page_toko` yang telah disepakati pada revisi final Tahap C5.

