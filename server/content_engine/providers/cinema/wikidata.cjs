'use strict';

const {failure} = require('../../core/request.cjs');
const {fold} = require('../../core/catalog.cjs');
const {countryCode, languageCode, regions, languages, unique, wiki, publicDomain, thumbnail, day, yearTerm} = require('./common.cjs');

const host = 'www.wikidata.org';
const commons = 'commons.wikimedia.org';
const hosts = [host, commons, 'thumb.wikimedia.org', 'upload.wikimedia.org', 'wikimedia.org'];
const qid = /^Q[1-9]\d{0,9}$/;
const filmTypes = ['Q11424', 'Q202866', 'Q93204', 'Q29168811', 'Q226730', 'Q20667187'];
const seriesTypes = ['Q5398426', 'Q1259759', 'Q581714'];
const genres = {
  Q130232: 'Drama', Q157443: 'Comedy', Q188473: 'Action', Q319221: 'Adventure', Q1054574: 'Romance',
  Q93204: 'Documentary', Q202866: 'Animation', Q200092: 'Horror', Q2484376: 'Thriller', Q959790: 'Crime',
  Q157394: 'Fantasy', Q471839: 'Science Fiction', Q1200678: 'Mystery', Q172980: 'Western', Q369747: 'War',
  Q1535153: 'Superhero', Q17013749: 'History', Q226730: 'Silent', Q842256: 'Musical', Q846544: 'Disaster',
};
const countryIds = new Map(Object.entries(regions).map(([key, row]) => [row[0], key]));
const languageIds = new Map(Object.entries(languages).map(([key, row]) => [row[0], key]));
languageIds.set('Q9192', 'zh');
const refs = {actor: 'P161', studio: 'P272', author: 'P57', character: 'P674', collection: 'P179'};
const values = (row, key) => (row.claims?.[key] || []).filter(s => s.rank !== 'deprecated').map(s => s.mainsnak?.datavalue?.value).filter(Boolean);
const links = (row, key) => values(row, key).map(v => v.id).filter(id => qid.test(id));
const isType = (row, choices) => links(row, 'P31').some(id => choices.includes(id));
const label = (row, locale) => row?.labels?.[locale]?.value || row?.labels?.en?.value || row?.labels?.mul?.value || Object.values(row?.labels || {})[0]?.value;
const types = series => series ? seriesTypes : filmTypes;
const statement = (key, ids) => `haswbstatement:${ids.map(id => `${key}=${id}`).join('|')}`;
const searchText = name => name.replace(/[^\p{L}\p{N}\p{M} ]/gu, ' ').trim();

