'use strict';

const {filterItems} = require('../core/catalog.cjs');
const {failure} = require('../core/request.cjs');
const {wiki, publicDomain, origin, thumbnail: wikiThumbnail, regions, languages} = require('./cinema/common.cjs');
const translated = require('./comics/indonesian.cjs');

const pepper = 'https://www.peppercarrot.com';
const commons = 'https://commons.wikimedia.org';
const revoy = 'David Revoy';
const hokusai = 'Katsushika Hokusai';
const lee = 'Lee Do-yeong';
const cc = 'https://creativecommons.org/licenses';
const commonsCredit = 'Public domain · Wikimedia Commons';
const episodeIndex = `${pepper}/0_sources/episodes.json`;
const strip = 'miniFantasyTheater';
const rempah = 163274651;
const comics = [
  {key: 'peppercarrot', title: 'Pepper&Carrot', aliases: ['Pepper and Carrot', 'Pepper Carrot'],
    license: `Pepper&Carrot © ${revoy} · CC BY 4.0 ${cc}/by/4.0/`, year: 2014},
  {key: strip, title: 'MiniFantasyTheater', aliases: ['Mini Fantasy Theater'],
    license: `MiniFantasyTheater © ${revoy} · CC BY-SA 4.0 ${cc}/by-sa/4.0/`, year: 2024},
].map(book => ({...book, id: `peppercarrot:${book.key}`, provider: 'peppercarrot',
  originalTitle: book.title, kind: 'comic', countryCode: 'FR', country: regions.FR[1], status: 'ongoing', format: 'Webcomic',
  genres: ['Fantasy', 'Comedy', 'Full Color'], authors: [revoy], artists: [revoy],
  characters: ['Pepper', 'Carrot'], ageRating: 'All ages', playable: true,
  banner: `${pepper}/core/img/header-${book.key}.jpg`, externalIds: {peppercarrot: book.key},
}));

