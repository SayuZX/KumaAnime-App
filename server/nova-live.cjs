'use strict';

const {createRequire} = require('node:module');
const {resolve} = require('node:path');
const sdk = createRequire(resolve(__dirname, '../functions/package.json'));
const WebSocket = sdk('faye-websocket');
const {readData} = require('./nova-access.cjs');

// A parent membership change invalidates child listeners even if no message or
// board entry changed. Re-authorize before delivering the next snapshot.
function dependencies(uid, path, docs, keys = new Set()) {
  const parts = path.split('/');
  keys.add(path);
  keys.add(`users/${uid}`);
  for (let n = 2; n < parts.length; n += 2) keys.add(parts.slice(0, n).join('/'));
  function policy(owner) {
    if (!owner || owner === uid) return;
    keys.add(`users/${uid}/friends`);
    keys.add(`users/${uid}/blocks`);
    keys.add(`users/${owner}/friends`);
    keys.add(`users/${owner}/blocks/${uid}`);
    keys.add(`users/${owner}/nchatSettings/account`);
  }
  if (parts[0] === 'avatar_decorations' || (parts[0] === 'users' && parts.length === 2)) policy(parts[1]);
  if (docs && path === 'users') {
    for (const doc of docs) policy(doc.path.slice(6));
  } else if (docs && parts[0] === 'users' && parts[2] === 'friends') {
    for (const doc of docs) {
      const peer = doc.path.split('/')[3];
      keys.add(`users/${peer}`);
      policy(peer);
    }
  } else if (docs && parts[0] === 'chats' && parts[2] === 'messages') {
    for (const {data} of docs) {
      policy(data.senderId);
      if (data.share?.kind === 'profile') policy(data.share.refId);
    }
  }
  if (parts[0] === 'clans' && parts[1]) keys.add(`clans/${parts[1]}/members/${uid}`);
  if (parts[0] === 'chats' && parts[1]) keys.add(`chats/${parts[1]}/bans/${uid}`);
  return keys;
}

