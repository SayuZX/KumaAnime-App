'use strict';

const {windowAt} = require('../functions/lib/src/quests/progress.js');
const {xpPolicy, rewardXp} = require('../functions/lib/src/quests/xp.js');

const defaults = Object.freeze([0, 500, 1500, 3500, 7500, 15000, 30000, 60000, 100000, 200000]);
const maxLegacyRank = 8;
const seasonId = at => `nova-${windowAt('seasonal', at).start}`;

function rankThresholds(config) {
  const values = config?.thresholds;
  if (!Array.isArray(values) || values.length !== defaults.length || values[0] !== 0) return defaults;
  for (let i = 1; i < values.length; ++i) {
    if (!Number.isSafeInteger(values[i]) || values[i] <= values[i - 1] || values[i] > 1e9) return defaults;
  }
  return values;
}

function rankAt(xp, thresholds = defaults) {
  return Math.max(0, thresholds.findLastIndex(minimum => xp >= minimum));
}

// Keep the original promotion and claim keys. A previous ladder can establish
// a historical promotion, but cannot qualify a member for a higher threshold.
function recordRanks(account, tiers, xp, seasonXp, now) {
  const season = seasonId(now);
  const previous = account.seasonHistory?.[0];
  const seasonal = previous?.seasonId === season ? previous.rank : -1;
  let changed = false;
  for (const {name, key, rank, target} of tiers) {
    if (seasonXp >= target && rank > seasonal) {
      account.seasonHistory ??= [];
      account.seasonHistory.unshift({rank, xp: seasonXp, at: now, seasonId: season});
      changed = true;
    }
    if (xp < target) continue;
    const record = account.unlocks?.[name];
    if (record?.key === key && record.xp >= target) continue;
    account.unlocks ??= {};
    if (record?.at) {
      account.pastRanks ??= [];
      account.pastRanks.unshift({rank, xp: record.xp, at: record.at, seasonId: seasonId(record.at)});
    }
    // Imported XP proves eligibility but cannot tell us a promotion date.
    const inherited = rank > 0 && (account.baselineXp ?? 0) >= target;
    account.unlocks[name] = {key, at: inherited ? 0 : now, xp};
    changed = true;
  }
  return changed;
}

function rankState(account, source, xp, now, config) {
  const thresholds = rankThresholds(config);
  const seasonXp = source.seasonal.earned ?? 0;
  const history = [...(account.pastRanks ?? [])];
  for (let rank = 0; rank < thresholds.length; rank++) {
    const record = account.unlocks?.[`rank_${rank}`];
    if (!record?.at || rank === 0 && account.baselineXp >= thresholds[1]) continue;
    history.push({rank, at: record.at, xp: record.xp, seasonId: seasonId(record.at)});
  }
  history.sort((a, b) => b.at - a.at || b.rank - a.rank);
  return {rank: rankAt(xp, thresholds), seasonRank: rankAt(seasonXp, thresholds), seasonXp,
    thresholds, history, seasonHistory: account.seasonHistory ?? [], ...xpPolicy(config, now)};
}

module.exports = {maxLegacyRank, rankThresholds, rankAt, recordRanks, rankState, xpPolicy, rewardXp};
