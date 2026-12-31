import 'package:kumaanime/core/auth/models/user_badge.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import 'nova_banner_generator.dart';

extension ProfileMediaStrings on AppLocalizations {
  bool get _id => localeName == 'id';

  String get profileCredits => _id ? 'Pengakuan akun' : 'Account recognition';

  String profileCredit(UserBadge badge) => !_id ? badge.displayLabel : switch (badge) {
    UserBadge.founding => 'Anggota pendiri',
    UserBadge.betaTester => 'Penguji beta',
    UserBadge.contributor => 'Kontributor',
    UserBadge.developer => 'Pengembang',
    UserBadge.translator => 'Penerjemah',
    UserBadge.earlySupporter => 'Pendukung awal',
    UserBadge.donator => 'Donatur',
    UserBadge.moderator || UserBadge.vip => badge.displayLabel,
  };

  String profileSubscription(String id) => switch (id.toUpperCase()) {
    'EARLY_ACCESS' => _id ? 'Akses awal' : 'Early Access',
    'SUPPORTER' => _id ? 'Pendukung' : 'Supporter',
    'PREMIUM' => ahPremium,
    _ => id.replaceAll('_', ' '),
  };

  String profileRole(String role) => switch (role) {
    'founder' => _id ? 'Pendiri' : ncFounder,
    'member' => _id ? 'Anggota' : clanRoleMember,
    'moderator' => nciModerator,
    'developer' => _id ? 'Pengembang' : aiSectionDeveloper,
    'contributor' => _id ? 'Kontributor' : 'Contributor',
    'owner' => _id ? 'Pemilik' : 'Owner',
    _ => role.isEmpty ? '' : role[0].toUpperCase() + role.substring(1),
  };

  String get restoreDefaultAvatar =>
      _id ? 'Pulihkan Avatar Bawaan' : 'Restore Default Avatar';
  String get useGooglePhoto => _id ? 'Gunakan Foto Google' : 'Use Google Photo';
  String get regenerateBanner =>
      _id ? 'Buat Ulang Banner' : 'Regenerate Banner';
  String get uploadCustomBanner =>
      _id ? 'Unggah Banner Sendiri' : 'Upload Custom Banner';
  String get previewBanner => _id ? 'Pratinjau Banner' : 'Preview Banner';
  String get restoreDefaultBanner =>
      _id ? 'Pulihkan Banner Bawaan' : 'Restore Default Banner';
  String get applyBannerHint => _id
      ? 'Terapkan untuk menyimpan banner. Perubahan profil lainnya tetap berupa draf.'
      : 'Apply saves this banner. Your other profile edits stay in draft.';
  String bannerPalette(NovaBannerPalette palette) => switch (palette) {
    NovaBannerPalette.lavenderAurora =>
      _id ? 'Aurora Lavendel' : 'Lavender Aurora',
    NovaBannerPalette.midnightIndigo =>
      _id ? 'Nila Tengah Malam' : 'Midnight Indigo',
    NovaBannerPalette.softSakura => _id ? 'Sakura Lembut' : 'Soft Sakura',
    NovaBannerPalette.oceanMist => _id ? 'Kabut Laut' : 'Ocean Mist',
    NovaBannerPalette.emeraldGlow => _id ? 'Pendar Zamrud' : 'Emerald Glow',
    NovaBannerPalette.sunsetPeach => _id ? 'Persik Senja' : 'Sunset Peach',
    NovaBannerPalette.cosmicPurple => _id ? 'Ungu Kosmis' : 'Cosmic Purple',
    NovaBannerPalette.arcticBlue => _id ? 'Biru Arktik' : 'Arctic Blue',
  };
}