const entities = {amp: '&', quot: '"', apos: "'", lt: '<', gt: '>', nbsp: ' ', '#39': "'"};
const plain = html => html.replace(/<[^>]*>/g, ' ').replace(/&(amp|quot|apos|lt|gt|nbsp|#39);/g,
  (_, name) => entities[name]).replace(/\s+/g, ' ').trim();

function requireData(ok) {
  if (!ok) throw failure('failed-precondition', 'invalid_comic_metadata');
}

// The artist's API guarantees complete translations, including cover, header and credits.
// https://www.peppercarrot.com/en/documentation/130_API.html
async function editions(ctx) {
  const list = await ctx.json(episodeIndex);
  requireData(Array.isArray(list) && list.length);
  const byName = new Map();
  for (const row of list) {
    requireData(/^ep\d{2,4}_[a-zA-Z0-9-]+$/.test(row?.name) && !byName.has(row.name) &&
      Number.isInteger(row.total_pages) && row.total_pages > 0 && row.total_pages < 3000 &&
      Array.isArray(row.translated_languages));
    byName.set(row.name, row);
  }
  return byName;
}

async function rights(ctx) {
  const about = await ctx.text(`${pepper}/en/about/index.html`);
  return {
    peppercarrot: /Pepper(?:&|&amp;)Carrot webcomics, translations and artworks are licensed under a\s*<strong><a href="https:\/\/creativecommons\.org\/licenses\/by\/4\.0\//.test(about),
    [strip]: /The comic strips "MiniFantasyTheater" are licensed under a\s*<strong><a href="https:\/\/creativecommons\.org\/licenses\/by-sa\/4\.0\//.test(about),
  };
}

function pepperUnit(book, chapter, locale, index) {
  const {name, title, release} = chapter;
  const mini = book.key === strip;
  const episode = mini ? null : index.get(name);
  if (!mini && !episode) return null;
  const language = episode?.translated_languages.includes(locale) ? locale : 'en';
  if (episode && !episode.translated_languages.includes(language)) return null;
  const digits = mini ? name : name.slice(2, name.indexOf('_'));
  const number = Number(digits);
  const url = `${pepper}/${language}/${mini ? strip : 'webcomic'}/${name}.html`;
  const thumbnail = mini ? `${pepper}/core/img/thumb_miniFantasyTheater_ico.jpg` :
    `${pepper}/0_sources/${name}/low-res/${language}_Pepper-and-Carrot_by-David-Revoy_E${digits}.jpg`;
  return {id: String(number), number, title, release, language, url, thumbnail,
    pageCount: mini ? 1 : episode.total_pages + 1, provider: book.provider,
    license: book.license, resolvable: true, downloadable: true};
}

async function pepperBook(ctx, book, allowed) {
  if (!allowed[book.key]) throw failure('permission-denied', 'unverified_comic_license');
  const mini = book.key === strip;
  const locale = !mini && ctx.locale === 'id' ? 'id' : 'en';
  // A missing localized index should not hide translations in the authoritative episode index.
  async function chapterIndex(language) {
    const url = `${pepper}/${language}/webcomics/${book.key}.html`;
    try {
      return {html: await ctx.text(url), url, language};
    } catch (error) {
      if (language !== 'id' || !['not-found', 'unavailable', 'deadline-exceeded'].includes(error.code)) throw error;
      return chapterIndex('en');
    }
  }
  const [{html, url, language}, index] = await Promise.all([chapterIndex(locale), mini ? null : editions(ctx)]);
  const prefix = `${pepper}/${language}/${mini ? strip : 'webcomic'}/`;
  const units = [];
  const available = new Set();
  const captions = /<figcaption>\s*<a href="([^"]+)\.html">([^<]+)<\/a>\s*<br\s*\/?><span class="caption-smaller">[^<]*?(\d{4}-\d{2}-\d{2})\.?<\/span>/g;
  for (const [, href, label, release] of html.matchAll(captions)) {
    if (!href.startsWith(prefix)) continue;
    const name = href.slice(prefix.length);
    if (mini && !/^\d{3,4}$/.test(name)) continue;
    const unit = pepperUnit(book, {name, title: plain(label), release}, locale, index);
    if (!unit) continue;
    units.push(unit);
    const supported = index?.get(name).translated_languages ?? [unit.language];
    for (const code of ['en', 'id']) if (supported.includes(code)) available.add(code);
  }
  units.sort((a, b) => a.number - b.number);
  requireData(units.length && units.every((unit, i) => unit.number > (units[i - 1]?.number ?? 0)));
  const languageCodes = [...available];
  const description = !mini && language === 'id' ? html.match(/<meta name="description" content="([^"]+)"/) :
    html.match(/<span class="text-glow">([^<]+)<\/span>/);
  const languageCode = available.has(locale) ? locale : units[0].language;
  return {...book, url, synopsis: plain(description?.[1] ?? ''), languageCode, language: languages[languageCode][1],
    languageCodes, languages: languageCodes.map(code => languages[code][1]),
    releaseDate: units[0].release, updatedAt: units.at(-1).release,
    latestChapter: units.at(-1).number, latestChapterDate: units.at(-1).release,
    poster: mini ? `${pepper}/data/opengraph_img/webcomics--miniFantasyTheater__html.jpg` : units[0].thumbnail,
    chapterCount: units.length, units};
}

