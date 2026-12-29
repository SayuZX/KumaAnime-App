const locale = lang => (en, id) => lang === 'id' ? id : en;

const lyrics = [
  ['I write your name on the glass', 'Kutulis namamu di kaca bus'],
  ['Rain turns the ink to rivers', 'Hujan mengalirkan tinta'],
  ['You draw a boat on the last one', 'Kau gambar perahu di tepinya'],
  ['We sail it home on the night bus', 'Kita berlayar pulang naik bus malam'],
];

export function NovaLyricsAnimation(lang) {
  const t = locale(lang);
  const lines = lyrics.map(([en, id], row) => {
    const start = row * 2400;
    const words = t(en, id).split(' ');
    const line = words.map((word, index) =>
      `<span class="kw" style="--t:${start + index * 280}ms">${word}${index < words.length - 1 ? ' ' : ''}<i aria-hidden="true">${word}</i></span>`
    ).join('');
    return `<span class="kl" style="--l:${start}ms">${line}</span>`;
  });
  return `<p class="karaoke">${lines.join('\n')}</p>`;
}

// Miniature app artwork. A single local sprite keeps repeated interface glyphs small.
const glyphs = {
  back: 'M15 5l-7 7 7 7', down: 'M5 9l7 7 7-7', next: 'M9 5l7 7-7 7',
  more: 'M5 12h.1m6.9 0h.1m6.9 0h.1', plus: 'M5 12h14M12 5v14', check: 'M4 12l5 5L20 6',
  search: 'M16 16l5 5M18 10a8 8 0 1 1-16 0 8 8 0 0 1 16 0Z',
  play: 'M6 3l14 9-14 9Z', pause: 'M8 5v14M16 5v14', forward: 'M4 5l11 7-11 7ZM19 5v14',
  shuffle: 'M3 6h3c6 0 6 12 12 12h3m-3-3 3 3-3 3M3 18h3q2 0 4-3m4-6q2-3 4-3h3m-3-3 3 3-3 3',
  repeat: 'M3 11V8q0-3 3-3h14l-3-3m0 6 3-3M21 13v3q0 3-3 3H4l3-3m0 6-3-3',
  queue: 'M3 6h18M3 12h9M3 18h9m4-6 6 4-6 4Z',
  note: 'M9 16V5l12-3v11M9 16q0 5-4 5a3 3 0 0 1 0-6h4m12-2q0 5-4 5a3 3 0 0 1 0-6h4',
  heart: 'M12 21C-7 8 6-2 12 7c6-9 19 1 0 14Z',
  chat: 'M5 18C-1 12 3 3 12 3s13 9 7 15q-3 3-10 2l-6 1ZM8 12h.1m3.9 0h.1m3.9 0h.1',
  user: 'M4 21a8 7 0 0 1 16 0M16 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0Z',
  phone: 'M6 3H4q-3 0-1 6 4 10 13 12 5 1 5-2v-3l-6-2-2 2q-4-2-5-5l2-2-2-6Z',
  image: 'M5 3h14q2 0 2 2v14q0 2-2 2H5q-2 0-2-2V5q0-2 2-2ZM3 17l5-5 3 3 5-6 5 6M8 8h.1',
  sparkle: 'M10 4q1 8 8 9-7 1-8 9-1-8-8-9 7-1 8-9Zm9-3v6m-3-3h6',
  moon: 'M20 15A10 10 0 0 1 9 3a9 9 0 1 0 11 12Z',
  sun: 'M17 12a5 5 0 1 1-10 0 5 5 0 0 1 10 0ZM12 2v2m0 16v2M2 12h2m16 0h2M5 5l1 1m12 12 1 1M5 19l1-1M18 6l1-1',
  sliders: 'M3 5h5m4 0h9M3 12h11m4 0h3M3 19h5m4 0h9M8 3v4h4V3ZM14 10v4h4v-4ZM8 17v4h4v-4Z',
  bell: 'M3 18h18l-2-4q0-11-7-11T5 14ZM10 21h4',
  grid: 'M3 3h7v7H3ZM14 3h7v7h-7ZM3 14h7v7H3ZM14 14h7v7h-7Z',
  home: 'M2 11l10-9 10 9m-18-2v12h6v-7h4v7h6V9',
  book: 'M5 3h14v18l-7-5-7 5Z', movie: 'M3 5h18v14H3ZM10 9l5 3-5 3Z',
  clock: 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0ZM12 6v6l4 2',
  globe: 'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0ZM2 12h20M12 2q-9 10 0 20 9-10 0-20Z',
};

