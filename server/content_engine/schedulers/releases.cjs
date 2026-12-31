'use strict';
const {FieldValue, uidKey} = require('../../nova-access-common.cjs');
const {digest} = require('../core/request.cjs');
const {enqueueNotification} = require('../../../functions/lib/src/nchat/outbox.js');
const minute = 60000;
const periods = {
  anime: 20,
  donghua: 20,
  series: 45,
  movie: 120,
  manga: 30,
  manhwa: 30,
  manhua: 30,
  comic: 30,
  novel: 60,
};

function releaseState(item, now) {
  let known = false, aired = 0, season = 0, number = 0;
  function record(unit) {
    if (unit?.release == null) return;
    const date = typeof unit.release === 'number' ? unit.release : Date.parse(unit.release);
    if (!Number.isFinite(date)) return;
    known = true;
    if (date > now || date < aired) return;
    const part = Number(unit.number);
    const series = Number(unit.season ?? 1);
    if (date > aired) {
      aired = date;
      season = number = 0;
    }
    if (!Number.isFinite(part) || part <= 0 || !Number.isSafeInteger(series) || series < 0) return;
    if (series > season || (series === season && part > number)) {
      season = series;
      number = part;
    }
  }
  for (const unit of item.units ?? []) record(unit);
  record(item.previousEpisode);
  record(item.nextEpisode);
  record(item.scheduledEpisode);
  record({release: item.latestChapterDate, number: item.latestChapter});
  // Season totals and advance listings are not evidence of publication.
  const announced = item.status === 'upcoming' || item.seasons?.length || item.nextEpisode || item.scheduledEpisode;
  const count = known || announced ? 0 : Math.max(Number(item.episodeCount) || 0, Number(item.chapterCount) || 0);
  return {count, aired, season, number};
}

async function projectRelease(db, ref, item, now, minInterval = 0) {
  const next = releaseState(item, now);
  const {event, cursor} = await db.runTransaction(async (tx) => {
    const current = await tx.get(ref);
    if (!current.exists || current.get('contentId') !== item.id) return {};
    const pending = current.get('dispatch');
    if (pending) return {event: pending, cursor: current.get('after')};
    const before = current.get('state');
    // Several chapters or a double episode can share one publication date.
    // A new ordinal at the same time is a release, not a metadata refresh.
    const aired = before?.aired ?? 0;
    const later = next.aired > aired;
    const sameDate = next.aired > 0 && next.aired === aired &&
      (next.season > (before?.season ?? 0) || next.season === before?.season && next.number > before.number);
    const state = {
      count: Math.max(before?.count ?? 0, next.count),
      aired: Math.max(aired, next.aired),
      season: later || sameDate ? next.season : before?.season ?? 0,
      number: later || sameDate ? next.number : before?.number ?? 0,
    };
    const changed = before && (later || (sameDate && before.number > 0) ||
      (state.count > before.count && !aired));
    const event = changed ? digest(`${item.id}:${state.count}:${state.aired}:${state.season}:${state.number}`) : null;
    tx.update(ref, {
      state,
      dispatch: event,
      after: '',
      nextSync: now + Math.max(minInterval, periods[item.kind]) * minute,
      failures: 0,
    });
    return {event};
  });
  if (!event) return 0;
  let after = cursor ?? '',
    delivered = 0;
  for (;;) {
    let query = ref.collection('members').orderBy('__name__');
    if (after) query = query.startAfter(after);
    const page = await query.limit(50).get();
    const last = page.docs.at(-1)?.id ?? '';
    const more = page.size === 50;
    delivered += await db.runTransaction(async (tx) => {
      if ((await tx.get(ref)).get('dispatch') !== event) return 0;
      let count = 0;
      for (const row of page.docs) {
        const uid = row.id;
        if (!uidKey(uid)) continue;
        const [member, profile, settings, notice] = await tx.getAll(
          row.ref,
          db.doc(`users/${uid}`),
          db.doc(`users/${uid}/nchatSettings/account`),
          db.doc(`users/${uid}/notifications/${event}`)
        );
        if (
          notice.exists ||
          !profile.exists ||
          profile.get('anonymous') ||
          profile.get('standing') === 'suspended' ||
          member.get('enabled') !== true ||
          member.get('contentId') !== item.id ||
          settings.get('values.contentReleaseNotifications') === false ||
          settings.get('values.notifications') === false
        )
          continue;
        tx.create(notice.ref, {
          kind: 'contentRelease',
          read: false,
          createdAt: FieldValue.serverTimestamp(),
          payload: {contentId: item.id, title: item.title},
        });
        enqueueNotification(tx, notice.ref, 'contentRelease');
        count++;
      }
      tx.update(ref, {after: more ? last : '', dispatch: more ? event : null});
      return count;
    });
    if (!more) break;
    after = last;
  }
  return delivered;
}

