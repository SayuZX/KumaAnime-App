'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync,rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {readData,commitData} = require('./nova-access.cjs');
const {openStore} = require('./nova-store.cjs');
const {search} = require('./nchat-search.cjs');
const {Timestamp} = require('./nova-access-common.cjs');
const actor = uid => ({uid,firebase:{sign_in_provider:'password'}});
const doc = (owner,scope='account')=>`users/${owner}/nchatSettings/${scope}`;
const write = (owner,revision,values,scope)=>({op:'set',path:doc(owner,scope),data:{version:1,revision,values}});
async function fixture(t){
  const directory=mkdtempSync(join(tmpdir(),'nchat-prefs-'));
  const db=openStore(join(directory,'test.sqlite'));
  t.after(async()=>{await db.terminate();rmSync(directory,{recursive:true});});
  for(const uid of ['anna','bruno','cora'])await db.doc(`users/${uid}`).set({uid,role:'member',anonymous:false,bio:'Bio',avatar:'picture',bannerUrl:'banner'});
  const get=async(path,viewer='anna')=>(await readData(db,actor(viewer),{path})).docs[0];
  const set=(op,owner='anna',reads=[])=>commitData(db,actor(owner),{writes:[op],reads});
  return {db,get,set};
}
test('private scopes, invalid device updates and stale cross-device writes remain isolated',async t=>{
  const {get,set}=await fixture(t);
  await set(write('anna',1,{pinned:['r2','r1'],notifications:true}));
  const first=await get(doc('anna'));
  await assert.rejects(get(doc('anna'),'bruno'),{code:'permission-denied'});
  await assert.rejects(set(write('anna',2,{pinned:[]}), 'bruno'),{code:'permission-denied'});
  await set(write('anna',2,{sendReadReceipts:false}));
  await assert.rejects(set(write('anna',2,{pinned:[]}), 'anna',[{path:first.path,version:first.version}]),{code:'aborted'});
  for(const patch of [{galleryPath:'private'},{disableAnimations:true},{language:'en'},{avatarPrivacy:'all'},{motionPercent:100},{pinned:['x','x']}]){
    await assert.rejects(set(write('anna',3,patch)),{code:'invalid-argument'});
  }
  assert.equal((await get('users/anna')).data.nchatPrefs.sendReadReceipts,false);
  assert.deepEqual((await get(doc('anna'))).data.values.pinned,['r2','r1']);
});
test('animation controls are private across sessions and cannot become room overrides', async t => {
  const {get, set} = await fixture(t);
  const values = {decorationEnabled: true, decorationChat: false, decorationMotion: 'profileOnly',
    decorationQuality: 'balanced', decorationDataSaver: false, decorationReduceMotion: true, decorationBatterySaver: false};
  await set(write('anna', 1, values));
  await set(write('anna', 2, {decorationDataSaver: true}));
  assert.deepEqual((await get(doc('anna'))).data.values, {...values, decorationDataSaver: true});
  await assert.rejects(get(doc('anna'), 'bruno'), {code: 'permission-denied'});
  for (const patch of [{decorationQuality:'lite'}, {decorationMotion:'random'}, {decorationChat:'true'}]) {
    await assert.rejects(set(write('anna', 3, patch)), {code:'invalid-argument'});
  }
  await assert.rejects(set(write('anna', 1, values, 'room_main')), {code:'invalid-argument'});
});
test('chat nameplates are a private boolean account preference, not a room or avatar setting', async t => {
  const {get, set} = await fixture(t);
  await set(write('anna', 1, {showNameplatesInChat: false}));
  await assert.rejects(set(write('anna', 2, {showNameplatesInChat: 'true'})), {code: 'invalid-argument'});
  await assert.rejects(set(write('anna', 1, {showNameplatesInChat: true}, 'room_reader')), {code: 'invalid-argument'});
  await assert.rejects(get(doc('anna'), 'bruno'), {code: 'permission-denied'});
  await set(write('anna', 2, {showUnread: true}));
  assert.deepEqual((await get(doc('anna'))).data.values, {showNameplatesInChat: false, showUnread: true});
  await set(write('anna', 3, {showNameplatesInChat: null}));
  assert.deepEqual((await get(doc('anna'))).data.values, {showUnread: true});
});
test('inbox references survive a rejected edit, retry and loss of access to saved content', async t => {
  const {db, get, set} = await fixture(t);
  const stamp = Timestamp.now();
  await db.doc('chats/dm').set({kind: 'direct', participants: ['anna', 'bruno'],
    lastSenderId: 'bruno', lastMessageAt: stamp});
  await db.doc('chats/dm/messages/post').set({senderId: 'bruno', type: 'text', text: 'Meeting', createdAt: stamp});
  const query = patch => search(db, actor('anna'), {owner: 'anna', ...patch});
  const incoming = await query({action: 'requests', rooms: ['dm']});
  assert.deepEqual(incoming.rooms, ['dm']);
  const folder = {id: 'work', name: 'Work', color: 'teal', emoji: '',
    conversationIds: ['dm'], excludedConversationIds: ['team']};
  const values = {acceptedRequests: incoming.rooms, pinned: ['a', 'dm', 'b'],
    archived: ['dm'], folders: [folder], folderTypes: ['work:group'], savedMessages: ['dm/post']};
  await set(write('anna', 1, values));
  const read = async () => (await get(doc('anna'))).data;
  const before = await read();
  assert.deepEqual(before.values, values);
  const edit = {pinned: ['b', 'dm', 'a'], archived: []};
  await assert.rejects(set(write('anna', 2, {...edit, savedMessages: ['dm/post/extra']})), {code: 'invalid-argument'});
  assert.deepEqual(await read(), before);
  await set(write('anna', 2, edit));
  const restored = (await read()).values;
  assert.deepEqual(restored, {...values, ...edit});
  const saved = () => query({action: 'saved', refs: restored.savedMessages, kind: 'messages', query: ''});
  assert.deepEqual((await saved()).hits.map(hit => hit.id), ['post']);
  await db.doc('users/anna/blocks/bruno').set({createdAt: stamp});
  assert.deepEqual((await saved()).hits, []);
  assert.deepEqual((await query({action: 'requests', rooms: ['dm']})).rooms, []);
  await set(write('anna', 3, {savedMessages: [], folders: [], folderTypes: [], acceptedRequests: [], pinned: []}));
  assert.ok(Object.values((await read()).values).every(list => list.length === 0));
});

