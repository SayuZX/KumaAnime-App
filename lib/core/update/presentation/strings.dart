part of 'update_center.dart';

extension UpdateStrings on AppLocalizations {
  bool get _id => localeName == 'id';

  String get updateCenter => _id ? 'Pusat Pembaruan' : 'Update Center';
  String get updateCenterDetail => _id
      ? 'Nova, Nova World, dan paket tambahan'
      : 'Nova, Nova World and additional packs';
  String get updateChannel => _id ? 'Kanal rilis' : 'Release channel';
  String updateChannelName(String channel) => switch (channel) {
    'internal' => _id ? 'Pengembangan internal' : 'Internal development',
    'beta' => 'Beta',
    'nightly' => 'Nightly',
    'stable' => _id ? 'Stabil' : 'Stable',
    _ => channel,
  };

  String get updatePacks => _id ? 'Modul dan unduhan' : 'Modules and downloads';
  String get updateInstalled => _id ? 'Modul terpasang' : 'Installed modules';
  String get updateResources => _id ? 'Kelola sumber daya' : 'Resource manager';
  String get updateAvailable =>
      _id ? 'Pembaruan tersedia' : 'Available updates';
  String get updateHistory => _id ? 'Riwayat pembaruan' : 'Update history';
  String get updateChannelWarning => _id
      ? 'Mengganti kanal akan membatalkan unduhan pembaruan dan menghapus paket aplikasi yang belum dipasang.'
      : 'Switching channels cancels update downloads and removes any pending app installer.';
  String get updatePreferences =>
      _id ? 'Preferensi pembaruan' : 'Update preferences';
  String get updateHighlights => _id ? 'Yang baru' : 'What’s new';
  String get updateAll => _id ? 'Perbarui semua' : 'Update all';
  String get updateNow => _id ? 'Perbarui sekarang' : 'Update now';
  String get updateLater => _id ? 'Ingatkan nanti' : 'Remind me later';
  String get updateRequired => _id ? 'Pembaruan wajib' : 'Update required';
  String get updateRequiredReason => _id
      ? 'Versi Nova ini tidak lagi didukung. Perbarui untuk melanjutkan.'
      : 'This version of Nova is no longer supported. Update to continue.';
  String get updateDetails => _id ? 'Detail modul' : 'Module details';
  String get updateLatest => _id ? 'Versi terbaru' : 'Latest version';
  String get updateCurrent => _id ? 'Versi terpasang' : 'Installed version';
  String get updateMinimum => _id ? 'Versi minimum Nova' : 'Requires Nova';
  String get updateMaximum =>
      _id ? 'Versi maksimum Nova' : 'Maximum Nova version';
  String get updateDependencies =>
      _id ? 'Paket yang diperlukan' : 'Required packs';
  String get updateChecksums =>
      _id ? 'Sidik berkas SHA-256' : 'SHA-256 checksums';
  String get updateRestore => _id ? 'Pulihkan' : 'Restore';
  String get updateStorage => _id ? 'Ruang terpakai' : 'Storage used';
  String get updateFree => _id ? 'Ruang tersedia' : 'Free space';
  String get updateSize => _id ? 'Ukuran unduhan' : 'Download size';
  String _externalUpdate(String source) => source == 'play'
      ? (_id ? 'Buka Google Play' : 'Open Google Play')
      : (_id ? 'Perbarui di situs Nova' : 'Update on Nova website');
  String _apkBuild(String code) =>
      _id ? 'Build Android $code' : 'Android build $code';
  String get _fullApk => _id ? 'APK lengkap' : 'Full APK';
  String get _downloadFull => _id ? 'Unduh APK lengkap' : 'Download full APK';
  String get _redownload => _id ? 'Unduh ulang patch' : 'Redownload patch';
  String get _localPatch => _id ? 'Pasang patch lokal' : 'Install local patch';
  String get _targetVersion => _id ? 'Versi tujuan' : 'Target version';
  String get _localHint => _id
      ? 'Pilih berkas .patch dari situs resmi Nova.'
      : 'Choose a .patch file from the official Nova website.';
  String get _apply => _id ? 'Terapkan patch' : 'Apply patch';
  String get _stageForImport =>
      _id ? 'Memeriksa berkas .patch…' : 'Checking the .patch file…';
  String get _confirmPatch => _id
      ? 'Nova akan membuat dan memverifikasi APK baru. Android akan meminta izin sebelum memasangnya.'
      : 'Nova will rebuild and verify the APK. Android will ask before installing it.';
  String get _ready => _id ? 'Siap dipasang' : 'Ready to install';
  String _patchType(int steps) => steps > 1
      ? (_id ? '$steps patch bertahap' : '$steps incremental patches')
      : (_id ? 'Patch inkremental' : 'Incremental patch');
  String _downloadLabel(ModuleState m) {
    if (m.patchCount > 0) {
      final label = _id ? 'Unduh patch' : 'Download patch';
      return '$label · ${_bytes(m.downloadSize)}';
    }
    return m.fullSize > 0 ? _downloadFull : updateNow;
  }

