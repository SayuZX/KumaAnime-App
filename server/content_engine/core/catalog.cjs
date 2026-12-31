'use strict';
const {valid, integer, text, only, map} = require('../../nova-access-common.cjs');
const {failure} = require('./request.cjs');
const kinds = new Set(['movie', 'series', 'anime', 'donghua', 'manga', 'manhwa', 'manhua', 'comic', 'novel']);
const sorts = new Set([
  'popular',
  'trending',
  'weekly',
  'latest',
  'added',
  'updated',
  'chapters',
  'top',
  'upcoming',
  'playing',
  'ongoing',
  'completed',
  'seasonal',
  'schedule',
  'recommended',
  'name',
]);
const filterKeys = [
  'playable',
  'minRating',
  'year',
  'country',
  'language',
  'status',
  'sub',
  'genre',
  'genres',
  'studio',
  'actor',
  'author',
  'artist',
  'character',
  'format',
  'season',
  'collection',
];
const fields = [
  'genres',
  'aliases',
  'studios',
  'authors',
  'artists',
  'cast',
  'characters',
  'subtitleLanguages',
  'languages',
  'themes',
  'crew',
  'directors',
  'collections',
];
const localId = (value) =>
  typeof value === 'string' &&
  value.trim() === value &&
  value.length > 0 &&
  text(value, 512) &&
  !/[\x00-\x1f\\]/u.test(value);
const safeUrl = (raw) => {
  if (
    typeof raw !== 'string' ||
    raw.length > 4096 ||
    !raw.startsWith('https://') ||
    /[\s\\]/u.test(raw) ||
    !URL.canParse(raw)
  )
    return '';
  const url = new URL(raw);
  if (
    url.username ||
    url.password ||
    url.port ||
    !url.hostname.includes('.') ||
    /^(?:\d+\.){3}\d+$/.test(url.hostname) ||
    /\.(?:local|internal|localhost)$/.test(url.hostname)
  )
    return '';
  return url.href;
};
function parseInput(data) {
  valid(
    only(data, [
      'action',
      'locale',
      'kind',
      'sort',
      'query',
      'page',
      'filters',
      'id',
      'unitId',
      'season',
      'refresh',
    ])
  );
  const {
    action,
    locale = 'en',
    kind = 'all',
    sort = 'popular',
    query = '',
    page = 1,
    filters = {},
    season,
    refresh = false,
  } = data;
  valid(['search', 'detail', 'units', 'resolve'].includes(action) && ['id', 'en'].includes(locale));
  valid(kind === 'all' || kinds.has(kind));
  valid(sorts.has(sort) && text(query, 160) && integer(page, 1, 10000) && typeof refresh === 'boolean');
  valid(season === undefined || integer(season, 0, 9999));
  valid(
    only(filters, filterKeys) &&
      Object.entries(filters).every(([k, v]) => {
        if (k === 'genres') return Array.isArray(v) && v.length <= 12 && v.every((g) => text(g, 80));
        if (k === 'playable') return v === true;
        if (k === 'year') return integer(v, 1000, 2999);
        if (k === 'minRating') return Number.isFinite(v) && v >= 0 && v <= 10;
        return text(v, 120);
      })
  );
  const input = {
    action,
    kind,
    sort,
    locale,
    query: query.trim(),
    filters: Object.fromEntries(Object.entries(filters).sort(([a], [b]) => a.localeCompare(b))),
    page,
    refresh,
  };
  if (/^(?:18|19|20)\d{2}$/.test(input.query) && !filters.year) {
    input.filters.year = Number(input.query);
    input.query = '';
  }
  if (season !== undefined) input.season = season;
  if (action !== 'search') {
    valid(
      localId(data.id) &&
        !query &&
        !Object.keys(filters).length &&
        (action === 'units' || (page === 1 && season === undefined))
    );
    const split = data.id.indexOf(':');
    valid(split > 0 && split < data.id.length - 1);
    input.provider = data.id.slice(0, split);
    input.id = data.id.slice(split + 1);
    valid(/^[a-z0-9_-]{1,48}$/.test(input.provider));
    if (action === 'resolve') {
      valid(localId(data.unitId));
      input.unitId = data.unitId;
    }
  }
  return input;
}
const stringList = (values) =>
  Array.isArray(values)
    ? [...new Set(values.filter((v) => typeof v === 'string' && v.trim()).map((v) => v.trim()))].slice(0, 240)
    : [];