test('temporary and permanent mute mirror notification state and survive unrelated updates',async t=>{
  const {get,set}=await fixture(t);
  const until=Date.now()+900000;
  const change=(n,values)=>set(write('anna',n,values,'room_reader'));
  await change(1,{muteUntil:until,notifyReplies:false});
  assert.deepEqual((await get('users/anna/mutedChats/reader')).data,{muted:true,until});
  await change(2,{muteUntil:-1});
  await change(3,{wallpaper:'solid'});
  assert.equal((await get('users/anna/mutedChats/reader')).data.until,-1);
  await change(4,{muteUntil:null});
  assert.equal(await get('users/anna/mutedChats/reader'),undefined);
  assert.deepEqual((await get(doc('anna','room_reader'))).data.values,{wallpaper:'solid',notifyReplies:false});
  await assert.rejects(change(5,{callPrivacy:'everyone'}),{code:'invalid-argument'});
});
test('visibility is recalculated on friend, mutual, selected, deny and block changes',async t=>{
  const {db,get,set}=await fixture(t);
  const view=async()=> (await get('users/anna','bruno')).data;
  await set(write('anna',1,{bioPrivacy:'friends',bannerPrivacy:'mutual',avatarPrivacy:'selected'}));
  const hidden=await view();assert.equal(hidden.bio,undefined);assert.equal(hidden.avatar,undefined);assert.equal(hidden.bannerUrl,undefined);
  for(const [a,b] of [['anna','bruno'],['anna','cora'],['bruno','cora'],['cora','anna'],['cora','bruno']]) {
    await db.doc(`users/${a}/friends/${b}`).set({status:'accepted'});
  }
  assert.equal((await view()).bio,'Bio');assert.equal((await view()).bannerUrl,'banner');
  await set(write('anna',2,{selected:['bruno']}));assert.equal((await view()).avatar,'picture');
  await set(write('anna',3,{neverAllow:['bruno']}));assert.equal((await view()).avatar,undefined);
  await set(write('anna',4,{neverAllow:[],alwaysAllow:['bruno'],bioPrivacy:'nobody'}));assert.equal((await view()).bio,'Bio');
  await db.doc('users/anna/blocks/bruno').set({createdAt:Timestamp.now()});assert.equal((await view()).bio,undefined);
});
test('privacy changes are committed before the next viewer read, including presence and last seen', async t => {
  const {db,get,set} = await fixture(t);
  const seen = Timestamp.fromMillis(Math.floor(Date.now() / 1000) * 1000 - 123);
  await db.doc('users/anna').update({online:true,lastSeen:seen,customStatus:'Watching',socialLinks:['https://example.org']});
  const view = async viewer => (await get('users/anna', viewer)).data;
  await set(write('anna',1,{lastSeenPrivacy:'nobody',activityPrivacy:'nobody',connectionsPrivacy:'nobody'}));
  const active = await view('bruno');
  assert.equal(active.online,true);
  assert.equal(active.lastSeen,undefined);
  assert.equal(active.customStatus,undefined);
  assert.equal(active.socialLinks,undefined);
  assert.ok(active.onlineUntil?.$time);
  assert.notDeepEqual(active.onlineUntil.$time,[seen.seconds + 100,seen.nanoseconds]);
  await set(write('anna',2,{onlinePrivacy:'nobody',lastSeenPrivacy:'selected',selected:['bruno']}));
  const bruno = await view('bruno');
  assert.equal(bruno.online,undefined);
  assert.equal(bruno.onlineUntil,undefined);
  assert.deepEqual(bruno.lastSeen.$time,[seen.seconds,seen.nanoseconds]);
  assert.equal((await view('cora')).lastSeen,undefined);
  await set(write('anna',3,{onlinePrivacy:null,lastSeenPrivacy:null,showLastSeen:false}));
  assert.equal((await view('bruno')).lastSeen,undefined);
  assert.ok((await view('anna')).lastSeen);
  await set(write('anna',4,{showLastSeen:null,showOnline:false}));
  const offline = await view('bruno');
  assert.equal(offline.online,undefined);
  assert.ok(offline.lastSeen);
});

