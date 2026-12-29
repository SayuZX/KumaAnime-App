'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const [pepper, commons] = require('./content_engine/providers/comics.cjs');
const {normalize} = require('./content_engine/core/catalog.cjs');

const site = 'https://www.peppercarrot.com';
const cc = 'https://creativecommons.org/licenses';
const license = `Pepper&Carrot webcomics, translations and artworks are licensed under a <strong><a href="${cc}/by/4.0/deed.en">Creative Commons Attribution 4.0 International license</a></strong>
The comic strips "MiniFantasyTheater" are licensed under a <strong><a href="${cc}/by-sa/4.0/deed.en">Creative Commons Attribution Share-Alike 4.0 International license</a></strong>`;
const name = 'ep01_Potion-of-Flight';
const base = `${site}/0_sources/${name}/low-res/id_Pepper-and-Carrot_by-David-Revoy_E01P`;
const episode = `${site}/id/webcomic/${name}.html`;
const credits = '<div class="translacredit col sml-12 sml-centered"><strong>Penerjemah: </strong>Bonaventura Aditya Perdana.<br/></div>';
const images = [0, 1, 2, 3, 4].map(n => `${base}0${n}.jpg`);
const imageTags = images.map(url => `<img src="${url}" alt="">`).join('\n');

function pepperContext() {
  const responses = new Map([
    [`${site}/en/about/index.html`, license],
    [`${site}/id/webcomics/peppercarrot.html`, `<figcaption><a href="${episode}">Episode 1: Ramuan terbang</a><br><span class="caption-smaller">Published on 2014-05-10.</span></figcaption>`],
    [episode, `${credits}${imageTags}`],
  ]);
  return {id: 'peppercarrot', unitId: '1', locale: 'id', responses,
    async json() { return [{name, total_pages: 4, translated_languages: ['en', 'id']}]; },
    async text(url) { assert.ok(responses.has(url), url); return responses.get(url); },
  };
}

test('Pepper&Carrot preserves Indonesian credits, source order, header and last page through normalization', async () => {
  const ctx = pepperContext();
  const unit = normalize(pepper, {...ctx, action: 'resolve'}, await pepper.resolve(ctx));
  assert.equal(unit.title, 'Episode 1: Ramuan terbang');
  assert.equal(unit.release, '2014-05-10');
  assert.equal(unit.language, 'id');
  assert.equal(unit.url, episode);
  assert.match(unit.license, /David Revoy.*CC BY 4\.0.*Bonaventura Aditya Perdana/);
  assert.equal(unit.downloadable, true);
  assert.deepEqual(unit.pages, images);
});

test('untranslated episodes select the actual English edition rather than manufacturing Indonesian assets', async () => {
  const ctx = pepperContext();
  ctx.json = async () => [{name, total_pages: 4, translated_languages: ['en']}];
  const [unit] = (await pepper.units(ctx)).items;
  assert.equal(unit.language, 'en');
  assert.equal(unit.url, `${site}/en/webcomic/${name}.html`);
  assert.match(unit.thumbnail, /low-res\/en_Pepper-and-Carrot/);
});

test('withdrawn permission, missing translator credits, substituted pages and unknown chapters never resolve', async () => {
  const ctx = pepperContext();
  ctx.responses.set(episode, imageTags);
  await assert.rejects(pepper.resolve(ctx), {code: 'failed-precondition'});
  ctx.responses.set(episode, credits + imageTags.replace(images[2], 'https://example.org/page.jpg'));
  await assert.rejects(pepper.resolve(ctx), {code: 'failed-precondition'});
  await assert.rejects(pepper.resolve({...ctx, unitId: '../001'}), {code: 'not-found'});
  ctx.responses.set(`${site}/en/about/index.html`, license.replace('/by/', '/by-nc/'));
  await assert.rejects(pepper.resolve(ctx), {code: 'permission-denied'});
});