function sprite() {
  return `<svg aria-hidden="true" width="0" height="0" class="shot-sprite"><defs>${Object.entries(glyphs).map(([name, d]) =>
    `<symbol id="shot-${name}" viewBox="0 0 24 24"><path d="${d}"/></symbol>`).join('')}</defs></svg>`;
}

const icon = name => `<svg class="shot-icon shot-${name}"><use href="#shot-${name}"/></svg>`;
const art = (index, type = 'cover') => `<img loading="lazy" decoding="async" draggable="false" src="/img/${type}-${index}.webp" alt="">`;
const avatar = (index = 0) => `<span class="shot-avatar">${art(index, 'poster')}</span>`;
const titleBar = title => `<div class="shot-bar">${icon('back')}<b>${title}</b>${icon('more')}</div>`;
const tabs = (...labels) => `<div class="shot-tabs">${labels.map(text => `<b>${text}</b>`).join('')}${icon('down')}</div>`;
const heading = (title, extra = '') => `<div class="shot-heading">${title}<small>${extra}</small></div>`;
const row = (title, subtitle) => `<div class="shot-label"><b>${title}</b><small>${subtitle}</small></div>`;
const progress = '<div class="shot-progress"></div>';
const swatches = `<div class="shot-swatches">${['#afbafa', '#dea4ff', '#ff9fb8', '#ffb38b', '#ffe794', '#7de1c0', '#86d5ff'].map((color, i) => `<span style="--swatch:${color}">${i === 0 ? icon('check') : ''}</span>`).join('')}</div>`;

function player(t) {
  return `<div class="shot-player">
    <div class="shot-bar">${icon('down')}<b>${t('Now playing', 'Sedang diputar')}</b>${icon('more')}</div>
    <div class="shot-album">${art(0)}</div>
    <div class="shot-track">${row('Afterglow', 'Mira June')}${icon('heart')}</div>
    ${progress}<div class="shot-time">1:18 <span>3:42</span></div>
    <div class="shot-transport">${icon('shuffle')}${icon('forward')}<span>${icon('pause')}</span>${icon('forward')}${icon('repeat')}</div>
    <div class="shot-verse"><small>${icon('note')}${t('Lyrics', 'Lirik')}${icon('next')}</small>${t(...lyrics[0])}<b>${t(...lyrics[1])}</b></div>
    <div class="shot-queue">${icon('queue')}${t('Up next', 'Berikutnya')}${icon('next')}</div>
  </div>`;
}

function themes(t) {
  return `${titleBar(t('Appearance &amp; theme', 'Tampilan &amp; tema'))}
    <div class="shot-body">
      <div class="shot-theme-preview">${art(2)}<div>${row('Paper Lanterns', 'Mira June')}${icon('play')}</div></div>
      ${heading(t('Theme', 'Tema'))}
      <div class="shot-theme">${[['sun', t('Light', 'Terang')], ['moon', t('Dark', 'Gelap')], ['sparkle', 'AMOLED']].map(([glyph, label]) => `<span>${icon(glyph)}${label}</span>`).join('')}</div>
      ${heading(t('Accent color', 'Warna aksen'))}${swatches}
      ${heading(t('Typography', 'Tipografi'))}
      <div class="shot-panel"><div><b>Aa</b>${row('Font', t('System default', 'Bawaan sistem'))}${icon('next')}</div><div>${icon('sliders')}${row(t('Text size', 'Ukuran teks'), '100%')}${icon('next')}</div></div>
      ${heading(t('Motion', 'Gerakan'))}<div class="shot-panel"><div>${icon('sparkle')}${t('Animations', 'Animasi')}<span class="shot-toggle"></span></div></div>
    </div>`;
}