test('bubble and wallpaper edits accept portable settings but reject nested local paths without overwriting the theme', async t => {
  const {get,set} = await fixture(t);
  const appearance = JSON.stringify({v:1,values:{'dark.wallpaper':'gradient',separate:true,style:'rounded',padding:15}});
  const appearanceLibrary = JSON.stringify({v:1,themes:{Night:appearance},palette:[0xff123456]});
  await set(write('anna',1,{appearance,appearanceLibrary,bubbleRadius:24,wallpaper:'gallery'}));
  for (const values of [{galleryPath:'private.jpg'},{'dark.galleryDarkPath':'private.jpg'},{style:{path:'private.jpg'}}]) {
    const invalid = JSON.stringify({v:1,values});
    await assert.rejects(set(write('anna',2,{appearance:invalid})),{code:'invalid-argument'});
    await assert.rejects(set(write('anna',2,{appearanceLibrary:JSON.stringify({v:1,themes:{Night:invalid},palette:[]})})),{code:'invalid-argument'});
  }
  assert.deepEqual((await get(doc('anna'))).data.values,{appearance,appearanceLibrary,bubbleRadius:24,wallpaper:'gallery'});
});

test('stale devices cannot broadcast typing, recording or read receipts after opt-out; room overrides do not affect siblings', async t => {
  const {db,get,set} = await fixture(t);
  const now = {$op:'now'};
  const stamp = Timestamp.fromMillis(Date.now() - 500);
  for (const id of ['reader','other']) await db.doc(`chats/${id}`).set({
    kind:'direct',participants:['anna','bruno'],lastMessageAt:stamp,unread:{anna:1},
  });
  const update = id => ({op:'update',path:`chats/${id}`,data:{
    'typing.anna':now,'recording.anna':now,'lastRead.anna':now,'lastDelivered.anna':now,'unread.anna':0,
  }});
  await commitData(db,actor('anna'),{writes:[update('reader'),write('anna',1,{typing:false,sendReadReceipts:false})]});
  const view = async id => (await get(`chats/${id}`,'bruno')).data;
  const hidden = await view('reader');
  for (const key of ['typing','recording','lastRead','readThrough']) assert.equal(hidden[key]?.anna,undefined);
  assert.ok(hidden.lastDelivered.anna);
  const internal = await db.doc('chats/reader').get();
  assert.equal(internal.get('unread.anna'),0);
  assert.ok(internal.get('readThrough.anna').isEqual(stamp));
  await set(write('anna',1,{typing:true},'room_reader'));
  await set(update('reader'));
  await set(update('other'));
  assert.ok((await view('reader')).typing.anna);
  assert.equal((await view('other')).typing?.anna,undefined);
  await set(write('anna',2,{sendReadReceipts:true}));
  await set(update('reader'));
  assert.ok((await view('reader')).lastRead.anna);
});