async function namedFilter(ctx, name) {
  const response = await wiki(ctx, host, {action: 'wbsearchentities', language: ctx.locale, search: name, limit: 3});
  return response.search?.map(row => row.id).filter(id => qid.test(id)) || [];
}
async function searchIds(ctx, series, dramaRegions) {
  const {filters: f, query, page, sort} = ctx;
  const limit = dramaRegions ? 8 : 12;
  const offset = (page - 1) * limit;
  if (offset + limit > 10000) return null;
  const tokens = [];
  if (!dramaRegions) tokens.push(statement('P31', types(series)));
  else {
    if (f.collection === 'variety-show') {
      tokens.push(statement('P136', ['Q336181', 'Q182415', 'Q846662', 'Q622812', 'Q3421644']));
    } else {
      tokens.push(statement('P31', ['Q5398426', 'Q1259759', 'Q526877']), '-haswbstatement:P31=Q581714', '-haswbstatement:P136=Q202866');
    }
    if (sort === 'completed' || f.status === 'completed') tokens.push('haswbstatement:P582');
  }
  const requested = new Set();
  if (series) tokens.push('haswbstatement:P8600');
  const code = countryCode(f.country);
  const language = languageCode(f.language);
  if (code) tokens.push(statement('P495', [regions[code][0]]));
  else if (dramaRegions) tokens.push(statement('P495', dramaRegions.map(key => regions[key][0])));
  if (language) tokens.push(statement('P364', language === 'zh' ? ['Q7850', 'Q9192'] : [languages[language][0]]));
  for (const genre of unique([f.genre, ...(f.genres || [])])) {
    const term = fold(genre);
    const id = Object.keys(genres).find(key => fold(genres[key]) === term || key === 'Q471839' && term === 'sci fi');
    if (id === 'Q202866') tokens.push('haswbstatement:P31=Q202866|P31=Q29168811|P136=Q202866');
    else if (id === 'Q93204') tokens.push('haswbstatement:P31=Q93204|P136=Q93204');
    else if (dramaRegions && id === 'Q130232') tokens.push(statement('P136', [id, 'Q1366112']));
    else if (id) tokens.push(statement('P136', [id]));
  }
  for (const [field, property] of Object.entries(refs)) {
    if (!f[field] || (dramaRegions && field === 'collection')) continue;
    const ids = await namedFilter(ctx, f[field]);
    if (!ids.length) return null;
    tokens.push(statement(property, ids));
    for (const id of ids) requested.add(id);
  }
  const year = f.year || yearTerm(query);
  const search = yearTerm(query) ? '' : searchText(query);
  if (search) tokens.unshift(search);
  if (year) tokens.push(String(year));
  else if (!search && ['latest', 'playing', 'upcoming'].includes(sort)) tokens.push(String(new Date().getUTCFullYear() + (sort === 'upcoming' ? 1 : 0)));
  if (sort === 'top') tokens.push('haswbstatement:P444');
  const order = sort === 'added' ? 'create_timestamp_desc' : sort === 'latest' ? 'last_edit_desc' : search ? 'relevance' : 'incoming_links_desc';
  const data = await wiki(ctx, host, {action: 'query', list: 'search', srnamespace: 0, srprop: '', srlimit: limit, sroffset: offset,
    srsort: order, srsearch: tokens.join(' ')});
  if (!Array.isArray(data.query?.search)) throw failure('failed-precondition', 'invalid_search');
  return {ids: data.query.search.map(row => row.title).filter(id => qid.test(id)), requested, more: Number.isInteger(data.continue?.sroffset)};
}

