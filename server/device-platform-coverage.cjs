'use strict';

const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {randomUUID} = require('node:crypto');
const {resolve} = require('node:path');

// A browser can resume a first-run or consent screen before it owns window
// focus. Only attest to Android's handoff, not to the destination rendering.
function resumedBrowser(activities, user, handler) {
  const component = handler.trim().split('\n').at(-1).trim();
  const pkg = /^([\w.]+)\/[\w.$]+$/.exec(component)?.[1];
  if (!pkg || pkg === 'android' || pkg === 'app.kumaanime' || /resolveractivity|chooseractivity/i.test(component)) return null;
  for (const line of activities.split('\n')) {
    const record = /\btopResumedActivity=ActivityRecord\{\S+\s+u(\d+)\s+([\w.]+)\/([\w.$]+)/.exec(line);
    if (!record || record[1] !== String(user) || record[2] !== pkg) continue;
    if (/resolveractivity|chooseractivity/i.test(record[3])) return null;
    return /firstrun|consent|onboarding|tosactivity/i.test(record[3]) ? 'first-run' : 'resumed';
  }
  return null;
}

// Isolated Firebase Auth and Android profiles are required by the parent driver.
// No project token or merchant endpoint may be used by this harness.
async function verifyPlatform({a,b,first,second,attach,until,db,adb,guard}) {
  const [phone,visitor] = await Promise.all([attach(first,a),attach(second,b)]);
  let tablet = visitor;
  const room = [a.uid,b.uid].sort().join('_');
  await db.doc(`chats/${room}`).set({kind:'direct',participants:[a.uid,b.uid],unread:{}});
  const step = (peer, operation, data={}) => peer.call('platform',{step:operation,...data});
  const user = await guard(second);
  async function select(label, pattern) {
    // The Android picker animates its sheet while the controls already exist
    // in the accessibility tree. Tap only after its screen coordinates settle.
    let last;
    const bounds = await until(label,async()=>{
      const xml = (await adb(second,'shell','uiautomator dump /data/local/tmp/nova-picker.xml >/dev/null && cat /data/local/tmp/nova-picker.xml')).toString();
      const node = xml.match(/<node [^>]+>/g)?.find(tag=>pattern.test(tag) && tag.includes('enabled="true"'));
      const current = node?.match(/bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"/);
      const stable = current && last === current[0];
      last = current?.[0];
      return stable ? current.slice(1).map(Number) : null;
    },v=>v?.length===4,40);
    const [x1,y1,x2,y2] = bounds;
    await guard(second);
    await adb(second,'shell','input','tap',String((x1+x2)>>1),String((y1+y2)>>1));
  }
  async function fixture(collection, name, mime, folder, source) {
    const uri = `content://media/external/${collection}`;
    const query = async () => (await adb(second,'shell','content','query','--user',user,'--uri',uri,'--projection','_id:_display_name:_size')).toString()
      .split('\n').find(line=>line.includes(`_display_name=${name},`));
    const original = await query();
    const size = require('node:fs').statSync(resolve(__dirname,'..',source)).size;
    if (original) {
      assert.ok(original.includes(`_size=${size}`));
      return;
    }
    await adb(second,'shell','content','insert','--user',user,'--uri',uri,'--bind',`_display_name:s:${name}`,
      '--bind',`mime_type:s:${mime}`,'--bind',`relative_path:s:${folder}/`);
    const row = await query();
    const id = row.match(/_id=(\d+)/)[1];
    execFileSync('adb',['-s',second,'exec-in','content','write','--user',user,'--uri',`${uri}/${id}`],
      {input:require('node:fs').readFileSync(resolve(__dirname,'..',source)),timeout:15000});
    await until('MediaStore indexing',query,r=>r?.includes(`_size=${size}`),15);
  }
  await fixture('downloads','NovaFixture.ttf','font/ttf','Download','lib/assets/fonts/NotoSans-Regular.ttf');
  await step(tablet,'pickFont');
  await select('system font picker',/text="NovaFixture\.ttf"/);
  const font = await step(tablet,'fontResult');
  assert.ok(font.loaded && font.name==='NovaFixture.ttf' && font.cleared);
  console.log('Android DocumentsUI → custom font import → loaded → system font');
  await fixture('images/media','NovaPortrait.jpg','image/jpeg','Pictures','lib/assets/images/profile_banner.jpg');
  const album = (await adb(second,'shell','content','query','--user',user,'--uri','content://media/external/images/media','--projection','_display_name')).toString();
  assert.equal(album.split('\n').filter(line=>line.startsWith('Row:')).length,1,'An empty disposable photo library is required');
  await tablet.call('room',{room,id:a.uid});
  await step(tablet,'pickPhoto');
  await select('photo picker',/content-desc="Photo taken on /);
  await select('confirm selection',/text="Done"/);
  assert.equal((await step(tablet,'review')).fullAccess,false);
  await tablet.call('coverage',{step:'cancelPreview'});
  assert.equal((await db.collection(`chats/${room}/messages`).get()).size,0);
  console.log('Android photo picker → one preview, no library permission and no send on cancel');
  const movie = execFileSync('ffmpeg',['-v','error','-f','lavfi','-i','testsrc2=size=320x180:rate=20',
    '-an','-t','6','-c:v','libx264','-pix_fmt','yuv420p','-movflags','frag_keyframe+empty_moov','-f','mp4','pipe:1']);
  const picture = await step(phone,'pip',{bytes:movie.toString('base64')});
  assert.ok(picture.pip && picture.width===320);
  const inPip = async () => (await adb(first,'shell','dumpsys','activity','activities')).toString().split('\n')
    .some(line=>line.includes('app.kumaanime') && line.includes('mode=pinned'));
  await until('PiP activity',inPip,active=>active,12);
  await adb(first,'shell','am','start','--user',await guard(first),'-W','-n','app.kumaanime/.MainActivity');
  await until('PiP exit',inPip,active=>!active,12);
  assert.ok((await step(phone,'restore')).playing);
  console.log('H.264 video → Android PiP → resumed full-screen playback');

  const {messaging} = require('../functions/lib/src/core/firebase.js');
  const {startOutbox} = require('../functions/lib/src/nchat/outbox.js');
  const messages = [];
  // Retain SDK serialization, but deliver data locally to the Android receiver
  // rather than accessing FCM credentials or contacting a real device.
  messaging.enableLegacyHttpTransport();
  messaging.messagingRequestHandler.httpClient.send = async request => {
    messages.push(request.data.message);
    return {status:200,data:{name:`projects/demo-nova-nchat/messages/${messages.length}`}};
  };
  delete process.env.FIRESTORE_EMULATOR_HOST;
  process.env.NOVA_NCHAT_OUTBOX = '1';
  const installation = randomUUID();
  assert.ok((await step(phone,'registerAlerts',{installation})).alerts);
  await tablet.call('logout');
  await tablet.close();
  tablet = await attach(second,a);
  await tablet.call('sessions');
  const stop = startOutbox();
  try {
    await until('login alert',()=>db.collection('nchat_outbox').get(),s=>s.empty && messages.length>0,15);
    assert.equal(messages.length,1);
    const [{token,data}] = messages;
    assert.equal(token,installation);
    assert.equal(data.kind,'security');
    assert.equal(data.recipientUid,a.uid);
    await adb(first,'shell','input','keyevent','KEYCODE_HOME');
    assert.equal((await step(phone,'notify',{data,addressed:true})).displayed,1);
    assert.equal((await step(phone,'notify',{data})).displayed,0);
    assert.equal((await step(phone,'notify',{data:{...data,recipientUid:b.uid,updateId:randomUUID()}})).displayed,0);
    console.log('Two installations → durable login alert → SDK payload → Android background notification once; replay and wrong recipient suppressed');
  } finally { stop(); }
  await adb(first,'shell','am','start','--user',await guard(first),'-W','-n','app.kumaanime/.MainActivity');
  const handler = (await adb(second,'shell','cmd','package','resolve-activity','--brief','--user',user,
    '-a','android.intent.action.VIEW','-d','https://github.com/SayuZX/KumaAnime-App/releases')).toString();
  await step(tablet,'releases');
  const state = await until('external release handler',async()=>{
    const activities = (await adb(second,'shell','dumpsys','activity','activities')).toString();
    return resumedBrowser(activities,user,handler);
  },Boolean,40);
  console.log('About → What’s new: browser handoff only; destination not verified:',state);
  await adb(second,'shell','am','start','--user',await guard(second),'-W','-n','app.kumaanime/.MainActivity');
  await Promise.all([phone.call('logout'),tablet.call('logout')]);
  assert.notEqual(state, 'first-run', 'Browser setup requires user consent; release navigation not verified');
}

module.exports = {verifyPlatform,resumedBrowser};
