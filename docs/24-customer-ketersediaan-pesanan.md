# Customer App: status pesanan sebelum mengisi formulir

Tahap pertama setelah integrasi `1aea6dd`: Beranda, pemilih lokasi FlexRide, katalog/detail restoran FlexFood, dan formulir FlexSend menampilkan ketersediaan pesanan baru. Customer masih bisa melihat katalog, menyusun pilihan, serta membuka dan memperbarui pesanan lama di Aktivitas. Pemberitahuan ini tidak memberi hak memesan dan tidak menjanjikan driver, stok, atau tarif. Estimasi dan pembuatan pesanan tetap memvalidasi prasyarat masing-masing di API.

## Kontrak

`GET /v1/orders/capabilities` tidak memerlukan akun dan tidak mengubah data. API mengirim `Cache-Control: no-store` dan JSON berisi `checkout_contract: 1`, `environment`, dan `payment_methods`. Nilai `payment_methods` memuat empat kunci: `RIDE_MOTOR`, `RIDE_MOBIL`, `FLEX_FOOD`, `FLEX_SEND`; nilai tiap kunci merupakan daftar metode, atau `[]` jika tidak tersedia. API memakai pemeriksaan wallet platform QA yang sama dengan jalur checkout dan memeriksa akses ke simulator QRIS sekali. Jika simulator QRIS tidak siap, Ride dan Send tetap dapat menampilkan tunai bila wallet siap; Food tidak menawarkan tunai.

Klien memakai endpoint ini hanya pada debug QA melalui origin loopback yang sesuai. Flutter tidak mengirim token, alamat atau ID pesanan. Respons salah lingkungan, salah versi, berubah bentuk, atau gagal akan menampilkan pesan dan opsi cek ulang. Di build lain, aplikasi menjelaskan bahwa pesanan baru belum dibuka, tanpa memanggil endpoint. Tidak ada perubahan skema, kebijakan komersial, atau provider eksternal.

## Bukti lokal

- Flutter analyze bersih. Suite penuh QA: 397 lulus, 2 skip khusus default. Suite penuh default: 309 lulus, 90 skip khusus QA. Setelah menambah assertion pemberitahuan pada tes pemulihan, 20 tes default terarah lulus, 12 skip. Tes pemulihan membedakan status pesanan baru dari pembacaan dan pembatalan pesanan yang sama di Aktivitas.
- `TestOrderCapabilitiesMySQL` lulus pada MariaDB sementara tanpa jaringan dengan PayG tiruan, termasuk wallet hilang/ganda dan kontrak atau lingkungan gateway yang salah. `TestStage3CrossProcess` lulus 10,30 detik di MySQL 8 baru tanpa jaringan dan seed. API/PayG aktual membuktikan tunai Ride/Send tetap tersedia ketika PayG berhenti, QRIS hilang lalu pulih. Siklus tiga layanan, pelunasan sintetis, pergantian instrumen dan replay refund juga lulus. Tidak menyentuh database lama.
- Gradle `assembleDebug --offline -Psplit-per-abi=true -Ptarget-platform=android-x64` lulus setelah memakai cache terpisah. APK `com.rideon.customer.qa` versi `1.0.1` (`4002`), x86_64, sertifikat Android Debug, SHA-256 `80adb859d78f4582aace3e3f4ac236104e0ff939cd4ba93e5dc25df668ab6d18`. Cleartext hanya untuk `127.0.0.1`, Firebase auto-init mati dan tidak ada `RECORD_AUDIO`. Instalasi stream pertama timeout; transfer APK terpisah dan `pm install --user 10` lulus. APK tidak terpasang untuk user Owner.
- Waydroid 13, profil RideOn user 10: login sintetis, Beranda menyatakan FlexFood belum tersedia saat PayG mati, katalog dapat dibuka dan pencarian terlihat, cek ulang menampilkan QRIS simulasi saat PayG pulih. Relay hanya loopback dan hanya menerima satu jenis penulisan, login sintetis. Tidak ada order dari perangkat, pengiriman data ke provider, atau transaksi uang. Setelah uji, perangkat kembali ke Owner, port reverse `18088` dilepas, dan proses API/PayG uji berhenti.

## Pemulihan QRIS setelah checkout

Tes widget di `apps/customer_app/test/c05_food_test.dart` membuat pesanan FlexFood, memutus respons setelah server tiruan menyimpan tagihan, lalu mereset memori klien dan memulihkan sesi dari penyimpanan lokal. Aktivitas membuka pesanan dan referensi semula tanpa `POST` tambahan. Dua pembacaan paralel atas tagihan yang sama tidak lagi saling menggagalkan. Jika konfirmasi masuk di sela pembacaan status, aplikasi mengambil detail pesanan sekali lagi sebelum melanjutkan ke pelacakan. Respons pembayaran saja tidak menetapkan pesanan lunas.

## Tahap berikutnya

Ulangi alur ini setelah force-stop APK di Waydroid dengan satu pesanan sintetis, lalu verifikasi di perangkat fisik. Setelah itu, cek katalog, galeri, dan perubahan stok lintas Customer/Toko/Laravel. Regresi seed Go masih perlu fixture katalog terpisah dan sinkronisasi dengan tim; jangan mengimpor ulang seed. Tidak mengubah kebijakan produksi atau menjalankan deployment.
