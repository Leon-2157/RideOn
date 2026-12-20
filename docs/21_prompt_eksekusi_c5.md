# Master Prompt Eksekusi Tahap C5 (`docs/21_prompt_eksekusi_c5.md`)

> File ini **khusus berisi prompt siap salin (*copy-paste*)** untuk eksekutor **Gemini 3.8 Flash High** (dengan dukungan Subagent) berdasarkan SSOT final di **[docs/20_revisi.md](file:///home/leon/Documents/Project/RideOn/docs/20_revisi.md)**.
> - Gunakan **Bagian A (Master Prompt Koordinator)** untuk menjalankan seluruh Tahap C5 (Fase **T1 → T5**) secara otomatis, berurutan, dan terkontrol.
> - Gunakan **Bagian B (Prompt Cadangan Per-Fase)** hanya apabila sesi/limit terputus di tengah jalan dan Anda ingin melanjutkan tepat dari fase yang belum selesai.

---

## A. Master Prompt Koordinator (Copy-Paste Penuh untuk Menjalankan T1 → T5)

```text
Kamu adalah Lead Engineer Koordinator untuk mengeksekusi **Tahap C5** pada monorepo RideOn (`/home/leon/Documents/Project/RideOn`).

## 1. SUMBER KEBENARAN TUNGGAL (SSOT)
- Baca penuh file `/home/leon/Documents/Project/RideOn/docs/20_revisi.md` SEBELUM menyentuh file apa pun.
- Semua spesifikasi, struktur folder, tabel pemetaan 8 toko & 15 menu, kontrak upload dinamis, daftar file yang boleh diubah, dan checklist Fase T1–T5 ada di `docs/20_revisi.md`.
- Gunakan `docs/18-audit-mendalam-customer-app-dan-sinkronisasi-data-real.md` dan `docs/19-catatan-fitur-skip-dan-integrasi-lanjutan.md` HANYA sebagai referensi latar belakang bila diperlukan — jika ada perbedaan, `docs/20_revisi.md` selalu MENANG.

## 2. GOAL / TUJUAN AKHIR YANG HARUS DICAPAI
1. Seluruh foto seed (8 toko, 15 menu unik, 3 promo, 3 wisata) tertata rapi & teroptimasi (maks 1024px) di `./uploads/` dengan pola `<UUID.SlugNama>` dan bind-mount `./uploads:/app/uploads:z` di `compose.yaml`, serta `.gitignore` melacak foto seed awal sambil mengabaikan upload runtime.
2. Seeder `docker/mysql/init/02_seed_lhokseumawe.sql` memiliki 8 akun toko aktif (`<toko>@gmail.com`, password & PIN `123456`), 15 menu unik dengan tepat 3 kategori kanonis (`Makanan`, `Minuman`, `Cemilan`), 3 promo, 3 wisata, ZERO `assets/images/`, dan ZERO baris pada `user_favorites`, `orders`, `order_messages`.
3. Backend Go `services/rideon-api` menerapkan **"Server Pintar Mengarsip Sendiri"**: deteksi JWT role (`CUSTOMER`/`DRIVER`/`STORE`/`ADMIN`) → query ID & nama dari DB → simpan otomatis ke folder `<UUID.SlugNama>` (tetap backward-compatible dengan client lama), serta staging `uploads/pending/` yang otomatis dipindahkan (`os.Rename`) saat `POST /v1/auth/register` sukses, lengkap dengan `go test ./...` 100% PASS.
4. `apps/customer_app` bersih 100% dari: tombol `"Tanya AI Menu"`, slider banner promo di FlexFood, tombol `btn_ai_quick_replies` di Chat Driver (pertahankan `QuickRepliesBar` standar), teks jarak palsu `'Sekitar Anda'` / `'Lokasi mitra'`, dan seluruh fallback foto `AppAssets.foodNasiGoreng` pada mode live; memiliki GPS real-time 2 prioritas + minta izin 1x (`requestAndGetUserPosition()`) dan 3 kategori kanonis (`Makanan`, `Minuman`, `Cemilan`) + dinamis dari DB; `flutter analyze` = 0 issues dan `flutter test --concurrency=2` = 100% PASS.
5. Stack lokal Podman (`mysql`, `rideon-api`, `payg`, `nginx`) berjalan sehat di port `8088`, seluruh smoke test endpoint & `curl -I` foto `/uploads/...` mengembalikan HTTP 200 OK, dan seluruh checklist `[x]` Fase T1–T5 di `docs/20_revisi.md` tercentang lengkap.

## 3. LARANGAN KERAS & BATASAN (HARD CONSTRAINTS — WAJIB DIPATUHI!)
1. **DILARANG** mengubah, menambah, atau menghapus file apa pun di dalam `apps/page_toko/` dan `apps/driver_app/`.
2. **DILARANG** melakukan deploy, `rsync`, atau SSH ke server produksi OCI (`168.110.209.168`).
3. **DILARANG** menjalankan build APK release (`flutter build apk --release`).
4. **DILARANG** memodifikasi atau menghapus file foto asli di `/home/leon/Pictures/foto/` (hanya baca untuk disalin & dikompresi ke `./uploads/`).
5. **RAM 8GB GUARD:** DILARANG menjalankan `flutter test` bersamaan dengan `podman-compose build` atau men-spawn lebih dari 1 subagent berat secara paralel. Selalu jalankan subagent SECARA BERURUTAN (T1 → T2 → T3 → T4 → T5) dan wajib gunakan `--concurrency=2` untuk `flutter test`.
6. **PODMAN SAFETY:** Lingkungan ini memakai `podman` + `podman-compose`. DILARANG menjalankan `podman-compose down -v` karena akan menghapus volume `wa_session_data`. Reset hanya volume `rideon_mysql_data` sesuai instruksi T5.1.
7. **ZERO HARDCODE & ZERO SKIP GATE:** DILARANG melompat ke fase berikutnya sebelum Verification Gate fase saat ini lulus 100%. Setelah setiap fase lulus, centang `[x]` checklist fase tersebut di `docs/20_revisi.md`.
8. **PATH GO:** Selalu sertakan `export PATH="$PATH:/usr/local/go/bin:$HOME/go/bin:$HOME/.local/go/bin"` pada setiap perintah Go.

## 4. SKILL WAJIB PER TAHAP (BACA `SKILL.md` TERKAIT SEBELUM BEKERJA)
- **Semua Fase (T1–T5):** Gunakan skill `rtk` (`/home/leon/.gemini/config/skills/rtk/SKILL.md`) untuk menjaga output CLI tetap ringkas & hemat token.
- **Fase T2 (Backend Go):** Wajib baca & ikuti `antislop-code` (`/home/leon/.gemini/config/skills/antislop-code/SKILL.md`) agar komentar kode bersih dan bermakna.
- **Fase T3 (Customer App UI & GPS):** Wajib baca & ikuti `dart-run-static-analysis` (`/home/leon/.gemini/config/plugins/flutter/skills/dart-run-static-analysis/SKILL.md`) dan `antislop-code` (`/home/leon/.gemini/config/skills/antislop-code/SKILL.md`).
- **Fase T4 (Widget Tests):** Wajib baca & ikuti `flutter-add-widget-test` (`/home/leon/.gemini/config/plugins/flutter/skills/flutter-add-widget-test/SKILL.md`) dan `dart-run-static-analysis`.
- **Fase T5 (Local Podman Stack & Final Audit):** Wajib baca & ikuti `ponytail-review` (`/home/leon/.gemini/config/skills/ponytail-review/SKILL.md`) untuk mengaudit seluruh `git diff` akhir sebelum melapor selesai.

## 5. ATURAN ORKESTRASI SUBAGENT (SEKUENSIAL T1 → T5)
Jalankan 5 fase secara **berurutan** (boleh mendelegasikan tiap fase ke subagent tipe `self` dengan prompt spesifik yang menyertakan ruang lingkup file eksak dari Bagian 5 `docs/20_revisi.md` + daftar skill & larangan di atas):
1. **Fase T1** (`Task T1 — Assets, Podman & SQL Seeder`): Jalankan T1.1–T1.4 → lulus Verification Gate T1 (0 `assets/images/` di SQL + 0 missing file fisik) → centang `[x]` di `docs/20_revisi.md`.
2. **Fase T2** (`Task T2 — Go Backend Smart Upload Router`): Jalankan T2.1–T2.3 dengan skill `antislop-code` → lulus `go test ./... -v` → centang `[x]` di `docs/20_revisi.md`.
3. **Fase T3** (`Task T3 — Customer App C5 UI & GPS Fixes`): Jalankan T3.1–T3.6 pada tepat 12 file yang diizinkan di `docs/20_revisi.md` dengan skill `dart-run-static-analysis` + `antislop-code` → lulus `flutter analyze` (0 issues) + zero grep teks terlarang → centang `[x]` di `docs/20_revisi.md`.
4. **Fase T4** (`Task T4 — Customer App Tests Update & Verification`): Jalankan T4.1–T4.2 dengan skill `flutter-add-widget-test` + `dart-run-static-analysis` → lulus `flutter analyze && flutter test --concurrency=2` (100% PASS) → centang `[x]` di `docs/20_revisi.md`.
5. **Fase T5** (`Task T5 — Local Podman Stack, Smoke Test & Final Audit`): Jalankan T5.1–T5.3, pastikan seluruh smoke test HTTP 200 (termasuk uji upload nyata via JWT toko lalu hapus file uji coba), jalankan audit akhir sesuai `ponytail-review` (pastikan tidak ada file `page_toko`/`driver_app` yang berubah via `git status`), centang `[x]` di `docs/20_revisi.md`.

## 6. KONDISI BERHENTI (STOP CONDITION)
Setelah T1–T5 seluruhnya lulus 100%:
- Laporkan ringkasan hasil verifikasi tiap gate (T1–T5) secara ringkas.
- Berikan perintah siap pakai `flutter run --dart-define=API_BASE_URL=http://<IP-LAPTOP>:8088` lengkap dengan IP LAN laptop aktual hasil `hostname -I`.
- **STOP** dan tunggu pengujian manual saya di HP fisik. Jangan deploy dan jangan build APK release!
```

---

## B. Prompt Cadangan / Lanjutan Per-Fase (Jika Stream atau Limit Terputus)

### Prompt Lanjutan — Fase T1 (Aset `./uploads/`, `compose.yaml`, `.gitignore`, & SQL Seeder)
```text
Lanjutkan eksekusi Tahap C5 HANYA untuk **Fase T1** sesuai `/home/leon/Documents/Project/RideOn/docs/20_revisi.md` (Bagian 4 & Bagian 5 Fase T1).
- Skill wajib: `rtk` (`/home/leon/.gemini/config/skills/rtk/SKILL.md`).
- Scope file: HANYA `./uploads/`, `compose.yaml`, `.gitignore`, `docker/mysql/init/02_seed_lhokseumawe.sql`, dan update centang `[x]` T1 di `docs/20_revisi.md`.
- Larangan: JANGAN ubah file asli di `/home/leon/Pictures/foto/` (hanya salin & resize maks 1024px dengan Python Pillow ke `./uploads/`), JANGAN sentuh `apps/` atau `services/`, JANGAN nyalakan container dulu.
- Selesai hanya jika Verification Gate T1 (0 `assets/images/` di SQL & 0 missing file di `./uploads/`) lulus 100%, lalu laporkan hasilnya.
```

### Prompt Lanjutan — Fase T2 (Backend Go Smart Upload Router)
```text
Lanjutkan eksekusi Tahap C5 HANYA untuk **Fase T2** sesuai `/home/leon/Documents/Project/RideOn/docs/20_revisi.md` (Bagian 3 & Bagian 5 Fase T2).
- Skill wajib: `rtk` (`/home/leon/.gemini/config/skills/rtk/SKILL.md`) dan `antislop-code` (`/home/leon/.gemini/config/skills/antislop-code/SKILL.md`).
- Scope file: HANYA `services/rideon-api/main.go`, `services/rideon-api/handlers_auth.go`, `services/rideon-api/handlers_test.go`, dan update centang `[x]` T2 di `docs/20_revisi.md`.
- Larangan: JANGAN sentuh `apps/page_toko/`, `apps/driver_app/`, atau deploy OCI. Wajib sertakan `export PATH="$PATH:/usr/local/go/bin:$HOME/go/bin:$HOME/.local/go/bin"`.
- Selesai hanya jika `cd services/rideon-api && go test ./... -v` lulus 100%, lalu laporkan hasilnya.
```

### Prompt Lanjutan — Fase T3 (`customer_app` UI, GPS Real-Time, & Pembersihan Fallback)
```text
Lanjutkan eksekusi Tahap C5 HANYA untuk **Fase T3** sesuai `/home/leon/Documents/Project/RideOn/docs/20_revisi.md` (Bagian 5 Fase T3).
- Skill wajib: `dart-run-static-analysis` (`/home/leon/.gemini/config/plugins/flutter/skills/dart-run-static-analysis/SKILL.md`), `antislop-code` (`/home/leon/.gemini/config/skills/antislop-code/SKILL.md`), dan `rtk`.
- Scope file: HANYA 12 file `apps/customer_app/lib/...` yang tercantum di Fase T3 `docs/20_revisi.md` dan update centang `[x]` T3 di `docs/20_revisi.md`.
- Catatan penting: Pertahankan `FlexFoodCatalog.createAllFoodItems()` agar legacy test tetap aman; hapus HANYA `btn_ai_quick_replies` di `chat_screen.dart` dan PERTAHANKAN `QuickRepliesBar`; bersihkan `onApplyPromo` tak terpakai di `FoodGridView`/`FlexFoodScreen` (JANGAN sentuh `CheckoutView`).
- Larangan: JANGAN sentuh `apps/page_toko/`, `apps/driver_app/`, atau build APK release.
- Selesai hanya jika `cd apps/customer_app && flutter analyze` = 0 issues dan zero grep `Sekitar Anda|Lokasi mitra|Tanya AI Menu|btn_ai_food_recommender|btn_ai_quick_replies` di `lib/`.
```

### Prompt Lanjutan — Fase T4 (Update Widget Test & Verifikasi Flutter)
```text
Lanjutkan eksekusi Tahap C5 HANYA untuk **Fase T4** sesuai `/home/leon/Documents/Project/RideOn/docs/20_revisi.md` (Bagian 5 Fase T4).
- Skill wajib: `flutter-add-widget-test` (`/home/leon/.gemini/config/plugins/flutter/skills/flutter-add-widget-test/SKILL.md`), `dart-run-static-analysis`, dan `rtk`.
- Scope file: HANYA `apps/customer_app/test/` dan update centang `[x]` T4 di `docs/20_revisi.md`.
- Larangan: RAM 8GB Guard — wajib jalankan `flutter test --concurrency=2` (jangan jalankan bersamaan dengan Podman build). JANGAN sentuh `apps/page_toko/` atau `apps/driver_app/`.
- Selesai hanya jika `cd apps/customer_app && flutter analyze && flutter test --concurrency=2` lulus 100%, lalu laporkan jumlah test yang PASS.
```

### Prompt Lanjutan — Fase T5 (Local Podman Stack, Smoke Test HTTP, & Audit Akhir)
```text
Lanjutkan eksekusi Tahap C5 HANYA untuk **Fase T5** sesuai `/home/leon/Documents/Project/RideOn/docs/20_revisi.md` (Bagian 5 Fase T5).
- Skill wajib: `ponytail-review` (`/home/leon/.gemini/config/skills/ponytail-review/SKILL.md`) dan `rtk`.
- Larangan: DILARANG menjalankan `podman-compose down -v` (hanya reset `rideon_mysql_data` sesuai T5.1 agar `wa_session_data` aman). DILARANG deploy OCI atau build APK release.
- Verifikasi wajib: Jalankan seluruh smoke test T5.2 (`health`, 8 `stores`, 15 `menus`, 3 `promotions`, 3 `tourism`, login akun toko `bankucity@gmail.com` & `warkopsanger@gmail.com` pass `123456`, `curl -I` semua kategori foto `/uploads/...` = HTTP 200, uji upload JWT toko + hapus file tes), jalankan audit `ponytail-review` atas `git status`/`git diff` (pastikan 0 perubahan di `apps/page_toko/` & `apps/driver_app/`), centang `[x]` T5 di `docs/20_revisi.md`.
- Akhiri dengan perintah `flutter run --dart-define=API_BASE_URL=http://<IP-LAPTOP>:8088` menggunakan IP LAN laptop aktual, lalu STOP untuk menunggu pengujian manual saya di HP.
```

