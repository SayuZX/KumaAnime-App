'use strict';

const {windowAt, periods} = require('../functions/lib/src/quests/progress.js');
const {rankThresholds, xpPolicy} = require('./badge-rank.cjs');

const day = 86_400_000;
const words = (en, id) => ({en, id});
const protectedGroups = new Set(['profile', 'rank']);
const revocable = new Set(['premium', 'verified', 'creator', 'moderator', 'developer']);
const claimMetrics = new Set(['musicEvent', 'musicChallenge', 'retro', 'lucky', 'champion', 'diamond', 'official', 'season', 'secret']);
const rarities = new Set(['common', 'uncommon', 'rare', 'epic', 'legendary', 'mythic', 'exclusive', 'limited']);
const definitions = [];

// The deployed server has no Flutter badge images. The parity test checks all IDs,
// names, tiers, groups and asset paths against both original mobile manifests.
function badge(group, slug, en, id, metric, target, rarity, task, taskId, options = {}) {
  const second = group === 'achievement';
  const key = second ? `nova_${slug}` : `nova_${group}_${slug}`;
  definitions.push({id: key, group, asset: `assets/nova_badges${second ? '_v2' : ''}/${key}.webp`,
    name: words(en, id), requirement: words(task, taskId), metric, target, rarity, period: 'all',
    hidden: false, limited: rarity === 'limited', exclusive: rarity === 'exclusive', seasonal: false,
    revocable: revocable.has(metric), ...options});
}

badge('profile', 'nova_core', 'Nova Core', 'Inti Nova', 'core', 1, 'exclusive',
  'Be a founding member or receive an official Nova Core award.', 'Jadilah anggota pendiri atau penerima penghargaan resmi Nova Core.');
badge('profile', 'premium', 'Premium', 'Premium', 'premium', 1, 'exclusive',
  'Keep your Nova Premium subscription active.', 'Pertahankan langganan Nova Premium yang aktif.');
badge('profile', 'verified', 'Verified', 'Terverifikasi', 'verified', 1, 'exclusive',
  'Receive official verification from Nova.', 'Dapatkan verifikasi resmi dari Nova.');
badge('profile', 'creator', 'Creator', 'Kreator', 'creator', 1, 'exclusive',
  'Register as an official Nova creator.', 'Terdaftar sebagai kreator resmi Nova.');
badge('profile', 'moderator', 'Moderator', 'Moderator', 'moderator', 1, 'exclusive',
  'Serve as an official Nova moderator.', 'Bertugas sebagai moderator resmi Nova.');
badge('profile', 'developer', 'Developer', 'Pengembang', 'developer', 1, 'exclusive',
  'Join the official Nova development team.', 'Bergabung dengan tim pengembang resmi Nova.');
badge('profile', 'bug_hunter', 'Bug Hunter', 'Pemburu Bug', 'bugHunter', 1, 'rare',
  'Report a bug that the Nova team validates.', 'Laporkan bug yang kemudian divalidasi oleh tim Nova.');
badge('profile', 'early_access', 'Early Access', 'Akses Awal', 'earlyAccess', 1, 'limited',
  'Participate in the official early access program.', 'Ikuti program akses awal resmi Nova.');
badge('profile', 'supporter', 'Supporter', 'Pendukung', 'supporter', 1, 'exclusive',
  'Contribute through an official Nova support program.', 'Berkontribusilah melalui program dukungan resmi Nova.');

badge('screen', 'movie_night', 'Movie Night', 'Malam Film', 'nightMovies', 1, 'common',
  'Finish a movie at night (20:00–04:59 Jakarta time).', 'Selesaikan film pada malam hari (20.00–04.59 WIB).');
badge('screen', 'director', 'Director', 'Sutradara', 'collections', 10, 'rare',
  'Create 10 watch collections.', 'Buat 10 koleksi tontonan.');
badge('screen', 'manga_reader', 'Manga Reader', 'Pembaca Manga', 'mangaChapters', 50, 'rare',
  'Finish 50 manga chapters.', 'Selesaikan 50 bab manga.');
badge('screen', 'kitsune', 'Kitsune', 'Kitsune', 'movie', 5, 'uncommon',
  'Finish 5 movies.', 'Selesaikan 5 film.');
badge('screen', '3d_cinema', '3D Cinema', 'Sinema 3D', 'movie', 25, 'epic',
  'Finish 25 movies.', 'Selesaikan 25 film.');
badge('screen', 'marathon', 'Marathon', 'Maraton', 'maxDailyAnime', 10, 'epic',
  'Finish 10 anime episodes in one UTC day.', 'Selesaikan 10 episode anime dalam satu hari UTC.');
badge('screen', 'premiere', 'Premiere', 'Tayang Perdana', 'premiere', 1, 'limited',
  'Watch a title during its first 7 days of release.', 'Tonton tayangan dalam 7 hari pertama sejak dirilis.');
badge('screen', 'series_fan', 'Series Fan', 'Penggemar Serial', 'series', 5, 'rare',
  'Complete 5 series.', 'Tamatkan 5 serial.');
