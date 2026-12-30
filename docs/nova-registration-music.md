# Nova 5.0 — registrasi NChat dan Music

## Mengapa Music bisa hilang sesudah pembaruan

APK baru mengganti snapshot Flutter. Kunci yang terbawa dalam satu APK tidak otomatis tersedia di APK berikutnya. Build lokal membaca `YOUTUBE_API_KEY` dari `.env.json`, tetapi jalur produksi, pembuat aset dan workflow rilis sebelumnya tidak memakai masukan yang sama. Bahkan ketika Gradle menemukan kunci, konfigurasi task yang dipasang sebelum registrasi varian bisa ditimpa oleh Flutter. Gejalanya: APK berhasil dibuat, tetapi `kernel_blob.bin` tidak memuat konfigurasi klien.

Ini berbeda dari penolakan HTTP 403. Kunci yang tidak terpasang menghentikan permintaan sebelum dikirim. Penolakan Google perlu dibedakan melalui `reason`: identitas paket/sertifikat tidak cocok, API belum diaktifkan, kredensial kedaluwarsa, pembatasan layanan, atau kuota habis. Tanpa respons asli dari versi yang gagal, penyebab spesifik penolakan lama tidak bisa dipastikan. Tidak perlu membuka pembatasan kunci atau mengganti penyedia musik.

`tool/updates/music.cjs` memilih kunci klien terbatas untuk satu platform dan satu lingkungan. Android memasangnya pada task milik varian sesudah Flutter mendaftarkan task tersebut. Katalog tidak bergantung pada konfigurasi Firebase atau penyedia cadangan. Layanan lain tidak boleh memasok kunci untuk YouTube. Setelah instalasi, permintaan Android memakai nama paket dan SHA-1 signer APK yang benar-benar terpasang. iOS memakai bundle identifier. Jangan menyertakan `.env.json` penuh sebagai `--dart-define-from-file`.

| Mode | Lingkungan | Nama variabel Android |
| --- | --- | --- |
| debug, profile | development | `YOUTUBE_ANDROID_API_KEY_DEVELOPMENT` |
| internal, nightly, beta | staging | `YOUTUBE_ANDROID_API_KEY_STAGING` |
| stable | production | `YOUTUBE_ANDROID_API_KEY_PRODUCTION` |

Gunakan `IOS` atau `WINDOWS` sebagai pengganti `ANDROID` untuk klien terkait. Urutan sumber: environment build, `.env.<lingkungan>.json`, `.env.json`, lalu `assets/config/keys.json` lama. Dalam tiap sumber, nama berkualifikasi lingkungan menang atas nama platform. `YOUTUBE_API_KEY` tanpa platform hanya untuk kompatibilitas Android. Pisahkan kredensial QA dan produksi. Jangan memasukkan rahasia server atau OAuth client secret dalam aplikasi.

