# Dokumen Master Pembersihan Total (`Clean Architecture`), Modularisasi, & Perbaikan 5 Temuan Pengujian (`docs/revisi-new.md`)

Dokumen ini merupakan **Single Source of Truth (SSOT) FINAL** hasil audit forensik kode + log container Nginx/API serta seluruh sesi wawancara **/grill-me** (8 keputusan arsitektur & UX). Dokumen ini menyatukan **bersih-bersih total `apps/customer_app/`** (menghapus 60 file dead-code / 8.523 baris, 14 aset sampah, 3 log, serta memecah 17 file raksasa >750 baris) dan **perbaikan tuntas 5 temuan bug pengujian di HP fisik**.

---

## Ringkasan 8 Keputusan Final Hasil Diskusi `/grill-me`

> [!IMPORTANT]
> 1. **Urutan Eksekusi 4 Fase Wajib (`Fase 1 → Fase 2 → Fase 3 → Fase 4`):**
>    - **Fase 1 (Bersih-Bersih Dead Code, Aset Sampah, Log, & Penyeragaman Folder):** Hapus 60 file `.dart` dead-code (8.523 baris), 14 file gambar/ikon tak terpakai di `assets/`, 3 file `flutter_01..03.log`, dan lebur semua folder `presentation/widgets/` di dalam `features/` ke dalam `presentation/modules/`.
>    - **Fase 2 (Modularisasi 17 File Raksasa >750 Baris & Pemisahan Data Fallback):** Pecah 17 file monolitik (hingga 2.002 baris/file) menjadi sub-modul bersih maksimal **~350–450 baris per file** (termasuk `customer_models.dart` dan `customer_api_service.dart`), serta pisahkan data/widget fallback test (`enableLocalFallback`) ke file `data/*_fallback.dart` terpisah.
>    - **Fase 3 (Perbaikan 5 Bug Temuan Pengujian HP — R1 s/d R5):** Eksekusi perbaikan 5 temuan bug di atas kode yang sudah bersih dan modular.
>    - **Fase 4 (Tambah Test Regresi & Berikan Arahan Test/Podman ke User):** Biarkan struktur file di `apps/customer_app/test/` tetap seperti sekarang (cukup tambahkan test regresi untuk 5 bug temuan HP). **Eksekutor AI DILARANG menyalakan Podman atau menjalankan `flutter test` berat sendiri** — cukup jalankan `flutter analyze` & `go test` ringan, lalu berikan arahan perintah lengkap agar **User sendiri yang menjalankan test dan menyalakan Podman (+`ai-service`)**.
> 2. **Penanganan *Zombie Session* (`HTTP 401` — Temuan 1 & 4D):** Saat aplikasi mendeteksi token/sesi sudah tidak valid (`401 Unauthorized` pada `/v1/auth/me` atau endpoint terautentikasi lainnya, misal pasca reset DB MySQL lokal), **langsung jalankan auto-logout penuh** (`CustomerApiService().logout()` + `FirebaseAuth.instance.signOut()`) dan **arahkan user ke halaman `LoginScreen`**.
> 3. **Favorit Mode Guest (`SharedPreferences`) + Auto-Sync ke DB Saat Login (Temuan 1):** Izinkan user yang belum login (*guest*) menyimpan favorit (`MENU` maupun `STORE`) di `SharedPreferences` lokal HP agar langsung muncul di tab **Favorite**, lalu **otomatis sinkronkan ke database (`POST /v1/favorites`)** saat user login/register.
> 4. **Chip Ke-4 `Cemilan` di Halaman `Favorite` (Temuan 1):** Tambahkan chip sub-filter ke-4 **`Cemilan`** di tab FlexFood halaman `Favorite` (`Makanan | Minuman | Cemilan | Restoran`) agar 100% konsisten dengan 3 kategori menu kanonis di database & `FlexFoodScreen`.
> 5. **Perbaikan Crash Layout `ElevatedButton` (`Cannot hit test a render box that has never been laid out` — Temuan 2, 3, 4A):** Ubah `minimumSize: const Size(double.infinity, 52)` pada global `AppTheme.lightTheme.elevatedButtonTheme` menjadi `const Size(64, 48)` dan pasang `minimumSize` eksplisit pada `PromoVoucherBar` (`Size(76, 42)`) serta `order_account_guard.dart` (`Size(0, 40)`).
> 6. **Perombakan UX `PlacePickerBottomSheet` & Kamera `SimulatedMapView` (Temuan 4B & 4C):**
>    - Sembunyikan mini-map otomatis saat keyboard Android muncul (`viewInsets.bottom > 0`) dan beri padding bawah sebesar `viewInsets.bottom` agar hasil OpenStreetMap & tombol `"Gunakan ..."` tidak tertutup keyboard.
>    - Aktifkan tombol Enter/Done pada keyboard (`textInputAction: TextInputAction.done` + `onSubmitted`).
>    - Buat pin tengah **`"Titik Lokasi Terpilih"`** benar-benar interaktif mengikuti geseran peta (`MapController` + `onPositionChanged`), dilengkapi tombol **"Pilih Titik Peta Ini"** (dengan *reverse geocoding* nama jalan otomatis) dan tombol **"Lokasi GPS Saat Ini"**.
>    - Ganti ke-7 pemanggilan pasif `tryGetKnownUserPosition()` menjadi `requestAndGetUserPosition()`.
> 7. **Kunci Eksklusif `API_BASE_URL` & Anti-Hijack (Temuan 5):** Jika `--dart-define=API_BASE_URL=...` diberikan, kunci `_baseCandidates` dan `resolveUrl` di `CustomerApiService`, `WaGatewayService`, dan `EmailOtpService` **HANYA** ke URL tersebut (dilarang fallback ke `https://api.rideon.my.id`), serta amankan `_decodeJson` dari respon HTML `502 Bad Gateway`.
> 8. **Hard Constraints:** Dilarang menyentuh `apps/page_toko/` dan `apps/driver_app/`, serta dilarang deploy ke OCI atau build APK release.

