# Nova Together — akses, pengoperasian dan bukti QA

## Pengguna

Buka NChat → grup atau percakapan klan → Nova Together. Buat tautan, ruang privat atau jadwal; pengelola juga dapat membuat kanal suara tetap. Tautan bukan izin: undang anggota ruang privat secara eksplisit. Ruang privat biasa kedaluwarsa setelah delapan jam, tautan publik setelah tujuh hari, dan jadwal setelah 24 jam dari waktu mulai. Kanal tetap tidak kedaluwarsa, tetapi media dilepas ketika kosong. Kapasitas termasuk pembuat.

Masuk dengan mikrofon atau kamera sesuai pilihan. Ketuk mikrofon untuk membisukan dan tahan saat dibisukan untuk berbicara. Deafen ikut menonaktifkan mikrofon. Atur volume anggota di panel peserta. Host dapat memilih co-host, mengalihkan kendali dan mengeluarkan peserta. Anggota yang dikeluarkan tidak dapat kembali selama lima menit. Jika host pergi, prioritas beralih ke co-host aktif. Meminimalkan ruang tidak sama dengan keluar. Notifikasi Android dan kontrol CallKit mengikuti izin dan kebijakan layar terkunci perangkat.

Pilih **Watch Together** dari ruang, detail judul atau pemutar. Pilih judul dan episode yang tersedia. Setiap peserta harus membuka undangan untuk menonton, menggunakan akses, kuota dan sumber lokal sendiri. Pengguna dapat memilih takarir, kualitas dan volume masing-masing. Pengendali ruang mengatur putar, jeda, posisi, kecepatan dan pergantian episode. Voting mengurutkan antrean; daftar siap dan buffering tidak memindahkan kendali. Mode sinema hanya mengubah tampilan lokal. Riwayat bersama menyimpan 32 pilihan terakhir per ruang, tanpa alamat media; data jam, pilihan dan antrean kedaluwarsa maksimal tujuh hari setelah perubahan, atau saat ruang ditutup. Terbitan eksternal yang hanya berupa metadata, tautan trailer tanpa izin putar, DRM, berkas lokal dan unduhan akun lain bukan sumber bersama.

Gunakan pemilih sistem setiap kali mulai berbagi. Android menawarkan satu aplikasi jika didukung, atau seluruh layar. Audio internal bersifat opt-in, khusus penggunaan media/game yang diizinkan Android dan aplikasi sumber; audio Nova sendiri dikecualikan. Audio ini memakai jalur mikrofon dan ikut bisu ketika mikrofon dinonaktifkan. ReplayKit di iOS hanya membagikan aplikasi Nova, tanpa audio internal atau aplikasi lain. Presentasi menggantikan video kamera selama aktif. Sistem dan pengaturan privasi dapat menghentikan presentasi. Siaran tidak boleh digunakan untuk menggantikan izin menonton. Gunakan headset saat menguji gema; pemrosesan suara bukan jaminan isolasi akustik.

## Audit dan batas otorisasi

