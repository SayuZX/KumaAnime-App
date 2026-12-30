'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const providers = require('./content_engine/providers/cinema.cjs');
const {normalize, aggregate} = require('./content_engine/core/catalog.cjs');
const {RequestManager} = require('./content_engine/core/request.cjs');
const {commonsanime, commonsfilm, tvmaze, wikidata} = Object.fromEntries(providers.map(row => [row.id, row]));
const context = {query: '', kind: 'movie', filters: {}, page: 1, sort: 'popular', locale: 'id'};
const shows = 'https://api.tvmaze.com/shows';
const upload = 'https://upload.wikimedia.org/wikipedia/commons';
const documentary = 'How_Animated_Cartoons_Are_Made_%281919%29.webm';
const webm = `${upload}/9/99/${documentary}`;
const info = {
  mime: 'video/webm', sha1: '4dd818bdf10a680e1ffac13382ab05f3c5bc3249', size: 39319218, height: 360,
  metadata: [{name: 'video'}, {name: 'playtime_seconds', value: 592.258}],
  extmetadata: {License: {value: 'pd'}, Copyrighted: {value: 'False'}, LicenseShortName: {value: 'Public domain'}},
  url: webm, descriptionurl: 'https://commons.wikimedia.org/wiki/File:How_Animated_Cartoons_Are_Made_(1919).webm',
  timedtext: ['id', 'en'].map(srclang => ({srclang, kind: 'subtitles', type: 'text/vtt',
    src: `https://commons.wikimedia.org/w/api.php?action=timedtext&title=File%3A${documentary}&lang=${srclang}&trackformat=vtt&origin=%2A`})),
};
const ebml = Buffer.concat([Buffer.from([0x1a, 0x45, 0xdf, 0xa3]), Buffer.from('\0webm\0V_VP8')]);
const page = (changes = {}) => ({pageid: 29678708, title: 'File:How Animated Cartoons Are Made (1919).webm', videoinfo: [{...info, ...changes}]});
const resolve = {...context, id: '29678708', action: 'resolve', unitId: 'film'};

test('the Japanese animation edition admits only the reviewed silent revision and its own unit', async () => {
  const filename = 'Tar%C3%B4-san_no_kisha_%281929%29.webm';
  const edition = {pageid: 38914840, title: 'File:Tarô-san no kisha (1929).webm', videoinfo: [{...info,
    sha1: '709a02bf25f1f79ea9c7bf1e3473062d5fb3dcf4', url: `${upload}/8/83/${filename}`,
    descriptionurl: `https://commons.wikimedia.org/wiki/File:${filename}`, timedtext: []}]};
  const ctx = {...resolve, kind: 'anime', id: '38914840', json: async () => ({query: {pages: [edition]}}), text: async () => ebml.toString()};
  const item = await commonsanime.detail(ctx);
  const unit = await commonsanime.resolve({...ctx, unitId: item.units[0].id});
  assert.equal(unit.provider, 'commonsanime');
  assert.equal(unit.sources[0].url, edition.videoinfo[0].url);
  await assert.rejects(commonsanime.resolve({...ctx, unitId: '2'}), {code: 'not-found'});
  edition.videoinfo[0].metadata = [...info.metadata, {name: 'audio'}];
  await assert.rejects(commonsanime.resolve(ctx), {code: 'permission-denied'});
});

test('Timings with CRLF and cue settings work, reversed milliseconds invalidate only that track', async () => {
  const valid = 'WEBVTT\r\n\r\n00:01.100 --> 00:01.400 align:start\r\nHalo';
  const result = await commonsfilm.resolve({...resolve,
    json: async () => ({query: {pages: [page()]}}),
    text: async url => url === webm ? ebml.toString() : url.includes('lang=id') ? valid :
      `${valid}\n\n00:02.700 --> 00:02.500\nBad`,
  });
  assert.deepEqual(result.sources[0].subtitles.map(t => t.language), ['id']);
});

