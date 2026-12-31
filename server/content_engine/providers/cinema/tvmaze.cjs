'use strict';

 const {filterItems, fold, safeUrl} = require('../../core/catalog.cjs');
const {failure} = require('../../core/request.cjs');
const {countryCode, languageCode, day, empty, origin, paginate, requireId, unique, yearTerm} = require('./common.cjs');
const {discover, hosts: wikimediaHosts} = require('./wikidata.cjs');
const drama = require('./drama.cjs');

const api = 'https://api.tvmaze.com';
const site = 'https://www.tvmaze.com';
const license = 'TVmaze · CC BY-SA 4.0 · https://creativecommons.org/licenses/by-sa/4.0/';
const image = value => origin(value, 'static.tvmaze.com');
const text = html => (html || '').replace(/<[^>]*>/g, ' ').replace(/&amp;/g, '&').replace(/&quot;/g, '"')
  .replace(/&#39;|&apos;/g, "'").replace(/&nbsp;|\s+/g, ' ').trim();
const info = (ctx, path) => ctx.json(`${api}/${path}`);
const positive = id => Number.isSafeInteger(id) && id > 0;
const validShow = show => positive(show?.id) && typeof show.name === 'string' && show.name.trim();
 const titlePages = new Map([
   ['www.netflix.com', /^\/(?:[a-z]{2}(?:-[a-z]{2})?\/)?title\/\d+\/?$/],
   ['www.iq.com', /^\/(?:album|play)\/[^/]+\/?$/],
   ['wetv.vip', /^\/(?:[a-z]{2}\/)?play\/[^/]+(?:\/[^/]+)?\/?$/],
   ['www.viki.com', /^\/tv\/\d+c(?:-[^/]+)?\/?$/],
   ['www.vidio.com', /^\/premier\/\d+(?:-[^/]+)?\/?$/],
   ['www.viu.com', /^\/ott\/[^/]+\/[^/]+\/vod\/\d+(?:\/[^/]+)?\/?$/],
   ['www.gmm-tv.com', /^\/contents\/(?:episode\/)?[a-zA-Z0-9]+\/?$/],
   ['v.qq.com', /^\/detail\/[a-zA-Z0-9]\/[a-zA-Z0-9]+\.html$/],
   ['v.youku.com', /^\/v_nextstage\/id_[a-zA-Z0-9]+\.html$/],
 ]);
 function officialPage(value) {
   const url = safeUrl(value);
   if (!url || url.length > 2048 || /%(?:00|0a|0d|2f|5c)/i.test(url)) return '';
   const {origin, hostname, pathname} = new URL(url);
   return titlePages.get(hostname)?.test(pathname) ? `${origin}${pathname}` : '';
 }
function episode(row, showId) {
  if (!positive(row?.id) || row._links?.show?.href !== `${api}/shows/${showId}`) throw failure('not-found', 'unrelated_episode');
  return {
    id: String(row.id), title: row.name, number: row.number ?? 0, season: row.season, type: row.type,
    synopsis: text(row.summary), thumbnail: image(row.image?.medium || row.image?.original),
    duration: row.runtime || 0, release: row.airstamp || row.airdate, rating: row.rating?.average,
    url: origin(row.url, 'www.tvmaze.com'), provider: 'tvmaze', license, playable: false, downloadable: false,
  };
}
function series(show, locale) {
  const {cast = [], crew = [], akas = [], seasons = [], images = [], nextepisode, previousepisode} = show._embedded || {};
  const backdrop = images.find(row => row.type === 'background' && row.main) ||
    images.find(row => row.type === 'background') || images.find(row => row.type === 'banner');
  const channels = [show.network, show.webChannel].filter(Boolean);
  const country = channels.find(channel => channel.country)?.country || show.dvdCountry;
  const animation = show.type === 'Animation';
  const language = show.language || '';
  const kind = animation && language === 'Japanese' ? 'anime' : animation && language === 'Chinese' ? 'donghua' : 'series';
  const status = {Ended: 'completed', Running: 'ongoing', 'In Development': 'upcoming', 'In Production': 'upcoming'}[show.status] || show.status;
  const local = akas.find(aka => aka.country?.code === (locale === 'id' ? 'ID' : 'US'));
  const externalIds = {tvmaze: String(show.id)};
  for (const [key, value] of Object.entries(show.externals || {})) if (value) externalIds[key] = String(value);
  const item = {
    id: `tvmaze:${show.id}`, kind, title: local?.name || show.name, originalTitle: show.name,
    aliases: unique([show.name, ...akas.map(aka => aka.name)]), synopsis: text(show.summary),
    provider: 'tvmaze', url: origin(show.url, 'www.tvmaze.com') || `${site}/shows/${show.id}`, license,
    poster: image(show.image?.medium || show.image?.original), banner: image(backdrop?.resolutions?.original?.url),
    format: show.type, genres: unique([...(show.genres || []), show.type !== 'Scripted' && show.type]),
    language, languageCode: languageCode(language), country: country?.name || '', countryCode: country?.code || '',
    externalIds, releaseDate: show.premiered, year: Number(show.premiered?.slice(0, 4)) || 0,
    duration: show.averageRuntime || show.runtime || 0, rating: show.rating?.average, status,
    popularity: show.weight || 0, updatedAt: show.updated ? new Date(show.updated * 1000).toISOString() : null,
    networks: channels.map(row => row.name), cast: unique(cast.map(row => row.person?.name)),
    characters: unique(cast.map(row => row.character?.name)), playable: false,
  };
  if (crew.length) {
    item.authors = unique(crew.filter(row => row.type === 'Creator').map(row => row.person?.name));
    item.crew = unique(crew.filter(row => row.person?.name).map(row => `${row.person.name} · ${row.type}`));
    item.directors = unique(crew.filter(row => row.type === 'Director').map(row => row.person?.name));
  }
  if (seasons.length) {
    item.seasons = seasons.map(row => ({number: row.number, name: row.name, episodeCount: row.episodeOrder || 0,
      release: row.premiereDate, thumbnail: image(row.image?.medium)}));
    if (seasons.every(row => positive(row.episodeOrder))) item.episodeCount = seasons.reduce((sum, row) => sum + row.episodeOrder, 0);
  }
  if (nextepisode) item.nextEpisode = episode(nextepisode, show.id);
  if (previousepisode) item.previousEpisode = episode(previousepisode, show.id);
  drama.classify(item);
  return item;
}
function matchesKind(item, kind) {
  return kind === 'all' || item.kind === kind;
}
function listShows(rows, ctx, filtered = true) {
  const shows = new Map();
  for (const row of rows) {
    const show = row.show || row._embedded?.show || row;
    if (!validShow(show)) continue;
    const item = shows.get(show.id) || series(show, ctx.locale);
    if (!matchesKind(item, ctx.kind)) continue;
    if (ctx.filters.actor && !item.cast.length) item.cast.push(ctx.filters.actor);
    if (row._embedded?.character?.name) item.characters.push(row._embedded.character.name);
    if (row.airstamp) {
      const unit = episode(row, show.id);
      const at = Date.parse(unit.release);
      if (at > Date.now()) {
        if (!item.nextEpisode || at < Date.parse(item.nextEpisode.release) ||
            (at === Date.parse(item.nextEpisode.release) && unit.number < item.nextEpisode.number)) item.nextEpisode = unit;
      } else if (!item.previousEpisode || at > Date.parse(item.previousEpisode.release) ||
          (at === Date.parse(item.previousEpisode.release) && unit.number > item.previousEpisode.number)) item.previousEpisode = unit;
      item.scheduledEpisode = item.nextEpisode || item.previousEpisode;
    }
    shows.set(show.id, item);
  }
  const items = [...shows.values()];
  return filtered ? filterItems(items, ctx) : items;
}
async function query(ctx) {
  if (ctx.page > 1) return empty();
  const results = await info(ctx, `search/shows?q=${encodeURIComponent(ctx.query)}`);
  const items = [];
  for (const {show} of results) {
    if (!validShow(show)) continue;
    const item = series(show, ctx.locale);
    if (matchesKind(item, ctx.kind)) items.push(item);
  }
  // TVmaze also matches foreign AKAs. Only retain aliases the provider confirms.
  const first = results[0]?.show;
  if (validShow(first) && items[0]?.id === `tvmaze:${first.id}` && !fold(first.name).includes(fold(ctx.query))) {
     const aliases = await drama.optional(ctx, info(ctx, `shows/${first.id}/akas`));
     if (Array.isArray(aliases)) items[0].aliases = unique([...items[0].aliases, ...aliases.map(alias => alias.name)]);
  }
  return {items, more: false};
}
async function byActor(ctx) {
  const people = await info(ctx, `search/people?q=${encodeURIComponent(ctx.filters.actor)}`);
  const person = people.find(row => fold(row.person?.name) === fold(ctx.filters.actor))?.person || people[0]?.person;
  if (!positive(person?.id)) return empty();
  const rows = await info(ctx, `people/${person.id}/castcredits?embed%5B%5D=show&embed%5B%5D=character`);
  const input = {...ctx, filters: {...ctx.filters, actor: person.name}};
  const items = listShows(rows, input, false);
  if (drama.isDrama(ctx) && ctx.filters.country) await drama.enrich(ctx, items.filter(item => !item.countryCode));
  return paginate(filterItems(items, input), ctx.page);
}
async function partial(ctx, calls) {
  const results = await Promise.allSettled(calls);
  ctx.signal?.throwIfAborted();
  const available = results.filter(row => row.status === 'fulfilled');
  if (!available.length && results.length) throw results[0].reason;
  return available.map(row => row.value);
}

async function schedules(ctx) {
  const asian = drama.isDrama(ctx);
  const code = countryCode(ctx.filters.country);
  const regions = code ? [code] : asian ? drama.countries : [ctx.kind === 'anime' ? 'JP' : ctx.kind === 'donghua' ? 'CN' : 'US'];
  const future = ['schedule', 'upcoming'].includes(ctx.sort);
  // One calendar day per page for the date selector. Premiere listings are
  // sparser, so cover several days within TVmaze's 20 calls / 10 s budget.
   const trending = asian && ctx.sort === 'trending';
   const window = asian && ctx.sort === 'upcoming' ? (code ? 5 : 2) : trending ? 2 : 1;
  const start = (ctx.page - 1) * window;
  if (start >= 31) return empty();
  const end = Math.min(31, start + window);
  const paths = [];
  for (let i = start; i < end; i++) {
    const date = day((future ? i : -i) + (asian ? 7 / 24 : 0));
    for (const region of regions) paths.push(`schedule?country=${region}&date=${date}`);
    paths.push(`schedule/web?date=${date}`);
  }
  const batches = await partial(ctx, paths.map(path => info(ctx, path)));
  const raw = listShows(batches.flat(), ctx, false);
  if (asian && code) await drama.enrich(ctx, raw.filter(item => !item.countryCode && item.collections));
  let items = filterItems(raw, ctx);
  if (ctx.sort === 'upcoming') {
    items = items.filter(item => item.nextEpisode && (!asian || (item.nextEpisode.number === 1 && item.nextEpisode.season === 1)));
    if (asian) for (const item of items) item.status = 'upcoming';
  }
   if (ctx.sort === 'latest' || ctx.sort === 'playing' || trending) {
    items = items.filter(item => item.previousEpisode);
    for (const item of items) item.scheduledEpisode = item.previousEpisode;
    if (ctx.sort === 'playing') items = items.filter(({previousEpisode: row}) => Date.parse(row.release) + row.duration * 60000 > Date.now());
  }
   // Trending ranks actually broadcast dramas in a rolling regional window;
   // the all-time popularity list is sourced from the Wikidata index instead.
   items.sort((a, b) => (trending && b.popularity - a.popularity) ||
     (Date.parse(a.scheduledEpisode?.release) - Date.parse(b.scheduledEpisode?.release)) * (future ? 1 : -1));
  return {items, more: ctx.sort !== 'playing' && end < 31};
}

async function indexFallback(ctx, error, rows) {
  ctx.signal?.throwIfAborted();
  if (!['unavailable', 'deadline-exceeded', 'resource-exhausted'].includes(error.code)) throw error;
  const records = await drama.optional(ctx, drama.fallback(ctx, rows, !rows));
  if (!records?.length) throw error;
  return records;
}

async function dramaSearch(ctx) {
  const f = ctx.filters;
  if (f.country && !drama.countries.includes(countryCode(f.country))) return empty();
  if (ctx.sort === 'schedule') return schedules(ctx);
  if (ctx.query && !yearTerm(ctx.query)) {
    let page;
    try { page = await query(ctx); }
    catch (error) {
      if (!['unavailable', 'deadline-exceeded', 'resource-exhausted'].includes(error.code) ||
          ctx.filters.collection === 'short-drama') throw error;
      const batch = await drama.candidates(ctx);
      const fallback = await drama.fallback(ctx, batch.rows.map(([, row]) => row));
      return {items: filterItems(fallback, ctx), more: batch.more};
    }
    await drama.enrich(ctx, page.items.filter(item => !item.countryCode || !item.collections));
    const items = filterItems(page.items, ctx);
    return {items: ctx.sort === 'upcoming' ? items.filter(item => item.status === 'upcoming') : items, more: false};
  }
  if (f.actor) return byActor(ctx);
   if (['upcoming', 'ongoing', 'latest', 'playing', 'seasonal', 'trending'].includes(ctx.sort)) return schedules(ctx);
   const batch = await drama.optional(ctx, drama.candidates(ctx));
  if (!batch) return schedules(ctx);
  const items = await partial(ctx, batch.rows.map(async ([id, row]) => {
    const show = await info(ctx, `shows/${id}`);
    if (!validShow(show) || String(show.id) !== id) return;
    const item = series(show, ctx.locale);
    if (!drama.merge(item, row)) return;
    return item;
  })).catch(error => indexFallback(ctx, error, batch.rows.map(([, row]) => row)));
  return {items: filterItems(items.filter(Boolean), ctx).sort((a, b) => (b.popularity || 0) - (a.popularity || 0)), more: batch.more};
}

 // The show links may be published before their embeds are populated. Fetch
 // those exact records for release notifications, never an announced total.
 async function fillEpisode(ctx, row, item, key, field) {
   if (item[field]) return;
   const link = row._links?.[key]?.href;
   const id = typeof link === 'string' && link.split('/').pop();
   if (!/^[1-9]\d{0,9}$/.test(id) || link !== `${api}/episodes/${id}`) return;
   const unit = await info(ctx, `episodes/${id}`);
   if (String(unit?.id) === id) item[field] = episode(unit, row.id);
 }

async function relatedDramas(ctx, cast) {
  for (const {person} of (cast || []).slice(0, 2)) {
    if (!positive(person?.id)) continue;
    const rows = await info(ctx, `people/${person.id}/castcredits?embed=show`);
    const matches = rows.filter(row => row._embedded?.show?.id !== Number(ctx.id) &&
      row._links?.show?.href === `${api}/shows/${row._embedded?.show?.id}`);
    const filters = {actor: person.name, collection: 'asian-drama'};
    const items = listShows(matches, {...ctx, kind: 'series', filters});
    if (items.length) return items.sort((a, b) => b.popularity - a.popularity).slice(0, 8);
  }
  return [];
}
// An exact P8600 mapping keeps series discovery on TVmaze's episode resolver. Never infer a match by title.
async function discoverSeries(ctx) {
  const batch = await discover(ctx, true);
  const items = [];
  for (const row of batch.items) {
    const id = row.externalIds.tvmaze;
    if (!id) continue;
    if (ctx.sort === 'completed' && row.status !== 'completed') continue;
    items.push({...row, id: `tvmaze:${id}`, provider: 'tvmaze', url: `${site}/shows/${id}`,
      metadataUrl: row.url, license: `${row.license} · ${license}`});
  }
  return {items: filterItems(items, ctx), more: batch.more};
}
async function index(ctx) {
  // TVmaze indexes blocks of 250 *IDs*, not 250 surviving rows. Deleted IDs must not shift later blocks.
  const block = Math.floor((ctx.page - 1) / 10);
  const offset = ((ctx.page - 1) % 10) * 25;
  let rows;
  try { rows = await info(ctx, `shows?page=${block}`); }
  catch (error) { if (error.code === 'not-found') return empty(); throw error; }
  const items = rows.filter(validShow).map(row => series(row, ctx.locale));
  if (ctx.sort === 'top') items.sort((a, b) => (b.rating || 0) - (a.rating || 0));
  else if (ctx.sort === 'name') items.sort((a, b) => a.title.localeCompare(b.title, ctx.locale));
  else items.sort((a, b) => b.popularity - a.popularity);
  const selected = items.slice(offset, offset + 25).filter(item => matchesKind(item, ctx.kind) &&
    (ctx.sort !== 'completed' || item.status === 'completed'));
  return {items: selected, more: true};
}
module.exports = {
  id: 'tvmaze', name: 'TVmaze', site, license, kinds: ['series', 'anime', 'donghua'],
  hosts: ['api.tvmaze.com', 'www.tvmaze.com', 'static.tvmaze.com', 'query.wikidata.org', 'www.youtube.com', ...wikimediaHosts],
  mediaHosts: [], priority: 25,
  minIntervalMs: 550, ttlMs: 3600000, minTtlMinutes: 60, minIntervalMinutes: 60,
  async search(ctx) {
    const f = ctx.filters;
    if (f.sub || f.playable) return empty();
    if (f.actor && !f.studio && !f.character && !f.author && !f.collection) return byActor(ctx);
    if (ctx.query && !yearTerm(ctx.query) && !f.studio && !f.author && !f.character && !f.country && !f.collection) return query(ctx);
    if (ctx.sort === 'playing' && ctx.page > 1) return empty();
    if (drama.isDrama(ctx)) return dramaSearch(ctx);
    if (['anime', 'donghua'].includes(ctx.kind)) return ['trending', 'weekly'].includes(ctx.sort) ? empty() : schedules(ctx);
    if (['schedule', 'upcoming', 'latest', 'ongoing', 'playing', 'seasonal'].includes(ctx.sort)) return schedules(ctx);
    if (f.studio || f.author || f.character || f.collection || f.country || f.language || f.year || f.genre || f.genres?.length ||
        yearTerm(ctx.query) || ['added', 'weekly', 'trending'].includes(ctx.sort)) return discoverSeries(ctx);
    return index(ctx);
  },
  async detail(ctx) {
    const embeds = ['seasons', 'cast', 'crew', 'akas', 'images', 'nextepisode', 'previousepisode'].map(key => `embed%5B%5D=${key}`).join('&');
    let row;
    try { row = await info(ctx, `shows/${requireId(ctx.id)}?${embeds}`); }
    catch (error) { return (await indexFallback(ctx, error))[0]; }
    if (!validShow(row) || String(row.id) !== ctx.id) throw failure('not-found', 'unknown_series');
    const item = series(row, ctx.locale);
    const knownDrama = !!item.collections;
    if (knownDrama || item.countryCode) {
       const [, related] = await Promise.all([drama.enrich(ctx, [item], true),
         knownDrama ? drama.optional(ctx, relatedDramas(ctx, row._embedded?.cast)) : undefined,
         drama.optional(ctx, fillEpisode(ctx, row, item, 'previousepisode', 'previousEpisode')),
         drama.optional(ctx, fillEpisode(ctx, row, item, 'nextepisode', 'nextEpisode'))]);
       if (item.collections) {
         item.officialUrl = officialPage(row.officialSite);
        item.banner ||= image(row._embedded?.previousepisode?.image?.original);
        item.related = knownDrama ? related : await drama.optional(ctx, relatedDramas(ctx, row._embedded?.cast));
      }
    }
    return item;
  },
  async units(ctx) {
    const id = requireId(ctx.id);
    let path = `shows/${id}/episodes?specials=1`;
    if (ctx.season !== undefined) {
      const rows = await info(ctx, `shows/${id}/seasons`);
      const season = rows.find(row => row.number === ctx.season);
      if (!positive(season?.id)) return empty();
      path = `seasons/${season.id}/episodes`;
    }
    const episodes = await info(ctx, path);
    const page = paginate(episodes, ctx.page, 60);
    return {items: page.items.map(row => episode(row, id)), more: page.more};
  },
  async resolve(ctx) {
    const id = requireId(ctx.id);
    const row = await info(ctx, `episodes/${requireId(ctx.unitId)}`);
    if (String(row.id) !== ctx.unitId) throw failure('not-found', 'unknown_episode');
    return episode(row, id);
  },
  async health(ctx) {
    const row = await info(ctx, 'shows/1');
    return validShow(row) && row.id === 1 && row.language === 'English' && !!image(row.image?.medium);
  },
};
