'use strict';

const {windowAt} = require('../functions/lib/src/quests/progress.js');

const thresholds = [0, 100, 400, 900, 1600, 2500, 4900, 8100, 14400];
const tiers = [
  ['Bronze', 'Your first step into Nova.', 'Langkah pertamamu di Nova.'],
  ['Silver', 'A familiar face in the community.', 'Sosok yang mulai dikenal di komunitas.'],
  ['Gold', 'Your discoveries are becoming a collection.', 'Penemuanmu mulai menjadi koleksi.'],
  ['Platinum', 'You have made exploration a habit.', 'Menjelajah sudah menjadi kebiasaanmu.'],
  ['Diamond', 'A steady companion across seasons.', 'Teman setia dari musim ke musim.'],
  ['Master', 'A veteran of Nova’s many worlds.', 'Veteran dari berbagai dunia Nova.'],
  ['Grandmaster', 'A guide for the next generation.', 'Pemandu bagi generasi berikutnya.'],
  ['Celestial', 'Your constellation lights the way.', 'Rasi bintangmu menerangi jalan.'],
  ['Nova Legend', 'The highest honor in Nova.', 'Penghargaan tertinggi di Nova.'],
];
const tierRarity = ['common', 'uncommon', 'uncommon', 'rare', 'rare', 'epic', 'epic', 'legendary', 'mythic'];
const rankAt = xp => thresholds.findLastIndex(value => xp >= value);

const achievements = [
  ['start', 'common', 'login', 1, 5, 'First light', 'Cahaya pertama', 'Sign in to Nova.', 'Masuk ke Nova.'],
  ['anime', 'uncommon', 'anime', 3, 15, 'Episode explorer', 'Penjelajah episode',
    'Finish three different anime episodes.', 'Selesaikan tiga episode anime yang berbeda.'],
  ['movie', 'rare', 'movie', 2, 20, 'Double feature', 'Dua film',
    'Finish two different movies.', 'Selesaikan dua film yang berbeda.'],
  ['manga', 'uncommon', 'reading', 3, 15, 'Page turner', 'Pembaca tekun',
    'Read three chapters with history sync on.', 'Baca tiga bab dengan sinkronisasi riwayat aktif.'],
  ['music', 'uncommon', 'music', 3, 10, 'On repeat', 'Putar lagi',
    'Save three different songs to your wishlist.', 'Simpan tiga lagu berbeda ke daftar keinginanmu.'],
  ['social', 'common', 'message', 5, 5, 'Break the ice', 'Cairkan suasana',
    'Earn 5 XP from original NChat messages.', 'Dapatkan 5 XP dari pesan asli di NChat.'],
  ['community', 'rare', 'community', 10, 15, 'A familiar voice', 'Suara yang akrab',
    'Earn 10 XP in public communities.', 'Dapatkan 10 XP di komunitas publik.'],
  ['clan', 'epic', 'clan', 50, 25, 'Stronger together', 'Kuat bersama',
    'Contribute 50 XP to your clan.', 'Sumbangkan 50 XP untuk klanmu.'],
  ['world', 'epic', 'world', 5, 25, 'New horizons', 'Cakrawala baru',
    'Improve your Nova World score on five days.', 'Tingkatkan skor Nova World pada lima hari berbeda.'],
  ['event', 'rare', 'event', 1, 10, 'On the guest list', 'Dalam daftar tamu',
    'RSVP to a public community event.', 'Daftar ke acara komunitas publik.'],
  ['seasonal', 'legendary', 'earned', 500, 40, 'Season star', 'Bintang musim',
    'Earn 500 XP this season for a limited badge.', 'Kumpulkan 500 XP musim ini untuk lencana terbatas.'],
  ['hidden', 'mythic', 'bestStreak', 30, 50, 'Thirty sunrises', 'Tiga puluh fajar',
    'Sign in for 30 consecutive days.', 'Masuk selama 30 hari berturut-turut.'],
];

const missions = [
  ['daily', 'daily', 'common', 'completion', 1, 5, 'A good start', 'Awal yang baik',
    'Complete one quest today.', 'Selesaikan satu misi hari ini.'],
  ['weekly', 'weekly', 'uncommon', 'completion', 4, 15, 'Keep going', 'Terus melangkah',
    'Complete four quests this week.', 'Selesaikan empat misi minggu ini.'],
  ['monthly', 'monthly', 'rare', 'completion', 15, 30, 'A month of quests', 'Sebulan penuh misi',
    'Complete 15 quests this month.', 'Selesaikan 15 misi bulan ini.'],
  ['seasonal', 'seasonal', 'legendary', 'login', 20, 45, 'A season in Nova', 'Semusim di Nova',
    'Sign in on 20 different days this season.', 'Masuk pada 20 hari berbeda musim ini.'],
  ['clan', 'weekly', 'epic', 'clan', 25, 15, 'Rally the clan', 'Satukan klan',
    'Contribute 25 clan XP this week.', 'Sumbangkan 25 XP klan minggu ini.'],
  ['community', 'weekly', 'rare', 'community', 5, 10, 'Community circle', 'Lingkar komunitas',
    'Earn 5 XP in public communities this week.', 'Dapatkan 5 XP di komunitas publik minggu ini.'],
];

function catalog(now) {
  const windows = Object.fromEntries(['daily', 'weekly', 'monthly', 'seasonal', 'all'].map(p => [p, windowAt(p, now)]));
  function item(group, period, [id, rarity, metric, target, xp, title, titleId, description, descriptionId]) {
    const {start, end} = windows[period];
    const name = `${group}_${id}`;
    const badge = group !== 'achievement' ? '' : period === 'seasonal' ? `seasonal_${start}` : id;
    return {group, name, metric, id, category: id, period, key: `${name}_${start}`, title, titleId, description,
      descriptionId, rarity, target, xp, badge, resetAt: end};
  }
  const ranks = tiers.map(([title, description, descriptionId], rank) => {
    const id = `rank_${rank}`;
    return {group: 'rank', name: id, metric: 'xp', id, rank, title, titleId: title, description, descriptionId,
      key: id, category: 'rank', period: 'all', rarity: tierRarity[rank], target: thresholds[rank], xp: 0, badge: id, resetAt: 0};
  });
  return {windows, definitions: [
    ...achievements.map(row => item('achievement', row[0] === 'seasonal' ? 'seasonal' : 'all', row)),
    ...missions.map(([id, period, ...row]) => item('mission', period, [id, ...row])), ...ranks,
  ]};
}

module.exports = {catalog, rankAt};