test('verified silent playback survives a missing subtitle and retains Indonesian offline rights', async () => {
  const request = async (url, {headers}) => {
    if (url.href === webm && headers.get('Range') === 'bytes=0-4095') return new Response(ebml, {status: 206});
    if (url.searchParams.get('action') === 'timedtext') {
      if (url.searchParams.get('lang') !== 'id') return new Response('<html>missing</html>');
      return new Response('WEBVTT\n\n1\n00:00:01.000 --> 00:00:05.000\nbagaimana kartun animasi dibuat');
    }
    return Response.json({query: {pages: [page()]}});
  };
  const manager = new RequestManager({request, wait: async () => {}});
  const raw = await commonsfilm.resolve(manager.context(commonsfilm, resolve, new AbortController().signal));
  const unit = normalize(commonsfilm, resolve, raw);
  assert.equal(unit.sources[0].url, webm);
  assert.equal(unit.sources[0].downloadable, true);
  assert.equal(unit.sources[0].bytes, 39319218);
  assert.deepEqual(unit.sources[0].subtitles.map(row => row.language), ['id']);
  assert.equal(unit.sources[0].subtitles[0].downloadable, true);
  assert.match(unit.sources[0].subtitles[0].creditUrl, /TimedText:.*\.id\.srt$/);
});

test('changed rights, audio, title edition or media origin never inherit playback approval', async () => {
  for (const change of [{sha1: 'replaced'}, {extmetadata: {...info.extmetadata, Copyrighted: {value: 'True'}}},
    {metadata: [...info.metadata, {name: 'audio'}]}, {url: 'https://example.org/spoof.webm'}, {mime: 'text/html'}]) {
    const json = async () => ({query: {pages: [page(change)]}});
    await assert.rejects(commonsfilm.resolve({...resolve, json}), {code: 'permission-denied'});
  }
  await assert.rejects(commonsfilm.resolve({...resolve, id: '151018032', json: async () => ({query: {pages: [page()]}})}), {code: 'permission-denied'});
  await assert.rejects(commonsfilm.resolve({...resolve, unitId: 'different'}), {code: 'not-found'});
  await assert.rejects(commonsfilm.resolve({...resolve, json: async () => ({query: {pages: [page()]}}), text: async () => '<html>video missing</html>'}), {code: 'unavailable'});
});

test('bad primary WebM does not displace a verified lower quality or admit unrelated transcodes', async () => {
  const slug = 'The_Great_Train_Robbery_%281903%29.webm';
  const original = `${upload}/d/d7/${slug}`;
  const low = `${upload}/transcoded/d/d7/${slug}/${slug}.240p.vp9.webm`;
  const file = page({url: original, sha1: 'b153f14393c84e489d2b5e893b988c851f47ce06', height: 1080, timedtext: [],
    descriptionurl: 'https://commons.wikimedia.org/wiki/File:The_Great_Train_Robbery_(1903).webm',
    derivatives: [{height: 240, transcodekey: '240p.vp9.webm', src: low}, {height: 480, transcodekey: '480p.vp9.webm', src: webm}]});
  file.pageid = 80269578;
  file.title = 'File:The Great Train Robbery (1903).webm';
  const unit = await commonsfilm.resolve({...resolve, id: '80269578', json: async () => ({query: {pages: [file]}}),
    text: async url => url === original ? 'maintenance' : ebml.toString()});
  assert.deepEqual(unit.sources.map(row => row.url), [low]);
});

test('a changed segmented manifest cannot introduce a remote playlist or grant offline rights', async () => {
  const original = `${upload}/2/2f/Bains_en_mer.webm`;
  const variant = `${upload}/transcoded/2/2f/Bains_en_mer.webm/Bains_en_mer.webm.3x1080p.vp9.fmp4.m3u8`;
  const file = page({url: original, sha1: 'c740395411809bc843ff7b6f5419598512ddf4e6', timedtext: [],
    descriptionurl: 'https://commons.wikimedia.org/wiki/File:Bains_en_mer.webm', derivatives: [{src: variant}]});
  file.pageid = 63540224;
  file.title = 'File:Bains en mer.webm';
  const result = await commonsfilm.resolve({...resolve, id: '63540224', json: async () => ({query: {pages: [file]}}),
    text: async url => url === original ? ebml.toString() : '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=123\nhttps://example.org/external.m3u8'});
  assert.deepEqual(result.sources.map(source => source.url), [original]);
});

