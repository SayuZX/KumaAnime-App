'use strict';

const {test, after} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const directory = mkdtempSync(join(tmpdir(), 'nova-reader-'));
process.env.NOVA_DATABASE = join(directory, 'reading.sqlite');
const {db} = require('../../functions/lib/src/core/firebase.js');
const {novaProgression} = require('../progression.cjs');
const {contentService} = require('./index.cjs');
const {observe} = require('./admin.cjs');
const {normalize} = require('./core/catalog.cjs');

after(async () => {
  await db.terminate();
  rmSync(directory, {recursive: true, force: true});
});

test('paced licensed one-shots unlock both reading milestones and pay the daily quest once across devices', async t => {
  const now = Date.UTC(2028, 0, 10, 12);
  t.mock.timers.enable({apis: ['Date'], now});
  const uid = 'reader';
  const request = data => ({auth: {uid, token: {uid, firebase: {sign_in_provider: 'password'}}}, data: {owner: uid, ...data}});
  const content = contentService(db);
  const sync = (...changes) => content.run(request({action: 'track.sync', account: uid, locale: 'id', after: 0, changes}));
  const badges = () => novaProgression.run(request({action: 'badges'}));
  const claim = (key, extra) => novaProgression.run(request({action: 'claimBadgeEvent', key, ...extra}));
  const item = {id: 'archive:book', kind: 'comic', title: 'Book', status: 'completed', year: 2020,
    poster: '', genres: [], authors: [], studios: [], chapterCount: 50, episodeCount: 0};
  const progress = (unitId, complete) => ({item, key: 'progress', at: Date.now(),
    value: {unitId, position: 1, total: 1, fraction: complete ? 700000 : 0, complete}});
  const provider = {id: 'archive', kinds: ['comic'], hosts: ['example.org'], license: 'metadata'};
  const units = Array.from({length: 50}, (_, i) => ({id: String(i), number: i + 1, license: 'CC0',
    pages: [`https://example.org/${i}.png`]}));
  const detail = {action: 'detail', id: 'book'};
  assert.throws(() => normalize(provider, detail, {...item, units: [{...units[0], license: ''}]}), /unlicensed_pages/);
  await observe(db, [normalize(provider, detail, {...item, units})]);
  await db.doc(`users/${uid}`).create({uid, role: 'member', anonymous: false, xp: 0});
  await sync({key: 'enabled', value: true, at: now - 1}, progress('invented', false), progress('0', true));
  t.mock.timers.tick(7000);
  await sync(progress('invented', true), progress('0', true));
  const mission = state => state.missions.find(row => row.id === 'daily_reading');
  const badge = (state, id) => state.inventory.find(row => row.id === id);
  const before = await badges();
  assert.equal(mission(before).progress, 0);
  await assert.rejects(claim(mission(before).key), /progression_locked/);
  await assert.rejects(claim(mission(before).key, {xp: 9999}), {code: 'invalid-argument'});
  for (let i = 0; i < units.length; i++) {
    if (i && i % 20 === 0) t.mock.timers.tick(86400000);
    t.mock.timers.tick(1000);
    await sync(progress(units[i].id, false));
    t.mock.timers.tick(6000);
    await sync(progress(units[i].id, true));
    if (i === 2) {
      const offer = mission(await badges());
      assert.equal(offer.eligible, true);
      await Promise.all([claim(offer.key), claim(offer.key)]);
      const paid = await badges();
      assert.equal(paid.xp, offer.xp);
      assert.equal(mission(paid).eligible, false);
      assert.equal(mission(paid).history.length, 1);
    }
    if (i === 24) {
      const halfway = await badges();
      assert.equal(badge(halfway, 'nova_page_turner').owned, true);
      assert.equal(badge(halfway, 'nova_screen_manga_reader').owned, false);
    }
  }
  const earned = await badges();
  assert.equal(badge(earned, 'nova_screen_manga_reader').owned, true);
  t.mock.timers.tick(7000);
  await sync(progress('0', true));
  const totals = await db.doc(`nova_rank/user/total/${uid}`).get();
  assert.equal(totals.get('reading'), 50);
  assert.equal(totals.get('mangaChapters'), 50);
  assert.equal((await badges()).xp, mission(before).xp);
});
