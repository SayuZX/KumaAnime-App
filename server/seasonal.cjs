'use strict';

const {db} = require('../functions/lib/src/core/firebase.js');
const {map, list} = require('./nova-access-common.cjs');
const bundled = require('../assets/seasonal/calendar.json');

const configRef = db.doc('app_config/nova_seasonal');
const offsets = {WIB: 7, WITA: 8, WIT: 9};
const designs = new Map(bundled.map(({asset}) => [asset, `nova_day_${asset.slice(0, -5)}`]));
const title = value => typeof value === 'string' ? value.trim() : '';

function parseYear(year, rows) {
  if (!/^20(?:2[7-9]|[3-9]\d)$/.test(year) || !list(rows, 512)) return;
  const days = new Map();
  for (const row of rows) {
    if (!map(row)) return;
    const {date, holiday, asset} = row;
    const id = designs.get(asset);
    if (!id || typeof holiday !== 'boolean' || typeof date !== 'string' ||
        !/^\d{4}-\d\d-\d\d$/.test(date) || date.slice(0, 4) !== year) return;
    const at = Date.parse(date);
    if (!Number.isFinite(at) || new Date(at).toISOString().slice(0, 10) !== date) return;
    const occasion = {id, date, holiday, title: title(row.title)};
    if (!occasion.title || occasion.title.length > 120) return;
    if (row.titleEn !== undefined) {
      occasion.titleEn = title(row.titleEn);
      if (!occasion.titleEn || occasion.titleEn.length > 120) return;
    }
    const day = days.get(date) ?? [];
    if (day.some(item => item.id === id)) return;
    day.push(occasion);
    days.set(date, day);
  }
  for (const day of days.values()) day.sort((a, b) => b.holiday - a.holiday);
  return days;
}

const local = {offset: offsets.WIB, years: {'2027': parseYear('2027', bundled)}};
function calendar({zone = 'WIB', calendars = {}}) {
  if (typeof zone !== 'string' || !Object.hasOwn(offsets, zone) || !map(calendars) || Object.keys(calendars).length > 8) return local;
  const years = {...local.years};
  for (const [year, rows] of Object.entries(calendars)) {
    const days = parseYear(year, rows);
    if (!days) return local;
    years[year] = days;
  }
  return {offset: offsets[zone], years};
}

// Read inside the account transaction, but validate and index a revision just once.
let cached;
async function currentCalendar(tx) {
  const snapshot = await tx.get(configRef);
  if (!snapshot.exists) return local;
  if (!cached?.version.isEqual(snapshot.updateTime)) {
    cached = {version: snapshot.updateTime, value: calendar(snapshot.data())};
  }
  return cached.value;
}

const ownsSeasonal = (account, id) => account.seasonalBadges?.[id]?.id === id;
const seasonalReceipts = account => Object.values(account.seasonalBadges ?? {});

async function grantSeasonal(tx, account, now) {
  const {offset, years} = await currentCalendar(tx);
  const date = new Date(now + offset * 3_600_000).toISOString().slice(0, 10);
  const day = years[date.slice(0, 4)]?.get(date);
  if (!day) return false;
  let granted = false;
  for (const occasion of day) {
    if (ownsSeasonal(account, occasion.id)) continue;
    account.seasonalBadges ??= {};
    account.seasonalBadges[occasion.id] = {...occasion, at: now};
    account.badgeFresh.push(occasion.id);
    granted = true;
  }
  return granted;
}

module.exports = {grantSeasonal, ownsSeasonal, seasonalReceipts};
