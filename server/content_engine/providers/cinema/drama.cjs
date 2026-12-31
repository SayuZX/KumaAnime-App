'use strict';

const {failure} = require('../../core/request.cjs');
const {regions, countryCode, unique, wiki} = require('./common.cjs');
const {host, qid, searchIds, fetchRows, links, names, values, enrich: wikiRecords} = require('./wikidata.cjs');

const countries = ['KR', 'CN', 'JP', 'TH', 'ID', 'TW'];
const collections = ['asian-drama', 'short-drama', 'variety-show'];
const variety = new Set(['Variety', 'Reality', 'Game Show', 'Talk Show']);
const languages = new Set(['ko', 'zh', 'ja', 'th', 'id']);
const regionalChannels = new Set([...countries, 'SG', 'MY', 'PH', 'VN']);
const countryOf = new Map(Object.entries(regions).map(([code, row]) => [row[0], code]));
const shortMinutes = 25;
const isDrama = ctx => ['series', 'all'].includes(ctx.kind) && collections.includes(ctx.filters.collection);
const eligible = item => item.kind === 'series' && (item.format === 'Scripted' || variety.has(item.format));

// A language can place a global streaming release in Asian discovery, but never
// identifies the production country (especially Mandarin in Taiwan vs. China).
function classify(item) {
  if (!eligible(item)) return;
  const fromRegion = item.countryCodes?.length ? item.countryCodes.some(code => countries.includes(code)) : countries.includes(item.countryCode);
  if (!fromRegion && (item.countryCode || !languages.has(item.languageCode))) return;
  item.collections = ['asian-drama'];
  if (variety.has(item.format)) item.collections.push('variety-show');
  else if (item.duration > 0 && item.duration <= shortMinutes) item.collections.push('short-drama');
}

// TVmaze has no duration filter. Bound the projection before the genre join and
// check the actual episode runtime on the TVmaze record, not a series total.
async function shortIds(ctx) {
  const size = 8;
  const code = countryCode(ctx.filters.country);
  const regionsList = (code ? [code] : countries).map(key => `wd:${regions[key][0]}`).join(' ');
  const query = `SELECT DISTINCT ?s ?rank WHERE {
    { SELECT ?id ?c ?s ?rank ?n WHERE {
      ?s wdt:P8600 ?id; wdt:P2047 ?n; wikibase:sitelinks ?rank; wdt:P495 ?c.
      VALUES ?c {${regionsList}}
    } LIMIT 30000 }
    FILTER(?n>0 && ?n<=${shortMinutes}) VALUES ?type {wd:Q5398426 wd:Q1259759 wd:Q526877}
    ?s wdt:P31 ?type . FILTER NOT EXISTS {?s wdt:P136 wd:Q202866}
  } ORDER BY DESC(?rank) ?s LIMIT ${size + 1} OFFSET ${(ctx.page - 1) * size}`;
  const data = await ctx.json(`https://query.wikidata.org/sparql?${new URLSearchParams({format: 'json', query})}`);
  const rows = data?.results?.bindings;
  if (!Array.isArray(rows)) throw failure('failed-precondition', 'invalid_drama_index');
  const ids = rows.slice(0, size).map(row => row.s?.value?.split('/').pop()).filter(id => qid.test(id));
  return {ids, more: rows.length > size};
}

async function candidates(ctx) {
  const batch = ctx.filters.collection === 'short-drama' ? await optional(ctx, shortIds(ctx)) : await searchIds(ctx, true, countries);
  if (!batch && ctx.filters.collection === 'short-drama') return null;
  if (!batch?.ids.length) return {rows: [], more: false};
  const entries = await fetchRows(ctx, batch.ids);
  const rows = new Map();
  for (const row of entries) {
    const id = values(row, 'P8600')[0];
    if (/^[1-9]\d{0,9}$/.test(id)) rows.set(id, row);
  }
  return {rows: [...rows], more: batch.more};
}

function merge(item, row) {
  if (!values(row, 'P8600').includes(item.externalIds.tvmaze)) return false;
  const imdb = values(row, 'P345');
  if (imdb.length && item.externalIds.imdb && !imdb.includes(item.externalIds.imdb)) return false;
  const origins = links(row, 'P495');
  const codes = unique(origins.map(id => countryOf.get(id)));
  if (origins.length) {
    // A foreign franchise or co-production with a foreign broadcaster is not
    // necessarily the local-language edition (e.g. the US edition of a game show).
    if (!codes.length || (item.countryCode && !regionalChannels.has(item.countryCode) && !languages.has(item.languageCode))) return false;
    item.countryCodes = codes;
    item.countryCode = codes[0];
    item.countries = codes.map(code => regions[code][1]);
    item.country = item.countries[0];
    delete item.collections;
    classify(item);
  }
  item.externalIds.wikidata = row.id;
  item.metadataUrl = `https://${host}/wiki/${row.id}`;
  item.license += ' · Wikidata · CC0 1.0';
  const titles = values(row, 'P1476');
  item.aliases = unique([...item.aliases, ...Object.values(row.labels || {}).map(label => label.value), ...titles.map(title => title.text)]);
  item.originalTitle = titles.find(title => title.language === item.languageCode)?.text || item.originalTitle;
  return true;
}

