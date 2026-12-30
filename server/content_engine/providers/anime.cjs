'use strict';

const {failure} = require('../core/request.cjs');

const unique = values => [...new Set(values.filter(Boolean))];
const empty = () => ({items: [], more: false});
const unavailable = () => failure('not-found', 'not_found');
const invalidMetadata = () => failure('failed-precondition', 'malformed_metadata');
const metadataOnly = {playable: false, resolvable: false, downloadable: false};
const genresOf = filters => unique([filters.genre, ...(filters.genres ?? [])]);
const day = date => date.toISOString().slice(0, 10);
const today = (offset = 0) => day(new Date(Date.now() + offset * 86400000));
const seasons = ['Winter', 'Spring', 'Summer', 'Fall'];
const wikiSite = 'https://www.wikidata.org';
const wikiQuery = 'https://query.wikidata.org/sparql';
const wikiLicense = 'Wikidata · CC0 1.0';
const wikiSize = 12;
const isEntity = id => /^Q[1-9]\d{0,11}$/.test(id);
const wikiUrl = id => `${wikiSite}/wiki/${id}`;
const entityId = value => value?.split('/').at(-1);
const wikiLanguages = 'id|en|ja|zh|ko';
const countries = {Q17:'JP', Q148:'CN', Q8646:'HK', Q865:'TW', Q884:'KR', Q252:'ID', Q30:'US'};
const languages = {Q5287:'ja', Q9176:'ko', Q7850:'zh', Q9192:'zh', Q727694:'zh', Q24841726:'zh', Q9186:'zh', Q9240:'id', Q1860:'en'};
const chineseOrigins = ['Q148', 'Q8646', 'Q865'];
const formats = {
  anime: {TV:['Q63952888','Q117467261'], Movie:['Q20650540','Q117209498'], OVA:['Q220898','Q113687694'],
    ONA:['Q1047299','Q113671041'], Special:['Q104775758'], Anime:['Q1107']},
  donghua: {TV:['Q136438882','Q117467246'], Movie:['Q136465905','Q202866'], ONA:['Q117467240','Q1047299','Q113671041']},
  manga: {Manga:['Q21198342','Q8274']}, manhwa: {Manhwa:['Q74262765','Q562214'], Webtoon:['Q7978994']},
  manhua: {Manhua:['Q137637896','Q137644978','Q133863495','Q754669']}, novel: {'Light Novel':['Q104213567','Q747381']},
  comic: {Comic:['Q11043972','Q14406742','Q1760610','Q725377'], Webtoon:['Q7978994','Q213369']},
};
const wikiKinds = Object.keys(formats);
const comicKinds = new Set(['manga', 'manhwa', 'manhua', 'comic']);
// Generic animated films and print comics need an explicit country constraint.
const regionalTypes = new Set(['Q117467246','Q117467240','Q202866','Q14406742','Q1760610','Q725377','Q213369']);
const allTypes = unique(wikiKinds.flatMap(kind => Object.values(formats[kind]).flat())).filter(id => !regionalTypes.has(id));
const blockedGenres = ['Q172067','Q185529','Q219559'];
const genreIds = {
  Action:['Q15637293','Q1762165','Q188473'], Adventure:['Q15712918','Q21802675'],
  Fantasy:['Q15637301','Q132311'], Comedy:['Q15286013','Q40831'], 'Sci-Fi':['Q5366020','Q24925'],
  Drama:['Q15637299'], Horror:['Q12767035'], Mystery:['Q15637305','Q6585139'], Romance:['Q15637310'],
  Supernatural:['Q61942616','Q7644030'], 'Slice of Life':['Q15428604'], 'Dark Fantasy':['Q794912'],
  Isekai:['Q53911753'], 'Martial Arts':['Q136806262'], 'Romantic Comedy':['Q15712145','Q860626'],
};
const genreNames = new Map(Object.entries(genreIds).flatMap(([name, ids]) => ids.map(id => [id, name])));
const credits = {studio:'P272', actor:'P725', character:'P674', author:'P50', artist:'P110'};
const relations = {P155:'prequel', P156:'sequel', P144:'basedOn', P4969:'adaptation'};
const idsByProperty = {P345:'imdb', P4835:'thetvdb', P8600:'tvmaze', P4983:'tmdbTv', P4947:'tmdbMovie', P4086:'mal', P4087:'mal',
  P8729:'anilist', P8731:'anilist', P11149:'mangaupdates'};