test('message permissions control new direct chat creation for a specific contact', async t => {
  const {get,set} = await fixture(t);
  function start(uid) {
    return set({op:'set',path:`chats/anna_${uid}`,data:{
      participants:['anna',uid],kind:'direct',lastMessage:'',lastMessageType:'',lastSenderId:'',
      lastMessageAt:{$op:'now'},unread:{anna:0,[uid]:0},pinnedMessageIds:[],hiddenFor:[],
    }},uid);
  }
  await set(write('anna',1,{messagePrivacy:'nobody'}));
  await assert.rejects(start('bruno'),{code:'permission-denied'});
  await set(write('anna',2,{messagePrivacy:'selected',selected:['bruno']}));
  await start('bruno');
  assert.deepEqual((await get('chats/anna_bruno','bruno')).data.participants,['anna','bruno']);
  await assert.rejects(start('cora'),{code:'permission-denied'});
});

test('expired media, hidden author and old signalling are not disclosed by history',async t=>{
  const {db,get,set}=await fixture(t);
  await db.doc('chats/history').set({participants:['anna','bruno'],kind:'direct'});
  const path='chats/history/messages/';
  await db.doc(path+'a').set({senderId:'bruno',type:'image',mediaUrl:'private',expiresAt:Timestamp.fromMillis(1)});
  await db.doc(path+'b').set({senderId:'bruno',senderAvatar:'private',replyToId:'a',replyPreview:'private',share:{kind:'profile',refId:'bruno',poster:'private'}});
  await set(write('bruno',1,{avatarPrivacy:'nobody'}),'bruno');
  assert.equal((await get(path+'a')).data.mediaUrl,undefined);
  assert.equal(JSON.stringify((await get(path+'b')).data).includes('private'),false);
  await db.doc('calls/legacy').set({callerId:'bruno',calleeId:'anna',offer:{sdp:'private'},createdAt:Timestamp.now()});
  const rows=await readData(db,actor('anna'),{path:'calls',where:[['calleeId','==','anna']],order:[['createdAt','desc'],['__name__','desc']]});
  assert.equal(rows.docs[0].data.offer,undefined);assert.equal(rows.docs[0].data.callerId,'bruno');
  await assert.rejects(get('calls/legacy'),{code:'permission-denied'});
});
