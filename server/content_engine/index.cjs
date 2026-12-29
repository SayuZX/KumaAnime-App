'use strict';
const {allow, valid, session, identity, roleOf, fail} = require('../nova-access-common.cjs');
const {isAdminRole} = require('../../functions/lib/src/core/guards.js');
const {ContentEngine} = require('./core/engine.cjs');
const {CatalogJobs} = require('./schedulers/releases.cjs');
const {admin, moderate, observe, verifyRequests} = require('./admin.cjs');
const {tracking} = require('./tracking.cjs');
const {handleParty} = require('./party.cjs');
const providers = [
  require('./providers/anime.cjs'),
  require('./providers/cinema.cjs'),
  require('./providers/comics.cjs'),
];
const controls = new Set(['admin.providers', 'admin.configure', 'admin.refresh', 'admin.clear']);
function contentService(db) {
  const engine = new ContentEngine({db, providers, moderate, observe, verifyRequests});
  const jobs = new CatalogJobs(engine);
  async function run(request) {
    const {data, auth} = request;
    const claims = auth.token;
    const uid = identity(claims);
    allow(data.owner === uid && claims.firebase.sign_in_provider !== 'anonymous');
    const {action} = data;
    valid(typeof action === 'string' && action.length < 50);
    const result = await db.runTransaction(async (tx) => {
      const ctx = await session(db, tx, claims);
      const user = await ctx.profile();
      allow(user && user.anonymous !== true && user.standing !== 'suspended');
      ctx.canManage = isAdminRole(roleOf(user), Array.isArray(user.permissions) ? user.permissions : []);
      if (action === 'admin.access') return {canManage: ctx.canManage};
      if (action.startsWith('admin.')) allow(ctx.canManage);
      let response;
      if (controls.has(action)) ctx.charge('catalogOperations', action === 'admin.providers' ? 60 : 12);
      else if (action.startsWith('track.')) response = await tracking(ctx, data);
      else if (['partyCreate', 'partyState', 'partyUpdate'].includes(action))
        response = await handleParty(ctx, data);
      else if (action.startsWith('admin.') || action === 'report.create') response = await admin(ctx, data);
      else fail('invalid-argument', 'unknown_action');
      await ctx.applyRates();
      return response;
    });
    // Provider I/O never occupies the SQLite transaction queue.
    if (controls.has(action)) return engine.manage(data, uid);
    return result;
  }
  return {run, read: (input, signal) => engine.public(input, signal), start: () => jobs.start()};
}
module.exports = {contentService};
