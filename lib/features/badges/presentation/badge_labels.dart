import 'package:intl/intl.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/progression/progress_text.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'badge_query.dart';

Color badgeRarityColor(BuildContext context, String rarity) {
  final colors = context.appColors;
  return switch (rarity) {
    'uncommon' => colors.success,
    'rare' => colors.sky,
    'epic' => colors.iris,
    'legendary' => colors.warning,
    'mythic' => colors.peach,
    'exclusive' => colors.accent,
    'limited' => colors.secondary,
    _ => colors.textSub,
  };
}

class BadgeLabels {
  const BadgeLabels(this.loc);

  factory BadgeLabels.of(BuildContext context) => BadgeLabels(AppLocalizations.of(context));

  final AppLocalizations loc;
  String get locale => loc.localeName;
  String _t(String en, String id) => loc.progressionText(en, id);
  String number(int value) => loc.number(value);
  String date(int ms) => loc.dateAt(ms, time: true);
  String eventDate(String day) => DateFormat.yMMMd(locale).format(DateTime.parse(day));
  String ratio(int current, int target) => '${number(current)} / ${number(target)}';
  String get title => _t('Badge collection', 'Koleksi lencana');
  String get collection => _t('Collection', 'Koleksi');
  String get missions => _t('Missions', 'Misi');
  String get events => _t('Events', 'Acara');
  String get eventBadges => _t('Event badges', 'Lencana acara');
  String get eventHistory => _t('Event history', 'Riwayat acara');
  String get upcomingEvents => _t('Upcoming events', 'Acara mendatang');
  String get collectionProgress => _t('Collection progress', 'Progres koleksi');
  String get collectionHint => _t('Browse event badges, achievements, ranks and special badges.', 'Lihat lencana acara, pencapaian, pangkat, dan lencana khusus.');
  String get eventDates => _t('Event dates', 'Tanggal acara');
  String get designCollected => _t('Design already collected', 'Desain sudah dikoleksi');
  String get noPastEvents => _t('No past events yet.', 'Belum ada acara yang berlalu.');
  String get noUpcomingEvents => _t('No upcoming events scheduled.', 'Belum ada jadwal acara mendatang.');
  String get available => _t('Available', 'Tersedia');
  String get expired => _t('Expired', 'Kedaluwarsa');
  String get rank => loc.rankLabel;
  String get locked => loc.lockedLabel;
  String get unlocked => loc.unlockedLabel;
  String get badgeUnlocked => _t('Badge unlocked', 'Lencana terbuka');
  String get rankUp => _t('Rank up', 'Naik pangkat');
  String badgeName(String name) => _t('Badge: $name', 'Lencana: $name');
  String unlockedCount(int count) => count == 1 ? badgeUnlocked :
      _t('${number(count)} badges unlocked', '${number(count)} lencana terbuka');
  String get equipped => _t('Equipped', 'Terpasang');
  String get featured => _t('On your profile', 'Di profilmu');
  String get dragHint => _t('Drag to reorder. Tap a badge to edit.', 'Geser untuk mengurutkan. Ketuk lencana untuk mengubahnya.');
  String get choose => _t('Choose up to five unlocked badges to show on your profile.', 'Pilih hingga lima lencana yang sudah terbuka untuk ditampilkan di profilmu.');
  String get full => _t('Remove a featured badge to make room.', 'Lepas satu lencana di profil agar ada tempat.');
  String get earlier => _t('Move left', 'Geser ke kiri');
  String get later => _t('Move right', 'Geser ke kanan');
  String get add => loc.pin;
  String get remove => loc.unpin;
  String get save => _t('Save', 'Simpan');
  String get saved => _t('Profile badges saved.', 'Lencana profil disimpan.');
  String get saveError => _t('Could not save your badges. Refresh and try again.', 'Lencana gagal disimpan. Muat ulang dan coba lagi.');
  String get discardQuestion => _t('Discard your badge changes?', 'Buang perubahan lencana?');
  String get discard => _t('Discard', 'Buang');
  String get search => _t('Search badges', 'Cari lencana');
  String get categoryTitle => _t('Category', 'Kategori');
  String get rarityTitle => _t('Rarity', 'Kelangkaan');
  String get sortTitle => _t('Sort by', 'Urutkan menurut');
  String get reset => _t('Clear filters', 'Hapus filter');
  String get noMatch => _t('No badges match your search or filters.', 'Tidak ada lencana yang cocok dengan pencarian atau filter.');
  String get requirement => _t('How to unlock', 'Cara membuka');
  String get collected => loc.earnedLabel;
  String get syncError => loc.progressFailed;
  String get lifetime => _t('Lifetime', 'Sepanjang waktu');
  String get season => loc.seasonLabel;
  String get rankHistory => loc.rankHistory;
  String get milestones => _t('Rank milestones', 'Target pangkat');
  String get noHistory => loc.historyEmpty;
  String get maximum => loc.rankMax;
  String rankNumber(int index) => '$rank ${number(index + 1)}';
  String nextRank(int xp, String name) => _t('${number(xp)} XP to $name', '${number(xp)} XP menuju $name');
  String limit(int xp) => _t('Daily limit: ${number(xp)} XP', 'Batas harian: ${number(xp)} XP');
  String boost(double factor) => '${_t('XP boost', 'Bonus XP')} ×${NumberFormat.decimalPattern(locale).format(factor)}';
  String get noEvents => _t('No events are available right now.', 'Saat ini belum ada acara.');
  String get noMissions => _t('No missions in this category yet.', 'Belum ada misi dalam kategori ini.');
  String get rewards => _t('Rewards', 'Hadiah');
  String get claim => _t('Claim reward', 'Klaim hadiah');
  String get claimed => _t('Claimed', 'Diklaim');
  String get claimHistory => _t('Claim history', 'Riwayat klaim');
  String get noClaims => _t('No rewards claimed yet.', 'Belum ada hadiah yang diklaim.');
  String get claimError => _t('Could not claim this reward. Refresh to check your progress.', 'Hadiah gagal diklaim. Muat ulang untuk memeriksa progresmu.');
  String get ended => _t('Ended', 'Berakhir');
  String get ongoing => _t('Ongoing', 'Berlangsung');
  String get active => _t('Active', 'Aktif');
  String get upcoming => _t('Upcoming', 'Mendatang');
  String startsIn(String duration) => _t('Starts in $duration', 'Mulai dalam $duration');
  String endsIn(String duration) => _t('Ends in $duration', 'Berakhir dalam $duration');
  String countdown(int ms) {
    final time = Duration(seconds: (ms / 1000).ceil());
    String digits(int value) => value.toString().padLeft(2, '0');
    final days = time.inDays;
    final prefix = days == 0 ? '' : _t('${days}d ', '$days hari ');
    return '$prefix${digits(time.inHours % 24)}:${digits(time.inMinutes % 60)}:${digits(time.inSeconds % 60)}';
  }