badge('screen', 'film_collector', 'Film Collector', 'Kolektor Film', 'movieLibrary', 100, 'epic',
  'Add 100 movies to your library.', 'Tambahkan 100 film ke pustakamu.');

badge('music', 'audiophile', 'Audiophile', 'Pencinta Audio', 'musicSeconds', 360000, 'legendary',
  'Listen to music online for 100 hours.', 'Dengarkan musik secara daring selama 100 jam.');
badge('music', 'vinyl_collector', 'Vinyl Collector', 'Kolektor Vinil', 'musicFavorites', 100, 'rare',
  'Save 100 different songs to favorites. Listen to each online for at least 30 seconds.',
  'Simpan 100 lagu berbeda ke favorit. Dengarkan tiap lagu secara daring selama minimal 30 detik.');
badge('music', 'vocalist', 'Vocalist', 'Vokalis', 'musicEvent', 1, 'limited',
  'Participate in an official music event and claim your reward.', 'Ikuti acara musik resmi dan klaim hadiahmu.');
badge('music', 'mixtape', 'Mixtape', 'Kaset Kompilasi', 'musicPlaylists', 5, 'uncommon',
  'Create 5 playlists, each with a song you listened to online for at least 30 seconds.',
  'Buat 5 daftar putar. Tiap daftar harus berisi lagu yang kamu dengarkan secara daring selama minimal 30 detik.');
badge('music', 'soundwave', 'Soundwave', 'Gelombang Suara', 'musicUnique', 50, 'rare',
  'Listen to 50 different songs online for at least 30 seconds each.',
  'Dengarkan 50 lagu berbeda secara daring selama minimal 30 detik per lagu.');
badge('music', 'guitarist', 'Guitarist', 'Jago Gitar', 'musicChallenge', 1, 'epic',
  'Complete the music challenge and claim your reward.', 'Selesaikan tantangan musik dan klaim hadiahmu.');
badge('music', 'composer', 'Composer', 'Komposer', 'musicPlaylistSize', 50, 'epic',
  'Put 50 songs in a single playlist. Listen to each online for at least 30 seconds.',
  'Kumpulkan 50 lagu dalam satu daftar putar. Dengarkan tiap lagu secara daring selama minimal 30 detik.');
badge('music', 'retro_beats', 'Retro Beats', 'Irama Retro', 'retro', 1, 'limited',
  'Finish the retro music challenge and claim your reward.', 'Selesaikan tantangan musik retro dan klaim hadiahmu.');
badge('music', 'power_play', 'Power Play', 'Lagu Andalan', 'musicStreak', 7, 'rare',
  'Listen to music online for at least 30 seconds a day for 7 consecutive days.',
  'Dengarkan musik secara daring minimal 30 detik per hari selama 7 hari berturut-turut.');

badge('nchat', 'bunny', 'Bunny', 'Bunny', 'bunny', 1, 'common',
  'Send your first Bunny sticker in NChat.', 'Kirim stiker Bunny pertamamu di NChat.');
badge('nchat', 'heart_to_heart', 'Heart to Heart', 'Dari Hati', 'friends', 10, 'uncommon',
  'Have 10 active friends.', 'Miliki 10 teman aktif.');
badge('nchat', 'messenger', 'Messenger', 'Pengirim Pesan', 'messages', 1000, 'epic',
  'Send 1,000 eligible original NChat messages.', 'Kirim 1.000 pesan asli yang memenuhi syarat di NChat.');
badge('nchat', 'best_friends', 'Best Friends', 'Sahabat', 'friendDays', 30, 'rare',
  'Interact with friends on 30 different days.', 'Berinteraksi dengan teman pada 30 hari berbeda.');
badge('nchat', 'gift_giver', 'Gift Giver', 'Pemberi Hadiah', 'gifts', 1, 'uncommon',
  'Send your first supply gift to your guild.', 'Kirim hadiah persediaan pertamamu ke guild.');
badge('nchat', 'on_call', 'On Call', 'Penelepon', 'callSeconds', 3600, 'rare',
  'Spend 60 minutes in connected calls.', 'Lakukan panggilan tersambung selama 60 menit.');
badge('nchat', 'good_vibes', 'Good Vibes', 'Pembawa Tawa', 'reactions', 100, 'rare',
  'Receive 100 reactions to your messages.', 'Dapatkan 100 reaksi pada pesanmu.');
badge('nchat', 'host', 'Host', 'Pembawa Acara', 'hostedCalls', 1, 'uncommon',
  'Host a group call.', 'Selenggarakan panggilan grup.');
badge('nchat', 'strong_bond', 'Strong Bond', 'Ikatan Erat', 'communityDays', 30, 'epic',
  'Participate in a community on 30 different days.', 'Aktif dalam komunitas pada 30 hari berbeda.');

badge('achievements', 'lucky_charm', 'Lucky Charm', 'Keberuntungan', 'lucky', 1, 'limited',
  'Complete a lucky event and claim its reward.', 'Selesaikan acara keberuntungan dan klaim hadiahnya.');