async function pepperPages(ctx, book, unit) {
  const html = await ctx.text(unit.url);
  let credits;
  const pages = [];
  if (book.key === strip) {
    const full = `${pepper}/0_sources/${strip}/low-res/en_${unit.id.padStart(3, '0')}_${strip}.jpg`;
    requireData(html.includes(`href="${cc}/by-sa/4.0/`) && html.includes(`<img src="${full}"`));
    credits = html.match(/<strong>Attribution to:<\/strong>([\s\S]*?)<span class="small-info">/)?.[1];
    pages.push(full);
  } else {
    credits = html.match(/<div class="translacredit [^"]*">([\s\S]*?)<\/div>/)?.[1];
    const prefix = `${unit.thumbnail.slice(0, -4)}P`;
    for (const [, src] of html.matchAll(/<img\s+[^>]*?\bsrc="([^"]+)"/g)) {
      if (!src.startsWith(prefix)) continue;
      const suffix = src.slice(prefix.length);
      requireData(/^\d{2,4}\.(jpg|gif)$/.test(suffix) && parseInt(suffix, 10) === pages.length);
      pages.push(src);
    }
  }
  const attribution = plain(credits ?? '').replace(/Proofreading:\s*$/, '').trim();
  requireData(attribution && pages.length === unit.pageCount);
  return {...unit, pages, license: `${book.license} · ${attribution}`};
}

const translations = new Map(translated.map(book => [book.key, book]));
const localizedImages = new Map(translated.flatMap(book => book.images.map(([id, sha1, path]) =>
  [id, {sha1, path, rights: book.rights}])));

function approvedImage(page, info, image) {
  if (info?.sha1 !== image.sha1 || origin(info.url, 'upload.wikimedia.org').split('?')[0] !==
      `https://upload.wikimedia.org/wikipedia/commons/${image.path}` ||
      info.descriptionurl !== `${commons}/wiki/File:${image.path.split('/').at(-1)}`) return false;
  const tags = info.extmetadata;
  if (!tags || tags.Restrictions?.value) return false;
  switch (image.rights) {
    case 'pd': return publicDomain(info);
    case 'cc-by-sa-3.0':
      return tags.License?.value === image.rights && tags.LicenseShortName?.value === 'CC BY-SA 3.0' &&
        tags.Copyrighted?.value === 'True' && page.templates?.some(t => t.title === 'Template:Cc-by-sa-3.0');
    case 'attribution':
      return !tags.License && tags.LicenseShortName?.value === 'Attribution' &&
        page.templates?.some(t => t.title === 'Template:Attribution');
    default: return false;
  }
}

// Stable Commons file page IDs, in volume order (not upload order). Never accept a client-selected file.
const books = [
  ...translated.map(({images, captions, rights, ...book}) => ({...book, language: 'id', files: images.map(([id]) => id),
    license: book.license ?? [book.author, commonsCredit, 'Teks Indonesia / Indonesian text: Nova'].filter(Boolean).join(' · ')})),
  {key: 'awalnya-karena-rempah', kind: 'comic', title: 'Awalnya karena Rempah',
    author: 'Aji Prasetyo', country: 'ID', language: 'id', year: 2020, format: 'One-shot',
    genres: ['Historical', 'Educational', 'Full Color'], files: [rempah],
    synopsis: 'A conversation at a food stall follows the spice trade through Indonesian history, from sailors and kingdoms to colonial rule.',
    synopsisId: 'Obrolan di warung menelusuri jejak perdagangan rempah dalam sejarah Nusantara, dari pelayaran dan kerajaan hingga penjajahan.'},
  {key: 'hokusai', kind: 'manga', title: 'Hokusai Manga', originalTitle: '北斎漫画', year: 1814,
    aliases: ['The Sketchbooks of Hokusai', '北齋漫畫'], author: hokusai, country: 'JP', language: 'ja',
    genres: ['Art', 'Historical'], format: 'Sketchbook',
    synopsis: 'Katsushika Hokusai’s fifteen volumes of woodblock sketches of people, animals, landscapes and folklore, published from 1814 to 1878.',
    synopsisId: 'Lima belas jilid sketsa cukil kayu karya Katsushika Hokusai tentang manusia, hewan, pemandangan, dan cerita rakyat, terbit antara 1814 dan 1878.',
    files: [98512249, 146667277, 146667276, 146667278, 146667280, 146667281, 146667282, 146667297,
      146667284, 146667283, 146667285, 146667287, 146667286, 146667289, 146667291]},
  {key: 'sabhwa', kind: 'manhwa', title: 'The Illustration', originalTitle: '삽화', aliases: ['Sabhwa', 'Ilustrasi'],
    author: lee, country: 'KR', language: 'ko', year: 1909, releaseDate: '1909-06-02', files: [112857586],
    synopsis: 'A political cartoon by Lee Do-yeong published in Korea on June 2, 1909.',
    synopsisId: 'Kartun politik karya Lee Do-yeong yang terbit di Korea pada 2 Juni 1909.'},
  {key: 'imitating-others', kind: 'manhwa', title: 'Imitating Others', originalTitle: '남의 숭내',
    author: lee, country: 'KR', language: 'ko', year: 1909, releaseDate: '1909-06-07', files: [7069341],
    synopsis: 'A single-panel cartoon by Lee Do-yeong from the early days of Korean manhwa.',
    synopsisId: 'Kartun satu panel karya Lee Do-yeong dari masa awal manhwa Korea.'},
  {key: 'far-east', kind: 'manhua', title: 'The Situation in the Far East', originalTitle: '時局圖',
    aliases: ['时局图'], author: 'Tse Tsan-tai', country: 'CN', language: 'zh', year: 1899, files: [9648495],
    synopsis: 'A political cartoon depicting foreign powers in China. This version dates to around 1900.',
    synopsisId: 'Kartun politik yang menggambarkan pengaruh kekuatan asing di Tiongkok. Versi ini berasal dari sekitar tahun 1900.'},
].map(book => ({genres: ['Historical', 'Political Cartoon'], format: 'One-shot', ...book,
  id: `commonsmanga:${book.key}`, provider: 'commonsmanga', status: 'completed', playable: true,
  authors: book.author ? [book.author] : [], artists: book.author ? [book.author] : [],
  license: book.license ?? `${book.author} · ${commonsCredit}`,
  externalIds: {commons: String(book.files[0])}}));
