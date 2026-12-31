# NChat — Performa & Aksesibilitas dan Impor paket

**Gateway produksi aktif: `nchat-import-1XBZiEbO`. Aplikasi Android belum dirilis lewat kanal stable.** Gateway menerima format paket lama dan baru. Pemulihan ID file, cache offline, dan optimasi tampilan memerlukan pembaruan klien. APK QA tidak didistribusikan dan kedua paket uji sudah dicopot dari Pixel.

## Impor paket di NChat

Di percakapan, buka Stiker → Impor paket, masukkan nama atau tautan `https://t.me/addstickers/<nama>`. Pilihan di kisi mengirim file penuh, bukan thumbnail. Pengguna yang menerima pesan tidak perlu mengimpor paket. Stiker yang sudah tersimpan bisa dilihat kembali tanpa jaringan. Bila tautan file sudah tidak berlaku, klien meminta tautan baru. Jika ID file berubah, klien mencari ulang ID unik di pack yang sama. Revisi lama yang hanya memiliki `tg:<file_id>` masih dapat dibuka selama file tersebut tersedia.

Bukti masalah dan batas diagnosis:

- Pada pengujian kontrak gateway sebelumnya, satu respons impor tidak memuat `emoji` dan `is_animated`. Penyimpanan respons mentah ditolak sebagai `invalid_data`. Gateway baru menormalkan nilai opsional. Ini bukan bukti bahwa semua kegagalan pengguna berasal dari respons tersebut.
- Gateway sebelumnya menganggap file tanpa `Content-Length` sebagai file kosong. Sekarang transfer dihitung dari byte yang benar-benar diterima, termasuk transfer chunked, dengan batas 1 MiB untuk file Telegram. Respons kedaluwarsa dibedakan dari file rusak. Nama file dan direktori upstream tetap dibatasi.
- Kisi lama hanya menyimpan referensi preview. Jika preview gagal, tidak ada jalur ke gambar asli. Kini thumbnail yang hilang diganti frame statis file penuh. Pemutar memakai isi file, bukan ekstensi link. Referensi pesan lama dan URL berkredensial sementara tidak disamakan dengan identitas pack.
- Maksimum tiga transfer bersamaan. Permintaan yang sama berbagi hasil. Cache stiker impor dibatasi 40 entri atau 4 MiB RAM dan 256 file atau 64 MiB disk. Batas ini tidak menghitung permukaan GPU, decoder video, cache gambar Flutter, dan komposisi Lottie. Korupsi diperiksa dengan checksum, file diganti secara atomik, dan entri lama dibuang menurut waktu akses.

### Verifikasi gateway dan Telegram

Pada database SQLite terpisah dengan dua akun QA, hanya pengirim yang mengimpor paket publik melalui bot Telegram gateway. `SIGNAL` (2 stiker), `UtyaDuck` (40) dan `Lilpussi2004` (120) berhasil disimpan dalam format lama dan format berdimensi. Untuk tiap paket, pengirim mengambil satu pratinjau dan mengirim satu stiker dua kali dengan ID operasi yang sama. Penerima mendapat satu pesan per paket dan mengunduh file asli (WebP, TGS dan WebM) tanpa akses ke paket privat pengirim. Sampel WebM dikembalikan dalam format aslinya. Uji transparansi memakai video VP9 sintetis terpisah.

Sesudah aktivasi, pemeriksaan publik dan loopback menghasilkan HTTP 200 untuk health dan manifest, 401 untuk impor, tautan file dan status moderasi tanpa sesi, serta 404 untuk tautan yang tidak pernah diterbitkan. Pengujian Telegram memakai kode rilis tersebut dengan identitas lokal, bukan login Firebase pengguna di endpoint publik. Manifest pembaruan stable tidak berubah.

### Verifikasi kirim-terima di Pixel

`server/device-import.integration.cjs` membuat dua akun anggota sementara dengan sesi berbeda dan database Nova SQLite terpisah. Dengan `integration_test/nchat_import_device.dart` di Pixel fisik, pengirim memakai dialog Impor paket, menyimpan pack privat, mengetuk lima stiker, dan mengulangi permintaan dengan ID operasi sama. WebSocket penerima mendapatkan lima pesan, tanpa duplikasi. Setelah aplikasi QA dicopot dan dipasang ulang, akun kedua membaca kelima pesan dari server, merender masing-masing dengan cache kosong, dan menandai telah dibaca. Akun kedua tetap tidak memiliki pack. Pengirim menerima bukti baca melalui proyeksi anggotanya.

Data upstream `NovaImportQA` berupa aset uji lokal, bukan unduhan dari bot aktif. Pengujian menggunakan rute stiker, validasi, transaksi kirim, proyeksi baca, dan WebSocket asli dengan autentikasi QA; bukan login Firebase produksi, seluruh layar room, atau dua ponsel. Tidak memerlukan emulator Android maupun Firebase. Enam tes HTTP lain khusus Firebase Auth dilewati.

