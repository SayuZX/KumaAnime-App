import {createHash} from 'node:crypto';
import updates from '../../server/updates-manifest.cjs';

export const {check, checkPatchHeader, compare, maxEnvelope, maxPatchHeader} = updates;
export const abis = ['universal', 'arm64-v8a', 'armeabi-v7a', 'x86_64'];
export const releaseKey = updates.publicKey('VEAQyQbAki7Ok9N/qnyyoEXQQ/1r1lvLDU53V8pflKE=');

// The isolated site worker verifies exactly the same catalog as the gateway,
// but must never promote resource packs, internal builds or store-only code.
export function stableManifest(bytes, key) {
  const {generation, modules} = updates.verifyManifest(bytes, 'stable', key);
  const digest = createHash('sha256').update(bytes).digest('hex');
  return {generation, digest, modules: modules.filter(entry => entry.id === 'core')};
}
