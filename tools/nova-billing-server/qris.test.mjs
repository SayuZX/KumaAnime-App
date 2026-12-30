import test from 'node:test';
import assert from 'node:assert/strict';
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { PNG } from 'pngjs';
import { createAxiomClient, verifyQrString } from './axiomClient.mjs';
import { createNovaServer } from './server.mjs';
import { createBillingStore } from './store.mjs';

// Nonpayable EMV test vector, independently encoded with RQRCode (level M).
const vector = '00020101021226290014ID.CO.QRIS.WWW0107FIXTURE5204000053033605405290005802ID5912NOVA SANDBOX6007JAKARTA630421CE';
function png() {
  const rows = '1fd94cac7f 105891bd41 174d965c5d 1755a2bd5d 174e012b5d 104b8fce41 1fd555557f 1d80e900 16ea24d34b b9826d361 16cf5b3396 1cd2bb94 1edca6de15 1dbf9be5aa 85be2cb45 6b061c8e8 1bf90b4142 10d456a04 1a6bc5fb49 141afbed92 f4070d924 48d8f0589 1fe1c63c02 52b7ac96c 137912d2cb 518c9a532 fed820f14 120aa15eda 6c20deff0 12d0d916 1fdc84af58 10500c8911 174a7061f4 1754702e0a 1750ada09a 104562ee6d 1fdcde2259'.split(' ');
  const size = (rows.length + 8) * 5;
  const image = new PNG({width: size, height: size});
  image.data.fill(255);
  rows.forEach((row, y) => {
    [...parseInt(row, 16).toString(2).padStart(rows.length, '0')].forEach((bit, x) => {
      if (bit === '0') return;
      for (let i = 0; i < 5; i++) for (let j = 0; j < 5; j++) {
        const offset = 4 * (((y + 4) * 5 + i) * size + (x + 4) * 5 + j);
        image.data.fill(0, offset, offset + 3);
      }
    });
  });
  return PNG.sync.write(image);
}
const choice = {kind: 'subscription', tierId: 'month', method: 'qris', expectedGateway: 'axiom',
  expectedPrice: 29000, requestId: 'request-00000000001'};
const order = {id: 'a'.repeat(40), expiresAtMs: Date.now()+600000, amount: choice.expectedPrice};
const invoice = {qris_id: 'q'.repeat(24), trx_id: `AXP-${'a'.repeat(32)}`, status: 'PENDING',
  amount: order.amount, currency: 'IDR', expires_at: new Date(order.expiresAtMs).toISOString()};
const origin = 'https://gateway.invalid';
const apiKey = `axp_${randomBytes(32).toString('base64url')}`;
const member = {uid: 'member'};

test('both QR image transports scan the same exact dynamic amount and never forward keys or follow arbitrary URLs', async () => {
  const bytes = png();
  const transaction_id = randomUUID();
  const qr_image_url = `https://api.midtrans.com/v2/qris/${transaction_id}/qr-code`;
  const fetches = [];
  let source;
  const client = createAxiomClient({origin, apiKey, fetchImpl: async (url, options) => {
    if (url === `${origin}/create-qris`) return Response.json({success: true, data: {...invoice, ...source}});
    fetches.push(url);
    assert.equal(options.headers['X-API-Key'], undefined);
    assert.equal(options.redirect, 'error');
    return new Response(bytes, {headers: {'Content-Type': 'image/png'}});
  }});
  for (source of [{qr_base64: bytes.toString('base64')}, {qris_base64: `data:image/png;base64,${bytes.toString('base64')}`},
    {qr_image_url, transaction_id}, {qris_string: vector}]) {
    assert.deepEqual((await client.createOrder(order)).payload, {qrString: vector, merchantName:'NOVA SANDBOX'});
  }
  for (source of [{qr_image_url: 'http://127.0.0.1/private', transaction_id}, {qr_image_url, transaction_id:'unrelated'},
    {qris_string: vector.slice(0,-1)+'F'}, {qr_base64: 'bG9s'}, {currency: 'USD', qris_string: vector}]) {
    await assert.rejects(client.createOrder(order));
  }
  assert.deepEqual(fetches, [qr_image_url]);
  assert.throws(() => verifyQrString(vector, 29001));
});