badge('achievements', 'night_owl', 'Night Owl', 'Pencinta Malam', 'nightDays', 7, 'rare',
  'Be active at night on 7 different days (20:00–04:59 Jakarta time).', 'Aktif pada 7 malam berbeda (20.00–04.59 WIB).');
badge('achievements', 'on_fire', 'On Fire', 'Penuh Semangat', 'bestStreak', 30, 'epic',
  'Maintain a 30-day sign-in streak.', 'Masuk selama 30 hari berturut-turut.');
badge('achievements', 'orbit', 'Orbit', 'Orbit', 'categories', 5, 'legendary',
  'Use Cinema, Reading, Music, NChat and Nova World.', 'Gunakan Film, Bacaan, Musik, NChat, dan Nova World.');
badge('achievements', 'champion', 'Champion', 'Juara', 'champion', 1, 'exclusive',
  'Win an official competition and claim your verified prize.', 'Menangkan kompetisi resmi dan klaim hadiah yang telah diverifikasi.');
badge('achievements', 'diamond', 'Diamond', 'Berlian', 'diamond', 1, 'legendary',
  'Complete a high-level challenge and claim the Diamond reward.', 'Selesaikan tantangan tingkat tinggi dan klaim hadiah Berlian.');
badge('achievements', 'shooting_star', 'Shooting Star', 'Bintang Jatuh', 'maxDailyMissions', 10, 'epic',
  'Finish 10 missions in one UTC day.', 'Selesaikan 10 misi dalam satu hari UTC.');
badge('achievements', 'early_bird', 'Early Bird', 'Bangun Pagi', 'morningDays', 7, 'rare',
  'Finish a morning mission on 7 days (05:00–09:59 Jakarta time).', 'Selesaikan misi pagi pada 7 hari berbeda (05.00–09.59 WIB).');
badge('achievements', 'legend', 'Legend', 'Legenda', 'milestones', 100, 'mythic',
  'Complete 100 achievements or milestones.', 'Raih 100 pencapaian atau tonggak.');

badge('world', 'explorer', 'Explorer', 'Penjelajah', 'worldRegions', 10, 'rare',
  'Explore 10 different Nova World regions.', 'Jelajahi 10 wilayah berbeda di Nova World.');
badge('world', 'duelist', 'Duelist', 'Petarung', 'worldBattles', 25, 'epic',
  'Win 25 battles in Nova World.', 'Menangkan 25 pertarungan di Nova World.');
badge('world', 'clan_leader', 'Clan Leader', 'Ketua Clan', 'foundedClan', 1, 'exclusive',
  'Found a clan through your guild.', 'Dirikan clan melalui guild.');
badge('world', 'alchemist', 'Alchemist', 'Alkemis', 'worldCrafts', 100, 'epic',
  'Craft 100 times in Nova World.', 'Lakukan crafting 100 kali di Nova World.');
badge('world', 'builder', 'Builder', 'Pembangun', 'worldBuildings', 1, 'common',
  'Construct your first building.', 'Dirikan bangunan pertamamu.');
badge('world', 'treasure_hunter', 'Treasure Hunter', 'Pemburu Harta', 'worldChests', 50, 'legendary',
  'Find 50 treasure chests.', 'Temukan 50 peti harta karun.');
badge('world', 'jade_dragon', 'Jade Dragon', 'Naga Giok', 'worldBoss', 1, 'mythic',
  'Defeat the special boss in Nova World.', 'Kalahkan bos spesial di Nova World.');
badge('world', 'key_keeper', 'Key Keeper', 'Penjaga Kunci', 'worldDungeon', 1, 'legendary',
  'Clear the special dungeon.', 'Tuntaskan dungeon khusus.');
badge('world', 'knight', 'Knight', 'Kesatria', 'worldCombatQuests', 100, 'legendary',
  'Finish 100 combat quests.', 'Selesaikan 100 misi pertempuran.');

badge('achievement', 'first_light', 'Nova First Light', 'Nova Cahaya Pertama', 'verifiedAccount', 1, 'common',
  'Finish registering and verify your account.', 'Selesaikan pendaftaran dan verifikasi akunmu.');
badge('achievement', 'episode_explorer', 'Nova Episode Explorer', 'Nova Penjelajah Episode', 'anime', 10, 'uncommon',
  'Finish 10 anime episodes.', 'Selesaikan 10 episode anime.');
badge('achievement', 'double_feature', 'Nova Double Feature', 'Nova Duet Film', 'maxDailyMovies', 2, 'rare',
  'Finish 2 movies in one UTC day.', 'Selesaikan 2 film dalam satu hari UTC.');
badge('achievement', 'page_turner', 'Nova Page Turner', 'Nova Kutu Buku', 'reading', 25, 'uncommon',
  'Read 25 chapters.', 'Baca 25 bab.');
badge('achievement', 'on_repeat', 'Nova On Repeat', 'Nova Putar Ulang', 'musicTracks', 50, 'uncommon',
  'Listen to 50 songs online for at least 30 seconds each.',
  'Dengarkan 50 lagu secara daring selama minimal 30 detik per lagu.');
