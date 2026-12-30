'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {createRequire} = require('node:module');
const {resolve, join} = require('node:path');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const express = sdk('express');
const {mountIntegrations} = require('./nova-integrations.cjs');
const {openStore} = require('./nova-store.cjs');

async function start(t, request) {
  const api = express();
  const config = {DRIVE_UPLOAD_URL: 'https://script.google.com/macros/s/example/exec', DRIVE_UPLOAD_TOKEN:'private-script', TELEGRAM_BOT_TOKEN:'private-sticker'};
  const authenticate = async req => req.headers.authorization === 'Bearer session' ? {uid:'account'} : null;
  const db = openStore(':memory:');
  await db.doc('users/account').set({role: 'member'});
  t.after(() => db.terminate());
  mountIntegrations(api, {express, authenticate, allow: () => true, config, request, db});
  const server = api.listen(0, '127.0.0.1');
  await once(server,'listening');
  t.after(()=>server.close());
  const base = `http://127.0.0.1:${server.address().port}/v2/`;
  const post = (path, body, member = true) => fetch(base+path, {method:'POST',
    headers:{...(body instanceof FormData ? {} : {'Content-Type':'application/json'}), ...(member ? {Authorization:'Bearer session'} : {})},
    body:body instanceof FormData ? body : JSON.stringify(body)});
  return {base,post,db};
}

test('member-only operation forwards the verified session and never echoes upstream secrets', async t => {
  const calls = [];
  const {post} = await start(t, async (url, spec) => {
    calls.push(JSON.parse(spec.body));
    return Response.json({ok:true,data:calls.length===1?{balance:51}:{token:'private-script'}});
  });
  assert.equal((await post('legacy',{action:'admin.isAdmin',data:{}},false)).status,401);
  assert.equal((await post('legacy',{action:'invalid',data:{}})).status,400);
  const body = await (await post('legacy',{action:'referral.state',data:{},token:'wrong',idToken:'wrong'})).json();
  assert.deepEqual(calls,[{action:'referral.state',data:{},token:'private-script',idToken:'session'}]);
  assert.equal(body.data.balance,51);
  assert.equal((await post('legacy',{action:'event.config',data:{}},false)).status,502);
});

test('restricted sticker uploads are rejected before external processing', async t => {
  const {db, post} = await start(t, () => assert.fail('unexpected upstream request'));
  await db.doc('users/account').update({standing: 'limited'});
  assert.equal((await post('stickers/create', {})).status, 403);
  assert.equal((await post('stickers/add', {})).status, 403);
  await db.doc('users/account').update({standing: 'suspended'});
  assert.equal((await post('stickers/link', {file_id: 'file'})).status, 403);
});

test('only sticker media paths yield short-lived links; other endpoints are unreachable',async t=>{
  const {base,post}=await start(t,async (uri,req)=>{
    if (uri.includes('/file/bot')) return new Response('image',{headers:{'content-length':'5'}});
    if (uri.endsWith('/getStickerSet')) return Response.json({ok:true,result:{name:'set',title:'Set',stickers:[{file_id:'file',file_unique_id:'abc',thumbnail:{file_id:'thumb'}}]}});
    return Response.json({ok:true,result:{file_path:req.body.get('file_id')==='file'?'stickers/file_2.webp':'documents/file_1.jpg'}});
  });
  assert.equal((await post('stickers/set',{name:'set'},false)).status,401);
  assert.equal((await post('stickers/link',{file_id:'notsticker'})).status,404);
  assert.equal((await post('stickers/link',{file_id:'../bad'})).status,400);
  assert.equal((await post('stickers/getUpdates',{})).status,404);
  const result=await (await post('stickers/set',{name:'set'})).json();
  assert.equal(result.result.stickers[0].thumbnail_file_id,'thumb');
  const {path}=await (await post('stickers/link',{file_id:'file'})).json();
  assert.match(path,/^stickers\/file\/[\w-]{32}\.webp$/);
  assert.equal(await (await fetch(base+path)).text(),'image');
});

