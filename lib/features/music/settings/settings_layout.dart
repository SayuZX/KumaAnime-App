part of 'music_settings.dart';

typedef _Copy = (String, String);

extension on _Copy {
  String text(bool id) => id ? $2 : $1;
  bool matches(String query) =>
      $1.toLowerCase().contains(query) || $2.toLowerCase().contains(query);
}

enum _Category {
  appearance(
    ('Player Appearance', 'Tampilan pemutar'),
    (
      'Player style, colors, lyrics and mini player',
      'Gaya pemutar, warna, lirik, dan pemutar mini',
    ),
    AppIcons.paintBoard,
  ),
  playback(
    ('Audio & playback', 'Audio & pemutaran'),
    (
      'Speed, autoplay, sleep timer and last session',
      'Kecepatan, putar otomatis, pengatur tidur, dan sesi terakhir',
    ),
    AppIcons.playCircle,
  ),
  controls(
    ('Gestures & controls', 'Gestur & kontrol'),
    ('Swipes, double taps and haptics', 'Usapan, ketuk dua kali, dan getaran'),
    AppIcons.touch01,
  ),
  data(
    ('Data & storage', 'Data & penyimpanan'),
    (
      'Data saver, cache and listening history',
      'Penghemat data, cache, dan riwayat dengar',
    ),
    AppIcons.database,
  );

  const _Category(this.title, this.summary, this.icon);
  final _Copy title;
  final _Copy summary;
  final Object icon;
}

enum _Group {
  player(
    _Category.appearance,
    ('Player', 'Pemutar'),
    [
      _Setting.style,
      _Setting.dynamicColors,
      _Setting.fullBleed,
      _Setting.artworkScale,
      _Setting.artworkMotion,
      _Setting.compactMini,
    ],
  ),
  backdrop(
    _Category.appearance,
    ('Theme & background', 'Tema & latar'),
    [
      _Setting.syncTheme,
      _Setting.background,
      _Setting.blur,
      _Setting.animatedBackground,
    ],
  ),
  seek(
    _Category.appearance,
    ('Seek bar', 'Bilah waktu'),
    [_Setting.wavySeek, _Setting.scrubLyrics, _Setting.remainingTime],
  ),
  lyrics(
    _Category.appearance,
    ('Lyrics', 'Lirik'),
    [_Setting.lyricsScale, _Setting.centeredLyrics, _Setting.boldLyrics],
  ),
  playback(
    _Category.playback,
    ('Playback', 'Pemutaran'),
    [
      _Setting.speed,
      _Setting.autoplay,
      _Setting.resumeSession,
      _Setting.windDown,
    ],
  ),
  audio(
    _Category.playback,
    ('Audius', 'Audius'),
    [
      _Setting.normalize,
      _Setting.equalizer,
      _Setting.preloadNext,
      _Setting.crossfade,
      _Setting.skipSilence,
      _Setting.resumeOnFocus,
      _Setting.pauseOnDisconnect,
    ],
  ),
  swipes(
    _Category.controls,
    ('Swipes', 'Usapan'),
    [
      _Setting.swipeTracks,
      _Setting.swipeMinimize,
      _Setting.swipeQueue,
      _Setting.sensitivity,
    ],
  ),
  touch(
    _Category.controls,
    ('Touch & feedback', 'Sentuhan & umpan balik'),
    [_Setting.doubleTapFavorite, _Setting.haptics],
  ),
  network(
    _Category.data,
    ('Network usage', 'Penggunaan jaringan'),
    [_Setting.dataSaver, _Setting.wifiSaver, _Setting.meteredSaver],
  ),
  cache(
    _Category.data,
    ('Metadata cache', 'Cache metadata'),
    [_Setting.cacheLimit, _Setting.clearCache],
  ),
  history(
    _Category.data,
    ('History on this device', 'Riwayat di perangkat ini'),
    [_Setting.listenHistory, _Setting.clearHistory],
  );

  const _Group(this.category, this.title, this.settings);
  final _Category category;
  final _Copy title;
  final List<_Setting> settings;
}

