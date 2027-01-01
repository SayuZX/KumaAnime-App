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

Masukkan email, buat kata sandi, lalu verifikasi email lewat kode atau tautan. Lanjutkan di perangkat asal untuk memilih username dan nama tampilan. Nova memakai UID tamu yang sama. Perangkat menyimpan alamat, waktu kirim ulang, tujuan dan kunci acak di penyimpanan aman. Server menyimpan kata sandi terenkripsi hingga satu jam dan hanya mengembalikannya ke sesi asal setelah verifikasi. Kode dan kata sandi tidak disimpan sebagai teks biasa. Bila konfirmasi terputus sesudah penautan, lanjutkan tanpa membuat akun kedua.

Untuk mengaktifkan NChat, baca Kebijakan Pesan melalui tautan di layar sambutan dan centang persetujuan sekali. Profil Nova yang sudah lengkap langsung membuka inbox. Pengaturan privasi yang sudah ada dipertahankan; pilihan yang belum diatur memakai bawaan privat. Pemulihan Drive dan pengaturan izin tersedia di Settings.

Firebase Authentication tetap mengelola identitas. Gateway Nova membuat dan memverifikasi tantangan; pilih satu pengirim sesuai infrastruktur. Pasang modul produksi `server/registration*.cjs`, `server/transactional-email.cjs`, modul pengirim, akses profil dan aturan privasi bersama gateway. Pasang dependensi kandidat rilis dengan `npm --prefix server ci --omit=dev --ignore-scripts`.

### Lighthouse: pengirim domain Nova

Untuk OTP, tautan reset, bantuan masuk Google, dan pemberitahuan keamanan, gunakan `NOVA_MAIL_PROVIDER=resend` dengan `LoadCredential=resend-mail.json:/etc/nova-nchat/resend-mail.json` dan `LoadCredential=registration.json:/etc/nova-nchat/registration.json`. Simpan kunci khusus pengiriman pada kolom `key` dalam berkas JSON milik root dengan izin `0600`. Pertahankan rahasia registrasi yang sudah ada. Verifikasi `mail.nova.axiomcreative.xyz` di Resend, matikan pelacakan klik dan pembukaan, lalu periksa satu pengiriman ke penerima yang diizinkan sebelum aktivasi. Kunci khusus pengiriman tidak memiliki izin membaca daftar domain.

Pengirim selalu `Nova <noreply@mail.nova.axiomcreative.xyz>`. Jangan menambahkan alamat pribadi sebagai `Reply-To`. Kegagalan atau kuota habis tidak memindahkan pengiriman ke akun Google. Pada paket gratis, kuota Resend berlaku per tim: 100 email per hari dan 3.000 per bulan.

### Google Apps Script pada instalasi dengan akun organisasi khusus

