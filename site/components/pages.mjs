import {readFile} from 'node:fs/promises';
import {home, icon, locale, repository} from './layout.mjs';

const escape = value => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
const slug = /^[a-z][a-z0-9-]*$/;
const validDate = value => typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value) && new Date(value).toISOString().startsWith(value);

// The website source archive also ships the shared Flutter assets.
export async function readPolicies(lang) {
  const path = `assets/policies/${lang}.json`;
  const source = await readFile(new URL(`../../${path}`, import.meta.url), 'utf8').catch(error => {
    if (error.code !== 'ENOENT') throw error;
    return readFile(new URL(`../${path}`, import.meta.url), 'utf8');
  });
  const catalog = JSON.parse(source);
  if (catalog.language !== lang || !Number.isSafeInteger(catalog.revision) || catalog.revision < 1) throw new Error(`Invalid feed ${lang}`);
  for (const [key, doc] of Object.entries(catalog.documents)) {
    const ids = doc.sections.map(section => section.id);
    if (!slug.test(key) || !catalog.groups[doc.group] || !doc.history.length || !ids.length ||
        ids.some(id => !slug.test(id)) || new Set(ids).size !== ids.length) throw new Error(`Invalid policy ${key}`);
    for (const [index, entry] of doc.history.entries()) {
      const previous = doc.history[index - 1];
      if (!Number.isSafeInteger(entry.version) || entry.version < 1 || !validDate(entry.updated) ||
          entry.effective !== null && !validDate(entry.effective) ||
          previous && (previous.version <= entry.version || previous.updated < entry.updated)) throw new Error(`Invalid history ${key}`);
    }
  }
  return catalog;
}

export function pages(catalog) {
  const {language: lang, groups, documents} = catalog;
  const t = locale(lang);
  const base = home(lang);
  const center = t('Privacy, Safety & Policies', 'Privasi, Keamanan & Kebijakan');
  const links = Object.entries(documents);
  const index = Object.entries(groups).map(([group, label]) => `<section>
    <h2>${escape(label)}</h2>
    ${links.filter(([, doc]) => doc.group === group).map(([key, doc]) => `
      <a class="topic" href="${base + key}/"><span>${escape(doc.title)}</span>${icon('next')}</a>`).join('')}
  </section>`).join('');
  const description = t('Find the rules for Nova and NChat, manage your data or get help.', 'Cari aturan Nova dan NChat, kelola datamu, atau dapatkan bantuan.');
  const search = (label, controls) => `<div class="policy-search" hidden>${icon('search')}
    <input type="search" aria-label="${label}" aria-controls="${controls}" placeholder="${label}">
    <span role="status" data-empty="${t('No results', 'Tidak ada hasil')}"></span></div>`;
  const result = {'policies/': {title: center, description, policy: `<div class="wrap policy-center">
    <h1>${center}</h1><p>${description}</p>${search(t('Search topics', 'Cari topik'), 'topics')}
    <div id="topics">${index}</div></div>`}};
  const date = value => `<time datetime="${value}">${new Intl.DateTimeFormat(lang, {dateStyle: 'long', timeZone: 'UTC'}).format(new Date(value))}</time>`;
  const meta = entry => `<div class="policy-meta"><span>v${entry.version}</span><span>${t('Updated', 'Diperbarui')} ${date(entry.updated)}</span>
    <span>${t('Effective', 'Mulai berlaku')}: ${entry.effective ? date(entry.effective) : t('Not in effect', 'Belum berlaku')}</span></div>`;
  const history = t('Change history', 'Riwayat perubahan');
  const copy = t('Copy section link', 'Salin tautan bagian');
  const contents = t('Contents', 'Daftar isi');
  for (const [key, doc] of links) {
    const current = doc.history[0];
    const copyIcon = '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M10 13a5 5 0 0 0 7 0l3-3a5 5 0 0 0-7-7l-2 2M14 11a5 5 0 0 0-7 0l-3 3a5 5 0 0 0 7 7l2-2"/></svg>';
    const sections = doc.sections.map(({id, title, body}) => `<section id="${id}" tabindex="-1">
      <div class="policy-heading"><h2>${escape(title)}</h2><a class="copy-section" href="#${id}" aria-label="${copy}: ${escape(title)}" title="${copy}">${copyIcon}</a></div>
      ${body.split('\n\n').map(p => `<p>${escape(p)}</p>`).join('')}
    </section>`).join('');
    const nav = doc.sections.map(({id, title}) => `<li><a href="#${id}">${escape(title)}</a></li>`).join('');
    const support = key === 'support' ? `<a href="${repository}/issues">GitHub Issues</a><a href="${base}#download">${t('Downloads', 'Unduhan')}</a>` : `<a href="${base}support/">${t('Contact support', 'Hubungi dukungan')}</a>`;
    result[`${key}/`] = {title: doc.title, description: doc.summary, draft: !current.effective, policy: `
      <progress max="1" value="0" aria-label="${t('Reading progress', 'Progres membaca')}"></progress>
      <div class="policy-layout wrap">
        <aside aria-label="${contents}">
          <a class="all-policies" href="${base}policies/">${icon('prev')}${center}</a>
          ${search(t('Find in document', 'Cari di dokumen'), 'document')}
          <nav aria-label="${contents}"><h2>${contents}</h2><ol>${nav}</ol></nav>
          <select aria-label="${contents}" hidden><option value="">${contents}</option>${doc.sections.map(({id, title}) => `<option value="${id}">${escape(title)}</option>`).join('')}</select>
          <a class="to-top" href="#main">${t('Back to top', 'Kembali ke atas')}</a>
        </aside>
        <article id="document">
          ${!current.effective ? `<strong class="draft">${t('Draft · Legal review required', 'Draf · Perlu tinjauan hukum')}</strong>` : ''}
          <h1>${escape(doc.title)}</h1><p class="summary">${escape(doc.summary)}</p>${meta(current)}
          ${sections}
          <details><summary>${history}</summary>${doc.history.map(change => `${meta(change)}<p>${escape(change.change)}</p>`).join('')}</details>
          <div class="policy-help">${support}</div>
        </article>
        <span class="copy-status" role="status" data-success="${t('Link copied', 'Tautan disalin')}" data-failure="${t('Copy the link from the address bar', 'Salin tautan dari bilah alamat')}"></span>
      </div>`};
  }
  return result;
}

export function article({title, description, sections, policy}) {
  if (policy) return policy;
  return `<div class="page-head"><div class="wrap"><h1>${title}</h1><p class="lede">${description}</p></div></div>
    <article class="wrap prose">${sections.map(([heading, body]) => `<h2>${heading}</h2><p>${body}</p>`).join('\n')}</article>`;
}