enum _Setting {
  style(
    ('Player style', 'Gaya pemutar'),
    (
      'Choose a cover design or open the player with lyrics.',
      'Pilih desain sampul atau buka pemutar langsung dengan lirik.',
    ),
  ),
  fullBleed(
    ('Edge to edge', 'Selebar layar'),
    (
      'Fill the width in Classic and Minimal instead of using the artwork size.',
      'Gunakan lebar layar di Klasik dan Minimalis, bukan ukuran sampul.',
    ),
  ),
  artworkScale(('Artwork size', 'Ukuran sampul')),
  artworkMotion(('Animation style', 'Gaya animasi')),
  compactMini(('Compact mini player', 'Pemutar mini ringkas')),
  syncTheme(
    ('Follow Nova theme', 'Ikuti tema Nova'),
    (
      'Turn off to keep the player and music settings dark.',
      'Nonaktifkan agar pemutar dan pengaturan musik selalu gelap.',
    ),
  ),
  dynamicColors(
    ('Dynamic colors', 'Warna dinamis'),
    (
      'Use colors from the current cover art.',
      'Gunakan warna dari sampul lagu yang diputar.',
    ),
  ),
  background(('Player background', 'Latar pemutar')),
  blur(
    ('Artwork blur', 'Tingkat blur sampul'),
    (
      'Applies to the Blurred artwork background.',
      'Berlaku untuk latar Sampul buram.',
    ),
  ),
  animatedBackground(
    ('Animated background', 'Latar bergerak'),
    (
      'Animate the colors during playback. Respects reduced motion.',
      'Gerakkan warna saat lagu diputar. Mengikuti pengaturan kurangi gerakan.',
    ),
  ),
  lyricsScale(('Lyrics text size', 'Ukuran teks lirik')),
  centeredLyrics(('Center lyrics', 'Ratakan lirik ke tengah')),
  boldLyrics(('Bold lyrics', 'Tebalkan lirik')),
  wavySeek(('Wavy seek bar', 'Bilah waktu bergelombang')),
  scrubLyrics((
    'Preview lyrics while seeking',
    'Pratinjau lirik saat menggeser waktu',
  )),
  remainingTime(('Show time remaining', 'Tampilkan sisa waktu')),
  windDown(
    ('Sleep timer fade-out', 'Redupkan suara saat pengatur tidur berakhir'),
    (
      'Lower the volume before playback stops.',
      'Turunkan volume sebelum pemutaran berhenti.',
    ),
  ),
  normalize(
    ('Volume normalization', 'Normalisasi volume'),
    (
      'Balance loud and quiet passages during playback.',
      'Seimbangkan bagian yang keras dan pelan saat diputar.',
    ),
  ),
  crossfade(
    ('Crossfade', 'Transisi silang'),
    (
      'Overlap compatible Audius tracks when playing in sequence.',
      'Tumpang tindihkan audio lagu Audius yang kompatibel saat diputar berurutan.',
    ),
  ),
  preloadNext(
    ('Preload next song', 'Pramuat lagu berikutnya'),
    (
      'Buffer up to 3 seconds ahead for gapless playback on compatible tracks.',
      'Siapkan hingga 3 detik audio untuk pemutaran tanpa jeda pada lagu yang kompatibel.',
    ),
  ),
  resumeOnFocus(
    ('Resume after interruption', 'Lanjut setelah interupsi'),
    (
      'Resume interrupted audio after watching. On Android, also resume when audio focus returns.',
      'Lanjutkan audio setelah selesai menonton. Di Android, lanjutkan juga saat fokus audio kembali.',
    ),
  ),
  speed(('Playback speed', 'Kecepatan pemutaran')),
  autoplay(
    ('Autoplay', 'Putar otomatis'),
    (
      'Play related songs when the queue runs out.',
      'Putar lagu terkait saat antrean habis.',
    ),
  ),
  resumeSession(
    ('Resume last session', 'Lanjutkan sesi terakhir'),
    (
      'Restore your queue and playback position when you reopen the app.',
      'Pulihkan antrean dan posisi pemutaran saat aplikasi dibuka kembali.',
    ),
  ),
  skipSilence(
    ('Skip silence', 'Lewati senyap'),
    ('Skip quiet gaps in tracks.', 'Lewati bagian lagu yang hening.'),
  ),
  pauseOnDisconnect(
    ('Pause when headphones disconnect', 'Jeda saat headphone terputus'),
    (
      'Pause before audio switches to the speaker.',
      'Jeda sebelum audio beralih ke speaker.',
    ),
  ),
  equalizer(
    ('Equalizer', 'Ekualiser'),
    (
      'Open Android audio effects for Audius.',
      'Buka efek audio Android untuk Audius.',
    ),
  ),
  swipeTracks(
    ('Swipe to change songs', 'Usap untuk mengganti lagu'),
    (
      'Swipe left for the next song or right for the previous one.',
      'Usap ke kiri untuk lagu berikutnya atau ke kanan untuk lagu sebelumnya.',
    ),
  ),
  swipeMinimize(
    ('Swipe down to minimize', 'Usap ke bawah untuk mengecilkan'),
    (
      'On the mini player, swipe down to stop playback.',
      'Pada pemutar mini, usap ke bawah untuk menghentikan pemutaran.',
    ),
  ),
  swipeQueue((
    'Swipe up to open the queue',
    'Usap ke atas untuk membuka antrean',
  )),
  sensitivity(
    ('Gesture sensitivity', 'Sensitivitas gestur'),
    (
      'Higher values need a shorter swipe.',
      'Makin tinggi nilainya, makin pendek usapan yang dibutuhkan.',
    ),
  ),
  doubleTapFavorite(
    ('Double tap to favorite', 'Ketuk dua kali untuk memfavoritkan'),
    (
      'Double tap the song info to add or remove a favorite.',
      'Ketuk dua kali info lagu untuk menambah atau menghapusnya dari favorit.',
    ),
  ),
  haptics(('Haptic feedback', 'Getaran saat disentuh')),
  dataSaver(
    ('Data saver', 'Penghemat data'),
    (
      'Load less metadata and smaller thumbnails on all networks, including Wi-Fi. Audio and video quality stay the same.',
      'Muat lebih sedikit metadata dan gambar mini yang lebih kecil di semua jaringan, termasuk Wi-Fi. Kualitas audio dan video tidak berubah.',
    ),
  ),
  wifiSaver(
    ('Save on Wi-Fi', 'Hemat di Wi-Fi'),
    (
      'Use less metadata on Wi-Fi even if the connection is unmetered.',
      'Batasi metadata di Wi-Fi, termasuk jaringan tanpa batas kuota.',
    ),
  ),
  meteredSaver(
    (
      'Save on mobile and metered networks',
      'Hemat di data seluler dan jaringan berkuota',
    ),
    (
      'Reduce metadata and thumbnail data on mobile and other metered connections even when Data saver is off.',
      'Batasi metadata dan gambar mini di jaringan seluler dan jaringan berkuota lain meski Penghemat data nonaktif.',
    ),
  ),
  cacheLimit(
    ('Cache limit', 'Batas cache'),
    (
      'Maximum number of saved metadata entries, not audio or video files.',
      'Jumlah maksimum entri metadata yang disimpan, bukan berkas audio atau video.',
    ),
  ),
  clearCache(('Clear cache', 'Hapus cache')),
  listenHistory(
    ('Listening history', 'Riwayat dengar'),
    (
      'Save recently played songs and play counts on this device.',
      'Simpan lagu yang baru diputar dan jumlah pemutarannya di perangkat ini.',
    ),
  ),
  clearHistory(('Clear listening history', 'Hapus riwayat dengar'));