badge('achievement', 'break_the_ice', 'Nova Break the Ice', 'Nova Pencair Suasana', 'messages', 1, 'common',
  'Send your first eligible message in NChat.', 'Kirim pesan pertama yang memenuhi syarat di NChat.');
badge('achievement', 'a_familiar_voice', 'Nova A Familiar Voice', 'Nova Suara yang Akrab', 'callSeconds', 600, 'rare',
  'Spend 10 minutes in connected calls.', 'Lakukan panggilan tersambung selama 10 menit.');
badge('achievement', 'stronger_together', 'Nova Stronger Together', 'Nova Kuat Bersama', 'clan', 1, 'epic',
  'Join a clan and contribute to it.', 'Bergabung dan berkontribusilah dalam clan.');
badge('achievement', 'new_horizon', 'Nova New Horizon', 'Nova Cakrawala Baru', 'worldQuests', 1, 'epic',
  'Finish your first Nova World quest.', 'Selesaikan misi Nova World pertamamu.');
badge('achievement', 'on_the_guest_list', 'Nova On the Guest List', 'Nova Tamu Undangan', 'official', 1, 'rare',
  'Take part in an official Nova event and claim the attendance reward.', 'Ikuti acara resmi Nova dan klaim hadiah kehadiran.');
badge('achievement', 'season_star', 'Nova Season Star', 'Nova Bintang Musim Ini', 'season', 1, 'legendary',
  'Finish every main mission in a season and claim the season reward.', 'Selesaikan semua misi utama dalam satu musim dan klaim hadiah musim.',
  {period: 'seasonal', seasonal: true, limited: true});
badge('achievement', 'hidden_achievement', 'Nova Hidden Achievement', 'Nova Pencapaian Tersembunyi', 'secret', 1, 'mythic',
  'Finish a secret mission and claim its reward.', 'Selesaikan misi rahasia dan klaim hadiahnya.', {hidden: true});

const ranks = [
  ['bronze', 'Bronze', 'Perunggu', 'common'], ['silver', 'Silver', 'Perak', 'uncommon'],
  ['gold', 'Gold', 'Emas', 'uncommon'], ['platinum', 'Platinum', 'Platina', 'rare'],
  ['diamond', 'Diamond', 'Berlian', 'rare'], ['master', 'Master', 'Master', 'epic'],
  ['grandmaster', 'Grandmaster', 'Grandmaster', 'epic'], ['celestial', 'Celestial', 'Celestial', 'legendary'],
  ['legend', 'Legend', 'Legenda', 'legendary'], ['god', 'God', 'Dewa', 'mythic'],
];
function rankBadges(thresholds) {
  return ranks.map(([slug, en, id, rarity], index) => {
    const target = thresholds[index];
    return {id: `nova_${slug}`, group: 'rank', tier: index + 1, asset: `assets/nova_badges_v2/nova_${slug}.webp`,
      name: words(`Nova ${en}`, `Nova ${id}`), metric: 'xp', period: 'all', target, rarity,
      hidden: false, limited: false, exclusive: true, seasonal: false, revocable: false,
      requirement: words(`Reach ${target.toLocaleString('en-US')} lifetime XP.`, `Raih total ${target.toLocaleString('id-ID')} XP.`)};
  });
}