  String _savings(int full, int patch) {
    final saved = full - patch;
    final percent = saved * 100 / full;
    final rounded = percent >= 99.95 ? '>99.9' : percent.toStringAsFixed(1);
    final value = _id ? rounded.replaceFirst('.', ',') : rounded;
    return '${_id ? 'Hemat' : 'Save'} ${_bytes(saved)} · $value%';
  }

  String _stage(ModuleState m) {
    if (m.id != 'core') return updateState(m.status);
    final stage = switch (m.status) {
      UpdateStatus.restartRequired => 'ready',
      UpdateStatus.success => 'complete',
      UpdateStatus.installing => 'installing',
      UpdateStatus.downloading =>
        m.patchStage ?? (m.patchCount > 0 ? 'downloading' : null),
      UpdateStatus.verifying || UpdateStatus.queued => m.patchStage,
      _ => null,
    };
    return switch (stage) {
      'preparing' => _id ? 'Menyiapkan pembaruan' : 'Preparing update',
      'downloading' when m.patchCount > 0 =>
        _id ? 'Mengunduh patch' : 'Downloading patch',
      'downloading' => _id ? 'Mengunduh APK' : 'Downloading APK',
      'verifyingPatch' => _id ? 'Memverifikasi patch' : 'Verifying patch',
      'applying' => _id ? 'Menerapkan patch' : 'Applying patch',
      'rebuilding' => _id ? 'Membuat ulang aplikasi' : 'Rebuilding application',
      'verifyingApk' =>
        _id ? 'Memverifikasi aplikasi' : 'Verifying application',
      'ready' => _ready,
      'installing' => _id ? 'Memasang pembaruan' : 'Installing update',
      'complete' => _id ? 'Pembaruan selesai' : 'Update complete',
      _ => updateState(m.status),
    };
  }

