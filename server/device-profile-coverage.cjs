'use strict';

const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {resolve} = require('node:path');
const {once} = require('node:events');
const {DatabaseSync} = require('node:sqlite');

async function startBilling(dir, auth, uid) {
  const {createBillingStore} = await import('../tools/nova-billing-server/store.mjs');
  const {createNovaServer} = await import('../tools/nova-billing-server/server.mjs');
  const dbPath = resolve(dir,'test-billing.sqlite');
  const store = createBillingStore({dbPath});
  const ledger = new DatabaseSync(dbPath);
  const until = Date.now()+3600000;
  ledger.prepare('INSERT INTO entitlements VALUES(?,?,?,?)').run(uid,
    JSON.stringify({uid,tierId:'weekly',activeUntil:until}),until,Date.now());
  ledger.close();
  const server = createNovaServer({store, projectId:process.env.GCLOUD_PROJECT,
    routes:{'/subscriptionSyncAccess':{allowAnonymous:false,run:caller=>store.syncAccess(caller)}},
    verifyIdToken: async header => {
      const claims = await auth.verifyIdToken(header.slice('Bearer '.length));
      assert.equal(claims.firebase.sign_in_provider,'password');
      return {uid:claims.uid,anonymous:false};
    }});
  server.listen(0,'127.0.0.1');
  await once(server,'listening');
  return {port:server.address().port, async close(){
    await new Promise(resolve=>server.close(resolve));
    store.close();
  }};
}

const check = (device, step, data = {}) => device.call('coverage', {step, ...data});
const fixture = (banner, alternate = false) => execFileSync('ffmpeg', [
  '-v','error','-i',resolve(__dirname,'..',banner ? 'lib/assets/images/profile_banner.jpg' : 'assets/img/owner.jpg'),
  '-vf',`${alternate ? 'hflip,' : ''}scale=${banner ? '720:240' : '192:192'}`,
  '-frames:v','1','-c:v','mjpeg','-q:v','5','-f','image2pipe','pipe:1',
]).toString('base64');

