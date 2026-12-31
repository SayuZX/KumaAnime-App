'use strict';

// Android USB only. Two temporary accounts on a separate Nova SQLite file.
// Provider fixtures exercise HTTP chunking, a lost thumbnail and a rotated file ID.
const assert = require('node:assert/strict');
const {execFileSync: exec} = require('node:child_process');
const {randomBytes, randomUUID} = require('node:crypto');
const {once} = require('node:events');
const {readFileSync, mkdirSync, mkdtempSync, writeFileSync, rmSync} = require('node:fs');
const {createRequire} = require('node:module');
const {createServer} = require('node:net');
const {tmpdir} = require('node:os');
const {resolve, join} = require('node:path');
const {createInterface} = require('node:readline');
const {setTimeout: wait} = require('node:timers/promises');
const {gzipSync} = require('node:zlib');

const dir = mkdtempSync(join(tmpdir(), 'nchat-import-'));
const root = resolve(__dirname, '..');
const apk = resolve(process.argv[2] || join(root, 'build/bunny-qa/app/outputs/flutter-apk/app-debug.apk'));
const pkg = 'app.kumaanime.importqa';
const host = '127.0.0.1';
const output = join(root, 'build/nchat-import');
const sdk = createRequire(join(root, 'functions/package.json'));
const express = sdk('express');
const WS = sdk('faye-websocket');
process.env.NOVA_DATABASE = join(dir, 'import.sqlite');
process.env.GCLOUD_PROJECT = 'demo-nova-nchat';
process.env.NOVA_NCHAT_OUTBOX = '0';
const {db} = sdk('./lib/src/core/firebase.js');
const {nchatMessage} = sdk('./lib/src/nchat/messages.js');
const {readData, commitData} = require('./nova-access.cjs');
const {mountIntegrations} = require('./nova-integrations.cjs');
const {mountLive} = require('./nova-live.cjs');
const app = express();
const accounts = new Map();
const files = new Map();
const downloads = new Map();
const pack = {name: 'NovaImportQA', title: 'Nova Import QA', stickers: []};
const room = `import_${randomUUID()}`;
let rotating = false;

async function createAccount(nickname) {
  const uid = randomUUID();
  const ticket = randomBytes(32).toString('hex');
  accounts.set(`Bearer ${ticket}`, {uid, firebase: {sign_in_provider: 'custom'}, exp: Math.floor(Date.now()/1000)+600});
  await db.doc(`users/${uid}`).create({uid, nickname, role:'member', anonymous:false});
  return {uid, ticket};
}
function authenticate(req) {
  const actor = accounts.get(req.headers.authorization);
  if (!actor || actor.exp * 1000 <= Date.now()) throw Object.assign(Error('invalid_session'), {code:'unauthenticated'});
  return actor;
}
function preparePack() {
  const art = name => readFileSync(join(root, `assets/nova_badges/nova_achievements_${name}.webp`));
  const inputs = ['night_owl', 'shooting_star', 'lucky_charm', 'on_fire', 'orbit'];
  const animation = exec('img2webp', ['-loop','0','-d','240',...inputs.map(name => {
    const png = join(dir, `${name}.png`);
    exec('dwebp', [join(root, `assets/nova_badges/nova_achievements_${name}.webp`), '-quiet','-o',png]);
    return png;
  }), '-o','-']);
  const video = exec('ffmpeg', ['-v','error','-nostdin','-f','lavfi','-i',
    'testsrc2=s=96x64:d=1.4:r=15,format=yuva420p,drawbox=x=0:y=0:w=32:h=32:color=black@0:t=fill:replace=1',
    '-c:v','libvpx-vp9','-threads','1','-auto-alt-ref','0','-an','-f','webm','pipe:1']);
  const tgs = gzipSync(JSON.stringify({v:'5.7.4', w:96,h:96, ip:0,op:48,fr:24,assets:[],layers:[{
    ty:1,ind:1,sw:28,sh:28,sc:'#31dfb7',ip:0,op:48,st:0,ks:{o:{a:0,k:100},r:{a:0,k:0},
      a:{a:0,k:[14,14,0]},s:{a:0,k:[100,100,100]},p:{a:1,k:[
        {t:0,s:[15,48,0],h:1},{t:12,s:[48,15,0],h:1},{t:24,s:[81,48,0],h:1},{t:36,s:[48,81,0],h:1},{t:48,s:[15,48,0]}]}}}]}));
  const rows = [['static','webp',art(inputs[0])], ['fallback','webp',art(inputs[1])],
    ['motion','webp',animation], ['vector','tgs',tgs], ['video','webm',video]];
  for (const [i,[id,ext,bytes]] of rows.entries()) {
    const thumbnail = `thumb_${id}`;
    files.set(`${id}.${ext}`, bytes);
    if (id !== 'fallback') files.set(`${thumbnail}.webp`,art(inputs[i]));
    pack.stickers.push({file_id:id,file_unique_id:`stable_${id}`, is_animated:ext==='tgs',is_video:ext==='webm',
      width:96,height:ext==='webm'?64:96,thumbnail:{file_id:thumbnail}});
  }
  files.set('new_static.webp', files.get('static.webp'));
}