// AQS reports completed UTC dates. Rank disambiguated film / TV articles by actual views, never by edits.
async function trending(ctx, series) {
  const scores = new Map();
  const locale = ctx.locale === 'id' ? 'id' : 'en';
  const count = ctx.sort === 'weekly' ? 7 : 1;
  let lag = 0;
  for (let i = 1; i <= count + lag; i++) {
    const date = day(-i).replaceAll('-', '/');
    const url = `https://wikimedia.org/api/rest_v1/metrics/pageviews/top/${locale}.wikipedia/all-access/${date}`;
    let data;
    try { data = await ctx.json(url); }
    catch (error) {
      if (i !== 1 || error.code !== 'not-found') throw error;
      lag = 1; // Yesterday's UTC partition has not been published yet.
      continue;
    }
    const entries = data.items?.[0]?.articles;
    if (!Array.isArray(entries)) throw failure('failed-precondition', 'invalid_pageviews');
    for (const {article, views} of entries) {
      if (!Number.isSafeInteger(views) || !/^[^:|#]{1,130}_\([^()]+\)$/.test(article)) continue;
      const title = article.replaceAll('_', ' ');
      if (!(series ? /\([^()]*\b(TV series|miniseries|seri televisi)\b/i : /\([^()]*\bfilm\b/i).test(title)) continue;
      scores.set(title, (scores.get(title) || 0) + views);
    }
  }
  const limit = 12;
  const titles = [...scores.keys()].sort((a, b) => scores.get(b) - scores.get(a));
  const start = (ctx.page - 1) * limit;
  const slice = titles.slice(start, start + limit);
  if (!slice.length) return {rows: [], more: false};
  const site = `${locale}wiki`;
  const rows = await entities(ctx, {sites: site, titles: slice.join('|'), sitefilter: site}, 'claims|labels|aliases|descriptions|sitelinks');
  for (const row of rows) row.views = scores.get(row.sitelinks?.[site]?.title) || 0;
  return {rows: rows.sort((a, b) => b.views - a.views), more: start + limit < titles.length};
}
async function entities(ctx, selector, props = 'claims|labels|aliases|descriptions') {
  const data = await wiki(ctx, host, {action: 'wbgetentities', ...selector, props, languages: 'en|id|mul|ja|ko|zh|zh-hans|th|fr'});
  if (!data.entities || typeof data.entities !== 'object') throw failure('failed-precondition', 'invalid_entities');
  return Object.values(data.entities).filter(row => qid.test(row.id) && !row.missing);
}
async function fetchRows(ctx, ids) {
  if (!ids.length) return [];
  const rows = await entities(ctx, {ids: ids.join('|')});
  const indexed = new Map(rows.map(row => [row.id, row]));
  return ids.map(id => indexed.get(id)).filter(Boolean);
}
function files(row) {
  return unique(['P3383', 'P18', 'P154'].map(key => values(row, key)[0]).filter(file =>
    typeof file === 'string' && /^[^|#\n]{1,200}\.(png|jpe?g|svg|webp)$/i.test(file)));
}
async function images(ctx, rows) {
  const names = unique(rows.flatMap(files));
  const urls = new Map();
  if (!names.length) return urls;
  const response = await wiki(ctx, commons, {action: 'query', prop: 'imageinfo', titles: names.map(name => `File:${name}`).join('|'),
    iiprop: 'url|mime|extmetadata', iiurlwidth: 500, iilimit: 1, iiextmetadatafilter: 'License|Copyrighted|LicenseShortName|Restrictions'});
  for (const page of response.query?.pages || []) {
    const info = page.imageinfo?.[0];
    if (publicDomain(info) && info.mime?.startsWith('image/')) urls.set(page.title.slice(5), thumbnail(info));
  }
  return urls;
}
async function names(ctx, rows, detail, requested) {
  const ids = new Set(requested);
  const limits = detail ? {P57: 3, P272: 5, P1657: 1, P179: 3, P495: 4, P364: 4, P136: 6, P161: 14, P674: 8, P58: 2} :
    {P495: 2, P364: 2, P179: 2, P136: 2, P161: 1, P272: 1, P57: 1};
  for (const [key, n] of Object.entries(limits)) {
    for (const row of rows) {
      for (const id of links(row, key).slice(0, n)) {
        if (countryIds.has(id) || languageIds.has(id) || genres[id]) continue;
        if (ids.size < 50) ids.add(id);
      }
    }
  }
  if (!ids.size) return new Map();
  const terms = await entities(ctx, {ids: [...ids].join('|')}, 'labels');
  return new Map(terms.map(row => [row.id, label(row, ctx.locale)]));
}
function release(row, series) {
  const date = values(row, series ? 'P580' : 'P577')[0] || values(row, 'P577')[0];
  const match = /^\+(\d{4})-(\d{2})-(\d{2})T/.exec(date?.time);
  if (!match || date.precision < 9) return {};
  const year = Number(match[1]);
  return {year, releaseDate: date.precision >= 11 && match[2] !== '00' && match[3] !== '00' ? date.time.slice(1, 11) : null};
}
function rating(row) {
  for (const [id, source] of [['Q37312', 'IMDb'], ['Q105584', 'Rotten Tomatoes']]) {
    const score = row.claims.P444?.find(s => s.rank !== 'deprecated' && s.qualifiers?.P447?.[0]?.datavalue?.value?.id === id &&
      /^\d+(\.\d+)?\/10$/.test(s.mainsnak?.datavalue?.value));
    if (score) return {rating: Number.parseFloat(score.mainsnak.datavalue.value), ratingSource: source};
  }
  return {};
}
function mapRow(ctx, row, series, terms, art) {
  const local = ctx.locale;
  const namesOf = key => unique(links(row, key).map(id => terms.get(id)));
  const countryCodes = unique(links(row, 'P495').map(id => countryIds.get(id)));
  const languageCodes = unique(links(row, 'P364').map(id => languageIds.get(id)));
  const countries = unique(links(row, 'P495').map(id => regions[countryIds.get(id)]?.[1] || terms.get(id)));
  const spoken = unique(links(row, 'P364').map(id => languages[languageIds.get(id)]?.[1] || terms.get(id)));
  const titles = values(row, 'P1476').map(t => t.text);
  const title = label(row, local) || titles[0];
  if (!title) return;
  const originalTitle = titles[0] || label(row, languageCodes[0]) || title;
  const aliases = unique([...titles, ...Object.values(row.labels || {}).map(v => v.value),
    ...Object.values(row.aliases || {}).flatMap(rows => rows.map(v => v.value))]).filter(value => value !== title);
  const runtime = values(row, 'P2047')[0];
  const factor = {Q7727: 1, Q11574: 1 / 60, Q25235: 60}[runtime?.unit?.split('/').pop()];
  const duration = factor && Number(runtime.amount) > 0 ? Math.round(Number(runtime.amount) * factor) : 0;
  const dates = release(row, series);
  const upcoming = dates.releaseDate ? dates.releaseDate > day(0) : dates.year > new Date().getUTCFullYear();
  const genreNames = links(row, 'P136').map(id => genres[id] || terms.get(id)?.replace(/ film$/i, ''));
  if (isType(row, ['Q202866', 'Q29168811', 'Q581714'])) genreNames.push('Animation');
  if (isType(row, ['Q93204'])) genreNames.push('Documentary');
  const tvmaze = values(row, 'P8600')[0];
  const imdb = values(row, 'P345')[0];
  const externalIds = {wikidata: row.id};
  if (/^tt\d+$/.test(imdb)) externalIds.imdb = imdb;
  if (series && /^[1-9]\d{0,9}$/.test(tvmaze)) externalIds.tvmaze = tvmaze;
  const posters = files(row).map(name => art.get(name.replaceAll('_', ' '))).filter(Boolean);
  const collectionName = fold(ctx.filters.collection);
  const collection = collectionName && row.claims.P179?.find(claim => claim.rank !== 'deprecated' &&
    fold(terms.get(claim.mainsnak?.datavalue?.value?.id)) === collectionName);
  const ordinal = Number(collection?.qualifiers?.P1545?.[0]?.datavalue?.value);
  return {
    id: `wikidata:${row.id}`, kind: series ? 'series' : 'movie', provider: 'wikidata', license: 'Wikidata · CC0 1.0',
    url: `https://${host}/wiki/${row.id}`, title, originalTitle, aliases, externalIds, ...dates, ...rating(row),
    synopsis: row.descriptions?.[local]?.value || row.descriptions?.en?.value || '', duration,
    poster: posters[0] || '', banner: posters[1] || '', countries, countryCodes, country: countries[0] || '', countryCode: countryCodes[0] || '',
    languages: spoken, languageCodes, language: spoken[0] || '', languageCode: languageCodes[0] || '',
    cast: namesOf('P161'), authors: unique([...namesOf('P57'), ...namesOf('P58')]), characters: namesOf('P674'),
    directors: namesOf('P57'), studios: namesOf('P272'), genres: unique(genreNames), ageRating: namesOf('P1657')[0] || '',
    collections: namesOf('P179'), format: series ? 'series' : 'movie', playable: false,
    ...(Number.isFinite(ordinal) && ctx.filters.collection ? {collectionOrder: ordinal} : {}),
    status: upcoming ? 'upcoming' : series ? (values(row, 'P582').length ? 'completed' : '') : dates.year ? 'completed' : '',
    ...(row.views ? {pageviews: row.views} : {}),
  };
}
async function enrich(ctx, rows, series, detail = false, requested) {
  const selected = rows.filter(row => isType(row, types(series)));
  if (!selected.length) return [];
  const [labels, art] = await Promise.all([names(ctx, selected, detail, requested), images(ctx, selected)]);
  return selected.map(row => mapRow(ctx, row, series, labels, art)).filter(Boolean);
}
async function discover(ctx, series = false) {
  let batch;
  if (['trending', 'weekly'].includes(ctx.sort) && !ctx.query) batch = await trending(ctx, series);
  else {
    const search = await searchIds(ctx, series);
    if (!search) return {items: [], more: false};
    batch = {rows: await fetchRows(ctx, search.ids), more: search.more, requested: search.requested};
  }
  const items = await enrich(ctx, batch.rows, series, false, batch.requested);
  if (ctx.filters.collection) {
    items.sort((a, b) => (a.collectionOrder ?? Infinity) - (b.collectionOrder ?? Infinity) ||
      (a.year || Infinity) - (b.year || Infinity) || (a.releaseDate || '').localeCompare(b.releaseDate || ''));
  }
  return {items, more: batch.more};
}
module.exports = {hosts, host, discover, fetchRows, enrich, links, qid, filmTypes, isType, label, searchIds, values, names};