async function listen(server, t) {
  server.listen(0,'127.0.0.1');
  await once(server,'listening');
  t.after(() => new Promise(resolve => server.close(resolve)));
  return `http://127.0.0.1:${server.address().port}`;
}
async function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), 'nova-qris-'));
  const catalogPath = join(dir, 'catalog.json');
  const dbPath = join(dir, 'billing.sqlite');
  const key = randomBytes(32).toString('hex');
  const tx = {order_id:invoice.trx_id, id:randomUUID(), amount:invoice.amount, currency:'IDR', status:'settlement', payment_type:'qris'};
  const state = {ready:true, offline:false, status:'PENDING', voidResult:'cancel', issued:0, checked:0, cancelled:0, restricted:false};
  writeFileSync(catalogPath,JSON.stringify({gateway:'axiom',currency:'IDR',tiers:[{id:'month',name:'Nova Plus',price:29000,period:'monthly',durationDays:30}]}));
  const client = createAxiomClient({origin,apiKey,fetchImpl:async (url, options) => {
    assert.equal(options.headers['X-API-Key'], apiKey);
    if (state.offline) throw new Error('offline');
    const path = new URL(url).pathname;
    if (path === '/api/nova-capabilities') return Response.json({success:true,data:{qris:state.ready}});
    if (path === '/create-qris') {
      state.issued++;
      return Response.json({success:true,data:{...invoice,qris_string:vector}});
    }
    if (path.endsWith('/cancel')) {
      state.cancelled++;
      assert.deepEqual(JSON.parse(options.body), {amount:invoice.amount, qris_id:invoice.qris_id,trx_id:invoice.trx_id});
      const status = state.voidResult === 'settlement' ? 'PAID' : 'EXPIRED';
      return Response.json({success:true,data:{payment:{...invoice,status},outcome:state.voidResult}});
    }
    assert.equal(path, '/check-payment');
    state.checked++;
    const {status} = state;
    return Response.json({success:true,status,paid:status==='PAID',data:{...invoice,status},transaction:{
      order_id:tx.order_id, transaction_id:tx.id,amount:tx.amount,currency:tx.currency,payment_type:'QRIS',
    }});
  }});
  const store = createBillingStore({dbPath,catalogPath,axiom:client,logger:{}});
  const db = new DatabaseSync(dbPath);
  t.after(() => {store.close();db.close();rmSync(dir,{recursive:true,force:true});});
  const gate = await listen(createServer((req,res)=>{
    if (req.url !== '/internal/watch' || req.headers.authorization !== 'Bearer member') return res.writeHead(401).end();
    if (state.restricted) return res.writeHead(403).end(JSON.stringify({error:{message:'standing_restricted'}}));
    if (state.offline) return res.writeHead(500).end();
    res.end(JSON.stringify({uid:'member',allowed:true}));
  }), t);
  const base = await listen(createNovaServer({store,webhookKey:key,watchAuthority:gate+'/internal/watch',
    verifyIdToken:async value=>({uid:value.split(' ')[1]})}),t);
  async function post(path, body={}, uid='member') {
    const res=await fetch(base+'/'+path,{method:'POST',headers:{authorization:`Bearer ${uid}`},body:JSON.stringify(body)});
    return {status:res.status,data:await res.json()};
  }
  async function webhook(change={}, tamper=false) {
    const raw=JSON.stringify({event:'transaction.received',event_id:`qris:${tx.order_id}:settlement`,
      timestamp:new Date(Date.now()-72*3600000).toISOString(),transaction:{...tx,...change}});
    const signature=createHmac('sha256',key).update(raw).digest('hex');
    const response=await fetch(base+'/subscriptionWebhook',{method:'POST',headers:{'X-Signature':signature},body:raw+(tamper?' ':'')});
    await response.text();
    return response.status;
  }
  return {state,post,webhook,db,store,checkout:async()=> (await store.checkout(member,choice)).transactionId};
}

test('no invoice on inactive merchant or outage; no silent loss of existing account data', async t=>{
  const {state,post,db}=await fixture(t);
  t.mock.timers.enable({apis:['Date'],now:Date.now()});
  state.ready=false;
  for (const reason of ['qris_inactive','gateway_unavailable']) {
    const {catalog}= (await post('subscriptionGetState')).data;
    assert.deepEqual(catalog.methods,[]);
    assert.equal(catalog.unavailableReason,reason);
    assert.equal(catalog.tiers[0].price,29000);
    assert.equal((await post('subscriptionCheckout',choice)).data.reason,reason);
    state.offline=true;
    t.mock.timers.tick(61000);
  }
  assert.equal(db.prepare('SELECT count(*) AS n FROM payment_transactions').get().n,0);
});

