'use strict';

// Run on two disposable Android QA profiles with nchat_media_device.dart,
// --dart-define=NOVA_API_BASE_URL=https://nova.invalid and the Auth emulator.
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {randomUUID, createHash} = require('node:crypto');
const {createServer} = require('node:net');
const {createInterface} = require('node:readline');
const {createReadStream, mkdtempSync, existsSync, mkdirSync, writeFileSync, rmSync, statSync, readFileSync} = require('node:fs');
const {join, resolve} = require('node:path');
const {tmpdir} = require('node:os');
const {execFile} = require('node:child_process');
const {promisify} = require('node:util');
const {setTimeout: delay} = require('node:timers/promises');
const {DatabaseSync} = require('node:sqlite');
const run = promisify(execFile);
const [first, second, source] = process.argv.slice(2);
const host = '127.0.0.1';
const emulator = process.env.FIREBASE_AUTH_EMULATOR_HOST;
assert.equal(emulator, '127.0.0.1:9099');
assert.equal(process.env.GCLOUD_PROJECT, 'demo-nova-nchat');
assert.notEqual(first,second);
const playback = process.argv.includes('--playback');
const pkg = playback ? 'app.kumaanime.mediaqa' : 'app.kumaanime';
const platform = source === '--platform';
const journey = source === '--profile-sessions' || platform;
const coverage = journey && process.argv.includes('--coverage');
const reversePorts = [38763,38766,9099,...(coverage ? [9199,38767] : [])];
let billing;
const files = journey ? [] : playback ? ['photo.jpg','trip.mp4','wide.mov'] : ['photo.jpg','trip.mp4','memo.m4a','motion.gif','notes.pdf','archive.zip','badge.png','sample.bin'];
for(const name of files) assert.ok(statSync(join(source,name)).size>0);
const dir = mkdtempSync(join(tmpdir(),'nova-media-devices-'));
const evidence=resolve(playback ? 'build/media-qa/frames' : journey ? 'build/qa19/frames' : 'output/nchat-media');
mkdirSync(evidence,{recursive:true});
process.env.NOVA_DATABASE=join(dir,'chat.sqlite');
process.env.NOVA_MEDIA_DIR=join(dir,'private');
process.env.NOVA_MEDIA_CLEAN_SECONDS='2';
process.env.NOVA_MEDIA_USER_BANDWIDTH='16777216';
process.env.NOVA_MEDIA_BANDWIDTH='33554432';
if (playback) {
  process.env.NOVA_MEDIA_PEER_BYTES='0';
  process.env.NOVA_NCHAT_OUTBOX='0';
}
const {gateway}=require('./nchat.cjs');
const {db,auth}=require('../functions/lib/src/core/firebase.js');
const {server,stopLive}=gateway({mode:'active'});
const media=new DatabaseSync(join(dir,'private/media.sqlite'));
const transfer=id=>media.prepare('SELECT state,stored,next,published,messageId FROM transfers WHERE id=?').get(id);
const blob=id=>join(dir,'private/ciphertext',id);
const sockets=new Set();
const accounts=[];
const owners=new Map();
const requests=[];
const listener=server.listeners('request')[0];
server.removeListener('request',listener);
server.on('request',(req,res)=>{
  const fixture=req.url.match(/^\/v2\/fixtures\/([a-zA-Z0-9.]+)$/)?.[1];
  if(req.method==='GET'&&files.includes(fixture))return createReadStream(join(source,fixture)).pipe(res);
  const op=req.url.match(/^\/v2\/media\/([a-f0-9]{32})\/(\d+)$/);
  if(op)requests.push({method:req.method,id:op[1],index:Number(op[2])});
  listener(req,res);
});

