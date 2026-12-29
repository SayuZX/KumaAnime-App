'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const {once} = require('node:events');
const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const express = createRequire(resolve(__dirname, '../functions/package.json'))('express');
const {mountIntegrations} = require('./nova-integrations.cjs');

async function start(t, request) {
  const api = express();
  const config = {DRIVE_UPLOAD_URL: 'https://script.google.com/macros/s/example/exec', DRIVE_UPLOAD_TOKEN:'private-script', TELEGRAM_BOT_TOKEN:'private-sticker'};
  const authenticate = async req => req.headers.authorization === 'Bearer session' ? {uid:'account'} : null;
  mountIntegrations(api, {express, authenticate, allow: () => true, config, request});
  const server = api.listen(0, '127.0.0.1');
  await once(server,'listening');
  t.after(()=>server.close());
  const base = `http://127.0.0.1:${server.address().port}/v2/`;
  const post = (path, body, member = true) => fetch(base+path, {method:'POST',
    headers:{...(body instanceof FormData ? {} : {'Content-Type':'application/json'}), ...(member ? {Authorization:'Bearer session'} : {})},
    body:body instanceof FormData ? body : JSON.stringify(body)});
  return {base,post};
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
