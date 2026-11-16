// Checks App Store subscriptions from the server, so premium cannot be
// claimed on an iPhone by editing the app. Uses the App Store Server API with
// an In-App Purchase key made in App Store Connect (kept as Worker secrets).

export interface AppleConfig {
  bundleId: string;
  issuerId: string;
  keyId: string;
  /** The .p8 key file's text. */
  privateKey: string;
  /** Subscription product ids that unlock premium. */
  productIds: string[];
}

export interface AppleDeps {
  fetch: typeof fetch;
  now: () => number;
}

export type AppleResult =
  | {
      ok: true;
      active: boolean;
      expiryMs: number;
      productId: string;
      /** The id that stays the same across renewals. */
      originalTransactionId: string;
      state: number;
    }
  | { ok: false; reason: 'notConfigured' | 'invalid' | 'unavailable' };

const encoder = new TextEncoder();
const production = 'https://api.storekit.itunes.apple.com';
const sandbox = 'https://api.storekit-sandbox.itunes.apple.com';

/** App Store subscription status values. */
const STATUS_ACTIVE = 1;
const STATUS_GRACE_PERIOD = 4;

export const transactionIdPattern = /^[A-Za-z0-9_-]{5,64}$/;

export function parseAppleConfig(env: {
  APPLE_BUNDLE_ID?: string;
  APPLE_ISSUER_ID?: string;
  APPLE_KEY_ID?: string;
  APPLE_PRIVATE_KEY?: string;
  PLAY_PRODUCT_IDS?: string;
}): AppleConfig | null {
  const bundleId = env.APPLE_BUNDLE_ID?.trim();
  const issuerId = env.APPLE_ISSUER_ID?.trim();
  const keyId = env.APPLE_KEY_ID?.trim();
  const privateKey = env.APPLE_PRIVATE_KEY?.trim();
  if (!bundleId || !issuerId || !keyId || !privateKey) return null;
  const productIds = (env.PLAY_PRODUCT_IDS ?? 'premium_monthly,premium_yearly')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  return { bundleId, issuerId, keyId, privateKey, productIds };
}

function base64Url(bytes: ArrayBuffer | Uint8Array | string): string {
  const data =
    typeof bytes === 'string' ? encoder.encode(bytes) : new Uint8Array(bytes);
  let s = '';
  for (const b of data) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function fromBase64Url(text: string): string {
  const s = text.replace(/-/g, '+').replace(/_/g, '/');
  const padded = s + '='.repeat((4 - (s.length % 4)) % 4);
  return new TextDecoder().decode(Uint8Array.from(atob(padded), (c) => c.charCodeAt(0)));
}

function pemToDer(pem: string): ArrayBuffer {
  const body = pem
    .replace(/-----BEGIN [A-Z ]+-----/, '')
    .replace(/-----END [A-Z ]+-----/, '')
    .replace(/\s+/g, '');
  return Uint8Array.from(atob(body), (c) => c.charCodeAt(0)).buffer;
}

let cachedJwt: { key: string; token: string; expiresMs: number } | undefined;

/** The ES256 token the App Store Server API asks for. Cached for 15 minutes. */
export async function apiToken(cfg: AppleConfig, deps: AppleDeps): Promise<string | null> {
  const now = deps.now();
  const cacheKey = `${cfg.keyId}:${cfg.issuerId}:${cfg.bundleId}`;
  if (cachedJwt && cachedJwt.key === cacheKey && cachedJwt.expiresMs > now + 60_000) {
    return cachedJwt.token;
  }
  try {
    const key = await crypto.subtle.importKey(
      'pkcs8',
      pemToDer(cfg.privateKey),
      { name: 'ECDSA', namedCurve: 'P-256' },
      false,
      ['sign'],
    );
    const iat = Math.floor(now / 1000);
    const header = base64Url(JSON.stringify({ alg: 'ES256', kid: cfg.keyId, typ: 'JWT' }));
    const claims = base64Url(
      JSON.stringify({
        iss: cfg.issuerId,
        iat,
        exp: iat + 20 * 60,
        aud: 'appstoreconnect-v1',
        bid: cfg.bundleId,
      }),
    );
    // WebCrypto returns the raw r||s form that a JWT's ES256 needs.
    const signature = await crypto.subtle.sign(
      { name: 'ECDSA', hash: 'SHA-256' },
      key,
      encoder.encode(`${header}.${claims}`),
    );
    const token = `${header}.${claims}.${base64Url(signature)}`;
    cachedJwt = { key: cacheKey, token, expiresMs: now + 15 * 60 * 1000 };
    return token;
  } catch {
    return null;
  }
}

/** The JSON inside a signed transaction (a JWS), without checking its
 * signature: the data is only used when it came straight from Apple's API
 * over TLS. */
function jwsPayload(jws: string): Record<string, any> | null {
  const parts = jws.split('.');
  if (parts.length !== 3) return null;
  try {
    return JSON.parse(fromBase64Url(parts[1]));
  } catch {
    return null;
  }
}

/** Asks Apple about the subscription a transaction belongs to. */
export async function verifyAppleTransaction(
  cfg: AppleConfig,
  transactionId: string,
  deps: AppleDeps,
): Promise<AppleResult> {
  const token = await apiToken(cfg, deps);
  if (!token) return { ok: false, reason: 'unavailable' };
  let res: Response | undefined;
  for (const host of [production, sandbox]) {
    try {
      res = await deps.fetch(
        `${host}/inApps/v1/subscriptions/${encodeURIComponent(transactionId)}`,
        { headers: { Authorization: `Bearer ${token}` } },
      );
    } catch {
      return { ok: false, reason: 'unavailable' };
    }
    // Not found in production: it may be a sandbox (test) purchase.
    if (res.status !== 404) break;
  }
  if (!res) return { ok: false, reason: 'unavailable' };
  if (res.status === 404 || res.status === 400) return { ok: false, reason: 'invalid' };
  if (!res.ok) return { ok: false, reason: 'unavailable' };

  const body = (await res.json()) as {
    bundleId?: string;
    data?: Array<{
      lastTransactions?: Array<{
        status?: number;
        originalTransactionId?: string;
        signedTransactionInfo?: string;
      }>;
    }>;
  };
  if (body.bundleId && body.bundleId !== cfg.bundleId) {
    return { ok: false, reason: 'invalid' };
  }
  for (const group of body.data ?? []) {
    for (const last of group.lastTransactions ?? []) {
      const info = last.signedTransactionInfo ? jwsPayload(last.signedTransactionInfo) : null;
      if (!info || !cfg.productIds.includes(String(info.productId))) continue;
      if (info.bundleId && info.bundleId !== cfg.bundleId) continue;
      const expiryMs = Number(info.expiresDate);
      if (!Number.isFinite(expiryMs)) continue;
      const state = last.status ?? 0;
      const active =
        (state === STATUS_ACTIVE || state === STATUS_GRACE_PERIOD) &&
        expiryMs > deps.now() &&
        !info.revocationDate;
      return {
        ok: true,
        active,
        expiryMs,
        productId: String(info.productId),
        originalTransactionId: String(info.originalTransactionId ?? last.originalTransactionId ?? transactionId),
        state,
      };
    }
  }
  return { ok: false, reason: 'invalid' };
}
