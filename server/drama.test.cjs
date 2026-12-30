'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {parseInput, normalize, aggregate} = require('./content_engine/core/catalog.cjs');
const providers = require('./content_engine/providers/cinema.cjs');
const {tvmaze, commonsdrama, commonsfilm} = Object.fromEntries(providers.map(p => [p.id, p]));
const api = 'https://api.tvmaze.com';
const context = (collection = 'asian-drama', country) => parseInput({action: 'search', kind: 'series', locale: 'id',
  filters: {collection, ...(country && {country})}});
const show = {id: 43687, name: 'Squid Game', type: 'Scripted', status: 'Ended', genres: ['Drama', 'Thriller'],
  language: 'Korean', webChannel: {name: 'Netflix', country: null}, premiered: '2021-09-17', averageRuntime: 59,
  rating: {average: 7.9}, image: {medium: 'https://static.tvmaze.com/uploads/images/medium_portrait/576/1440521.jpg'},
  summary: '<p>Players accept an invitation.</p>', externals: {imdb: 'tt10919420'}};
const claim = value => ({mainsnak: {datavalue: {value}}});
const entity = (id, tv, country, imdb) => ({id, claims: {P8600: [claim(String(tv))], P495: [claim({id: country})],
  ...(imdb && {P345: [claim(imdb)]})}});
const squid = entity('Q106582931', 43687, 'Q884', 'tt10919420');
const wikidata = (url, rows) => {
  const params = new URL(url).searchParams;
  if (params.get('action') === 'query') return {query: {search: rows.map(row => ({title: row.id}))}};
  if (params.get('action') === 'wbgetentities') return {entities: Object.fromEntries(rows.map(row => [row.id, row]))};
  throw Error(`Unexpected query ${url}`);
};
async function search(ctx, provider = tvmaze) {
  return aggregate([normalize(provider, ctx, await provider.search(ctx))], ctx).items;
}

test('global web releases use verified production countries, not the language or a null broadcast country', async () => {
  const candidates = [squid, entity('Q81', 81, 'Q884', 'tt123'), entity('Q82', 82, 'Q884'), entity('Q83', 83, 'Q884')];
  const json = async url => {
    if (url.startsWith(api)) {
      const id = Number(url.split('/').pop());
      if (id === 83) throw Object.assign(Error('deleted'), {code: 'not-found'});
      return {...show, id, type: id === 82 ? 'Animation' : 'Scripted'};
    }
    const params = new URL(url).searchParams;
    if (params.has('srsearch')) {
      assert.match(params.get('srsearch'), /haswbstatement:P495=Q884/);
      assert.doesNotMatch(params.get('srsearch'), /P179|asian-drama/);
    }
    return wikidata(url, candidates);
  };
  const items = await search({...context('asian-drama', 'KR'), json, sort: 'completed'});
  assert.deepEqual(items.map(row => row.id), ['tvmaze:43687']);
  const [item] = items;
  assert.equal(item.countryCode, 'KR');
  assert.equal(item.rating, 7.9);
  assert.equal(item.poster, show.image.medium);
  assert.equal(item.synopsis, 'Players accept an invitation.');
  assert.match(item.license, /TVmaze · CC BY-SA 4.0/);
  assert.match(item.license, /Wikidata · CC0/);
  assert.equal(item.playable, false);
  assert.deepEqual(item.sources, []);
});

test('title search distinguishes Chinese-language releases in Taiwan and China; no origin is invented', async () => {
  const results = [11, 12, 13].map(id => ({show: {...show, id, name: `Story ${id}`, language: 'Chinese', externals: {}}}));
  const json = async url => url.startsWith(`${api}/search/shows`) ? results :
    wikidata(url, [entity('Q11', 11, 'Q865'), entity('Q12', 12, 'Q148')]);
  const lookup = country => search({...context('asian-drama', country), json, query: 'Story'});
  assert.deepEqual((await lookup('TW')).map(row => row.id), ['tvmaze:11']);
  assert.deepEqual((await lookup('CN')).map(row => row.id), ['tvmaze:12']);
  assert.equal((await lookup())[2].countryCode, '');
});

test('only scripted short episodes and unscripted variety receive their respective extra collection', async () => {
  const network = {country: {name: 'Japan', code: 'JP'}};
  const shows = [['Scripted', 15], ['Scripted', 0], ['Scripted', 55], ['Variety', 10], ['Animation', 10], ['News', 10]];
  const json = async () => shows.map(([type, averageRuntime], index) => ({show: {...show, id: index + 1,
    network, name: `Drama ${index + 1}`, type, averageRuntime, language: 'Japanese', externals: {}}}));
  const find = collection => search({...context(collection), query: 'Drama', json});
  assert.deepEqual((await find('asian-drama')).map(row => row.id), ['tvmaze:1', 'tvmaze:2', 'tvmaze:3', 'tvmaze:4']);
  assert.deepEqual((await find('short-drama')).map(row => row.id), ['tvmaze:1']);
  assert.deepEqual((await find('variety-show')).map(row => row.id), ['tvmaze:4']);
});

