'use strict';

const {filterItems} = require('../../core/catalog.cjs');
const {digest, failure} = require('../../core/request.cjs');
const {empty, origin, paginate, publicDomain, regions, thumbnail, wiki} = require('./common.cjs');

const host = 'commons.wikimedia.org';
const media = 'upload.wikimedia.org';
const credit = 'Wikimedia Commons · Public domain';
const timedTextCredit = 'Wikimedia Commons contributors · CC BY-SA 4.0 · https://creativecommons.org/licenses/by-sa/4.0/';
// Only these inspected file revisions (Commons page ID + revision checksum) are cleared.
// A re-upload, especially one with a new soundtrack, needs its own review.
const editions = {
  29678708: {
    sha1: '4dd818bdf10a680e1ffac13382ab05f3c5bc3249', title: 'How Animated Cartoons Are Made', year: 1919,
    country: 'US', genres: ['Documentary', 'Animation'], authors: ['John Randolph Bray', 'Wallace Carlson'],
    studios: ['Bray Studios'], wikidata: 'Q107585555', captions: true,
    en: 'Wallace Carlson takes viewers through Bray Studios to show how a cartoon goes from a drawing to the screen.',
    id: 'Wallace Carlson mengajak penonton berkeliling Bray Studios untuk melihat proses pembuatan film kartun, dari gambar hingga layar.',
  },
  80269578: {
    sha1: 'b153f14393c84e489d2b5e893b988c851f47ce06', title: 'The Great Train Robbery', year: 1903,
    country: 'US', genres: ['Western', 'Crime', 'Action'], authors: ['Edwin Stanton Porter'],
    en: 'A gang holds up a train and flees with the loot. A posse sets off after them.',
    id: 'Sekelompok perampok membajak kereta dan melarikan diri dengan hasil rampokan. Warga pun mengejar mereka.',
  },
  182482983: {
    sha1: '7ba4199a67aeb4ae8547a8fbb3d9e2bec3e44aa7', title: 'Fantasmagorie', year: 1908,
    country: 'FR', genres: ['Animation', 'Fantasy'], authors: ['Émile Cohl'],
    en: 'A hand draws a stick figure into a world where each shape turns into something else.',
    id: 'Sebuah tangan menggambar sosok manusia di dunia yang bentuk-bentuknya terus berubah.',
  },
  156003539: {
    sha1: '87b1c4241b3e371b06d4a90a6e8ad1ade9002930', title: 'Humorous Phases of Funny Faces', year: 1906,
    country: 'US', genres: ['Animation', 'Comedy'], authors: ['J. Stuart Blackton'], wikidata: 'Q2496167',
    en: 'Chalk portraits come to life and pull faces at one another.',
    id: 'Wajah-wajah yang digambar dengan kapur menjadi hidup dan saling menggoda.',
  },
  157414801: {
    sha1: '6467109bfca37765e934b3c18dcf7cd69bff7e98', title: "L’Arrivée d’un train en gare de La Ciotat", year: 1897,
    country: 'FR', genres: ['Documentary'], authors: ['Auguste Lumière', 'Louis Lumière'], aliases: ['Arrival of a Train at La Ciotat'],
    en: 'Passengers wait on the platform as a train pulls into La Ciotat.',
    id: 'Para penumpang menunggu di peron saat kereta tiba di stasiun La Ciotat.',
  },
  63463807: {
    sha1: '5ed417fdebb6d131112be8933ae2dce5aa615d20', title: 'Les Forgerons', year: 1895,
    country: 'FR', genres: ['Documentary'], authors: ['Louis Lumière'], aliases: ['The Blacksmiths'],
    en: 'Two blacksmiths work together at a forge.', id: 'Dua pandai besi bekerja bersama di tempat penempaan.',
  },
  63540224: {
    sha1: 'c740395411809bc843ff7b6f5419598512ddf4e6', title: 'Bains en mer', year: 1897,
    manifests: {
      dash: '4f0e7525bdfc5bfb5ec18b1f276e4428fb80a15f156e66f9a1d8d108ab862d7b',
      hls: 'cd1ffaea264b51bf2e5dfd5d6b5c3cd40ef0a4f4a01aa37c3ce27cce571c253b',
      playlist: '35ee3890b5fb5281f56a2befccb8aa51d88549c51dfe4df9a62dd67e8aa0e904',
    },
    country: 'FR', genres: ['Documentary'], authors: ['Louis Lumière'], aliases: ['Sea Bathing'],
    en: 'Swimmers jump from a jetty into the sea.', id: 'Para perenang melompat dari dermaga ke laut.',
  },
  145780368: {
    sha1: '9f84f7868cd0a30f16ea0701f840c920f72ed0c3', title: 'Partie d’écarté', year: 1896,
    country: 'FR', genres: ['Comedy'], authors: ['Louis Lumière'], aliases: ['The Card Game'],
    en: 'A waiter brings drinks to a lively card game.', id: 'Seorang pelayan membawa minuman ke meja permainan kartu.',
  },
  145782555: {
    sha1: 'e0b584a0a7267d21098da3c653b7c2a3dc7ad0d0', title: 'Charcuterie mécanique', year: 1896,
    country: 'FR', genres: ['Comedy'], authors: ['Louis Lumière'],
    en: 'A butcher demonstrates an impossibly fast sausage machine.', id: 'Seorang tukang daging memamerkan mesin pembuat sosis yang luar biasa cepat.',
  },
  151018032: {
    sha1: '4ec7e8c5da8101afeed33534876fcf5d55c7f92d', title: 'The Kiss', year: 1896,
    country: 'US', genres: ['Romance'], authors: ['William Heise'], cast: ['May Irwin', 'John Rice'],
    en: 'May Irwin and John Rice recreate a stage kiss for the camera.', id: 'May Irwin dan John Rice mengulang adegan ciuman panggung di depan kamera.',
  },
};
const captionLanguages = new Map([
  ['id', 'Bahasa Indonesia'], ['en', 'English'], ['ja', '日本語'], ['ko', '한국어'], ['th', 'ไทย'], ['zh-Hant-TW', '中文（臺灣）'],
]);
function captions(page, info) {
  if (!editions[page.pageid].captions) return [];
  const tracks = [];
  for (const [language, label] of captionLanguages) {
    const track = info.timedtext?.find(row => row.kind === 'subtitles' && row.type === 'text/vtt' && row.srclang === language);
    if (!origin(track?.src, host)) continue;
    const {pathname, searchParams} = new URL(track.src);
    const code = language === 'zh-Hant-TW' ? 'zh-tw' : language;
    if (pathname !== '/w/api.php' || searchParams.size !== 5 || searchParams.get('action') !== 'timedtext' ||
        searchParams.get('title') !== page.title.replaceAll(' ', '_') || searchParams.get('lang') !== code ||
        searchParams.get('trackformat') !== 'vtt' || searchParams.get('origin') !== '*') continue;
    const creditUrl = `${info.descriptionurl.replace('/wiki/File:', '/wiki/TimedText:')}.${code}.srt`;
    tracks.push({language, label, format: 'vtt', url: track.src, license: timedTextCredit, creditUrl, downloadable: true});
  }
  return tracks;
}
function movie(page, locale) {
  const edition = editions[page.pageid];
  const info = page.videoinfo?.[0];
  if (!edition || !publicDomain(info) || info.sha1 !== edition.sha1 || info.mime !== 'video/webm' ||
      !Array.isArray(info.metadata) || info.metadata.some(row => row.name === 'audio') ||
      !info.metadata.some(row => row.name === 'video') || !Number.isInteger(info.height) || info.height <= 0) return;
  const seconds = info.metadata.find(row => row.name === 'playtime_seconds')?.value;
  const url = origin(info.descriptionurl, host);
  const original = origin(info.url, media).split('?')[0];
  const path = original.slice(`https://${media}/wikipedia/commons/`.length);
  if (!(seconds > 0) || !url.startsWith(`https://${host}/wiki/File:`) ||
      !original.startsWith(`https://${media}/wikipedia/commons/`) || !/^[a-f0-9]\/[a-f0-9]{2}\/[^/]+\.webm$/.test(path)) return;
  const filename = path.split('/').pop();
  const expectedTitle = page.title?.replaceAll(' ', '_');
  if (!expectedTitle?.startsWith('File:')) return;
  const encoded = encodeURIComponent(expectedTitle.slice(5)).replace(/[!'()*]/g, c => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
  if (filename !== encoded) return;
  const subtitles = captions(page, info);
  const poster = thumbnail(info);
  const license = `${edition.authors.join(', ')} · ${credit}` + (subtitles.length ? ` · TimedText: ${timedTextCredit}` : '');
  const item = {
    id: `commonsfilm:${page.pageid}`, provider: 'commonsfilm', kind: 'movie', format: 'movie', playable: true,
    title: edition.title, originalTitle: edition.title, aliases: edition.aliases || [], synopsis: edition[locale] || edition.en,
    poster, banner: poster, license, url, year: edition.year, status: 'completed',
    countryCode: edition.country, country: regions[edition.country][1], language: 'Silent', languageCode: 'zxx',
    authors: edition.authors, cast: edition.cast || [], studios: edition.studios || [], genres: [...edition.genres, 'Silent', 'Short'],
    duration: Math.ceil(seconds / 60), durationSeconds: seconds, subtitleLanguages: subtitles.map(track => track.language),
    externalIds: {commons: String(page.pageid), ...(edition.wikidata ? {wikidata: edition.wikidata} : {})},
  };
  const files = [];
  const transcode = `https://${media}/wikipedia/commons/transcoded/${path}/${filename}`;
  for (const height of [480, 240]) {
    if (height >= info.height) continue;
    const key = `${height}p.vp9.webm`;
    const expected = `${transcode}.${key}`;
    if (info.derivatives?.some(row => row.height === height && row.transcodekey === key && row.src === expected)) {
      files.push({format: 'webm', height, url: expected});
    }
  }
  files.push({format: 'webm', height: info.height, url: original, bytes: info.size});
  if (edition.manifests) {
    for (const format of ['hls', 'dash']) {
      const url = `${transcode}.3x1080p.vp9.fmp4.${format === 'hls' ? 'm3u8' : 'mpd'}`;
      if (info.derivatives?.some(row => row.src === url)) files.push({format, height: 240, url});
    }
  }
  return {item, files, subtitles};
}
async function catalog(ctx, ids) {
  const data = await wiki(ctx, host, {
    action: 'query', prop: 'videoinfo', pageids: ids.join('|'), vilimit: 1, viurlwidth: 640,
    viprop: 'url|mime|size|metadata|extmetadata|derivatives|timedtext|sha1',
  });
  if (!Array.isArray(data.query?.pages)) throw failure('failed-precondition', 'invalid_file_metadata');
  const pages = new Map(data.query.pages.map(row => [String(row.pageid), row]));
  return ids.map(id => pages.has(id) && movie(pages.get(id), ctx.locale)).filter(Boolean);
}
async function find(ctx) {
  if (!Object.hasOwn(editions, ctx.id)) throw failure('not-found', 'unknown_edition');
  const [entry] = await catalog(ctx, [ctx.id]);
  if (!entry) throw failure('permission-denied', 'unverified_edition');
  return entry;
}
function unit(item) {
  return {
    id: 'film', number: 1, title: item.title, duration: item.duration, durationSeconds: item.durationSeconds,
    thumbnail: item.poster, url: item.url, license: item.license, provider: item.provider, language: item.languageCode,
    playable: true, downloadable: true,
  };
}
async function probe(ctx, file) {
  // These reviewed, same-directory VOD manifests carry one video-only VP9 rendition.
  // Pin the referenced playlist too: a changed manifest must not introduce other origins or tracks.
  if (file.format !== 'webm') {
    const expected = editions[ctx.id].manifests;
    const manifest = await ctx.text(file.url, {headers: {Accept: 'application/dash+xml, application/xml, application/vnd.apple.mpegurl'}});
    if (digest(manifest) !== expected[file.format]) return false;
    if (file.format === 'hls') {
      const playlist = new URL('media-0.3x1080p.vp9.fmp4.m3u8', file.url);
      if (digest(await ctx.text(playlist.href, {headers: {Accept: 'application/vnd.apple.mpegurl'}})) !== expected.playlist) return false;
    }
    const chunk = name => ctx.text(new URL(`${name}.3x1080p.vp9.fmp4.mp4`, file.url).href,
      {headers: {Range: 'bytes=0-4095', Accept: 'video/mp4'}});
    const init = await chunk('init-0');
    if (!init.includes('ftyp') || !init.includes('vp09') || init.includes('soun')) return false;
    const segment = await chunk('chunk-0-00001');
    return segment.includes('moof') && segment.includes('mdat');
  }
  const head = await ctx.text(file.url, {headers: {Range: 'bytes=0-4095', Accept: 'video/webm'}});
  // EBML magic 1A 45 DF A3 as decoded by the shared UTF-8 transport; WebM's track IDs are ASCII.
  return head.startsWith('\x1aE\u07e3') && head.slice(0, 64).includes('webm') && /V_VP[89]/.test(head) && !/A_(?:VORBIS|OPUS)/.test(head);
}
async function checkCaption(ctx, track, seconds) {
  const text = await ctx.text(track.url, {headers: {Accept: 'text/vtt'}});
  if (!/^\uFEFF?WEBVTT\s/.test(text)) return false;
  const timing = /^(?:(\d{2,}):)?([0-5]\d):([0-5]\d)\.(\d{3})$/;
  function millis(stamp) {
    const match = timing.exec(stamp);
    if (!match) return NaN;
    return ((Number(match[1] || 0) * 60 + Number(match[2])) * 60 + Number(match[3])) * 1000 + Number(match[4]);
  }
  let count = 0;
  for (const block of text.replace(/\r\n?/g, '\n').split(/\n[ \t]*\n+/).slice(1)) {
    if (!block.trim() || /^(?:NOTE|STYLE|REGION)(?:\s|$)/.test(block)) continue;
    const lines = block.split('\n');
    const index = lines[0].includes('-->') ? 0 : 1;
    const cue = /^(\S+)[ \t]+-->[ \t]+(\S+)(?:[ \t].*)?$/.exec(lines[index]);
    if (!cue || !lines.slice(index + 1).some(line => line.trim())) return false;
    const start = millis(cue[1]), end = millis(cue[2]);
    if (!(start < end && end <= Math.ceil(seconds) * 1000)) return false;
    count++;
  }
  return count > 0;
}
async function available(ctx, candidates, check) {
  const checked = await Promise.allSettled(candidates.map(candidate => check(ctx, candidate)));
  ctx.signal?.throwIfAborted();
  return candidates.filter((_, index) => checked[index].status === 'fulfilled' && checked[index].value);
}
module.exports = {
  id: 'commonsfilm', name: 'Wikimedia Commons', kinds: ['movie'], priority: 8, site: `https://${host}/`,
  license: credit, hosts: [host, media, 'thumb.wikimedia.org'], mediaHosts: [media, host],
  minIntervalMs: 1100, minIntervalMinutes: 120, minTtlMinutes: 15, ttlMs: 7200000,
  editionFor(item) {
    const key = item.externalIds?.wikidata;
    if (!key) return;
    return Object.keys(editions).find(id => editions[id].wikidata === key);
  },
  async search(ctx) {
    if (ctx.page > 1 || ctx.filters.collection || ['upcoming', 'schedule', 'ongoing', 'playing', 'seasonal', 'trending', 'weekly'].includes(ctx.sort)) return empty();
    const rows = (await catalog(ctx, Object.keys(editions))).map(entry => entry.item);
    if (!rows.length) throw failure('failed-precondition', 'no_verified_editions');
    return paginate(filterItems(rows, ctx).sort((a, b) => b.year - a.year), ctx.page);
  },
  async detail(ctx) {
    const {item} = await find(ctx);
    return {...item, units: [unit(item)]};
  },
  async units(ctx) {
    if (ctx.page > 1) return empty();
    return {items: [unit((await find(ctx)).item)], more: false};
  },
  async resolve(ctx) {
    if (ctx.unitId !== 'film') throw failure('not-found', 'unknown_unit');
    const {item, files, subtitles} = await find(ctx);
    const sources = await available(ctx, files, probe);
    if (!sources.length) throw failure('unavailable', 'no_playable_source');
    const tracks = await available(ctx, subtitles, (ctx, track) => checkCaption(ctx, track, item.durationSeconds));
    return {...unit(item), sources: sources.map(file => ({
      ...file, id: `${file.format}-${file.height}p`, label: `${file.height}p ${file.format.toUpperCase()}`, provider: item.provider,
      language: item.languageCode, license: item.license, downloadable: file.format === 'webm', background: true, subtitles: tracks,
    }))};
  },
  async health(ctx) {
    const {item, files, subtitles} = await find({...ctx, id: '29678708'});
    const id = subtitles.find(track => track.language === 'id');
    return !!id && await probe(ctx, files[0]) && await checkCaption(ctx, id, item.durationSeconds);
  },
};
