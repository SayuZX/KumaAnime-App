import { createPublicKey, verify as cryptoVerify } from "node:crypto";

const CERTS_URL =
  "https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com";

export class AuthError extends Error {
  constructor(code, reason, status = 401) {
    super(reason);
    this.code = code;
    this.reason = reason;
    this.status = status;
  }
}

function decodeBase64Url(input) {
  if (typeof input !== "string" || !/^[A-Za-z0-9_-]+$/.test(input)) {
    throw new AuthError("unauthenticated", "invalid_token");
  }
  const pad = input.length % 4 === 0 ? "" : "=".repeat(4 - (input.length % 4));
  return Buffer.from(input.replace(/-/g, "+").replace(/_/g, "/") + pad, "base64");
}

export function createFirebaseVerifier({ projectId, fetchImpl = fetch, staticKeys = null }) {
  if (!projectId || !/^[a-z0-9-]+$/.test(projectId)) {
    throw new Error("FIREBASE_PROJECT_ID is required");
  }
  const issuer = `https://securetoken.google.com/${projectId}`;
  let cachedKeys = null;
  let expiresAt = 0;

  async function loadKeys(force = false) {
    if (staticKeys) return staticKeys;
    const now = Date.now();
    if (!force && cachedKeys && now < expiresAt) return cachedKeys;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    try {
      const res = await fetchImpl(CERTS_URL, {
        method: "GET",
        headers: { Accept: "application/json" },
        redirect: "error",
        signal: controller.signal,
      });
      if (!res.ok) throw new Error(`certs_http_${res.status}`);
      const json = await res.json();
      if (!json || typeof json !== "object" || Array.isArray(json)) {
        throw new Error("certs_invalid");
      }
      const maxAgeMatch = /max-age=(\d+)/i.exec(res.headers.get("cache-control") ?? "");
      const ttlMs = maxAgeMatch ? Math.min(Number(maxAgeMatch[1]) * 1000, 6 * 3600_000) : 3600_000;
      const keys = {};
      for (const [kid, pem] of Object.entries(json)) {
        if (typeof pem === "string" && pem.includes("BEGIN CERTIFICATE")) {
          keys[kid] = createPublicKey(pem);
        }
      }
      if (!Object.keys(keys).length) throw new Error("certs_empty");
      cachedKeys = keys;
      expiresAt = now + Math.max(60_000, ttlMs);
      return keys;
    } finally {
      clearTimeout(timer);
    }
  }

  return async function verifyIdToken(authHeader, { allowAnonymous = false } = {}) {
    if (typeof authHeader !== "string" || !authHeader.startsWith("Bearer ")) {
      throw new AuthError("unauthenticated", "sign_in_required");
    }
    const token = authHeader.slice(7).trim();
    const parts = token.split(".");
    if (parts.length !== 3 || token.length > 8192) {
      throw new AuthError("unauthenticated", "invalid_token");
    }
    let header;
    let payload;
    try {
      header = JSON.parse(decodeBase64Url(parts[0]).toString("utf8"));
      payload = JSON.parse(decodeBase64Url(parts[1]).toString("utf8"));
    } catch {
      throw new AuthError("unauthenticated", "invalid_token");
    }
    if (header?.alg !== "RS256" || typeof header.kid !== "string" || !header.kid) {
      throw new AuthError("unauthenticated", "invalid_token");
    }

    let keys;
    try {
      keys = await loadKeys(false);
      if (!keys[header.kid]) keys = await loadKeys(true);
    } catch {
      throw new AuthError("unavailable", "auth_keys_unavailable", 503);
    }
    const pubKey = keys[header.kid];
    if (!pubKey) throw new AuthError("unauthenticated", "invalid_token");

    const sig = decodeBase64Url(parts[2]);
    const signedInput = Buffer.from(`${parts[0]}.${parts[1]}`, "ascii");
    const valid = cryptoVerify("RSA-SHA256", signedInput, pubKey, sig);
    if (!valid) throw new AuthError("unauthenticated", "invalid_token");

    const nowSec = Math.floor(Date.now() / 1000);
    if (
      payload.aud !== projectId ||
      payload.iss !== issuer ||
      typeof payload.sub !== "string" ||
      !payload.sub ||
      payload.sub.length > 128 ||
      typeof payload.exp !== "number" ||
      payload.exp <= nowSec ||
      typeof payload.iat !== "number" ||
      payload.iat > nowSec + 300 ||
      (typeof payload.auth_time === "number" && payload.auth_time > nowSec + 300)
    ) {
      throw new AuthError("unauthenticated", "token_expired");
    }

    const provider = payload.firebase?.sign_in_provider ?? "";
    const anonymous = provider === "anonymous";
    if (anonymous && !allowAnonymous) {
      throw new AuthError("unauthenticated", "sign_in_required");
    }

    return {
      uid: payload.sub,
      email: typeof payload.email === "string" ? payload.email : null,
      emailVerified: payload.email_verified === true,
      anonymous,
      provider,
    };
  };
}