| Bagian | Keputusan |
| --- | --- |
| Panggilan personal | Tetap P2P, gratis untuk suara dan video. Validasi Premium saat memulai presentasi dan menulis status berbagi; peserta tetap dapat berhenti setelah hak habis. Signaling tidak dapat membedakan piksel kamera dari tangkapan pada klien P2P yang dimodifikasi. |
| Grup dan klan | Satu gateway NChat dan Janus VideoRoom, satu uplink dan satu downlink multistream per klien, bukan mesh. Identitas berasal dari Firebase dan sesi perangkat. Keanggotaan, standing, pembatasan chat, blokir, izin klan dan hak Premium diperiksa server. `NOVA_ROOM_CREATE=moderators` membatasi pembuatan ruang; izin kanal tetap mengikuti izin pengelolaan. |
| Premium | Ledger AXIOM → proyeksi SQLite `entitlements` → periode aktif `premium`, bukan badge atau state lokal. Penonaktifan perpanjangan tidak memotong masa lunas. Periode berikutnya mengikuti waktu server. Grace hanya bila diterbitkan eksplisit, `status=grace` dan `graceUntil` masih berlaku. Supporter, Early Access, sandbox, refund dan pencabutan tidak memberi akses. QRIS tetap melalui layar langganan dan riwayat Nova yang ada. Tidak ada pembayaran produksi untuk uji. |
| Sesi | Tiket acak terikat ruang, akun dan sesi perangkat. Lease heartbeat 35 detik, rotasi tiket lima menit dengan 15 detik toleransi permintaan bersamaan. Kredensial TURN sementara, tanpa rahasia server pada aplikasi. Sinkronisasi HTTP terautentikasi memakai heartbeat panggilan, nominal 1,5 detik; koreksi lokal memakai waktu monoton. Ini bukan sinkronisasi frame-accurate. |
| Pemutaran | Jam bersama berbasis revisi di `nchat_together`; status lengkap, histori, antrean dan batas waktu disimpan dengan transaksi NovaStore. Tidak ada migrasi SQL manual atau tabel client-writable. Sumber `media_kit` diperiksa per akun dan diputar lokal tanpa meneruskan film ke SFU. Hak audio panggilan menahan musik; volume lokal turun ketika ada pembicara. |
| Aktivitas | Notifikasi hanya untuk teman timbal balik yang berizin, dengan privasi aktivitas dan preferensi notifikasi. Penghargaan menghitung irisan waktu server dari dua peserta siap yang tetap terhubung, bukan selisih hasil seek. Pencapaian lima menit dan quest mingguan sepuluh menit terpisah dari hadiah episode. |

[Operasi SFU/TURN, pengukuran kapasitas dan rollback](nova-together-infra.md). Jangan aktifkan produksi sebelum semua batas telah diukur. Jangan mengganti rilis gateway berjalan dengan salinan seluruh checkout: ada pekerjaan lain pada katalog, profil dan musik. Rilis melalui snapshot yang disetujui, pertahankan kredensial dan proyeksi billing, lalu uji kesehatan dan regresi personal.

## Hasil pengujian dan batas rilis

**Gateway NChat sudah aktif di produksi. Media multipengguna belum aktif.** Backend memeriksa Premium dan izin, tetapi tidak menerima pembuatan atau sambungan room grup/klan tanpa konfigurasi SFU dan batas yang sudah diukur. Klien Android belum didistribusikan. Angka pada baris berbeda mencakup pengujian ulang; jangan dijumlahkan sebagai jumlah skenario unik.

| Area | Hasil teramati | Yang belum dibuktikan |
| --- | --- | --- |
| Flutter | 167 tes lulus untuk Together dan pemanggilnya: room, fokus audio, navigasi, pemutar, katalog, proteksi dan penawaran Premium. Render ponsel potret dan lanskap diperiksa, termasuk skala teks 165% dan gerak terbatas. Analisis terarah tanpa error; satu catatan deprekasi `getMediaTracks()` yang masih diperlukan `flutter_webrtc` 1.7.0 untuk track native. | Beban CPU/GPU, konsumsi baterai dan kualitas adaptif pada perangkat dengan karakteristik berbeda. |
| Server | 94 tes lulus untuk NChat, akses, SFU, lifecycle, aktivitas dan progres. Pengujian ulang 33 kasus room, party, Together dan kapasitas lulus. Termasuk tiga akun, migrasi host, reconnect, limit, pencabutan, perubahan izin, ready, buffering, countdown, seek dan revisi kedaluwarsa. | Kapasitas dan perilaku saat handover jaringan publik di perangkat fisik. |
| Langganan | 15 tes store/server/QRIS dan 37 tes integrasi billing, signaling dan akses lulus. Termasuk cancel, renewal, grace, refund, tier selain Premium dan callback duplikat. | Tidak ada pembayaran merchant sungguhan. |
| Katalog | 54 tes katalog lulus. `node server/content-live.integration.cjs togetherAnime drama commonsfilm` berhasil mengambil *Tarō’s Train*, *Red Heroine* episode 6, dan *How Animated Cartoons Are Made*. Dua akun mendapat otorisasi dan clock yang sama untuk ketiganya, tanpa URL sumber pada status bersama. FFmpeg mendekode empat frame WebM 240p per judul. | Ini bukan pengukuran selisih dua layar `media_kit`. Tidak mewakili semua wilayah, trailer dan provider. |
| Dua klien Android di lab | Dua akun terautentikasi mengirim dan menerima video grup 320×180 dua arah. Mikrofon, push-to-talk, deafen, volume, foreground service setelah Home, transfer, keluar dan penggantian host lulus. Keduanya masuk kanal suara klan; kamera yang diaktifkan setelah masuk diterima 960×540. | Sistem menampilkan izin berbagi satu aplikasi atau seluruh layar. Pengujian berhenti pada konfirmasi; pengiriman frame layar, audio internal, jeda/lanjut, berhenti serta pemutaran bersama di dua ponsel belum lulus end-to-end. Percobaan ulang terdampak ANR sistem Android dan timeout. |
| Pixel 8 Pro fisik | Android 17/API 37, ARM64. Sampel PCM sintetis 48 kHz pada `TogetherAudio` lulus uji gain, clipping, gate, pembukaan kembali dan penahanan konsonan. Sistem melaporkan AEC dan NS tersedia, AGC platform tidak tersedia, serta encoder hardware AVC/VP8 mendukung 1080p60. | Dukungan encoder bukan bukti bitrate atau FPS aktual. |
| Audio dan iOS | `TogetherAudioTest` lulus di Gradle terisolasi. Tes fokus audio memverifikasi musik diblokir selama lease, pemutar ruang tidak merebut fokus dan pemilik sebelumnya dipulihkan setelah keluar. `plutil -lint` untuk plist/proyek serta parsing Swift lulus. | Bluetooth, headset, panggilan layar terkunci, PiP dan kualitas suara di dua perangkat fisik belum diukur. SDK iPhoneOS tidak tersedia; build dan pengujian CallKit/ReplayKit belum dilakukan. |