const pilot = {id: 1, name: 'Pilot', season: 1, number: 1, runtime: 60, airstamp: '2013-06-25T02:00:00+00:00',
  url: 'https://www.tvmaze.com/episodes/1/under-the-dome-1x01-pilot', _links: {show: {href: `${shows}/1`}}};
const show = {id: 1, name: 'Under the Dome', premiered: '2013-06-24', status: 'Ended', type: 'Scripted',
  externals: {imdb: 'tt1553656'}, genres: ['Drama', 'Science-Fiction'], language: 'English', summary: '<p>Chester&#39;s Mill</p>'};

test('episode resolver checks show ownership and never promotes a metadata page to a playable URL', async () => {
  const ctx = {...context, id: '1', unitId: '1', action: 'resolve', json: async () => pilot};
  const unit = normalize(tvmaze, ctx, await tvmaze.resolve(ctx));
  assert.deepEqual(unit.sources, []);
  assert.equal(unit.downloadable, false);
  assert.equal(unit.url, pilot.url);
  assert.equal(unit.release, pilot.airstamp);
  await assert.rejects(tvmaze.resolve({...ctx, id: '2'}), {code: 'not-found'});
  await assert.rejects(tvmaze.resolve({...ctx, unitId: '2'}), {code: 'not-found'});
});

test('series detail separates ordered episodes from latest aired and preserves original and alternative titles', async () => {
  const last = {...pilot, id: 185054, name: 'The Enemy Within', season: 3, number: 13, airstamp: '2015-09-11T02:00:00+00:00'};
  const ctx = {...context, id: '1', json: async url => {
    const embedded = new URL(url).searchParams.getAll('embed[]');
    return {...show, _embedded: {seasons: [1, 2, 3].map(number => ({number, episodeOrder: 13})),
      akas: [{name: 'Под куполом', country: {code: 'RU'}}], previousepisode: embedded.includes('previousepisode') && last}};
  }};
  const detail = await tvmaze.detail(ctx);
  assert.equal(detail.previousEpisode.id, '185054');
  assert.equal(detail.episodeCount, 39);
  assert.equal(detail.originalTitle, show.name);
  assert.ok(detail.aliases.includes('Под куполом'));
  assert.equal(detail.synopsis, "Chester's Mill");
  assert.equal(detail.externalIds.imdb, 'tt1553656');
});

test('season selector resolves season ID rather than treating the display number as an API ID', async () => {
  const ctx = {...context, id: '1', season: 3, json: async url => {
    if (url === `${shows}/1/seasons`) return [{number: 3, id: 6233}];
    if (url === 'https://api.tvmaze.com/seasons/6233/episodes') return [{...pilot, id: 185054, season: 3, number: 13}];
    throw new Error('Unexpected season');
  }};
  const page = await tvmaze.units(ctx);
  assert.equal(page.items[0].season, 3);
  assert.equal(page.items[0].id, '185054');
  assert.deepEqual(await tvmaze.units({...ctx, season: 4}), {items: [], more: false});
});

test('deletions in a TVmaze ID block cannot shift the next index page or truncate discovery', async () => {
  const lastBlock = Array.from({length: 240}, (_, index) => ({...show, id: index + 1, weight: 10}));
  const json = async url => {
    const block = new URL(url).searchParams.get('page');
    if (block === '0') return lastBlock;
    if (block === '1') return [{...show, id: 250}];
    throw Object.assign(new Error('End of index'), {code: 'not-found'});
  };
  const ctx = {...context, kind: 'series', json};
  const before = await tvmaze.search({...ctx, page: 10});
  assert.equal(before.items.at(-1).id, 'tvmaze:240');
  assert.equal(before.more, true);
  const after = await tvmaze.search({...ctx, page: 11});
  assert.equal(after.items[0].id, 'tvmaze:250');
  assert.equal((await tvmaze.search({...ctx, page: 21})).more, false);
});

