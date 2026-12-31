import 'package:kumaanime/l10n/generated/app_localizations.dart';

extension StandingCopy on AppLocalizations {
  bool get _id => localeName == 'id';

  String get standingWarningNotice => _id
      ? 'Akunmu mendapat peringatan karena melanggar Pedoman Komunitas.'
      : 'Your account received a warning for violating the Community Guidelines.';
  String get standingWatchAvailable =>
      _id ? 'Kamu bisa menonton lagi.' : 'You can watch again.';
  String get standingNoFeatures => _id
      ? 'Tidak ada fitur yang dibatasi oleh keputusan ini.'
      : 'This decision doesn’t restrict any features.';
  String get standingPastFeatures =>
      _id ? 'Fitur yang pernah dibatasi' : 'Previously restricted features';

  String standingAction(String? operation) => switch (operation) {
    'warning' => _id ? 'Peringatan resmi' : 'Official warning',
    'violation' => _id ? 'Pelanggaran' : 'Violation',
    'timeout' => _id ? 'Pembatasan sementara' : 'Timeout',
    'issue' ||
    'restriction' ||
    'legacy' => _id ? 'Pembatasan akun' : 'Account restriction',
    'suspend' => _id ? 'Penangguhan akun' : 'Account suspension',
    'ban' => _id ? 'Pemblokiran permanen' : 'Permanent ban',
    'resetAvatar' => _id ? 'Avatar dihapus' : 'Avatar removed',
    'resetBanner' => _id ? 'Banner dihapus' : 'Banner removed',
    'resetName' => _id ? 'Nama tampilan diatur ulang' : 'Display name reset',
    'removeBio' => _id ? 'Bio dihapus' : 'Bio removed',
    'removePost' => _id ? 'Postingan Board dihapus' : 'Board post removed',
    'deleteMessage' => _id ? 'Pesan disembunyikan' : 'Message hidden',
    'deleteEveryone' => _id ? 'Pesan dihapus' : 'Message removed',
    'room.kick' ||
    'removeMember' => _id ? 'Dikeluarkan dari grup' : 'Removed from group',
    'room.ban' => _id ? 'Diblokir dari grup' : 'Banned from group',
    'room.unban' => _id ? 'Blokir grup dicabut' : 'Group ban lifted',
    'room.mute' => _id ? 'Dibisukan di grup' : 'Muted in group',
    'room.unmute' => _id ? 'Pembisuan dicabut' : 'Unmuted in group',
    'removeComment' => _id ? 'Komentar dihapus' : 'Comment removed',
    'clan.disband' => _id ? 'Klan dibubarkan' : 'Clan disbanded',
    'clan.kick' => _id ? 'Dikeluarkan dari klan' : 'Removed from clan',
    'review' => _id ? 'Banding telah ditinjau' : 'Appeal reviewed',
    'revoke' => _id ? 'Pembatasan dicabut' : 'Restriction revoked',
    'expire' => _id ? 'Pembatasan berakhir' : 'Restriction expired',
    'claim' => _id ? 'Laporan sedang ditinjau' : 'Report under review',
    'resolve' => _id ? 'Laporan diselesaikan' : 'Report resolved',
    'dismiss' => _id ? 'Laporan ditutup' : 'Report dismissed',
    'escalate' ||
    'escalateReport' => _id ? 'Laporan diteruskan' : 'Report escalated',
    'createCase' => _id ? 'Kasus moderasi dibuka' : 'Moderation case opened',
    'requestSuspension' =>
      _id
          ? 'Permohonan penangguhan sedang ditinjau'
          : 'Suspension request under review',
    'reject' => _id ? 'Permohonan ditolak' : 'Request declined',
    _ => _id ? 'Pembaruan moderasi' : 'Moderation update',
  };
}
