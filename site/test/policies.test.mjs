import test from 'node:test';
import assert from 'node:assert/strict';
import {article, pages, readPolicies} from '../components/pages.mjs';

const locales = await Promise.all(['en', 'id'].map(readPolicies));

test('published locale switches keep the same policy, revision and section', () => {
  const structure = catalog => Object.entries(catalog.documents).map(([slug, doc]) => ({
    slug, group: doc.group, anchors: doc.sections.map(section => section.id),
    history: doc.history.map(({version, updated, effective}) => ({version, updated, effective})),
  }));
  assert.deepEqual(structure(locales[0]), structure(locales[1]));
  assert.equal(locales[0].revision, locales[1].revision);
  for (const catalog of locales) {
    const localized = pages(catalog);
    const center = article(localized['policies/']);
    const root = catalog.language === 'en' ? '/' : '/id/';
    for (const [slug, doc] of Object.entries(catalog.documents)) {
      assert.ok(center.includes(`href="${root}${slug}/"`));
      const html = article(localized[`${slug}/`]);
      assert.ok(html.includes(`href="${root}policies/"`));
      assert.equal(html.includes('class="draft"'), doc.history[0].effective === null);
      for (const section of doc.sections) {
        assert.ok(html.includes(`href="#${section.id}"`));
        assert.ok(html.includes(`<section id="${section.id}"`));
      }
    }
  }
});

test('history dates stay in the original calendar day, policy content is not executable HTML', () => {
  const feed = structuredClone(locales[0]);
  const doc = feed.documents.privacy;
  doc.history.unshift({version: 2, updated: '2027-01-01', effective: '2027-02-01', change: 'New <note>'});
  doc.sections[0].body = '<img src=x onerror=alert(1)>';
  const html = article(pages(feed)['privacy/']);
  assert.match(html, /February 1, 2027/);
  assert.match(html, /New &lt;note&gt;/);
  assert.match(html, /&lt;img src=x/);
  assert.doesNotMatch(html, /class="draft"|<img src=x/);
});