async function provider(url, request) {
  const name = new URL(url).pathname.split('/').at(-1);
  if (name === 'getStickerSet') {
    if (request.body.get('name') !== pack.name) return Response.json({ok:false});
    if (rotating) await wait(120);
    const result = structuredClone(pack);
    if (rotating) result.stickers[0].file_id = 'new_static';
    return Response.json({ok:true,result});
  }
  if (name === 'getFile') {
    const id = request.body.get('file_id');
    const file = [...files.keys()].find(f => f.startsWith(`${id}.`));
    if (!file || rotating && id === 'static') return Response.json({ok:false});
    return Response.json({ok:true,result:{file_path:`${id.startsWith('thumb_')?'thumbnails':'stickers'}/${file}`}});
  }
  const data = files.get(name);
  assert.ok(data, `Unknown asset ${name}`);
  downloads.set(name, (downloads.get(name) ?? 0) + 1);
  return new Response(new ReadableStream({async start(c) {
    c.enqueue(data.subarray(0, 32));
    await wait(name === 'thumb_vector.webp' ? 550 : 25);
    c.enqueue(data.subarray(32));
    c.close();
  }}));
}

mountIntegrations(app,{express,authenticate,allow: () => true,db,request:provider,
  config:{TELEGRAM_BOT_TOKEN:'local-import-fixture'}});
app.post(['/v2/data','/v2/nchatMessage'], express.json(), async (req,res) => {
  const actor = authenticate(req);
  const data = req.body;
  if (req.path === '/v2/data') {
    const result = data.writes ? await commitData(db,actor,data) : await readData(db,actor,data);
    return res.json({result});
  }
  const result = await nchatMessage.run({auth:{uid:actor.uid, token:actor},data});
  res.json({result});
});
app.use((error,req,res,next) => {
  console.error('Import QA',req.path,error.code,error.message);
  res.status(400).json({error:{code:error.code}});
});

const adb = (...args) => exec('adb',['-d',...args],{encoding:'utf8',timeout:75000,maxBuffer:12e6}).trim();
async function exercise(bridge, account, peer, role) {
  assert.equal(adb('shell','pm','list','packages',pkg), '', 'Refusing to replace an existing QA package');
  assert.match(adb('install','-R','-t','--user','0',apk), /Success/);
  let client;
  try {
    const connected = once(bridge, 'connection', {signal:AbortSignal.timeout(70000)});
    assert.match(adb('shell','am','start','-W','--user','0','-n',`${pkg}/app.kumaanime.MainActivity`),/Status: ok/);
    [client] = await connected;
    client.setTimeout(45000, () => client.destroy());
    const lines = createInterface({input:client})[Symbol.asyncIterator]();
    const ids = pack.stickers.map(row=>row.file_unique_id);
    for (const stage of ['start', ...(role==='sender'?['picker','offline']:[...ids.map(()=> 'render'), 'replays']), 'done']) {
      if (stage === 'replays') client.setTimeout(90000);
      const {value,done} = await lines.next();
      assert.ok(!done,`Missing ${role} ${stage}`);
      const event = JSON.parse(value);
      if (event.failure) throw Error(`${event.failure}\n${event.at.join('\n')}`);
      assert.equal(event.stage,stage);
      if (stage==='render') assert.equal(event.id, ids.shift());
      if (event.png) writeFileSync(join(output,`${role}-${event.id ?? stage}.png`),Buffer.from(event.png,'base64'));
      console.log(`Pixel ${role}: ${stage}`, event.id ?? '',event.format ?? '');
      if (stage === 'replays' || stage === 'offline') {
        const {png, ...measurement} = event;
        console.log(JSON.stringify(measurement));
        writeFileSync(join(output,`${stage}.json`),JSON.stringify(measurement));
      }
      client.write(JSON.stringify(stage==='start' ? {...account,peer:peer.uid,role,room,ids,link:`https://t.me/addstickers/${pack.name}`} : {})+'\n');
    }
  } finally {
    client?.destroy();
    assert.match(adb('uninstall','--user','0',pkg), /Success/);
  }
}

