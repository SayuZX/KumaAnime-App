const t = (en, id) => document.documentElement.lang === 'id' ? id : en;
export const names = {
  menu: t('Explore Nova', 'Jelajahi Nova'), music: 'Nova Music', home: t('Nova Home', 'Beranda Nova'),
  anime: t('Anime details', 'Detail anime'), video: t('Video player', 'Pemutar video'),
  reader: t('Manga reader', 'Pembaca manga'), chat: 'NChat', profile: t('Edit profile', 'Edit profil'), world: 'Nova World',
};
const media = {home:'sky', music:'cover-0', anime:'poster-0', video:'frame', reader:'manga-12', chat:'cover-1', profile:'poster-5', world:'world'};
const image = (src, alt = '') => `<img src="/img/${src}.webp" alt="${alt}" decoding="async">`;
const open = (name, label = names[name]) => `<button data-preview="${name}">${image(media[name])}<b>${label}</b></button>`;
const places = [['world', 'Sora'], ['aurelia', 'Aurelia'], ['plains', t('Grasslands', 'Padang rumput')]];
const messages = [t('Finished episode four?', 'Sudah selesai episode empat?'), t('That sky at the end…', 'Langit di akhir episode itu…')];
let saved = false, decoration = 0, currentPage = 0, place = 0;

const views = {
  menu: () => `<div class="app-menu">${Object.keys(media).map(key => open(key)).join('')}</div>`,
  home: () => `<div class="app-home"><button class="app-banner" data-preview="anime">${image('sky')}<b>Skybound</b></button>
    <p>${t('Pick up where you left off', 'Lanjutkan')}</p><div class="app-menu">${open('video','Fantasmagorie')}${open('reader','Hokusai Manga')}${open('music')}${open('world')}</div></div>`,
  anime: () => `<div class="app-detail">${image('poster-0')}<h3>Skybound</h3><p>${t('Adventure · Fantasy', 'Petualangan · Fantasi')}</p>
    <p>${t('A map of falling stars leads two friends to a city hidden above the clouds.', 'Sebuah peta bintang jatuh menuntun dua sahabat ke kota tersembunyi di atas awan.')}</p>
    <button class="app-action" data-action="save" aria-pressed="${saved}">${saveLabel()}</button></div>`,
  video: () => `<div class="app-detail film"><video playsinline controls muted preload="none" poster="/img/frame.webp" src="/img/fantasmagorie.mp4" aria-label="Fantasmagorie"></video>
    <h3>Fantasmagorie</h3><p>Émile Cohl · 1908</p><p>${t('Silent animation · 16-second excerpt', 'Animasi bisu · Cuplikan 16 detik')}</p></div>`,
  reader: () => `<div class="reader">${image(`manga-${[12,23,36][currentPage]}`, 'Hokusai Manga')}<div class="page-steps"><button data-action="prev" aria-label="${t('Previous page','Halaman sebelumnya')}" ${currentPage ? '' : 'disabled'}>‹</button><span>Hokusai · ${currentPage + 1}/3</span><button data-action="next" aria-label="${t('Next page','Halaman berikutnya')}" ${currentPage === 2 ? 'disabled' : ''}>›</button></div></div>`,
  chat: () => `<div class="demo-chat"><button class="chat-head" data-preview="profile">${image('poster-5')} Alya · NChat</button>
    <div class="messages" role="log" aria-label="${t('Sample chat', 'Contoh chat')}"></div>
    <form><input name="message" maxlength="160" autocomplete="off" placeholder="${t('Local preview only', 'Hanya demo lokal')}" aria-label="${t('Message', 'Pesan')}" required><button aria-label="${t('Send', 'Kirim')}">➜</button></form></div>`,
  profile: () => `<div class="profile-preview">${image(`cover-${[2,3,1][decoration]}`)}<div class="profile-face theme-${decoration}">${image('poster-5')}</div>
    <h3>Alya</h3><p>@alya · Nova Premium</p><p>${t('Avatar decoration', 'Dekorasi avatar')}</p>
    <div class="swatches">${['Violet','Amber','Ocean'].map((name, i)=>`<button class="theme-${i}" aria-label="${name}" data-action="theme" data-index="${i}" aria-pressed="${i===decoration}"></button>`).join('')}</div></div>`,
  world: () => `<div class="app-detail map">${image(...places[place])}<h3>${places[place][1]}</h3><p>${t('Atlas · Nova World', 'Atlas · Nova World')}</p>
    <button class="app-action" data-action="travel">${t('Next location', 'Lokasi berikutnya')} →</button></div>`,
};

function saveLabel() { return saved ? t('Saved to library', 'Tersimpan di pustaka') : t('+ Add to library', '+ Tambahkan ke pustaka'); }
function bubble(log, text) {
  const node = document.createElement('p');
  node.textContent = text;
  log.append(node);
  log.scrollTop = log.scrollHeight;
}

export function render(body, name, light) {
  body.innerHTML = views[name]();
  body.scrollTop = 0;
  const picture = body.querySelector('img');
  if (picture) light(picture);
  else if (name === 'video') {
    const poster = new Image();
    poster.src = body.querySelector('video').poster;
    light(poster);
  }
  if (name === 'chat') {
    const log = body.querySelector('.messages');
    messages.forEach(message => bubble(log, message));
    const form = body.querySelector('form');
    form.onsubmit = event => {
      event.preventDefault();
      const text = form.elements.message.value.trim();
      if (!text) return;
      messages.push(text);
      if (messages.length > 24) { messages.splice(2,1); log.children[2].remove(); }
      bubble(log, text);
      form.reset();
    };
  }
  body.onclick = event => {
    const button = event.target.closest('[data-action]');
    if (!button) return;
    switch (button.dataset.action) {
      case 'save':
        saved = !saved;
        button.setAttribute('aria-pressed', saved);
        button.textContent = saveLabel();
        return;
      case 'theme': decoration = Number(button.dataset.index); break;
      case 'travel': place = (place + 1) % places.length; break;
      case 'prev': currentPage--; break;
      case 'next': currentPage++; break;
    }
    render(body, name, light);
    if (!event.detail) {
      const active = body.querySelector(`[data-action="${button.dataset.action}"]${button.dataset.index ? `[data-index="${button.dataset.index}"]` : ''}:enabled`) ?? body.querySelector('button:enabled');
      active?.focus({preventScroll: true});
    }
  };
}
