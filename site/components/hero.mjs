import {icon, locale} from './layout.mjs';

function NovaArtworkWall() {
  return '<div class="hero-wall" aria-hidden="true"></div><div class="hero-light" aria-hidden="true"></div>';
}

function actions(t, primary) {
  return `<div class="btn-row">
    <a class="btn btn-primary" data-latest-apk href="#download">${icon('down')}<span data-download-label>${t('Get Nova', 'Dapatkan Nova')}</span>${primary ? '<span class="sub" id="dl-size" hidden></span>' : ''}</a>
    <a class="btn" href="#explore">${icon('play')}${t('Explore Nova', 'Jelajahi Nova')}</a>
  </div>`;
}

function NovaInteractivePlayer(t) {
  const quality = `<svg aria-hidden="true" viewBox="0 0 24 24" fill="currentColor">${[6, 12, 20, 12, 6].map((h, i) => `<rect x="${1.9 + 4.5 * i}" y="${12 - h / 2}" width="2.6" height="${h}" rx="1.3"/>`).join('')}</svg><span class="np-q-text">${t('Nova Music · Preview', 'Nova Music · Demo')}</span>`;
  return `<div class="music-screen" id="music-screen">
    <p class="np-from">${t('Playing from', 'Memutar dari')} <b>Nova Music</b></p>
    <div class="np-art" id="np-art"><img class="on" src="/img/cover-0.webp" srcset="/img/cover-small.webp 340w, /img/cover-0.webp 640w" sizes="(max-width: 410px) calc(100vw - 92px), 316px" width="640" height="640" fetchpriority="high" alt="Afterglow · Mira June"></div>
    <div class="np-meta"><div><p id="np-title" class="np-title">Afterglow</p><p id="np-artist" class="np-artist">Mira June</p></div>
      <button class="np-round" id="favorite" aria-label="${t('Favorite', 'Favorit')}" aria-pressed="false">${icon('star')}</button>
      <button class="np-round" data-preview="menu" aria-label="${t('All previews', 'Semua pratinjau')}">${icon('more')}</button>
    </div>
    <div class="np-seek">
      <div class="np-track"><div id="np-fill" class="np-fill"></div></div>
      <input id="seek" type="range" max="200" value="64" aria-label="${t('Playback position', 'Posisi pemutaran')}">
      <div class="np-times"><span id="np-now">1:04</span><span class="np-q">${quality}<span class="np-q-shine" aria-hidden="true"><span class="np-q-shine-in">${quality}</span></span></span><span id="np-left">-2:16</span></div>
    </div>
    <div class="np-ctl">
      <button id="np-prev" aria-label="${t('Previous song', 'Lagu sebelumnya')}">${icon('skip-back')}</button>
      <button id="np-play" class="np-play" aria-label="${t('Pause preview', 'Jeda demo')}"><svg class="i-pause" aria-hidden="true" viewBox="0 0 24 24"><rect x="6" y="5" width="4" height="14" rx="2"/><rect x="14" y="5" width="4" height="14" rx="2"/></svg><svg class="i-play" aria-hidden="true"><use href="#i-play"/></svg></button>
      <button id="np-next" aria-label="${t('Next song', 'Lagu berikutnya')}">${icon('skip-next')}</button>
    </div>
  </div>`;
}

function NovaDeviceMockup(t) {
  const tabs = [['home', t('Home', 'Beranda')], ['music', t('Music', 'Musik')], ['chat', 'NChat']];
  return `<div class="hero-device" id="preview">
    <div class="np" id="np" role="group" aria-label="${t('Interactive Nova preview', 'Pratinjau interaktif Nova')}">
      ${NovaInteractivePlayer(t)}
      <div id="app-screen" hidden>
        <div class="app-bar"><button data-preview="music" aria-label="${t('Back to music', 'Kembali ke musik')}">${icon('prev')}</button><b id="screen-title" tabindex="-1"></b><button data-preview="menu" aria-label="${t('All previews', 'Semua pratinjau')}">${icon('grid')}</button></div>
        <div id="screen-body"></div>
      </div>
      <div class="np-dock">
        <div class="np-tabs">${tabs.map(([key, text]) => `<button data-preview="${key}" aria-pressed="${key === 'music'}">${icon(key)}${text}</button>`).join('')}</div>
        <button class="np-searchbtn" data-preview="menu" aria-label="${t('Browse app screens', 'Pilih layar aplikasi')}">${icon('search')}</button>
      </div>
    </div>
    <p class="np-note" id="np-note">${t('The colors follow the cover. Try a new track or', 'Warna ikut berubah. Coba lagu berikutnya atau')} <a href="#explore" data-preview="menu">${t('explore Nova.', 'jelajahi Nova.')}</a></p>
  </div>`;
}

export function NovaHero(lang) {
  const t = locale(lang);
  return `<section class="hero" id="hero">
    ${NovaArtworkWall()}
    <div class="wrap hero-in">
      <div class="hero-copy">
        <a class="release-chip" href="#whats-new"><b id="ver-badge">Nova</b><span id="ver-note">${t('See what’s new in the latest release', 'Lihat yang baru di rilis terbaru')}</span></a>
        <h1>${t('Your world.', 'Duniamu.')}<br><em>${t('One Nova.', 'Satu Nova.')}</em></h1>
        <p class="lede">${t('Discover anime, movies, series, manga and music. Trade theories with friends in NChat, start a watch party or explore Nova World together.', 'Temukan anime, film, serial, manga, dan musik. Bahas episode terbaru bersama teman di NChat dan bergabung dengan klan di Nova World.')}</p>
        ${actions(t, true)}
        <p class="hero-meta"><span id="compatibility">Android</span><span id="hero-abi"></span> · <a href="${t('/id/', '/')}" lang="${t('id','en')}" hreflang="${t('id','en')}">${t('Bahasa Indonesia', 'Switch to English')}</a></p>
      </div>
      ${NovaDeviceMockup(t)}
    </div>
  </section>
  <div class="platforms"><ul class="wrap"><li><b>Anime</b> · ${t('Movies &amp; Series', 'Film &amp; Serial')}</li><li><b>Manga</b> · ${t('Comics', 'Komik')}</li><li><b>Nova Music</b></li><li><b>NChat</b> · ${t('Community', 'Komunitas')}</li><li><b>Nova World</b></li></ul></div>`;
}

export function NovaClosing(lang) {
  const t = locale(lang);
  return `<section class="closing"><div class="wrap">
    <h2>${t('Make it yours.', 'Pilih duniamu.')}</h2>
    <p>${t('Your next episode, chapter or song awaits.', 'Lanjutkan episode, bab, atau lagu favoritmu.')}</p>
    ${actions(t, false)}
  </div></section>`;
}