async function run() {
  const info = exec('aapt',['dump','badging',apk],{encoding:'utf8',maxBuffer:12e6});
  assert.equal(/^package: name='([^']+)'/m.exec(info)?.[1], pkg);
  assert.match(info,/^application-debuggable/m);
  assert.equal(adb('shell','getprop','ro.product.model'),'Pixel 8 Pro');
  assert.equal(adb('shell','am','get-current-user'),'0');
  preparePack();
  mkdirSync(output,{recursive:true});
  const a = await createAccount('Alya'), b = await createAccount('Nara');
  await db.doc(`chats/${room}`).create({kind:'group',ownerId:a.uid,participants:[a.uid,b.uid],name:'Nova Import QA'});
  const server = app.listen(0,host);
  const stop = mountLive(server, db, authenticate, e=>({error:{code:e.code}}), ()=>true,'active');
  const bridge = createServer();
  const ports=[];
  try {
    await once(server,'listening');
    bridge.listen(0,host);
    await once(bridge,'listening');
    for (const [port,target] of [[38785,bridge],[38786,server]]) {
      adb('reverse','--no-rebind',`tcp:${port}`,`tcp:${target.address().port}`);
      ports.push(port);
    }
    const live = new WS.Client(`ws://${host}:${server.address().port}/v2/live`, null, {headers:{Authorization:`Bearer ${b.ticket}`}});
    const frames=[];
    live.on('message', e=>frames.push(JSON.parse(e.data)));
    await once(live,'open');
    live.send(JSON.stringify({id:1,delta:true,watch:{path:`chats/${room}/messages`,order:[['createdAt','desc']],limit:30}}));
    await exercise(bridge,a,b,'sender');
    assert.deepEqual(frames[0].result.docs,[]);
    let rows = [];
    for (const {delta} of frames.slice(1)) rows=delta.map(row=>Number.isInteger(row)?rows[row]:row);
    assert.deepEqual(rows.map(row=>row.data.stickerId).reverse(),pack.stickers.map(item=>item.file_unique_id));
    live.close();
    assert.equal(downloads.get('fallback.webp'),1);
    assert.equal(downloads.get('thumb_static.webp'),1);
    assert.equal(downloads.has('video.webm'),false);
    rotating = true;
    await exercise(bridge,b,a,'recipient');
    assert.equal(downloads.get('new_static.webp'),1);
    assert.equal(downloads.get('fallback.webp'),2);
    const view = await readData(db, accounts.get(`Bearer ${a.ticket}`), {path:`chats/${room}`});
    assert.deepEqual(view.docs[0].data.lastRead[b.uid], rows[0].data.createdAt);
    console.log('Two local accounts: imported, persisted, live, fresh receipt, read; transfer counts', Object.fromEntries(downloads));
  } finally {
    for (const port of ports) adb('reverse','--remove',`tcp:${port}`);
    stop(); bridge.close(); server.closeAllConnections(); server.close();
  }
}
run().catch(error=>{console.error(error);process.exitCode=1;}).finally(async()=>{
  await db.terminate();
  rmSync(dir,{recursive:true,force:true});
});
