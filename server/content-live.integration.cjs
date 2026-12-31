'use strict';
// Run separately from the offline suite. Only public, licensed provider endpoints are contacted.
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {mkdtempSync, rmSync, writeFileSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {performance} = require('node:perf_hooks');
const dir = mkdtempSync(join(tmpdir(), 'nova-content-live-'));
process.env.NOVA_DATABASE = join(dir, 'live.sqlite');
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
const {gateway} = require('./nchat.cjs');
const {db} = require('../functions/lib/src/core/firebase.js');
const {server, stopLive} = gateway({mode: 'active'});
const selection = new Set(process.argv.slice(2));
const fixtures = {};
async function read(action, id, params = {}) {
  const response = await fetch(`http://127.0.0.1:${server.address().port}/v2/catalog`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({action, id, locale: 'id', ...params}),
    signal: AbortSignal.timeout(26000),
  });
  const body = await response.json();
  assert.equal(response.status, 200, `${id || params.kind}: ${body.error?.code} ${body.error?.message}`);
  return body.result.result;
}
async function check(name, work) {
  if (selection.size && !selection.has(name)) return;
  const start = performance.now();
  try {
    const result = await work();
    console.log(name, JSON.stringify(result), `${Math.round(performance.now() - start)}ms`);
  } catch (error) {
    process.exitCode = 1;
    console.error(name, error.message);
  }
}
async function probe() {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  await check('tvmaze', async () => {
    const item = await read('detail', 'tvmaze:1');
    const episodes = await read('units', item.id);
    const localized = await read('detail', 'tvmaze:63060');
    assert.equal(localized.languageCode, 'id');
    assert.equal(item.seasons.length, 3);
    assert.ok(episodes.items.some((unit) => unit.season === 3 && unit.number === 13));
    assert.equal(item.playable, false);
    return [item.title, item.seasons.length, episodes.items.length, localized.title];
  });
  await check('togetherAnime', async () => {
    const entry = await read('detail', 'commonsanime:38914840');
    assert.equal(entry.kind, 'anime');
    assert.ok(entry.playable);
    const grant = await read('resolve', entry.id, {unitId: entry.units[0].id});
    assert.ok(grant.sources.some(s => s.license && s.format === 'webm' && s.url.startsWith('https://')));
    return [entry.title, grant.durationSeconds, grant.sources.map(s => s.height)];
  });
  await check('drama', async () => {
    const list = await read('search', undefined, {kind: 'series', filters: {collection: 'asian-drama', playable: true}});
    const entry = list.items.find(row => row.id === 'commonsdrama:68630790');
    assert.ok(entry?.playable, JSON.stringify(list.unavailable));
    const detail = await read('detail', entry.id);
    const episodes = await read('units', detail.id);
    const episode = episodes.items.find(row => row.id === '6');
    assert.ok(episode);
    const grant = await read('resolve', detail.id, {unitId: episode.id});
    assert.ok(grant.sources.some(source => source.license && source.url.startsWith('https://')));
    fixtures.drama = {item: detail, unit: grant};
    return [detail.title, episode.number, grant.sources.map(row => row.format)];
  });
  await check('indonesia', async () => {
    const list = await read('search', undefined, {kind: 'comic', filters: {country: 'ID', playable: true}});
    const entry = list.items.find(row => row.playable);
    assert.ok(entry, JSON.stringify(list.unavailable));
    const detail = await read('detail', entry.id);
    const chapters = await read('units', detail.id);
    const first = chapters.items[0];
    const chapter = await read('resolve', detail.id, {unitId: first.id});
    assert.ok(chapter.license && chapter.pages.length && chapter.pages.every(url => url.startsWith('https://')));
    fixtures.indonesia = {item: detail, unit: chapter};
    return [detail.title, chapter.language, chapter.pages.length, chapter.downloadable];
  });
  await check('letsread', async () => {
    const detail = await read('detail', 'letsread:8652488e-c9b3-4df1-95d9-0c45058324de');
    const chapter = await read('resolve', detail.id, {unitId: '1'});
    assert.equal(chapter.language, 'id');
    assert.ok(chapter.pages.length > 1 && chapter.license);
    assert.equal(chapter.pageCaptions.length, chapter.pages.length);
    assert.ok(chapter.pageCaptions.some(caption => caption.trim()));
    return [detail.title, chapter.language, chapter.pages.length];
  });
  await check('commonsmanga', async () => {
    const item = await read('detail', 'commonsmanga:hokusai');
    const pages = await read('resolve', item.id, {unitId: '15'});
    assert.ok(pages.downloadable && pages.pages.length > 0);
    assert.equal(item.chapterCount, 15);
    return [item.title, item.chapterCount, item.units.reduce((t, v) => t + v.pageCount, 0)];
  });
  await check('wikidata', async () => {
    const item = await read('detail', 'wikidata:Q107585555');
    assert.equal(item.kind, 'movie');
    assert.equal(item.playable, false);
    assert.equal(item.sources.length, 0);
    assert.equal(item.providers.find(p => p.playable)?.id, 'commonsfilm:29678708');
    return [item.title, item.year, item.providers[0].id];
  });
  await check('wikianime', async () => {
    const item = await read('detail', 'wikianime:Q25929253');
    assert.equal(item.status, 'completed');
    assert.equal(item.episodeCount, 220);
    assert.equal(item.playable, false);
    return [item.title, item.status, item.episodeCount];
  });
  await check('chapter201', async () => {
    const chapters = await read('units', 'wikianime:Q482715', {page: 11});
    assert.ok(chapters.items.some((c) => c.number >= 201));
    return chapters.items.slice(0, 2).map((c) => c.number);
  });
  await check('mangaupdates', async () => {
    const item = await read('detail', 'mangaupdates:17360452316');
    assert.equal(item.kind, 'manga');
    assert.equal(item.playable, false);
    return [item.title, item.chapterCount];
  });
  await check('peppercarrot', async () => {
    const item = await read('detail', 'peppercarrot:peppercarrot');
    const unit = await read('resolve', item.id, {unitId: '1'});
    assert.equal(unit.language, 'id');
    assert.equal(unit.pages.length, unit.pageCount);
    assert.ok(unit.downloadable);
    return [item.title, item.chapterCount, unit.language, unit.pages.length];
  });
  await check('strip', async () => {
    const {units, ...item} = await read('detail', 'peppercarrot:miniFantasyTheater');
    const unit = await read('resolve', item.id, {unitId: '1'});
    assert.equal(unit.pages.length, 1);
    assert.ok(unit.downloadable);
    fixtures.strip = {item, unit};
    return [item.title, units.length, unit.pages.length];
  });
  await check('commonsfilm', async () => {
    const id = 'commonsfilm:29678708';
    const unit = await read('resolve', id, {unitId: 'film'});
    const licensed = unit.sources.find((s) => s.format === 'webm' && s.downloadable);
    assert.ok(licensed?.subtitles.some((t) => t.language === 'id' && t.downloadable && t.license));
    fixtures.subtitle = licensed.subtitles.find((track) => track.language === 'id');
    return [unit.title, licensed.format, licensed.bytes, licensed.subtitles.map((s) => s.language)];
  });
  await check('short', async () => {
    const {units, ...item} = await read('detail', 'commonsfilm:145780368');
    const unit = await read('resolve', item.id, {unitId: 'film'});
    const source = unit.sources
      .filter((s) => s.format === 'webm' && s.downloadable)
      .sort((a, b) => a.height - b.height)[0];
    assert.ok(source);
    fixtures.short = {item, unit: {...unit, sources: [source]}};
    return [item.title, source.height, source.format];
  });
  await check('ongoing', async () => {
    const result = await read('search', undefined, {kind: 'anime', sort: 'ongoing'});
    assert.ok(result.items.some((i) => i.status === 'ongoing'));
    return [result.items.length, result.unavailable];
  });
  await check('adaptive', async () => {
    const unit = await read('resolve', 'commonsfilm:63540224', {unitId: 'film'});
    const formats = unit.sources.map((s) => s.format);
    assert.ok(formats.includes('hls') && formats.includes('dash') && formats.includes('webm'), formats.join(','));
    fixtures.adaptive = unit;
    return [unit.title, formats];
  });
  if (process.env.NOVA_QA_GRANTS && Object.keys(fixtures).length) {
    const data = Buffer.from(JSON.stringify(fixtures)).toString('base64');
    writeFileSync(process.env.NOVA_QA_GRANTS, JSON.stringify({NOVA_QA_GRANTS: data}), {flag: 'wx', mode: 0o600});
  }
}
probe().finally(async () => {
  stopLive();
  server.close();
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});