| Kasus | Bukti |
| --- | --- |
| WebP statis | Thumbnail tampil. ID file asli diganti sebelum pemasangan kedua, penerima memulihkan file dengan ID unik dan nama pack. |
| Thumbnail hilang | File asli tampil di picker dan diterima sebagai file penuh. Picker tidak membutuhkan unduhan baru ketika dibuka lagi. |
| WebP animasi | Preview diam, piksel berubah pada bubble penerima. |
| TGS / Lottie | Arsip gzip dibuka dan animasi bergerak di Pixel. JSON tanpa ekstensi dikenali dalam tes cache. |
| WebM VP9 transparan | Gateway menegosiasikan WebP animasi. Pada tangkapan penerima alpha area kosong 0 dan isi 1. Gateway mencari `ffmpeg`, `ffprobe` dengan libvpx dan `img2webp` di `server/sticker-tools/bin` lalu PATH layanan. Satu konversi berjalan per proses; permintaan identik berbagi hasil. Tanpa alat tersebut, gateway mengembalikan WebM asli dan alpha tidak dijamin oleh pemutar Android. |
| WebM tanpa alpha | Identifikasi format dan dukungan jalur asli diuji di host; pemutaran native Pixel belum diukur terpisah. |
| GIF | Tes widget memeriksa frame preview transparan dan rasio 8:4. Tidak termasuk lima file Telegram di Pixel. |
| Bunny dan salam lama | Empat animasi Bunny beserta still dan lima referensi lama diuji terpisah. Hasil ini tidak menggantikan uji Impor paket. |

Satu respons thumbnail diperlambat 550 ms. Sesudah cache RAM dan gambar dikosongkan, baris kelima thumbnail identik dalam perbandingan piksel online/offline. Membuka seluruh panel offline termasuk pembuatan widget dan perpindahan dari tab emoji memerlukan **409 ms** pada build debug. Pada 24 kali buka-tutup bubble offline, waktu ke gambar atau widget Lottie p95 **73 ms** (sampling UI 55 ms; bukan waktu frame GPU). RSS proses debug setiap enam putaran: 722,13 / 721,16 / 722,91 / 723,16 MiB. Tekanan memori Flutter dipicu setelah putaran ke-12. Angka ini tidak membuktikan tidak adanya kebocoran jangka panjang. Perpindahan Wi-Fi ke seluler diuji dengan event konektivitas di tes widget, bukan perubahan radio sungguhan. Wi-Fi Pixel sedang nonaktif.

## Pengukuran performa

Pixel 8 Pro fisik, Android 17/API 37, ARM64, 1344×2992, RAM yang dilaporkan 11.850.628 KiB. Perbandingan menggunakan `integration_test/nchat_performance.dart`, data lokal 30 pesan campuran dalam Hive, dan tiga siklus scroll naik-turun selama sekitar 7,5 detik. Baseline klien NChat berasal dari `b7d8512` dengan toolchain serta dependensi non-chat yang disesuaikan agar dapat dibangun. Ukuran dan hasil di bawah berasal dari APK benchmark terpisah, **bukan** APK pengiriman penuh.

| Metrik | Profile awal | Profile sesudah | Release awal | Release sesudah |
| --- | ---: | ---: | ---: | ---: |
| Baca cache → selesai build frame chat (ms) | 60,12 | 58,49 | 66,79 | 59,69 |
| Gambar lokal sudah dipanaskan → selesai build (ms) | 10,53 | 9,48 | 13,57 | 7,96 |
| Build p95 (ms) | 5,18 | 5,16 | 6,39 | 4,14 |
| Raster p95 (ms) | 4,96 | 5,02 | 4,92 | 4,94 |
| Frame build atau raster >16,67 ms | 1/948 | 0/948 | 1/920 | 1/963 |
| PSS saat membuka (MiB) | 337,3 | 338,5 | 272,9 | 274,3 |
| PSS saat scroll (MiB) | 372,8 | 372,2 | 291,5 | 291,6 |
| PSS sesudah menutup (MiB) | 371,1 | 371,8 | 288,9 | 290,2 |
| CPU proses, 100% = satu core | 128,9% | 125,3% | 118,0% | 119,6% |

Waktu chat tidak termasuk cold start, login, pembukaan database atau navigasi. Gambar lokal memakai WebP kemasan yang telah di-cache, bukan hasil unduh pertama Telegram. Sampel CPU dari delta `utime+stime` sekitar tujuh detik, PSS dari `dumpsys meminfo`. Release diulang berurutan karena durasi scroll baseline pertama hanya 5,65 detik. Perubahan kecil CPU, raster dan memori tidak cukup untuk menyatakan penghematan umum. Frame dikirim berkelompok dan jendela mencakup drain setelah scroll; membagi total frame dengan waktu animasi akan menghasilkan angka FPS keliru. Perangkat tidak dikunci ke 60 Hz. Tidak ada klaim stabil 60 FPS pada RAM 2–4 GB.