const defaultThresholds = rankThresholds();
const defaultRanks = rankBadges(defaultThresholds);
const assets = new Map([...definitions, ...defaultRanks].map(item => [item.id, item.asset]));
const localAssets = new Set(assets.values());
function challenge(id, kind, period, metric, target, xp, bannerId, title, titleId, task, taskId, badgeIds = [], schedule) {
  return {id, kind, period, metric, target, xp, banner: assets.get(bannerId), title: words(title, titleId),
    description: words(task, taskId), badgeIds, ...schedule};
}
const initialMissions = [
  challenge('daily_reading', 'daily', 'daily', 'reading', 3, 10, 'nova_page_turner',
    'Three chapters', 'Tiga bab', 'Read 3 chapters today.', 'Baca 3 bab hari ini.'),
  challenge('weekly_mix', 'weekly', 'weekly', 'musicTracks', 20, 15, 'nova_on_repeat',
    'Weekly mix', 'Pilihan mingguan', 'Listen to 20 songs online this week for at least 30 seconds each.',
    'Dengarkan 20 lagu secara daring minggu ini selama minimal 30 detik per lagu.'),
  challenge('monthly_anime', 'monthly', 'monthly', 'anime', 12, 30, 'nova_episode_explorer',
    'A month of anime', 'Sebulan penuh anime', 'Finish 12 anime episodes this month.', 'Selesaikan 12 episode anime bulan ini.', ['nova_episode_explorer']),
  challenge('seasonal', 'seasonal', 'seasonal', 'login', 10, 40, 'nova_season_star',
    'Main mission: Return to Nova', 'Misi utama: Kembali ke Nova',
    'Sign in on 10 different days this season.', 'Masuk pada 10 hari berbeda musim ini.'),
  challenge('season_quests', 'seasonal', 'seasonal', 'completion', 20, 50, 'nova_season_star',
    'Main mission: Finish the route', 'Misi utama: Tuntaskan rute',
    'Complete 20 quests this season.', 'Selesaikan 20 misi musim ini.'),
  challenge('music_challenge', 'permanent', 'all', 'musicUnique', 75, 35, 'nova_music_guitarist',
    'Guitarist challenge', 'Tantangan Jago Gitar', 'Listen to 75 different songs online for at least 30 seconds each.',
    'Dengarkan 75 lagu berbeda secara daring selama minimal 30 detik per lagu.', ['nova_music_guitarist']),
  challenge('secret', 'secret', 'weekly', 'nightDays', 3, 25, 'nova_hidden_achievement',
    'After dark', 'Setelah gelap', 'Be active on 3 nights this week (20:00–04:59 Jakarta time).',
    'Aktif pada 3 malam minggu ini (20.00–04.59 WIB).', ['nova_hidden_achievement']),
  challenge('community_days', 'community', 'weekly', 'communityDays', 3, 10, 'nova_nchat_strong_bond',
    'Regulars', 'Wajah akrab', 'Join community discussions on 3 days this week.', 'Ikuti diskusi komunitas pada 3 hari minggu ini.'),
  challenge('clan_month', 'clan', 'monthly', 'clan', 75, 30, 'nova_stronger_together',
    'Clan teamwork', 'Kerja sama clan', 'Contribute 75 clan XP this month.', 'Sumbangkan 75 XP clan bulan ini.', ['nova_stronger_together']),
  challenge('premium', 'premium', 'weekly', 'anime', 3, 15, 'nova_profile_premium',
    'Premium screenings', 'Tayangan Premium', 'Finish 3 episodes this week and claim with an active Premium subscription.',
    'Selesaikan 3 episode minggu ini dan klaim dengan langganan Premium aktif.', [], {premium: true}),
  challenge('together', 'premium', 'weekly', 'togetherMinutes', 10, 15, 'nova_nchat_on_call',
    'Watch Together', 'Nonton bareng', 'Watch with another member for 10 minutes in Nova Together this week.',
    'Tonton bersama anggota lain selama 10 menit di Nova Together minggu ini.'),
  challenge('world', 'world', 'weekly', 'worldQuests', 3, 20, 'nova_new_horizon',
    'Out past the gate', 'Di balik gerbang', 'Finish 3 Nova World quests this week.', 'Selesaikan 3 misi Nova World minggu ini.', ['nova_new_horizon']),
];