function profile(t) {
  return `${titleBar(t('View profile', 'Lihat profil'))}
    <div class="shot-banner">${art(1)}</div>
    <div class="shot-body shot-profile">
      ${avatar()}${row('Alya', '@alya')}
      <div class="shot-actions"><b>${icon('chat')}${t('Message', 'Pesan')}</b><span>${icon('user')}</span><span>${icon('phone')}</span><span>${icon('more')}</span></div>
      ${tabs(t('Overview', 'Ringkasan'), t('Board', 'Papan'), t('Wishlist', 'Impian'))}
      ${heading(t('About', 'Tentang'))}${t('I collect opening songs. Currently watching Skybound.', 'Kolektor lagu pembuka. Lagi nonton Skybound.')}
      ${heading('Level 12', '640 / 900 XP')}${progress}
      ${heading(t('Roles', 'Peran'))}<div class="shot-badges">${icon('user')}${t('Member', 'Anggota')}</div>
      ${heading(t('Badges', 'Lencana'))}<div class="shot-badges">${icon('heart')}${t('Supporter', 'Pendukung')}${icon('globe')}${t('Translator', 'Penerjemah')}</div>
      ${heading(t('Member since', 'Bergabung sejak'))}<div class="shot-badges">${icon('clock')}${t('June 2025', 'Juni 2025')}</div>
    </div>`;
}

const halo = n => `<div class="shot-halo halo-${n}">${avatar()}${icon('sparkle')}</div>`;
const apply = t => `<b class="shot-apply">${t('Apply', 'Terapkan')}</b>`;
function decorations(t) {
  return `${titleBar(t('Avatar decorations', 'Dekorasi avatar'))}
    <div class="shot-orbit">${halo(0)}${row('Alya', '@alya')}</div>
    <div class="shot-body">${heading(t('Your collection', 'Koleksimu'), '9')}
      <div class="shot-collection">${Array.from({ length: 9 }, (_, i) => `<span>${halo(i)}</span>`).join('')}</div>
    </div>${apply(t)}`;
}

function effects(t) {
  return `${titleBar(t('Profile effects', 'Efek profil'))}
    <div class="shot-body">
      <div class="shot-effect">${art(2)}<div class="shot-stars">${icon('sparkle').repeat(5)}</div>
        ${avatar()}${row('Alya', '@alya')}<span>${icon('note')} Afterglow · Mira June</span>
      </div>
      ${heading(t('Choose an effect', 'Pilih efek'))}
      <div class="shot-effects">${[2, 5, 4].map((cover, i) => `<span>${art(cover)}${icon(['sparkle', 'sun', 'moon'][i])}</span>`).join('')}</div>
      <div class="shot-preview-name">${row('Stardust', t('Profile effect', 'Efek profil'))}${icon('repeat')}</div>
    </div>${apply(t)}`;
}

function nameplates(t) {
  return `${titleBar(t('Nameplates', 'Papan nama'))}
    <div class="shot-body">${tabs(t('Friends', 'Teman'), t('Chats', 'Pesan'), t('Profile', 'Profil'))}
      <div class="shot-name"><span>${avatar()}${row('Alya', '@alya')}</span>${icon('chat')}</div>
      ${heading(t('Your collection', 'Koleksimu'))}
      <div class="shot-plates">${['Sunrise', 'Glass Ocean', 'Ember', 'Northern Lights', 'Violet Hour'].map((title, i) => `<div>${art([3, 1, 0, 4, 2][i])}<b>${title}</b>${i === 0 ? icon('check') : ''}</div>`).join('')}</div>
    </div>${apply(t)}`;
}

