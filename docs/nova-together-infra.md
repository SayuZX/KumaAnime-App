# Nova Together — operasi SFU dan TURN

## Keputusan dan kondisi awal

- Klien lama memakai `flutter_webrtc` (lockfile 1.7.0), `CallConfig.iceServers()` dan jalur personal sendiri. `server/call-rooms.cjs` sudah memiliki VideoRoom Janus: satu sesi kontrol per ruang, handle publisher dan subscriber multistream, PIN, `private_id`, filter video, keepalive dan destroy. Nginx meneruskan HTTPS/WSS NChat; Node mendengarkan `127.0.0.1:3087` dan berjalan sebagai `nova-nchat`. State media ada di satu proses, bukan cluster. Jangan menambah replika tanpa routing afinitas dan koordinasi admission. Uji personal secara terpisah; jangan ganti ICE P2P dengan relay khusus SFU.
- [Janus VideoRoom](https://janus.conf.meetecho.com/docs/videoroom.html) meneruskan RTP, bukan transcoder atau full mesh. Flutter mengirim satu uplink dan menerima satu downlink berisi track terpilih. Konten Watch Together tetap di pemutar lokal; jangan hitung video katalog sebagai uplink SFU. SFU mengakhiri DTLS-SRTP; ini **bukan** enkripsi end-to-end antarpeserta. Hanya gateway yang menerima rahasia dan berbicara ke API Janus. Hak Premium, keanggotaan, batas, undangan dan moderasi tetap di backend, bukan di ACL relay.
- [LiveKit Server](https://github.com/livekit/livekit) juga SFU self-hosted, dengan TURN terintegrasi dan opsi distribusi memakai Redis. [SDK Flutter LiveKit](https://github.com/livekit/client-sdk-flutter) menyediakan abstraksi track, adaptive stream dan dynacast. Keduanya satu pilihan migrasi, bukan klien pengganti langsung: perlu penerbit JWT/grant, signaling, webhook lifecycle dan migrasi moderasi. [Flutter WebRTC](https://github.com/flutter-webrtc/flutter-webrtc) mempertahankan integrasi native dan kontrak SDP yang sudah ada. Simulcast dan bitrate aktual tetap perlu dibuktikan lewat statistik sender/receiver per perangkat; plugin saja bukan bukti beberapa layer aktif.
- [coturn](https://github.com/coturn/coturn/blob/4.6.1/examples/etc/turnserver.conf) melayani STUN dan relay TURN untuk NAT ketat, bukan SFU. `server/together-policy.cjs` menghasilkan username `expiry:uid` dan kredensial REST satu jam. Server dan gateway harus sinkron NTP. Jangan ekspor secret, SDP, IP pengguna, username TURN, token, ID ruang atau log mentah. Batasi akses dan retensi journal; tanpa verbose atau packet capture di produksi.

Inventaris VPS saat diperiksa: Ubuntu 22.04.5, 2 vCPU, RAM 1.963 MiB (424 MiB tersedia), swap 831/981 MiB terpakai, disk kosong 17 GiB, `eth0` di belakang NAT, UFW aktif, Podman 3.4.4. Janus apt 0.11.8-3 belum terpasang dan terlalu tua untuk kontrak multistream 1.x. Paket coturn apt host 4.5.2 tidak dipakai. **Jangan aktifkan pada kondisi itu.** Penggunaan swap sekitar 85% dan memori bebas tidak cukup. Kapasitas tautan dan ruang simultan belum terukur. Pindahkan beban atau tambah kapasitas dulu; jangan menjalankan `swapoff`, membangun image, atau menghasilkan trafik uji pada gateway produksi. Tanpa tiga batas yang sah backend tidak mengaktifkan Together.

## Persiapan operator

Gunakan mesin staging terpisah yang terisolasi, dengan gateway versi yang akan dirilis, akun uji Premium, DB khusus uji, perangkat eksternal dan kuota jaringan paling tinggi setara produksi. Cadangkan konfigurasi gateway, aturan firewall dan rilis aktif secara privat. Siapkan akses konsol pemulihan. Koordinasikan maintenance: restart gateway memutus websocket dan ruang aktif. Installer tidak merilis kode JS, mengubah nginx, DB, DNS, paket host, UFW, atau firewall penyedia.

Bangun di builder Linux tepercaya yang arsitekturnya sama. `Containerfile` mematok digest [Debian trixie-slim](https://hub.docker.com/_/debian) dan commit [Janus 1.4.7](https://github.com/meetecho/janus-gateway/tree/48798c2b77e148ae5de7cbc1f7b3aa7506954890). Hanya plugin VideoRoom dan transport WebSocket disalin. coturn dan dependensi berasal dari repositori bertanda tangan Debian; build ulang bisa mengambil patch keamanan berbeda. Audit image, paket dan CVE, rekam ID dan SHA arsip pada saluran tepercaya. Jangan promosi dengan tag mengambang. Ulangi pengujian setelah pembaruan.

```sh
podman build --no-cache -f tool/together/Containerfile -t localhost/nova-together:1.4.7 tool/together
podman image inspect --format '{{.Id}}' localhost/nova-together:1.4.7
podman save --format oci-archive -o together.oci localhost/nova-together:1.4.7
sha256sum together.oci
```

Salin arsip dan `tool/together` yang sudah direviu melalui kanal administrasi ke direktori root saja. Verifikasi checksum out-of-band sebelum `podman load -i together.oci` pada masing-masing host. Jangan jalankan skrip root dari checkout yang bisa diubah akun layanan. Perintah berikut dijalankan sebagai root dari direktori rilis alat. Isi variabel nonrahasia dari inventaris: `DEVICE`, `LOCAL` (IPv4 terikat di antarmuka), `PUBLIC` (IPv4 statis publik, NAT 1:1 port-preserving atau sama dengan `LOCAL`), `IMAGE` (ID image lokal persis 64 hex yang diverifikasi). Pastikan alamat lokal yang diiklankan Janus tidak mengungkap jaringan sensitif. Tidak mendukung CGNAT, proxy HTTP/CDN di depan UDP, atau port remapping.

```sh
umask 077
NODE=$(readlink -f /proc/$(systemctl show nova-nchat --property=MainPID --value)/exe)
"$NODE" tool/together/monitor.cjs baseline "$DEVICE" 60 > baseline.json
"$NODE" tool/together/deploy.cjs guard "$DEVICE" "$LOCAL" "$PUBLIC"
"$NODE" tool/together/deploy.cjs preflight "$DEVICE" "$LOCAL" "$PUBLIC" "$IMAGE"
```

`baseline` hanya membaca penghitung host, tidak menambah trafik. Linux: `/proc/stat` (iowait dan steal dihitung sibuk), `MemAvailable`, swap, byte/errors/drop NIC. macOS: `netstat` dan memori bebas, bukan bukti kapasitas Linux. Bandingkan periode sibuk normal dengan pengujian; angka NIC adalah seluruh host, bukan jaminan throughput atau persentase paket hilang di Internet.

`preflight` memeriksa headroom awal (minimal 2 CPU, 512 MiB tersedia, swap terpakai ≤50%, 2 GiB kosong), cgroup v2, UFW, NTP, Podman rootful ≥3.4, nft, ID/arsitektur image, Node gateway, `/health`, konflik port, UID/GID dan unit. Gunakan Node gateway 22.13+; pastikan `iproute2`, `nftables`, `ufw`, `util-linux`, `procps` dan systemd tersedia. Jangan pakai Podman user namespace remapping: UID/GID host 55541/55542 harus khusus untuk Janus/turnserver. Tinjau `/etc/containers/containers.conf`, `podman info` serta konteks keamanan host. Uji sebelum mengganti image atau Node. Cek bukan pengganti validasi firewall eksternal, kapasitas NIC, biaya egress, maupun tes perangkat.

## Jaringan dan aktivasi

| Jalur | Kebijakan |
| --- | --- |
| TCP 443 | HTTPS/WSS NChat yang sudah ada; jangan buka 3087 atau menambahkan route proxy Janus. |
| TCP 8188 | Hanya `127.0.0.1`, `janus-protocol` ber-secret; tidak ada HTTP, Admin API atau transport lain. |
| UDP 24000–27999 | ICE, DTLS, RTP/RTCP Janus; izinkan dua arah. |
| UDP dan TCP 3478 | STUN dan TURN langsung ke node; TURN/TCP tetap melakukan relay UDP. |
| UDP 28000–31999 | Relai **lokal** ke Janus di mesin yang sama, bukan peer arbitrer. Jangan buka ke Internet. Tidak ada port admin, CLI, TLS 5349 atau TURN/443. |

Setelah persetujuan, izinkan port publik yang diperlukan di security group/NAT dan UFW. Batasi IP penguji pada staging. Contoh tinjauan tanpa mengubah UFW (ganti `SOURCE` dengan CIDR yang disetujui, IPv4 saja):

```sh
ufw --dry-run allow in on "$DEVICE" proto udp from "$SOURCE" to "$LOCAL" port 24000:27999
ufw --dry-run allow in on "$DEVICE" proto udp from "$SOURCE" to "$LOCAL" port 3478
ufw --dry-run allow in on "$DEVICE" proto tcp from "$SOURCE" to "$LOCAL" port 3478
```

Terapkan lewat prosedur firewall host yang disetujui dan simpan daftar perubahan agar bisa dibalik. Jangan reset UFW atau flush ruleset. Gunakan mitigasi flood/anggaran trafik penyedia untuk UDP publik. Jaringan yang hanya mengizinkan TLS 443 mungkin tidak bisa mengakses relay ini; jangan iklankan `turns:` tanpa listener, sertifikat dan pengujian terpisah.

`guard` **hanya mencetak** tabel nft. Aktivasi yang disetujui memasang `nova-media-guard.service`, mengganti hanya tabel `inet nova_together` secara atomik. Ini menolak akses eksternal ke 8188/rentang relay, membatasi UDP relay berdasarkan UID, IP dan port SFU, serta memblokir ICE Janus ke alamat internal umum kecuali relay. Tabel ini bukan izin ingress UFW. Jangan menaruh workload lain pada UID/port tersebut. Karena NAT, Janus [mengiklankan kandidat publik dan privat](https://github.com/meetecho/janus-gateway/blob/v1.4.7/conf/janus.jcfg.sample.in) dengan ICE penuh. coturn menolak semua peer kecuali `LOCAL`; uji koneksi jalur kandidat privat pada perangkat relay-only. Jangan longgarkan ACL jika jalur itu gagal.

```sh
# Pada staging terisolasi saja; PEERS, ROOMS dan QUALITY adalah target pengujian, bukan batas produksi.
APPROVE=--approve-media-guard-and-restarts
NOVA_ISOLATED_STAGING=1 "$NODE" tool/together/deploy.cjs staging \
  "$DEVICE" "$LOCAL" "$PUBLIC" "$IMAGE" "$PEERS" "$ROOMS" "$QUALITY" "$APPROVE"
```

Konfigurasi per rilis berada di `/etc/nova-together/release-*` (root 0700). `current` berpindah secara atomik. File masing-masing container 0440 dengan grup khusus, mount baca-saja. Kontainer menggunakan host networking, UID berbeda, tanpa capabilities, limit proses dan memori (Janus 192 MiB, TURN 96 MiB); ini pagar awal, bukan kapasitas terjamin. Secret acak 32 byte berbeda dibuat di VPS dan dipakai ulang saat konfigurasi berubah. `nova-nchat.service.d/90-together.conf` menunjuk `EnvironmentFile=/etc/nova-nchat/together` (target 0600). Variabel: `NOVA_JANUS_URL`, `NOVA_JANUS_SECRET`, `NOVA_JANUS_ADMIN_KEY`, `NOVA_TURN_SECRET`, `NOVA_TURN_URLS` (UDP,TCP), `NOVA_STUN_URLS`, `NOVA_ROOM_MAX_PARTICIPANTS` (2–12), `NOVA_ROOM_MAX_CONCURRENT` (1–256), `NOVA_ROOM_MAX_QUALITY` (0–4). Kuota relay: 8 alokasi per user dan total `4 × PEERS × ROOMS + 16` ≤4.000 untuk reconnect. Jangan mengirim file env ke Flutter atau menyalinnya antarhost. Pertahankan `NOVA_ROOM_CREATE=moderators` di drop-in kebijakan terpisah jika diperlukan. Rerun identik melakukan pemeriksaan tanpa restart.

## Ukur dengan ruang nyata

1. Ukur kapasitas berkelanjutan dua arah pada tautan staging yang diizinkan, misalnya `iperf3 -c "$TEST_ENDPOINT" -t 15` lalu `iperf3 -c "$TEST_ENDPOINT" -R -t 15` ke endpoint sendiri. Jangan lakukan di produksi. `BUDGET_MBPS` adalah nilai terendah **terukur** (Mbps desimal, dibulatkan ke bawah) setelah menyisihkan kebutuhan layanan lain dan batas provider kedua host. Dokumentasikan tanggal, metode, biaya dan hasil; sampler tidak mengukur kecepatan maksimum ISP.
2. Mulai dari dua peserta, satu ruang dan profil 0. Uji bertahap 0/360p15, 1/480p24, 2/720p30, 3/1080p30, 4/1080p60. Semua peserta harus benar-benar menerbitkan audio/video, menerima track lain dan menjaga layar aktif. Contoh perkiraan batas trafik keluar SFU: `ROOMS × PEERS × (PEERS − 1) × bitrate` sebelum overhead. Ini bukan hasil uji. Ukur lagi dengan screen share bergerak, tampilan grid terpadat, relay-only UDP, relay-only TCP dan Watch Together. Pastikan statistik WebRTC menunjukkan bitrate/resolusi/FPS, candidate pair, penerimaan track, RTT, loss dan jitter yang wajar; jangan meloloskan profil Ultra yang diam-diam turun kualitas. Periksa jumlah frame yang di-decode, suara dua arah dan sinkronisasi dengan beberapa akun nyata.
3. Setelah stabil, jalankan pada staging. Sampler membuat sesi Janus sementara, memanggil `list` dengan kunci plugin dan `listparticipants`, lalu menghancurkan sesinya sendiri. Tidak membuat atau memodifikasi ruang, mengirim media atau menyimpan identitas. Hanya publisher aktif pada `Nova Together` dihitung. Ruang lain dengan peserta membatalkan hasil. Simpan setiap skenario secara terpisah.

```sh
"$NODE" tool/together/monitor.cjs trial "$DEVICE" 120 "$BUDGET_MBPS" > trial.json
```

4. Exit nonnol berarti jangan promosi. Perlu ≥60 sampel dan ≥60 detik dengan seluruh ruang penuh pada setiap sampel, CPU ≤75%, RAM tersedia ≥256 MiB, swap ≤50%, tanpa penambahan drop/error NIC, RX dan TX positif dan masing-masing ≤70% anggaran. Laporan menyertakan min/p95/maks dan sampel per interval. Tinjau `podman stats --no-stream`, health gateway, restart/OOM, statistik WebRTC dan biaya egress; jangan lanjut bila terjadi kegagalan meskipun syarat numerik terpenuhi. Ulang pada beban latar realistis. Turunkan target dan ukur kembali, jangan mengekstrapolasi dari idle. Bukti JSON adalah artefak operator tepercaya, **bukan** bukti kriptografis atau pengganti QA. Batas indikatif ini dapat diturunkan operator, bukan dilampaui tanpa uji baru.
5. Setelah semua skenario lolos, pindahkan laporan beban terberat secara privat ke produksi, root-owned dan tidak writable oleh group/other. Pastikan host, link, aplikasi dan beban setara, NTP benar, profil dan kuota sama, image ID sama, laporan berusia <7 hari, serta staging tidak lebih besar dari produksi. Jalankan preflight ulang sebelum membuka akses. `APPROVE` harus diatur terpisah pada host produksi setelah review.

```sh
"$NODE" tool/together/deploy.cjs production \
  "$DEVICE" "$LOCAL" "$PUBLIC" "$IMAGE" "$PEERS" "$ROOMS" "$QUALITY" "$TRIAL_JSON" "$APPROVE"
```

## Operasi, kegagalan dan rollback

Periksa `systemctl status nova-janus nova-turn nova-together-check.timer`, `journalctl -u nova-together-check.service --since '-10 min'`, `systemctl --failed` serta `nft list table inet nova_together`. Timer tiap dua menit memeriksa gateway, listener, Janus autentik, ruang privat, STUN Binding dan tantangan 401 pada TURN Allocate tanpa kredensial. Tidak memverifikasi jalur publik atau alokasi berhasil; lakukan panggilan eksternal relay-only sungguhan sebelum rollout. Hubungkan status failed, tidak ada sampel >5 menit, kenaikan inventaris sesudah semua ruang ditutup, restart/OOM, swap, CPU dan egress ke alarm operator. Jangan mengaktifkan restart otomatis gateway berdasarkan kegagalan media. Uji ulang setelah reboot dan perubahan firewall.

Aktivasi mencetak lokasi rilis sebelumnya tanpa secret. Bila pemeriksaan lokal sesudah pergantian gagal, installer mencoba memulihkan rilis sebelumnya; tetap periksa gateway dan journal. Bila uji perangkat gagal, tutup akses publik media dulu, lalu gunakan lokasi yang dicetak atau `off` pada pemasangan pertama:

```sh
"$NODE" tool/together/deploy.cjs rollback "$PREVIOUS" "$APPROVE"
```

`off` menghentikan layanan terkelola, melepas symlink dan drop-in miliknya, me-restart gateway dan menghapus hanya tabel `inet nova_together`. Balikkan aturan cloud/UFW yang ditambahkan melalui prosedur operator. Simpan image, Node dan rilis cadangan hingga masa rollback habis. Untuk rotasi setelah insiden, isolasi ingress, rollback `off`, buat rilis baru dari artefak bersih dan ulangi validasi; jangan pulihkan secret lama. Hapus rilis sensitif sesuai kebijakan retensi. Bila proses mati saat aktivasi, periksa target `current`, unit dan jurnal dari konsol; installer menolak konflik atau symlink sebagian alih-alih menimpa berkas tak dikenal.

## Bukti operasional dan batas pengukuran

- Lulus: `node --check` untuk alat `.cjs`, tiga kasus `node --test tool/together/capacity.test.cjs`, baseline singkat macOS, dan rendering guard tanpa menerapkan aturan.
- Image `tool/together/Containerfile` berhasil dibangun di Linux terisolasi. Janus 1.4.7 (`48798c2b`) berjalan non-root dengan filesystem baca-saja dan tanpa capability tambahan. Dua penerbit dan dua subscription multistream WebRTC tersambung. Penerima pertama mendekode 144 frame audio dan 21 video, penerima kedua 132 audio dan 28 video. Moderasi mikrofon berhasil. Probe yang sama dengan alat operasi melihat satu ruang berisi dua publisher, serta nol ruang pada pemeriksaan kosong. Angka ini membuktikan aliran media, bukan FPS, latensi, atau kapasitas.
- Coturn lab menerima alokasi terautentikasi melalui UDP dan TCP. Ini belum membuktikan jalur relay-only melalui NAT publik, firewall VPS atau listener coturn dalam image produksi.
- **Gateway aktif, media belum aktif.** Rilis gateway `together-D1oAp29k` lulus pemeriksaan dependensi, manifest, health dan otorisasi. Salinan sebelumnya `nova-library-5Srz0Yai` dipertahankan untuk rollback. Jangan memulihkan snapshot lama di atas rilis operator lain. Sebelum rollback, pegang lock `/run/lock/nova-updates.lock`, cocokkan symlink dan direktori proses dengan rilis target, lalu uji ulang health, registrasi, manifest dan billing. Penggantian gateway tidak memerlukan perubahan nginx atau migrasi manual.
- `deploy.cjs preflight` pada VPS menolak aktivasi media: 2 vCPU, 500,38 MiB tersedia, swap 99,999% terpakai dan 16.172 MiB ruang disk tersedia. Sampel berikutnya selama 60,08 detik di `eth0` (60 interval, tanpa beban sintetis) menunjukkan 484,05–497,38 MiB tersedia, swap minimal 99,996%, CPU p95 7,61% dan puncak 21,21%, RX/TX p95 0,120/0,078 Mbps serta nol drop. Ini penggunaan aktual, bukan kapasitas sambungan.
- `nft --check` menerima sintaks aturan pada VPS. Tidak ada aturan yang diterapkan, port yang dibuka, atau layanan Janus/TURN yang diaktifkan. Kapasitas peserta, kualitas dan jumlah ruang bersamaan belum disertifikasi. Uji systemd/Podman, beban serentak, relay eksternal, alarm dan pemulihan pada staging dengan kapasitas setara sebelum promosi. Jangan menurunkan batas penerimaan agar pengujian lolos.