### Uji akustik fisik

Dengan izin pemilik, dua peer WebRTC lokal pada satu Pixel memakai mikrofon, speaker, prosesor `TogetherAudio`, dan `libmpv` dari `media_kit`. Audio peer penerima dibisukan agar tidak membuat lingkar umpan balik. `libmpv` memutar dua pulsa 700/1.300 Hz. Tidak ada rekaman yang disimpan atau dikirim ke server; aplikasi uji terpisah dicopot.

- **Pemutaran bersamaan lulus**: selama 3,88 detik pemutaran, 212 paket RTP diterima. WebRTC tetap tersambung, keluaran media aktif, laju masukan 48 kHz, AEC `PLATFORM` aktif.
- Energi pada pita nada uji setelah pemrosesan: −50,49 dBFS sebelum nada, −48,40 dBFS saat pulsa pertama, −56,81 dBFS di sela, −62,19 dBFS saat pulsa kedua. Setiap pulsa diukur selama 120 blok 10 ms. Kebocoran awal masih terukur. Perbedaan ini bukan pengukuran ERLE karena tidak ada referensi mentah sebelum AEC. Hasil tidak menjamin percakapan bebas gema di jaringan atau perangkat lain.

### Verifikasi produksi

Kandidat disusun dari rilis aktif `nova-library-5Srz0Yai` dengan 15 berkas gateway terpilih. 68 tes regresi lulus untuk room, Together, signaling langsung, party, katalog dan progres. Pada VPS, proses uji memakai SQLite sementara dan akun layanan NChat. Setelah pergantian atomik ke `together-D1oAp29k`, health publik dan lokal aktif, panggilan tanpa autentikasi mendapat HTTP 401, registrasi HTTP 200, manifest pembaruan stabil tidak berubah. Nginx, billing, worker hadiah dan gateway aktif. Resolusi publik berhasil untuk *Tarō’s Train*, *Red Heroine* episode 6 dan *Partie d’écarté*. Ini membuktikan gateway dan sumber katalog aktif, bukan media room produksi. Rincian kapasitas ada di [hasil operasi](nova-together-infra.md).

### Ukuran Android ARM64

`assembleRelease`, `apksigner verify` dan pemeriksaan ABI dengan `aapt` lulus pada salinan benchmark yang ditandatangani dengan kunci QA sementara. **Bukan APK distribusi** dan tidak dipasang ke Pixel.

| Artefak ARM64 | APK | WebRTC native terkompresi |
| --- | ---: | ---: |
| Nova 5.0.261230.19 | 42.586.261 byte (40,61 MiB) | 5.916.681 byte |
| Benchmark Together | 42.488.675 byte (40,52 MiB) | 5.916.681 byte |