  const _Setting(this.title, [this.summary]);
  final _Copy title;
  final _Copy? summary;

  bool matches(String query) {
    if (title.matches(query) || (summary?.matches(query) ?? false)) return true;
    return switch (this) {
      _Setting.style => _styles.values.any((label) => label.matches(query)),
      _Setting.artworkMotion => _motions.any((label) => label.matches(query)),
      _Setting.background => _backgrounds.values.any(
        (label) => label.matches(query),
      ),
      _ => false,
    };
  }
}

const _motions = <_Copy>[
  ('Off', 'Nonaktif'),
  ('Gentle', 'Lembut'),
  ('Expressive', 'Ekspresif'),
];

const _styles = <MusicPlayerStyle, _Copy>{
  MusicPlayerStyle.classic: ('Classic', 'Klasik'),
  MusicPlayerStyle.vinyl: ('Vinyl', 'Piringan hitam'),
  MusicPlayerStyle.lyricsFirst: ('Lyrics first', 'Utamakan lirik'),
  MusicPlayerStyle.minimal: ('Minimal', 'Minimalis'),
  MusicPlayerStyle.cassette: ('Cassette', 'Kaset'),
  MusicPlayerStyle.halo: ('Halo', 'Cincin cahaya'),
  MusicPlayerStyle.polaroid: ('Polaroid', 'Polaroid'),
};

const _backgrounds = <MusicBackgroundStyle, _Copy>{
  MusicBackgroundStyle.mesh: ('Mesh glow', 'Pendar warna'),
  MusicBackgroundStyle.blur: ('Blurred artwork', 'Sampul buram'),
  MusicBackgroundStyle.gradient: ('Gradient', 'Gradasi'),
  MusicBackgroundStyle.amoled: ('AMOLED black', 'Hitam AMOLED'),
};
