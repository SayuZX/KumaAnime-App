import {DocumentReference, FieldValue, Timestamp} from 'firebase-admin/firestore';
import {db} from '../core/firebase';
import {sha256} from '../core/hash';
import {asMap, asString, DAY_MS} from '../core/values';
import {recipientPolicy} from './center';
import {claimDispatch, deliverPush, targetsFor} from './messageNotifications';

export async function dispatchRelease(ref: DocumentReference, created: Timestamp) {
  const snapshot = await ref.get();
  if (snapshot.get('kind') !== 'contentRelease' || !snapshot.createTime?.isEqual(created) ||
      snapshot.get('read') || Date.now() - created.toMillis() > DAY_MS)
    return;
  const payload = asMap(snapshot.get('payload'));
  const contentId = asString(payload.contentId);
  if (!contentId) return;
  const uid = ref.parent.parent!.id;
  const member = await db.doc(`nova_follows/${sha256(contentId)}/members/${uid}`).get();
  if (member.get('enabled') !== true || member.get('contentId') !== contentId) return;
  const policy = await recipientPolicy(uid, '', '');
  if (policy.user.anonymous === true || !policy.allows('contentRelease', 'contentRelease')) return;
  const targets = await targetsFor(uid, 'contentReleaseNotifications');
  if (!targets.length) return;
  const dispatch = db.doc(`notification_dispatches/release_${sha256(ref.path)}`);
  // Retry only destinations the provider has not accepted. Re-read the follow,
  // recipient policy and active devices above on every outbox attempt.
  const accepted = new Set<string>();
  const claim = await claimDispatch(dispatch, accepted);
  if (claim === 'done') return;
  if (claim === 'busy') throw new Error('notification_dispatch_busy');
  const finish = {updatedAt: FieldValue.serverTimestamp(), leaseUntil: FieldValue.delete()};
  try {
    const delivery = await deliverPush(targets, (id, locked) => {
      const label = id ? 'Rilis baru' : 'New release';
      const name = policy.preview && !locked ? Array.from(asString(payload.title)).slice(0, 160).join('') : '';
      return {
        ...policy.settings,
        preview: String(policy.preview && !locked),
        protected: String(locked),
        recipientUid: uid,
        kind: 'contentRelease',
        updateId: ref.id,
        contentId,
        title: 'Nova',
        body: name ? `${label}: ${name}` : label,
      };
    }, DAY_MS, accepted);
    if (delivery.transient) throw new Error('notification_delivery_transient_failure');
    await dispatch.update({...finish, status: accepted.size ? 'sent' : 'skipped', accepted: FieldValue.delete(),
      successCount: accepted.size, failureCount: delivery.failure});
  } catch (error) {
    await dispatch.update({...finish, status: 'failed', accepted: [...accepted]});
    throw error;
  }
}
