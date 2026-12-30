import {compatiblePatch, stableProxy, trustedFile} from './update-files.js';
import {groupNotes} from './release-notes.js';

const byId = id => document.getElementById(id);
const indonesian = document.documentElement.lang.startsWith('id');
const t = (en, id) => indonesian ? id : en;
const locale = t('en-GB', 'id-ID');
const dates = new Intl.DateTimeFormat(locale, {dateStyle: 'medium', timeZone: 'UTC'});
const downloadPage = document.querySelector('main').dataset.page === 'download';
const sizes = new Intl.NumberFormat(locale, {minimumFractionDigits: 1, maximumFractionDigits: 1});
const mb = bytes => bytes >= 1_000_000 ? `${sizes.format(bytes / 1_000_000)} MB`
  : bytes >= 1000 ? `${sizes.format(bytes / 1000)} kB` : `${bytes} B`;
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
  return architectures.has(file?.architecture) && trustedFile(file) &&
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

function checksum(digest, label = '') {
  const line = element('p', 'note', `${label} SHA-256`.trim());
  line.append(element('code', '', digest));
  return line;
}

function updateFinder(apks, version) {
  const abi = byId('patch-abi');
  const installed = byId('patch-version');
  const status = byId('patch-status');
  const buttons = byId('patch-options');
  const hashes = byId('checksums');
  const archive = byId('previous-apks');
  const full = t('Full APK', 'APK lengkap');
  const download = t('Download', 'Unduh');
  const current = t('You already have the latest version.', 'Kamu sudah memakai versi terbaru.');
  const missing = t('No direct patch is available. Use the full APK or check Update Center.',
    'Patch langsung belum tersedia. Gunakan APK lengkap atau periksa Pusat Pembaruan.');
  const bootstrap = t('Install the full APK over Nova once to enable future patches. Keep the installed app and its data.',
    'Pasang APK lengkap sekali untuk mengaktifkan patch berikutnya. Jangan hapus Nova atau datanya.');
  const selectVersion = t('Choose your version', 'Pilih versimu');
  byId('incremental').hidden = false;
  const savedAbi = abi.value;
  let savedVersion = installed.value;
  abi.replaceChildren();
  for (const apk of apks) abi.add(new Option(apk.architecture === 'universal' ? 'Universal' : apk.architecture, apk.architecture));

  function chooseArchitecture() {
    const apk = apks[abi.selectedIndex];
    const previous = Array.isArray(apk.previous) ? apk.previous.filter(item => novaVersion(item?.version) &&
      /^[1-9]\d{0,9}$/.test(item.buildNumber) && +item.buildNumber < +apk.buildNumber && validSize(item.size) &&
      typeof item.sha256 === 'string' && /^[a-f0-9]{64}$/.test(item.sha256)) : [];
    installed.replaceChildren(new Option(selectVersion, ''), new Option(`v${version}`, version));
    archive.replaceChildren();
    for (const item of previous) {
      installed.add(new Option(`v${item.version} · ${item.buildNumber}`, item.version));
      if (!trustedFile(item)) continue;
      const name = architectures.get(apk.architecture);
      const button = link(stableProxy + item.sha256, `${download} ${name}`, 'btn btn-sm');
      button.download = `Nova-${item.version}-${apk.architecture}.apk`;
      const row = platform(`v${item.version}`, `${name} · Build ${item.buildNumber} · ${mb(item.size)}`, button);
      row.append(checksum(item.sha256));
      archive.append(row);
    }
    byId('apk-archive').hidden = !archive.childElementCount;
    installed.add(new Option(t('Not listed', 'Tidak terdaftar'), 'other'));
    if (apk.architecture === savedAbi && savedVersion && [...installed.options].some(option => option.value === savedVersion)) {
      installed.value = savedVersion;
    }
    savedVersion = '';
    function chooseVersion() {
      const source = previous.find(item => item.version === installed.value);
      const patch = source?.patch;
      buttons.replaceChildren();
      hashes.replaceChildren();
      const action = element('a', 'btn', `${full} · ${mb(apk.size)}`);
      apkLink(action, version, apk);
      const target = `Nova ${version}`;
      if (compatiblePatch(patch, source, apk)) {
        const update = t('Incremental update', 'Pembaruan inkremental');
        status.textContent = `${t('Compatible', 'Kompatibel')} · ${source.version} → ${version}`;
        const button = link(stableProxy + patch.sha256 + '.patch', `${download} .patch · ${mb(patch.size)}`, 'btn btn-primary');
        button.download = patch.path;
        buttons.append(button);
        hashes.append(checksum(patch.sha256, update), checksum(source.sha256, t('Installed APK', 'APK terpasang')));
      } else {
        const message = installed.value === version ? current : source && !source.updaterVersion ? bootstrap :
          installed.value || !previous.some(item => item.patch) ? missing : '';
        status.textContent = `${target}. ${message}`;
      }
      if (installed.value !== version) buttons.append(action);
      hashes.append(checksum(apk.sha256, full));
    }
    installed.onchange = chooseVersion;
    chooseVersion();
  }
  const requestedAbi = savedAbi || new URLSearchParams(location.search).get('abi');
  if (apks.some(file => file.architecture === requestedAbi)) abi.value = requestedAbi;
  abi.onchange = chooseArchitecture;
  chooseArchitecture();
}

