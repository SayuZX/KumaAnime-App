'use strict';
// Run against a disposable AVD with two debug APKs built via iconqa.init.gradle.
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {randomUUID} = require('node:crypto');
const {once} = require('node:events');
const {createServer} = require('node:net');
const {createInterface} = require('node:readline');
const {setTimeout: delay} = require('node:timers/promises');
const {mkdtempSync, rmSync, statSync, writeFileSync} = require('node:fs');
const {join, resolve} = require('node:path');
const {DatabaseSync} = require('node:sqlite');
const {generate, reconstruct} = require('../tools/delta_update/patch.cjs');
const {fileHash} = require('../tool/updates/verify.cjs');
const {createRequire} = require('node:module');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const projectId = 'demo-nova-nchat';
const serial = process.env.ANDROID_SERIAL;
const virtual = /^emulator-\d+$/.test(serial);
assert.match(serial, /^(emulator-\d+|[a-zA-Z0-9]+)$/);
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:39199');
const auth = sdk('firebase-admin/auth').getAuth(sdk('firebase-admin/app').initializeApp({projectId}));
const pkg = 'app.kumaanime.iconqa';
const root = resolve(__dirname, '../build/icon-qa');
const tmp = mkdtempSync(join(root, 'run-'));
const adb = (...args) => execFileSync('adb', ['-s', serial, ...args], {timeout: 90000, maxBuffer: 16 << 20});
const shell = (...args) => adb('shell', ...args).toString().trim();
const aliases = {default:'Default', onyx:'Amber', sakura:'Sakura', jade:'Mint', aurora:'Midnight', glacier:'Frost'};
const id = theme => theme === 'default' ? theme : `nova_premium_${theme}`;
const component = theme => `${pkg}/app.kumaanime.Launcher${aliases[theme]}`;
const bridge = createServer();
const ports = new Map();
let store, db, server, socket, messages, installed = false;
const accounts = [];
function untilLauncher(theme) {
  const entries = shell('cmd', 'package', 'query-activities', '--brief', '--components', '-a', 'android.intent.action.MAIN',
    '-c', 'android.intent.category.LAUNCHER', '-p', pkg).split('\n');
  assert.deepEqual(entries, [component(theme)]);
}
function port(local, remote) {
  adb('reverse', '--no-rebind', `tcp:${local}`, `tcp:${remote}`);
  ports.set(local, remote);
}
function connect() {
  port(38763, bridge.address().port);
  port(38767, server.address().port);
  port(39199, 39199);
}
async function receive() {
  const signal = AbortSignal.timeout(40000);
  const record = await Promise.race([messages.next(), once(signal, 'abort').then(() => {throw Error('Device timeout');})]);
  assert.ok(!record.done, 'QA process closed');
  return JSON.parse(record.value);
}
async function start(theme) {
  untilLauncher(theme);
  const connected = once(bridge, 'connection', {signal: AbortSignal.timeout(90000)});
  shell('am', 'start', '-a', 'android.intent.action.MAIN', '-c', 'android.intent.category.LAUNCHER', '-n', component(theme));
  [socket] = await connected;
  messages = createInterface({input: socket})[Symbol.asyncIterator]();
  assert.deepEqual(await receive(), {ready:true, selection:id(theme)});
  assert.match(shell('dumpsys', 'activity', 'activities'), /(?:mResumedActivity|topResumedActivity).*app\.kumaanime\.iconqa\/app\.kumaanime\.MainActivity/);
}
async function check(action, theme, premium, args = {}) {
  socket.write(JSON.stringify({action, ...args}) + '\n');
  const value = await receive();
  console.log(action, value.current, value.premium, value.error);
  assert.equal(value.selection, id(theme));
  assert.equal(value.current, value.selection);
  if (premium != null) assert.equal(value.premium, premium);
  untilLauncher(theme);
  return value;
}
async function user() {
  const login = {email:`icons-${randomUUID()}@example.test`, password:randomUUID()};
  const {uid} = await auth.createUser(login);
  accounts.push(uid);
  return {login, uid};
}
function grant(uid, duration = 3600000) {
  const activeUntil = Date.now() + duration;
  db.prepare('INSERT OR REPLACE INTO entitlements VALUES(?,?,?,?)').run(uid,
    JSON.stringify({uid, tierId:'weekly', activeUntil, autoRenewEnabled:false}), activeUntil, Date.now());
}
function screenshot(name) {
  writeFileSync(join(root, `${name}.png`), adb('exec-out', 'screencap', '-p'));
}
async function run() {
  if (virtual) assert.equal(process.env.NOVA_DISPOSABLE_AVD, serial, 'Select a disposable AVD for the reboot test');
  else assert.match(shell('getprop', 'ro.product.model'), /^Pixel/);
  assert.equal(shell('pm', 'list', 'packages', pkg), '', 'Refusing to replace an existing QA app');
  assert.equal(shell('am', 'get-current-user'), '0');
  const before = join(root, '1.apk'), after = join(root, '2.apk');
  for (const apk of [before, after]) {
    const manifest = execFileSync('aapt', ['dump', 'badging', apk], {maxBuffer: 8 << 20}).toString();
    assert.equal(/^package: name='([^']+)'/m.exec(manifest)?.[1], pkg);
    assert.match(manifest, /^application-debuggable/m);
  }
  const patch = join(tmp, 'nova.patch'), rebuilt = join(tmp, 'rebuilt.apk');
  await generate(before, after, patch);
  await reconstruct(before, patch, rebuilt, after, await fileHash(after));
  console.log('Verified patch bytes:', statSync(patch).size);
  const {createNovaServer} = await import('../tools/nova-billing-server/server.mjs');
  const {createBillingStore} = await import('../tools/nova-billing-server/store.mjs');
  const dbPath = join(tmp, 'ledger.sqlite');
  store = createBillingStore({dbPath});
  db = new DatabaseSync(dbPath);
  server = createNovaServer({store, projectId, verifyIdToken: async header => {
    const {uid, firebase} = await auth.verifyIdToken(header.slice('Bearer '.length));
    assert.equal(firebase.sign_in_provider, 'password');
    return {uid, anonymous:false};
  }});
  for (const service of [bridge, server]) {
    service.listen(0, '127.0.0.1');
    await once(service, 'listening');
  }
  const since = shell('date', '+%s.000');
  const assertHealthy = () => {
    const events = adb('logcat','-d','-b','events','-T',since).toString();
    const failure = events.split('\n').find(line => /am_(anr|crash).*app\.kumaanime\.iconqa,/.test(line));
    assert.equal(failure, undefined);
  };
  const regular = await user(), owner = await user();
  grant(owner.uid);
  connect();
  assert.match(adb('install', '-R', '-t', before).toString(), /Success/);
  installed = true;
  await start('default');
  await check('login', 'default', false, regular.login);
  await check('deny', 'default', false, {id:id('onyx')});
  await delay(500);
  screenshot('android-free');
  await check('login', 'default', true, owner.login);
  for (const theme of Object.keys(aliases).slice(1)) {
    await check('tap', theme, true, {id:id(theme)});
  }
  await delay(600);
  screenshot('android-glacier');
  assert.match(shell('cmd','package','resolve-activity','--brief','-a','android.intent.action.VIEW','-d','kumaanime://settings','-p',pkg), /MainActivity/);
  shell('input','keyevent','KEYCODE_HOME');
  if (virtual) {
    await delay(1200);
    shell('input','keyevent','KEYCODE_ALL_APPS');
    await delay(1300);
    if (/mInputShown=true/.test(shell('dumpsys','input_method'))) shell('input','keyevent','KEYCODE_BACK');
    await delay(900);
    screenshot('android-launcher');
    const hierarchy = shell('uiautomator dump /sdcard/launcher-icon-qa.xml >/dev/null && cat /sdcard/launcher-icon-qa.xml');
    shell('rm','-f','/sdcard/launcher-icon-qa.xml');
    const entry = hierarchy.match(/text="Nova QA"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/);
    assert.ok(entry, 'Nova QA is missing from the launcher');
    const [, left, top, right, bottom] = entry.map(Number);
    const x = Math.round((left + right) / 2), y = Math.round((top + bottom) / 2);
    shell('input','draganddrop', String(x), String(y), '570', '915', '1500');
    await delay(1300);
    screenshot('android-home');
  }
  shell('am','force-stop',pkg);
  await start('glacier');
  assert.equal((await check('read','glacier',true)).uid, owner.uid);
  assert.match(adb('install','-r','-t',rebuilt).toString(), /Success/);
  await start('glacier');
  assert.equal((await check('read','glacier',true)).uid, owner.uid);
  console.log('Cold launch and .patch update retained account and launcher');
  if (virtual) {
    assertHealthy();
    adb('reboot');
    adb('wait-for-device');
    adb('shell', 'until [ "$(getprop sys.boot_completed)" = 1 ]; do sleep 1; done');
    await delay(1800);
    shell('input','keyevent','KEYCODE_WAKEUP');
    shell('wm','dismiss-keyguard');
    connect();
    await start('glacier');
    assert.equal((await check('read','glacier',true)).uid, owner.uid);
    console.log('Device reboot retained account and launcher');
  }
  adb('reverse','--remove','tcp:38767');
  await check('tap','jade',true,{id:id('jade')});
  await check('restore','default',true);
  port(38767, server.address().port);
  await check('tap','onyx',true,{id:id('onyx')});
  await check('login','default',false,regular.login);
  await check('login','default',true,owner.login);
  await check('tap','jade',true,{id:id('jade')});
  await check('logout','default',false);
  const expiring = await user();
  grant(expiring.uid);
  await check('login','default',true,expiring.login);
  await check('tap','aurora',true,{id:id('aurora')});
  db.prepare('DELETE FROM entitlements WHERE uid=?').run(expiring.uid);
  await check('refresh','default',false);
  grant(expiring.uid, 9000);
  await check('refresh','default',true);
  await check('tap','sakura',true,{id:id('sakura')});
  await delay(10200);
  await check('read','default',false);
  grant(expiring.uid, 8000);
  await check('refresh','default',true);
  await check('tap','jade',true,{id:id('jade')});
  adb('reverse','--remove','tcp:38767');
  shell('input','keyevent','KEYCODE_HOME');
  await delay(900);
  shell('am','kill',pkg);
  await delay(8000);
  if (!shell('cmd','package','resolve-activity','--brief','-a','android.intent.action.MAIN','-c','android.intent.category.LAUNCHER','-p',pkg).includes('LauncherDefault')) {
    console.log('Dispatching delayed background job after offline expiry');
    shell('cmd','jobscheduler','run','-f',pkg,'44101');
    await delay(2000);
  }
  untilLauncher('default');
  port(38767, server.address().port);
  grant(expiring.uid);
  await start('default');
  assert.equal((await check('read','default',true)).uid, expiring.uid);
  assert.doesNotMatch(adb('logcat','-d','-b','crash','-t','200').toString(), /Process: app\.kumaanime\.iconqa,/);
  assertHealthy();
  console.log('All icon journeys passed');
}
run().catch(error => {console.error(error); process.exitCode = 1;}).finally(async () => {
  socket?.destroy();
  bridge.close();
  server?.close();
  db?.close();
  store?.close();
  for (const uid of accounts) await auth.deleteUser(uid);
  if (installed) adb('uninstall',pkg);
  for (const [local, remote] of ports) {
    const mappings = adb('reverse','--list').toString();
    if (mappings.includes(` tcp:${local} tcp:${remote}`)) adb('reverse','--remove',`tcp:${local}`);
  }
  rmSync(tmp, {recursive:true, force:true});
});
