# Nova 5.0 — Audio & Playback

Buka **Pengaturan → Audio & Pemutaran → Audio Spasial**, pengaturan Music, atau panel efek di Watch Android. Pilih preset, lalu gunakan **Putar demo** dengan volume rendah. Dengarkan perpindahan bunyi dari kiri ke kanan. Bandingkan **Audio Asli** dan **Audio Spasial** tanpa memulai ulang rekaman. Demo memakai sapuan derau stereo sintetis buatan Nova selama 12 detik. Tidak ada musik pihak ketiga, rekaman mikrofon, atau unggahan berkas.

| Sumber | Pemrosesan yang tersedia |
| --- | --- |
| Demo dan pratinjau berkas audio lokal | Android dan iOS, stereo 32–96 kHz yang bisa didekode oleh sistem. Berkas dipilih langsung dari perangkat, bukan penyedia katalog tambahan. |
| Video lokal di Watch Android | Berkas progresif tanpa DRM yang mengirim PCM stereo ke Media3. Output passthrough tidak melalui filter. |
| Nova World (Three.js) | Dua speaker virtual memakai HRTF Web Audio jika tersedia. Audio asli bila browser tidak mendukungnya. |
| YouTube | Pemutar resmi. Nova tidak mengambil atau mengubah audionya. Efek sistem bergantung pada perangkat, konten, dan izin pemutar. |
| Pemutar tanpa akses PCM termasuk media_kit dan FVP, streaming eksternal, panggilan, pesan suara, Godot | Tidak memakai renderer binaural Nova. Pengaturan efek lama tetap terpisah. |

Efek ini memvirtualisasi stereo, bukan dekoder multikanal atau pelacakan kepala. Headphone memberi pemisahan kanal yang lebih baik daripada speaker. Untuk beralih output, gunakan kontrol media sistem. Bila sistem tidak melaporkan rute aktif, Nova tidak menebak dari daftar Bluetooth yang terhubung.

**Aktif** berarti renderer menerima dan memproses PCM saat pemutaran berjalan. Pilihan preset dan dukungan spasial sistem saja tidak cukup. **Tidak aktif** mencakup jeda, tanpa sumber, dan perbandingan asli. **Menyiapkan audio** menunggu konfigurasi. **Perangkat tidak didukung**, **Sumber audio tidak didukung**, dan **Pemrosesan tidak tersedia** membedakan platform, format, serta kegagalan pemrosesan. Jika audio tersendat, gunakan **Mati**. Mesin juga dapat mengembalikan jalur asli otomatis saat beban berlebihan.

**Alami** memberi efek ringan, **Studio** memperkecil pantulan, **Musik** memperlebar panggung, **Sinema** dan **Konser** menambah ruang, dan **Gim** meniadakan gema. Mengubah parameter membuat **Kustom**. Preset dan profil kustom disimpan di perangkat ini, bukan di akun. **Atur ulang audio spasial** menonaktifkan efek dan mengembalikan nilai awal tanpa menghapus pengaturan equalizer.

## Referensi dan distribusi

