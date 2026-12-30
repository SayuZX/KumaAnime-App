// Precache a complete release. Never intercept auth, account links, APIs or downloads.
const publicFiles = new Set(policyFiles);
self.addEventListener('install', event => {
  event.waitUntil(caches.open(policyCache).then(cache => cache.addAll(policyFiles)));
});
self.addEventListener('activate', event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(keys
    .filter(key => key.startsWith('nova-policy-') && key !== policyCache)
    .map(key => caches.delete(key)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', event => {
  const {request} = event;
  const url = new URL(request.url);
  if (request.method !== 'GET' || url.origin !== self.location.origin) return;
  let path = url.pathname + url.search;
  if (!url.search && !path.endsWith('/') && publicFiles.has(path + '/')) path += '/';
  if (!publicFiles.has(path)) return;
  event.respondWith(fetch(request).catch(async () => {
    const cached = await (await caches.open(policyCache)).match(path);
    return cached ?? Response.error();
  }));
});
