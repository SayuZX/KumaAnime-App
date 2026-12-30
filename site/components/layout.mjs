export const repository = 'https://github.com/SayuZX/KumaAnime-App';
export const contact = 'mailto:pixelraihan77@gmail.com';
export const home = lang => lang === 'id' ? '/id/' : '/';
export const locale = lang => (english, indonesian) => lang === 'id' ? indonesian : english;
export const icon = name => `<svg aria-hidden="true"><use href="#i-${name}"/></svg>`;

const brand = lang => `<a class="brand" href="${home(lang)}"><img src="/img/nova.svg" width="32" height="32" alt="">Nova</a>`;

export function NovaSplashScreen(script) {
  return `<div id="splash" aria-hidden="true"><div class="smark"><div class="sglint"></div></div></div>
    <script src="${script}"></script>`;
}

function NovaGlassNavigation(lang, page) {
  const t = locale(lang);
  const path = page ? home(lang) : '';
  const links = [ ['features', t('Features', 'Fitur')], ['download', t('Download', 'Unduh')], ['explore', t('Explore', 'Jelajahi')], ['faq', 'FAQ'] ];
  return `<div class="wrap nav-in">
    <span class="glasslens" aria-hidden="true"></span>
    ${brand(lang)}
    <nav aria-label="${t('Main', 'Utama')}"><ul class="nav-links">
      ${links.map(([id, label]) => `<li${id === 'download' ? '' : ' class="opt"'}><a href="${path}#${id}">${label}</a></li>`).join('')}
    </ul></nav>
    <a class="btn btn-primary" href="${path}#download" data-latest-apk>${icon('down')}${t('Get Nova', 'Unduh Nova')}</a>
  </div>`;
}

export function NovaHeader(lang, page) {
  return `<div class="cursor-ring" id="cRing" aria-hidden="true"></div>
    <div class="cursor-dot" id="cDot" aria-hidden="true"></div>
    <a class="skip" href="#main">${locale(lang)('Skip to content', 'Ke konten utama')}</a>
    <header class="nav" id="nav">${NovaGlassNavigation(lang, page)}</header>`;
}

export function NovaFAQ(lang) {
  const t = locale(lang);
  const questions = [
    [t('Is Nova free?', 'Apakah Nova gratis?'), t('You can browse the catalog and build playlists for free. Some avatar decorations, profile effects and nameplates require Nova Premium or an individual unlock.', 'Kamu bisa menjelajahi katalog dan menyusun playlist secara gratis. Beberapa dekorasi avatar, efek profil, dan papan nama memerlukan Nova Premium atau akses terpisah.')],
    [t('Do I need an account?', 'Perlu membuat akun?'), t('You can keep watch history and playlists on this device without signing in. Sign in to chat, join a clan and use your profile across devices.', 'Riwayat tontonan dan playlist bisa disimpan di perangkat tanpa masuk. Masuk untuk mengobrol, bergabung dengan klan, dan memakai profil di perangkat lain.')],
    [t('Can I watch or read offline?', 'Bisa menonton atau membaca secara offline?'), t('Look for Download on a title. Only editions that allow an offline copy offer it. Find saved titles in Search or Storage.', 'Cari tombol Unduh di halaman judul. Tombol ini hanya tersedia jika penyedia mengizinkan salinan offline. Buka Pencarian atau Penyimpanan untuk melihat unduhanmu.')],
    [t('Which APK fits my phone?', 'APK mana yang cocok untuk ponsel saya?'), t('Match the APK to your phone’s processor. ARM64 is for 64-bit ARM devices. If several versions are listed and you’re unsure, choose Universal when available. Keep using Google Play if you installed Nova there.', 'Sesuaikan APK dengan prosesor ponsel. ARM64 untuk perangkat ARM 64-bit. Jika ragu, pilih Universal bila tersedia. Tetap gunakan Google Play jika kamu memasang Nova dari sana.')],
    [t('Where are the lyrics?', 'Di mana saya bisa melihat lirik?'), t('Expand the mini player in Nova Music. Open Lyrics or choose the Lyrics First layout. Synced lyrics depend on the track and source.', 'Buka pemutar mini di Nova Music. Pilih Lirik atau gunakan tampilan Lyrics First. Ketersediaan lirik tersinkron bergantung pada lagu dan sumbernya.')],
    [t('Does Nova World need a separate download?', 'Apakah Nova World perlu diunduh terpisah?'), t('The first time you open Nova World, Nova offers the required maps and resources. HD textures are optional. Manage these packs in Settings → Update Center.', 'Saat pertama kali membuka Nova World, Nova akan menawarkan peta dan sumber daya yang diperlukan. Tekstur HD bersifat opsional. Kelola paket dari Pengaturan → Pusat Pembaruan.')],
    [t('What does Nova store?', 'Data apa yang disimpan Nova?'), t('Watch progress and music playlists stay on your device. Account features such as chats use online services.', 'Progres tontonan dan playlist musik tersimpan di perangkat. Fitur akun seperti chat menggunakan layanan daring.') + ` <a href="${home(lang)}privacy/">${t('Read the privacy policy.', 'Baca kebijakan privasi.')}</a>`],
  ];
  return `<section class="section" id="faq" aria-labelledby="faq-title"><div class="wrap">
    <div class="section-head reveal"><h2 id="faq-title">${t('Questions, answered.', 'Pertanyaan umum.')}</h2></div>
    <div class="faq">${questions.map(([q, a]) => `<details><summary>${q}</summary><p>${a}</p></details>`).join('\n')}</div>
  </div></section>`;
}