Data KEMAR Genelec Aural ID serta estimasi perbedaan waktu antartelinga berasal dari [saf_hrir](https://github.com/leomccormack/Spatial_Audio_Framework/tree/18fd5aba46e20787b51f28f7197a68506c965c07/framework/modules/saf_hrir) ([ISC](https://github.com/leomccormack/Spatial_Audio_Framework/blob/18fd5aba46e20787b51f28f7197a68506c965c07/LICENSE.md)). Atribusi tersedia di lisensi aplikasi. Hanya bidang horizontal 15°–75° digunakan. [Binauraliser](https://github.com/leomccormack/Spatial_Audio_Framework/tree/18fd5aba46e20787b51f28f7197a68506c965c07/examples/src/binauraliser) menjadi referensi, bukan pustaka yang dikemas. [Build SAF lengkap](https://github.com/leomccormack/Spatial_Audio_Framework/blob/18fd5aba46e20787b51f28f7197a68506c965c07/docs/FRAMEWORK_STRUCTURE.md) memerlukan CBLAS dan LAPACK. Modul HOA, SH, VBAP, reverb, utilities, pembaca SOFA, tracker dan HADES tidak didistribusikan. Tidak ada dependensi runtime BLAS, LAPACK, FFTW atau SOFA.

Checkout privat yang lebih lama perlu hook `PlayerAudioPipeline` pada fork Better Player. Gunakan `git apply --unidiff-zero --directory=betterplayer native/spatial/betterplayer.patch` dari root hanya bila hook belum ada. Persiapan CI menangani baseline lama secara otomatis.

## Mengukur APK Android yang sudah terpasang

Gunakan perangkat QA fisik dengan ADB nirkabel yang sudah diotorisasi. Lepaskan pengisi daya. Buka Audio Spasial, pilih Sinema dan putar berkas stereo lokal berizin yang lebih panjang dari empat menit. Biarkan indikator, sumber, dan tombol perbandingan terlihat. Mulai dari **Audio Asli**. Gunakan jalur APK lokal yang sama persis dengan instalasi di ponsel.

```sh
python3 native/spatial/measure_android.py --serial "$SERIAL" --apk "$APK" --mode original --route wired > original.json
# Putar ulang berkas yang sama dari awal, pilih Audio Spasial dan tunggu Aktif.
python3 native/spatial/measure_android.py --serial "$SERIAL" --apk "$APK" --mode spatial --route wired > spatial.json
```

Alat ini tidak membangun, memasang, membuka, atau mengganti APK. Setiap pengukuran mengambil sampel tiap 15 detik selama sedikitnya 180 detik secara default. Pertahankan volume, kecerahan, beban latar dan posisi awal berkas yang sama. Ulangi dengan urutan terbalik dan rute `speaker`, `bluetooth` atau `usb`. Pengukuran ditolak bila APK tidak cocok, perangkat virtual, track terhenti atau rute berubah. Uji pemutusan headphone terpisah dari pengukuran stabil.

`cpu_core_percent` dan `median_pss_KiB` mengukur proses Nova. `underrun_frames` menghitung frame yang hilang, bukan jumlah kejadian. `track_latency_ms` berasal dari timestamp track AudioFlinger, bukan loopback akustik. `device_charge_uAh` adalah penurunan muatan **seluruh ponsel**, bukan konsumsi DSP saja. `null` berarti metrik tidak tersedia atau resolusi sensor tidak cukup. Firmware yang menyembunyikan statistik atau berbeda dari format AudioFlinger AOSP bisa menolak pengukuran. Tidak ada rekaman audio atau salinan layar dalam laporan.

## Uji sebelum distribusi

- Jalankan `c++ -std=c++17 -O3 -pthread native/spatial/spatial.cpp native/spatial/pcm_test.cpp -o /tmp/nova-pcm && /tmp/nova-pcm` untuk mengukur impuls dan bypass. Waktu callback tidak mengukur latensi perangkat.
- Pada perangkat QA, jalankan `flutter test -d <id> integration_test/spatial_audio_device_test.dart --dart-define=NOVA_AUDIO_ROUTE=wired` dengan headphone kabel. Ulangi untuk `speaker`, `bluetooth`, dan `usb`. Untuk Watch Android, tambahkan `--dart-define=NOVA_VIDEO_PATH=<path-absolut>` ke video lokal stereo berizin yang dapat dibaca aplikasi.
- Bandingkan pemakaian daya, CPU, memori dan underrun selama pemutaran identik dengan mode Mati dan Sinema. Ukur latensi keluaran menggunakan loopback. Putuskan headset, terima panggilan suara dan video, rekam pesan suara, serta pindah ke latar belakang. Pastikan demo berhenti dan tidak melanjutkan sendiri. Ulangi di perangkat kelas bawah dan paket rilis bertanda tangan.