'use strict';

const {test} = require('node:test');
const assert = require('node:assert/strict');
const {mkdtempSync, rmSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {openStore} = require('./nova-store.cjs');
const {Timestamp} = require('./nova-store-values.cjs');

test('10,020 group messages: seek across tied timestamps while a new burst arrives', async t => {
  const dir = mkdtempSync(join(tmpdir(), 'nchat-history-'));
  const db = openStore(join(dir, 'history.sqlite'));
  t.after(async () => {
    await db.terminate();
    rmSync(dir, {recursive: true, force: true});
  });
  const rows = db.collection('chats/group/messages');
  const key = n => n.toString().padStart(6, '0');
  async function insert(start, count) {
    const batch = db.batch();
    for (let n = start; n < start + count; n++) {
      batch.create(rows.doc(key(n)), {
        createdAt: new Timestamp(1000 + Math.floor(n / 43), 0), senderId: `member${n % 12}`,
        type: 'text', text: `Message ${n}`,
      });
    }
    await batch.commit();
  }
  const count = 10020;
  const seed = performance.now();
  for (let n = 0; n < count; n += 334) await insert(n, 334);
  const inserted = performance.now() - seed;
  const query = rows.orderBy('createdAt', 'desc').orderBy('__name__', 'desc');
  const times = [];
  let cursor, remaining = count;
  do {
    const page = (cursor ? query.startAfter(cursor.get('createdAt'), cursor.id) : query).limit(30);
    const start = performance.now();
    const {docs} = await page.get();
    times.push(performance.now() - start);
    assert.equal(docs.length, Math.min(30, remaining));
    for (const doc of docs) assert.equal(doc.id, key(--remaining));
    if (!cursor) await insert(count, 120);
    cursor = docs.at(-1);
  } while (cursor);
  assert.equal(remaining, 0);
  assert.equal((await query.limit(1).get()).docs[0].id, key(count + 119));
  const first = times[0];
  times.sort((a, b) => a - b);
  t.diagnostic(`batch insert ${inserted.toFixed(1)} ms; first ${first.toFixed(2)} ms; ` +
    `page p95 ${times[Math.floor(times.length * .95)].toFixed(2)} ms (${times.length} reads)`);
});