test('TVmaze broadcast and web schedules merge a repeated anime without admitting a live-action remake', async () => {
  const anime = {...show, id: 63065, name: 'The Prince of Tennis II: U-17 World Cup', type: 'Animation', language: 'Japanese'};
  const row = {...pilot, id: 3777056, _links: {show: {href: `${shows}/63065`}}, airstamp: '2026-12-23T15:00:00+00:00'};
  const ctx = {...context, kind: 'anime', sort: 'schedule', json: async url => url.includes('/web?') ?
    [{...row, _embedded: {show: anime}}] : [{...row, show: anime}, {...pilot, show}]};
  const batch = await tvmaze.search(ctx);
  assert.deepEqual(batch.items.map(row => row.id), ['tvmaze:63065']);
  assert.equal(batch.items[0].scheduledEpisode.release, row.airstamp);
});

const claim = value => ({mainsnak: {datavalue: {value}}});
const film = {id: 'Q41850450', labels: {en: {value: "Satan's Slaves"}, id: {value: 'Pengabdi Setan'}},
  claims: {P31: [claim({id: 'Q11424'})], P495: [claim({id: 'Q252'})], P364: [claim({id: 'Q9240'})],
    P136: [claim({id: 'Q200092'})], P345: [claim('tt7076834')], P577: [claim({time: '+2017-09-28T00:00:00Z', precision: 11})],
    P2047: [claim({amount: '+107', unit: 'http://www.wikidata.org/entity/Q7727'})]}};

test('localized movie discovery preserves year, language, country, exact IDs and relevance cursor without leaking streams', async () => {
  const ctx = {...context, query: 'Pengabdi Setan', filters: {year: 2017, country: 'Indonesia', language: 'Indonesian', genres: ['Horror']},
    json: async url => {
      const params = new URL(url).searchParams;
      if (params.get('action') === 'query') return {query: {search: [{title: film.id}]}, continue: {sroffset: 12}};
      return {entities: {[film.id]: film}};
    }};
  const result = await wikidata.search(ctx);
  const [item] = result.items;
  assert.equal(item.title, 'Pengabdi Setan');
  assert.ok(item.aliases.includes("Satan's Slaves"));
  assert.equal(item.duration, 107);
  assert.equal(item.releaseDate, '2017-09-28');
  assert.equal(item.externalIds.imdb, 'tt7076834');
  assert.equal(result.more, true);
  assert.equal(item.playable, false);
  await assert.rejects(wikidata.resolve({...ctx, id: film.id}), {code: 'not-found'});
});

test('weekly charts accumulate complete published days and reject unrelated titles without relying on entity order', async () => {
  const title = 'Pengabdi Setan (film 2017)';
  const other = 'Jumbo (film 2025)';
  let day = 0;
  const ctx = {...context, sort: 'weekly', json: async url => {
    if (url.startsWith('https://wikimedia.org/')) {
      day++;
      if (day === 1) throw Object.assign(new Error('Not published yet'), {code: 'not-found'});
      return {items: [{articles: [{article: other.replaceAll(' ', '_'), views: 50},
        {article: title.replaceAll(' ', '_'), views: day === 2 ? 100 : 5}, {article: 'Film', views: 200}]}]};
    }
    return {entities: {
      Q41850450: {...film, sitelinks: {idwiki: {title}}},
      Q131543063: {...film, id: 'Q131543063', labels: {id: {value: 'Jumbo'}}, sitelinks: {idwiki: {title: other}}},
    }};
  }};
  const result = await wikidata.search(ctx);
  assert.deepEqual(result.items.map(row => [row.title, row.pageviews]), [['Jumbo', 350], ['Pengabdi Setan', 130]]);
});