async function wikiApi(ctx, params) {
  const result = await ctx.json(`${wikiSite}/w/api.php?${new URLSearchParams({...params, format:'json', formatversion:2})}`);
  if (result?.error) throw failure(result.error.code === 'ratelimited' ? 'resource-exhausted' : 'unavailable', 'wikidata_error');
  return result;
}
async function entities(ctx, ids, props = 'info|labels|descriptions|aliases|claims') {
  if (!ids.length) return {};
  const result = await wikiApi(ctx, {action:'wbgetentities', ids:ids.join('|'), props, languages:wikiLanguages});
  if (!result?.entities) throw invalidMetadata();
  return result.entities;
}
async function sparql(ctx, query) {
  const url = `${wikiQuery}?${new URLSearchParams({format:'json', query})}`;
  const rows = (await ctx.json(url))?.results?.bindings;
  if (!Array.isArray(rows)) throw invalidMetadata();
  return rows;
}
const statements = (entity, key) => (entity.claims?.[key] ?? []).filter(s => s.rank !== 'deprecated' && s.mainsnak.datavalue);
const valueOf = s => s.mainsnak.datavalue.value;
const values = (entity, key) => statements(entity,key).map(valueOf);
const references = (entity, key) => values(entity,key).map(v => v.id).filter(isEntity);
const qualifier = (s, key) => s.qualifiers?.[key]?.[0]?.datavalue?.value;
const label = (e, locale) => e?.labels?.[locale]?.value || e?.labels?.en?.value || Object.values(e?.labels ?? {})[0]?.value;
const description = (e, locale) => e.descriptions?.[locale]?.value || e.descriptions?.en?.value;
const numberOf = (e, key) => Number(values(e,key)[0]?.amount) || undefined;
function minutes(e) {
  const duration = values(e,'P2047')[0];
  const factor = {Q11574:1/60, Q7727:1, Q25235:60}[entityId(duration?.unit)];
  return factor && Math.round(Number(duration.amount) * factor);
}
// Keep month/year precision; a Wikidata date like +2002-10-00 isn't an October 1 airing.
function firstDate(e, key) {
  let first;
  for (const {time,precision} of values(e,key)) {
    if (precision < 9 || !/^\+\d{4}-\d{2}-\d{2}T/.test(time)) continue;
    const date = time.slice(1, precision === 9 ? 5 : precision === 10 ? 8 : 11);
    if (!first || date < first) first = date;
  }
  return first;
}
const releaseOf = e => firstDate(e,'P580') || firstDate(e,'P577');
function wikiRating(e) {
  for (const row of statements(e,'P444')) {
    const source = {Q37312:'IMDb', Q2389071:'Kinopoisk', Q105584:'Rotten Tomatoes'}[qualifier(row,'P447')?.id];
    const match = /^(\d+(?:[.,]\d+)?)\/10$/.exec(valueOf(row));
    if (!source || !match) continue;
    const rating = Number(match[1].replace(',','.'));
    if (rating <= 10) return {rating, ratingSource:source};
  }
}
function classify(e) {
  const types = references(e,'P31');
  const origins = references(e,'P495');
  if (references(e,'P136').some(id => blockedGenres.includes(id))) return;
  const chinese = origins.some(id => chineseOrigins.includes(id)) || types.some(id => ['Q136438882','Q136465905'].includes(id));
  for (const kind of ['donghua','anime','manga','manhua','comic','manhwa','novel']) {
    if (kind === 'donghua' && !chinese) continue;
    if (kind === 'comic' && !origins.includes('Q252') && !types.includes('Q11043972')) continue;
    if (kind === 'manhwa' && !origins.includes('Q884') && !formats.manhwa.Manhwa.some(id => types.includes(id))) continue;
    const format = Object.keys(formats[kind]).find(f => formats[kind][f].some(t => types.includes(t)));
    if (format) return {kind, format:kind === 'manhwa' && types.includes('Q7978994') ? 'Webtoon' : format};
  }
}
function wikiItem(e, locale, names, episode) {
  const category = classify(e);
  const title = label(e,locale);
  if (!category || !title || !isEntity(e.id)) return;
  const {format} = category;
  const date = releaseOf(e), end = firstDate(e,'P582'), now = today();
  const month = Number(date?.slice(5,7));
  const year = Number(date?.slice(0,4)) || undefined;
  const upcoming = date && date > now.slice(0,date.length);
  const finished = end && (end < now.slice(0,end.length) || end === now);
  const status = upcoming ? 'upcoming' : finished || (format === 'Movie' && date && date <= now) ? 'completed' :
    episode || (end > now && date) ? 'ongoing' : undefined;
  const ids = {wikidata:e.id};
  for (const [prop, key] of Object.entries(idsByProperty)) {
    const id = values(e,prop)[0];
    if (id) ids[key] = id;
  }
  const getName = id => label(names[id],locale);
  const list = prop => unique(references(e,prop).map(getName));
  const langs = unique([...references(e,'P364'),...references(e,'P407')].map(id => languages[id]));
  const originCodes = unique(references(e,'P495').map(id => countries[id]));
  const parts = values(e,'P2635');
  const chapterCount = parts.find(p => ['Q1980247','Q53460949'].includes(entityId(p.unit)));
  const voiceActors = statements(e,'P725').flatMap(s => {
    const actor = getName(valueOf(s).id);
    return actor ? (s.qualifiers?.P453 ?? []).map(q => ({actor,character:getName(q.datavalue?.value?.id)})).filter(r => r.character) : [];
  });
  const themes = statements(e,'P942').flatMap(s => {
    const theme = getName(valueOf(s).id);
    const role = {Q55418044:'OP',Q3828241:'ED'}[qualifier(s,'P3831')?.id];
    return !theme ? [] : [role ? `${role}${qualifier(s,'P1545') ?? ''} · ${theme}` : theme];
  });
  return {...metadataOnly, ...category, id:`wikianime:${e.id}`, provider:'wikianime', url:wikiUrl(e.id), license:wikiLicense,
    title, originalTitle:values(e,'P1476')[0]?.text || e.labels?.[langs[0]]?.value,
    aliases:unique([...Object.values(e.labels ?? {}).map(x => x.value), ...Object.values(e.aliases ?? {}).flat().map(x => x.value),
      ...values(e,'P1476').map(x => x.text)]).filter(t => t !== title),
    synopsis:description(e,locale), externalIds:ids, country:originCodes[0], countries:originCodes, language:langs[0], languages:langs,
    updatedAt:e.modified, ...wikiRating(e), ageRating:list('P1657')[0] || list('P1981')[0] || list('P2684')[0],
    year, season:month ? seasons[Math.floor((month-1)/3)] : undefined, status, releaseDate:date?.length === 10 ? date : undefined,
    endDate:end, duration:minutes(e), episodeCount:numberOf(e,'P1113'), seasonCount:numberOf(e,'P2437'),
    chapterCount:chapterCount ? Number(chapterCount.amount) : undefined,
    genres:unique(references(e,'P136').map(id => genreNames.get(id) || label(names[id],'en'))),
    studios:list('P272'), authors:list('P50'), artists:list('P110'), directors:list('P57'), cast:list('P725'),
    characters:unique([...list('P674'), ...voiceActors.map(v => v.character)]), voiceActors, themes, demographic:list('P2360')[0],
    nextEpisode:episode?.release >= now ? episode : undefined,
    previousEpisode:episode?.release < now ? episode : undefined};
}
async function creditLabels(ctx, rows, detail = false, people = {}) {
  const keys = Object.entries(credits).filter(([key]) => ctx.filters?.[key]).map(([,prop]) => prop);
  keys.push('P272','P50','P110','P2360');
  if (detail) keys.push('P942','P57','P1657','P1981','P2684','P674','P725');
  const ids = Object.values(people).flat();
  if (people.character) for (const e of rows) {
    for (const s of statements(e,'P725')) {
      if (s.qualifiers?.P453?.some(q => people.character.includes(q.datavalue?.value?.id))) ids.push(valueOf(s).id);
    }
  }
  for (const key of unique(keys)) for (const e of rows) ids.push(...references(e,key).slice(0, detail ? 10 : 3));
  if (detail) for (const s of statements(rows[0],'P725').slice(0,10)) ids.push(qualifier(s,'P453')?.id);
  for (const e of rows) ids.push(...references(e,'P136').filter(id => !genreNames.has(id)));
  return entities(ctx,unique(ids).filter(isEntity).slice(0,50),'labels');
}
const clause = (prop, ids) => `haswbstatement:${ids.map(id => `${prop}=${id}`).join('|')}`;
function selectedTypes(kind, format) {
  if (!format && kind === 'all') return allTypes;
  const kinds = kind === 'all' ? wikiKinds : [kind];
  const ids = unique(kinds.flatMap(k => Object.entries(formats[k] ?? {}).filter(([f]) => !format || f.toLowerCase() === format.toLowerCase()).flatMap(([,ids]) => ids)));
  return kind === 'all' ? ids.filter(id => !regionalTypes.has(id)) : ids;
}
async function creditIds(ctx) {
  const people = {};
  for (const key of Object.keys(credits)) {
    if (!ctx.filters[key]) continue;
    const result = await wikiApi(ctx,{action:'wbsearchentities',language:'en',search:ctx.filters[key],limit:6});
    if (!Array.isArray(result.search)) throw invalidMetadata();
    people[key] = result.search.map(v => v.id).filter(isEntity);
    if (!people[key].length) return;
  }
  return people;
}
async function searchIds(ctx, types, status, people) {
  const {filters:f, query, kind, sort, page} = ctx;
  const offset = (page-1)*wikiSize;
  if (offset >= 10000) return {ids:[], more:false};
  const terms = [query.replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ').trim(), clause('P31',types), `-${clause('P136',blockedGenres)}`];
  if (kind === 'donghua') terms.push(clause('P495',chineseOrigins));
  if (kind === 'comic') terms.push(clause('P495',['Q252']));
  if (status === 'completed' && f.format?.toLowerCase() !== 'movie') terms.push('haswbstatement:P582');
  if (sort === 'top') terms.push('haswbstatement:P444');
  for (const genre of genresOf(f)) {
    const name = Object.keys(genreIds).find(n => n.toLowerCase() === genre.toLowerCase());
    if (name) terms.push(clause('P136',genreIds[name]));
  }
  for (const [key,ids] of Object.entries(people)) terms.push(clause(credits[key],ids));
  const countryIds = Object.keys(countries).filter(id => countries[id] === f.country?.toUpperCase());
  if (countryIds.length) terms.push(clause('P495',countryIds));
  const languageIds = Object.keys(languages).filter(id => languages[id] === f.language?.toLowerCase());
  if (languageIds.length) terms.push(`haswbstatement:${languageIds.flatMap(id => [`P364=${id}`,`P407=${id}`]).join('|')}`);
  const srsort = query ? 'relevance' : sort === 'added' ? 'create_timestamp_desc' :
    ['trending','weekly','updated'].includes(sort) ? 'last_edit_desc' : 'incoming_links_desc';
  const result = await wikiApi(ctx,{action:'query',list:'search',srnamespace:0,srsearch:terms.filter(Boolean).join(' '),
    srprop:'',srlimit:wikiSize,sroffset:offset,srsort});
  if (!Array.isArray(result?.query?.search)) throw invalidMetadata();
  return {ids:result.query.search.map(row => row.title).filter(isEntity),more:!!result.continue};
}
function dateWindow(filters, sort) {
  const now = new Date();
  const season = filters.season?.toLowerCase();
  const index = season === 'autumn' ? 3 : seasons.findIndex(s => s.toLowerCase() === season);
  const quarter = index >= 0 ? index : sort === 'seasonal' ? Math.floor(now.getUTCMonth()/3) : -1;
  if (!filters.year && quarter < 0) return;
  const year = filters.year || now.getUTCFullYear(), month = Math.max(0,quarter*3);
  return {year, season:seasons[quarter], from:day(new Date(Date.UTC(year,month,1))), until:day(new Date(Date.UTC(year,quarter < 0 ? 12 : month+3,1)))};
}
const instant = date => `"${date}T00:00:00Z"^^xsd:dateTime`;
const wdValues = ids => ids.map(id => `wd:${id}`).join(' ');
async function structuredIds(ctx, types, window, status, people) {
  const {kind, sort, page} = ctx;
  const tail = `LIMIT ${wikiSize+1} OFFSET ${(page-1)*wikiSize}`;
  const origins = kind === 'donghua' ? chineseOrigins : kind === 'comic' ? ['Q252'] : [];
  let scope = `VALUES ?type { ${wdValues(types)} } ?item wdt:P31 ?type . ` +
    (origins.length ? `VALUES ?origin { ${wdValues(origins)} } ?item wdt:P495 ?origin .` : '');
  for (const [key,ids] of Object.entries(people)) {
    scope += ` VALUES ?${key} { ${wdValues(ids)} } `;
    scope += key === 'character' ? '{ ?item wdt:P674 ?character . } UNION { ?item p:P725/pq:P453 ?character . }' :
      `?item wdt:${credits[key]} ?${key} .`;
  }
  let rows;
  if (sort === 'schedule' || status === 'ongoing') {
    const from = today(sort === 'schedule' ? 0 : -7);
    const until = today(7);
    rows = await sparql(ctx,`SELECT DISTINCT ?item ?number ?release WHERE {
      ?episode wdt:P577 ?release ; p:P179 ?stmt ; wdt:P31 ?epType . FILTER(?epType IN (wd:Q102364578,wd:Q21191270))
      ?stmt ps:P179 ?item ; pq:P1545 ?number . ${scope}
      FILTER(?release >= ${instant(from)} && ?release < ${instant(until)})
      FILTER NOT EXISTS { ?item wdt:P582 ?end . FILTER(?end < NOW()) }
    } ORDER BY ?release ?item ${tail}`);
  } else {
    const limits = [];
    if (window) limits.push(`MIN(?date) >= ${instant(window.from)}`,`MIN(?date) < ${instant(window.until)}`);
    if (status === 'upcoming' || sort === 'latest') limits.push(`MIN(?date) ${status === 'upcoming' ? '>' : '<='} NOW()`);
    rows = await sparql(ctx,limits.length ? `SELECT ?item (MIN(?date) AS ?start) WHERE { ${scope}
      { ?item wdt:P580 ?date } UNION { ?item wdt:P577 ?date . FILTER NOT EXISTS { ?item wdt:P580 ?first } }
    } GROUP BY ?item HAVING(${limits.join(' && ')}) ORDER BY ${status === 'upcoming' ? 'ASC' : 'DESC'}(?start) ?item ${tail}` :
      `SELECT DISTINCT ?item WHERE { ${scope} } ORDER BY ?item ${tail}`);
  }
  const episodes = new Map();
  const ids = [];
  for (const row of rows.slice(0,wikiSize)) {
    const id = entityId(row.item?.value);
    if (!isEntity(id)) continue;
    ids.push(id);
    const release = row.release?.value?.slice(0,10);
    if (release && (!episodes.has(id) || episodes.get(id).release < today())) {
      episodes.set(id,{number:Number(row.number.value), release, dateOnly:true});
    }
  }
  return {ids:unique(ids), episodes, more:rows.length > wikiSize};
}

// WDQS has independent availability and quotas from the Action API. A failed
// enrichment must not make an otherwise valid detail page disappear.
async function optionalSchedule(request) {
  try {
    return await request;
  } catch (error) {
    if (['deadline-exceeded','resource-exhausted','unavailable'].includes(error.code)) return undefined;
    throw error;
  }
}

async function seasonList(ctx, e) {
  if (!numberOf(e,'P2437')) return [];
  const rows = await sparql(ctx,`SELECT DISTINCT ?season ?number ?count WHERE {
    ?season p:P179 ?statement ; wdt:P31 ?type . ?statement ps:P179 wd:${ctx.id} ; pq:P1545 ?number .
    FILTER(?type IN (wd:Q3464665,wd:Q100269041)) OPTIONAL { ?season wdt:P1113 ?count }
  } ORDER BY xsd:integer(?number) LIMIT 60`);
  return rows.map(r => ({number:Number(r.number.value),episodeCount:Number(r.count?.value) || undefined,
    url:wikiUrl(entityId(r.season.value))})).filter(s => Number.isInteger(s.number));
}

async function nextAiring(ctx, e) {
  if (!['TV','ONA'].includes(classify(e)?.format) || firstDate(e,'P582') < today()) return;
  const rows = await sparql(ctx,`SELECT DISTINCT ?item ?number ?release WHERE {
    ?stmt ps:P179 wd:${ctx.id} ; pq:P1545 ?number . ?item p:P179 ?stmt ; wdt:P577 ?release ; wdt:P31 ?epType .
    FILTER(?epType IN (wd:Q102364578,wd:Q21191270))
    FILTER(?release >= ${instant(today(-7))} && ?release < ${instant(today(31))})
  } ORDER BY ?release LIMIT 10`);
  const releases = rows.filter(r => Number.isFinite(Number(r.number?.value)) && isEntity(entityId(r.item?.value)))
    .map(r => {
      const id = entityId(r.item.value);
      return {...metadataOnly,id,number:Number(r.number.value),release:r.release.value.slice(0,10),dateOnly:true,
        provider:'wikianime',url:wikiUrl(id),license:wikiLicense};
    });
  const now = today();
  return {next:releases.find(r=>r.release>=now),previous:releases.findLast(r=>r.release<now)};
}

const wiki = {
  id:'wikianime', name:'Wikidata', kinds:wikiKinds, priority:35, minIntervalMs:650, minTtlMinutes:15, ttlMs:1800000,
  hosts:['www.wikidata.org','query.wikidata.org'], mediaHosts:[], license:wikiLicense, site:wikiSite,
  async health(ctx) { return !!(await entities(ctx,['Q63952888'],'labels')).Q63952888?.labels?.en?.value; },
  async search(ctx) {
    const {kind, sort, filters, query} = ctx;
    const ranked = sort === 'weekly' || sort === 'trending';
    if (filters.sub || filters.playable || sort === 'playing' || sort === 'chapters' ||
        (ranked && comicKinds.has(kind))) return empty();
    const status = filters.status || (['ongoing','completed','upcoming'].includes(sort) ? sort : '');
    const weekly = sort === 'schedule' || status === 'ongoing';
    if (weekly && !['anime','donghua','all'].includes(kind)) return empty();
    const types = selectedTypes(weekly && kind === 'all' ? 'anime' : kind,filters.format);
    if (!types.length) return empty();
    const window = dateWindow(filters,sort);
    const people = await creditIds(ctx);
    if (!people) return empty();
    const structured = weekly || people.character || (!query && (status === 'upcoming' || sort === 'latest' || window));
    const {ids,episodes,more} = structured ? await structuredIds(ctx,types,window,status,people) : await searchIds(ctx,types,status,people);
    if (!ids.length) return {items:[],more};
    const data = await entities(ctx,ids);
    const rows = ids.map(id => data[id]).filter(e => e?.claims);
    const names = await creditLabels(ctx,rows,false,people);
    const items = rows.map(e => wikiItem(e,ctx.locale,names,episodes?.get(e.id))).filter(item => item &&
      (kind === 'all' || item.kind === kind) && (!ranked || !comicKinds.has(item.kind)) && (!status || status === item.status) &&
      (!window || (item.year === window.year && (!window.season || item.season === window.season))));
    return {items,more};
  },
  async detail(ctx) {
    if (!isEntity(ctx.id)) throw unavailable();
    const e = (await entities(ctx,[ctx.id]))[ctx.id];
    if (!e || !classify(e)) throw unavailable();
    const links = new Map();
    for (const [key,relation] of Object.entries(relations)) for (const id of references(e,key)) {
      if (id !== e.id && !links.has(id) && links.size < 8) links.set(id,relation);
    }
    const [names,other,episode,seasonRows] = await Promise.all([
      creditLabels(ctx,[e],true), entities(ctx,[...links.keys()]),
      optionalSchedule(nextAiring(ctx,e)), optionalSchedule(seasonList(ctx,e)),
    ]);
    const item = wikiItem(e,ctx.locale,names,episode?.next ?? episode?.previous);
    if (!item) throw unavailable();
    if (episode?.previous) item.previousEpisode = episode.previous;
    item.seasons = seasonRows ?? [];
    item.related = [...links].flatMap(([id,relation]) => {
      const related = other[id] && wikiItem(other[id],ctx.locale,names);
      return related ? [{...related,relation}] : [];
    });
    return item;
  },
  async units(ctx) {
    const {id,page,season,locale} = ctx;
    if (!isEntity(id) || season !== undefined && !Number.isInteger(season)) throw unavailable();
    const seasonMatch = `?item wdt:P4908 ?season . ?season p:P179 ?s . ?s ps:P179 wd:${id} ; pq:P1545 ?seasonNumber .`;
    const rows = await sparql(ctx,`SELECT DISTINCT ?item ?number ?seasonNumber WHERE {
      { ?item p:P179 ?stmt . ?stmt ps:P179 wd:${id} ; pq:P1545 ?number . }
      UNION { ?item p:P361 ?stmt . ?stmt ps:P361 wd:${id} ; pq:P1545 ?number . }
      ?item wdt:P31 ?type . FILTER(?type IN (wd:Q21191270,wd:Q102364578,wd:Q53460949,wd:Q1980247))
      ${season === undefined ? `OPTIONAL { ${seasonMatch} }` : `${seasonMatch} FILTER(?seasonNumber = "${season}")`}
    } ORDER BY xsd:integer(?number) ?item LIMIT 21 OFFSET ${(page-1)*20}`);
    const results = rows.slice(0,20).map(r => ({id:entityId(r.item?.value),number:Number(r.number?.value),season:Number(r.seasonNumber?.value) || undefined}))
      .filter(r => isEntity(r.id) && Number.isFinite(r.number));
    const data = await entities(ctx,unique(results.map(r => r.id)),'labels|descriptions|claims');
    const items = results.flatMap(r => {
      const unit = data[r.id];
      if (!unit?.claims) return [];
      const date = releaseOf(unit);
      return [{...metadataOnly, ...r, title:label(unit,locale), synopsis:description(unit,locale), duration:minutes(unit),
        release:date?.length === 10 ? date : undefined, url:wikiUrl(r.id), provider:'wikianime', license:wikiLicense}];
    });
    return {items,more:rows.length > 20};
  },
};

// API AUP: linked attribution, no bulk mirroring or member data. Release reports are
// chapter metadata, not authorization to redistribute pages or direct users to groups.
const muApi = 'https://api.mangaupdates.com/v1';
const muSite = 'https://www.mangaupdates.com';
const muLicense = 'MangaUpdates · API Acceptable Use Policy';
const muTypes = {manga:'Manga',manhwa:'Manhwa',manhua:'Manhua',comic:'Indonesian',novel:'Novel'};
const muKinds = new Map(Object.entries(muTypes).map(([kind, type]) => [type, kind]));
const muCountries = {manga:'JP', manhwa:'KR', manhua:'CN', comic:'ID'};
const muLanguages = {JP:'ja', KR:'ko', CN:'zh', ID:'id'};
// MangaUpdates publishes its release calendar in Pacific time, not the server's zone.
const muCalendar = new Intl.DateTimeFormat('sv-SE', {timeZone:'America/Los_Angeles'});
const compareChapters = new Intl.Collator('en', {numeric:true});
const excluded = ['Adult','Hentai','Smut','Ecchi'];
const muOrder = {top:'rating',name:'title',latest:'year',added:'date_added',trending:'week_pos',weekly:'week_pos',
  updated:'week_pos',chapters:'week_pos',completed:'list_complete'};
const muId = id => /^[1-9]\d{0,15}$/.test(id) && Number.isSafeInteger(Number(id));
function muLink(url, id) {
  return typeof url === 'string' && url.startsWith(`${muSite}/series/${Number(id).toString(36).padStart(7,'0')}/`) ? url : undefined;
}
async function muSearch(ctx, path, body) {
  const result = await ctx.json(`${muApi}/${path}/search`,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify(body)});
  if (!Array.isArray(result?.results) || !Number.isInteger(result.total_hits) || !result.per_page) throw invalidMetadata();
  return {rows:result.results, more:result.page*result.per_page < result.total_hits};
}
function chapterNumber(value) {
  const chapter = typeof value === 'string' ? value.trim() : '';
  return /^\d+(?:\.\d+)?$/.test(chapter) ? Number(chapter) : undefined;
}
function compareReports(left, right) {
  if (left.latestChapterDate !== right.latestChapterDate) return left.latestChapterDate.localeCompare(right.latestChapterDate);
  const a = left.latestChapter, b = right.latestChapter;
  return typeof a === 'number' && typeof b === 'number' ? a - b : compareChapters.compare(a, b);
}
// The daily feed omits the medium, genre and maturity fields. Match only releases
// whose series also occurs in this request's typed, age-filtered discovery page.
async function recentChapters(ctx) {
  const result = await ctx.json(`${muApi}/releases/days?page=1&include_metadata=true`);
  if (!Array.isArray(result?.results)) throw invalidMetadata();
  const latest = new Map();
  const sourceDay = muCalendar.format(Date.now());
  for (const {record,metadata} of result.results) {
    const id = metadata?.series?.series_id;
    // Preserve partial chapters and ranges as report labels; never turn them into readable units.
    const label = typeof record?.chapter === 'string' ? record.chapter.trim() : '';
    const date = record?.release_date;
    if (!muId(id) || !/^\d{1,7}(?:\.\d{1,4})?[a-z]?(?:-\d{1,7}(?:\.\d{1,4})?[a-z]?)?(?: \(end\))?$/i.test(label) ||
        !/^\d{4}-\d{2}-\d{2}$/.test(date) || (ctx.sort === 'trending' && date !== sourceDay)) continue;
    const report = {latestChapter:chapterNumber(label) ?? label,latestChapterDate:date};
    const old = latest.get(id);
    if (!old || compareReports(report, old) > 0) latest.set(id, report);
  }
  return latest;
}
function muItem(record, hit, options = {}) {
  const id = record?.series_id;
  const kind = muKinds.get(record?.type);
  const url = muLink(record?.url,id);
  if (!muId(id) || !Object.hasOwn(muTypes,kind) || !record.title || !url) return;
  const genres = (record.genres ?? []).map(g => g.genre);
  if (genres.some(g => excluded.includes(g))) return;
  const statusText = record.status || '';
  // Season breakdowns can contain both complete and ongoing, even for the same work.
  const publication = statusText.split('\n', 1)[0];
  const status = /\bcancell?ed\b/i.test(publication) ? 'cancelled' : /\bhiatus\b/i.test(publication) ? 'hiatus' :
    /\bongoing\b/i.test(publication) ? 'ongoing' : /\bcomplete(?:d)?\b/i.test(publication) ||
      record.completed === true || options.completed ? 'completed' : undefined;
  const categories = (record.categories ?? []).filter(c => c.votes > 0).map(c => c.category);
  const format = unique([options.format, categories.includes('Webtoon/Webcomic') && 'Webtoon',
    categories.includes('Full Color') && 'Full Color', (categories.includes('Oneshot') || /^one[- ]?shot\b/i.test(statusText)) && 'One-shot',record.type]).join(' · ');
  const byRole = role => unique((record.authors ?? []).filter(c => c.type === role).map(c => c.name));
  const country = muCountries[kind];
  const image = record.image?.url?.original;
  const reported = Number(publication.match(/\b(\d+)\s+chapters?\b/i)?.[1]);
  const weeklyRank = record.rank?.position?.week;
  const latest = Number(record.latest_chapter);
  const aliases = unique([hit,...(record.associated ?? []).map(a => a.title)]).filter(t => t !== record.title);
  return {...metadataOnly, id:`mangaupdates:${id}`, kind, provider:'mangaupdates', license:muLicense, url,
    externalIds:{mangaupdates:Number(id).toString(36).padStart(7,'0')}, title:record.title, aliases,
    synopsis:record.description?.split(/\n\s*\*{0,2}Official\b/i,1)[0].replace(/\[([^\]]+)\]\([^)]+\)/g,'$1')
      .replace(/https?:\/\/\S+|<[^>]*>|\*\*/g,'').trim(),
    poster:/^https:\/\/cdn\.mangaupdates\.com\/image\/[\w-]+\.(?:png|jpe?g|webp)$/i.test(image) ? image : undefined,
    year:Number(record.year) || undefined, country, countryCode:country, language:muLanguages[country], languageCode:muLanguages[country],
    ...(Number.isInteger(weeklyRank) && weeklyRank > 0 && {weeklyRank}),
    ...(record.bayesian_rating > 0 && record.bayesian_rating <= 10 && {rating:record.bayesian_rating, ratingSource:'MangaUpdates'}),
    ratingVotes:record.rating_votes, genres, format, status, publicationStatus:statusText,
    demographic:genres.find(g => /^(shounen|shoujo|josei|seinen)$/i.test(g)), authors:byRole('Author'), artists:byRole('Artist'),
    chapterCount:reported || (Number.isInteger(latest) && latest > 0 ? latest : undefined), latestChapter:latest || undefined,
    updatedAt:record.last_updated?.as_rfc3339, publications:unique((record.publications ?? []).map(p => p.publication_name)),
    related:(record.related_series ?? []).flatMap(r => {
      const link = muLink(r.related_series_url,r.related_series_id);
      if (!link || !muId(r.related_series_id) || !r.related_series_name) return [];
      return [{...metadataOnly, id:`mangaupdates:${r.related_series_id}`, title:r.related_series_name,
        kind:/\(Novel\)$/i.test(r.related_series_name) ? 'novel' : kind, relation:r.relation_type, url:link, license:muLicense, provider:'mangaupdates'}];
    })};
}
const mangaUpdates = {
  id:'mangaupdates', name:'MangaUpdates', kinds:Object.keys(muTypes), priority:24, minIntervalMs:1000,
  // Only the rotating first page and explicitly followed titles are refreshed. Do not mirror the catalog.
  ttlMs:1800000, minTtlMinutes:15, minIntervalMinutes:60, persist:false, readOnlyPost:true, site:muSite, license:muLicense,
  hosts:['api.mangaupdates.com','www.mangaupdates.com','cdn.mangaupdates.com'], mediaHosts:[],
  async health(ctx) {
    const {rows} = await muSearch(ctx,'series',{type:['Manga'],perpage:5,page:1,orderby:'list_reading',exclude_genre:excluded});
    return rows.some(r => !!muItem(r.record));
  },
  async search(ctx) {
    const {kind,sort,query,filters:f,page} = ctx;
    if (f.sub || f.season || f.collection || f.playable || Object.keys(credits).some(k => f[k]) || ['ongoing','upcoming','seasonal','schedule','playing'].includes(sort)
        || (f.status && f.status !== 'completed') || (kind !== 'all' && !Object.hasOwn(muTypes,kind))) return empty();
    const format = ['Webtoon','Full Color','One-shot'].find(k => k.toLowerCase() === f.format?.toLowerCase());
    const completed = sort === 'completed' || f.status === 'completed';
    const ranked = sort === 'weekly' || sort === 'trending';
    const chapters = sort === 'chapters' || sort === 'trending' || (sort === 'updated' && comicKinds.has(kind));
    const types = kind === 'all' ? Object.keys(muTypes) : [kind];
    const selected = types.filter(k => (!f.country || f.country.length !== 2 || muCountries[k] === f.country.toUpperCase()) &&
      (!f.language || f.language.length !== 2 || muLanguages[muCountries[k]] === f.language.toLowerCase()));
    if (!selected.length) return empty();
    const filters = [completed && 'completed',format === 'One-shot' && 'oneshots',chapters && 'some_releases'].filter(Boolean);
    const category = {'Webtoon':'Webtoon/Webcomic', 'Full Color':'Full Color', 'One-shot':'Oneshot'}[format];
    const genre = genresOf(f);
    const search = muSearch(ctx,'series',{
      type:selected.map(k => muTypes[k]), search:query || undefined, page, perpage:chapters ? 100 : 25,
      orderby:query && !ranked ? 'score' : muOrder[sort] || 'list_reading', include_rank_metadata:ranked,
      exclude_genre:excluded, year:f.year ? String(f.year) : undefined,
      genre:genre.length ? genre : undefined, category:category ? [category] : undefined, filters:filters.length ? filters : undefined,
    });
    const [{rows,more},recent] = await Promise.all([search,chapters ? recentChapters(ctx) : undefined]);
    const items = [];
    for (const r of rows) {
      const release = recent?.get(r.record?.series_id);
      if (chapters && !release) continue;
      const item = muItem(r.record,r.hit_title,{format,completed});
      if (!item || !selected.includes(item.kind) || (ranked && !item.weeklyRank)) continue;
      if (release) Object.assign(item,release);
      items.push(item);
    }
    // Trending today = today's release reports in weekly popularity order. There is no daily views API.
    if (ranked) items.sort((a,b) => a.weeklyRank - b.weeklyRank);
    else if (chapters) items.sort((a,b) => b.latestChapterDate.localeCompare(a.latestChapterDate));
    else if (sort === 'updated') items.sort((a,b) => (Date.parse(b.updatedAt)||0) - (Date.parse(a.updatedAt)||0));
    return {items,more};
  },
  async detail(ctx) {
    if (!muId(ctx.id)) throw unavailable();
    const record = await ctx.json(`${muApi}/series/${ctx.id}`);
    if (String(record?.series_id) !== ctx.id) throw invalidMetadata();
    const item = muItem(record);
    if (!item) throw unavailable();
    if (ctx.refresh) {
      // The published volume/chapter total and last_updated are not release notifications.
      const {items} = await this.units({...ctx, page:1});
      const latest = items.find(unit => unit.release);
      if (latest) {
        item.latestChapter = latest.number;
        item.latestChapterDate = latest.release;
      }
    }
    return item;
  },
  async units(ctx) {
    if (!muId(ctx.id)) throw unavailable();
    const {rows,more} = await muSearch(ctx,'releases',{search:ctx.id,search_type:'series',page:ctx.page,perpage:40,
      orderby:'date',asc:'desc',include_metadata:true});
    const chapters = new Map();
    for (const {record,metadata} of rows) {
      const series = metadata?.series;
      const url = muLink(series?.url,ctx.id);
      const number = chapterNumber(record?.chapter);
      if (String(series?.series_id) !== ctx.id || !url || !Number.isFinite(number) ||
          !/^\d{4}-\d{2}-\d{2}$/.test(record?.release_date)) continue;
      const id = `chapter-${number}`;
      if (chapters.has(id)) continue;
      chapters.set(id,{...metadataOnly,id,number,title:String(number),release:record.release_date,url,provider:'mangaupdates',license:muLicense});
    }
    const items = [...chapters.values()].sort((a,b) => b.release.localeCompare(a.release) || b.number - a.number);
    return {items,more};
  },
};

module.exports = [wiki, mangaUpdates];