function permitted(provider, url) {
  if (!safeUrl(url) || url.includes('#') || /%(?:0a|0d|00)/i.test(url)) return false;
  const host = new URL(url).hostname;
  return (provider.mediaHosts ?? provider.hosts).includes(host);
}
function accessible(row) {
  if (row.playable === false || row.encrypted === true || (row.drm != null && row.drm !== false)) return false;
  if (row.expiresAt == null) return true;
  const expires = typeof row.expiresAt === 'number' ? row.expiresAt : Date.parse(row.expiresAt);
  return Number.isFinite(expires) && expires > Date.now();
}
function source(provider, value) {
  if (
    !map(value) ||
    !accessible(value) ||
    !permitted(provider, value.url) ||
    !['mp4', 'webm', 'hls', 'dash'].includes(value.format)
  )
    return null;
  // A catalog license is never a media license, including for embedded links.
  if (!text(value.license, 4096) || !value.license.trim()) return null;
  const subtitles = [];
  const seen = new Set();
  for (const s of Array.isArray(value.subtitles) ? value.subtitles : []) {
    if (
      !map(s) ||
      !accessible(s) ||
      !permitted(provider, s.url) ||
      !['srt', 'vtt', 'ass', 'ssa'].includes(s.format) ||
      !text(s.license, 4096) ||
      !s.license.trim() ||
      seen.has(s.url)
    )
      continue;
    seen.add(s.url);
    subtitles.push({
      url: s.url,
      language: s.language ?? '',
      format: s.format,
      label: s.label ?? s.language ?? '',
      license: s.license,
      creditUrl: safeUrl(s.creditUrl),
      downloadable: s.downloadable === true,
      ...(s.expiresAt != null && {expiresAt: s.expiresAt}),
      ...(s.offlineExpiresAt != null && {offlineExpiresAt: s.offlineExpiresAt}),
    });
  }
  return {
    ...value,
    provider: provider.id,
    downloadable: value.downloadable === true && ['mp4', 'webm'].includes(value.format),
    background: value.background === true,
    subtitles,
  };
}
function sources(provider, raw) {
  const byUrl = new Map();
  for (const candidate of Array.isArray(raw) ? raw : []) {
    const row = source(provider, candidate);
    if (row && !byUrl.has(row.url)) byUrl.set(row.url, row);
  }
  return [...byUrl.values()];
}
function unit(provider, raw, resolved = false) {
  if (!map(raw) || !localId(String(raw.id ?? ''))) throw failure('failed-precondition', 'invalid_unit');
  const pages = raw.pages ?? [];
  if (!Array.isArray(pages) || pages.length > 3000 ||
      (pages.length && raw.pageCount && raw.pageCount !== pages.length) ||
      !pages.every((p) => permitted(provider, p)))
    throw failure('failed-precondition', 'invalid_pages');
  if (raw.pageCaptions !== undefined && (!resolved || !pages.length ||
      !Array.isArray(raw.pageCaptions) || raw.pageCaptions.length !== pages.length ||
      !raw.pageCaptions.every(caption => text(caption, 2000)))) {
    throw failure('failed-precondition', 'invalid_page_captions');
  }
  const allowed = accessible(raw);
  const media = allowed ? sources(provider, raw.sources) : [];
  if (pages.length && (!allowed || !text(raw.license, 8192) || !raw.license.trim()))
    throw failure('permission-denied', 'unlicensed_pages');
  return {
    ...raw,
    id: String(raw.id),
    provider: provider.id,
    license: raw.license || provider.license,
    url: safeUrl(raw.url),
    thumbnail: safeUrl(raw.thumbnail),
    release: raw.release ?? raw.releaseDate ?? null,
    downloadable: allowed && raw.downloadable === true,
    pages,
    sources: media,
  };
}
function item(provider, raw, simple = false) {
  if (
    !map(raw) ||
    !localId(raw.id) ||
    !raw.id.startsWith(`${provider.id}:`) ||
    !provider.kinds.includes(raw.kind) ||
    !text(raw.title, 512) ||
    !raw.title.trim()
  ) {
    throw failure('failed-precondition', 'invalid_item');
  }
  const result = {
    ...raw,
    title: raw.title.trim(),
    provider: provider.id,
    providerName: provider.name,
    license: raw.license || provider.license,
    url: safeUrl(raw.url) || provider.site,
    poster: safeUrl(raw.poster),
    trailer: safeUrl(raw.trailer),
    banner: safeUrl(raw.banner),
    sources: accessible(raw) ? sources(provider, raw.sources) : [],
    units: [],
    related: [],
  };
  for (const key of fields) if (raw[key]) result[key] = stringList(raw[key]);
  if (result.sources.length) {
    result.subtitleLanguages = stringList([
      ...(result.subtitleLanguages || []),
      ...result.sources.flatMap(s => s.subtitles.map(t => t.language)),
    ]);
  }
  if (!simple) {
    if (Array.isArray(raw.units)) result.units = raw.units.map((u) => unit(provider, u));
    if (Array.isArray(raw.related))
      result.related = raw.related
        .slice(0, 40)
        .filter((r) => r.id?.startsWith(`${provider.id}:`) && r.title && provider.kinds.includes(r.kind))
        .map((r) => item(provider, r, true));
  }
  return result;
}
function normalize(provider, input, raw) {
  switch (input.action) {
    case 'detail': {
      const detail = item(provider, raw);
      if (detail.id !== `${provider.id}:${input.id}`) throw failure('failed-precondition', 'wrong_title');
      return detail;
    }
    case 'resolve': {
      const result = unit(provider, raw, true);
      if (result.id !== input.unitId) throw failure('failed-precondition', 'wrong_unit');
      return result;
    }
    case 'units':
    case 'search': {
      if (!Array.isArray(raw?.items)) throw failure('failed-precondition', 'invalid_page');
      const items = [];
      for (const entry of raw.items) {
        try {
          items.push(input.action === 'units' ? unit(provider, entry) : item(provider, entry, true));
        } catch (error) {
          if (error.code !== 'failed-precondition') throw error;
        }
      }
      if (raw.items.length && !items.length) throw failure('failed-precondition', 'invalid_page');
      return {items, more: raw.more === true};
    }
  }
}
function fold(s) {
  return String(s ?? '')
    .normalize('NFKD')
    .toLowerCase()
    .replace(/\p{M}+/gu, '')
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
}
function matches(text, term) {
  if (!term || text.includes(term)) return true;
  if (term.length < 4 || term.length > 70 || text.length > 520) return false;
  const words = text.split(' ');
  return term.split(' ').every((word) =>
    words.some((w) => {
      if (w.startsWith(word)) return true;
      if (word.length < 4 || Math.abs(w.length - word.length) > 1) return false;
      let i = 0,
        j = 0,
        edits = 0;
      while (i < w.length && j < word.length) {
        if (w[i] === word[j]) {
          i++;
          j++;
          continue;
        }
        if (++edits > 1) return false;
        if (w.length === word.length && w[i] === word[j + 1] && w[i + 1] === word[j]) {
          i += 2;
          j += 2;
          continue;
        }
        if (w.length >= word.length) i++;
        if (word.length >= w.length) j++;
      }
      return edits + (w.length - i) + (word.length - j) <= 1;
    })
  );
}
function identity(record) {
  const ids = Object.entries(record.externalIds ?? {})
    .filter(([, id]) => id != null && String(id).trim())
    .map(([key, id]) => [key, String(id)]);
  const titles = new Set(
    [record.title, record.originalTitle, ...(record.aliases ?? [])].map(fold).filter(Boolean)
  );
  const family = record.kind;
  const names = record.year ? [...titles].map((t) => `${family}|${record.year}|${t}`) : [];
  return {keys: [record.id, ...ids.map(([key, id]) => `${family}/${key}/${id}`), ...names], ids};
}
function deduplicate(records) {
  const found = new Map(),
    output = [];
  for (const row of records) {
    const {keys, ids} = identity(row);
    let previous;
    for (const key of keys) {
      const candidate = found.get(key);
      if (!candidate) continue;
      if (candidate.id === row.id) {
        previous = candidate;
        break;
      }
      if (
        candidate.kind !== row.kind ||
        (candidate.year && row.year && Number(candidate.year) !== Number(row.year)) ||
        ids.some(([k, v]) => candidate.externalIds?.[k] && String(candidate.externalIds[k]) !== v)
      )
        continue;
      if (!key.includes('/')) {
        const country = row.countryCode || row.country,
          other = candidate.countryCode || candidate.country;
        if (country && other && fold(country) !== fold(other)) continue;
        if (row.format && candidate.format && fold(row.format) !== fold(candidate.format)) continue;
      }
      previous = candidate;
      break;
    }
    if (previous) {
      if (previous.id !== row.id && !previous.providers.some((p) => p.id === row.id))
        previous.providers.push({
          id: row.id,
          provider: row.provider,
          providerName: row.providerName,
          license: row.license,
          url: row.url,
          playable: row.playable === true,
        });
      continue;
    }
    const value = {
      ...row,
      providers: [
        {
          id: row.id,
          provider: row.provider,
          providerName: row.providerName,
          license: row.license,
          url: row.url,
          playable: row.playable === true,
        },
      ],
    };
    output.push(value);
    for (const key of keys) found.set(key, value);
  }
  return output;
}
const filters = {
  country: 'country',
  language: 'language',
  status: 'status',
  sub: 'subtitleLanguages',
  genre: 'genres',
  studio: 'studios',
  actor: 'cast',
  artist: 'artists',
  author: 'authors',
  character: 'characters',
  format: 'format',
  season: 'season',
  collection: 'collections',
};
function filterItems(rows, input) {
  const q = fold(input.query),
    f = input.filters;
  const choices = Object.entries(filters)
    .filter(([key]) => f[key])
    .map(([key, field]) => [field, fold(f[key])]);
  const genres = (f.genres ?? []).map(fold);
  return rows.filter((row) => {
    if (input.kind !== 'all' && row.kind !== input.kind) return false;
    if (f.playable && (row.playable !== true || !accessible(row))) return false;
    if ((input.sort === 'ongoing' || input.sort === 'completed') && row.status !== input.sort) return false;
    if (input.sort === 'upcoming' && row.status !== 'upcoming' && !row.nextEpisode) return false;
    if (input.sort === 'chapters' && !['comic', 'manga', 'manhwa', 'manhua', 'novel'].includes(row.kind))
      return false;
    if (f.year && Number(row.year) !== f.year) return false;
    if (f.minRating != null && (!Number.isFinite(row.rating) || row.rating < f.minRating)) return false;
    if (genres.length && !genres.every((genre) => row.genres?.some((g) => fold(g) === genre))) return false;
    if (
      choices.some(([field, term]) => {
        const values =
          field === 'country'
            ? [row.country, row.countryCode, row.countries, row.countryCodes]
            : field === 'language'
              ? [row.language, row.languageCode, row.languages, row.languageCodes]
              : [row[field]];
        if (field === 'subtitleLanguages') {
          const base = (tag) => fold(tag).replace(/^(ind|bahasa indonesia|indonesian)(?= |$)/, 'id')
            .replace(/^eng(?= |$)/, 'en').split(' ')[0];
          return !values.flat().some(v => base(v) === base(term));
        }
        return !values.flat().some((v) => (term.length <= 2 ? fold(v) === term : fold(v).includes(term)));
      })
    )
      return false;
    if (
      q &&
      ![
        row.title,
        row.originalTitle,
        ...(row.aliases ?? []),
        ...(row.authors ?? []),
        ...(row.artists ?? []),
        ...(row.studios ?? []),
        ...(row.cast ?? []),
        ...(row.characters ?? []),
      ].some((value) => matches(fold(value), q))
    )
      return false;
    return true;
  });
}
function aggregate(pages, input) {
  const items = deduplicate(
    filterItems(
      pages.flatMap((p) => p.items),
      input
    )
  );
  const time = (item) => {
    const latest = input.sort === 'updated' || input.sort === 'chapters';
    const date =
      (latest
        ? (item.latestChapterDate ?? item.updatedAt)
        : input.sort === 'upcoming'
          ? item.nextEpisode?.release
          : item.previousEpisode?.release) ??
      item.releaseDate ??
      item.release;
    const at = typeof date === 'number' ? date : Date.parse(date);
    return Number.isFinite(at) ? at : item.year ? Date.UTC(item.year, 0, 1) : Number.NEGATIVE_INFINITY;
  };
  if (input.sort === 'name') items.sort((a, b) => a.title.localeCompare(b.title, input.locale));
  if (input.sort === 'top') items.sort((a, b) => (b.rating ?? 0) - (a.rating ?? 0));
  if (['latest', 'upcoming', 'updated', 'chapters'].includes(input.sort))
    items.sort((a, b) => (input.sort === 'upcoming' ? time(a) - time(b) : time(b) - time(a)));
  return {items, more: pages.some((p) => p.more)};
}
module.exports = {parseInput, kinds, normalize, aggregate, deduplicate, fold, filterItems, matches, safeUrl};
