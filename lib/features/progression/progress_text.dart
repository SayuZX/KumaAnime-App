import 'package:intl/intl.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import 'progress_state.dart';

extension ProgressText on AppLocalizations {
  String progressionText(String en, String id) =>
      localeName.startsWith('id') ? id : en;
  String get rankLabel => progressionText('Rank', 'Pangkat');
  String get nextAchievement =>
      progressionText('Up next', 'Pencapaian berikutnya');
  String get challenges => progressionText('Challenges', 'Tantangan');
  String get reportLabel =>
      progressionText('Progress report', 'Laporan progres');
  String get rankHistory => progressionText('Rank history', 'Riwayat pangkat');
  String get rewardsHistory =>
      progressionText('Rewards collected', 'Hadiah terkumpul');
  String get showcaseLabel => progressionText('Showcase', 'Etalase');
  String get comparisonLabel =>
      progressionText('Compare achievements', 'Bandingkan pencapaian');
  String get unpin => progressionText('Unpin', 'Lepas sematan');
  String get pin => progressionText('Pin to profile', 'Sematkan di profil');
  String get lockedLabel => progressionText('Locked', 'Terkunci');
  String get unlockedLabel => progressionText('Unlocked', 'Terbuka');
  String get emptyShowcase => progressionText(
    'No achievements pinned.',
    'Belum ada pencapaian yang disematkan.',
  );
  String get pinHint => progressionText(
    'Pin up to three unlocked achievements. Your account privacy settings still apply.',
    'Sematkan hingga tiga pencapaian yang terbuka. Pengaturan privasi akun tetap berlaku.',
  );
  String get collection =>
      progressionText('Cosmetic collection', 'Koleksi kosmetik');
  String get limited => progressionText('Limited edition', 'Edisi terbatas');
  String get shareCard => progressionText('Share card', 'Bagikan kartu');
  String get memberDaysLabel =>
      progressionText('Days as a member', 'Hari sebagai anggota');
  String get rankMax =>
      progressionText('Highest rank reached', 'Pangkat tertinggi tercapai');
  String get progressFailed => progressionText(
    'Could not sync progress.',
    'Tidak dapat menyinkronkan progres.',
  );
  String get dailyLimit => progressionText(
    'Daily reward XP limit reached. Check back after reset.',
    'Batas XP hadiah harian tercapai. Coba lagi setelah reset.',
  );
  String get offerChanged => progressionText(
    'This reward has changed or expired. Refresh to see current rewards.',
    'Hadiah berubah atau kedaluwarsa. Muat ulang untuk melihat hadiah saat ini.',
  );
  String get seasonLabel => progressionText('Season rank', 'Pangkat musim');
  String get historyEmpty =>
      progressionText('No promotions yet.', 'Belum ada kenaikan pangkat.');
  String get earnedLabel => progressionText('Collected', 'Dikoleksi');
  String toLevel(int needed, int level) => progressionText(
    '${number(needed)} XP to level $level',
    '${number(needed)} XP menuju level $level',
  );
  String number(int n) => NumberFormat.decimalPattern(localeName).format(n);
  String dateAt(int millis, {bool time = false}) {
    final format = DateFormat.yMMMd(localeName);
    if (time) format.add_jm();
    return format.format(DateTime.fromMillisecondsSinceEpoch(millis));
  }

  String audience(String key) => switch (key) {
    'everyone' => nsEveryone,
    'friends' => nsFriendsOnly,
    _ => nsNobody,
  };
  String rarityName(ProgressRarity rarity) => switch (rarity) {
    ProgressRarity.common => progressionText('Common', 'Umum'),
    ProgressRarity.uncommon => progressionText('Uncommon', 'Tidak umum'),
    ProgressRarity.rare => progressionText('Rare', 'Langka'),
    ProgressRarity.epic => progressionText('Epic', 'Epik'),
    ProgressRarity.legendary => progressionText('Legendary', 'Legendaris'),
    ProgressRarity.mythic => progressionText('Mythic', 'Mitis'),
  };
  String categoryName(String category) => switch (category) {
    'start' => progressionText('Getting started', 'Langkah awal'),
    'anime' => progressionText('Anime explorer', 'Penjelajah anime'),
    'movie' => progressionText('Movie enthusiast', 'Pencinta film'),
    'manga' => progressionText('Manga reader', 'Pembaca manga'),
    'music' => progressionText('Music collector', 'Kolektor musik'),
    'social' => progressionText('Social butterfly', 'Pergaulan'),
    'community' => progressionText(
      'Community contributor',
      'Kontributor komunitas',
    ),
    'clan' => progressionText('Clan contributor', 'Kontributor klan'),
    'world' => progressionText('World explorer', 'Penjelajah dunia'),
    'event' => progressionText('Special events', 'Acara khusus'),
    'seasonal' => progressionText(
      'Seasonal achievements',
      'Pencapaian musiman',
    ),
    'hidden' => progressionText(
      'Hidden achievements',
      'Pencapaian tersembunyi',
    ),
    _ => novaRankAchievements,
  };
  String rewardLabel(ProgressReward reward) => [
    if (reward.xp > 0) '+${number(reward.xp)} XP',
    if (reward.orbs > 0)
      reward.orbs == 1 ? novaQuestOneOrb : orbsAmount(number(reward.orbs)),
    if (reward.badge.isNotEmpty)
      reward.badge.startsWith('seasonal_')
          ? '$accountBadge · $limited'
          : accountBadge,
    if (reward.cosmetic.isNotEmpty)
      switch (reward.slot) {
        'avatar' => progressionText('Avatar frame', 'Bingkai avatar'),
        'nameplate' => progressionText('Nameplate', 'Papan nama'),
        _ => progressionText('Profile effect', 'Efek profil'),
      },
  ].join('  ·  ');
}