function platforms(release, apks) {
  const {version, windows, ios, play} = release;
  const rows = byId('everywhere');
  rows.replaceChildren();
  const choice = byId('download-abi');
  const selected = choice.value;
  choice.replaceChildren();
  for (const file of apks) choice.add(new Option(architectures.get(file.architecture), file.architecture));
  if (apks.some(file => file.architecture === selected)) choice.value = selected;
  byId('architecture-choice').hidden = apks.length < 2;
  byId('app-actions').hidden = !apks.length;
  document.querySelector('.install-guide').hidden = !apks.length;
  function selectApk() {
    const file = apks[choice.selectedIndex];
    const label = architectures.get(file.architecture);
    const button = byId('android-apk');
    apkLink(button, version, file);
    byId('android-apk-label').textContent = `${t('Download APK', 'Unduh APK')} · ${mb(file.size)}`;
    const os = Object.hasOwn(file, 'androidVersion') ? file.androidVersion : release.androidVersion;
    const minimum = os ? `Android ${os}+` : `Android API ${file.minSdkVersion ?? release.minSdkVersion}+`;
    byId('android-requirements').textContent = `${minimum} · ${label} · Build ${file.buildNumber}`;
    byId('file-details').replaceChildren(checksum(file.sha256));
    const jump = byId('patch-jump');
    jump.hidden = !file.previous?.length;
    const url = new URL(jump.href);
    url.searchParams.set('abi', file.architecture);
    jump.href = url.href;
  }
  choice.onchange = selectApk;
  if (apks.length) selectApk();
  else {
    byId('android-apk').removeAttribute('href');
    byId('android-apk').removeAttribute('download');
  }
  if (play && novaVersion(play.version) && typeof play.url === 'string' && URL.canParse(play.url)) {
    const url = new URL(play.url);
    if (url.origin === 'https://play.google.com' && url.pathname === '/store/apps/details' && !url.username && !url.password &&
        url.searchParams.getAll('id').length === 1 && url.searchParams.get('id') === 'app.kumaanime') {
      rows.append(platform('Android', `Nova ${play.version}`, link(url.href, 'Google Play', 'btn btn-sm')));
    }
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

const categories = {
  features: t('New Features', 'Fitur Baru'),
  improvements: t('Improvements', 'Peningkatan'),
  fixes: t('Bug Fixes', 'Perbaikan Bug'),
};

function releaseRow({version, legacy, releaseDate, notes, url}, latest = false) {
  const row = element(latest ? 'article' : 'details', 'rel');
  const title = element(latest ? 'header' : 'summary', 'ver');
  title.append(element(latest ? 'h2' : 'strong', '', legacy ? `Kuma Anime ${version}` : `v${version}`));
  if (latest) title.append(element('span', 'latest', t('Latest', 'Terbaru')));
  const date = element('time', '', dates.format(new Date(releaseDate)));
  date.dateTime = releaseDate;
  title.append(date);
  const body = element('div', 'notes');
  const groups = groupNotes(notes, document.documentElement.lang);
  for (const [key, lines] of Object.entries(groups)) {
    if (!lines.length) continue;
    const list = element('ul');
    for (const line of lines) list.append(element('li', '', line));
    body.append(element('h3', key, categories[key]), list);
  }
  if (!body.childElementCount) {
    const platform = /^(android|windows) only!/i.exec(notes.trim());
    body.append(element('p', '', platform ? (platform[1].toLowerCase() === 'android' ? 'Android' : 'Windows')
      : t('No changes were listed for this release.', 'Belum ada catatan untuk rilis ini.')));
  }
  if (url === `${github}/tag/${legacy ? version : `v${version}`}`) body.append(link(url, t('Release on GitHub', 'Rilis di GitHub')));
  row.append(title, body);
  return row;
}

function showHistory(latest, history) {
  const list = byId('rel-list');
  const opened = new Set([...list.querySelectorAll('details[open] strong')].map(node => node.textContent));
  const rows = latest ? [releaseRow(latest, true)] : [];
  for (const item of history) {
    if (!item || typeof item.notes !== 'string' || !Number.isFinite(Date.parse(item.releaseDate))) continue;
    if (typeof item.version !== 'string' || (item.legacy ? !/^4\.\d+(?:\.\d+)?(?:-stable(?:-windows)?)?$/.test(item.version) : !novaVersion(item.version))) continue;
    const row = releaseRow(item);
    row.open = opened.has(row.querySelector('strong').textContent);
    rows.push(row);
  }
  list.replaceChildren(...rows);
}

function showWorld(world) {
  const size = byId('world-size'), version = byId('world-version');
  size.hidden = version.hidden = true;
  if (!world || !validSize(world.size) || !novaVersion(world.minAppVersion) || !Number.isFinite(Date.parse(world.releaseDate))) return;
  size.textContent = [t(`Base pack · ${mb(world.size)}`, `Paket dasar · ${mb(world.size)}`),
    ...(validSize(world.hdSize) ? [`HD +${mb(world.hdSize)}`] : [])].join('  /  ');
  version.textContent = `v${world.version} · ${dates.format(new Date(world.releaseDate))} · Nova ${world.minAppVersion}+`;
  size.hidden = version.hidden = false;
}

function render({latest, history, world}) {
  if (latest && (!novaVersion(latest.version) || latest.channel !== 'stable' || typeof latest.notes !== 'string' ||
      !Number.isFinite(Date.parse(latest.releaseDate)) || !Array.isArray(latest.apks) ||
      (!/^\d{1,2}(?:\.\d|L)?$/.test(latest.androidVersion) && !Number.isSafeInteger(latest.minSdkVersion)))) {
    throw new Error('Invalid stable release');
  }
  const apks = latest?.apks.filter(validApk) ?? [];
  if (downloadPage) {
    const line = byId('android-version');
    line.hidden = !latest;
    if (latest) line.textContent = `v${latest.version} · ${t('Stable', 'Stabil')} · ${dates.format(new Date(latest.releaseDate))}`;
    platforms(latest ?? {}, apks);
    showWorld(world);
    if (!apks.length && byId('everywhere').hidden) return t('No downloads are available yet.', 'Belum ada unduhan tersedia.');
  } else {
    showHistory(latest, history);
    byId('incremental').hidden = !apks.length;
    document.querySelector('.mobile-update').hidden = !apks.length;
    if (apks.length) updateFinder(apks, latest.version);
    else {
      byId('patch-options').replaceChildren();
      byId('previous-apks').replaceChildren();
    }
    if (!byId('rel-list').childElementCount) return t('No releases yet.', 'Belum ada rilis.');
  }
  return '';
}

const message = byId('feed-message');
const retry = byId('release-retry');
let current;
async function refresh() {
  if (retry.disabled || document.hidden) return;
  const retrying = document.activeElement === retry;
  retry.disabled = true;
  if (!current) message.textContent = t('Checking releases…', 'Memeriksa rilis…');
  try {
    const response = await fetch('/releases.json', {cache: 'no-cache', redirect: 'error', signal: AbortSignal.timeout(12_000)});
    if (!response.ok) throw new Error('Release feed unavailable');
    const feed = await response.json();
    if (feed.schema !== 1 || !Object.hasOwn(feed, 'latest') || !Array.isArray(feed.history) || !Number.isSafeInteger(feed.generation) ||
        (current && current.generation > feed.generation)) throw new Error('Invalid release feed');
    if (!current || current.checkedAt !== feed.checkedAt || current.generation !== feed.generation || !retry.hidden) {
      const first = !current;
      message.textContent = render(feed);
      current = feed;
      if (first && location.hash === '#incremental') byId('incremental')?.scrollIntoView({behavior: 'instant'});
    }
  } catch {
    message.textContent = current ? t('Showing the last available release.', 'Menampilkan rilis terakhir yang tersedia.')
      : t('Couldn’t load releases. Check your connection.', 'Gagal memuat rilis. Periksa koneksi internet.');
  } finally {
    retry.hidden = !message.textContent;
    retry.disabled = false;
    if (retrying && retry.hidden) document.querySelector('#android-apk:not([hidden]), .platform-rows a, #patch-abi, .releases summary')?.focus({preventScroll: true});
  }
}
retry.addEventListener('click', refresh);
refresh();
// Match the publication timer and refresh a tab restored from the back/forward cache.
setInterval(refresh, 5 * 60 * 1000);
addEventListener('pageshow', event => { if (event.persisted) refresh(); });
document.addEventListener('visibilitychange', refresh);
