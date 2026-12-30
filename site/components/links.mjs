import {mkdir, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';

export const accountPaths = ['/verify-email', '/reset-password'];

export function associations(env) {
  const digest = env.NOVA_ANDROID_CERT_SHA256?.trim();
  const team = env.NOVA_APPLE_TEAM_ID?.trim();
  const bundle = env.NOVA_IOS_BUNDLE_ID?.trim() || 'com.example.kumaanime';
  if (digest && !/^(?:[a-f\d]{64}|(?:[a-f\d]{2}:){31}[a-f\d]{2})$/i.test(digest)) {
    throw new Error('Invalid NOVA_ANDROID_CERT_SHA256 signing certificate digest');
  }
  if (team && !/^[A-Z0-9]{10}$/.test(team)) throw new Error('Invalid NOVA_APPLE_TEAM_ID');
  if (team && !/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(bundle)) throw new Error('Invalid NOVA_IOS_BUNDLE_ID');
  const android = digest ? [{
    relation: ['delegate_permission/common.handle_all_urls'],
    target: {
      namespace: 'android_app', package_name: 'app.kumaanime',
      sha256_cert_fingerprints: [digest.replaceAll(':', '').toUpperCase().match(/../g).join(':')],
    },
  }] : [];
  const details = team ? [{appID: `${team}.${bundle}`, paths: accountPaths}] : [];
  return {'assetlinks.json': android, 'apple-app-site-association': {applinks: {apps: [], details}}};
}

export async function writeAssociations(dist, {overridesOnly = false} = {}) {
  const dir = join(dist, '.well-known');
  const files = associations(process.env);
  await mkdir(dir, {recursive: true});
  for (const [name, body] of Object.entries(files)) {
    const configured = name === 'assetlinks.json' ? body.length : body.applinks.details.length;
    if (!configured && overridesOnly) continue;
    if (!configured) console.warn(`No signing identity configured for ${name}; publishing no app claims.`);
    await writeFile(join(dir, name), JSON.stringify(body) + '\n');
  }
}

// The publish host may have signing identities not available to the build job.
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await writeAssociations(process.argv[2], {overridesOnly: true});
}