function thread(t, wallpaper) {
  return `<div class="shot-thread">
    <small>${t('Today', 'Hari ini')}</small>
    <div>${t('Did you see the new episode?', 'Sudah nonton episode baru?')}<small>19:42</small></div>
    <div class="shot-reply">${t('That ending!', 'Akhirnya itu, lho!')}<small>19:43</small></div>
    ${wallpaper ? `<div>${t('I found the song', 'Ketemu lagunya')}<div class="shot-share">${art(0)}${row('Afterglow', 'Mira June')}${icon('play')}</div><small>19:45</small></div>` : ''}
    <div class="shot-reply">${t('Watch together tomorrow?', 'Besok nonton bareng?')}<small>19:46</small></div>
    <div>${t('Same time?', 'Jam yang sama?')}<small>19:47</small></div>
  </div>`;
}

function wallpaper(t) {
  return `<div class="shot-wallpaper">${art(4)}
    <div class="shot-bar">${icon('back')}${avatar(1)}${row('Kai', 'Online')}${icon('phone')}${icon('more')}</div>
    ${thread(t, true)}<div class="shot-message">${icon('plus')}${t('Message', 'Pesan')}${icon('image')}</div>
  </div>`;
}

function bubbles(t) {
  return `${titleBar(t('Chat appearance', 'Tampilan chat'))}
    <div class="shot-body">${thread(t, false)}
      ${heading(t('Bubble style', 'Gaya gelembung'))}
      <div class="shot-bubbles"><span></span><span></span><span></span></div>
      ${heading(t('Message color', 'Warna pesan'))}${swatches}
      ${heading(t('Corner radius', 'Sudut gelembung'), '18')}${progress}
    </div>${apply(t)}`;
}

function figure([draw, title, caption], t) {
  return `<figure><div class="screen nova-shot" aria-hidden="true"><div class="shot">${draw(t)}</div></div><figcaption><b>${title}</b>${caption}</figcaption></figure>`;
}

export function NovaGallery(lang) {
  const t = locale(lang);
  const examples = [
    [player, t('Music Player Styles', 'Gaya Pemutar Musik'), t('Seven layouts, from Classic to Vinyl', 'Tujuh gaya, dari Classic hingga Vinyl')],
    [themes, t('Custom Themes', 'Tema Kustom'), t('Set the colors and font', 'Pilih warna dan jenis huruf')],
    [profile, t('Profile Banners', 'Banner Profil'), t('Crop a photo for your profile', 'Potong foto untuk profilmu')],
    [decorations, t('Avatar Decorations', 'Dekorasi Avatar'), t('Frame your profile photo', 'Bingkai foto profilmu')],
    [effects, t('Profile Effects', 'Efek Profil'), t('A little motion on your profile', 'Sentuhan animasi di profilmu')],
    [nameplates, t('Nameplates', 'Papan Nama'), t('Stand out in the friends list', 'Tampil beda di daftar teman')],
    [wallpaper, t('Chat Wallpapers', 'Wallpaper Chat'), t('A different photo for each chat', 'Foto berbeda untuk setiap chat')],
    [bubbles, t('Bubble Styles', 'Gaya Gelembung'), t('Shape and color your messages', 'Atur bentuk dan warna pesan')],
  ];
  const control = (key, label) => `<button type="button" class="rail-btn" id="looks${key}" aria-label="${label}" aria-controls="looksRail"${key === 'Prev' ? ' disabled' : ''}><svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><use href="#i-${key.toLowerCase()}"/></svg></button>`;
  return `<section class="section" id="personalization" aria-labelledby="looks-title">
    <div class="wrap">
      <div class="section-head reveal looks-head">
        <div>
          <h2 id="looks-title">${t('Make Nova yours.', 'Nova, sesuai gayamu.')}</h2>
          <p>${t('Choose a player layout and give each chat its own look. Some profile styles need premium access.', 'Pilih tampilan pemutar musik dan bedakan gaya tiap chat. Beberapa gaya profil memerlukan akses premium.')}</p>
        </div>
        <div class="rail-nav" hidden>
          ${control('Prev', t('Previous style', 'Gaya sebelumnya'))}
          ${control('Next', t('Next style', 'Gaya berikutnya'))}
        </div>
      </div>
    </div>
    <div class="looks" id="looksRail" tabindex="0" role="group" aria-label="${t('Nova styles. Scroll sideways for more.', 'Gaya Nova. Geser ke samping untuk melihat lainnya.')}">
      ${examples.map(example => figure(example, t)).join('\n')}
    </div>
  </section>`;
}

