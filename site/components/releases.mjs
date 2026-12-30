const publicReleases = 'https://github.com/SayuZX/KumaAnime-App/releases';

export function NovaDownloadCenter(lang) {
  const id = lang === 'id';
  return `<section class="section" id="download" aria-labelledby="download-title">
    <div class="wrap get">
      <div class="card android reveal">
        <h2 id="download-title">${id ? 'Unduh Nova untuk Android.' : 'Get Nova for Android.'}</h2>
        <p class="version" id="android-version" role="status">${id ? 'Aktifkan JavaScript untuk melihat APK dan kode SHA-256 terbaru.' : 'Enable JavaScript to see the latest APK and its SHA-256 checksum.'}</p>
        <div class="btn-row">
          <a class="btn btn-primary" href="#download" id="android-apk" data-latest-apk hidden><svg aria-hidden="true"><use href="#i-down"/></svg><span id="android-apk-label">${id ? 'Unduh APK' : 'Download the APK'}</span></a>
          <button class="btn btn-primary" type="button" id="release-retry" hidden>${id ? 'Coba lagi' : 'Try again'}</button>
          <a class="btn" id="patch-jump" href="#incremental" hidden>${id ? 'Cari patch' : 'Find a patch'}</a>
          <a class="btn" href="#whats-new">${id ? 'Catatan rilis' : 'Release notes'}</a>
        </div>
        <ol class="steps">
          <li><b>${id ? 'Pilih APK' : 'Choose an APK'}</b><span>${id ? 'Gunakan APK universal jika kamu tidak tahu jenis prosesor ponselmu.' : 'Choose the universal APK if you’re not sure which processor your phone uses.'}</span></li>
          <li><b>${id ? 'Izinkan pemasangan' : 'Allow the install'}</b><span>${id ? 'Buka file APK. Jika diminta, izinkan browser memasang aplikasi, lalu matikan lagi izin itu.' : 'Open the APK. If prompted, allow your browser to install apps, then turn that permission back off.'}</span></li>
          <li><b>${id ? 'Periksa pembaruan' : 'Check for updates'}</b><span>${id ? 'Buka Pengaturan → Pusat Pembaruan di Nova untuk memperbarui aplikasi dan paket Nova World.' : 'Open Settings → Update Center in Nova for app updates and Nova World packs.'}</span></li>
        </ol>
        <p class="small-print" id="android-requirements">${id ? 'Memerlukan Android 7.0 ke atas.' : 'Requires Android 7.0 or newer.'}</p>
      </div>
      <section class="patch-picker reveal" id="incremental" aria-labelledby="patch-title" hidden>
        <h3 id="patch-title">${id ? 'Patch inkremental' : 'Incremental patch'}</h3>
        <p>${id ? 'Pilih arsitektur APK yang terpasang, bukan sekadar jenis prosesor ponsel. Jika memasang Nova dari Google Play, perbarui lewat Google Play.' : 'Match the APK you installed, not just your phone’s processor. If you got Nova from Google Play, update through Google Play.'}</p>
        <div class="patch-inputs">
          <label>${id ? 'Arsitektur APK' : 'APK architecture'}<select id="patch-abi"></select></label>
          <label>${id ? 'Versi Nova saat ini' : 'Your current Nova version'}<select id="patch-version"></select></label>
        </div>
        <p id="patch-status" role="status"></p>
        <div class="btn-row" id="patch-options"></div>
        <div id="checksums"></div>
        <details id="patch-guide">
          <summary>${id ? 'Cara memasang patch lokal' : 'How to install a local patch'}</summary>
          <ol>
            <li>${id ? 'Gunakan APK tunggal dari situs Nova. Jika menu Pasang patch lokal belum ada, pasang APK lengkap terbaru tanpa menghapus Nova. Untuk paket terpisah, gunakan Pusat Pembaruan.' : 'Use a single APK from the Nova website. If you don’t see Install local patch, install the latest full APK over Nova. For split packages, use Update Center.'}</li>
            <li>${id ? 'Cocokkan versi dan nomor build, lalu unduh file .patch. Buka Pengaturan → Pusat Pembaruan → Pasang patch lokal dan pilih file itu.' : 'Match the version and build number, then download the .patch file. In Nova, go to Settings → Update Center → Install local patch and select the file.'}</li>
            <li>${id ? 'Periksa versi tujuan dan pilih Terapkan patch. Nova memeriksa tanda tangan dan SHA-256 sebelum membuka pemasang Android. Konfirmasikan pembaruan di sana.' : 'Check the target version and choose Apply patch. Nova checks the signature and SHA-256 before opening the Android installer. Confirm the update there.'}</li>
          </ol>
        </details>
        <details id="apk-archive" hidden>
          <summary>${id ? 'APK rilis sebelumnya' : 'Previous full APKs'}</summary>
          <p>${id ? 'Android mungkin menolak versi lama. Jangan hapus Nova untuk menurunkan versi karena data lokal akan hilang.' : 'Android may block downgrades. Don’t uninstall Nova to downgrade: that would erase local data.'}</p>
          <ul class="elsewhere" id="previous-apks"></ul>
        </details>
      </section>
      <ul class="elsewhere reveal" id="everywhere" hidden></ul>
    </div>
  </section>`;
}

export function NovaReleaseNotes(lang) {
  const id = lang === 'id';
  return `<section class="section" id="whats-new" aria-labelledby="new-title">
    <div class="wrap duo">
      <div class="card t-coral reveal">
        <h2 id="new-title">${id ? 'Yang baru' : 'What’s new'}</h2>
        <p class="intro" id="rel-intro">${id ? 'Lihat catatan rilis di GitHub atau aktifkan JavaScript untuk membacanya di sini.' : 'Read the release notes on GitHub or enable JavaScript to see them here.'}</p>
        <div class="releases" id="rel-list" aria-live="polite"></div>
        <p class="rel-foot" id="rel-source"><a href="${publicReleases}">${id ? 'Lihat rilis publik di GitHub' : 'See public releases on GitHub'}</a></p>
      </div>
      <div class="card open reveal">
        <h2 id="open-title">${id ? 'Butuh bantuan?' : 'Need a hand?'}</h2>
        <p>${id ? 'Belum tahu APK yang cocok, atau mengalami kendala saat memperbarui Nova? Baca jawaban atas pertanyaan umum atau hubungi kami.' : 'Not sure which APK to install, or having trouble updating Nova? Check the frequently asked questions or get in touch.'}</p>
        <div class="btn-row">
          <a class="btn btn-sm" href="#faq">${id ? 'Tanya jawab' : 'Read the FAQ'}</a>
          <a class="btn btn-sm" href="${id ? '/id' : ''}/support/">${id ? 'Hubungi kami' : 'Get support'}</a>
        </div>
      </div>
    </div>
  </section>`;
}
