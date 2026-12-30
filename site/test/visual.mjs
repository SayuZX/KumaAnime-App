import assert from 'node:assert/strict';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {chromium} from 'playwright';
import sharp from 'sharp';

const base = process.env.SITE_URL || 'http://127.0.0.1:4180/';
const reference = 'https://justshivv.github.io/Opentune/';
const root = resolve(process.env.CAPTURES || '.visual');
const sizes = [[320,568],[360,800],[375,812],[390,844],[412,915],[430,932],[768,1024],[1024,1366],[1280,720],[1366,768],[1440,900],[1536,864],[1920,1080]];
const primary = ['.nav-in','.nav .btn','.hero','.hero-in','.hero-copy','h1','.lede','.hero .btn-row','.hero .btn-primary','.hero .btn-row a:nth-child(2)','.hero-meta','#np','.np-art','.np-meta','.np-ctl','.np-dock','.np-note'];
const sections = ['.platforms','#features','.chapter','.karaoke','.looks-head','.looks','.looks figure','.looks .screen','.trio','.trio .screen','.sound','.specs','.faq','.faq summary','.closing','.footer'];
const variants = process.env.VARIANTS?.split(',') ?? ['baseline','en','id'];
const browser = await chromium.launch({channel:process.env.CHROME_CHANNEL || undefined, args:['--disable-gpu']});
const report = [];
const failures = [];
const pathFor = (mode, width) => join(root, mode, String(width));

