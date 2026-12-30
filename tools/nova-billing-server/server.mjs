import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { createAxiomClient } from "./axiomClient.mjs";
import { AuthError, createFirebaseVerifier } from "./firebaseAuth.mjs";
import { ApiError, createBillingStore } from "./store.mjs";

const MAX_BODY_BYTES = 16 * 1024;

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on("data", (chunk) => {
      size += chunk.byteLength;
      if (size > MAX_BODY_BYTES) {
        reject(new ApiError("invalid-argument", "payload_too_large", 413));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on("end", () => {
      if (!chunks.length) return resolve({});
      try {
        const parsed = JSON.parse(Buffer.concat(chunks).toString("utf8"));
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
          return reject(new ApiError("invalid-argument", "invalid_json", 400));
        }
        resolve(parsed);
      } catch {
        reject(new ApiError("invalid-argument", "invalid_json", 400));
      }
    });
    req.on("error", () => reject(new ApiError("unavailable", "stream_error", 400)));
  });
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

export function createNovaServer({ store, verifyIdToken, projectId, routes = null }) {
  const handlers = routes ?? {
    "/subscriptionGetState": { allowAnonymous: false, run: (caller) => store.getState(caller) },
    "/subscriptionCheckout": { allowAnonymous: false, run: (caller, body) => store.checkout(caller, body) },
    "/subscriptionInvoice": { allowAnonymous: false, run: (caller, body) => store.getInvoice(caller, body) },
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
      const route = handlers[url.pathname];
      if (!route) return sendJson(res, 404, { code: "not-found", reason: "unknown_endpoint" });
      if (req.method !== "POST") return sendJson(res, 405, { code: "invalid-argument", reason: "method_not_allowed" });

      const caller = await verifyIdToken(req.headers.authorization, { allowAnonymous: route.allowAnonymous });
      const body = await readJsonBody(req);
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
  const server = createNovaServer({ store, verifyIdToken, projectId });

  const reconciler = setInterval(() => {
    store.reconcileBatch().catch((err) => console.error("reconcile_loop_error", err?.message));
  }, 60_000);
  reconciler.unref();

  const shutdown = () => {
    clearInterval(reconciler);
    server.close(() => {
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