export function NovaFooter(lang, page) {
  const t = locale(lang);
  const path = home(lang);
  const target = page ? path : '';
  const groups = [
    [t('App', 'Aplikasi'), [['#features', t('Features', 'Fitur')], ['#download', t('Download', 'Unduh')], ['#explore', t('Explore', 'Jelajahi')], ['#whats-new', t('What’s new', 'Yang baru')]]],
    ['Nova', [[`${path}policies/`, t('Privacy, Safety & Policies', 'Privasi, Keamanan & Kebijakan')], [`${path}privacy/`, t('Privacy policy', 'Kebijakan privasi')], [`${path}terms/`, t('Terms of service', 'Ketentuan layanan')], ['/source.zip', t('Website source', 'Kode situs')], ['/licenses/NOTICE.txt', t('Credits & licenses', 'Kredit & lisensi')]]],
    [t('Help', 'Bantuan'), [['#faq', 'FAQ'], [`${path}support/`, t('Contact & support', 'Hubungi kami')], [repository + '/issues', t('Report a problem', 'Laporkan masalah')]]],
  ];
  return `<footer class="footer"><div class="wrap">
    <div class="footer-grid"><div>${brand(lang)}
      <p>${t('Anime, films, comics, music and the friends you share them with.', 'Anime, film, komik, musik, dan teman untuk menikmatinya bersama.')}</p>
      <a class="language" lang="${t('id','en')}" hreflang="${t('id','en')}" href="${t('/id/', '/')}${page}">${t('Bahasa Indonesia', 'English')}</a></div>
      ${groups.map(([heading, links]) => `<div><h3>${heading}</h3><ul>${links.map(([url, label]) => `<li><a href="${url.startsWith('#') ? target : ''}${url}">${label}</a></li>`).join('')}</ul></div>`).join('\n')}
    </div>
    <div class="legal-row"><p class="legal">© Nova · Raihan Nugroho. ${t('Content and availability vary by provider. The interactive previews use sample profiles and silent demonstrations.', 'Konten dan ketersediaan berbeda menurut penyedia. Pratinjau interaktif menggunakan contoh profil dan demo tanpa suara.')}</p></div>
  </div></footer>`;
}