test('MiniFantasyTheater resolves the full ShareAlike strip once rather than duplicating panels', async () => {
  const ctx = pepperContext();
  ctx.id = 'miniFantasyTheater';
  const url = `${site}/en/miniFantasyTheater/001.html`;
  const full = `${site}/0_sources/miniFantasyTheater/low-res/en_001_miniFantasyTheater.jpg`;
  ctx.responses.set(`${site}/en/webcomics/miniFantasyTheater.html`, `<figcaption><a href="${url}">1. Morning Routine</a><br><span class="caption-smaller">Published on 2024-04-24.</span></figcaption>`);
  ctx.responses.set(url, `<img src="${full.replace('/en_001_', '/panels/en_001a_')}"><img src="${full}">
<a href="${cc}/by-sa/4.0/deed.en">Creative Commons Attribution Share-alike 4.0 International</a>
<strong>Attribution to:</strong><br/>Art: David Revoy.<br/><span class="small-info">More information</span>`);
  const unit = await pepper.resolve(ctx);
  assert.equal(unit.language, 'en');
  assert.match(unit.license, /CC BY-SA 4\.0/);
  assert.deepEqual(unit.pages, [full]);
});

const cleared = {LicenseShortName: {value: 'Public domain'}, License: {value: 'pd'},
  Copyrighted: {value: 'False'}, Restrictions: {value: ''}};
const file = 'Hokusai_manga_-_hokusaimanga11kats.pdf';
const first = `https://thumb.wikimedia.org/wikipedia/commons/thumb/0/05/${file}/page1-500px-${file}.jpg`;
function commonsContext(overrides = {}) {
  const info = {descriptionurl: `https://commons.wikimedia.org/wiki/File:${file}`, thumburl: `${first}?utm_source=commons.wikimedia.org`,
    pagecount: 66, sha1: '6607ea38e7bcba6844e74a9778c85de8fedd21e4', extmetadata: cleared, ...overrides};
  return {id: 'hokusai', unitId: '11', async json() {
    return {query: {pages: [{ns: 6, pageid: 146667285, imageinfo: [info]}]}};
  }};
}

test('Commons keeps original volume numbers when other editions disappear and resolves every page in order', async () => {
  const ctx = commonsContext();
  const unit = normalize(commons, {...ctx, action: 'resolve'}, await commons.resolve(ctx));
  assert.equal(unit.number, 11);
  assert.equal(unit.pages[0], first);
  assert.equal(unit.pages.length, 66);
  assert.equal(unit.pages.at(-1), first.replace('/page1-', '/page66-'));
  assert.equal(unit.downloadable, true);
  await assert.rejects(commons.resolve({...ctx, unitId: '1'}), {code: 'not-found'});
});

test('Commons denies changed or absent rights, pages outside the source and invalid page counts', async () => {
  for (const override of [{extmetadata: {}}, {extmetadata: {...cleared, LicenseShortName: {value: 'CC BY-NC'}}},
    {sha1: 'changed'}, {extmetadata: {...cleared, Restrictions: {value: 'Restricted'}}},
    {thumburl: first.replace('thumb.wikimedia.org', 'example.org')}, {pagecount: 0}, {pagecount: 3001}]) {
    await assert.rejects(commons.resolve(commonsContext(override)), {code: 'permission-denied'});
  }
});

test('Korean one-shot uses its single licensed original image rather than a PDF thumbnail template', async () => {
  const filename = 'Lee-do-yeong%27s_manhwa_Imitating_Others.jpg';
  const url = `https://upload.wikimedia.org/wikipedia/commons/e/e5/${filename}`;
  const ctx = {id: 'imitating-others', unitId: '1', async json() {
    return {query: {pages: [{ns: 6, pageid: 7069341, imageinfo: [{url,
      descriptionurl: `https://commons.wikimedia.org/wiki/File:${filename}`,
      sha1: '7880e7f41e9d37abb5ce7a6fd9fd6b5fd6d96316', extmetadata: cleared}]}]}};
  }};
  const unit = await commons.resolve(ctx);
  assert.equal(unit.language, 'ko');
  assert.equal(unit.release, '1909-06-07');
  assert.deepEqual(unit.pages, [url]);
});
