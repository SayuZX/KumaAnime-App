import {createReadStream} from 'node:fs';
import {readFile, stat} from 'node:fs/promises';
import {createServer} from 'node:http';
import {extname, join} from 'node:path';
import {Readable} from 'node:stream';
import {pipeline} from 'node:stream/promises';
import {stableProxy, trustedFile} from './public/assets/update-files.js';

const root = join(import.meta.dirname, 'dist');
const mime = {'.html':'text/html; charset=utf-8', '.css':'text/css', '.js':'text/javascript', '.webp':'image/webp', '.png':'image/png', '.svg':'image/svg+xml', '.woff2':'font/woff2', '.mp4':'video/mp4', '.json':'application/json', '.webmanifest':'application/manifest+json', '.jpg':'image/jpeg', '.xml':'application/xml', '.zip':'application/zip'};

async function serve(request, res) {
  const path = new URL(request.url, 'http://localhost').pathname;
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
    const response = await fetch(url, {method:request.method, headers, redirect:'error', signal:AbortSignal.timeout(120000)});
    for (const key of ['content-length','content-range','accept-ranges','etag']) if (response.headers.has(key)) res.setHeader(key, response.headers.get(key));
    res.writeHead(response.status, {'Content-Type':suffix ? 'application/octet-stream' : 'application/vnd.android.package-archive','Content-Disposition':'attachment'});
    if (!response.body) return res.end();
    return pipeline(Readable.fromWeb(response.body),res);
  }
  const file = join(root, path.endsWith('/') ? path + 'index.html' : path);
  const entry = await stat(file);
  if (entry.isDirectory()) return res.writeHead(308, {Location: path + '/'}).end();
  const range = /^bytes=(\d+)-(\d*)$/.exec(request.headers.range);
  const start = range ? Number(range[1]) : 0;
  const end = range?.[2] ? Math.min(Number(range[2]), entry.size - 1) : entry.size - 1;
  if (start > end) return res.writeHead(416).end();
  if (range) res.setHeader('Content-Range',`bytes ${start}-${end}/${entry.size}`);
  res.writeHead(range ? 206 : 200, {'Content-Type': mime[extname(file)] ?? 'text/plain; charset=utf-8','Accept-Ranges':'bytes','Content-Length':end-start+1});
  if (request.method === 'HEAD') return res.end();
  return pipeline(createReadStream(file, {start, end}), res);
}
const port = Number(process.env.PORT || 4180);
createServer((req,res) => serve(req,res).catch(error => {
  if (res.headersSent || res.destroyed) return res.destroy();
  if (error.code !== 'ENOENT') { console.error(error.message); return res.writeHead(502).end(); }
  res.writeHead(404, {'Content-Type':'text/html; charset=utf-8'});
  createReadStream(join(root, '404.html')).on('error', () => res.end()).pipe(res);
})).listen(port, '127.0.0.1', () => console.log(`Nova http://127.0.0.1:${port}`));