class CatalogJobs {
  constructor(engine) {
    this.engine = engine;
    this.db = engine.db;
    this.next = new Map();
    this.cursor = '';
    this.stopped = false;
    this.clock = engine.now;
  }
  async followed(signal) {
    let query = this.db.collection('nova_follows').orderBy('__name__');
    if (this.cursor) query = query.startAfter(this.cursor);
    const page = await query.limit(16).get();
    for (const row of page.docs) {
      signal.throwIfAborted();
      this.cursor = row.id;
      if (row.get('nextSync') > this.clock() && !row.get('dispatch')) continue;
      const id = row.get('contentId');
      if (typeof id !== 'string' || digest(id) !== row.id) continue;
      try {
        const provider = this.engine.registry.get(id.split(':', 1)[0]);
        if (provider.scheduled === false || !provider.enabled || provider.maintenance) continue;
        if ((await row.ref.collection('members').where('enabled', '==', true).limit(1).get()).empty) continue;
        const {result} = await this.engine.public({action: 'detail', id, locale: 'id', refresh: true}, signal);
        await projectRelease(this.db, row.ref, result, this.clock(), provider.intervalMinutes);
      } catch (error) {
        if (signal.aborted) return;
        const failures = (row.get('failures') ?? 0) + 1;
        await row.ref.update({failures, nextSync: this.clock() + minute * 2 ** Math.min(failures, 7)});
      }
    }
    if (page.size < 16) this.cursor = '';
  }
  async once(signal) {
    await this.engine.registry.load();
    for (const p of this.engine.registry.all()) {
      if (!p.enabled || p.maintenance || p.scheduled === false) continue;
      signal.throwIfAborted();
      const now = this.clock();
      let due = this.next.get(p.id);
      if (!due || due.version !== p.version) {
        const saved = await this.db.doc(`nova_sync_state/${p.id}`).get();
        due = {
          version: p.version,
          probe: now + 600000,
          sync: Math.min(saved.get('nextSync') ?? now, now + p.intervalMinutes * minute),
          fails: 0,
        };
        this.engine.health.stats(p.id).lastSync = saved.get('lastSync') ?? 0;
        this.next.set(p.id, due);
      }
      try {
        if (due.sync <= now) {
          await this.engine.synchronize(p, signal);
          due.sync = now + minute * p.intervalMinutes;
          due.fails = 0;
          due.probe = now + 600000;
        } else if (due.probe <= now) {
          due.probe = now + 600000;
          await this.engine.probe(p, signal);
        }
      } catch (error) {
        if (signal.aborted) return;
        if (due.sync <= now) due.sync = now + minute * 2 ** Math.min(6, ++due.fails);
      }
    }
    await this.followed(signal);
    await this.engine.cleanup();
  }
  start() {
    let timer;
    const controller = new AbortController();
    const loop = async () => {
      try {
        await this.once(controller.signal);
      } catch (error) {
        if (!this.stopped) console.warn('nova_content_sync', error.code ?? error.name);
      }
      if (!this.stopped) timer = setTimeout(loop, minute).unref();
    };
    timer = setTimeout(loop, 5000).unref();
    return () => {
      this.stopped = true;
      clearTimeout(timer);
      controller.abort();
    };
  }
}
module.exports = {CatalogJobs, projectRelease, releaseState};
