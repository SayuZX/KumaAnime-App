'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync,rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {readData,commitData} = require('./nova-access.cjs');
const {openStore} = require('./nova-store.cjs');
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
  for(const [a,b] of [['anna','bruno'],['anna','cora'],['bruno','cora']]) await db.doc(`users/${a}/friends/${b}`).set({status:'accepted'});
  assert.equal((await view()).bio,'Bio');assert.equal((await view()).bannerUrl,'banner');
  await set(write('anna',2,{selected:['bruno']}));assert.equal((await view()).avatar,'picture');
  await set(write('anna',3,{neverAllow:['bruno']}));assert.equal((await view()).avatar,undefined);
  await set(write('anna',4,{neverAllow:[],alwaysAllow:['bruno'],bioPrivacy:'nobody'}));assert.equal((await view()).bio,'Bio');
  await db.doc('users/anna/blocks/bruno').set({createdAt:Timestamp.now()});assert.equal((await view()).bio,undefined);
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