const guest = 'nova_on_the_guest_list';
function initialEvents(now, mainGoals) {
  const week = windowAt('weekly', now);
  const today = new Date(now);
  const anniversary = today.getUTCFullYear() + (today.getUTCMonth() > 0 ? 1 : 0);
  const weekend = Math.max(week.start + 5 * day, windowAt('daily', now).start);
  return [
    challenge('first_journey', 'event', 'all', 'verifiedAccount', 1, 10, 'nova_first_light',
      'Nova First Journey', 'Perjalanan Pertama Nova', 'Register and verify your Nova account to start your journey.',
      'Daftar dan verifikasi akun Nova untuk memulai perjalananmu.', ['nova_first_light']),
    challenge('new_year_2027', 'event', 'daily', 'login', 1, 30, 'nova_achievements_lucky_charm',
      'Nova New Year 2027', 'Tahun Baru Nova 2027', 'Join the lucky event by signing in on January 1, 2027 (UTC).',
      'Ikuti acara keberuntungan dengan masuk pada 1 Januari 2027 (UTC).', ['nova_achievements_lucky_charm', guest],
      {start: Date.UTC(2027, 0, 1), end: Date.UTC(2027, 0, 2)}),
    challenge('anime_marathon', 'event', 'daily', 'anime', 10, 30, 'nova_screen_marathon',
      'Anime Marathon Festival', 'Festival Maraton Anime', 'Finish 10 anime episodes today before midnight UTC.',
      'Selesaikan 10 episode anime hari ini sebelum tengah malam UTC.', ['nova_screen_marathon', guest]),
    challenge('weekend_movie_night', 'event', 'daily', 'nightMovies', 1, 15, 'nova_screen_movie_night',
      'Weekend Movie Night', 'Malam Film Akhir Pekan', 'Finish a movie during the weekend night screening (20:00–04:59 Jakarta time).',
      'Selesaikan film dalam sesi malam akhir pekan (20.00–04.59 WIB).', ['nova_screen_movie_night', guest],
      {start: weekend, end: weekend + day}),
    challenge('manga_challenge', 'event', 'monthly', 'mangaChapters', 50, 45, 'nova_screen_manga_reader',
      'Manga Reading Challenge', 'Tantangan Membaca Manga', 'Finish 50 manga chapters this month.',
      'Selesaikan 50 bab manga bulan ini.', ['nova_screen_manga_reader', guest]),
    challenge('music_party', 'event', 'weekly', 'musicTracks', 10, 20, 'nova_music_vocalist',
      'Music Listening Party', 'Pesta Mendengarkan Musik', 'Listen to 10 songs online this week for at least 30 seconds each.',
      'Dengarkan 10 lagu secara daring minggu ini selama minimal 30 detik per lagu.', ['nova_music_vocalist', guest]),
    challenge('nchat_social', 'event', 'weekly', 'messages', 20, 20, 'nova_break_the_ice',
      'NChat Social Festival', 'Festival Sosial NChat', 'Send 20 eligible original NChat messages this week.',
      'Kirim 20 pesan asli yang memenuhi syarat di NChat minggu ini.', ['nova_break_the_ice', guest]),
    challenge('bunny_festival', 'event', 'monthly', 'bunny', 1, 10, 'nova_nchat_bunny',
      'Bunny Festival', 'Festival Bunny', 'Send a Bunny sticker this month to join the festival.',
      'Kirim satu stiker Bunny bulan ini untuk mengikuti festival.', ['nova_nchat_bunny', guest]),
    challenge('clan_championship', 'event', 'all', 'championshipWin', 1, 100, 'nova_achievements_champion',
      'Clan Championship', 'Kejuaraan Clan', 'Win the official competition with your clan. Nova must confirm the result.',
      'Menangkan kompetisi resmi bersama clan. Hasil harus dikonfirmasi oleh Nova.', ['nova_achievements_champion', guest]),
    challenge('world_expedition', 'event', 'weekly', 'worldQuests', 5, 30, 'nova_new_horizon',
      'Nova World Expedition', 'Ekspedisi Nova World', 'Complete 5 Nova World quests this week.',
      'Selesaikan 5 misi Nova World minggu ini.', ['nova_new_horizon', guest]),
    challenge('battle_of_legends', 'event', 'seasonal', 'worldBattles', 50, 80, 'nova_achievements_diamond',
      'Battle of Legends', 'Pertarungan Legenda', 'Win 50 battles in Nova World this season.',
      'Menangkan 50 pertarungan di Nova World musim ini.', ['nova_world_duelist', 'nova_achievements_diamond', guest]),
    challenge('anniversary', 'event', 'monthly', 'musicFavorites', 7, 30, 'nova_music_retro_beats',
      'Nova Anniversary', 'Ulang Tahun Nova', 'Join the retro vinyl challenge: add 7 new favorites in January after listening online for at least 30 seconds each.',
      'Ikuti tantangan vinil retro: tambahkan 7 lagu favorit baru pada bulan Januari setelah mendengarkan tiap lagu secara daring minimal 30 detik.', ['nova_music_retro_beats', guest],
      {start: Date.UTC(anniversary, 0, 1), end: Date.UTC(anniversary, 1, 1)}),
    challenge('seasonal_star_challenge', 'event', 'seasonal', 'seasonalGoals', mainGoals, 60, 'nova_season_star',
      'Seasonal Star Challenge', 'Tantangan Bintang Musim', 'Finish every main mission this season.',
      'Selesaikan semua misi utama musim ini.', ['nova_season_star', guest]),
    challenge('hidden_treasure', 'event', 'weekly', 'worldChests', 7, 35, 'nova_world_treasure_hunter',
      'Hidden Treasure', 'Harta Tersembunyi', 'Complete the secret hunt: find 7 treasure chests in Nova World this week.',
      'Tuntaskan perburuan rahasia: temukan 7 peti harta karun di Nova World minggu ini.', ['nova_hidden_achievement', guest]),
    challenge('early_supporter', 'event', 'all', 'supporter', 1, 25, 'nova_profile_supporter',
      'Early Supporter Program', 'Program Pendukung Awal', 'Have your contribution confirmed by the official support program.',
      'Dapatkan konfirmasi atas kontribusimu dari program dukungan resmi.', ['nova_profile_supporter']),
  ];
}

const metrics = new Set(['login', 'message', 'community', 'completion', 'achievements', 'world', 'earned',
  'championshipWin', 'seasonalGoals', 'togetherMinutes', ...definitions.map(item => item.metric)]);
const lifetimeOnly = new Set(['core', 'premium', 'verified', 'creator', 'moderator', 'developer', 'bugHunter',
  'earlyAccess', 'supporter', 'verifiedAccount', 'friends', 'bestStreak', 'foundedClan', 'collections', 'movieLibrary',
  'musicPlaylistSize', 'musicPlaylists', 'musicStreak']);
const groups = new Set(definitions.map(item => item.group).filter(value => !protectedGroups.has(value)));
const missionKinds = new Set(initialMissions.map(item => item.kind));
const flags = ['hidden', 'limited', 'exclusive', 'seasonal'];
const ruleFields = ['metric', 'target', 'period', 'requirement', 'rarity', 'eventId', ...flags];
const challengeFields = ['id', 'kind', 'period', 'metric', 'target', 'xp', 'banner', 'title', 'description',
  'badgeIds', 'start', 'end', 'premium'];