Profiler VM memberi 1.838/1.865 sampel sebelum/sesudah; biaya intrinsik dan ukuran teks balasan muncul di 35/23 sampel inklusif. Timeline menyertakan `NChat.scroll`. Rekaman memori DevTools Android gagal pada `flutterMemoryInfo`; data pengganti adalah VM `getMemoryUsage` dan meminfo Android. Heap Dart setelah menutup sekitar 47,1/47,7 MB. Selama dua detik setelah room dilepas ada 3 callback frame profile dan 27 release; setelah menyaring batch lama dengan batas 500 ms terhadap frame terakhir, tersisa 0 dan 6 frame. Belum ada bukti bahwa enam frame itu berasal dari loop animasi. Uji terpisah memeriksa penghentian saat halaman tersembunyi, mode aksesibilitas, pelepasan listener dan pembatasan decoder.

APK QA release ARM64 45.539.079 → 45.578.159 byte (43,43 → 43,47 MiB), di atas sasaran sekitar 40 MB. Build memakai signing debug QA dan aset APK, bukan distribusi produksi. Pada snapshot QA, `MusicChannel.kt` memakai versi dasar karena referensi Kotlin rekursif di `DirectYoutubeMusicSession.kt`; dua hasil `clamp` pada album dan strip galeri dikonversi ke `double` hanya di salinan pengujian untuk melewati masalah kompilasi yang sudah ada. Perubahan aplikasi lain tidak ditimpa. Hasil bukan bukti checkout utama dapat dirilis apa adanya.

### Riwayat, input, dan permukaan lain

- Satu watch per halaman 30 pesan berarti 334 watch untuk 10.020 pesan, melebihi batas 200 per koneksi. Head, area tampil dan batas pagination kini memakai watch terbatas. Tes 10.020 timestamp identik memverifikasi maksimum enam subscription pada skenario tersebut, edit, hapus, reconnect dan burst lebih dari 2.000 pesan. Snapshot penuh pertama tetap berlaku; delta berikutnya dibandingkan setelah otorisasi dan proyeksi privasi. Pergantian koneksi tidak mengandalkan indeks dari koneksi sebelumnya.
- Indeks SQLite `(parent, field, value, id)` dan urutan `(createdAt, __name__)` sudah tersedia. Benchmark 30 batch menulis 10.020 pesan, lalu 335 pembacaan dengan 120 pesan baru sesudah halaman pertama. Awal/akhir: tulis 1.043/606,5 ms, halaman pertama 6,73/2,45 ms, p95 1,31/1,08 ms. Tidak ada perubahan skema; jangan mengatribusikan selisih ini ke indeks baru.
- Tes Flutter host 375×740, 10.020+120 pesan: 11 baris saat awal; 131/135 build selama 60 pump. Pengulangan tanpa build paralel memberi p50 19,62/18,86 ms dan p95 27,74/28,36 ms. Ini pengukuran debug host, bukan jank Pixel. Test IME, draft, reply, reaction, voice note, attachment dan scroll anchor lulus; latensi input keyboard fisik tidak diukur.
- Presence inbox digabung per 30 UID, heartbeat aktif tiap 60 detik untuk TTL 100 detik. Group/clan info dan shared media hanya mengamati halaman terkait. Search didebounce. Timer tampilan panggilan berhenti saat tersembunyi, bukan audio atau signaling. Tes panggilan tidak setara dengan panggilan langsung dua perangkat.
- Pengaturan → Performa & Aksesibilitas menyediakan Otomatis, Ringan, Seimbang dan Tinggi, disimpan per perangkat. Otomatis membatasi RAM ≤4 GiB ke Ringan, menyesuaikan terhadap frame lambat, baterai lemah dan tekanan memori. Reduce Motion tetap mengalahkan pilihan manual. RAM kecil diverifikasi pada kebijakan dan tes tekanan memori, belum pada ponsel low-end asli.

### Pemeriksaan sebelum rilis

Jalankan `npm --prefix functions run build`, lalu `node --test server/{nchat-history,nchat-sharing,nova-store,nova-integrations,nova-access,sticker-assets,nchat}.test.cjs`. Hasil lokal 51 lulus, 6 khusus Firebase Auth dilewati. Pada kandidat produksi, rangkaian dengan `nchat-restrictions` sebagai pengganti `nova-store` menghasilkan 57 lulus, 6 dilewati dan 1 gagal. Tes pratinjau sampul grup lama (`bannerUrl`) gagal dengan hasil identik di rilis pembanding. Perubahan sampul grup tidak termasuk dalam rilis ini.

Flutter: 401 tes terarah lulus, disusul 81 tes terkait media dan stiker yang diulang setelah relokasi helper. Analisis terarah tanpa error atau warning; empat info deprekasi bridge Material UI yang masih diperlukan picker. Untuk pengujian perangkat, build target `integration_test/nchat_import_device.dart` mode debug melalui `integration_test/bunnyqa.init.gradle` dengan origin `https://nova.invalid` dan `android-arm64`. Jalankan `node server/device-import.integration.cjs <path-apk>` dengan satu Pixel USB; runner memerlukan ADB, aapt, ffmpeg, dwebp dan img2webp. Tangkapan tersimpan di `build/nchat-import/`. Jangan gunakan kredensial produksi pada perangkat QA.