test('daily calendar deduplicates web/network entries, keeps real episode IDs and separates premieres from ongoing series', async () => {
  const entry = (id, status, number) => ({id: id * 10, name: `Episode ${number}`, number, season: 1,
    show: {...show, id, name: `Title ${id}`, status, network: {country: {code: 'KR'}}, externals: {}},
    airstamp: '2099-01-01T18:00:00Z', _links: {show: {href: `${api}/shows/${id}`}}});
  const running = entry(51, 'Running', 4), future = entry(52, 'In Development', 1);
  const next = entry(52, 'In Development', 2);
  const json = async url => {
    const parsed = new URL(url);
    if (parsed.pathname === '/schedule/web') return [{...running, show: undefined, _embedded: {show: running.show}}];
    if (parsed.searchParams.get('country') === 'KR') return [running, next, future];
    throw Object.assign(Error('local outage'), {code: 'unavailable'});
  };
  const find = sort => search({...context(), sort, json});
  assert.deepEqual((await find('schedule')).map(row => row.scheduledEpisode.id), ['510', '520']);
  assert.deepEqual((await find('upcoming')).map(row => row.nextEpisode.number), [1]);
  assert.deepEqual((await find('ongoing')).map(row => row.id), ['tvmaze:51']);
});

test('a discovery-only metadata failure cannot turn a playable query into an endless empty page', async () => {
  const request = context();
  request.filters.playable = true;
  assert.deepEqual(await tvmaze.search(request), {items: [], more: false});
});

test('a duration index hit must still match the TVmaze production and runtime', async () => {
  const data = [entity('Q714621', 55763, 'Q17'), entity('Q1058534', 8972, 'Q17')];
  const json = async url => {
    if (url.startsWith('https://query.wikidata.org/sparql?')) return {results: {bindings: data.map(row => ({s: {value: `http://www.wikidata.org/entity/${row.id}`}}))}};
    if (url.startsWith(`${api}/shows/`)) {
      const id = Number(url.split('/').pop());
      return {...show, id, name: id === 55763 ? 'Oshin' : 'Ultraman', language: 'Japanese', averageRuntime: id === 55763 ? 15 : 30};
    }
    return wikidata(url, data);
  };
  const items = await search({...context('short-drama'), json});
  assert.deepEqual(items.map(row => row.id), ['tvmaze:55763']);
});

test('optional actor credits and country enrichment outages leave primary TVmaze episode metadata intact', async () => {
  const ctx = parseInput({action: 'detail', id: 'tvmaze:43687'});
  const json = async url => {
    if (url.startsWith(`${api}/shows/43687?`)) return {...show, _embedded: {cast: [{person: {id: 65527, name: 'Lee Jung Jae'}}],
      previousepisode: {id: 3229672, number: 6, season: 3, _links: {show: {href: `${api}/shows/43687`}},
        image: {original: 'https://static.tvmaze.com/uploads/episode.jpg'}}}};
    throw Object.assign(Error('timeout'), {code: 'deadline-exceeded'});
  };
  const item = normalize(tvmaze, ctx, await tvmaze.detail({...ctx, json}));
  assert.equal(item.previousEpisode.id, '3229672');
  assert.equal(item.banner, 'https://static.tvmaze.com/uploads/episode.jpg');
  assert.deepEqual(item.related, []);
  assert.equal(item.playable, false);
});

test('detail links an official distributor trailer and related actor credits without promoting either to playable media', async () => {
  const id = 77469;
  const cast = [{person: {id: 396300, name: 'Teerapong Leowrakwong'}}];
  const row = {...show, id, language: 'Thai', name: 'Master of the House', externals: {imdb: 'tt31158587'},
    _embedded: {cast, seasons: [{number: 1, episodeOrder: 7}], crew: [{type: 'Director', person: {name: 'Director'}}],
      images: [{type: 'background', resolutions: {original: {url: 'https://static.tvmaze.com/uploads/background.jpg'}}}]}};
  const data = entity('Q127789883', id, 'Q869', 'tt31158587');
  data.claims.P1651 = [{...claim('7G8AZYoNZww'), qualifiers: {P3831: [{datavalue: {value: {id: 'Q622550'}}}],
    P2397: [{datavalue: {value: 'UCZoC-XeDO7HxbAdeCaRPPCw'}}]}}];
  const ctx = parseInput({action: 'detail', id: `tvmaze:${id}`});
  const detail = async author_url => {
    const json = async url => {
      if (url.startsWith(`${api}/shows/${id}?`)) return row;
      if (url.startsWith(`${api}/people/396300/`)) return [id, 49528].map(other => ({_links: {show: {href: `${api}/shows/${other}`}},
        _embedded: {show: {...row, id: other, name: other === id ? row.name : 'Prom Pissawat'}}}));
      if (url.startsWith('https://www.youtube.com/oembed?')) return {provider_name: 'YouTube', author_url, title: 'Master of the House | Official Trailer | Netflix'};
      return wikidata(url, [data]);
    };
    return normalize(tvmaze, ctx, await tvmaze.detail({...ctx, json}));
  };
  const item = await detail('https://www.youtube.com/@NetflixMY');
  assert.equal(item.trailer, 'https://www.youtube.com/watch?v=7G8AZYoNZww');
  assert.equal(item.banner, 'https://static.tvmaze.com/uploads/background.jpg');
  assert.equal(item.episodeCount, 7);
  assert.deepEqual(item.cast, ['Teerapong Leowrakwong']);
  assert.deepEqual(item.directors, ['Director']);
  assert.deepEqual(item.related.map(row => row.id), ['tvmaze:49528']);
  assert.deepEqual(item.sources, []);
  assert.equal((await detail('https://www.youtube.com/@NetflixMY_Fan')).trailer, '');
});