// A replacement upload is a new edition and needs a fresh rights review.
const revisions = {
  [rempah]: '49dc85c291223925ac7d5f974a6aaecf76d0f6e1',
  7069341: '7880e7f41e9d37abb5ce7a6fd9fd6b5fd6d96316',
  9648495: '497dda674e517d0482a084d54be9ae8da1376350',
  98512249: '4c382d72addc9c90d418f254fa71db7cc80bdf29',
  112857586: '8a8777cf9f4a11a820c8dfcb21e9824de85bc8ce',
  146667276: 'fc7d59f3bff20e188a97c0bba8f73ad6d6bdc72e',
  146667277: 'daf480abd4e9589174b04abc758d47793589e636',
  146667278: '689b0bfceea57542a9c093dac91408ebb6426f12',
  146667280: 'a20dd262540a3d507df0645d014cf5f3b25e8277',
  146667281: 'b696df0a099acc6061e964d3f33decf7f62dccb6',
  146667282: 'd7c192c347a0d6dfb385b45475d277d413878d07',
  146667283: 'a1d1edcc3ad9e2be2e70225879f1bb9c2a6ab0a9',
  146667284: '187a509ad856912b65dd71bdb6c1cb005dc900db',
  146667285: '6607ea38e7bcba6844e74a9778c85de8fedd21e4',
  146667286: '92dab407c9c99ea4ba47cbdf0f5c2c5ef092cadf',
  146667287: '30b0c6b49887bfb30ac59f3ac88a64d0570043af',
  146667289: 'f626a5ac9d0909463fd815e09f29c57afda94c29',
  146667291: '15d75ca59a404d7466721dfb4a5757d41ba74709',
  146667297: '12fd6e40353120aa02130fef49d3a34e8bcac9fb',
};
const imageQuery = {action: 'query', prop: 'imageinfo|templates', iiprop: 'url|size|sha1|extmetadata',
  tltemplates: 'Template:PD-IDGov|Template:Attribution|Template:Cc-by-sa-3.0', tllimit: 50,
  iiextmetadatafilter: 'LicenseShortName|License|Copyrighted|Restrictions', iiurlwidth: 960,
  pageids: books.flatMap(book => book.files).join('|')};

