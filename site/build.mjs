import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {cp, mkdir, readFile, rename, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {NovaHeader, NovaFooter, NovaSplashScreen, NovaFAQ, home} from './components/layout.mjs';
import {NovaHero, NovaClosing} from './components/hero.mjs';
import {NovaFeatureShowcase} from './components/features.mjs';
import {NovaDownloadCenter, NovaReleaseNotes} from './components/releases.mjs';
import {article, pages} from './components/pages.mjs';
import {origin, seo} from './components/seo.mjs';
import {accountPage} from './components/account.mjs';
import {accountPaths, writeAssociations} from './components/links.mjs';

const site = import.meta.dirname;
const dist = join(site, 'dist');
const icons = await readFile(join(site, 'components/icons.svg'), 'utf8');
const addresses = [];
const assets = new Map();
for (const name of ['tokens.css', 'site.css', 'splash.css', 'hero.css', 'device.css', 'showcase.css', 'features.css', 'releases.css', 'responsive.css',
  'account.css', 'account.js',
  'motion.js', 'glass.js', 'update-files.js', 'player3d.js', 'features.js', 'splash.js', 'screens.js']) {
  const bytes = await readFile(join(site,'public/assets',name));
  const version = createHash('sha256').update(bytes).digest('hex').slice(0,12);
  assets.set(name, `/assets/${name}?v=${version}`);
}
const stylesheet = name => `<link rel="stylesheet" href="${assets.get(`${name}.css`)}">`;
const script = name => `<script type="module" src="${assets.get(`${name}.js`)}"></script>`;

function documentFor(lang, page, info) {
  const landing = !page;
  const style = ['tokens', 'site', ...(landing ? ['splash', 'hero', 'device', 'showcase', 'features', 'releases'] : []), 'responsive'];
  const scripts = ['motion', 'glass', ...(landing ? ['releases', 'player', 'player3d', 'features'] : [])];
  return `<!doctype html>
<!-- Nova • modified 2026-12-30 • GPL-3.0-only • /licenses/NOTICE.txt -->
<html lang="${lang}">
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
  <main id="main">
    ${landing ? [NovaHero, NovaFeatureShowcase, NovaDownloadCenter, NovaReleaseNotes, NovaFAQ, NovaClosing].map(render => render(lang)).join('\n    ') : article(info)}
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
for (const [name, dependency] of [['player.js', 'screens.js'], ['releases.js', 'update-files.js']]) {
  const source = await readFile(join(site, 'public/assets', name), 'utf8');
  const versioned = source.replace(`'./${dependency}'`, `'${assets.get(dependency)}'`);
  assets.set(name, `/assets/${name}?v=${createHash('sha256').update(versioned).digest('hex').slice(0,12)}`);
  await writeFile(join(dist, 'assets', name), versioned);
}
for (const lang of ['en', 'id']) {
  const error = lang === 'en' ? ['Page not found', 'The address may have changed.'] : ['Halaman tidak ditemukan', 'Alamat ini mungkin sudah berubah.'];
  for (const [page, info] of Object.entries({'': null, ...pages(lang), '404.html': {title:error[0], description:error[1], sections:[['404', `<a class="btn btn-primary" href="${home(lang)}">${lang === 'id' ? 'Kembali ke Nova' : 'Back to Nova'}</a>`]]}})) {
    const path = home(lang) + page;
    const filename = path.endsWith('/') ? path + 'index.html' : path;
    await mkdir(join(dist, filename, '..'), {recursive:true});
    await writeFile(join(dist, filename), documentFor(lang, page, info));
    if (page !== '404.html') addresses.push(origin + path);
  }
}
await writeFile(join(dist,'robots.txt'), `User-agent: *\nAllow: /\nSitemap: ${origin}/sitemap.xml\n`);
await writeFile(join(dist,'sitemap.xml'), `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${addresses.map(url => `  <url><loc>${url}</loc></url>`).join('\n')}
</urlset>\n`);

// Use an allowlist; never archive the Flutter checkout or local credentials.
const source = join(dist, `source-${process.pid}.zip`);
execFileSync('zip', ['-qXr', source, 'package.json', 'package-lock.json', 'build.mjs', 'serve.mjs',
  'components', 'public', 'releases', 'test', '-x', '*/.DS_Store'], {cwd: site});
await rename(source, join(dist, 'source.zip'));
console.log(`Built ${addresses.length} localized pages, error pages and corresponding source in ${dist}`);