  String get updateChecked => _id ? 'Terakhir dicek' : 'Last checked';
  String get updateNever => _id ? 'Belum dicek' : 'Not checked yet';
  String get updateDate => _id ? 'Tanggal rilis' : 'Release date';
  String get updateRemove => _id ? 'Hapus paket' : 'Remove pack';
  String get updateRollback =>
      _id ? 'Pulihkan versi sebelumnya' : 'Restore previous version';
  String get updateRemoveBody => _id
      ? 'Kamu perlu mengunduh paket ini lagi untuk memakainya. Data akun dan progres permainan tetap tersimpan.'
      : 'You’ll need to download this pack again to use it. Your account and game progress will be kept.';
  String get updateClear =>
      _id ? 'Hapus cache pembaruan' : 'Clear update cache';
  String get updateClearBody => _id
      ? 'Hapus berkas unduhan sementara. Paket terpasang dan data pribadi tidak dihapus.'
      : 'Delete temporary download files. Installed packs and personal data will be kept.';
  String get updateEmpty =>
      _id ? 'Belum ada paket terpasang.' : 'No packs installed yet.';
  String get updateNoHistory =>
      _id ? 'Belum ada riwayat pembaruan.' : 'No update history yet.';
  String get updateNoNotes =>
      _id ? 'Belum ada catatan rilis.' : 'No release notes yet.';
  String get updateNoPacks => _id
      ? 'Tidak ada paket yang tersedia di kanal ini.'
      : 'No packs available on this channel.';
  String get updateNotInstalled => _id ? 'Belum terpasang' : 'Not installed';
  String get updateRequiredPacks =>
      _id ? 'Wajib untuk bermain' : 'Required to play';
  String get updateOptionalPacks => _id ? 'Paket opsional' : 'Optional packs';
  String get updateGraphics => _id ? 'Kualitas grafis' : 'Graphics quality';
  String get updatePlay => _id ? 'Masuk ke Nova World' : 'Enter Nova World';
  String get updateWorld => _id ? 'Unduh untuk bermain' : 'Download to play';
  String get updateWorldReady => _id ? 'Siap dimainkan' : 'Ready to play';
  String get updateWorldHint => _id
      ? 'Unduh peta dan aset saat ingin bermain.'
      : 'Download maps and assets when you want to play.';
  String get updateAutoCheck =>
      _id ? 'Cek pembaruan otomatis' : 'Check for updates automatically';
  String get updateAutoDownload => _id
      ? 'Unduh pembaruan sumber daya otomatis'
      : 'Download resource updates automatically';
  String get updateAutoOptional =>
      _id ? 'Perbarui modul opsional otomatis' : 'Auto-update optional modules';
  String get updateMobileData =>
      _id ? 'Izinkan data seluler' : 'Allow mobile data';
  String get updateCharging =>
      _id ? 'Hanya saat mengisi daya' : 'Only while charging';
  String get updateBackground =>
      _id ? 'Unduh di latar belakang' : 'Background downloads';
  String get updateNotifications =>
      _id ? 'Notifikasi pembaruan' : 'Update notifications';

  String updateModuleName(String id) =>
      UpdateController.instance.installedResources?.labels[localeName]?[id] ??
      switch (id) {
        'core' => _id ? 'Aplikasi Nova' : 'Nova application',
        'world' => 'Nova World',
        'world.maps' => _id ? 'Peta dunia' : 'World maps',
        'world.assets' => _id ? 'Aset dunia' : 'World assets',
        'world.characters' => _id ? 'Model karakter' : 'Character models',
        'world.environment' => _id ? 'Lingkungan' : 'Environment',
        'world.textures' => _id ? 'Tekstur' : 'Textures',
        'world.audio' => 'Audio',
        'world.animations' => _id ? 'Animasi' : 'Animations',
        'world.monsters' => _id ? 'Monster' : 'Monsters',
        'world.buildings' => _id ? 'Bangunan' : 'Buildings',
        'world.equipment' => _id ? 'Peralatan' : 'Equipment',
        'world.regions' => _id ? 'Wilayah tambahan' : 'Additional regions',
        'world.hd' => _id ? 'Tekstur HD' : 'HD textures',
        'avatar' => _id ? 'Dekorasi avatar' : 'Avatar decorations',
        'effects' => epProfileEffects,
        'nameplates' => epNameplate,
        'stickers' => _id ? 'Paket stiker' : 'Sticker packs',
        'themes' => _id ? 'Tema musiman' : 'Seasonal themes',
        'music' => _id ? 'Sumber daya musik' : 'Music resources',
        'nchat' => _id ? 'Sumber daya NChat' : 'NChat resources',
        'localization' => _id ? 'Paket bahasa' : 'Language packs',
        'content' => _id ? 'Konten tambahan' : 'Additional content',
        _ => id,
      };

  String updateState(UpdateStatus status) => switch (status) {
    UpdateStatus.current => _id ? 'Sudah terbaru' : 'Up to date',
    UpdateStatus.available => updAvailableBadge,
    UpdateStatus.checking => updChecking,
    UpdateStatus.queued => offlineQueued,
    UpdateStatus.downloading => offlineRunning,
    UpdateStatus.paused => offlinePaused,
    UpdateStatus.verifying => _id ? 'Memverifikasi' : 'Verifying',
    UpdateStatus.installing => _id ? 'Memasang' : 'Installing',
    UpdateStatus.restartRequired =>
      _id ? 'Perlu mulai ulang' : 'Restart required',
    UpdateStatus.success => _id ? 'Pembaruan berhasil' : 'Update successful',
    UpdateStatus.failed => _id ? 'Pembaruan gagal' : 'Update failed',
    UpdateStatus.incompatible =>
      _id ? 'Versi tidak kompatibel' : 'Incompatible version',
  };