Gunakan `NOVA_MAIL_PROVIDER=apps-script` dan HTTPS keluar. Alamat pengirim adalah akun Google pemilik deployment, dengan nama tampilan Nova. Penerima tidak harus terdaftar di Cloudflare. [Kuota MailApp](https://developers.google.com/apps-script/guides/services/quotas) berlaku untuk seluruh pengiriman akun, termasuk kirim ulang OTP, pemulihan dan pemberitahuan keamanan. Bila kuota habis, jalur registrasi tidak siap sampai Google memulihkannya. Jangan alihkan otomatis ke penyedia lain.

1. Tambahkan `tools/nova_mail.gs` ke proyek Apps Script yang dipilih. Di awal `doPost(event)` yang sudah ada, sebelum dispatcher lama, tambahkan `if (event && event.parameter && event.parameter.nova_mail === 'v1') return novaMail_(event);`. Pertahankan file dan rute lain. Tambahkan cakupan `https://www.googleapis.com/auth/script.send_mail` ke `oauthScopes` tanpa menghapus izin yang sudah dipakai. Jalankan `novaMailQuota` dari editor sebagai pemilik proyek untuk mengotorisasi pengiriman tanpa mengirim email.
2. Buat kunci acak khusus 32 byte, dalam format 64 karakter heksadesimal huruf kecil. Pasang sebagai properti skrip `NOVA_MAIL_HMAC_V1`. Buat deployment web baru yang dijalankan sebagai pemilik dan menerima permintaan HTTPS tanpa login interaktif. Hanya permintaan bertanda tangan yang diterima oleh rute mail. Jangan mengubah versi deployment layanan lain.
3. Simpan ID deployment (bukan ID proyek atau URL) dan kunci yang sama dalam `/etc/nova-nchat/apps-script-mail.json` dengan field `deployment` dan `key`. Izin `root:root 0600`. Pasang `server/apps-script-mail.cjs` dan `LoadCredential=apps-script-mail.json:/etc/nova-nchat/apps-script-mail.json` di layanan. Pertahankan `LoadCredential=registration.json:/etc/nova-nchat/registration.json` agar rahasia verifikasi tidak berubah. Jangan memasukkan kunci ke kode, aplikasi, log, atau argumen proses.
4. Periksa `GET /nova-api/nchat/v2/registration` untuk `ready: true, protocol: 1`. Pemeriksaan hanya membaca kuota, dengan cache satu menit. Konfirmasi pengiriman lewat kotak masuk uji yang disetujui. Respons Google yang tidak pasti tidak memicu pengiriman ulang.

### Server dengan TCP 25 keluar

Mode `direct` menyerahkan pesan bertanda tangan DKIM langsung ke MX penerima dengan STARTTLS wajib. Tidak ada port masuk baru.

Untuk instalasi baru, jalankan `node tool/updates/configure-registration.cjs init /etc/nova-nchat/registration.json mail.nova.axiomcreative.xyz "$NOVA_PUBLIC_IPV4"` sebagai root di VPS. Perintah membuat identitas baru dengan izin `0600` dan tidak menimpa file lama. Untuk melihat kembali hanya record DNS publik, gunakan `node tool/updates/configure-registration.cjs dns /etc/nova-nchat/registration.json`. Jangan menyalin file identitas ke aplikasi, repositori atau log.

Publikasikan record A (DNS only, tanpa proxy), SPF, DKIM dan DMARC yang dihasilkan pada zona `axiomcreative.xyz`. Jangan mengganti MX domain utama. Minta penyedia IP mengatur PTR ke hostname yang sama dan pastikan layanan mengizinkan koneksi langsung TCP 25 keluar. Unit `nova-nchat.service` memuat identitas melalui `LoadCredential` dan `NOVA_REGISTRATION_DIRECT=1`. Pertahankan file identitas saat memperbarui server.

Kode enam digit berlaku lima menit, maksimal lima percobaan. Pengiriman ulang minimal satu menit, dengan batas tambahan per UID, alamat email dan jaringan. Bukti terikat UID dan alamat email selama 15 menit. Server memeriksa pemilik alamat sebelum mengarahkan pengguna ke akun yang sudah ada. Setelah tautan berhasil, kegagalan sinkronisasi bisa dicoba lagi tanpa membuat akun baru. Pemulihan Drive dan izin perangkat tetap opsional.

`GET /nova-api/nchat/v2/registration` harus mengembalikan HTTP 200 dengan `ready: true` dan `protocol: 1`. HTTP 404 berarti rute belum tersedia. HTTP 503 berarti identitas, DNS atau rute pengiriman belum siap. Pemeriksaan alamat, PTR, SPF, DKIM serta negosiasi TLS tidak mengirim pesan. Hasil gagal diperiksa ulang pada permintaan setelah satu menit, hasil berhasil setelah 15 menit. Gateway tidak menerbitkan tantangan bila jalur tidak siap. Kesiapan bukan bukti email masuk. Konfirmasikan penerimaan di kotak masuk yang diizinkan sebelum publikasi.

### Lighthouse: uji privat lewat Cloudflare Free

Pada Lighthouse yang membatasi TCP 25 keluar, pilih `NOVA_MAIL_PROVIDER=cloudflare`. Hanya koneksi HTTPS keluar ke `api.cloudflare.com:443` yang diperlukan. Jangan membuka port masuk. Mode ini tidak beralih ke SMTP atau mengubah langganan. **Registrasi umum tetap dinonaktifkan**: Workers Free hanya mengizinkan [alamat tujuan terverifikasi](https://developers.cloudflare.com/email-service/configuration/destination-addresses/).

1. Aktifkan `mail.nova.axiomcreative.xyz` di [Email Sending](https://dash.cloudflare.com/?to=/:account/email-service/sending). Gunakan DNS pengiriman yang dibuat Cloudflare, bukan perubahan MX domain utama. Matikan **Email preview** agar isi OTP dan tautan tidak tersimpan di pratinjau log. Verifikasi alamat uji di **Email Routing → Destination Addresses**.
2. Di Terminal VPS, sebagai root dari direktori rilis, jalankan `node tool/updates/configure-cloudflare-mail.cjs init /etc/nova-nchat/cloudflare-mail.json`. Siapkan Account ID, Zone ID, alamat uji, dan token terbatas `Email Sending Write`. Perintah hanya memakai GET untuk memeriksa mode penerima, domain dan DNS. Tidak ada email uji yang dikirim. Data disimpan hanya jika semua pemeriksaan lolos. Gunakan `check` sebagai pengganti `init` untuk file yang sudah ada.
3. Pertahankan `registration.json` untuk rahasia verifikasi. Tambahkan `Environment=NOVA_MAIL_PROVIDER=cloudflare` dan `LoadCredential=cloudflare-mail.json:/etc/nova-nchat/cloudflare-mail.json` di bagian `[Service]` drop-in `nova-nchat.service`. Muat ulang systemd lalu mulai ulang gateway. Jangan masukkan token ke aplikasi, perintah shell atau Git.
4. Hanya alamat uji tersebut yang dapat meminta OTP; Cloudflare tetap memeriksa verifikasi penerima. GET publik tetap `503` agar uji alamat tunggal tidak meloloskan gerbang rilis umum. Status `queued` berarti diterima untuk diantrekan, bukan bukti masuk inbox.

### Masuk dan pemulihan akun Nova

Aktifkan Google di Firebase Authentication dan daftarkan aplikasi Android beserta SHA-1 setiap sertifikat distribusi. `google-services.json` harus berisi klien Web (`client_type: 3`). Isi `NOVA_GOOGLE_CLIENT_ID` pada `/etc/nova-nchat/auth` dengan ID klien Web yang sama, bukan client secret. Android membaca konfigurasi Google Services; `--dart-define=NOVA_GOOGLE_CLIENT_ID=…` dapat memilih klien server secara eksplisit. Di iOS, sediakan `GoogleService-Info.plist`, `NOVA_DRIVE_CLIENT_ID` dan `NOVA_DRIVE_REVERSED_CLIENT_ID` dari klien iOS, serta `NOVA_GOOGLE_CLIENT_ID` dari klien Web. Izin pencadangan Drive terpisah dari login.

Jika email sudah dipakai, masuk dengan kata sandi Nova lalu buka **Keamanan → Tautkan akun Google**. Pilih akun dengan alamat yang sama dan konfirmasi identitas. Untuk memutuskan Google, akun harus punya kata sandi Nova. Penambahan kata sandi pertama memerlukan autentikasi ulang dengan Google. Penggantian atau reset kata sandi Nova dan pemutusan Google mengakhiri sesi di semua perangkat. Pemulihan akun Google tetap dilakukan melalui Google.

Tautan dan OTP verifikasi berlaku sekali untuk tantangan yang sama. Membuka halaman saja tidak memverifikasi email. Lanjutkan pendaftaran di perangkat asal sesudah konfirmasi. Tautan reset terbaru berlaku 15 menit. Jangan aktifkan pelacakan atau penulisan ulang tautan pada penyedia email. Untuk relay resmi, setel `NOVA_MAIL_PROVIDER=smtp`, `NOVA_REGISTRATION_SECRET` minimal 32 byte, `NOVA_REGISTRATION_FROM` dengan pengirim terverifikasi serta `NOVA_SMTP_HOST`, `NOVA_SMTP_PORT` (465 atau 587), `NOVA_SMTP_USER`, `NOVA_SMTP_PASSWORD` hanya di server. Untuk Resend gunakan `NOVA_MAIL_PROVIDER=resend` dan `NOVA_REGISTRATION_MAIL_KEY` sebagai pengganti konfigurasi SMTP.

Pasang gateway, modul autentikasi, konfigurasi Nginx dan situs dari rilis yang sama. Saat membangun situs, masukkan `NOVA_ANDROID_CERT_SHA256` dari sertifikat APK distribusi, `NOVA_APPLE_TEAM_ID` dan `NOVA_IOS_BUNDLE_ID` dari identitas penandatangan iOS. Aktifkan Associated Domains untuk `applinks:nova.axiomcreative.xyz`. Periksa respons JSON tanpa pengalihan di `/.well-known/assetlinks.json` dan `/.well-known/apple-app-site-association`. Platform tanpa identitas penandatangan tetap menggunakan halaman web `/verify-email` dan `/reset-password`.

## Audit pemutaran: OpenTune dan Nova

| Komponen yang diperiksa | OpenTune | Nova sebelum perubahan | Keputusan Nova |
| --- | --- | --- | --- |
| [StreamResolver](https://github.com/justshivv/Opentune/blob/main/core/src/main/java/com/opentune/data/innertube/StreamResolver.kt) | Resolusi audio dan video terpisah, permintaan bersamaan digabung, alamat bisa kedaluwarsa. | ID YouTube diteruskan ke aplikasi YouTube Music. | Pisahkan katalog dari sumber yang boleh diputar. Gunakan izin dokumen Android dan tautan audio HTTPS milik pengguna. Jangan mengekstrak media YouTube. |
| [PlaybackService](https://github.com/justshivv/Opentune/blob/main/core/src/main/java/com/opentune/playback/PlaybackService.kt) dan [manifest](https://github.com/justshivv/Opentune/blob/main/app/src/main/AndroidManifest.xml) | ExoPlayer dan sesi media hidup di luar layar, dengan layanan `mediaPlayback` dan penerima tombol media. | Layanan `audio_service` sudah ada tetapi hanya meneruskan status dari aplikasi lain. | Gunakan satu pemutar Media3 untuk audio yang diizinkan, terpisah dari pemutar film. Satu `AudioHandler` mengelola antrean, notifikasi dan kontrol sistem. |
| [PlayerConnection](https://github.com/justshivv/Opentune/blob/main/core/src/main/java/com/opentune/playback/PlayerConnection.kt) | `MediaController` menerbitkan lagu, antrean, status dan posisi. | Pengendali Nova menyimpan antrean dan posisi di Hive, tetapi tidak mendaftarkan pemulihan fokus musik. | Pertahankan Provider dan notifikasi posisi terpisah. Lanjutkan hanya permintaan yang benar-benar sedang bermain sebelum interupsi dan belum dibatalkan. |
| [AudioCache](https://github.com/justshivv/Opentune/blob/main/core/src/main/java/com/opentune/playback/AudioCache.kt) | `SimpleCache` dibatasi LRU dan memakai identitas stabil, bukan alamat sementara. | Cache metadata Nova dibatasi jumlah entri dan umur. | Simpan referensi sumber dan posisi, bukan salinan audio atau URL hasil pengalihan. Jangan menyimpan audio YouTube. |
| [PlayerScreen](https://github.com/justshivv/Opentune/blob/main/app/src/main/java/com/opentune/ui/player/PlayerScreen.kt) | Warna dari sampul, panel antrean dan lirik, dengan video opsional. | Nova sudah memiliki sampul dan lirik, tetapi sumber selain YouTube ditandai tidak tersedia. | Tampilan musik hanya berisi sampul dan kontrol audio. Video tetap di luar layar musik. |

[Dokumentasi Android](https://developer.android.com/media/media3/session/background-playback) memisahkan masa hidup sesi dari Activity. [Kebijakan YouTube API](https://developers.google.com/youtube/terms/developer-policies) melarang pemisahan komponen audio/video dan pemutar latar tersembunyi. Ketersediaan metadata bukan izin streaming. Perintah ke layanan resmi tunduk pada kemampuan aplikasi dan akun pengguna, tanpa penggantian lagu berdasarkan kemiripan judul.

## Katalog, koleksi dan pemutaran

- [videos.list](https://developers.google.com/youtube/v3/docs/videos/list) memasok metadata regional Indonesia. Urutan “Pilihan Nova” menyaring kategori, wilayah, kelayakan sematan, duplikat, judul, kanal, label deskripsi, durasi dan preferensi lokal. Ini bukan tangga lagu resmi atau ukuran pertumbuhan jumlah pemutaran. Pencarian manual tidak memakai filter editorial.
- Koleksi lama tidak dibuang dan tidak dicocokkan secara spekulatif. Lagu tanpa identitas YouTube yang jelas ditampilkan sebagai tidak tersedia sampai pengguna mengonfirmasi pengganti. Kegagalan discovery tidak menutup akses ke pustaka lokal.
- [Playlist akun](https://developers.google.com/youtube/v3/docs/playlists/list) membutuhkan persetujuan `youtube.readonly` tersendiri. Sesi baca tidak menyimpan token atau playlist pribadi di cache publik dan tidak mengubah akun Drive. Cache metadata publik dibatasi masa berlaku; Nova tidak menyimpan file audio atau video dari YouTube.
- Di Android, pustaka Musik menerima berkas yang dipilih melalui pemilih dokumen dan tautan audio HTTPS permanen tanpa kredensial, parameter atau fragmen. Gunakan tautan langsung berakhiran `.mp3`, `.m4a`, `.flac`, `.wav`, `.ogg`, `.oga`, `.opus`, `.aac` atau `.webm`. Server harus mengirim tipe audio. Isi video dan playlist streaming tidak diterima. Jika alamat pengalihan kedaluwarsa, Nova membuka ulang tautan sumber; jika alamat aslinya mati, tambahkan tautan baru. Berkas lokal tidak diunggah. Pencarian lirik mengirim judul dan artis ke LRCLIB hanya saat diminta untuk lagu pustaka.
- Untuk katalog YouTube, ketuk **Putar** untuk meminta pemutaran dari aplikasi resmi YouTube Music. Nova menampilkan sampul tanpa pemutar video dan tidak mengekstrak audio. Kontrol bergantung pada [sesi resmi YouTube Music](https://developer.android.com/media/legacy/audio/mediabrowser), akun, dan lagu.
- Jika pemutaran tidak tersedia, ketuk **Buka YouTube Music** untuk membuka lagu itu di aplikasi YouTube Music atau di music.youtube.com. Nova tidak membuka tautan secara otomatis dan tidak beralih ke sumber lain. **Tonton di YouTube** tetap tersedia terpisah di menu lagu. Membuka tautan tidak dihitung sebagai mendengarkan. Nova mencatat pemutaran hanya setelah YouTube Music mengonfirmasi lagu dan statusnya.
- Rekomendasi memperhitungkan frekuensi dengar artis secara logaritmik, favorit, lagu yang diselesaikan, dan lagu yang dilewati sebelum 30 detik. Akses cepat menimbang pemutaran mulai 10 detik dengan waktu paruh 21 hari. Pilihan ini disimpan di perangkat. Menghapus riwayat juga menghapus bobot yang dipelajari.

## Gerbang rilis

Workflow `nova-product-regression.yml` menjalankan tes Flutter, gateway HTTP/SQLite, Firebase Auth Emulator, tes konfigurasi dan perangkat Android. Checkout parsial memerlukan baseline privat terverifikasi yang mencakup fork Better Player, artefak sumber platform, aset berizin dan sumber `functions` beserta lockfile. Lingkungan `nova-regression` memerlukan `GOOGLE_SERVICES_JSON`, `NOVA_DEBUG_KEYSTORE_BASE64` khusus QA dan kunci YouTube development dengan pembatasan aplikasi. Jangan menggunakan keystore produksi untuk QA.

`build-and-release.yml` memeriksa payload setiap APK/AAB serta satu permintaan metadata per identitas unik. Gunakan `node tool/updates/music.cjs smoke android release <apk>` dengan Android build-tools di PATH untuk memeriksa hasil build lokal. Perintah ini tidak mengunduh atau memainkan lagu. Jika signer ditolak atau konfigurasi hilang, hentikan distribusi dan perbaiki masukan build. Uji terpisah tetap diperlukan untuk pemutaran konten yang diizinkan, OAuth perangkat nyata, kuota Google Cloud serta platform distribusi lain.
