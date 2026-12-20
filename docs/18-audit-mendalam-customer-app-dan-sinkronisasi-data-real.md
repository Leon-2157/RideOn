# Audit Mendalam Zero-Hardcode & Sinkronisasi Data Real Lintas-Ekosistem (Fokus Utama: `customer_app`)

Dokumen ini adalah **Single Source of Truth (SSOT)** hasil diskusi menyeluruh, temuan pengujian lapangan, dan audit kode baris demi baris untuk menghapus seluruh **template hardcode Figma di dalam kode Dart, data dummy statis, dan timer simulasi** agar ekosistem RideOn berjalan **100% berbasis data real dari MySQL (`rideon_db`) & Firebase RTDB**.

> **Catatan Ruang Lingkup, Prioritas, & Dokumen Pendamping:**
> - Fokus pengerjaan kita saat ini adalah menuntaskan **`customer_app` (beserta endpoint Backend, skema/seeder SQL, & Web Admin pendukungnya)** secara **lokal terlebih dahulu** tanpa menyentuh `page_toko` maupun `driver_app`, dan **tanpa melakukan deploy ke server OCI ataupun build APK release** sampai Anda selesai melakukan pengecekan & cross-check manual.
> - Daftar fitur/pekerjaan yang sengaja di-skip/ditunda sementara (seperti UI pengaturan varian menu di `page_toko` yang dikerjakan rekan tim Anda, pembersihan dummy internal `page_toko` & `driver_app`, implementasi penuh Dark Mode, serta jadwal 1 kali deploy & build APK release) dicatat secara khusus di **[docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md](file:///home/leon/Documents/Project/RideOn/docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md)**.

**Legenda Status Hasil Diskusi:**
- **[DISEPAKATI / DIGUNAKAN]** — Keputusan final yang telah disetujui untuk dieksekusi.
- **[DI-SKIP SEMENTARA -> LIHAT DOCS/19]** — Bagian yang sengaja ditunda agar tidak mengganggu aplikasi rekan tim, menjaga konsistensi visual Figma, atau menunggu cross-check manual selesai.
- **[TIDAK DIGUNAKAN / DIHAPUS]** — Data dummy statis di kode Dart, template hardcode Figma, timer simulasi, atau pola lama yang resmi dihapus dan dilarang dipakai.

---

## 1. Keputusan Utama yang Telah Disepakati Bersama

1. **[DISEPAKATI / DIGUNAKAN] Pemisahan Seed Katalog Lokal (`02_seed_lhokseumawe.sql` — 8 Resto & 14 Menu Unik) vs Database Produksi OCI yang 100% Real:**
   - Akun `anonymous` lama di Firebase Authentication (sisa prototipe 2 Nov 2026) dihapus.
   - Di file seeder MySQL lokal ([02_seed_lhokseumawe.sql](file:///home/leon/Documents/Project/RideOn/docker/mysql/init/02_seed_lhokseumawe.sql)), **seluruh data favorit (`user_favorites`), riwayat pesanan (`orders`), dan riwayat chat (`order_messages`) dikosongkan (`0` baris)** agar setiap akun customer baru benar-benar bersih tanpa riwayat palsu.
   - **Khusus lingkungan testing lokal (Docker di laptop)**, seeder MySQL diisi dengan **Katalog Gabungan Ringkas (8 Restoran + 14 Menu Unik + 3 Promo + 3 Wisata Figma)** yang seluruh fotonya disimpan di folder lokal `docker/seed-uploads/` dan di-mount ke `/uploads/seed/...` pada container `rideon-api` lokal:
     - **6 Restoran Figma:** `Banku City Resto & Cafe`, `Bakso Urat & Bakso Bakar Pak De`, `Kebab Turki Istanbul Express`, `Warung Padang Si Ujang`, `Ayam Bakar Madu Solo Juara`, dan `Pempek Cek Molek`.
     - **+ 2 Warung Khas Lhokseumawe:** `Mie Aceh & Martabak Bukit Indah` dan `Warkop Sanger & Kopi Khop Blang Pulo`.
     - **14 Menu Unik (`store_menus`):** Seluruh 14 menu wajib punya foto unik masing-masing (7 foto Figma yang sudah ada + 7 foto baru yang disediakan user), lengkap dengan `customization_json` dinamis (minuman seperti `Es Kopi Susu Gula Aren`, `Es Teh Manis`, dan `Kopi Sanger Arabika Gayo` memakai `Variant: Original / Less Sugar` tanpa topping).
     - **Promo (`promotions`) & Wisata (`tourism_destinations`):** 3 promo aktif (`BANKU20` khusus `Banku City Resto & Cafe`, `FLEXRIDEHEMAT`, `FLEXSENDAMAN`) dan 3 destinasi wisata Figma (`Gunung Rinjani`, `Ranu Kumbolo`, `Banda Neira`).
   - **Di server produksi OCI (`168.110.209.168`) nanti saat deploy**, seeder katalog lokal ini **TIDAK dijalankan** — database produksi tetap 100% real (hanya migrasi skema & pengaturan sistem, sedangkan restoran/menu diisi nyata oleh mitra melalui `page_toko` & Web Admin).
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Hardcode array katalog di dalam kode Dart pada mode live (`enableLocalFallback == false`), fallback foto palsu `AppAssets.foodNasiGoreng`, favorit bawaan pada akun baru, serta riwayat aktivitas/chat palsu.

2. **[DISEPAKATI / DIGUNAKAN] Prinsip Zero-Hardcode & Zero-Dummy di Seluruh Layar `customer_app`:**
   - Seluruh layar `customer_app` wajib menarik data murni dari endpoint REST API MySQL (`/v1/stores`, `/v1/menus`, `/v1/promotions`, `/v1/tourism`, `/v1/favorites`, `/v1/orders`, `/v1/auth/addresses`) dan Firebase RTDB.
   - Saat data di database kosong (misal akun baru membuka tab Favorit, Aktivitas, atau Chat Inbox, atau ketika semua toko sedang tutup/dihapus), aplikasi **wajib menampilkan Empty State yang jujur** (*"Belum ada favorit"*, *"Belum ada riwayat pesanan"*, *"Belum ada percakapan driver"*), **bukan** jatuh (*fallback*) ke daftar template Figma di kode Dart.
   - Komponen gambar (`RideOnNetworkImage` & `UserAvatar`) mendukung path aset (`assets/images/...` yang tersimpan di kolom `photo_url` / `image_url` MySQL) sekaligus URL jaringan (`/uploads/...` yang di-resolve via `CustomerApiService().resolveUrl()` atau `https://...`).
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Pola `if (list.isEmpty) return;` yang membiarkan list dummy Dart tetap tampil saat database mengembalikan array kosong `[]`.

3. **[DISEPAKATI / DIGUNAKAN] Rekomendasi Wisata (`tourism_destinations`), Promo (`promotions`) Deep-Link ke Restoran, & Input Kode Promo di Checkout:**
   - Buat tabel **`tourism_destinations`** di MySQL + endpoint `GET /v1/tourism` + endpoint CRUD Admin `/v1/admin/tourism` + menu **Manajemen Wisata** di Web Admin (`apps/admin-RideOn`).
   - Klik kartu Rekomendasi Wisata di Beranda `customer_app` wajib membuka **`WisataDetailScreen`** (foto, judul, lokasi/jarak, deskripsi lengkap, dan tombol *"Pesan FlexRide ke Tujuan Ini"*), baru dari tombol tersebut mengarah ke `FlexRideScreen`.
   - Tambahkan kolom opsional **`service_type` (`VARCHAR(32) NOT NULL DEFAULT 'ALL'` — `'ALL'`, `'FLEX_FOOD'`, `'FLEX_RIDE'`, `'FLEX_SEND'`)** dan **`store_id` (`VARCHAR(36) DEFAULT NULL`)** pada tabel **`promotions`** di MySQL ([01_schema.sql](file:///home/leon/Documents/Project/RideOn/docker/mysql/init/01_schema.sql) & `migrations.go`) serta pada form **Manajemen Promo** di Web Admin (`apps/admin-RideOn`).
   - Klik banner Promo di Beranda wajib membuka **`PromoDetailScreen`** (banner, judul, deskripsi S&K dari MySQL, masa berlaku, minimal order, kuota, info restoran/layanan terkait, kode voucher + tombol salin, dan tombol *"Gunakan Promo Sekarang"*).
   - Saat tombol **"Gunakan Promo Sekarang"** ditekan di `PromoDetailScreen`:
     - Kode voucher (`promo.code`) otomatis dibawa/dipasang (*auto-apply*) sehingga langsung terisi saat user masuk ke Checkout.
     - Jika promo terikat pada restoran tertentu (`promo.storeId != null`, misal: *Diskon 20% khusus Banku City Resto & Cafe*), aplikasi **langsung mengarahkan user masuk ke halaman `RestaurantView` restoran tersebut di `FlexFoodScreen`** (`initialStoreId: promo.storeId, initialPromoCode: promo.code`).
     - Jika promo bersifat umum untuk layanan tertentu (`FLEX_FOOD`, `FLEX_RIDE`, atau `FLEX_SEND`), aplikasi membuka halaman layanan tersebut dengan `initialPromoCode: promo.code` sudah terpasang otomatis.
   - Tambahkan baris **Input / Pilih Kode Promo (Voucher)** di halaman Checkout **FlexFood (`CheckoutView`)**, **FlexRide (`VehicleSelectionSheet`)**, dan **FlexSend (`ShoppingFormView` / `FlexSendScreen`)** yang memanggil `POST /v1/orders/estimate(promoCode: ...)` dan `POST /v1/orders(promoCode: ...)` untuk memotong tagihan (`discount_amount`) secara real-time.
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Direct jump kartu Wisata di Beranda langsung ke `FlexRideScreen`, serta klik Promo yang hanya memunculkan `SnackBar` tanpa mekanisme pakai voucher di Checkout.

4. **[DISEPAKATI / DIGUNAKAN] Kustomisasi Menu Dinamis Berbasis Database (`store_menus.customization_json` & `FoodCustomizationSheet`):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Pendekatan lama yang menge-hardcode pilihan *"Tingkat Kepedasan Level 1–3"*, *"Tambah Telur Dadar (+Rp 4.000)"*, *"Ekstra Kerupuk Kaleng (+Rp 2.000)"*, atau *"Variant Original / Less Sugar"* secara statis di dalam file Dart `food_customization_sheet.dart`.
   - **[DISEPAKATI / DIGUNAKAN]** Tambahkan kolom **`customization_json` (`TEXT DEFAULT NULL`)** pada tabel `store_menus` di MySQL ([01_schema.sql](file:///home/leon/Documents/Project/RideOn/docker/mysql/init/01_schema.sql) & `migrations.go`) dan sertakan pada respons `GET /v1/menus`, `GET /v1/stores/{id}`, serta `POST`/`PUT /v1/stores/{id}/menus`.
   - Di `customer_app`, `FoodCustomizationSheet` merender pilihan varian dan tambahan topping **100% secara dinamis berdasarkan `customization_json` milik menu tersebut dari database**:
     - **Contoh Menu Minuman di DB (`Es Kopi Susu Gula Aren`, `Es Teh Manis`):** `customization_json` berisi grup varian wajib `"Variant"` dengan opsi `["Original", "Less Sugar"]` dan `addons: []` (tanpa bagian Tambahan Topping, sesuai desain pemesanan minuman saat UTS).
     - **Contoh Menu Makanan di DB (`Bakso Urat`, `Nasi Goreng`, `Nasi Ayam Bakar`):** `customization_json` berisi grup varian `"Tingkat Kepedasan"` (`Level 1 (Tidak Pedas)`, `Level 2 (Pedas Sedang)`, `Level 3 (Pedas Banget)`) serta `addons` (`Tambah Telur Dadar +Rp 4.000`, `Ekstra Kerupuk Kaleng +Rp 2.000`).
     - **Menu Tanpa Varian (`customization_json == null` atau kosong):** `FoodCustomizationSheet` otomatis hanya menampilkan **Catatan Khusus untuk Restoran/Dapur + Jumlah Porsi**.
     - Saat customer menekan konfirmasi pesanan, pilihan varian dan addon yang dipilih otomatis dihitung ke subtotal harga dan digabungkan ke catatan item pesanan (`order_items.notes`, misal: `"Variant: Less Sugar • Kurangi es"`).
   - **[DI-SKIP SEMENTARA -> LIHAT DOCS/19]** UI pengaturan varian per-menu di aplikasi `apps/page_toko` tidak kita ubah sekarang karena sedang/sudah dikerjakan oleh rekan tim Anda; kontrak JSON `customization_json` didokumentasikan lengkap di [docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md](file:///home/leon/Documents/Project/RideOn/docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md).

5. **[DISEPAKATI / DIGUNAKAN] Alur Akun Google Baru (`has_password`), Verifikasi OTP Nomor WA & Email, Sinkronisasi Foto Profil Header, & Guard Pemesanan:**
   - Backend `/v1/auth/me` & `/v1/auth/google` mengembalikan flag boolean `has_password` (`false` untuk akun Google baru yang belum pernah membuat sandi mandiri).
   - Di menu **Keamanan Akun**: jika `has_password == false`, tampilkan form **"Buat Kata Sandi Akun"** tanpa kolom *"Kata Sandi Saat Ini"*.
   - Di menu **Nomor WhatsApp**: jika `has_password == false` atau `phone` kosong, langsung kirim & verifikasi **OTP WhatsApp 6 digit** tanpa meminta password akun.
   - Di menu **Alamat Email (`AlamatEmailScreen`)**: sembunyikan kolom password lama jika `has_password == false`, dan wajibkan verifikasi **OTP Email 6 digit (`EmailOtpService` ke `/v1/auth/otp/send` & `/v1/auth/otp/verify` channel `EMAIL`)** sebelum meng-update email di MySQL (`PUT /v1/auth/me`).
   - Di **Header Beranda (`HeaderBannerLogic` & `UserAvatar`)**: sinkronkan pembacaan foto profil & nama dengan `CustomerApiService().cachedAvatarUrl` / `cachedUserName`, dan perbaiki `UserAvatar` agar path relatif server `/uploads/customer_avatar/...` di-resolve ke URL HTTP backend (`api.resolveUrl()`), bukan dianggap path file lokal HP.
   - **Guard Pemesanan (FlexRide / FlexFood / FlexSend):** jika user belum memiliki Nomor WhatsApp terverifikasi (`phone` kosong) dan/atau belum membuat kata sandi keamanan akun (`has_password == false`), blokir pembuatan order dan munculkan dialog untuk mengarahkan user melengkapi Nomor WhatsApp & Kata Sandi terlebih dahulu.
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Memaksa input *"Kata Sandi Saat Ini"* pada akun Google yang belum punya sandi, mengubah email tanpa verifikasi OTP Email, serta mengizinkan checkout pesanan tanpa Nomor WhatsApp aktif.

6. **[DISEPAKATI / DIGUNAKAN] Penundaan Deploy Server OCI & Build APK Release Sampai Cross-Check Manual Selesai:**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Melakukan deploy ke server OCI `168.110.209.168` dan build `RideOn-Customer.apk` release di dalam tahapan eksekusi kode saat ini.
   - **[DISEPAKATI / DIGUNAKAN]** Seluruh pekerjaan Tahap C1–C4 dikerjakan pada kode lokal, file SQL seeder, dan diverifikasi dengan unit/widget test lokal terlebih dahulu. Setelah Anda memeriksa dan mengetes manual seluruh fitur `customer_app` hingga benar-benar cocok, barulah dilakukan **1 kali deploy ke server OCI dan 1 kali build APK release** (dicatat di [docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md](file:///home/leon/Documents/Project/RideOn/docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md)).

---

## 2. Fokus Utama Saat Ini: Daftar Lengkap 23 Titik Remediasi `customer_app` (+ Backend & Web Admin Pendukung)

### A. Beranda, Header Profil, & Pencarian Global (`features/home/` & `core/widgets/`)
1. **Temuan A1 — `PilihanTerlarisSection` ([food_section_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/home/presentation/modules/pilihan_terlaris/food_section_view.dart) & [food_section_logic.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/home/presentation/modules/pilihan_terlaris/food_section_logic.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Fallback ke `FoodSectionLogic.defaultItems` pada mode live (`!CustomerApiService.enableLocalFallback`).
   - **[DISEPAKATI / DIGUNAKAN]** Muat murni dari `GET /v1/menus` (yang terisi dari seed MySQL bergaya Figma). Jika database kosong, tampilkan empty state ringkas. Saat item diklik di Beranda ([beranda_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/home/presentation/pages/beranda_screen.dart)), teruskan objek menu tersebut (termasuk data `customization`) langsung ke `FlexFoodScreen(initialFood: ...)`.
2. **Temuan A2 — `CekPromoSection`, `PromoDetailScreen`, & Deep-Link Promo ke Restoran ([promo_section_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/home/presentation/modules/cek_promo/promo_section_view.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** `PromoLogic.defaultPromos` hardcode saat live dan aksi `SnackBar` saja saat promo diklik.
   - **[DISEPAKATI / DIGUNAKAN]** Muat daftar promo aktif dari `GET /v1/promotions` (beserta `service_type` dan `store_id`). Klik kartu promo membuka halaman **`PromoDetailScreen`** lengkap. Menekan tombol *"Gunakan Promo Sekarang"* di `PromoDetailScreen` otomatis memasang kode voucher (`initialPromoCode: promo.code`) dan:
     - Jika `promo.storeId` terisi (promo khusus sebuah restoran FlexFood), langsung membuka **`RestaurantView` restoran tersebut di `FlexFoodScreen`** dengan kode promo aktif.
     - Jika `promo.storeId == null`, membuka layanan sesuai `service_type` (`FlexFoodScreen`, `FlexRideScreen`, atau `FlexSendScreen`) dengan kode promo aktif.
3. **Temuan A3 — `RekomendasiWisataSection` & `WisataDetailScreen` ([wisata_section_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/home/presentation/modules/rekomendasi_wisata/wisata_section_view.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Hardcode wisata statis di kode Dart saat live dan direct jump ke `FlexRideScreen`.
   - **[DISEPAKATI / DIGUNAKAN]** Muat dari `GET /v1/tourism` (terisi 3 wisata seed di MySQL & dapat dikelola dari Web Admin), klik kartu membuka **`WisataDetailScreen`**, dan tombol *"Pesan FlexRide ke Tujuan Ini"* membuka `FlexRideScreen` dengan tujuan & koordinat terisi.
4. **Temuan A4 — `GlobalSearchScreen` ([global_search_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/home/presentation/pages/global_search_screen.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Penggabungan `[...defaults, ...liveMenus]` dan jarak hardcode `'1.2 km'`.
   - **[DISEPAKATI / DIGUNAKAN]** Pencarian murni dari data MySQL (`menus`, `stores`, `promotions`, `tourism`) + OpenStreetMap Nominatim + alamat tersimpan user.
5. **Temuan A5 — Sinkronisasi Foto Profil & Nama di `HeaderBannerLogic` & `UserAvatar` ([header_banner_logic.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/home/presentation/modules/header_banner/header_banner_logic.dart) & [user_avatar.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/core/widgets/user_avatar.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** `HeaderBannerLogic` yang hanya membaca `FirebaseAuth.instance.currentUser` (sehingga user yang login via REST API MySQL tampil sebagai `'Guest'` tanpa foto), serta `UserAvatar` baris 115 (`trimmed.startsWith('/')`) yang salah mengira URL relatif server `/uploads/customer_avatar/...` sebagai file lokal HP (`File(trimmed)`).
   - **[DISEPAKATI / DIGUNAKAN]** `HeaderBannerLogic` membaca `CustomerApiService().cachedAvatarUrl` & `cachedUserName` (selain Firebase/local profile). Di `UserAvatar`, jika `imagePath` diawali `/uploads/` (atau merupakan path server), resolve terlebih dahulu menggunakan `CustomerApiService().resolveUrl(trimmed)` dan render dengan `Image.network`.

### B. Halaman Favorit & Tombol Favorit Restoran (`features/favorit/` & `features/flexfood/`)
6. **Temuan B1 — Pembersihan Dummy `FavoritScreen` ([favorit_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/favorit/presentation/pages/favorit_screen.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Seluruh list initial dummy pada mode live (`_favoriteFoodItems`, `_favoriteDrinkItems`, `_favoriteRestaurants`, `_favoriteRideLocations`, `_favoriteSendLocations`) dan jarak hardcode `'1.2 km'`.
   - **[DISEPAKATI / DIGUNAKAN]** Mulai dengan list kosong `[]`, muat favorit kuliner murni dari `GET /v1/favorites` (memisahkan sub-filter `Makanan`, `Minuman`, dan `Restoran`). Jika kosong, tampilkan *Empty State* jujur di setiap tab. Hitung jarak toko dari GPS user via Haversine.
7. **Temuan B2 — Tombol Favorit Restoran (`♥`) di `RestaurantView` & Sumber Data Tab `FlexRide`/`FlexSend` di `FavoritScreen` ([restaurant_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/restaurant/restaurant_view.dart) & [favorit_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/favorit/presentation/pages/favorit_screen.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Tidak adanya tombol favorit toko di `RestaurantView` (yang membuat sub-tab `Restoran` di Favorit tidak pernah bisa diisi), serta tab `FlexRide` dan `FlexSend` di `FavoritScreen` yang tidak punya sumber data real.
   - **[DISEPAKATI / DIGUNAKAN]** Tambahkan tombol ikon hati (`♥`) pada header/kartu info toko di `RestaurantView` yang memanggil `POST /v1/favorites` (`target_type: 'STORE'`, `store_id`) dan `DELETE /v1/favorites/{id}`. Hubungkan tab `FlexRide` dan `FlexSend` di `FavoritScreen` ke daftar alamat/lokasi tersimpan milik user (`GET /v1/auth/addresses` / `OsmNominatimService.loadSavedAddresses()`), dan tampilkan *Empty State* jujur saat user belum menyimpan lokasi favorit.

### C. Halaman Aktivitas & Rangkuman Struk (`features/aktivitas/`)
8. **Temuan C1 — `AktivitasScreen` ([aktivitas_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/aktivitas/presentation/pages/aktivitas_screen.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** 3 kartu transaksi dummy (`Nasi Goreng Mas Fuad - Gufran`, `Pikri Haykal`, `Luthfi Fadil`) pada mode live dan kondisi `if (orders.isEmpty) return;`.
   - **[DISEPAKATI / DIGUNAKAN]** Mulai dengan `_activities = []`, muat murni dari `GET /v1/orders`. Jika belum ada transaksi, tampilkan *Empty State*.
9. **Temuan C2 — `RangkumanAktivitasScreen` & `ActivityRatingCard` ([rangkuman_aktivitas_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/aktivitas/presentation/pages/rangkuman_aktivitas_screen.dart)):**
   - **[TIDAK DIGUNAKAN / DIHAPUS]** Foto/nama driver fallback `Gufran`.
   - **[DISEPAKATI / DIGUNAKAN]** Tampilkan profil driver asli dari `CustomerOrder` dan simpan rating langsung ke `POST /v1/orders/{id}/rating`.
10. **Temuan C3 — `ActivityLoyaltyCard`, `ActivityDeliveryDetails`, & `ActivityPaymentDetails` di `RangkumanAktivitasScreen` ([activity_loyalty_card.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/aktivitas/presentation/modules/rangkuman/widgets/activity_loyalty_card.dart), [activity_delivery_details.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/aktivitas/presentation/modules/rangkuman/widgets/activity_delivery_details.dart), [activity_payment_details.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/aktivitas/presentation/modules/rangkuman/widgets/activity_payment_details.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Kartu hardcode `ActivityLoyaltyCard` (*"Keuntungan buat kamu: Plus & FlexStar"*) pada mode live (karena tidak ada tabel langganan/loyalty di database), alamat/jarak statis `'1 km'` di `ActivityDeliveryDetails`, serta daftar item & harga hardcode `'NASI GORENG + TELUR MATA SAPI (25.000)'`, `'ES TEH HIJAU'`, dan total `'29.500'` di `ActivityPaymentDetails`.
    - **[DISEPAKATI / DIGUNAKAN]** Sembunyikan `ActivityLoyaltyCard` pada mode live (`!CustomerApiService.enableLocalFallback`). Hubungkan `ActivityDeliveryDetails` ke `pickupAddress`, `dropoffAddress`, dan `distanceKm` asli dari `CustomerOrder`. Hubungkan `ActivityPaymentDetails` ke daftar `items` asli dari `CustomerOrder` (lengkap dengan catatan varian/topping), `itemsSubtotal`, `deliveryFee`, `appServiceFee`, `discountAmount` (diskon promo), `totalCustomerPay`, dan `paymentMethod`.

### D. Halaman Chat, Inbox, & Panggilan Suara WebRTC (`features/chat/`)
11. **Temuan D1 — `ChatInboxView` & `ChatScreen` ([inbox_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/chat/presentation/modules/inbox/inbox_view.dart) & [chat_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/chat/presentation/pages/chat_screen.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Kartu inbox driver hardcode `Pikri Haykal (BG 4563 R - Honda Vario 160 Hitam)` dan 7 pesan chat dummy Pasar Sukaramai pada mode live.
    - **[DISEPAKATI / DIGUNAKAN]** Tab Chat Inbox hanya menampilkan kartu **CS AI RideOn** secara default, ditambah daftar room chat Driver dari order nyata user (`GET /v1/orders` yang sudah memiliki `driver_id`).
12. **Temuan D2 — Status Online Driver & `VoiceCallOverlay` ([conversation_header.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/chat/presentation/modules/conversation/conversation_header.dart) & [voice_call_overlay.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/chat/presentation/modules/call/voice_call_overlay.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Label `Online` statis, nama fallback `'Fikri haykal (Driver)'`, serta `_connectTimer` 2 detik yang memaksa `_isConnected = true` dan melompat ke `_secondsElapsed = 92` (`01:32`).
    - **[DISEPAKATI / DIGUNAKAN]** Status Online/Offline membaca real-time dari RTDB `driver_locations/{driverId}` / `driver_presence/{driverId}`. Tombol telepon hanya aktif bila driver online pada order aktif, tetap berstatus `Berdering...` sampai RTDB `/calls/{orderId}/status == 'CONNECTED'`, dan durasi mulai dari **`00:00`**.

### E. Modul FlexFood (`features/flexfood/`)
13. **Temuan E1 — `FoodGridView`, `RestaurantView`, & `Top20LeaderboardSheet` ([food_grid_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/food_grid/food_grid_view.dart), [restaurant_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/restaurant/restaurant_view.dart), [top20_leaderboard_sheet.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/leaderboard/top20_leaderboard_sheet.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Penggunaan katalog hardcode `FlexFoodCatalog` pada mode live (termasuk penyisipan manual `drinkDemos` di `FoodGridView` yang tadi dipakai sementara untuk demo UTS), 3 menu hardcode di `RestaurantView`, `(250+ ulasan)`, dan jarak `'1.2 km'`.
    - **[DISEPAKATI / DIGUNAKAN]** Muat seluruh restoran murni dari `GET /v1/stores` dan seluruh menu (makanan & minuman kopi `Es Kopi Susu Gula Aren`) murni dari `GET /v1/menus` (yang datanya disuplai dari MySQL seeder `02_seed_lhokseumawe.sql`), lengkap dengan chip filter kategori **`Minuman`** di `FoodGridView`.
14. **Temuan E2 — `FoodCustomizationSheet` Berbasis `customization_json` Database ([food_customization_sheet.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/customization/food_customization_sheet.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Hardcode statis Level Pedas 1–3, Telur Dadar (+Rp 4.000), Kerupuk (+Rp 2.000), maupun hardcode boolean `isDrink` di kode Dart.
    - **[DISEPAKATI / DIGUNAKAN]** `FoodCustomizationSheet` membaca objek kustomisasi (`MenuCustomization`) dari kolom `customization_json` milik menu di database MySQL:
      - Menampilkan grup pilihan radio (misal: **`Variant` -> `Original`, `Less Sugar`** untuk minuman kopi/teh; atau **`Tingkat Kepedasan` -> `Level 1..3`** untuk makanan pedas) apabila didefinisikan di `customization_json`.
      - Menampilkan daftar checkbox tambahan/topping (misal: `Tambah Telur Dadar +Rp 4.000`) hanya apabila array `addons` di `customization_json` tidak kosong (sehingga untuk minuman yang `addons: []`, bagian Tambahan Topping otomatis tidak ditampilkan).
      - Selalu menampilkan **Catatan Khusus untuk Restoran/Dapur** dan **Jumlah Porsi**.
15. **Temuan E3 — Alamat Antar, Estimasi Ongkir, & `FoodTrackingView` ([flexfood_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/pages/flexfood_screen.dart) & [food_tracking_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/tracking/food_tracking_view.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Alamat `'Jl. Brawl No. 77'`, ongkir statis `Rp 8.000`, timer simulasi 3 detik, dan driver hardcode `'Muhammad Luthfi Fadil (BK 789 M)'`.
    - **[DISEPAKATI / DIGUNAKAN]** Gunakan lokasi GPS / alamat tersimpan user, hitung ongkir via `POST /v1/orders/estimate`, dan tampilkan profil driver asli dari database setelah driver menerima order.

### F. Modul FlexRide (`features/flexride/`)
16. **Temuan F1 — `LocationPickerModule` ([location_picker_module.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexride/presentation/modules/location_picker/location_picker_module.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Jarak palsu `'8,9 km'` dan `'5,7 km'` pada alamat tersimpan yang belum diatur.
    - **[DISEPAKATI / DIGUNAKAN]** Tampilkan alamat tersimpan nyata milik user & hasil pencarian OpenStreetMap Nominatim dengan jarak Haversine nyata.
17. **Temuan F2 — `DriverSearchingView`, `DriverTrackingSheet`, `SimulatedMapView`, & Dialog Selesai Order ([flexride_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexride/presentation/pages/flexride_screen.dart), [driver_tracking_sheet.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexride/presentation/modules/driver_tracking/driver_tracking_sheet.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Hardcode `'Jl. Brawl'`, `'Temui Bapak Pikri di depan Mr.DIY'`, `'Pikri Haykal'`, `'Fikri Haikal'`, `'BG 4563 R'`, `'Honda Vario 160 Hitam'`, `'Muhammad Taufiq'`, dan `'ORD-982184-FLX'`.
    - **[DISEPAKATI / DIGUNAKAN]** Tampilkan alamat jemput/tujuan, nama customer, kode order (`order_code`), serta nama, plat, kendaraan, dan foto driver asli dari `CustomerOrder` & RTDB `live_orders/{orderId}`.

### G. Modul FlexSend (`features/flexsend/`)
18. **Temuan G1 — Pre-fill Lokasi & Barang Belanjaan Dummy di `FlexSendScreen` ([flexsend_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/pages/flexsend_screen.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Pre-fill otomatis `Pasar Tradisional Terdekat` (`Daging Sapi Rp 120.000`, dll.) & `Apotek Kimia Farma` (`Minyak Kayu Putih Rp 25.000`), serta rumus ongkir hardcode (`12000` + `2000`) pada mode live.
    - **[DISEPAKATI / DIGUNAKAN]** Form FlexSend mulai kosong bersih pada mode live, dan estimasi ongkir dihitung via `POST /v1/orders/estimate` (`service_type: 'FLEX_SEND'`).
19. **Temuan G2 — Timer Auto-Loncat 4,5 Detik & Receipt Hardcode di FlexSend ([shopping_progress_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/modules/tracking/shopping_progress_view.dart), [delivering_progress_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/modules/tracking/delivering_progress_view.dart), [shopping_receipt_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/modules/receipt/shopping_receipt_view.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** `_autoTransitionTimer` 4,5 detik, `_itemCheckTimer` 1,2 detik, `_arrivedTimer` 4,5 detik, nomor order acak `'ORD-FS-${Random()}'`, dan nama driver hardcode `'Pikri Haykal (BG 4563 R)'` pada mode live.
    - **[DISEPAKATI / DIGUNAKAN]** Transisi tahapan FlexSend murni dikendalikan oleh update status order dari `driver_app` melalui MySQL & RTDB `live_orders/{orderId}`.

### H. Pembayaran QRIS Asli & Input Kode Promo (Voucher) di Ketiga Layanan (FlexFood, FlexRide, FlexSend)
20. **Temuan H1 — Render Barcode QRIS Asli dari `PAYG_STATIC_QRIS` ([checkout_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/checkout/checkout_view.dart), [vehicle_selection_sheet.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexride/presentation/modules/vehicle_selection/vehicle_selection_sheet.dart), [shopping_receipt_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/modules/receipt/shopping_receipt_view.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** `Icon(Icons.qr_code_scanner_rounded)`, timer auto-lunas 5 detik, dan tombol simulasi bypass pembayaran pada mode live.
    - **[DISEPAKATI / DIGUNAKAN]** Render gambar **QR Code matriks asli yang bisa di-scan m-banking/e-wallet** (`QrisMatrixImage`) dari `qr_png_base64` / `_qrisPayment!.qrisPayload`, lengkap dengan nominal tagihan, kode referensi, tombol cek status, dan deteksi lunas otomatis via RTDB & MacroDroid webhook.
21. **Temuan H2 — Input & Pemakaian Kode Promo (Voucher) di Checkout FlexFood, FlexRide, & FlexSend ([checkout_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/checkout/checkout_view.dart), [vehicle_selection_sheet.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexride/presentation/modules/vehicle_selection/vehicle_selection_sheet.dart), [shopping_form_view.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/modules/shopping_form/shopping_form_view.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Checkout tanpa field kode promo yang menyebabkan parameter `promoCode` pada `estimateOrder` dan `createOrder` tidak pernah terpakai.
    - **[DISEPAKATI / DIGUNAKAN]** Tambahkan baris **Kode Promo / Voucher** (bisa ketik manual, pilih dari daftar promo aktif `GET /v1/promotions`, atau otomatis terisi dari tombol *"Gunakan Promo Sekarang"* di `PromoDetailScreen`). Saat kode promo dipasang/dihapus, panggil `POST /v1/orders/estimate(promoCode: ...)` untuk menampilkan potongan harga (`discountAmount`) secara real-time dan kirimkan `promoCode` tersebut ke `POST /v1/orders`.

### I. Pengaturan Akun, Verifikasi OTP Email, & Persistensi Tema (`features/pengaturan/`)
22. **Temuan I1 — `AlamatEmailScreen` Tanpa Paksaan Password Lama (`has_password == false`) & Verifikasi OTP Email ([alamat_email_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/pengaturan/presentation/pages/alamat_email_screen.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** Memaksa input password lama pada user login Google/WA (`has_password == false`) dan langsung mengganti email di database tanpa verifikasi OTP saat `api.hasSession == true`.
    - **[DISEPAKATI / DIGUNAKAN]** Sembunyikan field password lama bila `has_password == false`, dan wajibkan pengiriman & verifikasi **6 digit OTP Email (`EmailOtpService` ke `/v1/auth/otp/send` & `/v1/auth/otp/verify` channel `EMAIL`)** ke alamat email baru sebelum memanggil `PUT /v1/auth/me`.
23. **Temuan I2 — Persistensi Pilihan `"Ubah Tema"` di `PengaturanAkunScreen` ([pengaturan_akun_screen.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/pengaturan/presentation/pages/pengaturan_akun_screen.dart)):**
    - **[TIDAK DIGUNAKAN / DIHAPUS]** State `_selectedTheme = 'Ikuti Sistem'` yang hanya tersimpan di memori lokal widget sehingga selalu ter-reset saat user keluar-masuk halaman Pengaturan Akun.
    - **[DISEPAKATI / DIGUNAKAN]** Simpan dan muat pilihan tema (`Mode Terang`, `Mode Gelap`, `Ikuti Sistem`) menggunakan `SharedPreferences` (`customer_theme_preference`). *(Catatan: perombakan penuh palet warna Dark Mode di seluruh layar di-skip sementara dan dicatat di `docs/19` agar tidak merusak identitas warna Figma lavender-putih saat ini).*

---

## 3. Catatan Keterkaitan Lintas-Aplikasi & Bagian yang Di-Skip Sementara

Seluruh pekerjaan yang berkaitan dengan aplikasi lain (`page_toko` dan `driver_app`), Dark Mode penuh, maupun tahap deploy produksi sengaja **di-skip sementara** dan didokumentasikan secara terpisah di **[docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md](file:///home/leon/Documents/Project/RideOn/docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md)**, meliputi:
1. **[DI-SKIP SEMENTARA -> LIHAT DOCS/19]** UI pengaturan varian & topping per-menu di `apps/page_toko` (dikerjakan oleh rekan tim Anda; backend & `customer_app` sudah menyiapkan kolom `customization_json` agar langsung kompatibel).
2. **[DI-SKIP SEMENTARA -> LIHAT DOCS/19]** Pembersihan sisa fallback dummy di `apps/page_toko` & `apps/driver_app`.
3. **[DI-SKIP SEMENTARA -> LIHAT DOCS/19]** Implementasi penuh Dark Mode di seluruh layar `customer_app` (pilihan tema sudah disimpan di `SharedPreferences`, namun styling semua layar tetap mengunci konsistensi desain Figma Light Lavender).
4. **[DI-SKIP SEMENTARA -> LIHAT DOCS/19]** Deploy ke server OCI `168.110.209.168`, eksekusi seeder SQL ke MySQL produksi, dan build ulang `RideOn-Customer.apk` release (menunggu pengecekan & tes manual Anda selesai).

---

## 4. Urutan Tahap Eksekusi Lokal (Fokus `customer_app` + Backend/SQL/Admin Pendukung — Tanpa Deploy & Tanpa Build APK Release)

- **Tahap C1 — Backend (`rideon-api`, `payg`), Skema & Seeder SQL (`01_schema.sql`, `02_seed_lhokseumawe.sql`), & Web Admin (`admin-RideOn`):**
  1. Di [01_schema.sql](file:///home/leon/Documents/Project/RideOn/docker/mysql/init/01_schema.sql) dan `services/rideon-api/migrations.go`:
     - Tambahkan tabel `tourism_destinations`.
     - Tambahkan kolom `customization_json` (`TEXT DEFAULT NULL`) pada tabel `store_menus`.
     - Tambahkan kolom `service_type` (`VARCHAR(32) NOT NULL DEFAULT 'ALL'`) dan `store_id` (`VARCHAR(36) DEFAULT NULL`) pada tabel `promotions`.
  2. Susun ulang [02_seed_lhokseumawe.sql](file:///home/leon/Documents/Project/RideOn/docker/mysql/init/02_seed_lhokseumawe.sql) agar:
     - Menyertakan **Restoran & Menu sesuai desain Figma** (`Banku City Resto & Cafe`, `Bakso Urat & Bakso Bakar Pak De`, `Kebab Turki Istanbul Express`, `Warung Padang Si Ujang`, `Ayam Bakar Madu Solo Juara`, `Pempek Cek Molek`) beserta menu makanan & minuman **`Es Kopi Susu Gula Aren`** (`assets/images/drink/image.png`), lengkap dengan isi `customization_json` (Minuman memiliki `Variant: Original / Less Sugar` tanpa topping; Makanan tertentu memiliki `Tingkat Kepedasan` & `Tambahan Topping`),
     - Menyertakan 3 Promo (termasuk promo dengan `service_type: 'FLEX_FOOD'` dan `store_id` restoran tertentu untuk menguji deep-link Promo -> Restoran -> Checkout) & 3 Destinasi Wisata (`Gunung Rinjani`, `Ranu Kumbolo`, `Banda Neira`),
     - Mengosongkan `user_favorites`, `orders`, dan `order_messages` (`0` baris).
  3. Di `services/rideon-api`, `services/payg`, dan `apps/admin-RideOn`:
     - Tambahkan endpoint `GET /v1/tourism` & CRUD `/v1/admin/tourism` + panel CRUD **Manajemen Wisata** di Web Admin (`apps/admin-RideOn`).
     - Sertakan `service_type` & `store_id` pada `/v1/promotions` & `/v1/admin/promotions` + form **Manajemen Promo** di Web Admin.
     - Sertakan `customization_json` pada `/v1/menus` & `/v1/stores/{id}`, `qr_png_base64` di `services/payg`, `has_password` di `/v1/auth/me` & `/v1/auth/google`, serta detail profil driver pada `/v1/orders`.
- **Tahap C2 — `customer_app` Bagian Auth, Pengaturan Akun, Header Profil, Beranda, Detail Wisata, Detail Promo (Deep-Link Restoran), Favorit, Aktivitas, & Chat/Call:**
  1. Implementasi form **"Buat Kata Sandi Akun"** (saat `has_password == false`), verifikasi Nomor WA via OTP langsung, verifikasi perubahan Email di `AlamatEmailScreen` via **OTP Email (`EmailOtpService`)** tanpa memaksa password lama bila `has_password == false`, persistensi pilihan `"Ubah Tema"` ke `SharedPreferences`, serta Guard wajib Nomor WA + Kata Sandi sebelum membuat order.
  2. Sinkronkan `HeaderBannerLogic` & `UserAvatar` dengan `CustomerApiService().cachedAvatarUrl` (resolve `/uploads/...` via `api.resolveUrl()`).
  3. Buat **`WisataDetailScreen`** dan **`PromoDetailScreen`** (dengan tombol *"Gunakan Promo Sekarang"* yang meng-auto-apply kode promo dan melakukan deep-link langsung ke `RestaurantView` restoran terkait bila `promo.storeId != null`). Hubungkan `PilihanTerlarisSection`, `CekPromoSection`, `RekomendasiWisataSection`, dan `GlobalSearchScreen` murni ke MySQL + OSM tanpa data dummy statis di Dart.
  4. Bersihkan seluruh data dummy pada `FavoritScreen` (dan hubungkan tab `FlexRide`/`FlexSend` ke alamat tersimpan user), `AktivitasScreen`, `RangkumanAktivitasScreen` (sembunyikan `ActivityLoyaltyCard` di mode live, hubungkan `ActivityDeliveryDetails` & `ActivityPaymentDetails` ke item/varian/ongkir/diskon order nyata), `ChatInboxView`, `ChatScreen`, dan `VoiceCallOverlay` (status Online driver real-time dari RTDB & timer telepon mulai dari `00:00` hanya saat `CONNECTED`).
- **Tahap C3 — `customer_app` Bagian FlexFood (Katalog, Favorit Toko, `FoodCustomizationSheet` Dinamis dari DB), FlexRide, FlexSend, Input Voucher Checkout, & QRIS Asli:**
  1. Hubungkan `FoodGridView` (lengkap dengan filter kategori `Minuman`), `RestaurantView` (lengkap dengan tombol ikon Hati `♥` untuk favorit/unfavorit restoran ke `/v1/favorites`), dan `Top20LeaderboardSheet` murni ke `GET /v1/stores` & `GET /v1/menus`.
  2. Ubah `FoodCustomizationSheet` agar merender pilihan varian (`Variant: Original / Less Sugar` untuk minuman, `Tingkat Kepedasan` untuk makanan) dan `Tambahan Topping` **100% secara dinamis dari `customization_json` database** (atau cukup Jumlah Porsi + Catatan Dapur bila menu tidak memiliki `customization_json`), serta gunakan alamat user & `POST /v1/orders/estimate` di Checkout.
  3. Tambahkan baris **Input / Pilih Kode Promo (Voucher)** di halaman Checkout FlexFood (`CheckoutView`), FlexRide (`VehicleSelectionSheet`), dan FlexSend (`ShoppingFormView` / `FlexSendScreen`) yang terintegrasi dengan `initialPromoCode` dari `PromoDetailScreen`, `POST /v1/orders/estimate(promoCode)`, dan `POST /v1/orders(promoCode)`.
  4. Hapus pre-fill belanjaan dummy & timer auto-loncat 4,5 detik di `FlexSendScreen` / `ShoppingProgressView` / `DeliveringProgressView`; hapus hardcode `Pikri Haykal` / `Fikri Haikal` / `Luthfi` / `Jl. Brawl` / `ORD-982184-FLX` di `FlexRideScreen`, `FoodTrackingView`, dan `ShoppingReceiptView`.
  5. Render **matriks QR Code QRIS asli** (`QrisMatrixImage`) dari `qr_png_base64` di ketiga halaman pembayaran (FlexFood, FlexRide, FlexSend).
- **Tahap C4 — Verifikasi Testing Lokal (Tanpa Deploy OCI & Tanpa Build APK Release):**
  1. Jalankan `go test ./...` pada microservice Go (`rideon-api`, `payg`, `ai-service`).
  2. Jalankan `npm run build` pada Web Admin (`apps/admin-RideOn`).
  3. Jalankan `flutter analyze` (`0 issues`) dan `flutter test` (`100% pass`, termasuk unit/widget test untuk `FoodCustomizationSheet` berbasis `customization_json` Makanan vs Minuman, `WisataDetailScreen`, `PromoDetailScreen` + deep-link promo restoran & input voucher checkout, `QrisMatrixImage`, `UserAvatar` `/uploads/...`, dan Empty State live mode) pada `apps/customer_app`.
  4. **STOP setelah verifikasi lokal lulus** agar Anda dapat melakukan pengecekan kode dan tes manual di `customer_app` terlebih dahulu sebelum tahap deploy & build APK release dilakukan.

---

## 5. Tahap C5 — Hasil Cross-Check Perangkat Fisik & Penyempurnaan 100% Figma (Pasca-C4)

Bagian ini mencatat perbaikan lanjutan hasil diskusi `/grill-me` setelah pengujian pertama di perangkat fisik (di mana HP masih terhubung ke database OCI lama dan ditemukan beberapa ketidaksesuaian UI/UX):

### C5.1 — Lingkungan Testing Lokal Docker (Laptop) Tanpa Menyentuh Server OCI
- Jalankan container lokal **MySQL + `rideon-api` + `payg` + `nginx` (port `8088`)** lewat [compose.yaml](file:///home/leon/Documents/Project/RideOn/compose.yaml) agar seluruh tes manual HP terhubung ke backend & database lokal (`flutter run --dart-define=API_BASE_URL=http://<IP-LAPTOP>:8088`), sementara server OCI `168.110.209.168` tidak disentuh sama sekali.
- Mount folder lokal repo `docker/seed-uploads/` ke `/app/uploads/seed` pada container `rideon-api` lokal sehingga semua foto seed lokal dilayani melalui `/uploads/seed/...` (format identik dengan upload `page_toko`) dan tampil konsisten di `customer_app` maupun Web Admin lokal tanpa membengkakkan ukuran APK.
- **[DISEPAKATI / DIGUNAKAN]** Seed katalog lokal ini **hanya dipakai di lingkungan Docker lokal**. Saat deploy ke server produksi OCI nanti, data restoran & menu produksi tetap 100% real dari `page_toko` & Web Admin (lihat [docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md](file:///home/leon/Documents/Project/RideOn/docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md)).

### C5.2 — Katalog Seed Lokal Gabungan Ringkas (8 Restoran, 14 Menu Unik) & Daftar 7 Foto Tambahan
Setiap menu wajib memiliki foto unik sendiri (tanpa pinjam foto menu lain). Setiap restoran di luar `Banku City Resto & Cafe` (yang punya spanduk khusus) menggunakan foto menu andalannya masing-masing sebagai logo/banner sehingga 8 restoran otomatis punya tampilan berbeda:

| No | Restoran | Menu | Kategori | Kustomisasi DB (`customization_json`) | Status Foto & Target File (`docker/seed-uploads/...`) |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | Banku City Resto & Cafe | `Es Kopi Susu Gula Aren` | Minuman | `Variant`: Original / Less Sugar (tanpa topping) | ✅ Sudah ada (`assets/images/drink/image.png` → `/uploads/seed/drink/kopi_susu_gula_aren.png`) |
| 2 | Banku City Resto & Cafe | `Nasi Goreng` | Ayam & Nasi | `Tingkat Kepedasan` + Addons | ✅ Sudah ada (`img_food_nasi_goreng.png` → `/uploads/seed/food/nasi_goreng.png`) |
| 3 | Banku City Resto & Cafe | `Burger Daging` | Cepat Saji | Tanpa varian (catatan dapur saja) | ❌ **FOTO BARU #1** → `docker/seed-uploads/food/burger_daging.jpg` |
| 4 | Banku City Resto & Cafe | `Es Teh Manis` | Minuman | `Variant`: Original / Less Sugar (tanpa topping) | ❌ **FOTO BARU #2** → `docker/seed-uploads/drink/es_teh_manis.jpg` |
| 5 | Bakso Urat & Bakso Bakar Pak De | `Bakso Urat` | Bakso & Mie | `Tingkat Kepedasan` + Addons | ✅ Sudah ada (`img_food_bakso_urat.png` → `/uploads/seed/food/bakso_urat.png`) |
| 6 | Bakso Urat & Bakso Bakar Pak De | `Bakso Bakar` | Bakso & Mie | `Tingkat Kepedasan` + Addon Kerupuk | ✅ Sudah ada (`img_food_bakso_bakar.png` → `/uploads/seed/food/bakso_bakar.png`) |
| 7 | Bakso Urat & Bakso Bakar Pak De | `Mie Ayam Mang Joni` | Bakso & Mie | `Tingkat Kepedasan` + Addons | ❌ **FOTO BARU #3** → `docker/seed-uploads/food/mie_ayam.jpg` |
| 8 | Kebab Turki Istanbul Express | `Kebab Turki` | Cepat Saji | `Tingkat Kepedasan` (tanpa topping) | ✅ Sudah ada (`img_food_kebab_turki.png` → `/uploads/seed/food/kebab_turki.png`) |
| 9 | Warung Padang Si Ujang | `Rendang Si Ujang` | Ayam & Nasi | `Tingkat Kepedasan` + Addons | ✅ Sudah ada (`img_food_rendang_si_ujang.png` → `/uploads/seed/food/rendang_si_ujang.png`) |
| 10 | Ayam Bakar Madu Solo Juara | `Nasi Ayam Bakar` | Ayam & Nasi | `Tingkat Kepedasan` + Addons | ✅ Sudah ada (`img_food_nasi_ayam_bakar.png` → `/uploads/seed/food/nasi_ayam_bakar.png`) |
| 11 | Pempek Cek Molek | `Pempek Palembang` | Cepat Saji | Tanpa varian (catatan dapur saja) | ❌ **FOTO BARU #4** → `docker/seed-uploads/food/pempek_palembang.jpg` |
| 12 | Mie Aceh & Martabak Bukit Indah | `Mie Aceh Goreng Daging Sapi` | Bakso & Mie | `Tingkat Kepedasan` + Addons | ❌ **FOTO BARU #5** → `docker/seed-uploads/food/mie_aceh_goreng.jpg` |
| 13 | Mie Aceh & Martabak Bukit Indah | `Martabak Telur Aceh` | Cepat Saji | `Tingkat Kepedasan` (tanpa topping) | ❌ **FOTO BARU #6** → `docker/seed-uploads/food/martabak_telur_aceh.jpg` |
| 14 | Warkop Sanger & Kopi Khop Blang Pulo | `Kopi Sanger Arabika Gayo` | Minuman | `Variant`: Original / Less Sugar (tanpa topping) | ❌ **FOTO BARU #7** → `docker/seed-uploads/drink/kopi_sanger.jpg` |

*(Wisata tetap 3 destinasi Figma `Gunung Rinjani`, `Ranu Kumbolo`, `Banda Neira` dan 3 banner promo Beranda `img_promo_1..3.jpg` yang fotonya sudah lengkap.)*

### C5.3 — Penghapusan Elemen Non-Figma & Fallback Foto Palsu (`customer_app`)
1. **[TIDAK DIGUNAKAN / DIHAPUS] Tombol `"Tanya AI Menu"` & Seluruh Carousel Banner Promo di Halaman `FlexFood` (`food_grid_view.dart`):**
   - Hapus bersih tombol `btn_ai_food_recommender` (`"Tanya AI Menu"` beserta sheet AI-nya) dan seluruh section banner promo di atas tab `Semua / Menu / Restoran` pada `FoodGridView`.
   - Promo hanya ditampilkan di **Beranda (`CekPromoSection`)** → klik membuka `PromoDetailScreen` → tombol *"Gunakan Promo Sekarang"* wajib langsung berpindah ke layanan yang sesuai (`FlexFood` / `RestaurantView` jika `store_id` terisi, `FlexRide`, atau `FlexSend`) dengan kode voucher terpasang otomatis (tidak pernah hanya muncul notifikasi).
2. **[TIDAK DIGUNAKAN / DIHAPUS] Tombol Saran Balasan Cepat AI di Chat Driver (`chat_screen.dart`):**
   - Hapus tombol `btn_ai_quick_replies` dari layar percakapan Driver; fitur AI di `customer_app` hanya tersisa pada ruang **Customer Service AI** di tab Chat sesuai desain awal.
3. **[TIDAK DIGUNAKAN / DIHAPUS] Fallback Foto Palsu `AppAssets.foodNasiGoreng` pada Mode Live:**
   - Hapus seluruh `fallbackAsset: AppAssets.foodNasiGoreng` dan default `m.photoUrl.isNotEmpty ? m.photoUrl : AppAssets.foodNasiGoreng` di mode live (`FoodGridView`, `RestaurantView`, `Top20LeaderboardSheet`, `FavoritScreen`, `FavoriteCardWidget`, `FoodCustomizationSheet`). Apabila URL foto gagal dimuat/kosong, tampilkan placeholder ikon netral lavender dari `RideOnNetworkImage` — **tidak pernah menampilkan foto nasi goreng palsu**.

### C5.4 — Jarak Otomatis Real-Time ala Gojek/Maxim (`customer_app`)
- **[TIDAK DIGUNAKAN / DIHAPUS]** Label jarak statis `'Sekitar Anda'` di `FoodGridView` dan `'Lokasi mitra'` di `FavoritScreen`.
- **[DISEPAKATI / DIGUNAKAN]** Terapkan urutan prioritas lokasi otomatis di `FoodGridView`, `RestaurantView`, `FavoritScreen`, dan `GlobalSearchScreen`:
  1. **Prioritas 1 — GPS Real-Time Perangkat:** Minta izin lokasi secara eksplisit bila belum diberikan dan perbarui koordinat user secara otomatis saat halaman dibuka/berpindah tempat sehingga jarak `km` ke restoran & menu selalu real-time seperti Gojek/Maxim.
  2. **Prioritas 2 — Alamat Utama (`Pengaturan > Lokasi Anda`):** Jika GPS mati atau izin ditolak, otomatis gunakan koordinat alamat utama (`is_default == true`) milik user.
  3. **Prioritas 3 — Sembunyikan Label Jarak:** Jika keduanya tidak tersedia, sembunyikan badge/teks jarak sepenuhnya.

---

> [!IMPORTANT]
> **SSOT Pembaruan Final & Revisi Struktur File:**
> Seluruh hasil kesepakatan final perancangan penataan folder `uploads/` (`uploads/restoran/<slug>/...`, `uploads/promo-RideOn/`, `uploads/wisata/`), daftar lengkap 15 menu unik, akun seed login `page_toko`, dan rencana eksekusi teknis C5 kini telah didokumentasikan dan di-supersede secara terpadu pada **[docs/20_revisi.md](file:///home/leon/Documents/Project/RideOn/docs/20_revisi.md)**.