function dock(t, selected) {
  const names = [t('Home', 'Beranda'), t('Latest', 'Terbaru'), t('Music', 'Musik'), t('Library', 'Pustaka'), t('Chats', 'Pesan')];
  return `<div class="shot-dock">${['home', 'clock', 'note', 'book', 'chat'].map((glyph, i) => `<span${i === selected ? ' class="shot-selected"' : ''}>${icon(glyph)}${names[i]}</span>`).join('')}</div>`;
}
const search = label => `<div class="shot-search">${icon('search')}${label}</div>`;
const mediaRow = (index, title, subtitle, type = 'cover') => `<div class="shot-media">${art(index, type)}${row(title, subtitle)}${icon('next')}</div>`;

function watch(t) {
  const shortcuts = [t('Movies', 'Film'), 'Genre', t('Music', 'Musik'), t('News', 'Berita'), 'Indonesia', 'English', 'Request', 'Nova World'];
  return `<div class="shot-body shot-watch">
    <div class="shot-welcome">${avatar()}<span><small>${t('Good evening', 'Selamat malam')}</small><b>Alya</b></span>${icon('bell')}${icon('sliders')}</div>
    ${search(t('Find your next anime', 'Cari anime berikutnya'))}
    <div class="shot-feature">${art(0, 'poster')}<span><small>${t('Trending', 'Sedang tren')} · 8.5</small><b>Skybound</b><small>${t('Adventure · Fantasy', 'Petualangan · Fantasi')}</small></span>${icon('plus')}</div>
    <div class="shot-shortcuts">${['movie', 'grid', 'note', 'queue', 'globe', 'globe', 'plus', 'sparkle'].map((glyph, i) => `<span>${icon(glyph)}${shortcuts[i]}</span>`).join('')}</div>
    ${heading(t('Continue watching', 'Lanjut menonton'), t('See all', 'Lihat semua'))}
    <div class="shot-panel">${mediaRow(1, 'The Wind Atlas', 'Episode 11 / 26', 'poster')}</div>
    ${heading(t('New episodes', 'Episode baru'))}${mediaRow(2, 'A Distant Shore', 'Episode 3', 'poster')}
  </div>${dock(t, 0)}`;
}

function read(t) {
  return `${titleBar(t('Library', 'Pustaka'))}
    <div class="shot-body shot-read">
      ${search(t('Search your library', 'Cari di pustaka'))}
      ${tabs(t('Reading', 'Bacaan'), t('Watching', 'Tontonan'), t('Saved', 'Disimpan'))}
      ${heading(t('Continue reading', 'Lanjut membaca'))}
      <div class="shot-reading">${art(3, 'poster')}<div>${row('Sunfall', t('Chapter 8 · Page 12', 'Bab 8 · Halaman 12'))}${progress}<b>${t('Read', 'Baca')}${icon('next')}</b></div></div>
      ${heading(t('Reading list', 'Daftar bacaan'), t('See all', 'Lihat semua'))}
      <div class="shot-books">${['Ink &amp; Air', 'North Star', 'The Well', 'June Rain', 'Blue Sky', 'Far Away'].map((title, i) => `<span>${art([4, 5, 2, 1, 0, 3][i], 'poster')}<b>${title}</b></span>`).join('')}</div>
    </div>${dock(t, 3)}`;
}

