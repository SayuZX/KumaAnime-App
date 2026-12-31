# Nova Badges

## Koleksi dan profil

Buka **Edit Profil → Koleksi lencana**. Ketuk lencana untuk melihat syarat, progres, tanggal perolehan, atau acara terkait. Pilih **Sematkan di profil**, seret untuk mengurutkan, lalu simpan. Maksimal lima lencana aktif. Untuk mengganti saat penuh, lepas satu sematan terlebih dulu. Lencana profil berbeda dari etalase pencapaian lama; pengaturan privasi dan blokir tetap berlaku.

Vol. 01 memuat 54 lencana. **Kitsune** adalah hadiah lima film sesuai nama di katalog asli, bukan gambar tambahan bernama Movie Ticket. Vol. 02 memuat 12 pencapaian dan 10 pangkat. Diamond dan Legend dari koleksi pencapaian bukan pangkat Nova Diamond dan Nova Legend. Koleksi menggunakan 76 WebP transparan berukuran 96 × 96 dan dua katalog dwibahasa.

Tab **Pangkat** menampilkan kartu level, XP, pangkat musim, streak, dan progres menuju pangkat berikutnya. Pilihan sepanjang waktu atau musim mengubah tangga dan riwayat yang ditampilkan. XP pengguna lama tetap berlaku. Hadiah kosmetik tidak mengubah XP atau posisi di papan peringkat. Badge Premium biasa mengikuti masa aktif langganan. Grant kosmetik permanen tidak membuka ikon Premium, akses moderator, atau hak berlangganan.

## Lencana hari nasional

Buka **Profil → Koleksi lencana → Lencana acara** untuk melihat progres, acara mendatang dan riwayat. Ketuk desain untuk melihat tanggal-tanggalnya. Masuk dan buka Nova pada hari acara dengan koneksi internet. Server memberi semua desain yang tersedia hari itu tanpa klaim manual atau XP. Dari 144 peringatan pada 126 tanggal tahun 2027, ada 112 desain unik. Perolehan pertama tetap tersimpan, termasuk jika ilustrasi yang sama dipakai lagi. Lencana acara memakai lima slot sematan yang sama. Pengunjung hanya melihat koleksi yang diizinkan oleh privasi aktivitas, pencapaian, etalase, dan blokir.

Pergantian hari mengikuti pukul 00.00 WIB secara bawaan. Lencana di Beranda dan Jelajah berganti setiap 10 detik jika ada beberapa peringatan. Mode kurangi gerakan menampilkan peringatan utama. **Lencana hari nasional** dan **Nova 2027** di pengaturan tampilan adalah dua pilihan terpisah. Logo lebar Nova 2027 hanya tampil pada jadwal kampanye Beranda jika tidak ada lencana harian yang sedang ditampilkan. Logo ini bukan hadiah. Menonaktifkan gambar tidak membatalkan hadiah.

Operator dapat memperbarui dokumen server `app_config/nova_seasonal` dengan `zone` (`WIB`, `WITA`, atau `WIT`) dan `calendars` (maksimal delapan tahun, kunci `YYYY` dari 2027–2099). Setiap tahun mengganti daftar tahun itu sepenuhnya; `[]` menonaktifkan satu tahun. Gunakan format `assets/seasonal/calendar.json`: `date` tanggal nyata `YYYY-MM-DD`, `title` nama Indonesia, `titleEn` opsional, `holiday` boolean, `asset` nama WebP yang sudah terpasang. Maksimal 512 entri per tahun, judul 1–120 karakter, satu desain sekali per tanggal. Konfigurasi tidak valid kembali ke kalender bawaan. Ketika offline, Nova menampilkan kalender terakhir yang tersimpan atau kalender bawaan, tanpa memberikan hadiah dari jam perangkat.

Di Firebase Remote Config, `nova_seasonal_enabled` mengatur lencana hari nasional, sedangkan `nova_2027_enabled` hanya mengatur logo kampanye. Keduanya bertipe boolean dan aktif secara bawaan. Terbitkan gateway beserta kalender sebelum memperbarui aplikasi agar versi koleksi terbaru dikenali.

## Misi dan acara

