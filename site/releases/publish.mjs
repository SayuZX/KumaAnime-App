import {copyFile, mkdir, mkdtemp, readdir, rename, rm, stat} from 'node:fs/promises';
import {join} from 'node:path';
import {syncReleases, verifyDownload} from './sync.mjs';

// The site user has no access to Nova's update tree. Mirror only verified public
// installers. Digest paths let in-flight downloads survive an atomic feed switch.
const root = process.argv[2];
if (!root) throw new Error('Expected a dedicated publication directory');
const installers = join(root, 'apk');
await mkdir(installers, {recursive: true});
const temp = await mkdtemp(join(root,'.publish-'));
const live = join(root, 'releases.json');
const candidate = join(temp, 'releases.json');
const missing = error => { if (error.code !== 'ENOENT') throw error; };

async function install({sha256, url, size}) {
  const filename = `${sha256}.apk`;
  const out = join(installers, filename);
  const prior = await stat(out).catch(missing);
  if (prior?.size === size) return;
  const file = join(temp, filename);
  await verifyDownload(fetch, {url, sha256, size}, file);
  await rename(file, out);
}

try {
  await copyFile(live, candidate).catch(missing);
  const feed = await syncReleases(candidate);
  const files = feed.latest?.apks ?? [];
  for (const file of files) await install(file);
  await rename(candidate, live);
  const active = new Set(files.map(file => `${file.sha256}.apk`));
  for (const name of await readdir(installers)) {
    if (!/^[a-f0-9]{64}\.apk$/.test(name) || active.has(name)) continue;
    const path = join(installers, name);
    if (Date.now() - (await stat(path)).mtimeMs > 7 * 86400_000) await rm(path);
  }
  console.log(`Published ${files.length} APKs for stable generation ${feed.generation}`);
} finally {
  await rm(temp, {recursive:true, force:true});
}
