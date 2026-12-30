import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { createAxiomClient } from "./axiomClient.mjs";
import { AuthError, createFirebaseVerifier } from "./firebaseAuth.mjs";
import { ApiError, createBillingStore } from "./store.mjs";
import { settlement } from './webhook.mjs';

const MAX_BODY_BYTES = 16 * 1024;

async function readBody(req) {
  const chunks = [];
  let size = 0;
  for await (const chunk of req.iterator({destroyOnReturn: false})) {
    size += chunk.length;
    if (size > MAX_BODY_BYTES) {
      req.resume();
      throw new ApiError('invalid-argument', 'payload_too_large', 413);
    }
    chunks.push(chunk);
  }
  return Buffer.concat(chunks, size);
}

function jsonBody(raw) {
  try {
    const body = raw.length ? JSON.parse(raw.toString('utf8')) : {};
    if (body && typeof body === 'object' && !Array.isArray(body)) return body;
  } catch (error) {
    if (!(error instanceof SyntaxError)) throw error;
  }
  throw new ApiError('invalid-argument', 'invalid_json');
}

async function authorizeWatch(origin, caller, authorization) {
  const unavailable = new ApiError('unavailable', 'standing_unavailable', 503);
  let response, body;
  try {
    response = await fetch(origin, {method: 'POST', headers: {authorization},
      signal: AbortSignal.timeout(4000), redirect: 'error'});
    body = await response.json();
  } catch { throw unavailable; }
  if (response.status === 403 && body?.error?.message === 'standing_restricted') {
    throw new ApiError('permission-denied', 'standing_restricted', 403);
  }
  if (response.status !== 200 || body?.uid !== caller.uid || body.allowed !== true) throw unavailable;
}

function sendJson(res, status, body) {
  const payload = JSON.stringify(body);
  res.writeHead(status, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "private, no-store",
    "X-Content-Type-Options": "nosniff",
    "Content-Length": Buffer.byteLength(payload),
  });
  res.end(payload);
}

export function createNovaServer({ store, verifyIdToken, projectId, routes = null, webhookKey, watchAuthority }) {
  if (watchAuthority && !/^http:\/\/127\.0\.0\.1:\d{1,5}\/internal\/watch$/.test(watchAuthority)) {
    throw new Error('Invalid local watch authority');
  }
  const handlers = routes ?? {
    "/subscriptionGetState": { allowAnonymous: false, run: (caller) => store.getState(caller) },
    "/subscriptionCheckout": { allowAnonymous: false, run: (caller, body) => store.checkout(caller, body) },
    "/subscriptionInvoice": { allowAnonymous: false, run: (caller, body) => store.getInvoice(caller, body) },
    "/subscriptionCancel": { allowAnonymous: false, run: (caller, body) => store.cancelInvoice(caller, body) },
    "/subscriptionHistory": { allowAnonymous: false, run: (caller, body) => store.getHistory(caller, body) },
    "/subscriptionSyncAccess": { allowAnonymous: false, run: (caller, body) => store.syncAccess(caller, body) },
    "/watchGetQuota": { allowAnonymous: true, run: (caller, body) => store.watchGetQuota(caller, body) },
    "/watchStartSession": { allowAnonymous: true, run: (caller, body) => store.watchStartSession(caller, body) },
    "/watchHeartbeat": { allowAnonymous: true, run: (caller, body) => store.watchHeartbeat(caller, body) },
    "/watchCompleteSession": { allowAnonymous: true, run: (caller, body) => store.watchCompleteSession(caller, body) },
  };

  return createServer(async (req, res) => {
    try {
      const url = new URL(req.url || "/", "http://127.0.0.1");
      if (url.pathname === "/health" && req.method === "GET") {
        return sendJson(res, 200, { ok: true, gateway: "axiom", project: projectId });
      }
      if (!routes && url.pathname === '/subscriptionWebhook' && req.method === 'POST') {
        const tx = settlement(await readBody(req), req.headers['x-signature'], webhookKey);
        await store.receiveSettlement(tx);
        return sendJson(res, 200, {ok: true});
      }
      const route = handlers[url.pathname];
      if (!route) return sendJson(res, 404, { code: "not-found", reason: "unknown_endpoint" });
      if (req.method !== "POST") return sendJson(res, 405, { code: "invalid-argument", reason: "method_not_allowed" });

      const caller = await verifyIdToken(req.headers.authorization, { allowAnonymous: route.allowAnonymous });
      if (watchAuthority && url.pathname.startsWith('/watch')) {
        await authorizeWatch(watchAuthority, caller, req.headers.authorization);
      }
      const body = jsonBody(await readBody(req));
      const result = await route.run(caller, body);
      sendJson(res, 200, result);
    } catch (error) {
      if (error instanceof AuthError || error instanceof ApiError) {
        return sendJson(res, error.status, { code: error.code, reason: error.reason });
      }
      console.error("nova_api_error", error?.code ?? error?.name ?? "unknown");
      sendJson(res, 500, { code: "internal", reason: "backend_unavailable" });
    }
  });
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const projectId = process.env.FIREBASE_PROJECT_ID || "rayhan-ba768";
  const port = Number(process.env.PORT || 3085);
  const dbPath = process.env.BILLING_DB_PATH || "/var/lib/nova-billing/billing.sqlite";
  const catalogPath = process.env.CATALOG_PATH || "/etc/nova-billing/catalog.json";
  const axiomOrigin = process.env.AXIOM_ORIGIN || "http://127.0.0.1:3083";
  const keyFile = process.env.AXIOM_API_KEY_FILE || "/etc/nova-billing/axiom.key";
  const apiKey = readFileSync(keyFile, "utf8").trim();

  const axiom = createAxiomClient({ origin: axiomOrigin, apiKey });
  const store = createBillingStore({ dbPath, catalogPath, axiom });
  const verifyIdToken = createFirebaseVerifier({ projectId });
  const webhookKey = readFileSync(`${process.env.CREDENTIALS_DIRECTORY}/webhook.key`, 'utf8').trim();
  if (Buffer.byteLength(webhookKey) < 32 || Buffer.byteLength(webhookKey) > 256) throw new Error('Invalid webhook key');
  const watchAuthority = process.env.NOVA_WATCH_AUTHORITY || 'http://127.0.0.1:3087/internal/watch';
  const server = createNovaServer({store, verifyIdToken, projectId, webhookKey, watchAuthority});

  let stopping = false, timer, running;
  const reconcile = () => {
    running = store.reconcileBatch().catch((err) => console.error('reconcile_loop_error', err?.code ?? err?.name))
      .finally(() => { if (!stopping) timer = setTimeout(reconcile, 10_000).unref(); });
  };
  reconcile();

  const shutdown = () => {
    stopping = true;
    clearTimeout(timer);
    server.close(async () => {
      await running;
      store.close();
      process.exit(0);
    });
  };
  process.on("SIGTERM", shutdown);
  process.on("SIGINT", shutdown);

  server.listen(port, "127.0.0.1", () => {
    console.log(`nova-billing listening on 127.0.0.1:${port} project=${projectId}`);
  });
}
