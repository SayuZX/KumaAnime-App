'use strict';

// Device-only sandbox. No production credentials, database paths or external payment requests.
const assert = require('node:assert/strict');
const {randomBytes, randomUUID, createHmac} = require('node:crypto');
const {mkdtempSync, writeFileSync, rmSync} = require('node:fs');
const {join} = require('node:path');
const {tmpdir} = require('node:os');
const {createServer} = require('node:http');
const {once} = require('node:events');
const {DatabaseSync} = require('node:sqlite');
const host = '127.0.0.1';
assert.equal(process.env.GCLOUD_PROJECT, 'demo-nova-nchat');
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, '127.0.0.1:19319');
assert(!process.env.NOVA_DATABASE && !process.env.GOOGLE_APPLICATION_CREDENTIALS);
const root = mkdtempSync(join(tmpdir(), 'nova-device-gateway-'));
process.env.NOVA_DATABASE = join(root, 'nova.sqlite');
process.env.NOVA_NCHAT_OUTBOX = '1';
const {gateway} = require('./nchat.cjs');
const {db, auth} = require('../functions/lib/src/core/firebase.js');
const {decodeQrImage} = require('../tools/nova-billing-server/qrImage.mjs');
const {createAxiomClient} = require('../tools/nova-billing-server/axiomClient.mjs');
const {createBillingStore} = require('../tools/nova-billing-server/store.mjs');
const {createNovaServer} = require('../tools/nova-billing-server/server.mjs');
const qr = '00020101021226290014ID.CO.QRIS.WWW0107FIXTURE5204000053033605405290005802ID5912NOVA SANDBOX6007JAKARTA630421CE';
const key = randomBytes(32).toString('hex');
const orders = new Map();
const catalogPath = join(root,'catalog.json');
const dbPath = join(root,'billing.sqlite');
writeFileSync(catalogPath, JSON.stringify({gateway:'axiom',currency:'IDR',tiers:[{
  id:'plus',name:'Nova Plus',price:29000,period:'monthly',durationDays:30,benefits:['Streaming'],grants:{watchQuotaLimit:0},
}]}));
let current;
const axiom = createAxiomClient({origin:'https://sandbox.invalid',apiKey:`axp_${randomBytes(32).toString('base64url')}`,
  fetchImpl: async (target, options) => {
    const url = new URL(target);
    assert.equal(url.hostname,'sandbox.invalid');
    if (url.pathname === '/api/nova-capabilities') return Response.json({success:true,data:{qris:true}});
    if (url.pathname === '/create-qris') {
      const id = options.headers['Idempotency-Key'];
      assert(!orders.has(id));
      current = {qris_id:randomBytes(18).toString('base64url'),trx_id:'AXP-'+randomBytes(16).toString('hex'),
        status:'PENDING',currency:'IDR',amount:29000,qris_string:qr,expires_at:new Date(Date.now()+600000).toISOString()};
      orders.set(id,current);
      return Response.json({success:true,data:current});
    }
    if (url.pathname.endsWith('/cancel')) {
      assert.equal(JSON.parse(options.body).trx_id,current.trx_id);
      current.status='EXPIRED';
      return Response.json({success:true,data:{payment:current,outcome:'cancel'}});
    }
    assert.equal(url.pathname,'/check-payment');
    const payment = [...orders.values()].find(p=>p.qris_id===url.searchParams.get('qris_id'));
    const paid = payment.status==='PAID';
    return Response.json({success:true,paid,status:payment.status,data:payment,transaction:paid ? {
      transaction_id:payment.bank,order_id:payment.trx_id,payment_type:'QRIS',amount:payment.amount,currency:'IDR',
    } : null});
  }});
const store = createBillingStore({dbPath,catalogPath,axiom});
const sql = new DatabaseSync(dbPath);
const chat = gateway({mode:'active'});
const billing = createNovaServer({store,webhookKey:key,watchAuthority:`http://${host}:19320/internal/watch`,
  verifyIdToken:async header=>{
    const token=await auth.verifyIdToken(header.slice(7));
    return {uid:token.uid,anonymous:false};
  }});
const control = createServer(async (req,res)=>{
  try {
    const chunks=[];
    for await(const chunk of req) chunks.push(chunk);
    const data=JSON.parse(Buffer.concat(chunks));
    if (req.url==='/register') {
      const token=await auth.verifyIdToken(data.token);
      assert.match(token.email,/^nova-standing-[\da-z-]+@example\.test$/);
      await db.doc(`users/${token.uid}`).create({uid:token.uid,role:data.admin?'administrator':'member',anonymous:false});
    } else if (req.url==='/scan') {
      assert.equal(await decodeQrImage({qr_base64:data.image}),qr);
      console.log('Downloaded QRIS decoded, amount and merchant match');
    } else if (req.url==='/settle') {
      assert.equal(orders.get(data.id),current);
      current.bank=randomUUID();current.status='PAID';
      const raw=JSON.stringify({event:'transaction.received',event_id:`qris:${current.trx_id}:settlement`,timestamp:new Date().toISOString(),
        transaction:{order_id:current.trx_id,id:current.bank,amount:current.amount,currency:'IDR',status:'settlement',payment_type:'qris'}});
      for (let i=0;i<2;i++) {
        const response=await fetch(`http://${host}:19321/subscriptionWebhook`,{method:'POST',body:raw,
          headers:{'X-Signature':createHmac('sha256',key).update(raw).digest('hex')}});
        assert.equal(response.status,200);
        await response.text();
      }
      assert.equal(sql.prepare('select count(*) n from payment_claims').get().n,1);
    } else if (req.url==='/expire') {
      assert.equal(orders.get(data.id),current);
      current.status='EXPIRED';
      sql.prepare('UPDATE payment_transactions SET next_check_at=0 WHERE id=?').run(data.id);
    } else throw new Error('unexpected control');
    res.end('ok');
  } catch (error) { console.error('device scenario failed', req.url, error.code ?? error.name);res.writeHead(400).end(); }
});
async function start() {
  for(const [server,port] of [[chat.server,19320],[billing,19321],[control,19322]]) {
    server.listen(port,host);await once(server,'listening');
  }
  console.log('Nova device sandbox ready');
}
async function stop() {
  chat.stopLive();
  for (const service of [chat.server,billing,control]) service.close();
  sql.close();store.close();await db.terminate();rmSync(root,{recursive:true,force:true});
}
process.once('SIGTERM',stop);process.once('SIGINT',stop);
start().catch(error=>{console.error(error);process.exitCode=1;return stop();});