async function verifyProfiles(context, phone, tablet, room) {
  const {a,b,db,until,capture} = context;
  const owner = (step, data) => check(phone, step, data);
  const visitor = (step, data) => check(tablet, step, {id:a.uid, ...data});
  const participants = [a.uid,b.uid];
  const at = new Date();
  await db.doc(`chats/${room}`).update({lastMessageAt:at,lastSenderId:a.uid});
  assert.ok((await visitor('requests',{room})).accepted);
  assert.ok((await db.doc(`users/${b.uid}/nchatSettings/account`).get()).get('values').acceptedRequests.includes(room));
  console.log('Inbox request accepted on Android and acknowledged by SQLite');
  for (const [id,peer] of [[a.uid,b.uid],[b.uid,a.uid]]) {
    await db.doc(`users/${id}/friends/${peer}`).set({status:'accepted',since:at});
  }
  const names = ['Nova Studio','Nova Readers','Nova Newcomers'];
  for (const [index,kind] of ['group','community','channel'].entries()) {
    await db.doc(`chats/${kind}`).set({kind,name:names[index],visibility:'invite',ownerId:a.uid,
      participants: index === 2 ? [a.uid] : participants,createdAt:at,updatedAt:at,lastMessageAt:at});
  }
  await db.doc('clans/reading').set({name:'Nova Club',tag:'CLB',leaderUid:a.uid,privacy:'public',
    memberCount:1,totalXp:480,createdAt:at});
  await db.doc(`clans/reading/members/${a.uid}`).set({uid:a.uid,role:'leader',xp:480,joinedAt:at});
  await db.doc(`users/${a.uid}`).update({xp:480,clanId:'reading',clanTag:'CLB'});
  await db.doc('clan_invites/qa-reading-invite').set({clanId:'reading',clanName:'Nova Club',expiresAt:new Date(+at+3600000)});
  const audience = async mode => assert.ok((await owner('access',{mode})).saved);
  await audience('everyone');
  await visitor('groups');
  const membership = () => visitor('memberships',{names});
  await until('mutual rooms',membership,r=>r[names[0]] && r[names[1]] && !r[names[2]],25);
  await audience('nobody');
  await until('hide mutual rooms',membership,r=>r.hidden && !names.some(name=>r[name]),20);
  await db.doc('chats/community').update({participants:[a.uid]});
  await db.doc('chats/channel').update({participants});
  await audience('everyone');
  await until('reproject mutual rooms',membership,r=>!r.hidden && r[names[0]] && !r[names[1]] && r[names[2]],25);
  await db.doc('chats/community').update({participants});
  console.log('Mutual group, community and channel reauthorized on the same open tab');
  async function header(name) {
    const rect = await visitor('header');
    assert.equal(rect.left,0);
    assert.equal(rect.width,rect.screen);
    await capture(tablet,name);
  }
  await visitor('invite');
  await header('invite-device');
  await owner('noteSeed');
  await owner('account');
  const note = () => owner('noteRead');
  const draft = await note();
  assert.ok(draft.local && !draft.saved);
  await owner('noteSave');
  await until('explicit note opt-in',note,r=>r.saved && !r.local,18);
  assert.ok((await visitor('noteDenied')).denied);
  await owner('release');
  await owner('account');
  console.log('Explicit note opt-in cleared only the old local copy; visitor denied');
  const image = async (banner,alternate) => {
    const result = await owner('upload',{banner,bytes:fixture(banner,alternate),peer:b.uid});
    const read = await visitor('viewObject',{path:result.path});
    assert.equal(read.hash,result.hash);
    return result.url;
  };
  const banner = await image(true);
  const before = await image(false);
  await visitor('mount',{room});
  const surfaces = ['visitor','contact','room','friends','group','community','clan','leaderboard'];
  const inspect = expected => until('visible photos',()=>visitor('portraits',{expected}),r=>
    surfaces.every(name=>r.screens[name]==='current'),30);
  await inspect(before);
  const avatar = await image(false,true);
  assert.notEqual(before,avatar);
  await inspect(avatar);
  const self = await phone.call('projection');
  assert.ok(self.avatar===avatar && self.banner===banner);
  const decoded = device => until('decoded image',()=>check(device,'photoReady',{expected:avatar}),r=>r.decoded,22);
  await decoded(phone);
  for (const name of surfaces) {
    await visitor('panel',{name});
    await decoded(tablet);
    if (['visitor','contact','group','community','clan'].includes(name)) await header(`${name}-device`);
    else await capture(tablet,`${name}-device`);
  }
  assert.ok((await phone.call('privacy',{mode:'nobody'})).saved);
  await inspect('');
  assert.ok((await phone.call('privacy',{mode:'everyone'})).saved);
  await inspect(avatar);
  assert.equal((await owner('remove')).avatar,'');
  await inspect('');
  assert.equal((await db.doc(`users/${a.uid}`).get()).get('bannerUrl'),banner);
  console.log('02 live avatar, decoding, privacy and removal:', ['account',...surfaces].join(', '));
  console.log('Storage Emulator: cropped images match downloaded bytes, visitor deletion denied, owner deletion confirmed');
  await visitor('release');
  await owner('release');
  const ticket = await visitor('support',{id:'',clientId:'question',message:'QA support'});
  assert.ok(ticket.waiting && ticket.count===1);
  const response = await owner('support',{id:ticket.id,clientId:'answer',message:'QA answer'});
  assert.ok(!response.waiting && response.count===2);
  assert.equal((await visitor('support',{id:ticket.id,clientId:'answer'})).answer,'QA answer');
  console.log('Private support room: requester → moderator → requester');
  const webm = execFileSync('ffmpeg',['-v','error','-f','lavfi','-i','testsrc2=size=96x96:rate=12',
    '-an','-t','1','-c:v','libvpx','-f','webm','pipe:1']).toString('base64');
  const sticker = await owner('sticker',{bytes:webm});
  assert.ok(sticker.width===96 && sticker.paused && sticker.playing);
  console.log('Android WEBM playback paused and resumed through the animation preference');
  const denied = await visitor('icon',{apply:'nova_premium_jade'});
  assert.ok(!denied.active && denied.selection==='default');
  for (const theme of ['onyx','sakura','aurora','glacier','jade']) {
    const id = `nova_premium_${theme}`;
    const icon = await owner('icon',{apply:id});
    assert.ok(icon.active && icon.selection===id);
  }
  const lock = await owner('lock');
  assert.ok(lock.hidden && lock.locked);
}

