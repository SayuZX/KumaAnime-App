const byId = id => document.getElementById(id);
const indonesian = document.documentElement.lang.startsWith('id');
const t = (en, id) => indonesian ? id : en;
const locale = t('en-GB', 'id-ID');
const dates = new Intl.DateTimeFormat(locale, {dateStyle: 'medium', timeZone: 'UTC'});
const sizes = new Intl.NumberFormat(locale, {minimumFractionDigits: 1, maximumFractionDigits: 1});
const mb = bytes => `${sizes.format(bytes / 1_000_000)} MB`;
const github = 'https://github.com/SayuZX/KumaAnime-App/releases';
const architectures = new Map([
  ['universal', 'Universal'], ['arm64-v8a', 'ARM64'], ['armeabi-v7a', 'ARMv7'], ['x86_64', 'x86_64'],
]);
const novaVersion = version => typeof version === 'string' && /^(?:[5-9]|[1-9]\d{1,3})\.\d{1,4}\.\d{6}\.\d{2}$/.test(version);
const validSize = size => Number.isSafeInteger(size) && size > 4;

function element(name, className, text) {
  const node = document.createElement(name);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

function link(url, text, className) {
  const node = element('a', className, text);
  node.href = url;
  return node;
}

function validApk(file) {
  return architectures.has(file?.architecture) && typeof file.sha256 === 'string' && /^[a-f0-9]{64}$/.test(file.sha256) &&
    file.url === `https://ai.axiomcreative.xyz/nova-api/updates/files/stable/${file.sha256}` &&
    /^[1-9]\d{0,9}$/.test(file.buildNumber) && validSize(file.size);
}

function apkLink(anchor, version, file) {
  anchor.href = `/apk/${file.sha256}.apk`;
  anchor.download = `Nova-${version}-${file.architecture}.apk`;
  anchor.hidden = false;
}

function platform(title, description, button) {
  const row = element('li');
  const actions = element('div', 'btn-row');
  actions.append(button);
  row.append(element('h3', '', title), element('p', '', description), actions);
  return row;
}

function platforms(release, apks) {
  const {version, windows, ios} = release;
  const rows = byId('everywhere');
  for (const file of apks) {
    const name = architectures.get(file.architecture);
    const button = element('a', 'btn btn-sm', `${t('Download', 'Unduh')} ${name}`);
    apkLink(button, version, file);
    const arch = file.architecture === 'universal' ? t('All supported processors', 'Semua prosesor yang didukung') : file.architecture;
    const row = platform(`${name} APK`, `${arch} · Build ${file.buildNumber} · ${mb(file.size)}`, button);
    const checksum = element('p', 'note', 'SHA-256');
    checksum.append(element('code', '', file.sha256));
    row.append(checksum);
    rows.append(row);
  }
  if (windows && windows.url === `${github}/download/v${version}/Nova-${version}-Installer.exe` && validSize(windows.size)) {
    rows.append(platform('Windows', `Nova ${version} · x64 · ${mb(windows.size)}`,
      link(windows.url, t('Download for Windows', 'Unduh untuk Windows'), 'btn btn-sm')));
  }
  if (ios && novaVersion(ios.version) && typeof ios.url === 'string' &&
    ((ios.distribution === 'appstore' && /^https:\/\/apps\.apple\.com\/(?:[a-z]{2}\/)?app\/(?:[\w.%~-]+\/)?id\d+$/.test(ios.url)) ||
     (ios.distribution === 'testflight' && /^https:\/\/testflight\.apple\.com\/join\/[A-Za-z0-9]+$/.test(ios.url)))) {
    rows.append(platform('iOS', `Nova ${ios.version} · Build ${ios.buildNumber}`,
      link(ios.url, ios.distribution === 'appstore' ? 'App Store' : 'TestFlight', 'btn btn-sm')));
  }
  rows.hidden = !rows.childElementCount;
}

// Preserve the publisher's wording for changes without an approved translation.
const translations = new Map([
  ['Update Center tersedia dari Pengaturan dan Tentang Nova.', 'Open Update Center from Settings or About Nova.'],
  ['Nova World diunduh saat pertama kali dimainkan. Tekstur HD tetap opsional.', 'Nova World downloads on first play. HD textures remain optional.'],
  ['Unduhan mendukung jeda, lanjutkan, dan pemulihan setelah koneksi terputus.', 'Pause and resume downloads, even after losing your connection.'],
  ['Paket diperiksa dengan tanda tangan digital dan SHA-256 sebelum diaktifkan.', 'Nova verifies digital signatures and SHA-256 checksums before activating packs.'],
  ['Untuk Android ARM64. Pasang sebagai pembaruan tanpa menghapus Nova sebelumnya. Pengguna Google Play harus menggunakan distribusi Google Play.', 'For Android ARM64. Install over your current Nova app. If you installed it from Google Play, update through Google Play.'],
]);
function noteLines(notes) {
  return notes.split(/\r?\n/).map(line => line.trim().replace(/^[-*•]\s+/, '').replace(/\s+\([a-f\d]{7,40}\)$/, ''))
    .filter(line => line && !/^Nova \d+(?:\.\d+)+ · Stable$/i.test(line))
    .map(line => indonesian ? line : translations.get(line) ?? line);
}

function notesList(lines) {
  const list = element('ul');
  for (const line of lines) list.append(element('li', '', line));
  return list;
}

function releaseRow(release, latest, universal) {
  const {version, legacy, releaseDate, notes, url} = release;
  const row = element('article', 'rel');
  const title = element('div', 'ver');
  const badge = element('b', '', legacy ? `Kuma Anime ${version}` : `v${version}`);
  if (latest) badge.append(element('span', 'new', t('Latest', 'Terbaru')));
  const date = element('time', '', dates.format(new Date(releaseDate)));
  date.dateTime = releaseDate;
  title.append(badge, date);
  const body = element('div', 'notes');
  const lines = noteLines(notes);
  if (legacy) body.append(element('h3', '', t('Legacy release', 'Rilis lama')));
  if (lines.length) body.append(notesList(lines.slice(0, 4)));
  else body.append(element('p', '', t('No changes were listed for this release.', 'Tidak ada catatan perubahan untuk rilis ini.')));
  row.append(title, body);
  if (lines.length > 4) {
    const more = element('details');
    more.append(element('summary', '', t('More changes', 'Perubahan lainnya')), notesList(lines.slice(4)));
    row.append(more);
  }
  const side = element('div', 'side');
  if (universal) {
    const apk = element('a', 'btn', 'APK');
    apkLink(apk, version, universal);
    apk.append(element('span', 'sub', mb(universal.size)));
    side.append(apk);
  }
  if (url === `${github}/tag/${legacy ? version : `v${version}`}`) side.append(link(url, t('Release on GitHub', 'Rilis di GitHub')));
  if (side.childElementCount) row.append(side);
  return row;
}

function showLatest(release) {
  const {version, androidVersion, releaseDate, notes} = release;
  if (!novaVersion(version) || release.channel !== 'stable' || typeof notes !== 'string' ||
    !Number.isFinite(Date.parse(releaseDate)) || !/^\d{1,2}(?:\.\d)?$/.test(androidVersion) || !Array.isArray(release.apks)) {
    throw new Error('Invalid stable release');
  }
  const apks = release.apks.filter(validApk);
  const universal = apks.find(file => file.architecture === 'universal');
  const minimum = `Android ${androidVersion} ${t('or newer', 'ke atas')}`;
  const compatibility = byId('compatibility');
  if (compatibility) compatibility.textContent = minimum;
  byId('android-requirements').textContent = `${t('Requires', 'Memerlukan')} ${minimum}.`;
  const summary = noteLines(notes).find(line => !line.includes(version)) || t('See the latest stable release', 'Lihat rilis stabil terbaru');
  byId('ver-badge').textContent = `Nova ${version.split('.').slice(0, 2).join('.')}`;
  byId('ver-note').textContent = summary;
  byId('rel-intro').textContent = t('Latest stable release of Nova.', 'Rilis stabil Nova terbaru.');
  byId('rel-list').append(releaseRow(release, true, universal));
  platforms(release, apks);
  if (!apks.length) {
    byId('android-version').textContent = t('No Android installer is available for this release.', 'APK Android belum tersedia untuk rilis ini.');
    byId('release-retry').hidden = false;
    return;
  }
  const channel = t('Stable', 'Stabil');
  const primary = universal ?? (apks.length === 1 ? apks[0] : null);
  const info = primary ? `Build ${primary.buildNumber} · ${mb(primary.size)} · ${architectures.get(primary.architecture)} APK`
    : t('Choose your processor below.', 'Pilih prosesor perangkatmu di bawah.');
  byId('android-version').textContent = `v${version} · ${channel} · ${dates.format(new Date(releaseDate))} · ${info}`;
  for (const anchor of document.querySelectorAll('[data-latest-apk]')) {
    if (primary) apkLink(anchor, version, primary);
    else {
      anchor.href = '#everywhere';
      anchor.hidden = false;
    }
  }
  document.querySelectorAll('[data-download-label]').forEach(label => {
    label.textContent = t('Download for Android', 'Unduh untuk Android');
  });
  if (primary) {
    const size = byId('dl-size');
    size.textContent = mb(primary.size);
    size.hidden = false;
    const abi = architectures.get(primary.architecture);
    byId('hero-abi').textContent = ` · ${abi}`;
    byId('android-apk-label').textContent = `${t('Download', 'Unduh')} ${abi} APK`;
  } else {
    byId('android-apk-label').textContent = t('Choose an APK', 'Pilih APK');
  }
}

function showHistory(history) {
  const earlier = element('details');
  earlier.append(element('summary', '', t('Previous releases', 'Rilis sebelumnya')));
  for (const item of history) {
    if (!item || typeof item.notes !== 'string' || !Number.isFinite(Date.parse(item.releaseDate))) continue;
    if (typeof item.version !== 'string' || (item.legacy ? !/^4\.\d+(?:\.\d+)?(?:-stable(?:-windows)?)?$/.test(item.version) : !novaVersion(item.version))) continue;
    earlier.append(releaseRow(item, false));
  }
  if (earlier.childElementCount > 1) byId('rel-list').append(earlier);
}

async function refresh() {
  const status = byId('android-version');
  const intro = byId('rel-intro');
  const retry = byId('release-retry');
  const retrying = document.activeElement === retry;
  retry.disabled = true;
  status.textContent = intro.textContent = t('Checking for releases…', 'Memeriksa rilis…');
  try {
    const response = await fetch('/releases.json', {cache: 'no-cache', redirect: 'error', signal: AbortSignal.timeout(12_000)});
    if (!response.ok) throw new Error('Release feed unavailable');
    const feed = await response.json();
    if (feed.schema !== 1 || !Object.hasOwn(feed, 'latest') || !Array.isArray(feed.history)) throw new Error('Invalid release feed');
    byId('rel-list').replaceChildren();
    byId('everywhere').replaceChildren();
    byId('everywhere').hidden = true;
    retry.hidden = true;
    if (feed.latest) showLatest(feed.latest);
    else {
      status.textContent = t('No stable APK has been published yet.', 'APK stabil belum dirilis.');
      intro.textContent = t('Nova release notes will appear here when the first stable build arrives.', 'Catatan rilis Nova akan muncul di sini saat versi stabil pertama tersedia.');
      retry.hidden = false;
    }
    showHistory(feed.history);
  } catch {
    status.textContent = t('Couldn’t load the downloads. Check your connection and try again.', 'Gagal memuat unduhan. Periksa koneksi dan coba lagi.');
    intro.textContent = t('Release information is unavailable. Check GitHub or retry in Downloads.', 'Informasi rilis tidak tersedia. Buka GitHub atau coba lagi di bagian Unduhan.');
    retry.hidden = false;
  } finally {
    retry.disabled = false;
    if (retrying) (retry.hidden ? byId('android-apk') : retry).focus({preventScroll: true});
  }
}

if (byId('release-retry')) {
  byId('release-retry').addEventListener('click', refresh);
  refresh();
}
