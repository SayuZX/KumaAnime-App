import {icon, locale, repository, route} from './layout.mjs';

export function releasePages(lang) {
  const t = locale(lang);
  return {
    download: {
      title: t('Download Nova', 'Unduh Nova'),
      description: t('Get the latest Nova app for your device and find out how to install Nova World.', 'Unduh Nova untuk perangkatmu dan lihat cara memasang Nova World.'),
      release: download,
    },
    updates: {
      title: t('What’s new', 'Yang baru'),
      description: t('Read the release notes and find an update for your installed version of Nova.', 'Baca catatan rilis dan cari pembaruan untuk versi Nova yang kamu pakai.'),
      release: updates,
    },
  };
}

function feedback(t) {
  return `<div class="feed-status">
    <p id="feed-message" role="status"></p>
    <button class="btn btn-sm" type="button" id="release-retry" hidden>${t('Try again', 'Coba lagi')}</button>
    <noscript><a href="${repository}/releases">${t('Open releases on GitHub', 'Lihat rilis di GitHub')}</a></noscript>
  </div>`;
}

function download(lang) {
  const t = locale(lang);
  const steps = [
    [t('Choose your APK', 'Pilih APK'), t('Match your phone’s processor. Choose Universal if available and you’re unsure.', 'Sesuaikan dengan prosesor ponselmu. Jika ragu, pilih Universal bila tersedia.')],
    [t('Open the file', 'Buka berkas'), t('Open the APK in Downloads. Allow installation from your browser if Android asks.', 'Buka APK di folder Unduhan. Izinkan pemasangan dari browser jika diminta.')],
    [t('Install Nova', 'Pasang Nova'), t('Tap Install or Update. Keep your existing app and its data.', 'Ketuk Pasang atau Perbarui. Jangan hapus aplikasi atau datanya.')],
  ];
  return `<div class="wrap download-view">
    <section class="download-lead" aria-labelledby="download-title">
      <div class="app-copy">
        <h1 id="download-title">${t('Download', 'Unduh')} <em>Nova.</em></h1>
        ${feedback(t)}
        <p class="release-byline" id="android-version" hidden></p>
        <div id="app-actions" hidden>
          <label id="architecture-choice" hidden>${t('Android package', 'Paket Android')}<select id="download-abi"></select></label>
          <div class="btn-row">
            <a class="btn btn-primary" id="android-apk" hidden>${icon('down')}<span id="android-apk-label"></span></a>
            <a class="btn" id="patch-jump" href="${route(lang, 'updates')}#incremental" hidden>${t('Update my app', 'Perbarui aplikasi')}${icon('next')}</a>
          </div>
          <p id="android-requirements"></p>
          <details class="file-info"><summary>${t('File details', 'Detail berkas')}</summary><div id="file-details"></div></details>
        </div>
        <ul class="platform-rows" id="everywhere" hidden></ul>
      </div>
      <div class="app-art" aria-hidden="true"><img src="/img/icon-512.png" width="512" height="512" alt=""></div>
    </section>
    <div class="installation-grid">
      <section class="install-guide" aria-labelledby="guide-title" hidden>
        <h2 id="guide-title">${t('Install on Android', 'Pasang di Android')}</h2>
        <ol class="steps">${steps.map(([label, text]) => `<li><strong>${label}</strong><span>${text}</span></li>`).join('')}</ol>
        <a class="help-link" href="${route(lang, 'support/')}">${t('Installation help', 'Bantuan pemasangan')}${icon('next')}</a>
      </section>
      <section class="world-pack" id="nova-world" aria-labelledby="pack-title">
        <img src="/img/world.webp" srcset="/img/world-small.webp 480w, /img/world.webp 878w" sizes="(max-width: 780px) 100vw, 520px" width="878" height="666" alt="">
        <div><h2 id="pack-title">Nova World</h2>
          <p>${t('Maps and game assets download inside Nova, separately from the app. HD textures are optional.', 'Peta dan aset game diunduh terpisah di dalam Nova. Tekstur HD bersifat opsional.')}</p>
          <p id="world-size" hidden></p>
          <details><summary>${t('How to get Nova World', 'Cara mengunduh Nova World')}</summary>
            <p>${t('Open Nova → Settings → Update Center → Nova World. Choose your graphics quality, then select Download to play.', 'Buka Nova → Pengaturan → Pusat Pembaruan → Nova World. Pilih kualitas grafis, lalu ketuk Unduh untuk bermain.')}</p>
            <p id="world-version" hidden></p>
          </details>
        </div>
      </section>
    </div>
  </div>`;
}

function updates(lang) {
  const t = locale(lang);
  return `<div class="wrap updates-view">
    <div class="updates-heading">
      <h1>${t('What’s', 'Yang')} <em>${t('new.', 'baru.')}</em></h1>
      <a href="#incremental" class="help-link mobile-update" hidden>${t('Find a patch', 'Cari patch')}${icon('down')}</a>
      <a href="${route(lang, 'download')}" class="help-link">${t('Get the full app', 'Aplikasi lengkap')}${icon('next')}</a>
    </div>
    ${feedback(t)}
    <div class="updates-grid">
      <section aria-label="${t('Release history', 'Riwayat rilis')}">
        <div class="releases" id="rel-list" aria-live="polite"></div>
        <a class="help-link" href="${repository}/releases">${t('All releases on GitHub', 'Semua rilis di GitHub')}${icon('next')}</a>
      </section>
      <aside class="patch-picker" id="incremental" aria-labelledby="patch-title" hidden>
        <h2 id="patch-title">${t('Update Nova', 'Perbarui Nova')}</h2>
        <p>${t('Choose the APK and version you installed to check for a compatible .patch file.', 'Pilih APK dan versi yang terpasang untuk mencari berkas .patch yang cocok.')}</p>
        <div class="patch-inputs">
          <label>${t('APK architecture', 'Arsitektur APK')}<select id="patch-abi"></select></label>
          <label>${t('Installed version', 'Versi terpasang')}<select id="patch-version"></select></label>
        </div>
        <p id="patch-status" role="status"></p>
        <div class="btn-row" id="patch-options"></div>
        <details id="patch-guide">
          <summary>${t('Install a local update', 'Pasang pembaruan lokal')}</summary>
          <ol>
            <li>${t('In Nova, open Settings → Update Center → Install local patch.', 'Di Nova, buka Pengaturan → Pusat Pembaruan → Pasang patch lokal.')}</li>
            <li>${t('Select the file, check the target version and tap Apply. Confirm if Android asks.', 'Pilih berkas, periksa versi tujuan, lalu ketuk Terapkan. Konfirmasi jika diminta Android.')}</li>
          </ol>
          <p>${t('If you installed Nova from Google Play, update through Google Play.', 'Jika Nova dipasang dari Google Play, perbarui lewat Google Play.')}</p>
        </details>
        <details><summary>${t('Verify files', 'Verifikasi berkas')}</summary><div id="checksums"></div></details>
        <details id="apk-archive" hidden>
          <summary>${t('Previous full APKs', 'APK rilis sebelumnya')}</summary>
          <p>${t('Android may block older versions. Do not uninstall Nova or clear your data.', 'Android dapat menolak versi lama. Jangan hapus Nova atau datanya.')}</p>
          <ul class="platform-rows" id="previous-apks"></ul>
        </details>
      </aside>
    </div>
  </div>`;
}