async function commonsFiles(ctx) {
  const result = await wiki(ctx, 'commons.wikimedia.org', imageQuery);
  requireData(Array.isArray(result?.query?.pages));
  const files = new Map();
  for (const page of result.query.pages) {
    const info = page.imageinfo?.[0];
    if (page.ns !== 6 || !info?.descriptionurl?.startsWith(`${commons}/wiki/File:`)) continue;
    const image = localizedImages.get(page.pageid);
    if (image ? !approvedImage(page, info, image) :
        !publicDomain(info) || !info.sha1 || revisions[page.pageid] !== info.sha1) continue;
    if (page.pageid === rempah && (!page.templates?.some(t => t.title === 'Template:PD-IDGov') ||
        info.descriptionurl !== `${commons}/wiki/File:Awalnya_karena_Rempah.pdf` || info.pagecount !== 23)) continue;
    files.set(page.pageid, info);
  }
  return files;
}

function commonsBook(ctx, {files: ids, synopsisId, ...book}, files) {
  const translation = translations.get(book.key);
  const volume = !translation && ids.length > 1;
  const units = [];
  // Images for a translated strip are pages of one work, not independent volumes.
  if (translation && (!ids.every(id => files.has(id)) || ids.length !== translation.captions.length)) return null;
  for (const [i, id] of ids.entries()) {
    const file = files.get(id);
    if (!file) continue;
    const pdf = volume || id === rempah;
    const thumbnail = pdf ? wikiThumbnail(file) : origin(file.url, 'upload.wikimedia.org').split('?')[0];
    if (id === rempah) {
      if (!/^https:\/\/thumb\.wikimedia\.org\/wikipedia\/commons\/thumb\/3\/3b\/Awalnya_karena_Rempah\.pdf\/page1-(500|960)px-Awalnya_karena_Rempah\.pdf\.jpg$/.test(thumbnail)) continue;
    } else if (volume) {
      if (!Number.isInteger(file.pagecount) || file.pagecount < 1 || file.pagecount > 3000 ||
          !/^https:\/\/thumb\.wikimedia\.org\/wikipedia\/commons\/thumb\/[a-f0-9]\/[a-f0-9]{2}\/(Hokusai_manga_-[\w%]+\.pdf)\/page1-(500|960)px-\1\.jpg$/.test(thumbnail)) continue;
    } else if (!translation && !/^https:\/\/upload\.wikimedia\.org\/wikipedia\/commons\/[a-f0-9]\/[a-f0-9]{2}\/[\w%-]+\.jpg$/.test(thumbnail)) continue;
    const number = i + 1;
    units.push({id: String(number), number, title: volume ? `${book.title} ${number}` : book.title,
      url: file.descriptionurl, thumbnail, pageCount: translation ? ids.length : pdf ? file.pagecount : 1,
      language: book.language, provider: book.provider, license: book.license, release: book.releaseDate,
      resolvable: true, downloadable: true});
    if (translation) break;
  }
  if (!units.length) return null;
  return {...book, synopsis: ctx.locale === 'id' ? synopsisId : book.synopsis,
    languageCode: book.language, language: languages[book.language][1],
    countryCode: book.country, country: regions[book.country][1],
    ...(book.releaseDate && {latestChapter: units.at(-1).number, latestChapterDate: book.releaseDate}),
    url: units[0].url, poster: units[0].thumbnail, chapterCount: units.length, units};
}

function commonsPages(ctx, book, unit) {
  const translation = translations.get(book.key);
  if (translation) {
    const pages = translation.images.map(([, , path]) => `https://upload.wikimedia.org/wikipedia/commons/${path}`);
    return {...unit, pages, pageCaptions: translation.captions};
  }
  const pages = Array.from({length: unit.pageCount}, (_, i) => unit.thumbnail.replace('/page1-', `/page${i + 1}-`));
  return {...unit, pages};
}

function summary({units, ...item}) {
  return item;
}