test('import preserves the canonical name and full sticker ID, rejecting bad upstream results', async t => {
  const item = {file_id:'file', file_unique_id:'stable', thumb:{file_id:'still'}, is_video:true};
  const result = {name:'Nova', title:'Nova', stickers:[item]};
  const {post} = await start(t, async () => Response.json({ok:true, result}));
  const call = () => post('stickers/set', {name:'nova'});
  const imported = await (await call()).json();
  assert.equal(imported.result.name, 'Nova');
  assert.deepEqual(imported.result.stickers, [{file_id:'file', file_unique_id:'stable', thumbnail_file_id:'still',
    emoji:'', is_video:true, is_animated:false}]);
  result.name = 'Other';
  assert.equal((await call()).status, 502);
  result.name = 'Nova';
  for (const stickers of [[], [null], [{...item, file_id:'tg:file'}], [{...item, is_animated:true}], [item, item]]) {
    result.stickers = stickers;
    assert.equal((await call()).status, 502);
  }
});

test('a sticker imported via the proxy reaches the recipient once as the original file, not the preview', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'nova-stickers-'));
  process.env.NOVA_DATABASE = join(dir, 'stickers.sqlite');
  const {db} = sdk('./lib/src/core/firebase.js');
  t.after(async () => { await db.terminate(); rmSync(dir, {recursive: true, force: true}); });
  const {nchatMessage} = sdk('./lib/src/nchat/messages.js');
  const {readData, commitData} = require('./nova-access.cjs');
  const {post} = await start(t, async () => Response.json({ok:true, result:{name:'Nova', title:'Owls',
    stickers:[{file_id:'video_1',file_unique_id:'unique',thumbnail:{file_id:'preview'},is_video:true}]}}));
  const imported = await (await post('stickers/set', {name:'Nova'})).json();
  const actor = uid => ({uid, firebase:{sign_in_provider:'password'}});
  for (const uid of ['reader','friend']) await db.doc(`users/${uid}`).set({uid, role:'member', anonymous:false, username:uid});
  await db.doc('chats/club').set({kind:'community', ownerId:'reader', participants:['reader','friend']});
  const path = 'users/reader/stickerPacks/Nova';
  await commitData(db, actor('reader'), {writes:[{op:'set', path,
    data:{...imported.result, source:'telegram', updatedAt:{$op:'now'}}}]});
  const pack = (await readData(db, actor('reader'), {path})).docs[0].data;
  const data = {action:'send', owner:'reader', id:'club', clientMessageId:'00b78be6-6808-4efc-8cf7-c4dde3439a88',
    message:{type:'sticker', text:'', mediaUrl:`tg:${pack.stickers[0].file_id}`}};
  const send = payload => nchatMessage.run({auth:{uid:'reader', token:actor('reader')}, data:payload});
  const {id} = await send(data);
  assert.equal((await send(data)).id, id);
  const received = await readData(db, actor('friend'), {path:'chats/club/messages'});
  assert.deepEqual(received.docs.map(row => [row.data.type, row.data.mediaUrl]), [['sticker','tg:video_1']]);
  assert.equal((await db.doc('chats/club').get()).get('unread.friend'), 1);
  await assert.rejects(readData(db, actor('friend'), {path}), {code:'permission-denied'});
  await assert.rejects(send({...data, clientMessageId:'other', message:{type:'video',mediaUrl:'tg:video_1'}}),
    {code:'invalid-argument'});
});

test('multipart uploader rebuilds one attached sticker without forwarding arbitrary fields',async t=>{
  const methods=[];
  const {post}=await start(t,async (url,{body})=>{
    methods.push(url.split('/').at(-1));
    assert.equal(body.has('extra'),false);
    assert.equal(await body.get('sticker0').text(),'bytes');
    return Response.json({ok:true});
  });
  for(const command of ['create','add']){
    const data=new FormData();
    const item={sticker:'attach://sticker0',emoji_list:['x'],format:'static'};
    data.set('user_id','123');data.set('name','pack');data.set('extra','hidden');
    data.set(command==='create'?'stickers':'sticker',JSON.stringify(command==='create'?[item]:item));
    data.set('sticker0',new Blob(['bytes'],{type:'image/webp'}),'file.webp');
    assert.equal((await post(`stickers/${command}`,data,false)).status,401);
    assert.equal((await post(`stickers/${command}`,data)).status,200);
  }
  assert.deepEqual(methods,['createNewStickerSet','addStickerToSet']);
});
