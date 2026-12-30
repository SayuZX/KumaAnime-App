export const updateOrigin = 'https://nova.axiomcreative.xyz/api';
export const legacyOrigin = 'https://ai.axiomcreative.xyz/nova-api';
export const stablePath = '/updates/files/stable/';
export const stableProxy = new URL(updateOrigin).pathname + stablePath;

export function trustedFile(file, suffix = '') {
  if (typeof file?.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(file.sha256)) return false;
  const path = stablePath + file.sha256 + suffix;
  return file.url === updateOrigin + path || file.url === legacyOrigin + path;
}

export function compatiblePatch(patch, source, target) {
  return trustedFile(patch, '.patch') && Number.isSafeInteger(source?.updaterVersion) &&
    source.updaterVersion >= patch.minUpdaterVersion && patch.sourceSha256 === source.sha256 && patch.targetSha256 === target.sha256 &&
    patch.minUpdaterVersion === 1 && Number.isSafeInteger(patch.size) && patch.size > 0 && patch.size < target.size * 0.9 &&
    typeof patch.path === 'string' && /^[\w-][\w.-]*\.patch$/.test(patch.path);
}