function listen(t) {
  return `<div class="shot-body shot-listen">
    <div class="shot-bar"><b>${t('Good evening', 'Selamat malam')}</b>${icon('movie')}${icon('sliders')}</div>
    ${search(t('Songs, artists or playlists', 'Lagu, artis, atau playlist'))}
    ${tabs(t('For you', 'Untukmu'), t('Explore', 'Jelajahi'), 'Playlist')}
    ${heading(t('Continue listening', 'Lanjut mendengarkan'))}
    <div class="shot-now">${art(0)}<div>${row('Afterglow', '1:18 / 3:42')}${progress}</div>${icon('play')}</div>
    ${heading(t('Recently played', 'Baru diputar'))}
    <div class="shot-records">${[[1, 'Blue Horizon', 'Summer Club'], [2, 'Paper Lanterns', 'Mira June'], [3, 'Night Train', 'City Signals']].map(([index, name, artist]) => `<div>${art(index)}${row(name, artist)}</div>`).join('')}</div>
    ${heading(t('Trending', 'Sedang tren'), 'Audius')}
    <div class="shot-panel">${mediaRow(4, 'Better in Blue', 'Kite House · 3:12')}</div>
    ${heading(t('Your library', 'Pustakamu'), icon('plus'))}
    <div class="shot-library">${icon('heart')}${icon('clock')}${icon('queue')}</div>
    <div class="shot-now shot-mini">${art(0)}${row('Afterglow', 'Mira June')}${icon('play')}${icon('down')}</div>
  </div>`;
}

function entertainment(t) {
  const examples = [
    [watch, t('Anime, Movies &amp; Series', 'Anime, Film &amp; Serial'), t('Browse the catalog, follow a series for new episode alerts and pick up where you left off, even after closing the app.', 'Jelajahi katalog, ikuti serial favorit untuk menerima notifikasi episode baru, lalu lanjutkan dari posisi terakhir.')],
    [read, t('Manga &amp; Comics', 'Manga &amp; Komik'), t('Keep a reading list and get alerts when a title you follow has a new release.', 'Simpan daftar bacaan dan dapatkan notifikasi saat judul yang kamu ikuti merilis bab baru.')],
    [listen, t('Music &amp; Playlists', 'Musik &amp; Playlist'), t('Search by artist or song, save a playlist on your device and line up the next track.', 'Cari artis atau lagu, simpan playlist di perangkatmu, lalu atur urutan pemutaran.')],
  ];
  return `<section class="section" id="explore" aria-labelledby="more-title">
    <div class="wrap">
      <div class="section-head reveal">
        <h2 id="more-title">${t('What’s next after the credits?', 'Setelah episode terakhir, lanjut apa?')}</h2>
        <p>${t('Read the manga or find the opening song.', 'Baca manganya atau cari lagu pembukanya.')}</p>
      </div>
      <div class="trio">${examples.map(example => figure(example, t)).join('\n')}</div>
    </div>
  </section>`;
}