function provider(config, catalog, load, materialize, resolvePages) {
  async function lookup(ctx, related = false) {
    const book = catalog.find(row => row.key === ctx.id);
    if (!book) throw failure('not-found', 'unknown_comic');
    const data = await load(ctx);
    const item = await materialize(ctx, book, data);
    if (!item) throw failure('permission-denied', 'unverified_comic_license');
    if (related) {
      const candidates = catalog.filter(row => row !== book &&
        (row.kind === book.kind || row.genres.some(genre => book.genres.includes(genre))));
      const others = await Promise.allSettled(candidates.map(row => materialize(ctx, row, data)));
      const score = row => (row.authors.some(author => book.authors.includes(author)) ? 12 : 0) +
        (row.kind === book.kind ? 8 : 0) + (row.languageCode === ctx.locale ? 2 : 0) +
        row.genres.filter(genre => book.genres.includes(genre)).length;
      item.related = others.filter(r => r.status === 'fulfilled' && r.value).map(r => summary(r.value))
        .sort((a, b) => score(b) - score(a)).slice(0, 6);
    }
    return item;
  }
  return {...config, detail: ctx => lookup(ctx, true),
    async search(ctx) {
      if (ctx.page > 1 || ctx.sort === 'weekly' || ctx.sort === 'trending' || ctx.filters?.collection) {
        return {items: [], more: false};
      }
      const country = ctx.filters?.country;
      const selected = filterItems(catalog, {kind: ctx.kind ?? 'all', query: ctx.query, sort: ctx.sort,
        filters: country?.length === 2 ? {country} : {}});
      if (!selected.length) return {items: [], more: false};
      const data = await load(ctx);
      const results = await Promise.allSettled(selected.map(book => materialize(ctx, book, data)));
      const items = results.filter(r => r.status === 'fulfilled' && r.value).map(r => summary(r.value));
      if (!items.length && results.some(r => r.status === 'rejected')) {
        throw results.find(r => r.status === 'rejected').reason;
      }
      return {items: filterItems(items, {kind: 'all', filters: {}, ...ctx}), more: false};
    },
    async units(ctx) {
      const items = ctx.page > 1 ? [] : (await lookup(ctx)).units;
      return {items, more: false};
    },
    async resolve(ctx) {
      const book = await lookup(ctx);
      const unit = book.units.find(row => row.id === ctx.unitId);
      if (!unit) throw failure('not-found', 'unknown_chapter');
      return resolvePages(ctx, book, unit);
    },
  };
}

module.exports = [
  provider({id: 'peppercarrot', name: 'Pepper&Carrot', site: pepper, hosts: ['www.peppercarrot.com'],
    kinds: ['comic'], priority: 10, minIntervalMs: 1000, ttlMs: 1800000, minTtlMinutes: 30,
    license: 'David Revoy · Pepper&Carrot CC BY 4.0 · MiniFantasyTheater CC BY-SA 4.0',
    async health(ctx) {
      const [index, allowed] = await Promise.all([editions(ctx), rights(ctx)]);
      return index.size > 0 && allowed.peppercarrot && allowed[strip];
    },
  }, comics, rights, pepperBook, pepperPages),
  provider({id: 'commonsmanga', name: 'Wikimedia Commons', site: commons, hosts: ['commons.wikimedia.org'],
    mediaHosts: ['thumb.wikimedia.org', 'upload.wikimedia.org'], kinds: ['manga', 'manhwa', 'manhua', 'comic'],
    priority: 15, minIntervalMs: 1000, minIntervalMinutes: 720, ttlMs: 86400000, minTtlMinutes: 720,
    license: `${commonsCredit} · CC BY-SA 3.0 · Military News Agency attribution`,
    async health(ctx) {
      const files = await commonsFiles(ctx);
      return books.every(book => commonsBook(ctx, book, files)?.chapterCount ===
        (translations.has(book.key) ? 1 : book.files.length));
    },
  }, books, commonsFiles, commonsBook, commonsPages),
  require('./comics/letsread.cjs'),
];