  String category(BadgeCategory value) => switch (value) {
    BadgeCategory.all => _t('All badges', 'Semua lencana'),
    BadgeCategory.event => eventBadges,
    BadgeCategory.special => _t('Special badges', 'Lencana khusus'),
    BadgeCategory.equipped => equipped,
    BadgeCategory.unlocked => unlocked,
    BadgeCategory.locked => locked,
    BadgeCategory.premium => 'Premium',
    BadgeCategory.exclusive => rarity('exclusive'),
    BadgeCategory.limited => loc.limited,
    BadgeCategory.achievements => _t('Achievements', 'Pencapaian'),
    BadgeCategory.rank => rank,
    BadgeCategory.social => _t('Social', 'Sosial'),
    BadgeCategory.entertainment => _t('Entertainment', 'Hiburan'),
    BadgeCategory.music => _t('Music', 'Musik'),
    BadgeCategory.world => 'Nova World',
    BadgeCategory.seasonal => _t('Seasonal', 'Musiman'),
    BadgeCategory.hidden => _t('Hidden', 'Tersembunyi'),
  };

  String rarity(String code) => switch (code) {
    '' => _t('All rarities', 'Semua kelangkaan'),
    'common' => _t('Common', 'Umum'),
    'uncommon' => _t('Uncommon', 'Tidak umum'),
    'rare' => _t('Rare', 'Langka'),
    'epic' => _t('Epic', 'Epik'),
    'legendary' => _t('Legendary', 'Legendaris'),
    'mythic' => _t('Mythic', 'Mitis'),
    'exclusive' => _t('Exclusive', 'Eksklusif'),
    'limited' => _t('Limited', 'Terbatas'),
    _ => code,
  };

  String sort(BadgeOrder order) => switch (order) {
    BadgeOrder.catalog => _t('Collection order', 'Urutan koleksi'),
    BadgeOrder.name => _t('Name A–Z', 'Nama A–Z'),
    BadgeOrder.newest => _t('Recently unlocked', 'Terakhir dibuka'),
    BadgeOrder.rarity => _t('Rarest first', 'Paling langka'),
    BadgeOrder.progress => _t('Closest to unlocking', 'Hampir terbuka'),
  };

  String kind(String code) => switch (code) {
    '' => loc.msgFilterAll,
    'daily' => _t('Daily', 'Harian'),
    'weekly' => _t('Weekly', 'Mingguan'),
    'monthly' => _t('Monthly', 'Bulanan'),
    'seasonal' => category(BadgeCategory.seasonal),
    'permanent' => _t('Permanent achievements', 'Pencapaian permanen'),
    'secret' => _t('Secret', 'Rahasia'),
    'community' => _t('Community', 'Komunitas'),
    'clan' => _t('Clan', 'Klan'),
    'premium' => 'Premium',
    'world' => 'Nova World',
    _ => code,
  };
}
