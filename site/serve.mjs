import {createReadStream} from 'node:fs';
import {readFile, stat} from 'node:fs/promises';
import {createServer} from 'node:http';
import {extname, join} from 'node:path';
import {Readable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
import {stableProxy, trustedFile} from './public/assets/update-files.js';
import {accountPaths} from './components/links.mjs';

const root = join(import.meta.dirname, 'dist');
const mime = {'.html':'text/html; charset=utf-8', '.css':'text/css', '.js':'text/javascript', '.webp':'image/webp', '.png':'image/png', '.svg':'image/svg+xml', '.woff2':'font/woff2', '.mp4':'video/mp4', '.json':'application/json', '.webmanifest':'application/manifest+json', '.jpg':'image/jpeg', '.xml':'application/xml', '.zip':'application/zip'};

const accountHeaders = {
  'Cache-Control': 'no-store, private',
  'Referrer-Policy': 'no-referrer',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Content-Security-Policy': "default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'",
};

async function accountProxy(request, res) {
  const route = /^\/api\/auth\/(email\/verify|password\/(?:reset|forgot))$/.exec(request.url);
  if (!route) return res.writeHead(404).end();
  if (request.method !== 'POST') return res.writeHead(405).end();
  const {host, origin, 'sec-fetch-site': site} = request.headers;
  const port = request.socket.localPort;
  if (![`127.0.0.1:${port}`, `localhost:${port}`].includes(host) || (site && site !== 'same-origin') ||
      (origin && origin !== `http://${host}` && !(origin === 'null' && site === 'same-origin'))) return res.writeHead(403).end();
  if (!/^application\/json(?:; *charset=utf-8)?$/i.test(request.headers['content-type'])) return res.writeHead(415).end();
  if (Number(request.headers['content-length']) > 8192) return res.writeHead(413).end();
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > 8192) return res.writeHead(413).end();
    chunks.push(chunk);
  }
  const upstream = await fetch(`http://127.0.0.1:3087/v2/auth/${route[1]}`, {
    method: 'POST', headers: {'Content-Type': 'application/json'}, body: Buffer.concat(chunks, size),
    redirect: 'error', signal: AbortSignal.timeout(30000),
  });
  res.writeHead(upstream.status, {'Content-Type': 'application/json'});
  return res.end(new Uint8Array(await upstream.arrayBuffer()));
}

async function serve(request, res) {
  const path = new URL(request.url, 'http://localhost').pathname;
  const account = accountPaths.includes(path);
  if (account || path.startsWith('/api/auth/')) {
    for (const [name, value] of Object.entries(accountHeaders)) res.setHeader(name, value);
    if (!account) return accountProxy(request, res);
  }
  if (!['GET', 'HEAD'].includes(request.method)) return res.writeHead(405).end();
  const apk = /^\/apk\/([a-f0-9]{64})\.apk$/.exec(path);
  const proxy = path.startsWith(stableProxy) && /^([a-f0-9]{64})(\.patch)?$/.exec(path.slice(stableProxy.length));
  if (apk || proxy) {
    const {latest} = JSON.parse(await readFile(join(root,'releases.json'), 'utf8'));
    const current = latest?.apks ?? [];
    const suffix = proxy?.[2] ?? '';
    const files = apk ? current : current.flatMap(file => file.previous ?? []).map(prior => suffix ? prior.patch : prior);
    const file = files.find(entry => entry?.sha256 === (apk || proxy)[1]);
    if (!trustedFile(file, suffix)) return res.writeHead(404).end();
    const {url} = file;
    const headers = request.headers.range ? {Range: request.headers.range} : {};
    // Limit inactivity rather than truncating a healthy APK download on slow links.
    const transfer = new AbortController();
    const idle = setTimeout(() => transfer.abort(), 60_000);
    res.once('close', () => { clearTimeout(idle); transfer.abort(); });
    const response = await fetch(url, {method:request.method, headers, redirect:'error', signal:transfer.signal});
    for (const key of ['content-length','content-range','accept-ranges','etag']) if (response.headers.has(key)) res.setHeader(key, response.headers.get(key));
    res.writeHead(response.status, {'Content-Type':suffix ? 'application/octet-stream' : 'application/vnd.android.package-archive','Content-Disposition':'attachment'});
    if (!response.body) return res.end();
    return pipeline(Readable.fromWeb(response.body), async function* (source) {
      for await (const chunk of source) {
        idle.refresh();
        yield chunk;
      }
    }, res);
  }
  const directory = path.endsWith('/') || /^\/(?:id\/)?(?:download|updates)$/.test(path);
  const file = directory ? join(root, path, 'index.html') : join(root, path);
  const entry = await stat(file);
  if (entry.isDirectory()) return res.writeHead(308, {Location: path + '/'}).end();
  const range = /^bytes=(\d+)-(\d*)$/.exec(request.headers.range);
  const start = range ? Number(range[1]) : 0;
  const end = range?.[2] ? Math.min(Number(range[2]), entry.size - 1) : entry.size - 1;
  if (start > end) return res.writeHead(416).end();
  if (range) res.setHeader('Content-Range',`bytes ${start}-${end}/${entry.size}`);
  const type = account ? mime['.html'] : path === '/.well-known/apple-app-site-association' ? mime['.json'] : mime[extname(file)];
  res.writeHead(range ? 206 : 200, {'Content-Type': type ?? 'text/plain; charset=utf-8','Accept-Ranges':'bytes','Content-Length':end-start+1});
  if (request.method === 'HEAD') return res.end();
  return pipeline(createReadStream(file, {start, end}), res);
}
const port = Number(process.env.PORT || 4180);
createServer((req,res) => serve(req,res).catch(error => {
  if (res.headersSent || res.destroyed) return res.destroy();
  if (error.code !== 'ENOENT') {
    if (!res.hasHeader('Referrer-Policy')) console.error(error.name);
    return res.writeHead(502).end();
  }
  res.writeHead(404, {'Content-Type':'text/html; charset=utf-8'});
  createReadStream(join(root, '404.html')).on('error', () => res.end()).pipe(res);
})).listen(port, '127.0.0.1', () => console.log(`Nova http://127.0.0.1:${port}`));
