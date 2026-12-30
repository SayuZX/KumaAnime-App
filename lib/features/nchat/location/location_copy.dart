import 'package:kumaanime/l10n/generated/app_localizations.dart';

extension LocationCopy on AppLocalizations {
  bool get _id => localeName == 'id';
  String get liveTitle => _id ? 'Lokasi terkini' : 'Live location';
  String get liveAction =>
      _id ? 'Bagikan lokasi terkini' : 'Share live location';
  String get liveStop => _id ? 'Berhenti berbagi' : 'Stop sharing';
  String get liveEnded =>
      _id ? 'Berbagi lokasi selesai' : 'Location sharing ended';
  String get liveStale =>
      _id ? 'Lokasi terakhir diketahui' : 'Last known location';
  String get liveRemoteStopFailed => _id
      ? 'Sesi di perangkat lain belum dihentikan.'
      : 'Couldn’t stop sharing on the other device.';
  String get liveOffline => _id
      ? 'Pembaruan dihentikan di perangkat ini. Coba lagi untuk mencabut akses sekarang, atau akses berakhir otomatis dalam 2 menit.'
      : 'Updates stopped on this device. Retry to end access now, or it expires automatically within 2 minutes.';
  String get liveBusy => _id
      ? 'Hentikan sesi aktif sebelum berbagi lagi.'
      : 'Stop your active share before starting another.';
  String get liveFailed => _id
      ? 'Tidak dapat berbagi lokasi. Periksa koneksi dan izin.'
      : 'Couldn’t share your location. Check your connection and permissions.';
  String get liveNotifications => _id
      ? 'Izinkan notifikasi agar tombol berhenti selalu tersedia.'
      : 'Allow notifications so you can always stop sharing.';
  String get liveChanged => _id
      ? 'Anggota berubah. Buka kembali lokasi untuk meninjau penerima.'
      : 'Membership changed. Reopen location to review recipients.';
  String get liveAudience => _id ? 'Siapa yang dapat melihat' : 'Who can view';
  String get liveRevoke => _id ? 'Cabut akses' : 'Revoke access';
  String get liveCustom =>
      _id ? 'Durasi khusus (1–480 menit)' : 'Custom duration (1–480 minutes)';
  String get liveOnlyOpen => _id
      ? 'Berbagi berhenti saat Nova masuk ke latar belakang.'
      : 'Sharing stops when Nova goes into the background.';
  String get liveBackground => _id
      ? 'Nova akan memperbarui lokasi meski aplikasi di latar belakang. Hentikan kapan saja dari notifikasi atau obrolan.'
      : 'Nova will update your location even in the background. Stop anytime from the notification or chat.';
  String get liveOneTime =>
      _id ? 'Satu titik saja, tanpa pembaruan.' : 'One pin only, no updates.';
  String get locationSearch =>
      _id ? 'Cari tempat atau koordinat' : 'Search places or coordinates';
  String get locationNearby =>
      _id ? 'Tempat di sekitar pin' : 'Places near this pin';
  String get locationManual =>
      _id ? 'Pilih lokasi secara manual' : 'Select location manually';
  String get locationCurrent =>
      _id ? 'Kirim lokasi saat ini' : 'Send current location';
  String get locationPin =>
      _id ? 'Kirim pin yang dipilih' : 'Send selected pin';
  String get locationFull =>
      _id ? 'Buka peta layar penuh' : 'Open full-screen map';
  String get locationTheme => _id ? 'Ubah tema peta' : 'Change map theme';
  String get locationZoomIn => _id ? 'Perbesar' : 'Zoom in';
  String get locationZoomOut => _id ? 'Perkecil' : 'Zoom out';
  String get locationSearchFailed => _id
      ? 'Pencarian tempat tidak tersedia. Masukkan lintang, bujur atau geser peta.'
      : 'Place search unavailable. Enter latitude, longitude or move the map.';
  String get locationContact => _id ? 'Kontak' : 'Contact';
  String locationTo(String name) => _id ? 'Kepada $name' : 'To $name';
  String locationGroup(String name, int count) =>
      _id ? '$name · $count penerima' : '$name · $count recipients';
  String liveMinutes(int minutes) => minutes % 60 == 0
      ? (_id
            ? '${minutes ~/ 60} jam'
            : '${minutes ~/ 60} ${minutes == 60 ? 'hour' : 'hours'}')
      : (_id ? '$minutes menit' : '$minutes min');
  String liveUpdated(String time) => _id ? 'Diperbarui $time' : 'Updated $time';
  String liveRemaining(String time) => _id ? 'Sisa $time' : '$time left';
}