async function account(index){
  const email=`nova-media-${randomUUID()}@example.test`, password=randomUUID();
  const user=await auth.createUser({email,password,emailVerified:true});
  const uid=user.uid;
  accounts.push(uid);
  await db.doc(`users/${uid}`).set({uid,nickname:index===0?'Ayu':'Raka',role:index===0?'admin':'member',anonymous:false,chatPolicyVersion:2});
  return {email,password,uid};
}
async function adb(serial,...args){
  assert.match(serial,/^emulator-\d+$/);
  return (await run('adb',['-s',serial,...args],{encoding:'buffer',maxBuffer:10*1024*1024,timeout:40000})).stdout;
}
async function guard(serial){
  const uid=(await adb(serial,'shell','am','get-current-user')).toString().trim();
  if (playback) {
    assert.equal((await adb(serial,'shell','getprop','ro.boot.qemu')).toString().trim(),'1');
    assert.match((await adb(serial,'shell','getprop','ro.boot.qemu.avd_name')).toString().trim(),/^media[12]$/);
  } else {
    assert.match(uid,/^[1-9]\d*$/);
    assert.ok((await adb(serial,'shell','pm','list','users')).toString().includes(`UserInfo{${uid}:nova-local-qa:`));
  }
  if(owners.has(serial))assert.equal(owners.get(serial),uid);
  owners.set(serial,uid);
  return uid;
}
async function attach(serial,credentials,restart=false){
  const user=await guard(serial);
  const bridge=createServer();
  bridge.listen(0,host);
  await once(bridge,'listening');
  const connected=once(bridge,'connection',{signal:AbortSignal.timeout(120000)});
  let socket;
  try{
    for (const device of reversePorts) {
      const port = device === 38763 ? bridge.address().port : device === 38766 ? server.address().port :
        device === 38767 ? billing.port : device;
      await adb(serial,'reverse',`tcp:${device}`,`tcp:${port}`);
    }
    // An interrupted external picker can still own the task after force-stop.
    await adb(serial,'shell','am','start','--user',user,'-S','-f','0x10008000','-n',`${pkg}/app.kumaanime.MainActivity`);
    [socket]=await connected;
  }finally{bridge.close();}
  sockets.add(socket);
  socket.once('close',()=>sockets.delete(socket));
  socket.on('error',()=>{});
  const stream=createInterface({input:socket});
  const lines=stream[Symbol.asyncIterator]();
  async function read(stage){
    let timer;
    try{
      const reply=await Promise.race([lines.next(),new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error(`${serial} timeout ${stage}`)),100000);})]);
      assert.equal(reply.done,false,`disconnected at ${stage}`);
      const parsed=JSON.parse(reply.value);
      if(typeof parsed.failed==='string')throw new Error(`${serial} ${stage} ${JSON.stringify(parsed)}`);
      if(parsed.errors)throw new Error(`${serial} ${stage} UI errors: ${parsed.errors}`);
      return parsed;
    }finally{clearTimeout(timer);}
  }
  async function call(action,data={}){
    socket.write(`${JSON.stringify({action,...data})}\n`);
    return read(action);
  }
  assert.ok((await read('ready')).ready);
  const session=await call('login',{...credentials,restart,playback});
  assert.ok(session.member&&!session.drive);
  console.log('Android profile',serial,'network',session.network,'restart',restart);
  return {serial,session,call,async close(){
    await guard(serial);
    await adb(serial,'shell','am','force-stop','--user',user,pkg);
    socket.destroy();
  }};
}
async function until(label,read,valid,seconds=100){
  const start=Date.now();
  let state;
  do{
    state=await read();
    if(valid(state))return state;
    await delay(350);
  }while(Date.now()-start<seconds*1000);
  throw new Error(`${label}: ${JSON.stringify(state)}`);
}
async function capture(peer,name){
  await guard(peer.serial);
  await delay(950);
  const bytes=Buffer.from((await peer.call('capture')).pixels,'base64');
  assert.equal(bytes.subarray(1,4).toString(),'PNG');
  writeFileSync(join(evidence,`${name}.png`),bytes);
}
const started=Date.now();
async function main(){
  server.listen(0,host);
  await once(server,'listening');
  const [a,b]=await Promise.all([account(0),account(1)]);
  console.log('Two authenticated QA profiles, isolated chat and media stores');
  if (platform) {
    const {verifyPlatform} = require('./device-platform-coverage.cjs');
    return verifyPlatform({a,b,first,second,attach,until,db,capture,adb,guard});
  }
  if (journey) {
    const {profileSessions} = require('./device-profile-sessions.cjs');
    if (coverage) {
      const {startBilling} = require('./device-profile-coverage.cjs');
      billing = await startBilling(dir,auth,a.uid);
      await db.doc(`users/${a.uid}`).update({role:'moderator'});
    }
    return profileSessions({a,b,first,second,attach,until,db,capture,coverage,adb,guard});
  }
  const rooms=['direct','group','community','clan'];
  for(const room of rooms)await db.doc(`chats/${room}`).set({participants:[a.uid,b.uid],kind:room==='clan'?'group':room,name:room,ownerId:a.uid,...(room==='clan'?{clanId:'reading'}:{})});
  if (playback) {
    const {exercisePlayback} = require('./device-playback-coverage.cjs');
    return exercisePlayback({first, second, a, b, attach, transfer, requests, until, adb, evidence, db, source});
  }
  let [sender,receiver]=await Promise.all([attach(first,a),attach(second,b)]);
  const send=async(room,type,name,extras={})=>{
    const result=await sender.call('send',{room,type,name,...extras});
    return {...result,room,type,name};
  };
  async function published(item){
    const state=await until(`send ${item.name}`,()=>sender.call('state',item),s=>s.message&&!s.pending);
    const row=transfer(item.id);
    assert.equal(row.published,1);
    const message=await db.doc(`chats/${item.room}/messages/${state.message}`).get();
    assert.equal(message.get('mediaUrl'),`https://media.nchat.invalid/v1/${item.id}`);
    assert.equal(message.get('fileSize'),state.bytes);
    assert.equal(message.get('clientMessageId'),item.operation);
    if(state.quality==='original')assert.equal(state.checksum,createHash('sha256').update(readFileSync(join(source,item.name))).digest('hex'));
    return {...item,...state};
  }
  async function verified(item){
    const local=await until(`receive ${item.name}`,()=>receiver.call('state',item),r=>r.message===item.message);
    assert.equal(local.checksum,item.checksum);
    assert.equal(local.bytes,item.bytes);
    assert.equal(local.sent,false);
    await until('cleanup',async()=>transfer(item.id),r=>r.state==='delivered'&&r.stored===0&&!existsSync(blob(item.id)));
    assert.equal(media.prepare('SELECT sum(acknowledged) n FROM recipients WHERE id=?').get(item.id).n,1);
    console.log('verified',item.name,item.room,item.bytes,requests.some(r=>r.id===item.id&&r.method==='PUT')?'VPS':'WebRTC');
  }
  assert.ok((await receiver.call('auto',{enabled:true})).enabled);
  const hd=await published(await send('direct','image','photo.jpg',{hd:true,caption:'Pulang sore'}));
  assert.equal(hd.quality,'hd');assert.ok(hd.width>1000);
  await receiver.call('reconcile');
  await verified(hd);
  const direct=!requests.some(row=>row.id===hd.id);
  assert.equal((await receiver.call('receive',hd)).quality,'hd');
  await capture(receiver,'image-hd');
  assert.ok(!(await receiver.call('auto',{enabled:false})).enabled);
  const fallback=await published(await send('direct','file','notes.pdf'));
  console.log('Auto-download disabled; waiting for explicit retrieval');
  assert.equal(transfer(fallback.id).state,'published');
  assert.ok(existsSync(blob(fallback.id)));
  assert.equal((await receiver.call('state',fallback)).message,null);
  assert.equal((await receiver.call('receive',fallback)).mime,'application/pdf');
  await verified(fallback);
  await capture(receiver,'document');
  const device=sender.session.device;
  await receiver.close();
  await sender.call('network',{stopAt:3});
  const video=await send('direct','video','trip.mp4');
  const incomplete=await until('interrupted upload',()=>sender.call('state',video),s=>s.offline&&s.pending&&s.phase==='queued');
  assert.equal(incomplete.message,'');assert.equal(transfer(video.id).next,3);
  assert.equal(transfer(video.id).published,0);
  await capture(sender,'outbox-offline');
  await sender.close();
  sender=await attach(first,a,true);
  assert.equal(sender.session.device,device);
  const complete=await published(video);
  assert.ok(complete.duration>=14&&complete.bytes>10*1024*1024);
  const chunks=requests.filter(row=>row.id===video.id&&row.method==='PUT').map(row=>row.index);
  assert.deepEqual(chunks,Array.from({length:chunks.length},(_,i)=>i));
  assert.equal(transfer(video.id).state,'published');
  assert.ok(statSync(blob(video.id)).size>complete.bytes);
  const sealedHash=createHash('sha256').update(readFileSync(blob(video.id))).digest('hex');
  assert.notEqual(sealedHash,complete.checksum);
  const attachments=[];
  for(const [room,type,name,extras] of [['group','audio','memo.m4a',{voice:true}],['clan','file','archive.zip'],['community','gif','motion.gif'],['group','sticker','badge.png'],['community','file','sample.bin'],['clan','audio','memo.m4a']]){
    attachments.push(await send(room,type,name,extras));
  }
  for(const [i,item] of attachments.entries())attachments[i]=await published(item);
  const report=await sender.call('report');assert.equal(report.pending,attachments.length+1);
  assert.ok(report.stored>complete.bytes);
  console.log('queued for offline recipient',report,'resumed PUT count',chunks.length);
  await sender.call('screen',{page:'monitor'});await capture(sender,'monitor');
  await sender.close();
  receiver=await attach(second,b,true);
  await receiver.call('auto',{enabled:false});
  await receiver.call('network',{stopDownload:3});
  const interrupted=await receiver.call('receive',complete);
  assert.equal(interrupted.failed,true);
  assert.equal((await receiver.call('state',complete)).message,null);
  assert.equal(transfer(complete.id).state,'published');
  await receiver.call('network',{offline:false});
  await receiver.call('auto',{enabled:true});
  await verified(complete);
  const received=requests.filter(r=>r.method==='GET'&&r.id===complete.id).map(r=>r.index);
  assert.deepEqual(received,chunks);
  console.log('resumed download at chunk 3; no repeated PUT or GET');
  for(const item of attachments)await verified(item);
  await receiver.call('receive',complete);await capture(receiver,'video');
  await receiver.call('receive',attachments[0]);await capture(receiver,'voice');
  await receiver.call('screen',{page:'storage'});await capture(receiver,'storage');
  await receiver.call('screen',{page:'backup'});await capture(receiver,'backup');
  await receiver.call('network',{offline:true});
  const cache=await receiver.call('offline-open',hd);
  assert.ok(cache.identical&&cache.preview&&cache.freed>0);
  assert.ok((await receiver.call('offline-open',complete)).identical);
  assert.equal(media.prepare('SELECT count(*) n FROM transfers').get().n,attachments.length+3);
  assert.equal(media.prepare('SELECT sum(stored) n FROM transfers').get().n,0);
  console.log('offline original and clear-cache',cache,'elapsed ms',Date.now()-started);
  await guard(second);
  try{
    await adb(second,'shell','svc','wifi','disable');
    const mobile=await until('switch to cellular',()=>receiver.call('preference'),s=>['mobile','roaming','cellular'].includes(s.network),45);
    console.log('network after Wi-Fi handoff',mobile.network);
    assert.ok((await receiver.call('offline-open',hd)).identical);
  }finally{await adb(second,'shell','svc','wifi','enable');}
  await receiver.call('logout');await receiver.close();
  assert.ok(direct,'direct online test used fallback instead of DataChannel');
}
main().catch(error=>{console.error(error);process.exitCode=1;}).finally(async()=>{
  for(const socket of sockets)socket.destroy();
  for(const [serial,user] of owners){
    if(await guard(serial).catch(()=>null)===user)await adb(serial,'shell','am','force-stop','--user',user,pkg);
    for(const port of reversePorts)await adb(serial,'reverse','--remove',`tcp:${port}`).catch(()=>{});
  }
  stopLive();server.closeAllConnections();await new Promise(resolve=>server.close(resolve));
  if (billing) await billing.close();
  media.close();await db.terminate();
  for(const uid of accounts)await auth.deleteUser(uid);
  rmSync(dir,{recursive:true,force:true});
});