const cdnHosts = new Set(['res.cloudinary.com', 'ucarecdn.com',
  ...(process.env.NOVA_BADGE_CDN_HOSTS ?? '').toLowerCase().split(',').map(host => host.trim()).filter(Boolean)]);
const isRecord = value => value !== null && typeof value === 'object' &&
  (Object.getPrototypeOf(value) === Object.prototype || Object.getPrototypeOf(value) === null);
const fields = (value, allowed) => isRecord(value) && Object.keys(value).every(key => allowed.includes(key));
const integer = (n, min, max) => Number.isSafeInteger(n) && n >= min && n <= max;
const identifier = id => typeof id === 'string' && /^[a-z][a-z0-9_]{0,47}$/.test(id) && !Object.hasOwn(Object.prototype, id) && id !== 'prototype';
const text = (str, max) => typeof str === 'string' && str.length <= max && str.trim() !== '' &&
  !/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/.test(str);
const localized = (value, max) => fields(value, ['en', 'id']) && text(value.en, max) && text(value.id, max);

function cdnAsset(asset) {
  if (typeof asset !== 'string' || asset.length > 1024) return false;
  const parts = /^https:\/\/([a-z0-9.-]+)\/([a-zA-Z0-9._/-]+\.webp)$/.exec(asset);
  return !!parts && cdnHosts.has(parts[1]) && /^[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}$/.test(parts[1]) &&
    parts[2].split('/').every(segment => segment && segment !== '.' && segment !== '..');
}

function validObjective(row) {
  return periods.includes(row.period) && metrics.has(row.metric) && !claimMetrics.has(row.metric) &&
    (!lifetimeOnly.has(row.metric) || row.period === 'all') && integer(row.target, 1, 1e9);
}

function validRule(rule, original) {
  if (!localized(rule.requirement, 320) || !rarities.has(rule.rarity) || !flags.every(key => typeof rule[key] === 'boolean') ||
      rule.eventId !== undefined && !identifier(rule.eventId)) return false;
  // A claim-only metric is a receipt, not a counter. Sharing it between new
  // badges would make a single claim silently unlock unrelated cosmetics.
  if (claimMetrics.has(original?.metric)) return original.metric === rule.metric && original.period === rule.period && rule.target === 1;
  return validObjective(rule) && rule.metric !== 'seasonalGoals' && !revocable.has(rule.metric) &&
    (original?.group !== 'achievement' || rule.period === original.period);
}

function extraBadge(row) {
  if (!fields(row, ['id', 'group', 'name', 'asset', ...ruleFields]) || typeof row.id !== 'string' ||
      !/^nova_[a-z0-9][a-z0-9_]{0,57}$/.test(row.id) || row.id.startsWith('nova_day_') || assets.has(row.id) || !groups.has(row.group) ||
      !localized(row.name, 80) || !cdnAsset(row.asset)) return;
  const rule = {hidden: false, limited: row.rarity === 'limited', exclusive: row.rarity === 'exclusive',
    seasonal: row.period === 'seasonal', revocable: false, ...row};
  if (validRule(rule)) return rule;
}

function overrideRule(original, patch) {
  if (!fields(patch, ruleFields) || protectedGroups.has(original.group)) return;
  const changed = ['metric', 'period', 'target'].some(field => Object.hasOwn(patch, field) && original[field] !== patch[field]);
  if (changed && !localized(patch.requirement, 320)) return;
  const rule = {...original, ...patch};
  if (validRule(rule, original)) return rule;
}

function schedule(row, now) {
  if (row.start === undefined && row.end === undefined) return windowAt(row.period, now);
  const {start, end} = row;
  if (row.period === 'all') return start === 0 && end === 0 ? {start, end} : undefined;
  // Source counters reset on UTC boundaries. Reject partial buckets, which
  // would let pre-event activity qualify for a later campaign.
  if (!integer(start, 0, 8.64e15) || !integer(end, start + 1, 8.64e15)) return;
  const bucket = windowAt(row.period, start);
  if (bucket.start === start && bucket.end === end) return bucket;
}

function validReward(badge, row, mainGoals) {
  if (!badge || badge.group === 'rank') return false;
  if (badge.group === 'profile') return badge.metric === 'supporter' && row.metric === 'supporter';
  switch (badge.metric) {
    case 'champion': return row.metric === 'championshipWin';
    case 'season': return row.kind === 'event' && row.metric === 'seasonalGoals' && row.target === mainGoals;
    case 'official': return row.kind === 'event';
    case 'secret': return row.kind === 'secret' || row.kind === 'event';
    case 'musicEvent': case 'retro': return row.kind === 'event' && row.metric.startsWith('music');
    case 'musicChallenge': return row.metric.startsWith('music');
    default: return true;
  }
}

