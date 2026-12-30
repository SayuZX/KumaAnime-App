'use strict';

// Run through device-media.integration.cjs so Android user, auth emulator,
// isolated database, TCP reverse mappings and teardown share the same guards.
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {resolve} = require('node:path');

function picture(path, scale) {
  const bytes = execFileSync('ffmpeg', ['-v','error','-i',resolve(__dirname,'../',path),'-vf',`scale=${scale}`,
    '-frames:v','1','-c:v','mjpeg','-q:v','14','-f','image2pipe','pipe:1']);
  const url = `data:image/jpeg;base64,${bytes.toString('base64')}`;
  assert.ok(url.length < 2048);
  return url;
}

async function profileSessions(context) {
  const {a,b,first,second,attach,until,db,capture,coverage} = context;
  const room = [a.uid, b.uid].sort().join('_');
  const ref = db.doc(`chats/${room}`);
  await ref.set({kind:'direct', participants:[a.uid,b.uid],unread:{[a.uid]:0,[b.uid]:0}});
  const banner = picture('lib/assets/images/profile_banner.jpg','72:28');
  const avatar = picture('assets/img/owner.jpg','36:36');
  let [phone, tablet] = await Promise.all([attach(first,a),attach(second,b)]);
  const view = () => tablet.call('projection');
  await tablet.call('profile',{id:a.uid});
  await until('initial visitor',view,r => r.loaded && !r.banner && !r.avatar);
  assert.ok((await phone.call('edit',{banner})).saved);
  await until('new cover',view,r => r.banner === banner);
  console.log('01 live visitor banner');
  assert.ok((await phone.call('edit',{avatar})).saved);
  await until('new portrait',view,r => r.banner === banner && r.avatar === avatar);
  await capture(tablet,'visitor');
  console.log('02 live visitor avatar');
  assert.ok((await phone.call('privacy',{mode:'nobody'})).saved);
  await until('profile redaction',view,r => r.loaded && !r.avatar && !r.banner);
  assert.ok((await phone.call('privacy',{mode:'everyone'})).saved);
  await until('profile visibility restored',view,r => r.avatar === avatar && r.banner === banner);
  console.log('05 privacy redacted and restored on open visitor');
  if (coverage) {
    const {verifyProfiles} = require('./device-profile-coverage.cjs');
    await verifyProfiles(context,phone,tablet,room);
  }
  const saved = await phone.call('publish');
  assert.ok(saved.post && saved.wish);
  assert.ok((await phone.call('theme')).saved);
  const offline = await phone.call('offlineSettings');
  assert.ok(offline.changed && offline.pending && !offline.swipe);
  console.log('11 offline preference pending and applied locally');
  await phone.close();
  phone = await attach(first,a,true);
  const restored = await until('sync on restart',() => phone.call('readback'),r => !r.pending);
  assert.equal(restored.post,saved.post);
  assert.equal(restored.body,'Festival film');
  assert.equal(restored.wish,saved.wish);
  assert.equal(restored.wallpaper,'gradient');
  assert.equal(restored.radius,24);
  assert.equal(restored.style,'rounded');
  assert.equal(restored.swipe,false);
  assert.equal((await db.doc(`users/${a.uid}/nchatSettings/account`).get()).get('values').swipeReply,false);
  console.log('06 07 08 12 board, wishlist, bubble theme, wallpaper and queued settings after process restart');
  if (coverage) {
    const {verifyUnlock} = require('./device-profile-coverage.cjs');
    await verifyUnlock(context,phone);
  }
  await phone.call('room',{room,id:b.uid});
  await capture(phone,'composer');
  if (coverage) {
    const {verifyCamera} = require('./device-profile-coverage.cjs');
    await verifyCamera(context,phone);
    assert.equal((await ref.collection('messages').where('type','==','image').get()).size,0);
  }
  async function message(type) {
    const latest = await until(type, async () => {
      const rows = await ref.collection('messages').where('type','==',type).get();
      return rows.docs.map(doc => ({message:doc.id, ...doc.data()}));
    }, rows => rows.length > 0, 65);
    assert.equal(latest.length,1);
    assert.equal(latest[0].senderId,a.uid);
    assert.match(latest[0].mediaUrl,/^https:\/\/media\.nchat\.invalid\/v1\/[a-f0-9]{32}$/);
    const item = {room,message:latest[0].message,id:latest[0].mediaUrl.split('/').at(-1)};
    const received = await tablet.call('receive',item);
    assert.ok(received.bytes > 0 && !received.failed);
    return latest[0];
  }
  await phone.call('composeImage');
  const image = await message('image');
  assert.ok(image.width > 0 && image.height > 0);
  await capture(phone,'image');
  console.log('09 keyboard image insertion → attachment preview → send → decrypted on device B');
  assert.equal((await phone.call('record',{cancel:true})).active,false);
  assert.equal((await ref.collection('messages').where('type','==','audio').get()).size,0);
  assert.equal((await phone.call('record',{cancel:false})).active,false);
  const voice = await message('audio');
  assert.equal(voice.subtype,'voice');
  assert.ok(voice.duration > 0 && voice.waveform.length > 0);
  await capture(phone,'voice');
  console.log('10 native voice cancel, preview, send and decrypt');
  const one = await phone.call('sessions');
  assert.equal(one.others.length,0);
  await tablet.call('logout');
  await tablet.close();
  tablet = await attach(second,a);
  const two = await tablet.call('sessions');
  const list = await phone.call('sessions');
  assert.deepEqual(two.others,[one.handle]);
  assert.deepEqual(list.others,[two.handle]);
  await capture(phone,'devices');
  console.log('03 both installations listed with distinct current handles');
  const change = (operation,body) => phone.call('sessionAction',{operation,id:two.handle,password:a.password,...body});
  await change('rename',{name:'Studio'});
  assert.equal((await db.doc(`nchat_security/${a.uid}`).get()).get('rows').find(r=>r.handle===two.handle).name,'Studio');
  const after = await change('revoke');
  assert.equal(after.others.length,0);
  const denied = await tablet.call('revoked');
  assert.equal(denied.rejected, true, 'A refreshed device token still reads account data');
  assert.equal(denied.signedOut, true, 'The rejected device did not sign out');
  assert.ok((await phone.call('sessions')).events.includes('revoke'));
  console.log('04 remote access rejected after forced token refresh, revoked device signed out');
  await tablet.close();
  tablet = await attach(second,a);
  const next = await tablet.call('sessions');
  assert.notEqual(next.handle,two.handle);
  assert.deepEqual(next.others,[one.handle]);
  const remote = await until('new installation settings',()=>tablet.call('readback'),r=>r.radius===24);
  assert.equal(remote.swipe,false);
  assert.equal(remote.post,saved.post);
  assert.equal(remote.wish,saved.wish);
  if (coverage) {
    const note = await tablet.call('coverage',{step:'noteRead'});
    assert.ok(note.saved && !note.local);
    const lock = await tablet.call('coverage',{step:'restoredLock'});
    assert.ok(!lock.locked && !lock.chat && !lock.secure);
    console.log('Account-only note recovered; local locks absent on second installation');
  }
  console.log('13 fresh sign-in recovered account settings and content without restoring revoked credentials');
  await Promise.all([phone.call('logout'),tablet.call('logout')]);
}

module.exports = {profileSessions};