Pada tab **Misi** atau **Acara**, periksa periode, target, hadiah dan riwayat. Progres dihitung dari aktivitas yang diterima server. Ketuk **Klaim hadiah** setelah target tercapai. Permintaan ulang dengan kunci periode yang sama tidak membayar dua kali. Batas harian awal 250 XP berlaku bersama; pengali acara terbesar yang aktif diterapkan sekali. Periode harian dimulai pukul 00.00 UTC (07.00 WIB). Perhitungan sesi malam dan pagi mengikuti waktu Jakarta. Riwayat di halaman memuat hingga sepuluh klaim terbaru per kegiatan; bukti transaksi tersimpan di server.

## Operasi backend

Jalankan dari rilis layanan Nova, dengan identitas operator yang diizinkan mengakses SQLite dan Firebase Auth. Jangan menaruh kredensial di aplikasi atau argumen CLI. Perintah berikut memvalidasi tanpa menulis. Tambahkan `--apply` hanya setelah memeriksa keluaran dan target.

```sh
node server/badge-admin.cjs --config "$CONFIG" --operator "$OPERATOR" --reason "$REASON"
node server/badge-admin.cjs --handle "$HANDLE" --uid "$EXPECTED_UID" --operator "$OPERATOR" --reason "$REASON"
```

Gunakan handle huruf kecil tanpa `@`. Grant memeriksa indeks username, satu profil aktif yang cocok dan identitas Firebase. Setiap koleksi memiliki tanda terima tersendiri di `nova_badge_grants/{uid}/receipts` dan jejak di `audit_logs`. Pengulangan grant yang sama tidak menambah hadiah. Jangan mengubah `users.role`, `users.permissions`, `users.xp` atau `entitlements` untuk menambahkan kosmetik.

Konfigurasi `app_config/nova_badges` adalah dokumen lengkap, bukan patch parsial terhadap konfigurasi server sebelumnya. Simpan salinan sebelumnya sebelum menerapkan perubahan. Kunci opsional:

- `thresholds`: sepuluh angka naik, mulai 0. Default: 0, 500, 1500, 3500, 7500, 15000, 30000, 60000, 100000, 200000.
- `dailyXpLimit`, `multipliers`: batas XP positif dan daftar `{start,end,multiplier}`. Waktu berupa milidetik Unix, inklusif di awal dan eksklusif di akhir.
- `badges`: perubahan aturan berdasarkan ID. Perubahan target, metrik atau periode memerlukan `requirement` berisi `id` dan `en`. Peran dan pangkat tidak boleh diganti menjadi pencapaian biasa.
- `events`, `missions`: daftar pengganti. Setiap item mempunyai `id`, `kind`, `title`, `description`, `banner`, `metric`, `target`, `period`, `xp`, `badgeIds`, serta opsional `premium`, `start`, `end`. Gunakan ID tetap untuk hadiah yang sama. Tanpa tanggal, kunci klaim mengikuti jendela UTC `daily`, `weekly`, `monthly`, `seasonal`, atau `all`. Judul dan deskripsi memakai objek `{id,en}`. Banner berupa jalur aset terdaftar atau URL WebP HTTPS yang diizinkan.
- `extras`: item baru dengan ID `nova_` yang unik, grup, nama dwibahasa, URL WebP HTTPS, target, metrik, periode, rarity dan persyaratan dwibahasa. Gunakan host CDN terdaftar (`NOVA_BADGE_CDN_HOSTS`); jangan mengganti konten URL yang sudah dipakai cache. `server/badge-catalog.cjs` mendefinisikan aturan dan contoh 15 acara bawaan.

## Pengujian

Gunakan database sementara dan proyek emulator `demo-nova-nchat`, bukan akun produksi. Kompilasi `npm --prefix functions run build`, jalankan `node --test server/badge-*.test.cjs server/seasonal.test.cjs server/progression.test.cjs server/leaderboard.test.cjs`, lalu `flutter test test/badge_art_test.dart test/badge_collection_test.dart test/badge_registry_test.dart test/progression_widgets_test.dart test/seasonal_calendar_test.dart test/event_badge_ui_test.dart test/home_events_test.dart test/nova_seasonal_decoration_test.dart`. Periksa juga bahwa APK bertanda tangan memuat 76 WebP asli dan 112 WebP acara 144 × 144 tanpa PNG master. Uji langsung: login, pilih dan urutkan lima lencana, buka profil pada perangkat lain, uji privasi, logout, dan muat ulang koleksi. Periksa grant dengan menjalankan perintah verifikasi lagi tanpa `--apply`.