async function verifyUnlock({guard,adb,until},phone) {
  const serial = phone.serial;
  const user = await guard(serial);
  assert.equal((await check(phone,'icon')).selection,'nova_premium_jade');
  assert.equal((await check(phone,'icon',{apply:'default'})).selection,'default');
  console.log('Launcher alias: unpaid account denied; existing member applied, restarted and reset');
  const restored = await check(phone,'restoredLock');
  assert.ok(restored.locked && restored.chat && restored.secure);
  const sensor = async () => {
    const status = (await adb(serial,'shell','dumpsys','fingerprint')).toString();
    const counts = status.split('\n').find(line=>line.includes('"prints"'));
    return {running:/Fps state: [2-9]/.test(status), ...JSON.parse(counts).prints.find(row=>row.id===Number(user))};
  };
  const initial = await sensor();
  assert.ok(initial.count>0,'Enroll a virtual fingerprint with ID 1 on the temporary QA user first');
  const windows = () => adb(serial,'shell','dumpsys','window','windows').then(v=>v.toString());
  const isSecure = text => text.split(/Window #\d+ Window/).some(block => block.includes('app.kumaanime/.MainActivity') && /\bSECURE\b/.test(block));
  await until('secure application window',async()=>isSecure(await windows()),v=>v,10);
  const unlock = check(phone,'unlock');
  await Promise.all([unlock,(async()=>{
    await until('Android biometric challenge',sensor,s=>s.running,15);
    await guard(serial);
    await adb(serial,'emu','finger','touch','1');
    await adb(serial,'emu','finger','remove');
  })()]);
  const result = await unlock;
  assert.ok(result.separate && !result.protected);
  assert.ok((await sensor()).accept>initial.accept);
  await until('secure flag cleared',async()=>isSecure(await windows()),v=>!v,10);
  const note = await check(phone,'noteRead');
  assert.ok(note.saved && !note.local);
  console.log('Android Keystore after restart, FLAG_SECURE, virtual fingerprint unlock, independent chat relock');
}

async function verifyCamera({guard,adb,until},phone) {
  const serial = phone.serial;
  await guard(serial);
  await check(phone,'camera');
  for (const button of ['shutter_button','done_button']) {
    const match = await until(button, async () => {
      const xml = (await adb(serial,'shell','uiautomator dump /data/local/tmp/nova-camera.xml >/dev/null && cat /data/local/tmp/nova-camera.xml')).toString();
      return new RegExp(`resource-id="com.android.camera2:id/${button}"[^>]*bounds="\\[(\\d+),(\\d+)\\]\\[(\\d+),(\\d+)\\]"`).exec(xml)?.slice(1).map(Number);
    },bounds=>bounds?.length===4,22);
    const [x1,y1,x2,y2] = match;
    await guard(serial);
    await adb(serial,'shell','input','tap',String((x1+x2)>>1),String((y1+y2)>>1));
  }
  await check(phone,'cancelPreview');
  console.log('Native camera → attachment review → cancel without sending');
}

module.exports = {startBilling,verifyProfiles,verifyUnlock,verifyCamera};