function nchat(t) {
  const specs = [
    [t('Private messages', 'Pesan pribadi'), t('Swipe to reply or hold a message to react.', 'Geser untuk membalas atau tekan lama pesan untuk memberi reaksi.')],
    [t('Group chats', 'Chat grup'), t('Invite friends with a link or a QR code.', 'Undang teman lewat tautan atau kode QR.')],
    [t('Communities', 'Komunitas'), t('Join a channel, follow a thread or plan a watch party.', 'Gabung ke kanal, ikuti diskusi, atau jadwalkan nonton bareng.')],
    [t('Clans', 'Klan'), t('Finish episodes and clan missions to earn XP and supplies.', 'Tuntaskan episode dan misi klan untuk mengumpulkan XP dan persediaan.')],
    [t('Voice &amp; video calls', 'Panggilan suara &amp; video'), t('Start a call from a profile or call back from your history.', 'Telepon teman dari profilnya atau hubungi lagi lewat riwayat panggilan.')],
    [t('Media sharing', 'Berbagi media'), t('Find photos, files and links again in the chat details.', 'Temukan kembali foto, file, dan tautan di info chat.')],
  ];
  const chips = [t('Pinned chats', 'Chat tersemat'), t('Favorites', 'Favorit'), t('Folders', 'Folder'), t('Reactions', 'Reaksi'), t('Archives', 'Arsip'), t('Invitations', 'Undangan'), t('Shared files', 'File bersama'), t('Event boards', 'Papan acara'), t('Watch parties', 'Nonton bareng'), t('Listening parties', 'Dengar bareng'), t('Device lock', 'Kunci perangkat'), t('Custom alerts', 'Notifikasi khusus')];
  return `<section class="section" id="nchat" aria-labelledby="nchat-title">
    <div class="wrap">
      <div class="sound">
        <div class="reveal">
          <h2 id="nchat-title">${t('Talk it over in NChat.', 'Bahas di NChat.')}</h2>
          <p>${t('Send a theory to a friend or bring the whole group together for the next episode.', 'Kirim teorimu ke teman atau ajak satu grup nonton episode berikutnya.')}</p>
        </div>
        <dl class="specs reveal">${specs.map(([term, details]) => `<div><dt>${term}</dt><dd>${details}</dd></div>`).join('\n')}</dl>
      </div>
      <ul class="chips" aria-label="${t('More in NChat', 'Lainnya di NChat')}">${chips.map(label => `<li><b>${label}</b></li>`).join('')}</ul>
    </div>
  </section>`;
}

function world(t) {
  return `<section class="section" id="world" aria-labelledby="world-title">
    <div class="wrap">
      <div class="card world reveal">
        <img src="/img/world.webp" srcset="/img/world-small.webp 480w, /img/world.webp 878w" sizes="(max-width: 900px) 150px, 240px" width="878" height="666" loading="lazy" decoding="async" alt="${t('An adventurer in Nova World.', 'Petualang di Nova World.')}">
        <div>
          <h2 id="world-title">${t('Step into Nova World.', 'Masuki Nova World.')}</h2>
          <p>${t('Explore the open world, mark places on your atlas and complete daily quests. Join your NChat clan in the guild hall at Aurelia.', 'Jelajahi dunia terbuka, tandai lokasi di atlas, dan selesaikan misi harian. Temui klan NChat-mu di aula guild Aurelia.')}
            <small class="world-development">${t('In development: crafting and building.', 'Dalam pengembangan: membuat barang dan membangun.')}</small>
          </p>
          <div class="btn-row">
            <a class="btn btn-primary" href="#download">${t('Download Nova', 'Unduh Nova')}</a>
            <a class="btn" href="#hero" data-preview="world">${t('Preview world', 'Pratinjau dunia')}</a>
          </div>
        </div>
      </div>
    </div>
  </section>`;
}

export function NovaFeatureShowcase(lang) {
  const t = locale(lang);
  return `<section class="section" id="features" aria-labelledby="features-title">
    <div class="wrap chapter">
      ${sprite()}
      ${NovaLyricsAnimation(lang)}
      <div class="chapter-copy reveal">
        <h2 id="features-title">${t('Sing along with Nova Music.', 'Nyanyi bareng Nova Music.')}</h2>
        <p>${t('Open the player to follow synced lyrics when available. Choose Lyrics First to give the words more room.', 'Buka pemutar untuk mengikuti lirik tersinkron jika tersedia. Pilih Lyrics First agar lirik tampil lebih besar.')}</p>
        <ul class="sources" aria-label="${t('Music features', 'Fitur musik')}"><li>Audius</li><li>YouTube</li><li>Lyrics First</li><li>${t('Queue', 'Antrean')}</li><li>${t('Playlists', 'Playlist')}</li></ul>
      </div>
    </div>
  </section>
  ${NovaGallery(lang)}
  ${entertainment(t)}
  ${nchat(t)}
  ${world(t)}`;
}
