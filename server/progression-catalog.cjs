'use strict';

const {windowAt} = require('../functions/lib/src/quests/progress.js');

const {badgeCatalog} = require('./badge-catalog.cjs');

// Receipt IDs and XP values predate the 3D collection. Never key a payment by
// a translated display name, catalog index, mutable target or campaign version.
const achievements = [
  ['start', 'nova_first_light', 5], ['anime', 'nova_episode_explorer', 15],
  ['movie', 'nova_double_feature', 20], ['manga', 'nova_page_turner', 15],
  ['music', 'nova_on_repeat', 10], ['social', 'nova_break_the_ice', 5],
  ['community', 'nova_a_familiar_voice', 15], ['clan', 'nova_stronger_together', 25],
  ['world', 'nova_new_horizon', 25], ['event', 'nova_on_the_guest_list', 10],
  ['seasonal', 'nova_season_star', 40], ['hidden', 'nova_hidden_achievement', 50],
];
const legacy = Object.freeze(Object.fromEntries(achievements.map(([id, badgeId]) => [id, badgeId])));
const rarity = value => value === 'limited' ? 'legendary' : value === 'exclusive' ? 'mythic' : value;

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

function catalog(now, config, prepared = badgeCatalog(now, config)) {
  const byId = new Map(prepared.badges.map(badge => [badge.id, badge]));
  const windows = Object.fromEntries(['daily', 'weekly', 'monthly', 'seasonal', 'all'].map(p => [p, windowAt(p, now)]));
  function item(group, period, [id, rarity, metric, target, xp, title, titleId, description, descriptionId]) {
    const {start, end} = windows[period];
    const name = `${group}_${id}`;
    const badge = group !== 'achievement' ? '' : period === 'seasonal' ? `seasonal_${start}` : id;
    return {group, name, metric, id, category: id, period, key: `${name}_${start}`, title, titleId, description,
      descriptionId, rarity, target, xp, badge, resetAt: end};
  }
  const awards = achievements.map(([id, badgeId, xp]) => {
    const rule = byId.get(badgeId);
    const {metric, target, name, requirement, period} = rule;
    const award = item('achievement', period, [id, rarity(rule.rarity), metric, target, xp,
      name.en, name.id, requirement.en, requirement.id]);
    award.hidden = rule.hidden;
    return award;
  });
  const together = item('achievement', 'all', ['together', 'uncommon', 'togetherMinutes', 5, 10,
    'In sync', 'Seirama', 'Watch with another member for 5 minutes in Nova Together.',
    'Tonton bersama anggota lain selama 5 menit di Nova Together.']);
  together.category = 'community';
  together.badge = '';
  awards.push(together);
  const ranks = prepared.badges.filter(badge => badge.group === 'rank').map(({tier, name, requirement, rarity: tierRarity}) => {
    const rank = tier - 1;
    const id = `rank_${rank}`;
    return {group: 'rank', name: id, metric: 'xp', id, rank, title: name.en, titleId: name.id,
      description: requirement.en, descriptionId: requirement.id, key: id, category: 'rank', period: 'all',
      rarity: rarity(tierRarity), target: prepared.thresholds[rank], xp: 0, badge: id, resetAt: 0};
  });
  return {windows, definitions: [
    ...awards, ...missions.map(([id, period, ...row]) => item('mission', period, [id, ...row])), ...ranks,
  ]};
}

module.exports = {catalog, legacy};