async function optional(ctx, work) {
  try { return await work; }
  catch (error) {
    ctx.signal?.throwIfAborted();
    if (!['not-found', 'resource-exhausted', 'unavailable', 'deadline-exceeded', 'permission-denied', 'failed-precondition', 'out-of-range'].includes(error.code)) throw error;
  }
}

async function mappings(ctx, items) {
  const ids = items.map(item => `P8600=${item.externalIds.tvmaze}`);
  const response = await wiki(ctx, host, {action: 'query', list: 'search', srnamespace: 0, srprop: '',
    srlimit: ids.length, srsearch: `haswbstatement:${ids.join('|')}`});
  const keys = response.query?.search?.map(row => row.title).filter(id => qid.test(id));
  return keys?.length ? fetchRows(ctx, keys) : [];
}

// Keep the original TVmaze identifier so bookmarks, follow state and episode
// requests still point to the same series after the primary service recovers.
async function fallback(ctx, rows, detail = false) {
  if (!rows) rows = await mappings(ctx, [{externalIds: {tvmaze: ctx.id}}]);
  const matched = rows.filter(row => {
    const ids = values(row, 'P8600');
    return ids.length === 1 && /^[1-9]\d{0,9}$/.test(ids[0]) && (!detail || ids[0] === ctx.id) &&
      links(row, 'P31').some(id => ['Q5398426', 'Q1259759'].includes(id)) &&
      !links(row, 'P31').includes('Q581714') && !links(row, 'P136').includes('Q202866') &&
      links(row, 'P495').some(id => countries.includes(countryOf.get(id)));
  });
  if (detail && matched.length !== 1) return [];
  const records = await wikiRecords(ctx, matched, true, detail);
  return records.map(record => {
    const id = record.externalIds.tvmaze;
    const claims = matched.find(row => row.id === record.externalIds.wikidata);
    const type = links(claims, 'P136').find(id => ['Q336181', 'Q182415', 'Q846662', 'Q622812', 'Q3421644'].includes(id));
    const collections = ['asian-drama'];
    if (type) collections.push('variety-show');
    return {...record, id: `tvmaze:${id}`, provider: 'tvmaze', metadataUrl: record.url,
      url: `https://www.tvmaze.com/shows/${id}`, collections, metadataFallback: true};
  });
}

// Only surface an external watch page for an identified official distributor.
// A Wikidata video statement alone is neither a trailer nor a playback grant.
async function trailer(ctx, item, row) {
  if (!item.networks.includes('Netflix')) return;
  const video = row.claims.P1651?.find(statement => statement.rank !== 'deprecated' &&
    statement.qualifiers?.P3831?.some(role => ['Q622550', 'Q66547489'].includes(role.datavalue?.value?.id)) &&
    statement.qualifiers.P2397?.some(channel => /^UC[\w-]{22}$/.test(channel.datavalue?.value)));
  const id = video?.mainsnak?.datavalue?.value;
  if (typeof id !== 'string' || !/^[\w-]{11}$/.test(id)) return;
  const url = `https://www.youtube.com/watch?v=${id}`;
  const data = await ctx.json(`https://www.youtube.com/oembed?${new URLSearchParams({url, format: 'json'})}`);
  if (data?.provider_name === 'YouTube' && /^https:\/\/www\.youtube\.com\/@Netflix(?:MY|Asia|Indonesia|JP|KR|Thailand|Taiwan)?$/i.test(data.author_url) &&
      /\bofficial trailer\b/i.test(data.title) && item.aliases.some(title => data.title.includes(title))) item.trailer = url;
}

async function credits(ctx, item, row) {
  if (!['P57', 'P58', 'P161', 'P272'].some(key => links(row, key).length)) return;
  const terms = await names(ctx, [row], true);
  const people = key => links(row, key).map(id => terms.get(id)).filter(Boolean);
  item.directors = unique([...(item.directors || []), ...people('P57')]);
  item.authors = unique([...(item.authors || []), ...people('P58')]);
  item.studios = people('P272');
  if (!item.cast.length) item.cast = people('P161');
  const director = ctx.locale === 'id' ? 'Sutradara' : 'Director';
  const writer = ctx.locale === 'id' ? 'Penulis' : 'Writer';
  item.crew = unique([...(item.crew || []), ...people('P57').map(name => `${name} · ${director}`),
    ...people('P58').map(name => `${name} · ${writer}`)]);
}

async function enrich(ctx, items, detail = false) {
  const selected = items.filter(item => eligible(item) && (item.collections || !item.countryCode || regionalChannels.has(item.countryCode))).slice(0, 24);
  if (!selected.length) return;
  const rows = await optional(ctx, mappings(ctx, selected));
  if (!rows?.length) return;
  for (const item of selected) {
    const row = rows.find(row => values(row, 'P8600').includes(item.externalIds.tvmaze));
    if (!row || !merge(item, row)) continue;
    if (detail && item.collections) {
      await Promise.all([optional(ctx, trailer(ctx, item, row)), optional(ctx, credits(ctx, item, row))]);
    }
  }
}

module.exports = {countries, isDrama, classify, candidates, merge, enrich, optional, fallback};
