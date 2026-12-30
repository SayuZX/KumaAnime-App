import {home, locale} from './layout.mjs';

export const origin = 'https://nova.axiomcreative.xyz';
const share = `${origin}/img/share.jpg`;
const escape = value => value.replaceAll('&', '&amp;').replaceAll('"', '&quot;');

export function seo(lang, page, info) {
  const t = locale(lang);
  const url = origin + home(lang) + page;
  const title = escape(info ? `${info.title} · Nova` : t('Nova — Anime, movies, manga, music & NChat', 'Nova — Anime, film, manga, musik & NChat'));
  const description = info?.description ?? t('Discover anime, movies, series, manga and music in Nova. Talk with friends on NChat, explore Nova World and download the latest Android release.', 'Nikmati anime, film, serial, manga, dan musik di Nova. Ngobrol di NChat, jelajahi Nova World, dan unduh versi Android terbaru.');
  const label = t('Nova Music preview with Afterglow by Mira June', 'Pratinjau Nova Music dengan Afterglow oleh Mira June');
  const app = {'@context': 'https://schema.org', '@type': 'SoftwareApplication', '@id': `${origin}/#app`, name: 'Nova', alternateName: 'Kuma Anime',
    applicationCategory: 'EntertainmentApplication', url: origin + '/', description, operatingSystem: 'Android',
    image: `${origin}/img/icon-512.png`, screenshot: share, downloadUrl: `${origin}${home(lang)}download`, inLanguage: ['en', 'id'],
    author: {'@type':'Person',name:'Raihan Nugroho'}};
  return `<title>${title}</title>
  <meta name="description" content="${escape(description)}">
  <meta name="theme-color" content="#07070a">
  <meta name="robots" content="${page === '404.html' || info?.draft ? 'noindex' : 'index,follow,max-image-preview:large'}">
  <meta name="apple-mobile-web-app-title" content="Nova">
  <link rel="canonical" href="${url}">
  ${['en','id','x-default'].map(code => `<link rel="alternate" hreflang="${code}" href="${origin + home(code) + page}">`).join('\n  ')}
  <link rel="icon" type="image/png" sizes="96x96" href="/img/icon-96.png">
  <link rel="icon" type="image/svg+xml" href="/img/nova.svg">
  <link rel="apple-touch-icon" sizes="180x180" href="/img/icon-180.png">
  <link rel="manifest" href="/site.webmanifest">
  <link rel="sitemap" type="application/xml" href="/sitemap.xml">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="Nova">
  <meta property="og:locale" content="${t('en_US','id_ID')}">
  <meta property="og:url" content="${url}">
  <meta property="og:title" content="${title}">
  <meta property="og:description" content="${escape(description)}">
  <meta property="og:image" content="${share}">
  <meta property="og:image:width" content="1200">
  <meta property="og:image:height" content="630">
  <meta property="og:image:alt" content="${label}">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="${title}">
  <meta name="twitter:description" content="${escape(description)}">
  <meta name="twitter:image" content="${share}">
  <meta name="twitter:image:alt" content="${label}">
  ${page ? '' : `<script type="application/ld+json">${JSON.stringify(app)}</script>`}`;
}