function offer(row, event, now, byId, mainGoals) {
  if (!fields(row, challengeFields) || !identifier(row.id) || !validObjective(row) ||
      !(event ? row.kind === 'event' : missionKinds.has(row.kind)) ||
      !localized(row.title, 100) || !localized(row.description, 480) || !integer(row.xp, 0, 1e6) ||
      !localAssets.has(row.banner) && !cdnAsset(row.banner) ||
      row.premium !== undefined && typeof row.premium !== 'boolean' ||
      !Array.isArray(row.badgeIds) || row.badgeIds.length > 12 || new Set(row.badgeIds).size !== row.badgeIds.length ||
      !row.badgeIds.every(id => validReward(byId.get(id), row, mainGoals)) || !row.xp && !row.badgeIds.length) return;
  if (row.metric === 'seasonalGoals' && (!event || row.period !== 'seasonal' || row.target !== mainGoals)) return;
  if (!event && ['daily', 'weekly', 'monthly', 'seasonal', 'permanent'].includes(row.kind) &&
      row.period !== (row.kind === 'permanent' ? 'all' : row.kind)) return;
  const bounds = schedule(row, now);
  if (!bounds) return;
  const prefix = event ? 'event' : 'mission';
  return {...row, ...bounds, key: `${prefix}_${row.id}_${bounds.start}`, premium: row.kind === 'premium' || !!row.premium};
}

function reject(field) {
  throw new TypeError(`Invalid Nova badge configuration: ${field}`);
}

// Reject a bad administrative write in full. Reads of an externally edited
// document must still serve valid badges without enabling a malformed reward.
function configuredRows(value, field, parse, strict) {
  if (!Array.isArray(value) || value.length > 64) {
    if (strict) reject(field);
    return [];
  }
  const rows = [], ids = new Set(), paths = new Set();
  for (const item of value) {
    const row = parse(item);
    if (!row || ids.has(row.id) || row.asset && paths.has(row.asset)) {
      if (strict) reject(field);
      continue;
    }
    ids.add(row.id);
    if (row.asset) paths.add(row.asset);
    rows.push(row);
  }
  return rows;
}

function validatePolicy(config, thresholds, limit) {
  if (!fields(config, ['badges', 'events', 'missions', 'extras', 'thresholds', 'dailyXpLimit', 'multipliers', 'revision'])) reject('keys');
  if (config.thresholds !== undefined && config.thresholds !== thresholds) reject('thresholds');
  if (config.dailyXpLimit !== undefined && config.dailyXpLimit !== limit) reject('dailyXpLimit');
  if (config.multipliers !== undefined && (!Array.isArray(config.multipliers) || config.multipliers.length > 100 ||
      !config.multipliers.every(entry => fields(entry, ['start', 'end', 'multiplier']) &&
        integer(entry.start, 0, 8.64e15) && integer(entry.end, entry.start + 1, 8.64e15) &&
        Number.isFinite(entry.multiplier) && entry.multiplier >= 1 && entry.multiplier <= 10))) reject('multipliers');
}

function badgeCatalog(now, config = {}, {strict = false} = {}) {
  if (!isRecord(config)) {
    if (strict) reject('config');
    config = {};
  }
  const thresholds = rankThresholds(config);
  const {dailyXpLimit: dailyXp, multiplier} = xpPolicy(config, now);
  if (strict) validatePolicy(config, thresholds, dailyXp);
  const additions = config.extras === undefined ? [] : configuredRows(config.extras, 'extras', extraBadge, strict);
  const rankRows = thresholds === defaultThresholds ? defaultRanks : rankBadges(thresholds);
  const byId = new Map([...definitions, ...rankRows, ...additions].map(b => [b.id, b]));
  if (isRecord(config.badges)) {
    for (const [id, patch] of Object.entries(config.badges)) {
      const existing = byId.get(id);
      const next = existing && overrideRule(existing, patch);
      if (next) byId.set(id, next);
      else if (strict) reject(`badges.${id}`);
    }
  } else if (strict && config.badges !== undefined) reject('badges');
  const missions = configuredRows(config.missions === undefined ? initialMissions : config.missions, 'missions',
    row => offer(row, false, now, byId, 0), strict);
  const mainGoals = missions.reduce((total, row) => total + Number(row.kind === 'seasonal' && row.start <= now && now < row.end), 0);
  const events = configuredRows(config.events === undefined ? initialEvents(now, mainGoals).filter(row => row.target > 0) : config.events,
    'events', row => offer(row, true, now, byId, mainGoals), strict);
  const eventByBadge = new Map();
  for (const event of events) {
    for (const id of event.badgeIds) {
      if (!eventByBadge.has(id) || event.start <= now && (!event.end || now < event.end)) eventByBadge.set(id, event.id);
    }
  }
  const badges = [];
  for (const badge of byId.values()) {
    const eventId = badge.eventId ?? eventByBadge.get(badge.id);
    if (badge.eventId && !events.some(event => event.id === badge.eventId && event.badgeIds.includes(badge.id))) {
      if (strict) reject(`badges.${badge.id}.eventId`);
      const {eventId: unused, ...rule} = badge;
      badges.push(rule);
    } else badges.push(eventId ? {...badge, eventId} : badge);
  }
  const extras = additions.map(({id, group, name, asset}) => ({id, group, name, asset}));
  return {badges, events, missions, thresholds, dailyXp, multiplier, extras};
}

module.exports = {badgeCatalog, claimMetrics};
