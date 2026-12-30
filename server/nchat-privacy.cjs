'use strict';

const {accessPolicy, mayAccess} = require('../functions/lib/src/nchat/privacy.js');
const {publicProfile} = require('./nova-access-profiles.cjs');
const {canChat, map, text} = require('./nova-access-common.cjs');

const actions = ['messagePrivacy', 'callPrivacy', 'videoCallPrivacy', 'friendPrivacy', 'friendsPrivacy', 'boardPrivacy', 'wishlistPrivacy'];

function profileAccess(permits) {
  return Object.fromEntries(actions.map(key => [key, permits(key)]));
}

const visibility = {
  avatarPrivacy: ['avatar','avatarUrl','photoURL','avatarFrameId','avatarDecorationId','frame',
    'nameplate','nameplateId','nameplateValidUntil','profileEffect'],
  bannerPrivacy: ['banner','bannerUrl','bannerSeed'], bioPrivacy: ['bio','aboutMe','pronouns','country','countryCode'],
  activityPrivacy: ['customStatus'], watchingPrivacy: ['episodesWatched'], friendsPrivacy: ['mutualServers'],
  connectionsPrivacy: ['socialLinks','connections'], achievementPrivacy: ['badges','badge','xp','level','episodesWatched'],
};

async function visibleProfile(ctx, profile, owner) {
  if (owner === ctx.uid) return profile;
  const permits = await accessPolicy(ctx.tx, ctx.db, owner, ctx.uid, ctx.dependencies);
  const view = publicProfile(profile, permits);
  if (canChat(profile) && !profile.deletedAt && await ctx.chat()) view.profileAccess = profileAccess(permits);
  if (profile.createdAt && permits('achievementPrivacy')) view.achievementsVisible = true;
  for (const [key, fields] of Object.entries(visibility)) {
    if (!permits(key)) for (const field of fields) delete view[field];
  }
  if (profile.shareActivity === true && profile.nchatPrefs?.presence !== 'offline' &&
      permits('activityPrivacy') && map(profile.liveActivity)) {
    const active = {};
    for (const key of ['watching','reading','listening','world']) {
      const entry = profile.liveActivity[key];
      const permission = key === 'reading' ? 'watchingPrivacy' : `${key}Privacy`;
      if (permits(permission) && Number.isSafeInteger(entry?.until) && entry.until > Date.now() && text(entry.title, 512)) {
        active[key] = {title:entry.title,until:entry.until};
      }
    }
    if (Object.keys(active).length) view.liveActivity = active;
  }
  return view;
}

module.exports = {mayAccess, profileAccess, visibleProfile};