`libjingle_peerconnection_so.so` memiliki SHA-256 identik pada kedua APK. Jembatan native memakai `compileOnly` dan tidak mengemas runtime WebRTC kedua. Selisih total −95,30 KiB bukan penghematan yang dapat diatribusikan ke Together: isi aplikasi, aset dan tanda tangan berbeda. Target sekitar 40 MiB tercapai, tetapi APK melebihi 40 MB desimal.

Checkout bersama sempat gagal di `DirectYoutubeMusicSession.kt:33` dan tipe angka pada `media_action_bar.dart`/`media_album.dart`. Pengukuran memakai sumber Dart yang sudah di-commit, berkas lokal yang diperlukan, versi `novaSummary.dart` dan `general.dart` yang cocok dengan layar bantuan, `MusicChannel.kt` dari Git serta registrasi plugin tanpa `integration_test` khusus debug. Tidak ada perubahan pada modul musik, media lain atau penandatanganan produksi untuk mengatasi kegagalan tersebut. Build rilis final tetap perlu diuji dari snapshot yang konsisten.

### Gerbang sebelum publikasi klien dan pembukaan media

1. Gunakan dua perangkat fisik dan dua akun uji Premium pada staging. Pastikan akun gratis ditolak, panggilan personal tetap bisa digunakan, dan kedaluwarsa serta penghapusan keanggotaan membatalkan akses aktif.
2. Tolak izin, lalu izinkan berbagi melalui dialog sistem. Pastikan penerima benar-benar melihat frame baru, indikator aktif, audio yang diizinkan, transisi orientasi, pause/resume dan penghentian dari OS. Periksa proteksi layar sensitif serta DRM. Jangan mengotomatisasi persetujuan pada ponsel pribadi.
3. Jalankan tiga judul di dua pemutar lokal. Ukur drift setelah seek, pergantian episode, buffering, pergantian host dan Wi-Fi ke seluler. Uji headset, speaker dan Bluetooth dengan percakapan dua arah; catat gema pada penerima dan pastikan musik tidak kembali sebelum panggilan usai.
4. Penuhi syarat RAM, swap, bandwidth dan beban staging dalam [panduan operasi](nova-together-infra.md) sebelum membuka media. Periksa metrik, pencabutan token, penerusan TURN dan rollback.

## Reproduksi pengujian lab sebelumnya

Gunakan dua emulator khusus tanpa akun pribadi. Paket debug `app.kumaanime.togetherqa` terpisah dari instalasi Nova dan menolak origin selain `https://nova.invalid`. Jalankan Firebase Auth Emulator `demo-nova-nchat` di loopback port 39199. Siapkan Janus 1.x privat di loopback dan coturn dengan kredensial REST sesuai dokumen operasi. Dari AVD, `10.0.2.2` menunjuk loopback host. Pastikan TURN dapat mencapai kandidat Janus, bukan sekadar menjawab Binding. Tetapkan variabel lingkungan server hanya pada proses Node, jangan pada build Dart.

```sh
flutter gen-l10n
cd android
KUMA_BENCH_VERSION=262012345 bash gradlew -I ../integration_test/together.init.gradle :app:assembleDebug \
  -Ptarget=integration_test/together_device.dart -Ptarget-platform=android-x64 \
  -Pdart-defines="$(printf %s NOVA_API_BASE_URL=https://nova.invalid | base64)"
cd ..
GCLOUD_PROJECT=demo-nova-nchat FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:39199 \
  node server/device-together.integration.cjs emulator-5564 emulator-5566 --capture --watch
```

Gunakan profil nonpemilik bernama `nova-together-qa` di kedua emulator. `adb` dan `aapt` harus ada di PATH. Runner memeriksa profil, APK, proyek demo dan alamat signaling. `--installed` hanya menerima APK QA dengan checksum identik. Tanpa opsi itu, runner memasang dan menghapus paket QA miliknya. `--group` atau `--clan` memilih skenario. `--capture` memerlukan persetujuan sistem di emulator pertama; `--qa-consent` hanya untuk AVD sekali pakai `TogetherQA1` API 37 dengan UI Inggris, menekan tombol sistem yang terlihat. `--watch` mengakses katalog publik aktual dan billing lokal, bukan transaksi merchant. Jangan arahkan pengujian ini ke data produksi.