test('late, duplicate and out-of-order callbacks require an exact signature, amount and independent provider receipt',async t=>{
  const {state,post,webhook,db,store,checkout}=await fixture(t);
  const [a,b] = await Promise.all([checkout(),checkout()]);
  assert.equal(a,b);
  assert.equal(state.issued,1);
  const body={transactionId:a};
  assert.equal(await webhook({},true),401);
  assert.equal(await webhook({amount:300}),409);
  assert.equal(await webhook({currency:'USD'}),400);
  assert.equal(state.checked,0);
  assert.equal(await webhook(),503);
  assert.deepEqual((await post('subscriptionInvoice',body)).data.transaction.payload,{});
  assert.equal((await store.getState(member)).entitlement.active,false);
  db.prepare('UPDATE payment_transactions SET next_check_at=0').run();
  state.status='EXPIRED';
  assert.equal((await post('subscriptionInvoice',body)).data.transaction.status,'expired');
  state.status='PAID';
  assert.equal(await webhook({id:'different'}),503);
  assert.equal((await store.getState(member)).entitlement.active,false);
  assert.deepEqual(await Promise.all([webhook(),webhook()]),[200,200]);
  assert.equal(await webhook(),200);
  assert.equal(await webhook({id:'different'}),409);
  const receipt=(await post('subscriptionInvoice',body)).data.transaction;
  assert.equal(receipt.entitlementApplied,true);
  assert.equal(receipt.activeUntil-receipt.activeFrom,30*86400000);
  assert.equal((await post('subscriptionGetState')).data.entitlement.active,true);
  assert.equal((await post('subscriptionGetState',{},'other')).data.entitlement.active,false);
  assert.equal(db.prepare('select count(*) as n from payment_claims').get().n,1);
});

for (const [outcome,expected] of [['cancel','cancelled'],['failure','failed'],['expire','expired'],['settlement','paid']]) {
  test(`provider-confirmed ${outcome}: owner isolation, idempotent cancellation, settlement wins`, async t=>{
    const {post,checkout,state,webhook}=await fixture(t);
    const body={transactionId:await checkout()};
    assert.equal((await post('subscriptionCancel',body,'other')).status,404);
    state.voidResult=outcome;
    if (outcome==='settlement') state.status='PAID';
    for (let i=0;i<2;i++) {
      const res=await post('subscriptionCancel',body);
      assert.equal(res.data.transaction.status,expected);
      assert.equal(res.data.transaction.entitlementApplied,expected==='paid');
      assert.deepEqual(res.data.transaction.payload,{});
    }
    assert.equal(state.cancelled,1);
    state.status='PAID';
    assert.equal(await webhook(),200);
    assert.equal((await post('subscriptionInvoice',body)).data.transaction.entitlementApplied,true);
  });
}

test('a lost cancellation reply never reports cancelled or re-exposes stale payment instructions',async t=>{
  const {state,post,checkout}=await fixture(t);
  const body={transactionId:await checkout()};
  state.offline=true;
  assert.equal((await post('subscriptionCancel',body)).status,503);
  const {transaction}=(await post('subscriptionInvoice',body)).data;
  assert.equal(transaction.status,'pending');
  assert.deepEqual(transaction.payload,{});
  assert.equal(transaction.issue,'gateway_unavailable');
});

test('cross-device watch policy rechecked on start, heartbeat, quota and completion; unavailable fails closed',async t=>{
  const {post,state}=await fixture(t);
  const session=await post('watchStartSession',{contentId:'episode'});
  assert.equal(session.status,200);
  state.restricted=true;
  for (const action of ['watchGetQuota','watchStartSession','watchHeartbeat','watchCompleteSession']) {
    const result=await post(action,{sessionId:session.data.sessionId,contentId:'episode'});
    assert.equal(result.status,403);
    assert.equal(result.data.reason,'standing_restricted');
  }
  state.restricted=false;
  state.offline=true;
  assert.equal((await post('watchGetQuota')).status,503);
  state.offline=false;
  assert.equal((await post('watchGetQuota')).data.used,1);
});