const slug = 'Red_Heroine_%E7%BA%A2%E4%BE%A0_%281929%29_-_episode_6.webm';
const file = {
  mime: 'video/webm', sha1: 'a0393fdbac0fab991884a9d2e96c9753e0f71cd0', size: 1125278059, height: 480,
  metadata: [{name: 'video'}, {name: 'playtime_seconds', value: 5711.072}],
  extmetadata: {License: {value: 'pd'}, Copyrighted: {value: 'False'}, LicenseShortName: {value: 'Public domain'}},
  url: `https://upload.wikimedia.org/wikipedia/commons/e/e4/${slug}`,
  descriptionurl: `https://commons.wikimedia.org/wiki/File:${slug}`,
};
const page = changes => async () => ({query: {pages: [{pageid: 68630790, title: 'File:Red Heroine 红侠 (1929) - episode 6.webm',
  videoinfo: [{...file, ...changes}]}]}});
const ebml = Buffer.concat([Buffer.from([0x1a, 0x45, 0xdf, 0xa3]), Buffer.from('\0webm\0V_VP8')]).toString();

test('a surviving serial instalment retains its real number, revision and edition identity across search, detail and resolve', async () => {
  const json = page();
  const [item] = await search({...context('asian-drama', 'CN'), json}, commonsdrama);
  assert.equal(item.id, 'commonsdrama:68630790');
  assert.equal(item.playable, true);
  assert.equal(commonsdrama.editionFor(item), '68630790');
  assert.equal(commonsfilm.editionFor(item), undefined);
  assert.equal(commonsdrama.editionFor({...item, kind: 'movie'}), undefined);
  const ctx = {...parseInput({action: 'detail', id: item.id, locale: 'id'}), json};
  const detail = normalize(commonsdrama, ctx, await commonsdrama.detail(ctx));
  assert.deepEqual(detail.units.map(row => [row.id, row.number]), [['6', 6]]);
  assert.equal(detail.genres.includes('Short'), false);
  assert.deepEqual((await commonsdrama.units({...ctx, season: 2})).items, []);
  await assert.rejects(commonsdrama.resolve({...ctx, unitId: '1'}), {code: 'not-found'});
  const resolve = {...ctx, action: 'resolve', unitId: '6', text: async () => ebml};
  const unit = normalize(commonsdrama, resolve, await commonsdrama.resolve(resolve));
  assert.equal(unit.sources[0].url, file.url);
  assert.equal(unit.sources[0].provider, 'commonsdrama');
  assert.match(unit.sources[0].license, /Wen Yimin.*Public domain/);
  assert.deepEqual(unit.sources[0].subtitles, []);
  const src = `https://commons.wikimedia.org/w/api.php?action=timedtext&title=File%3A${slug}&lang=id&trackformat=vtt&origin=%2A`;
  const timedtext = [{src, srclang: 'id', kind: 'subtitles', type: 'text/vtt'}];
  const captioned = await commonsdrama.resolve({...resolve, json: page({timedtext}),
    text: async url => url === src ? 'WEBVTT\n\n00:01.000 --> 00:03.000\nSang pendekar' : ebml});
  assert.equal(captioned.sources[0].subtitles[0].language, 'id');
  assert.match(captioned.sources[0].subtitles[0].license, /CC BY-SA/);
  for (const change of [{sha1: 'new-revision'}, {metadata: [...file.metadata, {name: 'audio'}]},
    {extmetadata: {...file.extmetadata, Restrictions: {value: 'restricted'}}}]) {
    await assert.rejects(commonsdrama.resolve({...resolve, json: page(change)}), {code: 'permission-denied'});
  }
});