async function capture(mode, width, height) {
  const ref = mode === 'baseline';
  const page = await browser.newPage({viewport:{width,height}, isMobile:width<=1024, hasTouch:width<=1024, deviceScaleFactor:1});
  const path = pathFor(mode,width);
  page.on('pageerror',error=>failures.push([mode,width,error.message]));
  page.on('response',response=>{
    if (!ref && response.status()>=400) failures.push([mode,width,response.status(),response.url()]);
  });
  try {
    await page.goto(ref ? reference : new URL(mode==='id'?'id/':'',base).href,{waitUntil:'load'});
    await page.waitForFunction(()=>!document.querySelector('#splash,#splashCanvas'),null,{timeout:6000});
    await page.evaluate(()=>document.fonts.ready);
    if (!ref) await page.locator('#np.interactive').waitFor({state:'attached'});
    await page.waitForTimeout(750);
    const snapshot = await page.evaluate(selectors=>{
      const metrics = {};
      for (const selector of selectors) {
        const el = document.querySelector(selector);
        const {x,y,width,height} = el.getBoundingClientRect();
        const {fontSize,lineHeight,letterSpacing,padding,margin,borderRadius} = getComputedStyle(el);
        metrics[selector] = {x,y,width,height,fontSize,lineHeight,letterSpacing,padding,margin,borderRadius};
      }
      return {metrics,scrollWidth:document.documentElement.scrollWidth,
        overflow:[...document.querySelectorAll('a,button,summary,h1,h2,figcaption')].filter(e=>e.clientWidth&&e.scrollWidth-e.clientWidth>2).map(e=>e.outerHTML.slice(0,100)),
        text:document.querySelector('.hero-copy').innerText};
    }, [...primary,...sections]);
    await writeFile(`${path}.json`,JSON.stringify(snapshot,null,2));
    await page.screenshot({path:`${path}.png`});
    if (!ref) {
      assert.equal(snapshot.scrollWidth,width, `Document wider than ${width}`);
      assert.deepEqual(snapshot.overflow, [], 'Clipped labels');
      const {metrics} = JSON.parse(await readFile(`${pathFor('baseline',width)}.json`));
      const delta = {};
      for (const key of [...primary,...sections]) {
        const actual = snapshot.metrics[key];
        const expected = metrics[key];
        delta[key] = Object.fromEntries(['x','y','width','height'].map(k=>[k,Number((actual[k]-expected[k]).toFixed(2))]));
        for (const field of ['fontSize','letterSpacing','lineHeight','padding','margin','borderRadius']) {
          if (actual[field] !== expected[field]) delta[key][field] = [expected[field],actual[field]];
        }
      }
      const max = keys => Math.max(...keys.flatMap(s=>['x','y','width','height'].map(k=>Math.abs(delta[s][k]))));
      const frame = max(['.nav-in','.hero-in','h1','.hero .btn-row','#np','.np-art']);
      const {metrics: boxes} = snapshot;
      const title = boxes.h1, actions = boxes['.hero .btn-row'], player = boxes['#np'];
      assert.ok(title.y + title.height <= actions.y, 'Heading overlaps actions');
      assert.ok(width > 900 ? actions.x + actions.width <= player.x : actions.y + actions.height <= player.y,
        'Home actions overlap the player');
      assert.ok(player.width > 0 && player.x >= 0 && player.x + player.width <= width, 'Player outside the viewport');
      report.push({mode,width,height,frame,primary:max(primary),delta});
      console.log(`${mode} ${width}×${height} frame ${frame}px, player Δy ${delta['#np'].y}px, title Δy ${delta.h1.y}px`);
      const before = `${pathFor('baseline',width)}.png`;
      const opacity = await sharp(`${path}.png`).removeAlpha().ensureAlpha(.5).png().toBuffer();
      await sharp(before).composite([{input:opacity}]).jpeg({quality:90}).toFile(`${path}-overlay.jpg`);
      await sharp({create:{width:2*width,height,channels:3,background:'black'}}).composite([{input:before,left:0,top:0},{input:`${path}.png`,left:width,top:0}]).jpeg({quality:90}).toFile(`${path}-pair.jpg`);
    }
    // Activate native lazy loads, then freeze motion with a real system preference
    // so offscreen scroll-timeline entries are visible in the full-page capture.
    const full = await page.evaluate(()=>document.body.scrollHeight);
    for (let y=height; y<full; y+=height) {
      await page.evaluate(top=>scrollTo({top,behavior:'instant'}),y);
      await page.waitForTimeout(45);
    }
    await page.emulateMedia({reducedMotion:'reduce'});
    if (!ref) {
      const rail = page.locator('#looksRail');
      await rail.scrollIntoViewIfNeeded();
      for (let stop=0; stop<8 && !await page.locator('#looksNext').isDisabled(); stop++) {
        await rail.press('ArrowRight');
        await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(resolve)));
      }
      await page.waitForFunction(()=>document.querySelector('#looksNext').disabled);
      await page.waitForFunction(()=>[...document.querySelectorAll('#looksRail img')].every(e=>e.complete && e.naturalWidth));
      await rail.press('Home');
      await page.waitForFunction(()=>document.querySelector('#looksPrev').disabled);
      await page.locator('#world').scrollIntoViewIfNeeded();
      await page.locator('#world img').evaluate(img=>img.decode());
    }
    await page.evaluate(()=>scrollTo({top:0,behavior:'instant'}));
    await page.waitForTimeout(350);
    await page.screenshot({path:`${path}-full.jpg`,type:'jpeg',quality:88,fullPage:true});
    if (!ref) {
      const broken = await page.evaluate(()=>[...document.images].filter(img=>!img.naturalWidth).map(img=>img.src));
      assert.deepEqual(broken, [], 'Images failed to decode');
    }
  } finally { await page.close(); }
}

try {
  for (const mode of variants) {
    await mkdir(join(root, mode),{recursive:true});
    const jobs = sizes.filter(([w])=>!process.env.WIDTHS || process.env.WIDTHS.split(',').includes(String(w)));
    await Promise.all(Array.from({length:3}, async()=>{
      while (jobs.length) {
        const [width,height]=jobs.shift();
        try { await capture(mode,width,height); }
        catch(error) { failures.push([mode, width, error.message]); }
      }
    }));
  }
} finally { await browser.close(); }
await writeFile(join(root,'comparison.json'),JSON.stringify(report.sort((a,b)=>a.width-b.width),null,2));
assert.deepEqual(failures,[]);