  String updateError(String error) => switch (error) {
    'offline' =>
      _id ? 'Periksa koneksi internet.' : 'Check your internet connection.',
    'storage' =>
      _id
          ? 'Ruang tidak cukup. Kosongkan penyimpanan lalu coba lagi.'
          : 'Free up some storage, then try again.',
    'wifi' => _id ? 'Menunggu Wi-Fi.' : 'Waiting for Wi-Fi.',
    'charging' => _id ? 'Menunggu pengisi daya.' : 'Waiting for power.',
    'verification' =>
      _id
          ? 'Verifikasi gagal. Paket tidak dipasang.'
          : 'Verification failed. The package was not installed.',
    'patch' =>
      _id
          ? 'Patch tidak dapat diterapkan. Pilih patch yang sesuai dengan versi Nova ini atau unduh APK lengkap.'
          : 'Could not apply the patch. Choose a patch for this version of Nova or download the full APK.',
    'cancelled' => _id ? 'Pemasangan dibatalkan.' : 'Installation cancelled.',
    'incompatible' => updateState(UpdateStatus.incompatible),
    'unauthorized' =>
      _id
          ? 'Akses ditolak. Pilih kanal lain.'
          : 'Access denied. Choose another channel.',
    'installPermission' =>
      _id
          ? 'Di Setelan Android, cari “Instal aplikasi tidak dikenal”. Pilih Nova, aktifkan “Izinkan dari sumber ini”, lalu coba lagi.'
          : 'In Android settings, find “Install unknown apps”. Select Nova, enable “Allow from this source”, then retry.',
    'installBlocked' =>
      _id
          ? 'Android memblokir pemasangan. Periksa pembatasan perangkat atau hubungi administrator.'
          : 'Android blocked installation. Check device restrictions or contact your administrator.',
    'installConflict' =>
      _id
          ? 'Paket ini bentrok dengan aplikasi yang terpasang. Gunakan sumber instalasi awal tanpa menghapus Nova.'
          : 'This package conflicts with an installed app. Update from the original source without uninstalling Nova.',
    'installIncompatible' =>
      _id
          ? 'Paket ini tidak cocok dengan perangkat atau versi Android kamu.'
          : 'This package is incompatible with your device or Android version.',
    'installInvalid' =>
      _id
          ? 'Android menolak format paket ini. Gunakan APK lengkap yang sesuai untuk perangkatmu.'
          : 'Android rejected this package format. Use the full APK for your device.',
    'install' =>
      _id
          ? 'Android tidak dapat menyelesaikan pemasangan. Coba lagi tanpa menghapus Nova.'
          : 'Android couldn’t complete installation. Retry without uninstalling Nova.',
    'download' => usIssueDownloading,
    'background' =>
      _id
          ? 'Buka kembali Nova untuk melanjutkan.'
          : 'Return to Nova to resume.',
    'manifest' =>
      _id
          ? 'Daftar rilis tidak dapat diverifikasi.'
          : 'The release list could not be verified.',
    _ => updCheckFailed,
  };

  String _bytes(num bytes) {
    var size = bytes.toDouble();
    var unit = 0;
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    while (size >= 1024 && unit < units.length - 1) {
      size /= 1024;
      unit++;
    }
    final digits = unit > 0 && size < 100 && size != size.round() ? 1 : 0;
    final text = size.toStringAsFixed(digits);
    return '${_id ? text.replaceFirst('.', ',') : text} ${units[unit]}';
  }

  String _eta(Duration time) {
    final minutes = time.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = time.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = time.inHours > 0 ? '${time.inHours}:' : '';
    final clock = '$hours$minutes:$seconds';
    return _id ? '$clock lagi' : '$clock left';
  }
}