---

## 1. Ringkasan Forensik 5 Temuan Bug Pengujian HP

| Temuan | Gejala di HP & Terminal | Akar Masalah (Bukti Kode & Log Nginx) |
| :--- | :--- | :--- |
| **Temuan 1** *(Gambar 1 & 2)* | Love menu `Mie Ayam Mang Joni` di Beranda menjadi hitam, tapi di tab `Favorite` kosong (`"Belum ada makanan favorit"`). | 1. **Zombie Session (`401` / `500`):** Log Nginx mencatat `GET /v1/auth/me` → `401` dan `POST /v1/favorites` → `500` karena HP masih menyimpan UUID akun lama (`fd1bd422-...`) sebelum volume MySQL lokal di-reset. `MainScreen` mengabaikan error 401, sehingga `INSERT INTO user_favorites` gagal Foreign Key 500.<br>2. **Silent Optimistic UI:** `PilihanTerlarisSection` & `FoodGridView` langsung menghitamkan ikon hati dan menelan error (`catch (_) {}`) tanpa rollback, belum menyimpan favorit guest di `SharedPreferences`, serta belum memiliki notifier sinkronisasi 2 arah dengan `FavoritScreen`. |
| **Temuan 2** *(Gambar 3)* | Peta FlexRide saat lanjut "Pilih Kendaraan" tidak memunculkan bottom sheet, peta tidak bisa digerakkan, terminal spam `'Cannot hit test a render box that has never been laid out.'` | `AppTheme.lightTheme` ([app_theme.dart:41](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/core/theme/app_theme.dart#L41)) memasang `minimumSize: const Size(double.infinity, 52)` pada semua `ElevatedButton`. Di dalam `VehicleSelectionSheet`, widget `PromoVoucherBar` ([promo_voucher_bar.dart:402](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/core/widgets/promo_voucher_bar.dart#L402)) menaruh `ElevatedButton('Pakai')` di dalam `Row` tanpa `Expanded`/`minimumSize`, memicu crash layout `BoxConstraints forces an infinite width`. |
| **Temuan 3** *(Gambar 4)* | Konfirmasi Pesanan FlexFood (`CheckoutView`) hanya menampilkan halaman putih di bawah header + `'Cannot hit test a render box that has never been laid out.'` | **Sama persis dengan Temuan 2:** `CheckoutView` ([checkout_view.dart:1564](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexfood/presentation/modules/checkout/checkout_view.dart#L1564)) merender `PromoVoucherBar` di dalam `SingleChildScrollView`, sehingga crash `ElevatedButton` (`double.infinity` di dalam `Row`) menggagalkan layout seluruh body halaman. |
| **Temuan 4** *(Gambar 5)* | FlexSend tidak bisa memasukkan alamat + terminal menampilkan `'D/FlutterJNI(23645): Sending viewport metrics to the engine.'` | 1. Begitu lokasi toko pertama dipilih, `ShoppingFormView` ([shopping_form_view.dart:462](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/modules/form/shopping_form_view.dart#L462)) merender `PromoVoucherBar` dan mengalami crash layout yang sama.<br>2. Di `PlacePickerBottomSheet` ([place_picker_bottom_sheet.dart](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/features/flexsend/presentation/modules/form/place_picker_bottom_sheet.dart)), saat keyboard Android naik (~350 dp), mini-map `170px` mendorong daftar hasil OSM & tombol `"Gunakan alamat"` ke balik keyboard, `TextField` tidak punya `onSubmitted`, pin `"Titik Lokasi Terpilih"` hanya gambar statis, dan `SimulatedMapView` terjebak di laut `(-2.5, 118.0)` zoom 5.0 karena tanpa `MapController` & masih memakai `tryGetKnownUserPosition()` pasif. |
| **Temuan 5** *(Gambar 6 & 7)* | Gambar menu & promo di Beranda tiba-tiba hilang menjadi ikon placeholder (16.16), dan setelah Hot Reload (16.17) kembali normal. | Log Nginx pukul `16:16:23` mencatat `POST /ai/chat` → `502 Bad Gateway` (HTML) karena container `ai-service` belum dinyalakan. Di `CustomerApiService._decodeJson` ([customer_api_service.dart:184](file:///home/leon/Documents/Project/RideOn/apps/customer_app/lib/core/services/customer_api_service.dart#L184)), `jsonDecode` atas HTML 502 melempar `FormatException` yang memicu `_requestJson` melakukan *failover* ke `_fallbackUrls` hingga menimpa `_resolvedBaseUrl = 'https://api.rideon.my.id'` (server OCI lama yang `photo_url`-nya kosong). |

---

## 2. Panduan Eksekusi Terstruktur (`task.md` untuk Eksekutor)

---

### FASE 1 — Bersih-Bersih Total: Hapus 60 File Dead-Code (8.523 Baris), 14 Aset Sampah, 3 File Log, & Penyeragaman Folder `presentation/modules/`

#### 1.1 Hapus 60 File `.dart` Dead-Code yang 100% Tidak Terpakai di `apps/customer_app/lib/`
- [x] **C1.1 — Hapus 60 file bangkai/duplikat berikut:**
  ```bash
  rm -f \
    apps/customer_app/lib/core/constants/app_assets_v2.dart \
    apps/customer_app/lib/features/aktivitas/presentation/modules/receipt/rangkuman_aktivitas_screen.dart \
    apps/customer_app/lib/features/flexride/presentation/modules/vehicle_selection/vehicle_option_model.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/email_fallback_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/forgot_password_logic.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/forgot_password_wrapper.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/request_otp_card.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/reset_password_card.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/reset_password_email_sent_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/reset_password_success_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/modules/forgot_password/verify_otp_card.dart \
    apps/customer_app/lib/features/auth/presentation/modules/login_form/login_form_view.dart \
    apps/customer_app/lib/features/auth/presentation/modules/login_form/login_logic.dart \
    apps/customer_app/lib/features/auth/presentation/modules/login_header/login_header_view.dart \
    apps/customer_app/lib/features/auth/presentation/modules/login_social/login_social_view.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/country_code_model.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/country_picker_sheet.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/fallback_sms_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/register_form_view.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/register_input_field.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/register_logic.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/register_otp_view.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/register_phone_field.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/register_success_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/register_terms_checkbox.dart \
    apps/customer_app/lib/features/auth/presentation/modules/register/terms_bottom_sheet.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/auth_input_field.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/auth_social_buttons.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/country_picker_modal.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/fallback_sms_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/register_success_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/reset_password_email_sent_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/reset_password_success_dialog.dart \
    apps/customer_app/lib/features/auth/presentation/widgets/terms_and_conditions_modal.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/alamat_email/alamat_email_form_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/alamat_email/alamat_email_logic.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/alamat_email/alamat_email_otp_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/alamat_email/email_verification_dialog.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/atur_posisi_foto/crop_action_buttons.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/atur_posisi_foto/crop_frame_painter.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/atur_posisi_foto/crop_image_processor.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/atur_posisi_foto/crop_preview_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/keamanan_akun/keamanan_akun_logic.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/keamanan_akun/keamanan_form_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/keamanan_akun/keamanan_success_dialog.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/lokasi_anda/lokasi_control_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/lokasi_anda/lokasi_map_module.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/nomor_wa/nomor_wa_form_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/nomor_wa/nomor_wa_logic.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/nomor_wa/nomor_wa_otp_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/pengaturan_akun/menu_item_tile.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/pengaturan_akun/pengaturan_top_header.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/pengaturan_akun/privacy_policy_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/pengaturan_akun/profil_header_card.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/pengaturan_akun/theme_bottom_sheet.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/pengaturan_akun/tombol_keluar_akun.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/ubah_profil/pilih_foto_bottom_sheet.dart \
    apps/customer_app/lib/features/pengaturan/presentation/modules/ubah_profil/ubah_profil_form_card.dart
  ```

#### 1.2 Hapus 14 File Aset Gambar/Ikon Sampah & 3 File Log di `apps/customer_app/`
- [x] **C1.2 — Hapus 14 file aset tak terpakai & 3 file `flutter_01..03.log`:**
  ```bash
  rm -f \
    apps/customer_app/flutter_01.log \
    apps/customer_app/flutter_02.log \
    apps/customer_app/flutter_03.log \
    apps/customer_app/assets/images/logo/img_logo_purple.png \
    apps/customer_app/assets/images/logo/img_logo_white.png \
    apps/customer_app/assets/icons/home/ic_dining_badge.png \
    apps/customer_app/assets/icons/home/ic_dining_white.png \
    apps/customer_app/assets/icons/navbar/ic_nav_favorite_active.png \
    apps/customer_app/assets/icons/places/ic_place_kantor_clean.png \
    apps/customer_app/assets/icons/places/ic_place_kantor_hd.png \
    apps/customer_app/assets/icons/places/ic_place_kantor_vector.png \
    apps/customer_app/assets/icons/places/ic_place_mall_clean.png \
    apps/customer_app/assets/icons/places/ic_place_mall_hd.png \
    apps/customer_app/assets/icons/places/ic_place_mall_vector.png \
    apps/customer_app/assets/icons/places/ic_place_rumah_clean.png \
    apps/customer_app/assets/icons/places/ic_place_rumah_hd.png \
    apps/customer_app/assets/icons/places/ic_place_rumah_vector.png
  ```

#### 1.3 Seragamkan Seluruh Fitur ke Pola `presentation/pages/` + `presentation/modules/` (Hapus Semua Folder `presentation/widgets/` di Dalam `features/`)
- [x] **C1.3 — Lebur `features/main/presentation/widgets/` & `features/pengaturan/presentation/widgets/` ke `presentation/modules/`:**
  - Di `apps/customer_app/lib/features/main/presentation/pages/main_screen.dart`:
    - Ubah `import '../widgets/custom_bottom_nav_bar.dart';` dan `export '../widgets/custom_bottom_nav_bar.dart';` menjadi `../modules/navigation/custom_bottom_nav_bar.dart`.
    - Hapus folder `apps/customer_app/lib/features/main/presentation/widgets/`.
  - Di `apps/customer_app/lib/features/pengaturan/presentation/`:
    - Pindahkan file aktif dari `widgets/` ke `modules/` yang sesuai:
      - `widgets/country_code_selector.dart` → `modules/shared/country_code_selector.dart`
      - `widgets/sub_header_widget.dart` → `modules/shared/sub_header_widget.dart`
      - `widgets/crop_frame_painter.dart` → `modules/atur_posisi_foto/crop_frame_painter.dart`
      - `widgets/email_verification_dialog.dart` → `modules/alamat_email/email_verification_dialog.dart`
      - `widgets/menu_item_tile.dart` → `modules/pengaturan_akun/menu_item_tile.dart`
      - `widgets/profil_header_card.dart` → `modules/pengaturan_akun/profil_header_card.dart`
      - `widgets/tombol_keluar_akun.dart` → `modules/pengaturan_akun/tombol_keluar_akun.dart`
    - Perbarui path `import`/`export` di `apps/customer_app/lib/features/pengaturan/presentation/pages/*.dart` dan `apps/customer_app/test/email_otp_test.dart` (`email_success_dialog.dart` → `modules/alamat_email/email_success_dialog.dart`).
    - Hapus folder `apps/customer_app/lib/features/pengaturan/presentation/widgets/` dan `apps/customer_app/lib/features/auth/presentation/widgets/`.
- [x] **C1.4 — Rapikan 3 Service di `features/auth/data/` (`wa_gateway_service.dart`, `email_otp_service.dart`, `auth_service.dart`):**
  - Di `wa_gateway_service.dart` dan `email_otp_service.dart`: jika `const String.fromEnvironment('API_BASE_URL')` tidak kosong dan `customBaseUrl == null`, kunci `_candidates` **hanya** ke `[String.fromEnvironment('API_BASE_URL')]` (hapus fallback ke `https://api.rideon.my.id` saat `API_BASE_URL` aktif!).
  - Di `auth_service.dart`: hapus method stub/komentar mati yang tidak pernah dipanggil di mana pun, pertahankan method yang dipakai oleh `login_screen.dart`, `register_screen.dart`, `forgot_password_screen.dart`, `nomor_wa_screen.dart`, `keamanan_akun_screen.dart`, dan `login_screen_test.dart`.

---

### FASE 2 — Modularisasi 17 File Raksasa (>750 Baris) Menjadi Modul ≤ ~350–450 Baris & Pemisahan Data Fallback

> [!NOTE]
> **Aturan Modularisasi Aman:**
> - Gunakan `export` pada file utama bila kelas/model yang diekstrak di-import oleh file lain atau test.
> - **Jangan mengubah** `Key` / `ValueKey` widget atau signature constructor publik agar seluruh widget test di `apps/customer_app/test/` tetap 100% kompatibel.

#### 2.1 Modularisasi `lib/core/` (`customer_models.dart` 912 baris & `customer_api_service.dart` 810 baris)
- [x] **M2.1 — Pecah `apps/customer_app/lib/core/models/customer_models.dart` (912 baris) menjadi 3 file domain (~280–320 baris/file):**
  1. `apps/customer_app/lib/core/models/auth_models.dart`: `CustomerUser`, `SavedAddress`.
  2. `apps/customer_app/lib/core/models/catalog_models.dart`: `PublicStore`, `MenuCustomizationOption`, `MenuVariantGroup`, `MenuCustomization`, `PublicMenuItem`, `PromotionItem`, `TourismDestination`, `UserFavorite`.
  3. `apps/customer_app/lib/core/models/order_models.dart`: `OrderEstimate`, `CustomerOrderItem`, `QrisPaymentResult`, `CustomerOrder`, `OrderChatMessage`.
  4. `apps/customer_app/lib/core/models/customer_models.dart` (~5 baris barrel file):
     ```dart
     export 'auth_models.dart';
     export 'catalog_models.dart';
     export 'order_models.dart';
     ```
- [x] **M2.2 — Pecah `apps/customer_app/lib/core/services/customer_api_service.dart` (810 baris) menggunakan `part` / `part of` menjadi 3 file (~250–300 baris/file):**
  1. `customer_api_service.dart`: core singleton, session & token management, `_requestJson`, `_decodeJson`, `uploadFile`, serta deklarasi `part 'customer_api_catalog_ext.dart';` dan `part 'customer_api_orders_ext.dart';`.
  2. `customer_api_catalog_ext.dart` (`part of 'customer_api_service.dart';`): `getStores`, `getStoreDetail`, `getPublicMenus`, `getPromotions`, `getTourismDestinations`, `getFavorites`, `addFavorite`, `deleteFavorite`, serta helper Guest Favorites (`SharedPreferences`) & sync.
  3. `customer_api_orders_ext.dart` (`part of 'customer_api_service.dart';`): `estimateOrder`, `createOrder`, `getOrderMessages`, `sendOrderMessage`, `getMyOrders`, `getOrder`, `cancelOrder`, `submitRating`, `generateOrderQris`, `getQrisStatus`, `aiChat`, `createSupportTicket`.

#### 2.2 Modularisasi `lib/features/auth/` (`register_screen.dart` 2.002 baris & `forgot_password_screen.dart` 1.287 baris)
- [x] **M2.3 — Pecah `register_screen.dart` (2.002 baris → 4 file ≤ 450 baris):**
  - Hapus class duplikat `CountryCode` (baris 21–49) dan `PhoneNumberFormatter` (baris 51–91) dari `register_screen.dart`; gunakan `package:rideon/core/models/country_code.dart` dan `package:rideon/core/utils/phone_number_formatter.dart` (tambahkan `export` di `register_screen.dart` jika dibutuhkan).
  - Ekstrak ke `apps/customer_app/lib/features/auth/presentation/modules/register/`:
    1. `register_terms_sheet.dart`: bottom sheet Syarat & Ketentuan (`showRegisterTermsSheet` + `_buildTermsSection`, ~250 baris).
    2. `register_dialogs.dart`: dialog Country Picker (`showRegisterCountryPicker`), dialog sukses registrasi (`showRegisterSuccessDialog`), dan dialog fallback SMS/Email (~280 baris).
    3. `register_otp_section.dart`: widget tampilan verifikasi OTP 6 digit (`RegisterOtpVerificationSection`, ~280 baris).
    4. `register_form_section.dart`: widget form input pendaftaran + phone field (`RegisterFormSection`, ~320 baris).
  - `register_screen.dart` tersisa ~380 baris sebagai koordinator state & API/OTP orchestration.
- [x] **M2.4 — Pecah `forgot_password_screen.dart` (1.287 baris → 3 file ≤ 430 baris):**
  - Ekstrak ke `apps/customer_app/lib/features/auth/presentation/modules/forgot_password/`:
    1. `forgot_password_dialogs.dart`: `showForgotEmailSentDialog`, `showForgotSuccessDialog`, `showForgotEmailFallbackDialog` (~340 baris).
    2. `forgot_password_step_cards.dart`: widget step 1 (`ForgotRequestOtpCard`), step 2 (`ForgotVerifyOtpCard`), step 3 (`ForgotResetPasswordCard`) (~430 baris).
  - `forgot_password_screen.dart` tersisa ~350 baris sebagai koordinator state.

#### 2.3 Modularisasi `lib/features/pengaturan/` (`nomor_wa_screen.dart` 1.002 baris, `alamat_email_screen.dart` 802 baris, `lokasi_anda_screen.dart` 791 baris, `pengaturan_akun_screen.dart` 686 baris)
- [x] **M2.5 — Pecah 4 file besar di `features/pengaturan/presentation/pages/`:**
  1. `nomor_wa_screen.dart` (1.002 baris): ekstrak `modules/nomor_wa/nomor_wa_country_picker_sheet.dart` dan `modules/nomor_wa/nomor_wa_otp_section.dart` sehingga `nomor_wa_screen.dart` ≤ 420 baris.
  2. `alamat_email_screen.dart` (802 baris): ekstrak `modules/alamat_email/alamat_email_otp_section.dart` sehingga `alamat_email_screen.dart` ≤ 420 baris.
  3. `lokasi_anda_screen.dart` (791 baris): ekstrak `modules/lokasi_anda/lokasi_map_container.dart` dan `modules/lokasi_anda/lokasi_control_form.dart` sehingga `lokasi_anda_screen.dart` ≤ 380 baris.
  4. `pengaturan_akun_screen.dart` (686 baris): ekstrak `modules/pengaturan_akun/pengaturan_dialogs_and_sheets.dart` (dialog konfirmasi keluar & theme sheet) sehingga `pengaturan_akun_screen.dart` ≤ 380 baris.

#### 2.4 Modularisasi `lib/features/favorit/` (`favorit_screen.dart` 1.824 baris) & `lib/features/home/` (`global_search_screen.dart` 1.191 baris)
- [x] **M2.6 — Pecah `favorit_screen.dart` (1.824 baris → 5 file ≤ 420 baris):**
  1. `apps/customer_app/lib/features/favorit/data/favorit_fallback_data.dart`: seluruh data mock `_fallbackFoodItems`, `_fallbackDrinkItems`, `_fallbackRestaurants`, `_fallbackRideLocations`, `_fallbackSendLocations` (~140 baris).
  2. `apps/customer_app/lib/features/favorit/presentation/modules/dialogs/favorit_remove_dialog.dart`: `showConfirmRemoveFavoriteDialog` (~150 baris).
  3. `apps/customer_app/lib/features/favorit/presentation/modules/sections/favorit_flexfood_section.dart`: section sub-filter (`Makanan | Minuman | Cemilan | Restoran`) + grid kartu menu & restoran (~380 baris).
  4. `apps/customer_app/lib/features/favorit/presentation/modules/sections/favorit_ride_send_sections.dart`: section rute FlexRide & lokasi toko FlexSend + empty state (~380 baris).
  5. `favorit_screen.dart`: tersisa ~360 baris sebagai koordinator state, pemuat API/Guest favorites, dan pengaya jarak GPS.
- [x] **M2.7 — Pecah `global_search_screen.dart` (1.191 baris → 3 file ≤ 420 baris):**
  1. `apps/customer_app/lib/features/home/presentation/modules/global_search/global_search_tiles.dart`: seluruh tile builder (`Service`, `Food`, `Restaurant`, `SavedAddress`, `Wisata`, `Osm`, `Promo`) (~390 baris).
  2. `apps/customer_app/lib/features/home/presentation/modules/global_search/global_search_empty_views.dart`: tampilan discovery awal & tampilan pencarian kosong + data fallback (~350 baris).
  3. `global_search_screen.dart`: tersisa ~380 baris.

#### 2.5 Modularisasi `lib/features/flexfood/` (`checkout_view.dart` 1.724 baris, `food_tracking_view.dart` 1.424 baris, `food_grid_view.dart` 1.162 baris, `restaurant_view.dart` 865 baris)
- [x] **M2.8 — Pecah `checkout_view.dart` (1.724 baris → 4 file ≤ 430 baris):**
  1. `modules/checkout/checkout_address_sheet.dart`: bottom sheet `showCheckoutChangeAddressSheet` (~410 baris).
  2. `modules/checkout/checkout_payment_method_card.dart`: kartu pilihan Tunai/QRIS + box matriks QRIS & status verifikasi (~420 baris).
  3. `modules/checkout/checkout_summary_cards.dart`: kartu alamat pengantaran, ringkasan item pesanan, dan rincian pembayaran (~300 baris).
  4. `checkout_view.dart`: tersisa ~380 baris.
- [x] **M2.9 — Pecah `food_tracking_view.dart` (1.424 baris → 4 file ≤ 400 baris):**
  1. `modules/tracking/food_tracking_map.dart`: `FoodTrackingMap` & `_FoodMapPainter` (~270 baris).
  2. `modules/tracking/food_completed_dialog.dart`: dialog selesai pesanan & rating bintang resto + driver (~340 baris).
  3. `modules/tracking/food_contact_driver_sheet.dart`: bottom sheet hubungi driver & timeline step (~320 baris).
  4. `food_tracking_view.dart`: tersisa ~390 baris.
- [x] **M2.10 — Pecah `food_grid_view.dart` (1.162 baris → 3 file ≤ 420 baris) & `restaurant_view.dart` (865 baris → 3 file ≤ 380 baris):**
  - Di `modules/food_grid/`: ekstrak `food_grid_cards.dart` (kartu menu grid & kartu restoran populer, ~420 baris) dan `food_grid_filter_bars.dart` (search bar, tab switcher, category chips, ~300 baris), menyisakan `food_grid_view.dart` ~380 baris.
  - Di `modules/restaurant/`: ekstrak `restaurant_fallback_content.dart` (konten fallback test `_buildFallbackContent`, ~190 baris) dan `restaurant_menu_card.dart` (kartu menu live & info header resto, ~280 baris), menyisakan `restaurant_view.dart` ~370 baris.

#### 2.6 Modularisasi `lib/features/flexride/` (`flexride_screen.dart` 1.324 baris, `location_picker_module.dart` 1.200 baris) & `lib/features/flexsend/` (`shopping_receipt_view.dart` 1.436 baris, `flexsend_screen.dart` 896 baris)
- [x] **M2.11 — Pecah `flexride_screen.dart` (1.324 baris → 3 file ≤ 430 baris) & `location_picker_module.dart` (1.200 baris → 3 file ≤ 420 baris):**
  - Di `features/flexride/presentation/modules/dialogs/`: ekstrak `flexride_qris_dialog.dart` (dialog pembayaran QRIS live PayG, ~310 baris) dan `flexride_completion_dialog.dart` (dialog selesaikan orderan & beri nilai driver, ~290 baris), menyisakan `flexride_screen.dart` ~430 baris.
  - Di `features/flexride/presentation/modules/location_picker/`: ekstrak `location_picker_inputs_card.dart` (ilustrasi header + box input jemput/tujuan/GPS, ~340 baris) dan `location_picker_results_list.dart` (daftar hasil pencarian OSM, alamat tersimpan, & riwayat rute, ~420 baris), menyisakan `location_picker_module.dart` ~360 baris.
- [x] **M2.12 — Pecah `shopping_receipt_view.dart` (1.436 baris → 4 file ≤ 420 baris) & `flexsend_screen.dart` (896 baris → 2 file ≤ 450 baris):**
  - Di `features/flexsend/presentation/modules/receipt/`: ekstrak `shopping_completion_dialog.dart` (dialog selesai & rating driver FlexSend, ~280 baris), `shopping_qris_section.dart` (kartu metode pembayaran Tunai/QRIS & matriks QRIS, ~380 baris), dan `shopping_items_breakdown_card.dart` (rincian barang per lokasi & rincian biaya, ~340 baris), menyisakan `shopping_receipt_view.dart` ~360 baris.
  - Di `features/flexsend/`: ekstrak data mock lokasi awal (`!widget.initialEmpty` pada mode fallback) beserta helper kalkulasi ongkir ke `data/flexsend_fallback_data.dart`, menyisakan `flexsend_screen.dart` ≤ 450 baris.

---

### FASE 3 — Perbaikan Tuntas 5 Bug Temuan Pengujian HP (R1 s/d R5)

#### R1 — Perbaikan Crash Layout `ElevatedButton` (`Cannot hit test a render box that has never been laid out`) [Temuan 2, 3, & 4A]
- [x] **R1.1 — `apps/customer_app/lib/core/theme/app_theme.dart`:**
  - Di `AppTheme.lightTheme` (baris 41), ubah `minimumSize: const Size(double.infinity, 52)` menjadi `minimumSize: const Size(64, 48)`.
  - Tambahkan `elevatedButtonTheme` yang sama (`minimumSize: const Size(64, 48)`) pada `AppTheme.darkTheme`.
- [x] **R1.2 — `apps/customer_app/lib/core/widgets/promo_voucher_bar.dart` & `order_account_guard.dart`:**
  - Di `PromoVoucherBar` (tombol `ElevatedButton` `'Pakai'` di dalam `Row`), tambahkan `minimumSize: const Size(76, 42)` pada `ElevatedButton.styleFrom(...)`.
  - Di `order_account_guard.dart` (kedua `ElevatedButton` di dalam `AlertDialog.actions`), tambahkan `minimumSize: const Size(0, 40)` pada `ElevatedButton.styleFrom(...)`.

#### R2 — Isolasi `API_BASE_URL`, Anti-Hijack Non-JSON di `CustomerApiService`, & Validasi `user_id` di Backend [Temuan 5 & 1A]
- [x] **R2.1 — Kunci Eksklusif `_baseCandidates` & `resolveUrl` (`apps/customer_app/lib/core/services/customer_api_service.dart`):**
  - Di `_baseCandidates`: jika `_envBaseUrl.isNotEmpty`, langsung `return [_envBaseUrl];` (jangan sertakan `_fallbackUrls` sehingga mustahil terlempar ke `https://api.rideon.my.id`).
  - Di `resolveUrl(String path)`: gunakan `final base = _envBaseUrl.isNotEmpty ? _envBaseUrl : (_resolvedBaseUrl ?? _fallbackUrls.first);`.
- [x] **R2.2 — Bungkus `jsonDecode` di `_decodeJson` dengan `try / catch` (`customer_api_service.dart`):**
  - Pastikan respon non-JSON seperti HTML `502 Bad Gateway` dari Nginx tidak melempar `FormatException`, melainkan melempar `CustomerApiException('HTTP ${res.statusCode}', res.statusCode)`.
- [x] **R2.3 — Validasi Eksistensi `user_id` di `POST /v1/favorites` Backend (`services/rideon-api/handlers_catalog.go`):**
  - Di `handleFavorites` pada `case http.MethodPost:`: sebelum `INSERT INTO user_favorites`, cek apakah `userID` ada di tabel `users`:
    ```go
    var userExists int
    if err := s.db.QueryRowContext(r.Context(), `SELECT 1 FROM users WHERE id = ? LIMIT 1`, userID).Scan(&userExists); errors.Is(err, sql.ErrNoRows) {
        writeJSON(w, http.StatusUnauthorized, map[string]any{"error": "Sesi pengguna tidak valid atau sudah kedaluwarsa, silakan login kembali"})
        return
    }
    ```
    *(Menggunakan `errors.Is(err, sql.ErrNoRows)` agar DB MySQL real mengembalikan HTTP 401 saat UUID user tidak ada, sementara unit test sqlmock lama tetap lulus)*.

#### R3 — Auto-Logout *Zombie Session* (`401`), Guest Favorites (`SharedPreferences`) + Sync Saat Login, & Chip Ke-4 `Cemilan` di `FavoritScreen` [Temuan 1 & 4D]
- [x] **R3.1 — Notifier Sesi 401 & Penyimpanan Favorit Guest Lokal di `CustomerApiService`:**
  - Tambahkan:
    ```dart
    static const String _kGuestFavoritesKey = 'customer_guest_favorites_json';
    static final ValueNotifier<int> favoriteChangeNotifier = ValueNotifier<int>(0);
    static final ValueNotifier<int> unauthorizedSessionNotifier = ValueNotifier<int>(0);
    ```
  - Di `_requestJson`: bila request gagal dengan `CustomerApiException` (`statusCode == 401`) padahal `hasSession == true` (dan `path != '/v1/auth/login'` serta `path != '/v1/auth/verify-password'`), otomatis panggil `await logout();` dan naikkan `unauthorizedSessionNotifier.value++`.
  - Pada `getFavorites()`, `addFavorite()`, dan `deleteFavorite()`:
    - Bila `!hasSession` (Guest): baca/simpan/hapus favorit di `SharedPreferences` (`_kGuestFavoritesKey`) dan naikkan `favoriteChangeNotifier.value++`.
    - Bila `hasSession` (Login): sinkronkan sisa favorit guest lokal ke `POST /v1/favorites` (`syncGuestFavoritesToServer()`), jalankan operasi ke server, dan naikkan `favoriteChangeNotifier.value++`.
  - Panggil `unawaited(syncGuestFavoritesToServer());` secara otomatis di akhir `login()`, `registerCustomer()`, dan `loginWithGoogle()`.
- [x] **R3.2 — Auto-Logout & Redirect ke `LoginScreen` di `MainScreen` (`main_screen.dart`):**
  - Pasang listener pada `CustomerApiService.unauthorizedSessionNotifier` di `MainScreen`.
  - Saat terpicu (atau saat `api.getMe()` mengembalikan 401): panggil `await CustomerApiService().logout();`, `try { await FirebaseAuth.instance.signOut(); } catch (_) {}`, lalu arahkan `Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginScreen()), (route) => false)`.
- [x] **R3.3 — Sinkronisasi 2 Arah & Rollback di `PilihanTerlarisSection`, `FoodGridView`, & `RestaurantView`:**
  - Pasang listener `CustomerApiService.favoriteChangeNotifier` di `PilihanTerlarisSection` (`food_section_view.dart`) dan `FoodGridView` (`food_grid_view.dart`) agar status ikon hati selalu sinkron antara Beranda, FlexFood, dan tab Favorite.
  - Muat `api.getFavorites()` baik saat login maupun guest (`!api.hasSession`), izinkan guest men-tap tombol love tanpa blokir, dan lakukan **rollback** state hati bila `addFavorite`/`deleteFavorite` melempar error.
- [x] **R3.4 — Tambahkan Chip Sub-Filter Ke-4 `'Cemilan'` di `FavoritScreen`:**
  - Di `FavoritScreen`, pasang listener `CustomerApiService.favoriteChangeNotifier` dan muat `await api.getFavorites()` baik untuk user login maupun guest.
  - Tambahkan chip ke-4 **`Cemilan`** (`0: Makanan`, `1: Minuman`, `2: Cemilan`, `3: Restoran`) dengan ikon `Icons.bakery_dining_rounded`, list `_favoriteSnackItems`, filter `_isSnackCategory` (`category.toLowerCase().contains('cemilan')`), serta empty state `"Belum ada cemilan favorit"`.

#### R4 — Perombakan UX `PlacePickerBottomSheet`, Pin Peta Interaktif + Reverse Geocoding, & Kamera `SimulatedMapView` [Temuan 4B & 4C]
- [x] **R4.1 — `SimulatedMapView` dengan `MapController` & Callback `onMapMoved` (`simulated_map_view.dart`):**
  - Ubah `SimulatedMapView` menjadi `StatefulWidget` dengan `final MapController _mapController = MapController();` dan callback opsional `final void Function(double lat, double lng)? onMapMoved;`.
  - Di `didUpdateWidget`: saat koordinat `pickupLat`/`pickupLng` atau `dropoffLat`/`dropoffLng` berubah menjadi koordinat valid, panggil `_mapController.move(newCenter, 15.0)` di post-frame callback agar kamera peta langsung berpindah dari laut `(-2.5, 118.0)` ke lokasi GPS user!
  - Di `MapOptions`: teruskan `onPositionChanged: (camera, hasGesture) { if (hasGesture) widget.onMapMoved?.call(camera.center.latitude, camera.center.longitude); }`.
- [x] **R4.2 — `OsmNominatimService.reverseGeocode(double lat, double lng)` (`osm_nominatim_service.dart`):**
  - Tambahkan method `Future<String> reverseGeocode(double lat, double lng)` yang memanggil endpoint `/reverse` Nominatim (`format=jsonv2`, `accept-language=id`) dengan fallback koordinat `'Titik Peta (${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)})'`.
- [x] **R4.3 — Perbaikan `PlacePickerBottomSheet` (`place_picker_bottom_sheet.dart`):**
  - **Sembunyikan Mini-Map Saat Keyboard Muncul:** Saat `MediaQuery.of(context).viewInsets.bottom > 0`, sembunyikan blok mini-map dan tambahkan `Padding(padding: EdgeInsets.only(bottom: bottomInset))` agar tombol `"Gunakan '...' sebagai alamat"` dan hasil OpenStreetMap terlihat penuh di atas keyboard.
  - **Pin `"Titik Lokasi Terpilih"` Interaktif + 2 Tombol Aksi Cepat:**
    - Simpan `_mapCenterLatLng` yang di-update oleh `onMapMoved` dari `SimulatedMapView`.
    - Sediakan tombol **"Lokasi GPS Saat Ini"** (`Key('btn_picker_use_gps')`) dan tombol **"Pilih Titik Peta Ini"** (`Key('btn_picker_use_map_pin')`) yang melakukan `reverseGeocode` pada koordinat pin tengah peta, memilih alamat tersebut, dan menutup bottom sheet.
  - **Tombol Enter/Done di Keyboard:** Tambahkan `textInputAction: TextInputAction.done` dan `onSubmitted` pada `TextField` pencarian.
- [x] **R4.4 — Ganti 7 Pemanggilan Pasif `tryGetKnownUserPosition()` menjadi `requestAndGetUserPosition()`:**
  - Ganti di `flexride_screen.dart`, `location_picker_module.dart`, `flexfood_screen.dart`, `flexsend_screen.dart`, `place_picker_bottom_sheet.dart`, `global_search_screen.dart`, dan `wisata_detail_screen.dart`.

#### R5 — Optimasi Ukuran File PNG Besar di `./uploads/`
- [x] **R5.1 — Kompres 4 file PNG > 350 KB di `./uploads/` dengan Python `Pillow`:**
  - Optimalkan `uploads/wisata/wisata_bandaneira.png` (2.1 MB), `uploads/wisata/wisata_ranukumbolo.png` (1.1 MB), `uploads/wisata/wisata_rinjani.png` (520 KB), dan `uploads/restoran/20000000-0000-4000-8000-000000000308.Warkop-Sanger-Kopi-Khop-Blang-Pulo/menu/cemilan/donat.png` (665 KB) agar sisi terpanjang ≤ `900px` dan terkompresi rapi (< 300 KB/file).

---

### FASE 4 (V1) — Penambahan Test Regresi, Verifikasi Statis Ringan, & Arahan Lengkap untuk User

> [!WARNING]
> **ATURAN KHUSUS FASE 4 SESUAI INSTRUKSI USER:**
> - **JANGAN** mengubah struktur atau memecah file di dalam `apps/customer_app/test/` — cukup tambahkan test regresi untuk 5 bug temuan HP di akhir `apps/customer_app/test/c1_c4_zero_hardcode_test.dart` (dan sesuaikan 1 path import di `email_otp_test.dart`).
> - **EKSEKUTOR AI DILARANG MENYALAKAN PODMAN ATAU MENJALANKAN `flutter test` BERAT SENDIRI** (agar RAM laptop tidak penuh). Eksekutor AI cukup menjalankan `flutter analyze` dan `go test` ringan, lalu memberikan arahan perintah di bawah ini agar **User sendiri yang menjalankan test dan menyalakan Podman (+`ai-service`)**.

- [x] **V1.1 — Tambahkan Test Regresi 5 Temuan HP di `apps/customer_app/test/c1_c4_zero_hardcode_test.dart`:**
  1. Test render `CheckoutView`, `VehicleSelectionSheet`, dan `ShoppingFormView` di dalam `MaterialApp(theme: AppTheme.lightTheme, ...)` → pastikan `PromoVoucherBar` tampil tanpa layout exception (`Cannot hit test a render box that has never been laid out`).
  2. Test Guest Favorites (`!CustomerApiService().hasSession`): tap love pada menu `Makanan` dan `Cemilan` di `PilihanTerlarisSection`, pastikan muncul di `FavoritScreen` pada tab `Makanan` dan chip ke-4 **`Cemilan`**.
  3. Test `PlacePickerBottomSheet`: pastikan `onSubmitted` pada `TextField` dan tombol `btn_picker_use_map_pin` berhasil memilih alamat.
  4. Test `CustomerApiService`: pastikan respon HTML `502 Bad Gateway` melempar `CustomerApiException(502)` (bukan `FormatException`).
- [x] **V1.2 — Jalankan Verifikasi Statis Ringan oleh Eksekutor AI:**
  ```bash
  # 1. Pastikan 0 dead files & semua file di lib/ sudah modular:
  cd /home/leon/Documents/Project/RideOn/apps/customer_app && flutter analyze
  # 2. Pastikan backend Go kompilasi & unit test ringan lulus:
  export PATH="$PATH:/usr/local/go/bin:$HOME/go/bin:$HOME/.local/go/bin"
  cd /home/leon/Documents/Project/RideOn/services/rideon-api && go test ./...
  ```
- [ ] **V1.3 — Sajikan Arahan Perintah Siap Salin kepada User (Untuk Dijalankan Sendiri oleh User):**
  Setelah `V1.1` dan `V1.2` lulus `0 issues`, tampilkan blok arahan berikut kepada User dan **STOP**:
  ```bash
  # =====================================================================
  # 1. JALANKAN WIDGET TEST FLUTTER (Opsional, Concurrency=2 Hemat RAM)
  # =====================================================================
  cd /home/leon/Documents/Project/RideOn/apps/customer_app
  flutter test --concurrency=2

  # =====================================================================
  # 2. NYALAKAN STACK PODMAN LOKAL LENGKAP (TERMASUK ai-service!)
  # =====================================================================
  cd /home/leon/Documents/Project/RideOn
  podman-compose up -d --build mysql rideon-api payg ai-service nginx

  # Cek kesehatan API & AI Service melalui Nginx (:8088):
  curl -sS http://localhost:8088/v1/health
  curl -sS http://localhost:8088/ai/health

  # =====================================================================
  # 3. JALANKAN CUSTOMER APP DI HP FISIK ANDROID
  # =====================================================================
  cd /home/leon/Documents/Project/RideOn/apps/customer_app
  flutter run --dart-define=API_BASE_URL=http://$(hostname -I | awk '{print $1}'):8088
  ```
