'use strict';

const {filterItems} = require('../../core/catalog.cjs');
const {failure} = require('../../core/request.cjs');
const {countryCode, empty, languages, unique} = require('../cinema/common.cjs');

const site = 'https://www.letsreadasia.org';
const language = '6260074016145408';
const license = 'CC BY 4.0 https://creativecommons.org/licenses/by/4.0/';
const bucket = 'https://storage.googleapis.com/lets-read-asia/';
// Reviewed master → Indonesian edition. A replacement translation requires a new review.
// The search feed only lists the translation license, which can differ from the original.
const editions = new Map([
  ['8652488e-c9b3-4df1-95d9-0c45058324de', 'f76fb90d-5e15-4880-b933-01f93cfabb7f'],
  ['0812a9c7-52d9-4170-bc96-61fb113d0592', 'bb36daf2-262b-48e9-82a1-3b747b197255'],
  ['6ca8890c-4716-4345-8936-4a012f80f100', '52c87e67-66bd-4265-abf4-c80a39552e5c'],
  ['2dae7d26-9113-4a7d-a9e2-7101755eec57', 'd6577d53-cebb-4809-911e-8df8a1ae6a2a'],
  ['bc3634c4-cea0-4378-9a09-f1ddd39338e0', '417ce9d1-4869-4005-af1d-1ec4f1bf6581'],
  ['542088a0-1a16-4942-89bb-4907a28cb21a', '534c9194-a558-4faa-9dcf-1a0c53e02b99'],
  ['e98064e0-9718-4012-8aa7-06d22ecb5f52', 'aa9abea9-5de7-4bbe-a195-260d31dc2a9a'],
]);
const extraCountries = new Map([['Cambodia', 'KH'], ["Lao People's Democratic Republic", 'LA']]);
const names = rows => unique(rows.map(name => typeof name === 'string' && name.trim()));
const entities = {amp: '&', quot: '"', apos: "'", lt: '<', gt: '>', nbsp: ' ', '#39': "'"};
function plain(value) {
  return typeof value === 'string' ? value.replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]*>/g, '')
    .replace(/&(amp|quot|apos|lt|gt|nbsp|#39);/g, (_, key) => entities[key]).trim() : '';
}
function requireData(ok) {
  if (!ok) throw failure('failed-precondition', 'invalid_illustrated_edition');
}
function asset(url, master) {
  // Older covers are described with HTTP, but the publisher's bucket supports TLS.
  const secure = typeof url === 'string' ? url.replace(/^http:/, 'https:') : '';
  requireData(secure.startsWith(bucket));
  const path = secure.slice(bucket.length);
  requireData(/^assets\/images\/[a-f0-9-]{36}\.(?:png|jpe?g)$/.test(path) ||
    (path.startsWith(`${master}/`) && /^(?:Images\/)?[\w-]+\.(?:png|jpe?g)$/.test(path.slice(master.length + 1))));
  return secure;
}

async function edition(ctx, master, resolving = false) {
  const translation = editions.get(master);
  if (!translation) throw failure('not-found', 'unknown_comic');
  const data = await ctx.json(`https://letsreadasia.org/api/v5/book/preview/language/${language}/book/${master}`);
  const original = data?.masterBookMetaData;
  if (data?.masterBookId !== master || data.id !== translation || data.status !== 'SUCCESS' ||
      data.languageId !== language || data.language?.languageISOCode !== 'ind' ||
      data.license !== 'CC-BY-4.0' || original?.license !== 'CC-BY-4.0') {
    throw failure('permission-denied', 'unverified_comic_license');
  }
  const title = plain(data.name);
  const roles = role => names([data, original].flatMap(row =>
    (row.collaboratorsByRole?.[role] ?? []).map(person => person.name)));
  const authors = roles('AUTHOR');
  const artists = roles('ILLUSTRATOR');
  const contributors = names(data.contributingUsers ?? []);
  const credits = unique([...authors, ...artists, ...roles('PUBLISHER'), ...roles('EDITOR'), ...roles('DESIGNER'),
    ...roles('ORGANIZATION'), ...roles('CONTRIBUTOR'), ...contributors]);
  const url = `${site}/book/${master}?bookLang=${language}`;
  const adapted = ctx.locale === 'id' ? 'Tata letak disesuaikan' : 'Layout adapted';
  const attribution = `${title} · ${credits.join(', ')} · Let’s Read – The Asia Foundation · ${url} · ${license} · ${adapted}`;
  requireData(title && authors.length && artists.length && contributors.length && attribution.length <= 8192 &&
    Array.isArray(data.pages) && data.pages.length === data.totalPages && data.totalPages > 0 && data.totalPages < 3000);
  const poster = asset(data.coverImageUrl, master);
  const pages = resolving ? [poster] : null;
  const pageCaptions = resolving ? [''] : null;
  const seen = new Set();
  for (const page of data.pages) {
    const number = page?.pageNum;
    requireData(page?.bookId === translation && page.deleted === false && Number.isInteger(number) &&
      number > 0 && number <= data.totalPages && !seen.has(number) && typeof page.extractedLongContentValue === 'string');
    seen.add(number);
    const image = asset(page.imageUrl, master);
    const caption = plain(page.extractedLongContentValue);
    requireData(caption.length <= 2000);
    if (resolving) {
      pages[number] = image;
      pageCaptions[number] = caption;
    }
  }
  const country = data.countryOfOrigin;
  const unit = {id: '1', number: 1, title, language: 'id', provider: 'letsread', url, thumbnail: poster,
    license: attribution, pageCount: data.totalPages + 1, resolvable: true, downloadable: true};
  if (resolving) return {...unit, pages, pageCaptions};
  return {id: `letsread:${master}`, provider: 'letsread', externalIds: {letsread: master}, kind: 'comic',
    title, originalTitle: plain(original.title), synopsis: plain(data.description), url, poster,
    country, countryCode: extraCountries.get(country) || countryCode(country), languageCode: 'id', language: languages.id[1],
    authors, artists, genres: names(data.tags.map(tag => tag.name)), format: 'Picture book', status: 'completed',
    playable: true, license: attribution, chapterCount: 1, ...(ctx.action !== 'search' && {units: [unit]})};
}

module.exports = {
  id: 'letsread', name: 'Let’s Read', site, license, priority: 18, kinds: ['comic'],
  hosts: ['letsreadasia.org'], mediaHosts: ['storage.googleapis.com'],
  minIntervalMs: 600, minIntervalMinutes: 720, minTtlMinutes: 60, ttlMs: 21600000,
  async health(ctx) {
    const item = await edition(ctx, editions.keys().next().value);
    return item.playable && item.units[0].pageCount > 1;
  },
  async search(ctx) {
    if (ctx.page > 1 || ['weekly', 'trending', 'ongoing', 'upcoming', 'schedule', 'playing', 'chapters'].includes(ctx.sort) ||
        ctx.filters.collection || countryCode(ctx.filters.country) === 'ID') return empty();
    const results = await Promise.allSettled(Array.from(editions.keys(), master => edition(ctx, master)));
    const books = results.filter(r => r.status === 'fulfilled').map(r => r.value);
    if (!books.length) throw results[0].reason;
    return {items: filterItems(books, ctx), more: false};
  },
  detail: ctx => edition(ctx, ctx.id),
  async units(ctx) {
    if (ctx.page > 1) return empty();
    return {items: (await edition(ctx, ctx.id)).units, more: false};
  },
  async resolve(ctx) {
    if (ctx.unitId !== '1') throw failure('not-found', 'unknown_chapter');
    return edition(ctx, ctx.id, true);
  },
};
