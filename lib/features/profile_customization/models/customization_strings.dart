import 'package:kumaanime/l10n/generated/app_localizations.dart';

extension CustomizationStrings on AppLocalizations {
  bool get _id => localeName == 'id';

  String get previewBefore => _id ? 'Sebelum' : 'Before';
  String get previewAfter => _id ? 'Sesudah' : 'After';
  String get previewFullscreen =>
      _id ? 'Pratinjau layar penuh' : 'Fullscreen preview';
  String get closeFullscreen =>
      _id ? 'Keluar dari layar penuh' : 'Exit fullscreen';
  String get previewLight =>
      _id ? 'Pratinjau mode terang' : 'Light mode preview';
  String get previewDark => _id ? 'Pratinjau mode gelap' : 'Dark mode preview';
  String get previewGroupChat => _id ? 'Chat grup' : 'Group chat';
  String get previewClanChat => _id ? 'Chat klan' : 'Clan chat';
  String get previewGroupMembers => _id ? 'Anggota grup' : 'Group members';
  String get previewClanMembers => _id ? 'Anggota klan' : 'Clan members';
  String get profileBannerLabel => _id ? 'Banner profil' : 'Profile banner';
  String get customBannerLabel => _id ? 'Gambar unggahan' : 'Uploaded image';
  String get decorationStore => _id ? 'Toko Nova' : 'Nova Store';
  String get decorationQuality => _id ? 'Kualitas animasi' : 'Animation quality';
  String get originalTiming => _id ? 'Durasi asli' : 'Original timing';
  String get decorationDataSaver => _id
      ? 'Hanya muat gambar pratinjau. Animasi tidak diunduh.'
      : 'Load previews only. Animation files won’t download.';
  String get automaticQuality => _id ? 'Otomatis' : 'Automatic';
  String get balancedQuality => _id ? 'Seimbang' : 'Balanced';
  String get highQuality => _id ? 'Tinggi' : 'High';
  String get decorationPreferences =>
      _id ? 'Pengaturan dekorasi' : 'Decoration settings';
  String get removeProfileEffect => _id ? 'Lepas efek' : 'Remove effect';
  String get removeDecoration => _id ? 'Lepas' : 'Remove';
  String get maxEffectDuration => _id ? 'Durasi maksimum' : 'Maximum duration';
  String get decorationDraftHint => _id
      ? 'Simpan perubahan profil untuk menampilkan pilihan ini.'
      : 'Save your profile changes to publish this selection.';
  String get resetDecorationTitle =>
      _id ? 'Atur ulang dekorasi?' : 'Reset decorations?';
  String get resetDecorationDraft => _id
      ? 'Lepas dekorasi avatar, efek profil, dan nameplate dari draf ini. Banner, lencana, dan tema tetap sama.'
      : 'Remove the avatar decoration, profile effect and nameplate from this draft. Your banner, badges and theme won’t change.';
  String get chatNameplatesHidden => _id
      ? 'Papan nama disembunyikan di chat. Ubah di pengaturan dekorasi.'
      : 'Nameplates are hidden in chat. Change this in decoration settings.';
  String get decorationsHidden => _id
      ? 'Dekorasi disembunyikan di perangkat ini.'
      : 'Decorations are hidden on this device.';
}
