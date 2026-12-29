'use strict';

const {filterItems} = require('../../core/catalog.cjs');
const {failure} = require('../../core/request.cjs');
const {empty, requireId, unique} = require('./common.cjs');
const {host, hosts, discover, fetchRows, enrich, links, qid, filmTypes, isType, label} = require('./wikidata.cjs');

module.exports = {
  id: 'wikidata', name: 'Wikidata', site: `https://${host}/`, license: 'Wikidata · CC0 1.0', kinds: ['movie'],
  hosts, mediaHosts: [], priority: 30, minIntervalMs: 750, minIntervalMinutes: 120, minTtlMinutes: 60, ttlMs: 7200000,
  async search(ctx) {
    // A release date does not establish current theatrical availability.
    if (ctx.filters.sub || ['ongoing', 'schedule', 'seasonal', 'playing'].includes(ctx.sort)) return empty();
    const result = await discover(ctx);
    let items = filterItems(result.items, ctx);
    if (['completed', 'upcoming'].includes(ctx.sort)) items = items.filter(row => row.status === ctx.sort);
    if (ctx.sort === 'latest') items = items.filter(row => row.status === 'completed');
    if (ctx.sort === 'top') items = items.filter(row => row.rating > 0).sort((a, b) => b.rating - a.rating);
    return {items, more: result.more};
  },
  async detail(ctx) {
    const [row] = await fetchRows(ctx, [requireId(ctx.id, qid)]);
    if (!row || !isType(row, filmTypes)) throw failure('not-found', 'unknown_movie');
    const before = links(row, 'P155');
    const after = links(row, 'P156');
    const ids = unique([...before, ...after]).filter(id => id !== ctx.id).slice(0, 6);
    const [[item], related] = await Promise.all([
      enrich(ctx, [row], false, true),
      ids.length ? fetchRows(ctx, ids).then(rows => enrich(ctx, rows, false)) : [],
    ]);
    if (!item) throw failure('not-found', 'unnamed_movie');
    item.related = related.map(other => ({...other, relation: before.includes(other.externalIds.wikidata) ? 'prequel' : 'sequel'}));
    return item;
  },
  async units() { return empty(); },
  async resolve() { throw failure('not-found', 'metadata_only'); },
  async health(ctx) {
    const [row] = await fetchRows(ctx, ['Q107585555']);
    return !!row && isType(row, filmTypes) && !!label(row, 'en') && links(row, 'P495').includes('Q30');
  },
};
