// Checks Google Play subscriptions from the server, so premium cannot be
// claimed by editing the app. Uses a Google service account (a secret) that
// has been given access in Play Console > Users and permissions.

import { playStateActive } from './account_logic';

export interface PlayConfig {
  packageName: string;
  /** Subscription product ids that unlock premium. */
  productIds: string[];
  /** The service account key file's JSON text. */
  serviceAccountJson: string;
}

export interface PlayDeps {
  fetch: typeof fetch;
  now: () => number;
}

export type PlayResult =
  | {
      ok: true;
      active: boolean;
      expiryMs: number;
      productId: string;
      state: string;
      ackPending: boolean;
    }
  | { ok: false; reason: 'notConfigured' | 'invalid' | 'unavailable' };

const encoder = new TextEncoder();
const scope = 'https://www.googleapis.com/auth/androidpublisher';
const apiBase = 'https://androidpublisher.googleapis.com/androidpublisher/v3';

let cached: { key: string; token: string; expiresMs: number } | undefined;

function base64Url(bytes: ArrayBuffer | Uint8Array | string): string {
  const data =
    typeof bytes === 'string' ? encoder.encode(bytes) : new Uint8Array(bytes);
  let s = '';
  for (const b of data) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function pemToDer(pem: string): ArrayBuffer {
  const body = pem
    .replace(/-----BEGIN [A-Z ]+-----/, '')
    .replace(/-----END [A-Z ]+-----/, '')
    .replace(/\s+/g, '');
  const raw = atob(body);
  return Uint8Array.from(raw, (c) => c.charCodeAt(0)).buffer;
}

export function parseConfig(env: {
  PLAY_PACKAGE_NAME?: string;
  PLAY_PRODUCT_IDS?: string;
  GOOGLE_PLAY_SERVICE_ACCOUNT_JSON?: string;
}): PlayConfig | null {
  const json = env.GOOGLE_PLAY_SERVICE_ACCOUNT_JSON?.trim();
  const packageName = env.PLAY_PACKAGE_NAME?.trim();
  if (!json || !packageName) return null;
  const productIds = (env.PLAY_PRODUCT_IDS ?? 'premium_monthly,premium_yearly,premium_sprint')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  return { packageName, productIds, serviceAccountJson: json };
}

/** An OAuth access token for the Play Developer API (cached while valid). */
export async function accessToken(
  cfg: PlayConfig,
  deps: PlayDeps,
): Promise<string | null> {
  const now = deps.now();
  if (cached && cached.key === cfg.serviceAccountJson && cached.expiresMs > now + 60_000) {
    return cached.token;
  }
  let account: { client_email: string; private_key: string };
  try {
    account = JSON.parse(cfg.serviceAccountJson);
  } catch {
    return null;
  }
  const iat = Math.floor(now / 1000);
  const header = base64Url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = base64Url(
    JSON.stringify({
      iss: account.client_email,
      scope,
      aud: 'https://oauth2.googleapis.com/token',
      iat,
      exp: iat + 3600,
    }),
  );
  let signature: ArrayBuffer;
  try {
    const key = await crypto.subtle.importKey(
      'pkcs8',
      pemToDer(account.private_key),
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['sign'],
    );
    signature = await crypto.subtle.sign(
      'RSASSA-PKCS1-v1_5',
      key,
      encoder.encode(`${header}.${claims}`),
    );
  } catch {
    return null;
  }
  const res = await deps.fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${base64Url(signature)}`,
    }),
  });
  if (!res.ok) return null;
  const body = (await res.json()) as { access_token?: string; expires_in?: number };
  if (!body.access_token) return null;
  cached = {
    key: cfg.serviceAccountJson,
    token: body.access_token,
    expiresMs: now + (body.expires_in ?? 3600) * 1000,
  };
  return cached.token;
}

/** Looks the purchase up with Google Play. */
export async function verifySubscription(
  cfg: PlayConfig,
  purchaseToken: string,
  deps: PlayDeps,
): Promise<PlayResult> {
  let token: string | null;
  try {
    token = await accessToken(cfg, deps);
  } catch {
    return { ok: false, reason: 'unavailable' };
  }
  if (!token) return { ok: false, reason: 'unavailable' };
  let res: Response;
  try {
    res = await deps.fetch(
      `${apiBase}/applications/${encodeURIComponent(cfg.packageName)}` +
        `/purchases/subscriptionsv2/tokens/${encodeURIComponent(purchaseToken)}`,
      { headers: { Authorization: `Bearer ${token}` } },
    );
  } catch {
    return { ok: false, reason: 'unavailable' };
  }
  // 400/404/410: Google does not know this token.
  if (res.status === 400 || res.status === 404 || res.status === 410) {
    return { ok: false, reason: 'invalid' };
  }
  if (!res.ok) return { ok: false, reason: 'unavailable' };
  const body = (await res.json()) as {
    subscriptionState?: string;
    acknowledgementState?: string;
    lineItems?: Array<{ productId?: string; expiryTime?: string }>;
  };
  const item = body.lineItems?.find((l) => cfg.productIds.includes(l.productId ?? ''));
  if (!item || !item.productId || !item.expiryTime) {
    return { ok: false, reason: 'invalid' };
  }
  const expiryMs = Date.parse(item.expiryTime);
  const state = body.subscriptionState ?? '';
  return {
    ok: true,
    active: playStateActive(state, expiryMs, deps.now()),
    expiryMs,
    productId: item.productId,
    state,
    ackPending: body.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING',
  };
}

/** Google refunds a purchase that is not acknowledged within three days. */
export async function acknowledge(
  cfg: PlayConfig,
  productId: string,
  purchaseToken: string,
  deps: PlayDeps,
): Promise<boolean> {
  try {
    const token = await accessToken(cfg, deps);
    if (!token) return false;
    const res = await deps.fetch(
      `${apiBase}/applications/${encodeURIComponent(cfg.packageName)}` +
        `/purchases/subscriptions/${encodeURIComponent(productId)}` +
        `/tokens/${encodeURIComponent(purchaseToken)}:acknowledge`,
      {
        method: 'POST',
        headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
        body: '{}',
      },
    );
    return res.ok;
  } catch {
    return false;
  }
}

export async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', encoder.encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}
