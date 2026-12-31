'use strict';
const {test, after} = require('node:test');
const assert = require('node:assert/strict');
const {setTimeout: delay} = require('node:timers/promises');
const {mkdtempSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {ContentEngine} = require('./core/engine.cjs');
const {HealthMonitor, RequestManager, digest, failure} = require('./core/request.cjs');
const {aggregate, normalize, parseInput} = require('./core/catalog.cjs');
const dir = mkdtempSync(join(tmpdir(), 'nova-catalog-'));
process.env.NOVA_DATABASE = join(dir, 'catalog.sqlite');
process.env.NOVA_NCHAT_OUTBOX = '1';
const {db} = require('../../functions/lib/src/core/firebase.js');
const {projectRelease, CatalogJobs} = require('./schedulers/releases.cjs');
const {moderate, observe, verifyRequests} = require('./admin.cjs');
const {rulePath} = require('./request-matches.cjs');
const {contentRequestChange} = require('../../functions/lib/src/requests/callables.js');
after(async () => {
  await db.terminate();
  rmSync(dir, {recursive: true, force: true});
});

const source = {
  id: 'series',
  name: 'Series',
  site: 'https://example.org/',
  kinds: ['series'],
  priority: 10,
  hosts: ['example.org'],
  license: 'metadata',
  minIntervalMs: 500,
  ttlMs: 3600000,
  enabled: true,
};
const page = (name, id = 'series:1') => ({
  id,
  title: name,
  year: 2024,
  kind: 'series',
  originalTitle: 'Dawn',
  externalIds: {imdb: 'tt1'},
  genres: ['Adventure', 'Drama'],
  countryCode: 'JP',
  languages: ['id', 'en'],
});
const engine = (providers, now = Date.now) =>
  new ContentEngine({db, providers, now, moderate, observe, verifyRequests});

test('concurrent requests share a fetch, not cancellation; last cancellation releases the socket', async () => {
  const wait = Promise.withResolvers();
  const start = Promise.withResolvers();
  let count = 0;
  const http = new RequestManager({
    request: async (url, {signal}) => {
      count++;
      start.resolve(signal);
      await wait.promise;
      return Response.json({name: 'Dawn'});
    },
  });
  const a = new AbortController(),
    b = new AbortController();
  const first = http.context(source, {}, a.signal).json(source.site);
  const second = http.context(source, {}, b.signal).json(source.site);
  const shared = await start.promise;
  a.abort();
  await assert.rejects(first, {name: 'AbortError'});
  assert.equal(shared.aborted, false);
  wait.resolve();
  assert.equal((await second).name, 'Dawn');
  assert.equal((await http.context(source, {}, b.signal).json(source.site)).name, 'Dawn');
  assert.equal(count, 1);
  const active = Promise.withResolvers();
  const client = new RequestManager({
    request: (url, {signal}) => {
      active.resolve(signal);
      return delay(5000, null, {signal});
    },
  });
  const last = client.context(source, {}, b.signal).json(source.site);
  const transport = await active.promise;
  b.abort();
  await assert.rejects(last, {name: 'AbortError'});
  assert.ok(transport.aborted);
});

test('clearing a provider detaches a delayed response and cannot refill the cache with old data', async () => {
  let at = 1000, calls = 0;
  const started = Promise.withResolvers(), old = Promise.withResolvers();
  const manager = new RequestManager({
    now: () => at,
    wait: async ms => { at += ms; },
    request: async () => {
      if (++calls === 1) {
        started.resolve();
        return old.promise;
      }
      return Response.json({title: 'New'});
    },
  });
  const context = manager.context(source, {}, new AbortController().signal);
  const first = context.json(source.site);
  await started.promise;
  manager.clear(source.id);
  const fresh = context.json(source.site);
  old.resolve(Response.json({title: 'Old'}));
  await assert.rejects(first, /provider_changed/);
  assert.equal((await fresh).title, 'New');
  assert.equal((await context.json(source.site)).title, 'New');
  assert.equal(calls, 2);
});

test('conditional refresh, upstream cooldown and timeout are bounded per origin', async () => {
  let at = 1000;
  const starts = [];
  const http = new RequestManager({
    now: () => at,
    wait: async (ms) => {
      at += ms;
    },
    request: async (url, {headers}) => {
      starts.push(at);
      if (starts.length === 1) return new Response('busy', {status: 502});
      if (starts.length === 2) return Response.json({id: 7}, {headers: {etag: '"v1"'}});
      if (starts.length === 3) {
        assert.equal(headers.get('if-none-match'), '"v1"');
        return new Response(null, {status: 304});
      }
      return new Response(null, {status: 429, headers: {'Retry-After': '60'}});
    },
  });
  const ctx = http.context(source, {refresh: true}, new AbortController().signal);
  assert.equal((await ctx.json(source.site)).id, 7);
  assert.equal((await ctx.json(source.site)).id, 7);
  assert.deepEqual(starts, [1000, 1500, 2000]);
  for (const path of ['two', 'three'])
    await assert.rejects(ctx.json(source.site + path), {code: 'resource-exhausted'});
  assert.equal(starts.length, 4);
  await assert.rejects(ctx.json('https://other.example.org/'), {code: 'invalid-argument'});
  const slow = new RequestManager({
    request: async (url, {signal}) => {
      try {
        await delay(5000, null, {signal});
      } catch {
        throw signal.reason;
      }
    },
  });
  await assert.rejects(
    slow.context({...source, timeoutMs: 10}, {}, new AbortController().signal).json(source.site),
    {code: 'deadline-exceeded'}
  );
  const monitor = new HealthMonitor(() => at);
  for (let i = 0; i < 3; i++)
    await assert.rejects(
      monitor.run(source, async () => {
        throw failure('unavailable', 'upstream_io');
      })
    );
  assert.equal(monitor.stats(source.id).status, 'offline');
  await assert.rejects(
    monitor.run(source, async () => true),
    /circuit_open/
  );
  at += 60000;
  await monitor.run(source, async () => true);
  assert.equal(monitor.stats(source.id).status, 'online');
});

test('minimum rating is inclusive, excludes unrated titles and composes with region', () => {
  const input = parseInput({action: 'search', kind: 'series', filters: {minRating: 7.5, country: 'JP'}});
  const items = [
    {...page('Match'), rating: 7.5},
    {...page('Low'), rating: 7.4},
    {...page('Elsewhere'), countryCode: 'KR', rating: 9},
    page('Unknown'),
  ];
  assert.deepEqual(aggregate([{items}], input).items.map(row => row.title), ['Match']);
  for (const minRating of [-1, 11, '7', null, NaN]) {
    assert.throws(() => parseInput({action: 'search', filters: {minRating}}), {code: 'invalid-argument'});
  }
});

test('filters, aliases and strong IDs deduplicate without combining different works or licenses', () => {
  const title = page('Dawn');
  const other = {...page('暁', 'db:1'), aliases: ['Dawn'], playable: true};
  const remake = {...other, id: 'db:2', externalIds: {imdb: 'tt2'}};
  const result = aggregate(
    [{items: [title, other, remake, {...other, id: 'db:3', year: 2002}], more: true}],
    parseInput({
      action: 'search',
      query: 'Dwan',
      filters: {year: 2024, country: 'jp', language: 'id', genres: ['Drama', 'Adventure']},
    })
  );
  assert.equal(result.more, true);
  assert.deepEqual(
    result.items.map((item) => item.id),
    ['series:1', 'db:2']
  );
  assert.deepEqual(
    result.items[0].providers.map((p) => p.playable),
    [false, true]
  );
  assert.equal(result.items[0].playable, undefined);
  assert.deepEqual(
    aggregate([{items: [title, other]}], parseInput({action: 'search', query: '暁'})).items.map((i) => i.id),
    ['db:1']
  );
  const conflictingYear = {...other, id: 'db:4', year: 2025};
  assert.deepEqual(
    aggregate([{items: [title, conflictingYear]}], parseInput({action: 'search'})).items.map(i => i.id),
    ['series:1', 'db:4']
  );
  const comics = [
    ['a', '2025-01-01'],
    ['b', '2025-02-01'],
  ].map(([title, latestChapterDate]) => ({id: `books:${title}`, title, kind: 'comic', latestChapterDate}));
  assert.deepEqual(
    aggregate([{items: comics}], parseInput({action: 'search', sort: 'chapters'})).items.map((v) => v.title),
    ['b', 'a']
  );
  for (const input of [
    {kind: 'bad'},
    {page: 0},
    {filters: {genres: ['a', 1]}},
    {filters: {year: 0}},
    {query: 'x'.repeat(161)},
  ]) {
    assert.throws(() => parseInput({action: 'search', ...input}), {code: 'invalid-argument'});
  }
});

test('a catalog grant cannot authorize a movie, captions, downloads or a different page origin', () => {
  const input = {action: 'resolve', unitId: 'film'};
  const raw = {id: 'film', format: 'webm', url: source.site + 'video', license: 'Public domain'};
  const caption = {
    format: 'vtt',
    language: 'id',
    url: source.site + 'id',
    license: 'CC BY-SA',
    creditUrl: source.site + 'credits',
  };
  const offlineExpiresAt = '2090-01-01';
  const row = normalize(source, input, {
    id: 'film',
    downloadable: true,
    sources: [
      {...raw, license: ''},
      {...raw, drm: true},
      {...raw, expiresAt: 1},
      {...raw, url: 'file:///video'},
      {...raw, url: 'https://other.example.org/file'},
      {
        ...raw,
        subtitles: [
          {...caption, license: ''},
          {...caption, expiresAt: 1},
          {...caption, downloadable: true, offlineExpiresAt},
        ],
      },
      raw,
    ],
  });
  assert.equal(row.sources.length, 1);
  assert.equal(row.sources[0].downloadable, false);
  assert.deepEqual(row.sources[0].subtitles, [{...caption, label: 'id', downloadable: true, offlineExpiresAt}]);
  assert.throws(() => normalize(source, input, {id: 'film', pages: [source.site + 'a']}), {
    code: 'permission-denied',
  });
  assert.throws(
    () => normalize(source, input, {id: 'film', license: 'CC0', pages: ['https://other.example.org/a']}),
    {code: 'failed-precondition'}
  );
  assert.throws(() => normalize(source, input, {
    id: 'film', license: 'CC0', pageCount: 2, pages: [source.site + 'a'],
  }), /invalid_pages/);
  assert.throws(() => normalize(source, input, {id: 'other'}), /wrong_unit/);
});

test('page captions require exactly one bounded string per resolved, licensed page', () => {
  const unit = {id: '1', license: 'CC BY 4.0', pages: [source.site + 'a', source.site + 'b']};
  const resolve = pageCaptions => normalize(source, {action: 'resolve', unitId: '1'}, {...unit, pageCaptions});
  assert.deepEqual(resolve(['Judul', '']).pageCaptions, ['Judul', '']);
  for (const captions of [['x'], [2, 'y'], null, ['x'.repeat(2001), '']]) {
    assert.throws(() => resolve(captions), /invalid_page_captions/);
  }
  assert.throws(() => normalize(source, {action: 'detail', id: '1'}, {
    ...page('Dawn'), units: [{...unit, pageCaptions: ['a', 'b']}],
  }), /invalid_page_captions/);
});

test('Asian series metadata links only to matching authorized editions; playable filter excludes metadata', async () => {
  const record = (id, playable) => ({...page('Dawn', id), collections: ['asian-drama'], playable});
  const metadata = {...source, id: 'asianmeta', mediaHosts: [],
    search: async () => ({items: [record('asianmeta:1', false)]}),
    detail: async () => record('asianmeta:1', false)};
  const licensed = {...source, id: 'asianrelease', priority: 20,
    editionFor: item => item.externalIds?.imdb === 'tt1' ? '99' : null,
    detail: async () => record('asianrelease:99', true),
    search: async () => ({items: [record('asianrelease:99', true), record('asianrelease:100', false)]})};
  const catalog = engine([metadata, licensed]);
  const {result} = await catalog.public({action: 'detail', id: 'asianmeta:1'});
  assert.equal(result.playable, false);
  assert.deepEqual(result.sources, []);
  assert.deepEqual(result.providers.map(p => p.id), ['asianrelease:99']);
  const request = {action: 'search', kind: 'series', filters: {collection: 'asian-drama', playable: true}};
  const only = await catalog.public(request);
  assert.deepEqual(only.result.items.map(i => i.id), ['asianrelease:99']);
  assert.throws(() => parseInput({...request, filters: {playable: 'true'}}), {code: 'invalid-argument'});
});

test('nested playback grants never survive in a metadata page or stale fallback', async () => {
  let live = true;
  const track = {language: 'id-ID', license: 'CC0', format: 'vtt', url: source.site + 'id.vtt'};
  const media = {format: 'hls', license: 'CC0', url: source.site + 'film.m3u8', downloadable: true,
    subtitles: [track, track, {...track, url: track.url + '#bad'}]};
  const catalog = engine([{...source, id: 'grants',
    async search() {
      if (!live) throw failure('unavailable', 'outage');
      return {items: [{...page('Test', 'grants:1'), sources: [media]}]};
    },
    async detail() {return page('Test', 'grants:1');},
    async units() {return {items: [{id: '1', sources: [media]}]};},
  }]);
  const search = {action: 'search', kind: 'series'};
  const result = await catalog.public(search);
  assert.equal(result.ttlSeconds, 0);
  assert.equal(result.result.stale, false);
  const [item] = result.result.items;
  assert.equal(item.sources[0].downloadable, false);
  assert.equal(item.sources[0].subtitles.length, 1);
  assert.deepEqual(item.subtitleLanguages, ['id-ID']);
  assert.equal((await catalog.public({...search, filters: {sub: 'id'}})).result.items.length, 1);
  assert.equal((await catalog.public({action: 'units', id: 'grants:1'})).ttlSeconds, 0);
  live = false;
  await assert.rejects(catalog.public(search), /providers_unavailable/);
});

test('strong ID edition links respect moderation and do not transfer streaming rights', async () => {
  const movie = {kind: 'movie', title: 'Dawn', externalIds: {wikidata: 'Q107585555'}};
  const common = require('./providers/cinema/commons.cjs');
  const id = 'commonsfilm:29678708';
  const catalog = engine([
    {...source, id: 'meta', kinds: ['movie'], search: async () => ({items: []}),
      detail: async ctx => ({...movie, id: `meta:${ctx.id}`, playable: false,
        externalIds: {wikidata: ctx.id}})},
    {...common, detail: async () => ({...movie, id, playable: true})},
  ]);
  const request = {action: 'detail', id: 'meta:Q107585555'};
  const {result} = await catalog.public(request);
  assert.equal(result.playable, false);
  assert.deepEqual(result.sources, []);
  assert.deepEqual(result.providers.map(p => p.id), [id]);
  assert.equal((await catalog.public({...request, id: 'meta:Q111'})).result.providers, undefined);
  await db.doc(rulePath(id)).set({status: 'active', contentId: id, hidden: true});
  assert.equal((await catalog.public(request)).result.providers, undefined);
});
test('one unavailable provider does not block discovery, stale grace, moderation, or a cold registry', async () => {
  let down = true,
    at = Date.now();
  const primary = {
    ...source,
    async search() {
      if (down) throw failure('unavailable', 'outage');
      return {items: [page('Dawn')]};
    },
    async detail() {
      return page('Dawn');
    },
  };
  const secondary = {
    ...source,
    id: 'second',
    priority: 30,
    async search() {
      return {items: [page('Sunrise', 'second:1')]};
    },
    async detail() {
      return page('Sunrise', 'second:1');
    },
  };
  const providers = [primary, secondary];
  const catalog = engine(providers, () => at);
  const input = {action: 'search', kind: 'series'};
  const fallback = await catalog.public(input);
  assert.deepEqual(fallback.result.unavailable, ['series']);
  assert.equal(fallback.result.items[0].id, 'second:1');
  down = false;
  const fresh = await catalog.public(input);
  assert.equal(fresh.result.items[0].providers.length, 2);
  at += 3600001;
  down = true;
  const stale = await catalog.public(input);
  assert.equal(stale.result.stale, true);
  assert.equal(stale.ttlSeconds, 0);
  const rule = db.doc(rulePath('series:1'));
  await rule.set({contentId: 'series:1', hidden: true, status: 'active'});
  const visible = await catalog.public(input);
  assert.deepEqual(
    visible.result.items[0].providers.map((row) => row.id),
    ['second:1']
  );
  for (const action of ['detail', 'units', 'resolve'])
    await assert.rejects(catalog.public({id: 'series:1', action, unitId: '1'}), {code: 'not-found'});
  await rule.delete();
  const patch = {action: 'admin.configure', provider: 'series', version: 0, patch: {enabled: false}};
  await catalog.manage(patch, 'operator');
  await assert.rejects(catalog.manage(patch, 'operator'), {code: 'aborted'});
  const cold = engine(providers, () => at);
  assert.deepEqual(
    (await cold.public(input)).result.items.map((i) => i.id),
    ['second:1']
  );
  await assert.rejects(cold.public({action: 'detail', id: 'series:1'}), /provider_disabled/);
  assert.ok((await db.collection('nova_content_cache').where('provider', '==', 'series').get()).empty);
});

test('malformed settings isolate one source and a versioned repair preserves sibling config', async () => {
  const config = db.doc('app_config/nova_content');
  const adapter = id => ({...source, id, minIntervalMinutes: 60, minTtlMinutes: 30,
    search: async () => ({items: [page('Test', `${id}:1`)]}), detail: async () => page('Test', `${id}:1`)});
  const providers = [adapter('slow'), adapter('valid')];
  const valid = {version: 1, enabled: true, priority: 5, intervalMinutes: 60, ttlMinutes: 30};
  await config.set({other: 'keep', providers: {slow: {...valid, intervalMinutes: 1, enabled: 'false'}, valid}});
  const catalog = engine(providers);
  assert.deepEqual((await catalog.public({action: 'search'})).result.items.map(i => i.id), ['valid:1']);
  const repair = {action: 'admin.configure', provider: 'slow', version: 1};
  await assert.rejects(catalog.manage({...repair, patch: {ttlMinutes: 1}}, 'admin'), {code: 'invalid-argument'});
  await catalog.manage({...repair, patch: {enabled: true}}, 'admin');
  const restored = await config.get();
  assert.equal(restored.get('other'), 'keep');
  assert.deepEqual(restored.get('providers.valid'), valid);
  assert.equal(restored.get('providers.slow.intervalMinutes'), 60);
  assert.equal((await engine(providers).public({action: 'detail', id: 'slow:1'})).result.id, 'slow:1');
});

test('a provider disabled mid-refresh cannot serve an old page on upstream failure', async () => {
  const started = Promise.withResolvers(), gate = Promise.withResolvers();
  let at = Date.now(), first = true;
  const catalog = engine([{...source, id: 'grace',
    async search() {
      if (first) {
        first = false;
        return {items: [page('Test', 'grace:1')]};
      }
      started.resolve();
      await gate.promise;
      throw failure('unavailable', 'outage');
    },
    detail: async () => page('Test', 'grace:1'),
  }], () => at);
  const input = {action: 'search', kind: 'series'};
  await catalog.public(input);
  at += 3600001;
  const pending = catalog.public(input);
  await started.promise;
  await catalog.manage({action: 'admin.configure', provider: 'grace', version: 0, patch: {enabled: false}}, 'admin');
  gate.resolve();
  await assert.rejects(pending, /providers_unavailable/);
});

test('releases are opt-in, survive pagination and retries, and never announce future season totals', async () => {
  const id = 'tvmaze:1';
  const root = db.doc(`nova_follows/${digest(id)}`);
  await root.set({contentId: id});
  const batch = db.batch();
  for (let i = 0; i < 53; i++) {
    const uid = `viewer${i}`;
    batch.set(db.doc(`users/${uid}`), {role: 'member', anonymous: false});
    if (i !== 52) batch.set(root.collection('members').doc(uid), {contentId: id, enabled: i !== 51});
    if (i === 50)
      batch.set(db.doc(`users/${uid}/nchatSettings/account`), {values: {contentReleaseNotifications: false}});
  }
  await batch.commit();
  const at = Date.now(),
    nextEpisode = {release: at + 30000};
  const show = {
    id,
    title: 'Under the Dome',
    kind: 'series',
    episodeCount: 13,
    previousEpisode: {release: at - 86400000},
    nextEpisode,
  };
  assert.equal(await projectRelease(db, root, show, at), 0);
  assert.equal(await projectRelease(db, root, {...show, episodeCount: 26}, at + 1000), 0);
  assert.equal(await projectRelease(db, root, show, at + 30001), 50);
  assert.equal(await projectRelease(db, root, show, at + 60000), 0);
  for (const n of [0, 49, 50, 51, 52]) {
    const notices = await db.collection(`users/viewer${n}/notifications`).get();
    assert.equal(notices.size, n < 50 ? 1 : 0);
    if (n < 50) assert.equal(notices.docs[0].get('payload.contentId'), id);
  }
  assert.equal((await db.collection('nchat_outbox').get()).size, 50);
  await root.delete();
});

test('scheduled synchronization resumes persisted deadlines and retries only failed work', async () => {
  let at = Date.now(),
    attempts = 0;
  const p = {
    ...source,
    id: 'serial',
    async search() {
      if (++attempts === 1) throw failure('unavailable', 'outage');
      return {items: [page('Archive', 'serial:1')]};
    },
    async detail() {
      return page('Archive', 'serial:1');
    },
  };
  const store = engine([p], () => at);
  await db.doc('content_parties/old').set({expiresAt: at - 1});
  await db.doc('content_parties/active').set({expiresAt: at + 86400000});
  const jobs = new CatalogJobs(store),
    signal = new AbortController().signal;
  await jobs.once(signal);
  await jobs.once(signal);
  assert.equal(attempts, 1);
  assert.equal((await db.doc('content_parties/old').get()).exists, false);
  assert.equal((await db.doc('content_parties/active').get()).exists, true);
  at += 120001;
  await jobs.once(signal);
  assert.equal(attempts, 2);
  const persisted = (await store.manage({action: 'admin.providers'}, 'operator')).providers[0];
  assert.equal(persisted.lastSync, at);
  assert.ok(persisted.nextSync > at);
  const restarted = new CatalogJobs(engine([p], () => at));
  await restarted.once(signal);
  assert.equal(attempts, 2);
  at = persisted.nextSync + 1;
  await restarted.once(signal);
  assert.equal(attempts, 3);
  const logs = (await db.collection('nova_sync_log').where('provider', '==', 'serial').orderBy('at', 'desc').get())
    .docs;
  assert.deepEqual(
    logs.map((d) => d.get('count')),
    [0, 1, 0]
  );
});

test('comic submission, second member vote, review, verified completion and notification resolve once', async () => {
  for (const uid of ['reader', 'voter', 'staff']) {
    await db.doc(`users/${uid}`).set({role: uid === 'staff' ? 'moderator' : 'member', anonymous: false});
  }
  const change = (uid, action, data) => contentRequestChange.run({
    auth: {uid, token: {firebase: {sign_in_provider: 'password'}}}, data: {owner: uid, action, ...data},
  });
  const fields = {title: 'Garden', category: 'comic', type: 'comic', year: 2025, count: 2,
    creator: 'Nova', priority: 'normal', reason: 'Please include both chapters.'};
  const {id} = await change('reader', 'submit', {fields});
  await assert.rejects(change('reader', 'submit', {fields}), {code: 'already-exists', details: {id}});
  assert.deepEqual(await change('voter', 'lookup', {category: 'comic', title: 'Garden'}), {id});
  for (let retry = 0; retry < 2; retry++) await change('voter', 'vote', {id, voted: true});
  const review = {id, status: 'underReview', progress: 10, priority: 'normal'};
  await assert.rejects(change('voter', 'review', review), {code: 'permission-denied'});
  await change('staff', 'review', review);
  for (let retry = 0; retry < 2; retry++) await change('staff', 'review', {...review, status: 'processing', progress: 50});
  const ref = db.doc(`content_requests/${id}`);
  const book = {id: 'garden:1', kind: 'comic', title: 'Taman', aliases: ['Garden'], year: 2025, chapterCount: 2,
    authors: ['Nova'], playable: true, url: source.site + 'book'};
  const chapters = [1, 2].map(number => ({id: `${number}`, number, pageCount: 2, resolvable: true}));
  let incomplete = true;
  const catalog = engine([{...source, id: 'garden', kinds: ['comic'],
    search: async () => ({items: [book]}), detail: async () => ({...book, units: chapters}),
    resolve: async ({unitId}) => ({id: unitId, license: 'CC0',
      pages: incomplete && unitId === '2' ? [source.site + 'a'] : [source.site + 'a', source.site + 'b']}),
  }]);
  await verifyRequests(catalog, [book]);
  assert.equal((await ref.get()).get('status'), 'processing');
  incomplete = false;
  await verifyRequests(catalog, [book]);
  await verifyRequests(catalog, [book]);
  const saved = (await ref.get()).data();
  assert.equal(saved.votes, 1);
  assert.deepEqual(saved.timeline.map(row => row.status), ['pending', 'underReview', 'processing', 'completed']);
  const notices = await db.collection('users/reader/request_updates').get();
  assert.equal(notices.size, 3);
  const completed = notices.docs.filter(doc => doc.get('status') === 'completed');
  assert.equal(completed.length, 1);
  const request = (await db.doc(`content_requests/${completed[0].get('requestId')}`).get()).data();
  assert.equal(request.contentId, book.id);
  const opened = await catalog.public({action: 'detail', id: request.contentId});
  assert.equal(opened.result.id, book.id);
  assert.deepEqual(opened.result.units.map(unit => unit.id), ['1', '2']);
  assert.ok((await db.collection('users/voter/request_updates').get()).empty);
});

test('scheduled chapter alerts respect the configured provider interval and actual publication date', async () => {
  const id = 'editions:book';
  const root = db.doc(`nova_follows/${digest(id)}`);
  await root.set({contentId: id});
  await db.doc('users/follower').set({role: 'member'});
  await root.collection('members').doc('follower').set({enabled: true, contentId: id});
  let at = Date.parse('2026-05-04T00:00:00Z'), count = 2;
  const catalog = engine([{...source, id: 'editions', kinds: ['comic'], intervalMinutes: 180,
    search: async () => ({items: []}), detail: async () => ({id, kind: 'comic', title: 'New Issue',
      chapterCount: count, latestChapterDate: '2026-05-04T06:00:00+00:00'}),
  }], () => at);
  const jobs = new CatalogJobs(catalog);
  const signal = new AbortController().signal;
  const inbox = db.collection('users/follower/notifications');
  await jobs.followed(signal);
  assert.equal((await root.get()).get('nextSync'), at + 180 * 60000);
  count++;
  at += 180 * 60000;
  await jobs.followed(signal);
  assert.ok((await inbox.get()).empty);
  at += 180 * 60000;
  await jobs.followed(signal);
  await jobs.followed(signal);
  assert.equal((await inbox.get()).size, 1);
});

for (const kind of ['series', 'manhwa']) {
  test(`${kind} followers get distinct releases on one date, not retries, future units or backfills`, async () => {
    const id = `publisher:${kind}`;
    const uid = `${kind}reader`;
    const root = db.doc(`nova_follows/${digest(id)}`);
    await root.set({contentId: id});
    await db.doc(`users/${uid}`).set({role: 'member'});
    await root.collection('members').doc(uid).set({enabled: true, contentId: id});
    const at = Date.UTC(2026, 9, 14, 12);
    const release = '2026-10-14';
    const send = (number, date = release, now = at) => projectRelease(db, root, {
      id, kind, title: 'Double release',
      ...(kind === 'series' ? {
        seasons: [{number: 1, episodeCount: 20}], episodeCount: 20,
        scheduledEpisode: {number, season: 1, release: date},
      } : {latestChapter: number, latestChapterDate: date}),
    }, now);
    assert.equal(await send(1), 0);
    assert.equal(await send(2, '2026-10-15'), 0);
    assert.equal(await send(2), 1);
    assert.equal(await send(1), 0);
    assert.equal(await send(2), 0);
    assert.equal(await send(3, '2026-10-15', at + 86400000), 1);
    const inbox = await db.collection(`users/${uid}/notifications`).get();
    assert.equal(inbox.size, 2);
    assert.ok(inbox.docs.every(doc => doc.get('kind') === 'contentRelease' && doc.get('payload.contentId') === id));
    await root.delete();
  });
}