test('movie claim types, imprecise dates and image reuse restrictions are checked independently', async () => {
  const entity = {...film, claims: {...film.claims, P577: [claim({time: '+2017-00-00T00:00:00Z', precision: 9})], P18: [claim('Film.jpg')]}};
  const ctx = {...context, id: film.id, json: async url => url.includes('commons.wikimedia.org') ?
    {query: {pages: [{title: 'File:Film.jpg', imageinfo: [{mime: 'image/jpeg', thumburl: `${upload}/Film.jpg`, extmetadata: {}}]}]}} :
    {entities: {[entity.id]: entity}}};
  const detail = await wikidata.detail(ctx);
  assert.equal(detail.year, 2017);
  assert.equal(detail.releaseDate, null);
  assert.equal(detail.poster, '');
  entity.claims.P31 = [claim({id: 'Q5398426'})];
  await assert.rejects(wikidata.detail(ctx), {code: 'not-found'});
});

test('Indonesian catalog discovery resolves TVmaze IDs from explicit series mappings only', async () => {
  const claims = {P31: [claim({id: 'Q5398426'})], P495: [claim({id: 'Q252'})], P364: [claim({id: 'Q9240'})]};
  const series = {id: 'Q121845624', labels: {id: {value: 'Gadis Kretek'}}, claims: {...claims, P8600: [claim('63060')]}};
  const ctx = {...context, kind: 'series', filters: {country: 'Indonesia'}, json: async url => {
    if (url.includes('action=query')) return {query: {search: [{title: series.id}, {title: 'Q108935231'}]}};
    return {entities: {[series.id]: series, Q108935231: {...series, id: 'Q108935231', claims}}};
  }};
  const result = await tvmaze.search(ctx);
  assert.deepEqual(result.items.map(row => row.id), ['tvmaze:63060']);
  assert.equal(result.items[0].externalIds.wikidata, 'Q121845624');
  assert.equal(result.items[0].playable, false);
});

test('a film franchise orders its members by the series ordinal rather than search relevance', async () => {
  const movie = (id, title, ordinal) => ({id, labels: {en: {value: title}}, claims: {
    P31: [claim({id: 'Q202866'})], P179: [{...claim({id: 'Q2316015'}), qualifiers: {P1545: [{datavalue: {value: ordinal}}]}}],
  }});
  const ctx = {...context, filters: {collection: 'Toy Story'}, json: async url => {
    const params = new URL(url).searchParams;
    if (params.get('action') === 'wbsearchentities') return {search: [{id: 'Q2316015'}]};
    if (params.get('action') === 'query') return {query: {search: [{title: 'Q187266'}, {title: 'Q171048'}]}};
    if (params.get('props') === 'labels') return {entities: {Q2316015: {id: 'Q2316015', labels: {en: {value: 'Toy Story'}}}}};
    return {entities: {Q187266: movie('Q187266', 'Toy Story 2', '2'), Q171048: movie('Q171048', 'Toy Story', '1')}};
  }};
  const result = await wikidata.search(ctx);
  assert.deepEqual(result.items.map(row => row.title), ['Toy Story', 'Toy Story 2']);
  assert.deepEqual(result.items[0].collections, ['Toy Story']);
});

test('same-title public domain edition wins over metadata-only result without granting its rights to that result', async () => {
  const ctx = {...context, query: 'How Animated Cartoons Are Made', action: 'search', json: async () => ({query: {pages: [page()]}})};
  const licensed = normalize(commonsfilm, ctx, await commonsfilm.search(ctx));
  const matching = {...film, id: 'Q107585555', labels: {en: {value: ctx.query}}, claims: {...film.claims,
    P495: [claim({id: 'Q30'})], P577: [claim({time: '+1919-00-00T00:00:00Z', precision: 9})]}};
  const metadata = normalize(wikidata, ctx, await wikidata.search({...ctx, json: async url => url.includes('action=query') ?
    {query: {search: [{title: matching.id}]}} : {entities: {[matching.id]: matching}}}));
  const result = aggregate([licensed, metadata], ctx);
  assert.deepEqual(result.items.map(row => row.id), ['commonsfilm:29678708']);
  assert.deepEqual(result.items[0].providers.map(row => row.playable), [true, false]);
});
