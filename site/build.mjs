import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {cp, mkdir, readFile, rename, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {NovaHeader, NovaFooter, NovaSplashScreen, NovaFAQ, home} from './components/layout.mjs';
import {NovaHero, NovaClosing} from './components/hero.mjs';
import {NovaFeatureShowcase} from './components/features.mjs';
import {releasePages} from './components/releases.mjs';
import {article, pages, readPolicies} from './components/pages.mjs';
import {origin, seo} from './components/seo.mjs';
import {accountPage} from './components/account.mjs';
import {accountPaths, writeAssociations} from './components/links.mjs';

const site = import.meta.dirname;
const dist = join(site, 'dist');
const icons = await readFile(join(site, 'components/icons.svg'), 'utf8');
const addresses = [];
const revision = createHash('sha256');
const offline = ['/assets/outfit.woff2', '/img/nova.svg'];
const assets = new Map();
for (const name of ['tokens.css', 'site.css', 'splash.css', 'hero.css', 'device.css', 'showcase.css', 'features.css', 'releases.css', 'responsive.css',
  'account.css', 'account.js', 'policy.css', 'policy.js',
  'motion.js', 'glass.js', 'update-files.js', 'release-notes.js', 'player3d.js', 'features.js', 'splash.js', 'screens.js']) {
  const bytes = await readFile(join(site,'public/assets',name));
  const version = createHash('sha256').update(bytes).digest('hex').slice(0,12);
  assets.set(name, `/assets/${name}?v=${version}`);
}
const stylesheet = name => `<link rel="stylesheet" href="${assets.get(`${name}.css`)}">`;
const script = name => `<script type="module" src="${assets.get(`${name}.js`)}"></script>`;

function documentFor(lang, page, info) {
  const landing = !page;
  const style = ['tokens', 'site', ...(landing ? ['splash', 'hero', 'device', 'showcase', 'features'] : []), 'responsive'];
  const scripts = info?.policy ? ['policy'] : ['motion', 'glass', ...(landing ? ['player', 'player3d', 'features'] : [])];
  if (info?.release) {
    style.push('releases');
    scripts.push('releases');
  }
  if (info?.policy) style.push('policy');
  return `<!doctype html>
<!-- Nova • modified 2026-12-30 • GPL-3.0-only • /licenses/NOTICE.txt -->
<html lang="${lang}"${info?.policy ? ' class="policy"' : ''}>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  ${seo(lang, page, info)}
  <link rel="preload" as="font" href="/assets/outfit.woff2" type="font/woff2" crossorigin>
  ${landing ? `<link rel="preload" as="image" href="/img/mark.png" media="(prefers-reduced-motion: no-preference)" crossorigin>
  <link rel="preload" as="image" href="/img/cover-0.webp" imagesrcset="/img/cover-small.webp 340w, /img/cover-0.webp 640w" imagesizes="(max-width: 410px) calc(100vw - 92px), 316px" type="image/webp">` : ''}
  ${style.map(stylesheet).join('\n  ')}
</head>
<body>
  ${landing ? NovaSplashScreen(assets.get('splash.js')) : ''}
  ${icons}
  ${NovaHeader(lang, page)}
  <main id="main"${info?.release ? ` class="release-page" data-page="${page}"` : ''}>
    ${landing ? [NovaHero, NovaFeatureShowcase, NovaFAQ, NovaClosing].map(render => render(lang)).join('\n    ') : info.release ? info.release(lang) : article(info)}
  </main>
  ${NovaFooter(lang, page)}
  ${scripts.map(script).join('\n  ')}
</body>
</html>\n`;
}

await cp(join(site,'public'), dist, {recursive:true});
await writeAssociations(dist);
const account = accountPage(assets);
for (const path of accountPaths) await writeFile(join(dist, path), account);
for (const [name, ...dependencies] of [['player.js', 'screens.js'], ['releases.js', 'update-files.js', 'release-notes.js']]) {
  let versioned = await readFile(join(site, 'public/assets', name), 'utf8');
  for (const dependency of dependencies) {
    versioned = versioned.replace(`'./${dependency}'`, `'${assets.get(dependency)}'`);
  }
  assets.set(name, `/assets/${name}?v=${createHash('sha256').update(versioned).digest('hex').slice(0,12)}`);
  await writeFile(join(dist, 'assets', name), versioned);
}
for (const lang of ['en', 'id']) {
  const catalog = await readPolicies(lang);
  await mkdir(join(dist, 'policies'), {recursive: true});
  await writeFile(join(dist, 'policies', `${lang}.json`), JSON.stringify(catalog));
  const error = lang === 'en' ? ['Page not found', 'The address may have changed.'] : ['Halaman tidak ditemukan', 'Alamat ini mungkin sudah berubah.'];
  for (const [page, info] of Object.entries({'': null, ...releasePages(lang), ...pages(catalog), '404.html': {title:error[0], description:error[1], sections:[['404', `<a class="btn btn-primary" href="${home(lang)}">${lang === 'id' ? 'Kembali ke Nova' : 'Back to Nova'}</a>`]]}})) {
    const path = home(lang) + page;
    const filename = info?.release ? `${path}/index.html` : path.endsWith('/') ? path + 'index.html' : path;
    await mkdir(join(dist, filename, '..'), {recursive:true});
    const html = documentFor(lang, page, info);
    await writeFile(join(dist, filename), html);
    if (info?.policy) {
      offline.push(path);
      revision.update(html);
    }
    if (page !== '404.html' && !info?.draft) addresses.push(origin + path);
  }
}
await writeFile(join(dist,'robots.txt'), `User-agent: *\nAllow: /\nSitemap: ${origin}/sitemap.xml\n`);
await writeFile(join(dist,'sitemap.xml'), `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${addresses.map(url => `  <url><loc>${url}</loc></url>`).join('\n')}
</urlset>\n`);

for (const key of ['tokens.css', 'site.css', 'responsive.css', 'policy.css', 'policy.js']) offline.push(assets.get(key));
const worker = await readFile(join(site, 'components/policy-offline.js'), 'utf8');
await writeFile(join(dist, 'policy-offline.js'), `const policyFiles = ${JSON.stringify(offline)};\nconst policyCache = 'nova-policy-${revision.update(worker).digest('hex').slice(0, 16)}';\n${worker}`);

// Use an allowlist; never archive the Flutter checkout or local credentials.
const source = join(dist, `source-${process.pid}.zip`);
execFileSync('zip', ['-qXr', source, 'package.json', 'package-lock.json', 'build.mjs', 'serve.mjs',
  'components', 'public', 'releases', 'test', '-x', '*/.DS_Store'], {cwd: site});
const bundled = ['en', 'id'].map(lang => `assets/policies/${lang}.json`);
const shared = await readFile(join(site, '..', bundled[0])).then(() => join(site, '..'), error => {
  if (error.code !== 'ENOENT') throw error;
  return site;
});
execFileSync('zip', ['-qX', source, ...bundled], {cwd: shared});
await rename(source, join(dist, 'source.zip'));
console.log(`Built ${addresses.length} localized pages, error pages and corresponding source in ${dist}`);
