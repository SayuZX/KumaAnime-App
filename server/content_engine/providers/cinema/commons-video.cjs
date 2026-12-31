'use strict';

const {filterItems} = require('../../core/catalog.cjs');
const {digest, failure} = require('../../core/request.cjs');
const {empty, origin, paginate, publicDomain, regions, thumbnail, wiki} = require('./common.cjs');

const host = 'commons.wikimedia.org';
const media = 'upload.wikimedia.org';
const credit = 'Wikimedia Commons · Public domain';
const timedTextCredit = 'Wikimedia Commons contributors · CC BY-SA 4.0 · https://creativecommons.org/licenses/by-sa/4.0/';
const captionLanguages = new Map([
  ['id', 'Bahasa Indonesia'], ['en', 'English'], ['ja', '日本語'], ['ko', '한국어'], ['th', 'ไทย'], ['zh-Hant-TW', '中文（臺灣）'],
]);
function captions(page, info, edition) {
  if (!edition.captions) return [];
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
function verifiedVideo(page, locale, edition, provider, kind) {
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
  const subtitles = captions(page, info, edition);
  const poster = thumbnail(info);
  const license = `${edition.authors.join(', ')} · ${credit}` + (subtitles.length ? ` · TimedText: ${timedTextCredit}` : '');
  const item = {
    id: `${provider}:${page.pageid}`, provider, kind, format: edition.format || 'movie', playable: true,
    title: edition.title, originalTitle: edition.originalTitle || edition.title, aliases: edition.aliases || [],
    synopsis: edition[locale] || edition.en,
    poster, banner: poster, license, url, year: edition.year, status: 'completed',
    countryCode: edition.country, country: regions[edition.country][1], language: 'Silent', languageCode: 'zxx',
    authors: edition.authors, cast: edition.cast || [], studios: edition.studios || [],
    genres: [...edition.genres, 'Silent', ...(edition.format === 'serial' ? [] : ['Short'])],
    ...(edition.collections && {collections: edition.collections, directors: edition.directors, crew: edition.crew}),
     duration: Math.ceil(seconds / 60), durationSeconds: seconds,
     subtitleLanguages: [...new Set([...(edition.bundledCaptions || []), ...subtitles.map(track => track.language)])],
    externalIds: {commons: String(page.pageid), ...(edition.wikidata ? {wikidata: edition.wikidata} : {})},
  };
  const files = [];
  const transcode = `https://${media}/wikipedia/commons/transcoded/${path}/${filename}`;
  for (const height of [480, 240]) {
    if (height >= info.height) continue;
    const key = `${height}p.vp9.webm`;
    const expected = `${transcode}.${key}`;
     const variant = info.derivatives?.find(row => row.height === height && row.transcodekey === key && row.src === expected);
     if (variant) {
       const bitrate = variant.bandwidth;
       files.push({format: 'webm', height, url: expected, ...(Number.isSafeInteger(bitrate) && bitrate > 0 && {bitrate})});
     }
  }
   files.push({format: 'webm', height: info.height, url: original, bytes: info.size,
     ...(Number.isSafeInteger(info.size) && info.size > 0 && {bitrate: Math.round(info.size * 8 / seconds)})});
  if (edition.manifests) {
    for (const format of ['hls', 'dash']) {
      const url = `${transcode}.3x1080p.vp9.fmp4.${format === 'hls' ? 'm3u8' : 'mpd'}`;
      if (info.derivatives?.some(row => row.src === url)) files.push({format, height: 240, url});
    }
  }
  return {item, files, subtitles};
}
function unit(item, edition) {
  return {
    id: edition.episode ? String(edition.episode) : 'film', title: item.title,
    ...(edition.episode ? {number: edition.episode} : item.kind === 'movie' ? {number: 1} : {}),
    duration: item.duration, durationSeconds: item.durationSeconds,
    thumbnail: item.poster, url: item.url, license: item.license, provider: item.provider, language: item.languageCode,
    playable: true, downloadable: true,
  };
}
async function probe(ctx, file, expected) {
  // These reviewed, same-directory VOD manifests carry one video-only VP9 rendition.
  // Pin the referenced playlist too: a changed manifest must not introduce other origins or tracks.
  if (file.format !== 'webm') {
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
module.exports = function commonsVideo({id: providerId, kind, name, editions, healthId}) {
  const ids = Object.keys(editions);
  const probeFile = (ctx, file) => probe(ctx, file, editions[ctx.id].manifests);
  async function catalog(ctx, requested) {
    const data = await wiki(ctx, host, {
      action: 'query', prop: 'videoinfo', pageids: requested.join('|'), vilimit: 1, viurlwidth: 640,
      viprop: 'url|mime|size|metadata|extmetadata|derivatives|timedtext|sha1',
    });
    if (!Array.isArray(data.query?.pages)) throw failure('failed-precondition', 'invalid_file_metadata');
    const pages = new Map(data.query.pages.map(row => [String(row.pageid), row]));
    return requested.map(id => pages.has(id) && verifiedVideo(pages.get(id), ctx.locale, editions[id], providerId, kind)).filter(Boolean);
  }
  async function find(ctx) {
    if (!Object.hasOwn(editions, ctx.id)) throw failure('not-found', 'unknown_edition');
    const [entry] = await catalog(ctx, [ctx.id]);
    if (!entry) throw failure('permission-denied', 'unverified_edition');
    return entry;
  }
  return {
    id: providerId, name, kinds: [kind], priority: 8, site: `https://${host}/`,
    license: credit, hosts: [host, media, 'thumb.wikimedia.org'], mediaHosts: [media, host],
    minIntervalMs: 1100, minIntervalMinutes: 120, minTtlMinutes: 15, ttlMs: 7200000,
    editionFor(item) {
      const key = item.externalIds?.wikidata;
      if (!key || item.kind !== kind) return;
      return ids.find(id => editions[id].wikidata === key);
    },
    async search(ctx) {
      if (ctx.page > 1 || ['upcoming', 'schedule', 'ongoing', 'playing', 'seasonal', 'trending', 'weekly'].includes(ctx.sort)) return empty();
      const {collection} = ctx.filters;
      if (collection && !ids.some(key => editions[key].collections?.includes(collection))) return empty();
      const rows = (await catalog(ctx, ids)).map(entry => entry.item);
      if (!rows.length) throw failure('failed-precondition', 'no_verified_editions');
      return paginate(filterItems(rows, ctx).sort((a, b) => b.year - a.year), ctx.page);
    },
    async detail(ctx) {
      const {item} = await find(ctx);
      return {...item, units: [unit(item, editions[ctx.id])]};
    },
    async units(ctx) {
      if (ctx.page > 1 || (kind === 'series' && ctx.season !== undefined && ctx.season !== 1)) return empty();
      return {items: [unit((await find(ctx)).item, editions[ctx.id])], more: false};
    },
    async resolve(ctx) {
      if (ctx.unitId !== String(editions[ctx.id]?.episode || 'film')) throw failure('not-found', 'unknown_unit');
      const {item, files, subtitles} = await find(ctx);
      const sources = await available(ctx, files, probeFile);
      if (!sources.length) throw failure('unavailable', 'no_playable_source');
      const tracks = await available(ctx, subtitles, (ctx, track) => checkCaption(ctx, track, item.durationSeconds));
      return {...unit(item, editions[ctx.id]), sources: sources.map(file => ({
        ...file, id: `${file.format}-${file.height}p`, label: `${file.height}p ${file.format.toUpperCase()}`, provider: item.provider,
        language: item.languageCode, license: item.license, downloadable: file.format === 'webm', background: true, subtitles: tracks,
      }))};
    },
    async health(ctx) {
      const request = {...ctx, id: healthId};
      const {item, files, subtitles} = await find(request);
       if (!(await available(request, files, probeFile)).length) return false;
      if (!editions[healthId].captions || kind === 'series') return true;
      const id = subtitles.find(track => track.language === 'id');
      return !!id && await checkCaption(ctx, id, item.durationSeconds);
    },
  };
};
