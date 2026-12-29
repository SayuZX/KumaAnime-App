'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const { resolve } = require('node:path');
const { createServer } = require('node:net');

async function account() {
  const base = 'http://' + process.env.FIREBASE_AUTH_EMULATOR_HOST;
  const response = await fetch(base + '/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo', {
    method: 'POST', headers: {'Content-Type':'application/json'},
    body:JSON.stringify({email: `${randomUUID()}@example.test`, password:randomUUID(), returnSecureToken:true}),
  });
  assert.equal(response.status, 200);
  return (await response.json()).idToken;
}

async function server(t, instance) {
  const listener = createServer().listen(0, '127.0.0.1');
  await once(listener,'listening');
  const port = listener.address().port;
  listener.close();
  const proc = spawn(process.execPath, [resolve(__dirname, 'firebase.cjs')], {
    env:{...process.env, NOVA_PORT:String(port), NOVA_INSTANCE:instance}, stdio:['ignore','pipe','pipe'],
  });
  let log = '';
  const stopped = once(proc,'exit');
  const stop = async () => {
    if (proc.exitCode == null && !proc.signalCode) proc.kill('SIGTERM');
    const [code] = await stopped;
    assert.doesNotMatch(log, /SCRIPT ERROR|Parse Error|ERROR:|Unhandled rejection/);
    assert.equal(code, 0, 'clean shutdown after draining World saves');
  };
  t.after(stop);
  await new Promise((ok,failed) => {
    const timeout = setTimeout(() => failed(Error('No server ready: '+log)),16000);
    const logLine = data => {
      log += data;
      if (log.includes('NOVA_READY')) { clearTimeout(timeout); ok(); }
    };
    proc.stdout.on('data',logLine);
    proc.stderr.on('data',logLine);
    proc.on('exit',() => {clearTimeout(timeout);failed(Error(log));});
  });
  return {port,stop};
}

async function play(t, host, token) {
  const socket = new WebSocket(`ws://127.0.0.1:${host.port}/`);
  const events = [];
  let notify = null;
  let seq = 0;
  socket.onmessage = event => {
    const msg = JSON.parse(event.data);
    if (msg.type !== 'frame') events.push(msg);
    notify?.();
  };
  t.after(() => socket.close());
  const until = (predicate) => new Promise((ok,failed) => {
    const timer = setTimeout(() => failed(Error(`Timeout, state ${socket.readyState}: ` + events.map(m=>m.type+':'+(m.message || m.seq || '')).join(', '))), 8000);
    notify = () => {
      const i = events.findIndex(predicate);
      if (i === -1) return;
      const hit = events.splice(i,1)[0];
      clearTimeout(timer);
      notify = null;
      ok(hit);
    };
    notify();
  });
  await once(socket,'open');
  socket.send(JSON.stringify({type:'login',version:2,token}));
  const welcome = await until(m=>m.type === 'welcome');
  const state = await until(m=>m.type === 'state');
  assert.equal(state.player.uid,welcome.uid);
  return {state,socket,until,uid:welcome.uid, async action(op,args = {},denied = false) {
    socket.send(JSON.stringify({op,args,seq:++seq}));
    const reply = await until(m=>m.seq === seq);
    assert.equal(reply.type,denied ? 'error' : 'saved',reply.message);
  }};
}

test('two authenticated explorers, contested harvest, permission changes and a cold server restart', {timeout:60000}, async t => {
  assert.match(process.env.GCLOUD_PROJECT ?? '', /^demo-nova-/);
  for (const key of ['FIRESTORE_EMULATOR_HOST','FIREBASE_AUTH_EMULATOR_HOST']) assert.match(process.env[key] ?? '',/^127\.0\.0\.1:\d+$/);
  const instance = randomUUID();
  const host = await server(t,instance);
  const [alpha,beta] = await Promise.all([account(),account()]);
  const a = await play(t,host,alpha);
  const b = await play(t,host,beta);
  assert.ok(b.state.view.players[a.uid]);
  await a.action('gather',{id:'-1:0:0'});
  await b.action('gather',{id:'-1:0:0'},true);
  await a.action('realm.create',{name:'Teluk',biome:'beach',visibility:'private'});
  const privateWorld = await a.until(m=>m.type==='state' && m.world.name==='Teluk');
  const id = privateWorld.world.id;
  await b.action('realm.travel',{id},true);
  await a.action('realm.invite',{uid:b.uid});
  await b.action('realm.travel',{id});
  await b.action('build.place',{kind:'farmPlot',x:0,z:17},true);
  await a.action('realm.permission',{uid:b.uid,permission:'build',enabled:true});
  await b.action('build.place',{kind:'farmPlot',x:0,z:17});
  const shared = await a.until(m=>m.type==='state' && m.world.buildings.b1);
  assert.equal(shared.world.buildings.b1.owner,b.uid);
  assert.equal(shared.player.items.wood,4);
  await b.action('build.move',{id:'b1',x:-3,z:20});
  const moved = await a.until(m=>m.type==='state' && m.world.buildings.b1?.x===-3);
  assert.equal(moved.world.buildings.b1.owner,b.uid);
  await a.action('gather',{id:'-1:0:0'},true);
  b.socket.close();
  const rejoin = await play(t,host,beta);
  assert.equal(rejoin.state.player.world,id);
  assert.equal(rejoin.state.player.items.wood,0);
  rejoin.socket.close();
  a.socket.close();
  await host.stop();
  const restored = await play(t,await server(t,instance),alpha);
  assert.equal(restored.state.world.seed,privateWorld.world.seed);
  assert.equal(restored.state.world.buildings.b1.kind,'farmPlot');
  assert.equal(restored.state.world.buildings.b1.x,-3);
  await restored.action('gather',{id:'-1:0:0'},true);
  await restored.action('build.move',{id:'b1',x:3,z:20});
  await restored.action('gather',{id:'-1:0:0'});
});