Aktifkan [YouTube Data API v3](https://developers.google.com/youtube/v3/getting-started) dan batasi kunci berdasarkan [aplikasi dan layanan](https://cloud.google.com/docs/authentication/api-keys). Daftarkan sertifikat debug QA, rilis dan Play App Signing yang tepat. `NOVA_PLAY_CERT_SHA1` adalah sertifikat distribusi Play, bukan sertifikat upload. Uji APK dari Play juga: memeriksa AAB saja tidak membuktikan sertifikat APK yang dikirim Play.

## Registrasi dan pemulihan

Username otomatis tidak membuktikan bahwa seseorang sudah menyelesaikan profil atau menyetujui kebijakan. Pengguna Nova yang sudah masuk memakai UID yang sama. Akun lama dengan username dan versi persetujuan yang sah tidak diminta mengulang onboarding. Registrasi baru menautkan email ke UID tamu, bukan membuat identitas kedua. Status privat `nchatSetup` memungkinkan pemulihan dari langkah terakhir. Hanya alamat dan batas waktu pengiriman ulang yang disimpan di penyimpanan aman perangkat; kode, bukti dan kata sandi tidak masuk draft.

Pasang gateway `server/nchat.cjs` beserta `server/registration.cjs`, perubahan akses profil dan aturan privasi sebelum mendistribusikan klien. Sediakan `/etc/nova-nchat/registration` lewat pengelola rahasia server, khusus root: `NOVA_REGISTRATION_SECRET` (minimal 32 byte acak), `NOVA_REGISTRATION_MAIL_KEY` (kunci kirim Resend), dan `NOVA_REGISTRATION_FROM` (alamat pengirim pada domain terverifikasi). Jangan menyimpan nilai tersebut di repositori atau log.

Kode enam digit berlaku lima menit, maksimal lima percobaan. Pengiriman ulang minimal satu menit, dengan batas tambahan per UID, alamat email dan jaringan. Bukti terikat UID dan alamat email selama 15 menit. Server memeriksa pemilik alamat sebelum mengarahkan pengguna ke akun yang sudah ada. Setelah tautan berhasil, kegagalan sinkronisasi bisa dicoba lagi tanpa membuat akun baru. Pemulihan Drive dan izin perangkat tetap opsional.

`GET /nova-api/nchat/v2/registration` harus mengembalikan HTTP 200 dengan `ready: true` dan `protocol: 1`. HTTP 404 berarti rute belum tersedia, 503 berarti konfigurasi belum lengkap. Kesiapan ini bukan bukti bahwa email diterima. Lakukan uji kotak masuk yang diizinkan dan verifikasi login ulang sebelum mengaktifkan produksi.

## Katalog, koleksi dan pemutaran

- [videos.list](https://developers.google.com/youtube/v3/docs/videos/list) memasok metadata regional Indonesia. Urutan “Pilihan Nova” menyaring kategori, wilayah, kelayakan sematan, duplikat, judul, kanal, label deskripsi, durasi dan preferensi lokal. Ini bukan tangga lagu resmi atau ukuran pertumbuhan jumlah pemutaran. Pencarian manual tidak memakai filter editorial.
- Koleksi lama tidak dibuang dan tidak dicocokkan secara spekulatif. Lagu tanpa identitas YouTube yang jelas ditampilkan sebagai tidak tersedia sampai pengguna mengonfirmasi pengganti. Kegagalan discovery tidak menutup akses ke pustaka lokal.
- [Playlist akun](https://developers.google.com/youtube/v3/docs/playlists/list) membutuhkan persetujuan `youtube.readonly` tersendiri. Sesi baca tidak menyimpan token atau playlist pribadi di cache publik dan tidak mengubah akun Drive. Cache metadata publik dibatasi masa berlaku; file audio dan video tidak disimpan.
- Hanya [IFrame Player resmi](https://developers.google.com/youtube/iframe_api_reference) yang terlihat di latar depan dapat memutar konten. Tidak ada ekstraksi audio, player tersembunyi, PiP paksa, atau layanan audio kedua. Pemilik antrean dan pemutaran tunggal menolak callback dari permintaan lama.

## Gerbang rilis

Workflow `nova-product-regression.yml` menjalankan tes Flutter, gateway HTTP/SQLite, Firebase Auth Emulator, tes konfigurasi dan perangkat Android. Checkout parsial memerlukan baseline privat terverifikasi yang mencakup fork Better Player, artefak sumber platform, aset berizin dan sumber `functions` beserta lockfile. Lingkungan `nova-regression` memerlukan `GOOGLE_SERVICES_JSON`, `NOVA_DEBUG_KEYSTORE_BASE64` khusus QA dan kunci YouTube development dengan pembatasan aplikasi. Jangan menggunakan keystore produksi untuk QA.

`build-and-release.yml` memeriksa payload setiap APK/AAB serta satu permintaan metadata per identitas unik. Gunakan `node tool/updates/music.cjs smoke android release <apk>` dengan Android build-tools di PATH untuk memeriksa hasil build lokal. Perintah ini tidak mengunduh atau memainkan lagu. Jika signer ditolak atau konfigurasi hilang, hentikan distribusi dan perbaiki masukan build. Uji terpisah tetap diperlukan untuk pemutaran konten yang diizinkan, OAuth perangkat nyata, kuota Google Cloud serta platform distribusi lain.
