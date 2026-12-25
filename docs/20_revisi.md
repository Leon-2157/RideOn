# Dokumen Revisi & Rencana Eksekusi Final Tahap C5 (`docs/20_revisi.md`)

Dokumen ini merupakan **Single Source of Truth (SSOT) FINAL** untuk eksekusi Tahap C5. Dokumen ini telah melalui audit menyeluruh terhadap **[docs/18](file:///home/leon/Documents/Project/RideOn/docs/18-audit-mendalam-customer-app-dan-sinkronisasi-data-real.md)**, **[docs/19](file:///home/leon/Documents/Project/RideOn/docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md)**, kode asli di repositori, serta seluruh hasil sesi wawancara **/grill-me**.

> [!IMPORTANT]
> **Keputusan Harmonisasi Final (Menyatukan `docs/18`, `docs/19`, & `docs/20`):**
> 1. **Jumlah Menu Seed:** **15 Menu Unik** (termasuk `Donat Coklat Klasik` di Warkop Sanger) — *menggantikan 14 menu di docs/18*.
> 2. **Kategori Menu Kanonis (1-banding-1 UI, DB, & Folder):** Hanya menggunakan **3 kategori utama**:
>    - `Makanan` ↔ `menu/food/` (10 menu)
>    - `Minuman` ↔ `menu/drink/` (3 menu)
>    - `Cemilan` ↔ `menu/cemilan/` (2 menu)
> 3. **Penyimpanan Foto Seed & Docker:** Langsung di folder host `./uploads/` yang di-bind-mount ke `/app/uploads` (`./uploads:/app/uploads:z`) — *menggantikan `docker/seed-uploads/` dan prefix `/uploads/seed/` di docs/18*.
> 4. **Format Folder Berbasis UUID Lengkap (36 Karakter) & Pemisah Titik `.`:**
>    - Customer: `uploads/customer/<user_uuid.Nama-Customer>/profil/`
>    - Driver: `uploads/driver/<user_uuid.Nama-Driver>/profil/` dan `dokumen/`
>    - Restoran: `uploads/restoran/<store_uuid.Nama-Toko>/profil/`, `banner.png`, `logo.png`, `promo/`, `menu/{food,drink,cemilan}/`
>    - Staging Pre-Login (saat registrasi Driver/Toko baru sebelum punya JWT): `uploads/pending/` → otomatis dipindahkan (`os.Rename`) backend ke folder permanen `<UUID.Nama>` saat `POST /v1/auth/register` sukses di MySQL!
> 5. **Aturan `.gitignore` & Sinkronisasi Tim:** Upload runtime (`uploads/customer/*`, `uploads/driver/*`, `uploads/pending/*`, `uploads/talangan/*`, dan restoran baru non-seed) di-ignore Git, **tetapi** 8 toko seed (`uploads/restoran/20000000-*`), `uploads/wisata/*`, dan `uploads/promo-RideOn/*` **dilacak di Git** agar rekan tim yang `git clone`/`git pull` langsung bisa menjalankan Docker lokal tanpa cari foto manual. Untuk menyinkronkan toko real dari server produksi OCI ke lokal nanti, cukup tarik SQL dump + `rsync` folder `/opt/rideon/uploads/` ke `./uploads/` karena struktur & path relatif 100% identik.
> 6. **Jarak GPS (2 Prioritas + Minta Izin Otomatis):** Saat membuka FlexFood/Favorit pertama kali, minta izin GPS secara eksplisit (1x bila status `denied`, tidak spam bila `deniedForever`). Jika diizinkan & GPS aktif → tampilkan jarak riil (`450 m`, `1.2 km`); jika ditolak / GPS mati → sembunyikan badge jarak sepenuhnya (*menggantikan 3 prioritas di docs/18*).
> 7. **Chat Driver (`chat_screen.dart`):** Hapus **hanya** tombol `✨ Saran Balasan AI` (`btn_ai_quick_replies`) beserta logic `_fetchAiQuickReplies`. **Pertahankan** 3 chip balasan cepat standar (`QuickRepliesBar`: *"Sudah di titik jemput"*, *"Mohon ditunggu sebentar"*, *"Terima kasih kak"*).
> 8. **Detail Promo Beranda:** Pertahankan halaman penuh **`PromoDetailScreen`** yang sudah jadi & teruji (klik banner di Beranda → `PromoDetailScreen` → tombol *"Gunakan Promo Sekarang"* langsung pindah ke `FlexSendScreen`, `FlexRideScreen`, atau `FlexFoodScreen(initialStoreId: ...)` dengan kode voucher terpasang otomatis).
> 9. **Isolasi Modul & Hard Constraints (`docs/19`):**
>    - **DILARANG** mengubah kode `apps/page_toko` dan `apps/driver_app`.
>    - **DILARANG** deploy ke server OCI (`168.110.209.168`) atau build APK release (`flutter build apk --release`) sebelum pengujian lokal disetujui user.
>    - Referensi detail 23 titik remediasi C1–C4 & kontrak `customization_json` tetap merujuk ke **[docs/18](file:///home/leon/Documents/Project/RideOn/docs/18-audit-mendalam-customer-app-dan-sinkronisasi-data-real.md)** dan **[docs/19](file:///home/leon/Documents/Project/RideOn/docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md)**.

---

## 1. Latar Belakang Masalah Pengujian Perangkat Fisik

Pada pengujian awal di perangkat fisik Android pasca C1–C4, ditemukan 6 ketidaksesuaian:
1. **HP Terhubung ke Server OCI Lama (`api.rideon.my.id`):** Masih berisi data seed lama dengan `photo_url` kosong dan tanpa tabel wisata.
2. **Fallback Foto Nasi Goreng Massal:** 30+ titik kode memakai `AppAssets.foodNasiGoreng` sebagai fallback sehingga semua resto/menu tampak bergambar nasi goreng.
3. **Label Jarak Statis `"Sekitar Anda"` & `"Lokasi mitra"`:** `OsmNominatimService.tryGetKnownUserPosition()` pasif (tidak meminta izin GPS), sehingga jarak statis menempel selamanya.
4. **Elemen Non-Figma di FlexFood:** Tombol `"Tanya AI Menu"` dan slider banner promo masih tampil di atas tab `FoodGridView`.
5. **Banner Promo FlexSend di FlexFood Tidak Pindah Layanan:** Karena di FlexFood promo hanya meng-apply SnackBar tanpa navigasi; promo kini dipusatkan bersih di **Beranda (`CekPromoSection` → `PromoDetailScreen`)**.
6. **Tombol AI di Chat Driver:** Masih ada `btn_ai_quick_replies` (`✨ Saran Balasan AI`) di ruang obrolan pengemudi.

---

## 2. Daftar 7 Temuan Arsitektur & Hardcode (H1–H7)

| ID | Temuan | File Terdampak | Solusi Final |
| :--- | :--- | :--- | :--- |
| **H1** | `handleUpload` hanya menyimpan flat ke `uploads/<category>/` dan belum mendukung pre-login staging maupun struktur `<UUID.Nama>`. | `services/rideon-api/main.go`, `handlers_auth.go` | Terapkan **"Server Pintar Mengarsip Sendiri"** berbasis JWT + DB query, serta staging `uploads/pending/` yang otomatis dipindahkan (`os.Rename`) saat `handleRegister` sukses. |
| **H2** | `02_seed_lhokseumawe.sql` masih memakai `assets/images/...` (bundle APK), baru berisi 6 resto & 11 menu, serta email toko masih `@rideon.my.id`. | `docker/mysql/init/02_seed_lhokseumawe.sql` | Perbarui ke 8 toko, 15 menu (3 kategori: `Makanan`, `Minuman`, `Cemilan`), 3 wisata, 3 promo — seluruh URL memakai `/uploads/...` dan akun toko `@gmail.com` pass/PIN `123456`. |
| **H3** | 30+ fallback `AppAssets.foodNasiGoreng` di mode live. | `food_grid_view.dart`, `restaurant_view.dart`, `top20_leaderboard_sheet.dart`, `favorit_screen.dart`, `favorite_card_widget.dart`, `food_customization_sheet.dart`, `flexfood_screen.dart` | Hapus seluruh `fallbackAsset: AppAssets.foodNasiGoreng` & ternary default di mode live; biarkan `RideOnNetworkImage` menampilkan ikon placeholder netral lavender. |
| **H4** | Teks statis `'Sekitar Anda'` / `'Lokasi mitra'` dan `tryGetKnownUserPosition()` pasif tanpa `requestPermission()`. | `osm_nominatim_service.dart`, `food_grid_view.dart`, `favorit_screen.dart`, `restaurant_view.dart` | Tambah `requestAndGetUserPosition()`, kosongkan initial `distance` (`''`), sembunyikan ikon & teks jarak bila kosong (2 prioritas). |
| **H5** | Elemen non-Figma (`Tanya AI Menu`, carousel promo di FlexFood, `btn_ai_quick_replies` di chat driver) & ketidaksesuaian kategori filter FlexFood. | `food_grid_view.dart`, `flexfood_catalog.dart`, `chat_screen.dart`, `c1_c4_zero_hardcode_test.dart` | Hapus `Tanya AI Menu` + promo slider di `FoodGridView`, ubah chip kategori ke `Makanan`/`Minuman`/`Cemilan` (+ dinamis dari DB), hapus hanya `btn_ai_quick_replies` di `ChatScreen` (pertahankan `QuickRepliesBar`), dan perbarui test terdampak. |
| **H6** | `compose.yaml` memakai named volume `uploads_data:/app/uploads` & `.gitignore` memblokir semua `uploads/*`. | `compose.yaml`, `.gitignore` | Ubah ke host bind mount `./uploads:/app/uploads:z` & buka whitelist `.gitignore` khusus untuk 8 folder seed restoran, `wisata`, dan `promo-RideOn`. |
| **H7** | `page_toko` & `driver_app` masih mengirim `category: 'menu'`, `'store'`, `'driver_ktp'` (dan kode kedua app tersebut DI-SKIP). | `services/rideon-api/main.go`, `ubah_profil_screen.dart`, `customer_api_service.dart` | Backend `rideon-api` memetakan kategori lama secara backward-compatible (`menu` → `menu/food`, `customer_avatar`/`profil` → `profil`, `driver_*` → `dokumen`), sementara `customer_app` kirim `category: 'profil'`. |

---

## 3. Arsitektur Folder `uploads/` & Logika "Server Pintar Mengarsip Sendiri"

### 3.1 Struktur Direktori Final

```text
uploads/
├── pending/                                 # Staging sementara upload registrasi (sebelum user punya JWT/UUID)
├── customer/                                # Aset pelanggan
│   └── <user_uuid.Nama-Customer>/
│       └── profil/
│           └── <timestamp>-<rand>.jpg
├── driver/                                  # Aset pengemudi
│   └── <user_uuid.Nama-Driver>/
│       ├── profil/
│       │   └── <timestamp>-<rand>.jpg
│       └── dokumen/
│           ├── ktp-<timestamp>.jpg
│           ├── sim-<timestamp>.jpg
│           └── stnk-<timestamp>.jpg
├── restoran/                                # Aset mitra toko (pola: <store_uuid.Nama-Toko>)
│   └── <store_uuid.Nama-Toko>/
│       ├── profil/                          # Avatar pemilik toko
│       ├── banner.png                       # Spanduk banner toko
│       ├── logo.png                         # Logo profil toko
│       ├── promo/                           # Banner promo khusus toko ini
│       └── menu/
│           ├── food/                        # Kategori DB: 'Makanan'
│           ├── drink/                       # Kategori DB: 'Minuman'
│           └── cemilan/                     # Kategori DB: 'Cemilan'
├── wisata/                                  # Aset platform: destinasi wisata Beranda
│   ├── wisata_rinjani.png
│   ├── wisata_ranukumbolo.png
│   └── wisata_bandaneira.png
├── promo-RideOn/                            # Aset platform: banner promo universal RideOn
│   ├── flexride_hemat.jpg
│   └── flexsend_aman.jpg
└── talangan/                                # Bukti barang & struk FlexSend / klaim donasi driver
```

### 3.2 Aturan Slug & Sanitasi Nama Folder (`slugifyFolderName`)
- Spasi diubah menjadi tanda hubung `-`, huruf besar/kecil dipertahankan (*preserve case*).
- Karakter selain `a-z`, `A-Z`, `0-9`, `-` dihapus (contoh: `"Banku City Resto & Cafe"` → `"Banku-City-Resto-Cafe"`, tanda `&` hilang dan tanda `-` ganda diringkas menjadi satu `-`).
- Pemisah UUID dan Nama menggunakan **tanda titik `.`**: `<UUID>.<SlugNama>` (contoh: `20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe`).
- **Nama tampilan di MySQL (`users.name`, `stores.store_name`) TIDAK PERNAH DIUBAH** — tetap 100% asli seperti input user (misal `"Taufiq Ganteng"`).

### 3.3 Tabel Routing Otomatis `POST /v1/upload` di `services/rideon-api`

| Status Auth / Role JWT | Parameter `category` / `sub_path` dari Client | Folder Tujuan di Disk (`/app/uploads/...`) |
| :--- | :--- | :--- |
| `CUSTOMER` (login) | `profil` / `customer_avatar` / `avatar` / kosong | `customer/<user_uuid.Nama>/profil/` |
| `DRIVER` (login) | `profil` / `avatar` | `driver/<user_uuid.Nama>/profil/` |
| `DRIVER` (login) | `dokumen` / `driver_ktp` / `driver_sim` / `driver_stnk` / `driver_doc` | `driver/<user_uuid.Nama>/dokumen/` |
| `DRIVER` (login) | `talangan` / `donation` / `receipt` / `goods` | `talangan/` |
| `STORE` (login) | `profil` / `avatar` | `restoran/<store_uuid.Nama-Toko>/profil/` |
| `STORE` (login) | `promo` | `restoran/<store_uuid.Nama-Toko>/promo/` |
| `STORE` (login) | `menu/drink` / `drink` / `minuman` | `restoran/<store_uuid.Nama-Toko>/menu/drink/` |
| `STORE` (login) | `menu/cemilan` / `cemilan` | `restoran/<store_uuid.Nama-Toko>/menu/cemilan/` |
| `STORE` (login) | `menu/food` / `food` / `makanan` / `menu` *(default kompatibel `page_toko`)* | `restoran/<store_uuid.Nama-Toko>/menu/food/` |
| `STORE` (login) | `store` / `banner` / `logo` | `restoran/<store_uuid.Nama-Toko>/` |
| `ADMIN` (login) | `wisata` | `wisata/` |
| `ADMIN` (login) | `promo` / `promo-rideon` | `promo-RideOn/` |
| **Tanpa JWT** (Registrasi baru) | `driver_*` / `store` / lainnya | `pending/` → lalu saat `POST /v1/auth/register` sukses, helper `promotePendingUpload()` otomatis memindahkan (`os.Rename`) file ke `driver/<user_uuid.Nama>/dokumen/` atau `restoran/<store_uuid.Nama-Toko>/` dan menulis URL final ke MySQL! |

---

## 4. Katalog Seed Lokal: 8 Toko, 15 Menu Unik, 3 Promo, & 3 Wisata

### 4.1 Daftar 8 Akun Toko Seed (`users` + `stores` + `registrations` + `wallets`)
- **Password Akun:** `123456` (bcrypt: `$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2`)
- **PIN Toko:** `123456` (bcrypt: `$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2`)

| No | Store UUID & Folder | Nama Restoran (Display) | Email Login (`page_toko`) | No. WA | Sumber Foto `banner.png` & `logo.png` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe` | Banku City Resto & Cafe | `bankucity@gmail.com` | `6285260000301` | `apps/customer_app/assets/images/food/img_food_spanduk_banku_city.png` *(untuk banner & logo agar bukan nasi goreng)* |
| 2 | `20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De` | Bakso Urat & Bakso Bakar Pak De | `baksopakde@gmail.com` | `6285260000302` | `apps/customer_app/assets/images/food/img_food_bakso_urat.png` |
| 3 | `20000000-0000-4000-8000-000000000303.Kebab-Turki-Istanbul-Express` | Kebab Turki Istanbul Express | `kebabturki@gmail.com` | `6285260000303` | `apps/customer_app/assets/images/food/img_food_kebab_turki.png` |
| 4 | `20000000-0000-4000-8000-000000000304.Warung-Padang-Si-Ujang` | Warung Padang Si Ujang | `padangsiujang@gmail.com` | `6285260000304` | `apps/customer_app/assets/images/food/img_food_rendang_si_ujang.png` |
| 5 | `20000000-0000-4000-8000-000000000305.Ayam-Bakar-Madu-Solo-Juara` | Ayam Bakar Madu Solo Juara | `ayammadusolo@gmail.com` | `6285260000305` | `apps/customer_app/assets/images/food/img_food_nasi_ayam_bakar.png` |
| 6 | `20000000-0000-4000-8000-000000000306.Pempek-Cek-Molek` | Pempek Cek Molek | `pempekcekmolek@gmail.com` | `6285260000306` | `/home/leon/Pictures/foto/restoran/pempek_cek_molek.png` |
| 7 | `20000000-0000-4000-8000-000000000307.Mie-Aceh-Martabak-Bukit-Indah` | Mie Aceh & Martabak Bukit Indah | `mieaceh@gmail.com` | `6285260000307` | `/home/leon/Pictures/foto/restoran/mie_aceh_&_martabak_bukit_indah.png` |
| 8 | `20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo` | Warkop Sanger & Kopi Khop Blang Pulo | `warkopsanger@gmail.com` | `6285260000308` | `/home/leon/Pictures/foto/restoran/warkop_sanger_kopi_&_kopi_khop_blang_pulo.png` |

### 4.2 Matriks 15 Menu Unik (3 Kategori Kanonis: `Makanan`, `Minuman`, `Cemilan`)

| No | Store Folder | Kategori DB | Nama Menu | Harga | `customization_json` | Sumber File Foto | Target URL (`/uploads/...`) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| 1 | `...0301.Banku-City-Resto-Cafe` | `Minuman` | Es Kopi Susu Gula Aren | 15000 | Variant: Original / Less Sugar (no addons) | `apps/customer_app/assets/images/drink/image.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/drink/es_kopi_susu_gula_aren.png` |
| 2 | `...0301.Banku-City-Resto-Cafe` | `Makanan` | Nasi Goreng | 10000 | Kepedasan Lv 1–3 + Telur/Kerupuk | `apps/customer_app/assets/images/food/img_food_nasi_goreng.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/food/nasi_goreng.png` |
| 3 | `...0301.Banku-City-Resto-Cafe` | `Cemilan` | Burger Daging | 19000 | `NULL` (catatan dapur saja) | `/home/leon/Pictures/foto/menu/cemilan/burger_daging.jpg` | `/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/cemilan/burger_daging.jpg` |
| 4 | `...0301.Banku-City-Resto-Cafe` | `Minuman` | Es Teh Manis | 6000 | Variant: Original / Less Sugar (no addons) | `/home/leon/Pictures/foto/menu/drink/es_teh_manis.jpg` | `/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/menu/drink/es_teh_manis.jpg` |
| 5 | `...0302.Bakso-Urat-Bakso-Bakar-Pak-De` | `Makanan` | Bakso Urat | 25000 | Kepedasan Lv 1–3 + Telur/Kerupuk | `apps/customer_app/assets/images/food/img_food_bakso_urat.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/menu/food/bakso_urat.png` |
| 6 | `...0302.Bakso-Urat-Bakso-Bakar-Pak-De` | `Makanan` | Bakso Bakar | 13000 | Kepedasan Lv 1–3 + Kerupuk | `apps/customer_app/assets/images/food/img_food_bakso_bakar.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/menu/food/bakso_bakar.png` |
| 7 | `...0302.Bakso-Urat-Bakso-Bakar-Pak-De` | `Makanan` | Mie Ayam Mang Joni | 14000 | Kepedasan Lv 1–3 + Telur/Kerupuk | `/home/leon/Pictures/foto/menu/food/mie_ayam.jpg` | `/uploads/restoran/20000000-0000-4000-8000-000000000302.Bakso-Urat-Bakso-Bakar-Pak-De/menu/food/mie_ayam.jpg` |
| 8 | `...0303.Kebab-Turki-Istanbul-Express` | `Makanan` | Kebab Turki | 37000 | Kepedasan Lv 1–3 (no addons) | `apps/customer_app/assets/images/food/img_food_kebab_turki.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000303.Kebab-Turki-Istanbul-Express/menu/food/kebab_turki.png` |
| 9 | `...0304.Warung-Padang-Si-Ujang` | `Makanan` | Rendang Si Ujang | 48000 | Kepedasan Lv 1–3 + Telur/Kerupuk | `apps/customer_app/assets/images/food/img_food_rendang_si_ujang.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000304.Warung-Padang-Si-Ujang/menu/food/rendang_si_ujang.png` |
| 10 | `...0305.Ayam-Bakar-Madu-Solo-Juara` | `Makanan` | Nasi Ayam Bakar | 19000 | Kepedasan Lv 1–3 + Telur/Kerupuk | `apps/customer_app/assets/images/food/img_food_nasi_ayam_bakar.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000305.Ayam-Bakar-Madu-Solo-Juara/menu/food/nasi_ayam_bakar.png` |
| 11 | `...0306.Pempek-Cek-Molek` | `Makanan` | Pempek Palembang | 60000 | `NULL` (catatan dapur saja) | `/home/leon/Pictures/foto/menu/food/pempek_palembang.jpg` | `/uploads/restoran/20000000-0000-4000-8000-000000000306.Pempek-Cek-Molek/menu/food/pempek_palembang.jpg` |
| 12 | `...0307.Mie-Aceh-Martabak-Bukit-Indah` | `Makanan` | Mie Aceh Goreng | 18000 | Kepedasan Lv 1–3 + Telur/Kerupuk | `/home/leon/Pictures/foto/menu/food/mie_aceh_goreng.jpg` | `/uploads/restoran/20000000-0000-4000-8000-000000000307.Mie-Aceh-Martabak-Bukit-Indah/menu/food/mie_aceh_goreng.jpg` |
| 13 | `...0307.Mie-Aceh-Martabak-Bukit-Indah` | `Makanan` | Martabak Telur Aceh | 20000 | Kepedasan Lv 1–3 (no addons) | `/home/leon/Pictures/foto/menu/food/martabak_telur_aceh.jpg` | `/uploads/restoran/20000000-0000-4000-8000-000000000307.Mie-Aceh-Martabak-Bukit-Indah/menu/food/martabak_telur_aceh.jpg` |
| 14 | `...0308.Warkop-Sanger-Kopi-Khop-Blang-Pulo` | `Minuman` | Kopi Sanger Dingin | 12000 | Variant: Original / Less Sugar (no addons) | `/home/leon/Pictures/foto/menu/drink/kopi_sanger.jpg` | `/uploads/restoran/20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo/menu/drink/kopi_sanger.jpg` |
| 15 | `...0308.Warkop-Sanger-Kopi-Khop-Blang-Pulo` | `Cemilan` | Donat Coklat Klasik | 8000 | `NULL` (catatan dapur saja) | `/home/leon/Pictures/foto/menu/cemilan/donat.png` | `/uploads/restoran/20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo/menu/cemilan/donat.png` |

### 4.3 Promo & Wisata Seed (URL `/uploads/...`)
- **Promo 1 (`BANKU20`, `FLEX_FOOD`, `store_id = ...0301`):** `apps/customer_app/assets/images/banners/img_promo_1.jpg` → `/uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/promo/banku20.jpg`
- **Promo 2 (`FLEXRIDEHEMAT`, `FLEX_RIDE`, `store_id = NULL`):** `apps/customer_app/assets/images/banners/img_promo_2.jpg` → `/uploads/promo-RideOn/flexride_hemat.jpg`
- **Promo 3 (`FLEXSENDAMAN`, `FLEX_SEND`, `store_id = NULL`):** `apps/customer_app/assets/images/banners/img_promo_3.jpg` → `/uploads/promo-RideOn/flexsend_aman.jpg`
- **Wisata 1–3:** `apps/customer_app/assets/images/wisata/wisata_{rinjani,ranukumbolo,bandaneira}.png` → `/uploads/wisata/wisata_{rinjani,ranukumbolo,bandaneira}.png`

---

## 5. Panduan Eksekusi & Task List Terstruktur (`task.md` untuk Eksekutor / Gemini 3.8 Flash High + Subagents)

> [!CAUTION]
> **Aturan Keras Sebelum Mulai Eksekusi (WAJIB DIBACA SETIAP SUBAGENT):**
> 1. **JANGAN SENTUH** file apapun di dalam `apps/page_toko/` atau `apps/driver_app/`.
> 2. **JANGAN DEPLOY** ke OCI (`168.110.209.168`) dan **JANGAN BUILD** APK release (`flutter build apk --release`).
> 3. **RAM 8GB SAFETY:** Jangan jalankan `flutter test` dan `docker compose build` secara bersamaan. Gunakan `--concurrency=2` saat menjalankan `flutter test`.
> 4. **PATH GO:** Selalu awali perintah Go dengan `export PATH="$PATH:/usr/local/go/bin:$HOME/go/bin:$HOME/.local/go/bin"`.
> 5. **Eksekusi Berurutan per Fase (T1 → T2 → T3 → T4 → T5):** Setiap fase boleh dikerjakan oleh 1 subagent terpisah agar konteks tetap bersih. Centang `[x]` pada dokumen ini setiap kali satu fase lulus verifikasinya.

---

### Fase T1 — Penataan Aset `./uploads/`, Bind Mount Docker, `.gitignore`, & SQL Seeder
**Boleh didelegasikan ke Subagent:** `Task T1 — Assets, Docker & SQL Seeder`
**File yang BOLEH diubah:** `compose.yaml`, `.gitignore`, `docker/mysql/init/02_seed_lhokseumawe.sql`, serta folder `./uploads/`

- [x] **T1.1 — Buat Struktur Folder & Salin + Optimalkan Seluruh Foto Seed ke `./uploads/`:**
  - Buat folder kosong dengan `.gitkeep`: `uploads/pending/.gitkeep`, `uploads/customer/.gitkeep`, `uploads/driver/.gitkeep`, `uploads/talangan/.gitkeep`.
  - **Optimasi Ukuran Foto (WAJIB, file asli di `/home/leon/Pictures/foto/` DILARANG diubah):** Gunakan Python `Pillow` (`PIL.Image` sudah terpasang) saat menyalin foto ke `./uploads/` agar sisi terpanjang maksimal `1024px` (JPEG `quality=82, optimize=True`; PNG `optimize=True` atau konversi rapi sesuai ekstensi target) sehingga foto 10–15 MB menyusut menjadi ~100–250 KB (Git tetap ringan & HP Android loading instan).
  - Salin 3 foto wisata dari `apps/customer_app/assets/images/wisata/` ke `uploads/wisata/`.
  - Salin 2 promo universal (`img_promo_2.jpg` → `uploads/promo-RideOn/flexride_hemat.jpg`, `img_promo_3.jpg` → `uploads/promo-RideOn/flexsend_aman.jpg`) dan promo Banku City (`img_promo_1.jpg` → `uploads/restoran/20000000-0000-4000-8000-000000000301.Banku-City-Resto-Cafe/promo/banku20.jpg`).
  - Untuk setiap 8 restoran di **Tabel 4.1**, buat folder `uploads/restoran/<UUID.SlugNama>/{profil,promo,menu/food,menu/drink,menu/cemilan}` dan salin `banner.png` & `logo.png` dari sumber di Tabel 4.1 (pastikan `Banku City` memakai `img_food_spanduk_banku_city.png` untuk `banner.png` dan `logo.png`).
  - Salin ke-15 foto menu dari **Tabel 4.2** ke target path masing-masing (sumber dari `/home/leon/Pictures/foto/...` dan `apps/customer_app/assets/images/...`).
  - Jalankan `chmod -R a+rwX ./uploads` agar container rootless Podman `rideon-api` bisa membaca & menulis upload baru dengan lancar.
- [x] **T1.2 — Perbarui `compose.yaml` (Host Bind Mount):**
  - Di service `rideon-api` (`compose.yaml` baris ~74), ubah `- uploads_data:/app/uploads` menjadi `- ./uploads:/app/uploads:z`.
  - Di blok `volumes:` paling bawah (`compose.yaml` baris ~232), hapus baris `uploads_data:`.
- [x] **T1.3 — Perbarui `.gitignore`:**
  - Ganti aturan lama `**/uploads/*` & `!**/uploads/.gitkeep` agar tetap mengabaikan upload runtime (`uploads/pending/*`, `uploads/customer/*`, `uploads/driver/*`, `uploads/talangan/*`, dan folder toko baru non-seed di `uploads/restoran/*`), **namun melacak** (`!uploads/restoran/20000000-*`, `!uploads/wisata/**`, `!uploads/promo-RideOn/**`, `!uploads/**/.gitkeep`).
- [x] **T1.4 — Perbarui `docker/mysql/init/02_seed_lhokseumawe.sql`:**
  - Ubah 6 akun `STORE` yang sudah ada agar email memakai `@gmail.com` (`bankucity@gmail.com` .. `pempekcekmolek@gmail.com`) dan `password_hash` memakai bcrypt `123456` (`$2a$10$00ni90beHZP24B50xekufuu3riVgl8SlIJ97mFQk09mS9fQRlRNO2`).
  - Tambahkan 2 akun `STORE` baru (`00000000-0000-4000-8000-000000000307` `mieaceh@gmail.com` / `6285260000307` dan `00000000-0000-4000-8000-000000000308` `warkopsanger@gmail.com` / `6285260000308`), lengkap dengan baris pada tabel `stores` (`20000000-...0307`, `20000000-...0308`), `registrations`, dan `wallets`.
  - Koordinat 2 toko baru: Mie Aceh Bukit Indah (`5.2045000, 97.0645000`, `Jl. Kampus Unimal Bukit Indah, Blang Pulo, Lhokseumawe`) & Warkop Sanger Blang Pulo (`5.2020000, 97.0625000`, `Jl. Medan - Banda Aceh, Blang Pulo, Lhokseumawe`).
  - Pastikan seluruh 8 baris `stores` memakai `banner_url` dan `logo_url` berformat `/uploads/restoran/<UUID.SlugNama>/{banner,logo}.png`.
  - Isi 15 baris `store_menus` persis sesuai **Tabel 4.2** (kategori HANYA `'Makanan'`, `'Minuman'`, atau `'Cemilan'`, URL `/uploads/restoran/...`, `customization_json` lengkap).
  - Perbarui `promotions.banner_url` dan `tourism_destinations.image_url` sesuai **Bagian 4.3** (ZERO string `assets/images/` tersisa di seluruh file SQL!).
  - Pastikan tabel `user_favorites`, `orders`, `order_messages` tetap **0 baris** (kosong).
- [x] **Verifikasi Gate T1:**
  ```bash
  # 1. Zero assets/images/ di seeder SQL:
  ! grep -n "assets/images/" docker/mysql/init/02_seed_lhokseumawe.sql
  # 2. Semua path /uploads/... yang disebut di SQL benar-benar ada file fisiknya di ./uploads/:
  python3 -c "import re,os; sql=open('docker/mysql/init/02_seed_lhokseumawe.sql').read(); urls=set(re.findall(r'/uploads/[^\'\"]+', sql)); missing=[u for u in urls if not os.path.exists('.'+u)]; print('Checked:', len(urls), 'Missing:', missing); assert not missing"
  ```

---

### Fase T2 — Backend Go: "Server Pintar Mengarsip Sendiri" (`services/rideon-api`)
**Boleh didelegasikan ke Subagent:** `Task T2 — Go Backend Smart Upload Router`
**File yang BOLEH diubah:** `services/rideon-api/main.go`, `services/rideon-api/handlers_auth.go`, `services/rideon-api/handlers_test.go`

- [x] **T2.1 — Helper Slug & Routing Upload (`services/rideon-api/main.go`):**
  - Tambahkan helper `slugifyFolderName(name string) string`: ubah spasi jadi `-`, pertahankan huruf besar/kecil `a-zA-Z0-9-`, ringkas `-` ganda, trim `-` di awal/akhir; fallback `"unknown"` jika kosong.
  - Tambahkan helper `resolveUploadSubdir(ctx, claims, rawCategory) string` yang menerapkan **Tabel 3.3**:
    - Ekstrak claims secara opsional via `s.extractClaims(r)` (tidak gagal bila belum login).
    - Jika `claims != nil`: query `users.name` (untuk `CUSTOMER`/`DRIVER`) atau `stores.id, stores.store_name` (untuk `STORE`), bentuk folder `<UUID>.<SlugNama>`, lalu tentukan subfolder sesuai `rawCategory` (mendukung kompatibilitas lama: `customer_avatar`/`profil` → `profil`, `menu` → `menu/food`, `drink`/`minuman` → `menu/drink`, `cemilan` → `menu/cemilan`, `promo` → `promo`, `driver_*`/`dokumen` → `dokumen`, `talangan`/`donation` → `talangan`).
    - Jika `claims == nil` (belum login saat registrasi): simpan ke `pending`.
  - Perbarui `handleUpload` agar memakai `resolveUploadSubdir`, `os.MkdirAll`, dan mengembalikan `url` relatif `/uploads/<subdir>/<filename>` (gunakan `path.Join` / slash `/` untuk URL agar lintas OS aman).
- [x] **T2.2 — Otomatisasi Pemindahan File Staging di `handleRegister` (`services/rideon-api/handlers_auth.go`):**
  - Tambahkan helper `promotePendingUpload(rawURL, targetSubdir, prefix string) string`:
    - Jika `rawURL` diawali `/uploads/pending/`: baca nama file dasarnya (`filepath.Base`), cek eksistensi di `<uploadsDir>/pending/<base>`, buat `<uploadsDir>/<targetSubdir>`, pindahkan via `os.Rename` ke `<targetSubdir>/<prefix>-<base>`, dan kembalikan `/uploads/<targetSubdir>/<prefix>-<base>`. Jika bukan `/uploads/pending/` atau file tidak ada, kembalikan `rawURL` apa adanya (aman untuk mock/unit test).
  - Di `handleRegister`:
    - Untuk `role == "DRIVER"`: jalankan `promotePendingUpload` untuk `req.KTPPhotoURL`, `req.SIMPhotoURL`, `req.STNKPhotoURL` menuju `driver/<userID>.<slugName>/dokumen` sebelum `INSERT INTO drivers`.
    - Untuk `role == "STORE"`: jalankan `promotePendingUpload` untuk `req.BusinessDocURL` menuju `restoran/<storeID>.<slugStoreName>` (dan juga buat direktori `profil`, `promo`, `menu/food`, `menu/drink`, `menu/cemilan`) sebelum `INSERT INTO stores`.
- [x] **T2.3 — Unit Test Backend (`services/rideon-api/handlers_test.go`):**
  - Tambahkan unit test untuk `slugifyFolderName` (contoh: `"Taufiq Ganteng"` → `"Taufiq-Ganteng"`, `"Banku City Resto & Cafe"` → `"Banku-City-Resto-Cafe"`).
  - Tambahkan unit test `resolveUploadSubdir` untuk semua role (`CUSTOMER`, `DRIVER`, `STORE`, `ADMIN`, dan tanpa JWT → `pending`) serta `promotePendingUpload` memakai `t.TempDir()`.
- [x] **Verifikasi Gate T2:**
  ```bash
  export PATH="$PATH:/usr/local/go/bin:$HOME/go/bin:$HOME/.local/go/bin"
  cd services/rideon-api && go test ./... -v
  ```

---

### Fase T3 — `customer_app`: Pembersihan UI FlexFood, GPS Real-Time, Chat Driver, & Hapus Fallback Nasi Goreng
**Boleh didelegasikan ke Subagent:** `Task T3 — Customer App C5 UI & GPS Fixes`
**File yang BOLEH diubah (HANYA di dalam `apps/customer_app/lib/`):**
1. `apps/customer_app/lib/core/services/osm_nominatim_service.dart`
2. `apps/customer_app/lib/features/flexfood/data/flexfood_catalog.dart`
3. `apps/customer_app/lib/features/flexfood/presentation/modules/food_grid/food_grid_view.dart`
4. `apps/customer_app/lib/features/flexfood/presentation/modules/restaurant/restaurant_view.dart`
5. `apps/customer_app/lib/features/flexfood/presentation/modules/leaderboard/top20_leaderboard_sheet.dart`
6. `apps/customer_app/lib/features/flexfood/presentation/modules/customization/food_customization_sheet.dart`
7. `apps/customer_app/lib/features/flexfood/presentation/pages/flexfood_screen.dart`
8. `apps/customer_app/lib/features/favorit/presentation/pages/favorit_screen.dart`
9. `apps/customer_app/lib/features/favorit/presentation/modules/favorite_card/favorite_card_widget.dart`
10. `apps/customer_app/lib/features/chat/presentation/pages/chat_screen.dart`
11. `apps/customer_app/lib/features/pengaturan/presentation/pages/ubah_profil_screen.dart`
12. `apps/customer_app/lib/core/services/customer_api_service.dart`

- [x] **T3.1 — GPS Real-Time dengan Request Permission 1x (`osm_nominatim_service.dart`):**
  - Tambahkan `static bool _hasRequestedGpsThisSession = false;` dan method `static Future<LatLng?> requestAndGetUserPosition()`:
    - Cek `Geolocator.isLocationServiceEnabled()` (jika mati → `return null`).
    - Cek `Geolocator.checkPermission()`. Jika `LocationPermission.denied` dan `!_hasRequestedGpsThisSession`, set flag `true` lalu panggil `Geolocator.requestPermission()`.
    - Jika hasilnya `whileInUse` atau `always`, ambil `getLastKnownPosition()` / `getCurrentPosition(timeLimit: Duration(seconds: 5))`. Jika ditolak / gagal → `return null`.
- [x] **T3.2 — 3 Kategori Kanonis + Dinamis (`flexfood_catalog.dart` & `food_grid_view.dart`):**
  - Ubah `FlexFoodCatalog.menuCategories` menjadi: `Semua`, `Terlaris`, `Promo`, `Makanan`, `Minuman`, `Cemilan` (dengan ikon Material yang sesuai).
  - **PENTING:** Pertahankan `FlexFoodCatalog.createAllFoodItems()` apa adanya agar legacy fallback test (`search_feature_test.dart` baris 213) tetap lulus.
  - Di `FoodGridView`, jika `store_menus` dari API membawa kategori lain di luar 3 kategori kanonis, sisipkan chip kategori tersebut secara dinamis di akhir list agar 100% zero-hardcode.
- [x] **T3.3 — Pembersihan Total `FoodGridView` (`food_grid_view.dart` & `flexfood_screen.dart`):**
  - Hapus tombol `btn_ai_food_recommender` (`"Tanya AI Menu"`), method `_showAiFoodRecommenderSheet()`, dan state/helper AI yang tidak terpakai lagi di file ini.
  - Hapus seluruh section carousel banner promo (`_promoBanners` list view & `food_promo_banner_$index`) di atas tab `Semua / Menu / Restoran`, serta bersihkan callback `onApplyPromo` yang tak terpakai di `FoodGridView` & pemanggilnya di `flexfood_screen.dart` baris ~354 (jangan sentuh `onApplyPromo` pada `CheckoutView` baris ~470!) agar `flutter analyze` bebas warning unused field/import.
  - Ganti initial `'distance': 'Sekitar Anda'` (baris 128 & 149) menjadi `''`.
  - Di `_enrichCatalogDistancesFromGps()`, panggil `OsmNominatimService.requestAndGetUserPosition()`.
  - Pada render kartu menu & kartu restoran: **sembunyikan** ikon `Icons.near_me_rounded` dan teks jarak sepenuhnya apabila `(item['distance'] ?? '').toString().trim().isEmpty` (2 prioritas).
  - Hapus semua fallback `AppAssets.foodNasiGoreng` pada mode live (baris 126, 155, 160, 1247, dll.) → gunakan `''` dan biarkan `RideOnNetworkImage` menampilkan placeholder ikon lavender netral.
- [x] **T3.4 — Pembersihan Fallback Nasi Goreng & `'Lokasi mitra'` di Layar Lain:**
  - `favorit_screen.dart`: ganti `'distance': 'Lokasi mitra'` (baris 161) menjadi `''`, sembunyikan baris jarak di kartu restoran favorit bila `distance` & `duration` kosong, panggil `requestAndGetUserPosition()` saat enrich, dan hapus semua fallback `AppAssets.foodNasiGoreng` di mode live (baris 140, 167, 1094).
  - `favorite_card_widget.dart` (baris 105), `restaurant_view.dart` (baris 565, 636, 802 + gunakan `requestAndGetUserPosition()`), `top20_leaderboard_sheet.dart` (baris 248), `food_customization_sheet.dart` (baris 62, 162), `flexfood_screen.dart` (baris 58): hapus semua fallback `AppAssets.foodNasiGoreng` pada mode live → biarkan `RideOnNetworkImage` memakai ikon netral lavender.
- [x] **T3.5 — Chat Driver Bersih dari Tombol AI (`chat_screen.dart`):**
  - Hapus widget `TextButton.icon` dengan key `ValueKey('btn_ai_quick_replies')` (`"Saran Balasan AI"`, baris 681–701) beserta method `_fetchAiQuickReplies()` dan state `_isLoadingQuickReplies`.
  - **PERTAHANKAN** widget `QuickRepliesBar` (baris 704–707) dengan 3 chip standar (`'Sudah di titik jemput'`, `'Mohon ditunggu sebentar'`, `'Terima kasih kak'`).
- [x] **T3.6 — Kategori Upload Profil Customer (`ubah_profil_screen.dart` & `customer_api_service.dart`):**
  - Ubah `category: 'customer_avatar'` menjadi `category: 'profil'` agar konsisten dengan struktur baru (backend tetap kompatibel dengan keduanya).
- [x] **Verifikasi Gate T3:**
  ```bash
  cd apps/customer_app && flutter analyze
  # Pastikan 0 issues!
  # Pastikan tidak ada teks statis terlarang di lib/:
  ! grep -rn "Sekitar Anda\|Lokasi mitra\|Tanya AI Menu\|btn_ai_food_recommender\|btn_ai_quick_replies" lib/
  ```

---

### Fase T4 — Pembaruan Widget Test & Verifikasi Menyeluruh Flutter (`apps/customer_app/test/`)
**Boleh didelegasikan ke Subagent:** `Task T4 — Customer App Tests Update & Verification`
**File yang BOLEH diubah:** `apps/customer_app/test/c1_c4_zero_hardcode_test.dart` (dan file test lain di `apps/customer_app/test/` bila ada yang terpengaruh)

- [x] **T4.1 — Perbarui Test Lama yang Menguji Elemen C5 yang Dihapus:**
  - Di `c1_c4_zero_hardcode_test.dart`:
    - Baris ~2001 & ~2381–2415: ganti assertion `food_promo_banner_0` di `FoodGridView` menjadi assertion bahwa **di `FoodGridView`, `btn_ai_food_recommender` dan `food_promo_banner_0` TIDAK ADA (`findsNothing`)**, sedangkan **di `CekPromoSection` / `BerandaScreen`**, tap promo `FLEXSENDAMAN` membuka `PromoDetailScreen` dan menekan `btn_use_promo_now` langsung membuka `FlexSendScreen`, serta tap promo `BANKU20` (`storeId` terisi) langsung membuka `RestaurantView` Banku City!
    - Baris ~2240: ubah `expect(find.text('Lokasi mitra'), findsOneWidget)` menjadi `expect(find.text('Lokasi mitra'), findsNothing)`.
- [x] **T4.2 — Tambah Test Regresi Khusus Tahap C5:**
  - Assert `FoodGridView` mode live tidak menampilkan `'Sekitar Anda'`, tidak menampilkan `Tanya AI Menu`, dan menampilkan chip `Makanan`, `Minuman`, `Cemilan`.
  - Assert `ChatScreen` (driver mode) tidak memiliki `btn_ai_quick_replies`, tetapi tetap memiliki `QuickRepliesBar` (`'Sudah di titik jemput'`).
  - Assert saat `photoUrl` / `bannerUrl` kosong di mode live, `FoodGridView` dan `FavoritScreen` tidak jatuh ke `AppAssets.foodNasiGoreng`.
- [x] **Verifikasi Gate T4:**
  ```bash
  cd apps/customer_app && flutter analyze && flutter test --concurrency=2
  # Wajib: 0 analyze issues & 100% test PASS!
  ```

---

### Fase T5 — Menjalankan Stack Podman/Docker Lokal, Smoke Test HTTP, & Audit Akhir
**Boleh dikerjakan Coordinator atau Subagent:** `Task T5 — Local Podman Stack, Smoke Test & Final Review`
**Catatan:** Laptop ini menggunakan **Podman 5.8.9 + `podman-compose` 1.6.0**. Pastikan RAM cukup (jangan jalankan bersamaan dengan `flutter test`).

- [x] **T5.1 — Reset Khusus Volume MySQL & Nyalakan Stack Lokal (MySQL + `rideon-api` + `payg` + `nginx`):**
  - Jalankan urutan aman berikut (**JANGAN** jalankan `podman-compose down -v` karena akan menghapus `wa_session_data`!):
    ```bash
    podman-compose stop mysql rideon-api payg nginx || true
    podman-compose rm -f mysql rideon-api payg nginx || true
    podman volume rm rideon_mysql_data 2>/dev/null || true
    podman-compose up -d --build mysql rideon-api payg nginx
    ```
  - Tunggu hingga `mysql` healthy dan `01_schema.sql` + `02_seed_lhokseumawe.sql` selesai dieksekusi otomatis oleh entrypoint MySQL.
- [x] **T5.2 — Verifikasi Smoke Test Endpoint Lokal (`http://localhost:8088`):**
  - `GET http://localhost:8088/v1/health` → HTTP 200 & `"database": "ok"`.
  - `GET http://localhost:8088/v1/stores` → mengembalikan tepat **8 restoran** dengan `banner_url` & `logo_url` diawali `/uploads/restoran/20000000-...`.
  - `GET http://localhost:8088/v1/menus` → mengembalikan tepat **15 menu** dengan kategori hanya `Makanan`, `Minuman`, `Cemilan`.
  - `GET http://localhost:8088/v1/promotions` → mengembalikan **3 promo** (`BANKU20`, `FLEXRIDEHEMAT`, `FLEXSENDAMAN`).
  - `GET http://localhost:8088/v1/tourism` → mengembalikan **3 destinasi wisata** (`Gunung Rinjani`, `Ranu Kumbolo`, `Banda Neira`).
  - Uji `POST http://localhost:8088/v1/auth/login` memakai `bankucity@gmail.com` / `123456` dan `warkopsanger@gmail.com` / `123456` → HTTP 200 + mengembalikan profil `store`.
  - Uji `curl -I` ke minimal 1 foto per kategori (`restoran/.../banner.png`, `.../menu/food/...`, `.../menu/drink/...`, `.../menu/cemilan/...`, `promo-RideOn/flexsend_aman.jpg`, `wisata/wisata_rinjani.png`) → **semua HTTP 200 OK**!
  - Uji upload dengan JWT toko (`POST /v1/upload` dengan `category=menu/food`) → file fisik benar-benar muncul di `./uploads/restoran/20000000-.../menu/food/` di laptop, lalu hapus file uji coba tersebut agar folder bersih kembali.
- [x] **T5.3 — Berikan Perintah Jalankan di HP Fisik ke User:**
  - Ambil IP LAN laptop (`hostname -I | awk '{print $1}'`) dan berikan perintah siap pakai kepada user:
    ```bash
    cd apps/customer_app && flutter run --dart-define=API_BASE_URL=http://<IP-LAPTOP>:8088
    ```
  - **STOP setelah T5 selesai** untuk menunggu hasil pengecekan manual user di perangkat fisik!