function mountLive(server, db, authenticate, failure, allow, mode) {
  const sessions = new Set();
  const listeners = new Map();
  const dirty = new Set();
  let tick;
  function changed(paths) {
    for (const path of paths) {
      if (path === '*') {
        for (const client of sessions) for (const watch of client.watches.values()) dirty.add(watch);
        break;
      }
      const parent = path.slice(0, path.lastIndexOf('/'));
      for (const key of [path, parent]) {
        const watchers = listeners.get(key);
        if (watchers) for (const watch of watchers) dirty.add(watch);
      }
    }
    if (dirty.size && !tick) tick = setImmediate(() => {
      tick = null;
      for (const watch of dirty) watch.refresh();
      dirty.clear();
    });
  }
  const unsubscribe = db.onChange(changed);
  const heartbeat = setInterval(() => {
    for (const client of sessions) {
      if (!client.alive) client.socket.destroy();
      else {
        client.alive = false;
        client.ws.ping('nova', () => { client.alive = true; });
      }
    }
  }, 25_000).unref();

  function subscribe(socket, ws, claims) {
    const watches = new Map();
    const client = {socket, ws, watches, alive: true};
    sessions.add(client);
    const expiration = setTimeout(() => ws.close(4001, 'renew'),
      Math.min(300_000, Math.max(1, claims.exp * 1000 - Date.now()))).unref();
    function observe(watch, keys) {
      for (const key of watch.keys) {
        if (keys.has(key)) continue;
        const set = listeners.get(key);
        set.delete(watch);
        if (!set.size) listeners.delete(key);
      }
      for (const key of keys) {
        if (watch.keys.has(key)) continue;
        if (!listeners.has(key)) listeners.set(key, new Set());
        listeners.get(key).add(watch);
      }
      watch.keys = keys;
    }
    function cancel(id) {
      const current = watches.get(id);
      if (!current) return;
      dirty.delete(current);
      watches.delete(id);
      observe(current, new Set());
    }
    function send(message) {
      if (socket.destroyed || ws.readyState !== 1) return;
      if (socket.writableLength > 4 * 1024 * 1024) return socket.destroy();
      ws.send(JSON.stringify(message));
    }
    ws.on('close', () => {
      clearTimeout(expiration);
      sessions.delete(client);
      for (const id of watches.keys()) cancel(id);
    });
    ws.on('message', event => {
      if (typeof event.data !== 'string') return ws.close(4000, 'invalid_frame');
      let frame;
      try { frame = JSON.parse(event.data); } catch { return ws.close(4000, 'invalid_frame'); }
      const id = frame?.id;
      if (!Number.isSafeInteger(id) || id <= 0) return ws.close(4000, 'invalid_id');
      cancel(id);
      if (frame.cancel === true) return;
      const spec = frame.watch;
      if (!spec || typeof spec.path !== 'string' || !spec.path || spec.path.length > 2048 || spec.path.split('/').length > 16) {
        return send({id, error: {code: 'invalid-argument', message: 'invalid_watch'}});
      }
      if (watches.size >= 200 || !allow(claims.uid, 'watch')) {
        return send({id, error: {code: 'resource-exhausted', message: 'too_many_watches'}});
      }
      let current = null, pending = false, running = false;
      const incremental = frame.delta === true && !spec.count && /^chats\/[^/]+\/messages$/.test(spec.path);
      const projected = !spec.count && /^(?:users(?:\/[^/]+(?:\/friends(?:\/[^/]+)?)?)?|avatar_decorations\/[^/]+|nchat_locations\/[^/]+|chats(?:\/[^/]+(?:\/messages(?:\/[^/]+)?)?)?)$/.test(spec.path);
      const watch = {keys: new Set(), refresh: async () => {
        if (running) { pending = true; return; }
        running = true;
        try {
          do {
            pending = false;
            const keys = projected ? new Set() : undefined;
            const result = await readData(db, claims, spec, keys);
            if (watches.get(id) !== watch) return;
            if (pending) continue;
            // Policy changes can alter a projection without changing its source
            // version. Keep CAS versions intact and replace obsolete dependencies.
            if (projected) observe(watch, dependencies(claims.uid, spec.path, result.docs, keys));
            if (incremental) {
              // Indices refer only to the last published projection for this watch.
              // Re-authorize and compare the full projection, not just CAS versions.
              const next = new Map();
              let changed = current?.size !== result.docs.length;
              const delta = result.docs.map((row, index) => {
                const json = JSON.stringify(row);
                next.set(row.path, {index, json});
                const old = current?.get(row.path);
                if (old?.json === json) {
                  if (old.index !== index) changed = true;
                  return old.index;
                }
                changed = true;
                return row;
              });
              if (changed) {
                send(current ? {id, delta} : {id, result});
                current = next;
              }
              continue;
            }
            const state = projected ? JSON.stringify(result) :
              JSON.stringify([result.count, result.docs?.map(doc => [doc.path, doc.version])]);
            if (current !== state) {
              current = state;
              send({id, result});
            }
          } while (pending);
        } catch (err) {
          if (watches.get(id) !== watch) return;
          cancel(id);
          send({id, error: failure(err).error});
        } finally { running = false; }
      }};
      watches.set(id, watch);
      observe(watch, dependencies(claims.uid, spec.path));
      void watch.refresh();
    });
  }

  server.on('upgrade', async (req, socket, head) => {
    socket.on('error', () => socket.destroy());
    const reject = status => socket.end(`HTTP/1.1 ${status}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
    if (req.url !== '/v2/live' || !WebSocket.isWebSocket(req) || req.headers['sec-websocket-version'] !== '13') {
      return reject('400 Bad Request');
    }
    if (mode !== 'active') return reject('503 Service Unavailable');
    socket.pause();
    let claims;
    try { claims = await authenticate(req); } catch { return reject('401 Unauthorized'); }
    if (socket.destroyed) return;
    if (!allow(claims.uid, 'connect') || sessions.size >= 512) return reject('429 Too Many Requests');
    const ws = new WebSocket(req, socket, head, null, {maxLength: 32768});
    subscribe(socket, ws, claims);
    socket.resume();
  });
  let closed = false;
  return () => {
    if (closed) return;
    closed = true;
    unsubscribe();
    clearInterval(heartbeat);
    clearImmediate(tick);
    for (const client of sessions) client.socket.destroy();
  };
}

module.exports = {mountLive};
