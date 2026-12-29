'use strict';

const {fold, safeUrl} = require('../../core/catalog.cjs');
const {failure} = require('../../core/request.cjs');

// Stable Wikidata identifiers also let a localized filter target an exact country or language.
const regions = {
  ID: ['Q252', 'Indonesia'], US: ['Q30', 'United States', 'USA', 'Amerika Serikat', 'Hollywood'],
  JP: ['Q17', 'Japan', 'Jepang'], KR: ['Q884', 'South Korea', 'Korea', 'Korea Selatan'],
  CN: ['Q148', 'China', 'Tiongkok', 'People’s Republic of China'], TH: ['Q869', 'Thailand'],
  TW: ['Q865', 'Taiwan'], IN: ['Q668', 'India'], FR: ['Q142', 'France', 'Prancis'],
  GB: ['Q145', 'United Kingdom', 'UK', 'Britania Raya'], DE: ['Q183', 'Germany', 'Jerman'],
  MY: ['Q833', 'Malaysia'], PH: ['Q928', 'Philippines', 'Filipina'], SG: ['Q334', 'Singapore', 'Singapura'],
  VN: ['Q881', 'Vietnam'], AU: ['Q408', 'Australia'], CA: ['Q16', 'Canada', 'Kanada'],
};
const languages = {
  id: ['Q9240', 'Indonesian', 'Indonesia'], en: ['Q1860', 'English', 'Inggris'],
  ja: ['Q5287', 'Japanese', 'Jepang'], ko: ['Q9176', 'Korean', 'Korea'], th: ['Q9217', 'Thai', 'Thailand'],
  zh: ['Q7850', 'Chinese', 'Tionghoa', 'Mandarin'], fr: ['Q150', 'French', 'Prancis'],
  hi: ['Q1568', 'Hindi'], de: ['Q188', 'German', 'Jerman'], es: ['Q1321', 'Spanish', 'Spanyol'],
  ru: ['Q7737', 'Russian', 'Rusia'], it: ['Q652', 'Italian', 'Italia'], pt: ['Q5146', 'Portuguese', 'Portugis'],
};
function lookup(rows, value) {
  if (!value) return '';
  const name = fold(value).replace(/^bahasa /, '');
  return Object.keys(rows).find(key => fold(key) === name || rows[key].some(label => fold(label) === name)) || '';
}
const countryCode = value => lookup(regions, value);
const languageCode = value => lookup(languages, value);
const empty = () => ({items: [], more: false});
function paginate(rows, page, count = 24) {
  const offset = (page - 1) * count;
  return {items: rows.slice(offset, offset + count), more: rows.length > offset + count};
}
function requireId(value, pattern = /^[1-9]\d{0,9}$/) {
  if (!pattern.test(value)) throw failure('not-found', 'unknown_content');
  return value;
}
function origin(value, host) {
  const url = safeUrl(value);
  return url.startsWith(`https://${host}/`) ? url : '';
}
const wikiApi = (host, fields) => `https://${host}/w/api.php?${new URLSearchParams({format: 'json', formatversion: 2, ...fields})}`;
async function wiki(ctx, host, fields) {
  const data = await ctx.json(wikiApi(host, fields));
  if (data?.error) {
    const busy = ['maxlag', 'ratelimited', 'cirrussearch-too-busy-error'].includes(data.error.code);
    throw failure(busy ? 'resource-exhausted' : 'failed-precondition', 'wiki_api_error');
  }
  return data;
}
function publicDomain(info) {
  const tags = info?.extmetadata;
  return tags?.License?.value === 'pd' && tags.Copyrighted?.value === 'False' &&
    tags.LicenseShortName?.value === 'Public domain' && !tags.Restrictions?.value;
}
const thumbnail = info => (origin(info?.thumburl, 'thumb.wikimedia.org') || origin(info?.thumburl, 'upload.wikimedia.org')).split('?')[0];
const unique = values => [...new Set(values.filter(Boolean))];
const day = delta => new Date(Date.now() + delta * 86400000).toISOString().slice(0, 10);
const yearTerm = query => /^(?:1[89]|2\d)\d\d$/.test(query) ? Number(query) : 0;

module.exports = {regions, languages, countryCode, languageCode, empty, paginate, requireId, origin, wiki, publicDomain, thumbnail, unique, day, yearTerm};
