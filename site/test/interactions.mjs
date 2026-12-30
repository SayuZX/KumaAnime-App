import assert from 'node:assert/strict';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {resolve, join} from 'node:path';
import {chromium} from 'playwright';
import {apk, fixture, floor, version} from './signed-release.mjs';
import {accountChecks} from './account.mjs';

const output = resolve(process.env.CAPTURES || '.visual','motion');
const base = process.env.SITE_URL || 'http://127.0.0.1:4180/';
const browser = await chromium.launch({channel:process.env.CHROME_CHANNEL || undefined, args:['--disable-gpu']});
const errors = [];
const events = {};
await mkdir(output,{recursive:true});

async function motion(ref) {
  const name = ref ? 'reference' : 'nova';
  const context = await browser.newContext({viewport:{width:1440,height:900},recordVideo:{dir:output,size:{width:1152,height:720}}});
  const page = await context.newPage();
  page.setDefaultTimeout(8000);
  const video = page.video();
  const log = events[name] = {animations:[]};
  await page.exposeFunction('reportMotion',event=>log.animations.push(event));
  await page.addInitScript(()=>{
    for (const type of ['animationstart','animationend']) document.addEventListener(type,e=>{
      if (['splash-settle','splash-glint','settle','rise'].includes(e.animationName)) window.reportMotion([e.animationName,type,Math.round(performance.now()),e.elapsedTime]);
    });
    new MutationObserver(()=>{
      const now = document.documentElement?.classList.contains('opening');
      if (window.opening !== now) {window.opening = now;window.reportMotion(['opening',now,Math.round(performance.now())]);}
    }).observe(document,{subtree:true,attributes:true,attributeFilter:['class']});
  });
  page.on('pageerror',e=>errors.push(e.message));
  try {
    await page.goto(ref?'https://justshivv.github.io/Opentune/':base,{waitUntil:'domcontentloaded',timeout:35000});
    await page.waitForFunction(()=>!document.querySelector('#splash,#splashCanvas'));
    await page.waitForSelector('.p3d',{state:'attached'});
    const cursor = page.locator('#cRing');
    await page.locator('.hero .btn-primary').hover();
    await page.waitForFunction(()=>new DOMMatrix(getComputedStyle(document.querySelector('#cRing')).transform).a >= 1.69);
    log.hover = await cursor.evaluate(el=>getComputedStyle(el).transform);
    assert.match(log.hover,/matrix\(1\.69|matrix\(1\.7/);
    await page.locator('#np-play').click();
    assert.equal(await page.locator('#np.paused').count(),1);
    const player = page.locator('#np');
    const box = await player.boundingBox();
    await page.mouse.move(box.x+box.width*.83,box.y+box.height*.26,{steps:8});
    await page.waitForTimeout(430);
    log.tilt = await player.evaluate(el=>el.style.transform);
    assert.ok(log.tilt && !log.tilt.includes('rotateX(0.00deg) rotateY(0.00deg)'));
    const previous = await page.locator('#np-title').textContent();
    const light = () => page.locator('.hero').evaluate(el=>getComputedStyle(el).getPropertyValue('--c1'));
    const first = await light();
    const pressControl = async selector => {
      const control = page.locator(selector);
      const rect = await control.boundingBox();
      await page.mouse.move(rect.x+rect.width/2,rect.y+rect.height/2,{steps:7});
      await page.waitForFunction(()=>!document.querySelector('.p3d-live'),null,{timeout:16000});
      const face = await control.boundingBox();
      await page.mouse.click(face.x+face.width/2,face.y+face.height/2);
    };
    await pressControl('#np-next');
    await page.waitForFunction(old=>document.querySelector('#np-title').textContent!==old,previous);
    await page.waitForTimeout(1150);
    assert.notEqual(await page.locator('#np-title').textContent(),previous);
    log.palette = [first,await light()];
    assert.notEqual(log.palette[0],log.palette[1]);
    if (!ref) {
      await pressControl('#favorite');
      assert.equal(await page.locator('#favorite').getAttribute('aria-pressed'),'true');
      await pressControl('#np-prev');
      await page.waitForTimeout(230);
      assert.equal(await page.locator('#np-title').textContent(),previous);
      assert.equal(await page.locator('#favorite').getAttribute('aria-pressed'),'false');
      await page.locator('#seek').press('Home');
      assert.equal(await page.locator('#np-now').textContent(),'0:00');
      await page.locator('#np-play').press('Enter');
      await page.waitForFunction(()=>document.getElementById('np-now').textContent !== '0:00');
    }
    await page.locator('.nav-links a[href="#features"]').click();
    await page.waitForFunction(()=>Math.abs(document.querySelector('#features').getBoundingClientRect().top-96)<2 && Math.abs(new DOMMatrix(getComputedStyle(document.querySelector('.nav-in')).transform).a-.88)<.001);
    assert.equal(await page.locator('.nav.scrolled').count(),1);
    log.glass = await page.locator('.glasslens').evaluate(el=>getComputedStyle(el).backdropFilter);
    assert.equal(await page.locator('feDisplacementMap').count(),3);
    log.scroll = await page.evaluate(()=>({y:scrollY,nav:document.querySelector('.nav-in').getBoundingClientRect().width,lyrics:getComputedStyle(document.querySelector('.kw')).animationDuration}));
    await page.locator('#looksNext').evaluate(el=>new Promise(resolve=>{
      document.addEventListener('scrollend',()=>resolve(),{once:true});
      el.scrollIntoView({block:'center',behavior:'smooth'});
    }));
    const rail = page.locator('#looksRail');
    const pitch = await rail.evaluate(el=>el.children[1].offsetLeft-el.children[0].offsetLeft);
    const settled = rail.evaluate(el=>new Promise(resolve=>el.addEventListener('scrollend',()=>resolve(),{once:true})));
    await page.locator('#looksNext').click();
    await settled;
    log.gallery = {pitch,offset:await rail.evaluate(el=>el.scrollLeft)};
    if (!ref) {
      assert.ok(Math.abs(log.gallery.offset-pitch)<=1);
      await rail.press('End');
      await page.waitForFunction(()=>document.getElementById('looksNext').disabled);
      assert.ok(await page.locator('#looksNext').isDisabled());
      await rail.press('Home');
      await page.waitForFunction(()=>document.getElementById('looksPrev').disabled);
      assert.ok(await page.locator('#looksPrev').isDisabled());
      const r = await rail.boundingBox();
      const top = Math.max(130, r.y+Math.min(r.height/2,200));
      await page.mouse.move(r.x+620,top);await page.mouse.down();await page.mouse.move(r.x+320,top,{steps:10});await page.mouse.up();
      await page.waitForTimeout(850);
      assert.ok((await rail.evaluate(el=>el.scrollLeft))>0);
      assert.equal(await page.locator('#np.p3d-live').count(),0);
      const frozen = await page.locator('#np-now').textContent();
      await page.waitForTimeout(1100);
      assert.equal(await page.locator('#np-now').textContent(), frozen);
    }
    const summary = page.locator('.faq summary').first();
    await summary.click();
    await page.waitForTimeout(400);
    assert.ok(await page.locator('.faq details[open] p').first().isVisible());
    await summary.click();
    console.log(name,log.glass,log.scroll,log.gallery);
  } finally {
    await context.close();
    await video.saveAs(join(output,`${name}.webm`));
    await video.delete();
    await writeFile(join(output,'comparison.json'),JSON.stringify(events,null,2));
  }
}

async function phone() {
  const page = await browser.newPage({viewport:{width:390,height:844},isMobile:true,hasTouch:true});
  page.setDefaultTimeout(7500);
  page.on('pageerror',e=>errors.push(e.message));
  await page.goto(base+'id/');
  await page.waitForFunction(()=>!document.documentElement.classList.contains('opening'));
  await page.locator('#np-play').tap();
  assert.equal(await page.locator('.fx-cursor,.p3d').count(),0);
  const tap = selector=>page.locator(selector).first().tap();
  const go = async name => {
    await tap('.np-searchbtn');
    await tap(`#screen-body [data-preview="${name}"]`);
    await page.waitForFunction(()=>!document.querySelector('#screen-body > .app-menu'));
  };
  await tap('.np-tabs [data-preview=home]');
  await tap('.app-banner');
  await tap('[data-action=save]');
  assert.equal(await page.locator('[data-action=save]').getAttribute('aria-pressed'),'true');
  await go('video');
  await page.locator('video').waitFor();
  const video = page.locator('video');
  await video.tap({position:{x:24,y:(await video.boundingBox()).height-48}});
  await page.waitForFunction(()=>document.querySelector('video').currentTime>0);
  await go('reader');
  await tap('[data-action=next]');
  await tap('[data-action=next]');
  assert.ok(await page.locator('[data-action=next]').isDisabled());
  await tap('[data-action=prev]');
  await tap('.np-tabs [data-preview=chat]');
  await page.locator('.demo-chat input').fill('Pesan pribadi <img>');
  await tap('.demo-chat form button');
  assert.equal(await page.locator('.messages p').last().textContent(),'Pesan pribadi <img>');
  await tap('.chat-head');
  await tap('[data-index="1"]');
  assert.equal(await page.locator('[data-index="1"]').getAttribute('aria-pressed'),'true');
  await go('world');
  await tap('[data-action=travel]');
  assert.equal(await page.locator('.map h3').textContent(),'Aurelia');
  await tap('.np-tabs [data-preview=music]');
  await page.locator('#np-play').waitFor();
  const rail = page.locator('#looksRail');
  const pitch = await rail.evaluate(el=>el.children[1].offsetLeft-el.children[0].offsetLeft);
  const end = rail.evaluate(el=>new Promise(resolve=>el.addEventListener('scrollend',()=>resolve(),{once:true})));
  await tap('#looksNext');
  await end;
  assert.equal(await rail.evaluate(e=>Math.round(e.scrollLeft)),pitch);
  const client = await page.context().newCDPSession(page);
  await rail.scrollIntoViewIfNeeded();
  const bounds = await rail.boundingBox();
  const y = bounds.y + bounds.height / 2;
  const touch = (type,x)=>client.send('Input.dispatchTouchEvent',{type,touchPoints:x?[{x,y}]:[]});
  await touch('touchStart',335);
  for(let x=315;x>60;x-=30){await touch('touchMove',x);await page.waitForTimeout(18);}
  await touch('touchEnd');
  await page.waitForFunction(start=>document.getElementById('looksRail').scrollLeft>start,pitch);
  await page.close();
  console.log('Touch: 8 screens, playback, reader limits, message, avatar, travel, swipe passed');
}

async function recovery() {
  for (const options of [{javaScriptEnabled:false},{reducedMotion:'reduce'},{}]) {
    const page = await browser.newPage({...options,viewport:{width:320,height:568}});
    page.setDefaultTimeout(6500);
    if (!Object.keys(options).length) {
      await page.route('**/splash.js*',route=>route.abort());
      await page.route('**/releases.json',route=>route.abort());
    }
    await page.goto(base);
    assert.equal(await page.locator('#splash:visible,#splashCanvas,.opening').count(),0);
    assert.ok(await page.locator('h1').isVisible());
    if (options.reducedMotion) {
      assert.equal(await page.locator('.fx-cursor,.p3d').count(),0);
      await page.waitForSelector('.np.paused');
      await page.locator('#looksNext').click();
      assert.equal(await page.locator('#looksRail').evaluate(e=>Math.round(e.scrollLeft)),214);
    } else if (options.javaScriptEnabled===false) {
      await page.locator('.faq summary').first().click();
      assert.equal(await page.locator('.faq details[open]').count(),1);
      await page.locator('.hero a[href="/download"]').click();
      assert.ok(await page.locator('#download-title').isVisible());
      assert.ok(await page.locator('noscript a').isVisible());
    } else {
      await page.locator('.hero a[href="/download"]').click();
      await page.locator('#release-retry').waitFor();
      assert.equal(await page.locator('[download]').count(),0);
      await page.unroute('**/releases.json');
      await page.route('**/releases.json',route=>route.fulfill({json:{schema:1,generation:1,history:[],latest:{
        version,channel:'stable',androidVersion:'7.0',notes:'',releaseDate:new Date(0).toISOString(),
        apks:[{...apk().files[0],architecture:'universal',buildNumber:apk().buildNumber}]}}}));
      await page.locator('#release-retry').click();
      await page.locator('#android-apk[download]').waitFor();
    }
    await page.close();
  }
  console.log('Recovery: no JavaScript, reduced motion, missing splash and failed feed retry passed');
}

async function patches() {
  const {android, publish, cleanup, files} = await fixture();
  // Chromium hands <a download> requests to its download service, outside
  // page.route. Exercise the browser's actual same-origin download path.
  const server = createServer(async (req, res) => {
    const digest = /^\/apk\/([a-f0-9]{64})\.apk$/.exec(req.url)?.[1];
    const bytes = files.get('https://nova.axiomcreative.xyz' + (digest ? '/api/updates/files/stable/' + digest : req.url));
    if (bytes) {
      res.writeHead(200, {'Content-Type': 'application/octet-stream', 'Content-Length': bytes.length});
      return res.end(bytes);
    }
    const response = await fetch(new URL(req.url, base));
    res.writeHead(response.status, {'Content-Type': response.headers.get('content-type') || 'application/octet-stream'});
    res.end(Buffer.from(await response.arrayBuffer()));
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const preview = 'http://127.0.0.1:' + server.address().port + '/';
  try {
    const core = android({architecture: 'arm64-v8a'});
    core.notes = '## New Features\n- Add location sharing\n## Improvements\n- Resume downloads\n## Bug Fixes\n- Fix the sign-in loop';
    const feed = await publish([core, apk('universal', 'b')]);
    feed.latest.notes = core.notes;
    feed.history = [{version:floor,releaseDate:core.releaseDate,notes:'fix: Handle <b>invalid</b> links'}];
    feed.world = {version:'1.0.261229.01',size:1000000,hdSize:2000000,minAppVersion:floor,releaseDate:core.releaseDate};
    const edge = core.delta.patches[0];
    const patchPath = new URL(edge.url).pathname;
    for (const mobile of [false, true]) {
      const page = await browser.newPage({viewport: mobile ? {width: 320, height: 640} : {width: 1366, height: 768},
        isMobile: mobile, hasTouch: mobile, reducedMotion: 'reduce'});
      page.setDefaultTimeout(6000);
      page.on('pageerror', e => errors.push(e.message));
      await page.route('**/releases.json', route => route.fulfill({json: feed}));
      const path = mobile ? '/id/' : '/';
      await page.goto(new URL(path, preview).href);
      assert.equal(await page.locator('#download, #whats-new, #incremental, [download], #rel-list').count(), 0);
      assert.equal(await page.locator('.hero a[href="'+path+'updates"]').count(), 1);
      await page.locator('.hero a[href="'+path+'download"]').click();
      await page.waitForURL(new URL(path+'download',preview).href);
      await page.locator('#download-abi').selectOption(core.architecture);
      assert.equal(await page.locator('#everywhere a').count(),0);
      assert.match(await page.locator('#android-version').innerText(),new RegExp(version));
      assert.match(await page.locator('#android-requirements').innerText(),/Android 7.0\+ · ARM64/);
      assert.match(await page.locator('#world-size').innerText(), /HD \+2[,.]0 MB/);
      assert.equal(await page.locator('#nova-world [download], #rel-list').count(),0);
      const [fullDownload] = await Promise.all([page.waitForEvent('download'),page.locator('#android-apk').click()]);
      assert.deepEqual(await readFile(await fullDownload.path()), files.get(core.files[0].url));
      await page.locator('#patch-jump').click();
      await page.waitForURL(url=>url.pathname===path+'updates' && url.hash==='#incremental');
      await page.locator('#incremental').waitFor();
      assert.equal(await page.locator('#patch-abi').inputValue(),core.architecture);
      assert.deepEqual(await page.locator('article.rel h3').allTextContents(),mobile ? ['Fitur Baru','Peningkatan','Perbaikan Bug'] : ['New Features','Improvements','Bug Fixes']);
      await page.locator('details.rel summary').click();
      assert.equal(await page.locator('details.rel .notes b').count(),0);
      assert.match(await page.locator('details.rel .notes').innerText(),/<b>invalid<\/b>/);
      assert.ok(await page.locator('.nav a[href="'+path+'updates"]').isVisible());
      const abi = page.locator('#patch-abi');
      const installed = page.locator('#patch-version');
      const patch = page.locator('#patch-options [download$=".patch"]');
      await abi.selectOption(core.architecture);
      assert.equal(await patch.count(), 0);
      await installed.selectOption(floor);
      assert.equal(await patch.getAttribute('href'), patchPath);
      assert.equal(await page.locator('#patch-options [download$=".apk"]').getAttribute('href'), `/apk/${core.files[0].sha256}.apk`);
      assert.deepEqual(await page.locator('#checksums code').allTextContents(), [edge.sha256, edge.sourceSha256, edge.targetSha256]);
      assert.match(await patch.innerText(), mobile ? /Unduh \.patch · 1,2 kB/ : /Download \.patch · 1\.2 kB/);
      assert.doesNotMatch(await page.locator('#incremental').innerText(), /Hemat|Save /);
      const [download] = await Promise.all([page.waitForEvent('download'), patch.click()]);
      assert.equal(download.suggestedFilename(), edge.path);
      assert.equal(await download.failure(), null);
      assert.deepEqual(await readFile(await download.path()), files.get(edge.url));
      await page.locator('#patch-guide summary').click();
      assert.match(await page.locator('#patch-guide ol').innerText(), mobile ? /Pasang patch lokal/ : /Install local patch/);
      assert.doesNotMatch(await page.locator('#patch-guide ol').innerText(), /\.patch/);
      await page.locator('#apk-archive summary').click();
      assert.equal(await page.locator('#previous-apks a').getAttribute('href'), new URL(core.delta.releases[0].parts[0].url).pathname);
      const [previousDownload] = await Promise.all([page.waitForEvent('download'),page.locator('#previous-apks a').click()]);
      assert.deepEqual(await readFile(await previousDownload.path()), files.get(core.delta.releases[0].parts[0].url));
      const picker = page.locator('#incremental');
      assert.ok(await picker.evaluate(el => el.scrollWidth <= el.clientWidth));
      await picker.screenshot({path: join(output, mobile ? 'patch-id.png' : 'patch-en.png')});
      await installed.selectOption('other');
      assert.equal(await patch.count(), 0);
      assert.match(await page.locator('#patch-status').innerText(), mobile ? /Patch langsung belum tersedia/ : /No direct patch/);
      await installed.selectOption(version);
      assert.equal(await patch.count(), 0);
      await installed.selectOption(floor);
      await abi.selectOption('universal');
      assert.equal(await patch.count(), 0);
      assert.equal(await installed.inputValue(), '');
      assert.match(await page.locator('#patch-status').innerText(), mobile ? /Patch langsung belum tersedia/ : /No direct patch/);
      assert.ok(await page.locator('#apk-archive').isHidden());
      assert.equal(await page.locator('#patch-options a').getAttribute('href'), `/apk/${'b'.repeat(64)}.apk`);
      const large = structuredClone(feed);
      const previous = large.latest.apks.find(item => item.architecture === core.architecture).previous;
      previous[0].patch.size = core.files[0].size + 1;
      await page.route('**/releases.json', route => route.fulfill({json: large}));
      await page.reload();
      await abi.selectOption(core.architecture);
      await installed.selectOption(floor);
      assert.equal(await patch.count(), 1);
      assert.doesNotMatch(await page.locator('#patch-status').innerText(), /Hemat|Save/);
      if (mobile) {
        await page.locator('.mobile-update').click();
        assert.equal(new URL(page.url()).hash,'#incremental');
      }
      await page.locator('.footer .language').click();
      await page.waitForURL(url=>url.pathname===(mobile?'/updates':'/id/updates'));
      await page.goto(new URL(path+'#download',preview).href);
      await page.waitForURL(url=>url.pathname===path+'download');
      await page.goto(new URL(path+'#whats-new',preview).href);
      await page.waitForURL(url=>url.pathname===path+'updates');
      const stores = structuredClone(feed);
      const play = 'https://play.google.com/store/apps/details?id=app.kumaanime';
      const apple = 'https://apps.apple.com/app/id123456789';
      const win = `https://github.com/SayuZX/KumaAnime-App/releases/download/v${version}/Nova-${version}-Installer.exe`;
      Object.assign(stores.latest,{apks:[],play:{version,url:play},ios:{version,url:apple,distribution:'appstore',buildNumber:'2612.29.2'},windows:{url:win,size:30000}});
      await page.route('**/releases.json',route=>route.fulfill({json:stores}));
      await page.goto(new URL(path+'download',preview).href);
      await page.locator('#everywhere').waitFor();
      assert.deepEqual(await page.locator('#everywhere a').evaluateAll(nodes=>nodes.map(n=>n.href)),[play,win,apple]);
      assert.equal(await page.locator('#android-apk').isVisible(),false);
      assert.equal(await page.locator('.install-guide').isVisible(),false);
      await page.close();
    }
  } finally {
    server.close();
    await cleanup();
  }
  console.log('Downloads: signed feed, patch selection and download, archive, language and ABI reset passed');
}

try {
  const checks = {reference:()=>motion(true),nova:()=>motion(false),phone,recovery,patches};
  checks.account = () => accountChecks(browser,base);
  for (const key of process.env.CHECKS?.split(',') ?? Object.keys(checks)) await checks[key]();
  assert.deepEqual(errors,[]);
} finally { await browser.close(); }
