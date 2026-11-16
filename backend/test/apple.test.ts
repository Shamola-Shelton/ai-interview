import { beforeAll, describe, expect, it } from 'vitest';
import { handle, type Env } from '../src/handler';
import { issueToken } from '../src/token';
import { fakeAccounts, fakeOwners } from './fakes';

const T0 = Date.UTC(2026, 10, 16, 10, 0, 0);
const BUNDLE = 'com.shelnova.aiinterview';
const A = 'install_aaaaaaaaaaaaaaaa';
const B = 'install_bbbbbbbbbbbbbbbb';

let pem = '';
beforeAll(async () => {
  const pair = (await crypto.subtle.generateKey(
    { name: 'ECDSA', namedCurve: 'P-256' },
    true,
    ['sign', 'verify'],
  )) as CryptoKeyPair;
  const der = new Uint8Array(
    (await crypto.subtle.exportKey('pkcs8', pair.privateKey)) as ArrayBuffer,
  );
  let bin = '';
  for (const b of der) bin += String.fromCharCode(b);
  pem = `-----BEGIN PRIVATE KEY-----\n${btoa(bin)}\n-----END PRIVATE KEY-----`;
});

let now = T0;
const clock = () => now;

function env(extra: Partial<Env> = {}): Env {
  return {
    TOKEN_SECRET: 'test-secret',
    QUOTA: {
      idFromName: (n: string) => n,
      get: () => ({ consume: async () => ({ ok: true as const, remaining: 99 }) }),
    },
    ACCOUNT: fakeAccounts(),
    TOKEN_OWNER: fakeOwners(),
    PLAY_PRODUCT_IDS: 'premium_monthly,premium_yearly',
    APPLE_BUNDLE_ID: BUNDLE,
    ...extra,
  };
}

const withApple = (): Partial<Env> => ({
  APPLE_ISSUER_ID: '69a6de70-0000-0000-0000-000000000000',
  APPLE_KEY_ID: 'ABC123DEFG',
  APPLE_PRIVATE_KEY: pem,
});

function b64url(text: string): string {
  return btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

/** A signed-transaction JWS (the signature is not checked by the server). */
const jws = (payload: Record<string, unknown>) =>
  `${b64url('{"alg":"ES256"}')}.${b64url(JSON.stringify(payload))}.c2ln`;

function subscription(opts: {
  status?: number;
  expires: number;
  productId?: string;
  original?: string;
  bundleId?: string;
  revocationDate?: number;
}) {
  const original = opts.original ?? '2000000111111111';
  return {
    environment: 'Production',
    bundleId: opts.bundleId ?? BUNDLE,
    data: [
      {
        subscriptionGroupIdentifier: '21000000',
        lastTransactions: [
          {
            status: opts.status ?? 1,
            originalTransactionId: original,
            signedTransactionInfo: jws({
              productId: opts.productId ?? 'premium_monthly',
              expiresDate: opts.expires,
              originalTransactionId: original,
              bundleId: opts.bundleId ?? BUNDLE,
              ...(opts.revocationDate ? { revocationDate: opts.revocationDate } : {}),
            }),
          },
        ],
      },
    ],
  };
}

type Reply = { status?: number; body?: unknown } | Error;

/** An App Store whose answer depends on the host (production or sandbox). */
function appStore(production: Reply, sandbox: Reply = { status: 404, body: {} }) {
  const calls: Array<{ url: string; auth: string | null }> = [];
  const fn = (async (url: string, init?: RequestInit) => {
    calls.push({ url, auth: new Headers(init?.headers).get('Authorization') });
    const reply = url.includes('sandbox') ? sandbox : production;
    if (reply instanceof Error) throw reply;
    return new Response(JSON.stringify(reply.body ?? {}), { status: reply.status ?? 200 });
  }) as unknown as typeof fetch;
  return { fn, calls };
}

async function call(
  e: Env,
  path: string,
  who: string,
  body: unknown,
  fetchFn: typeof fetch,
) {
  const token = await issueToken(e.TOKEN_SECRET!, who, Math.floor(now / 1000));
  return handle(
    new Request(`https://api.test${path}`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}` },
      body: JSON.stringify(body),
    }),
    e,
    { fetch: fetchFn, now: clock },
  );
}

const verify = (e: Env, who: string, store: ReturnType<typeof appStore>, tx = '2000000111111111') =>
  call(e, '/v1/purchase/verify', who, { store: 'apple', productId: 'premium_monthly', purchaseToken: tx }, store.fn);

describe('App Store purchases', () => {
  it('unlock premium for an active subscription', async () => {
    now = T0;
    const e = env(withApple());
    const store = appStore({ body: subscription({ expires: T0 + 30 * 86400_000 }) });
    const res = await verify(e, A, store);
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({
      premium: true,
      productId: 'premium_monthly',
      premiumUntil: T0 + 30 * 86400_000,
    });
    expect(store.calls[0].url).toContain('api.storekit.itunes.apple.com/inApps/v1/subscriptions/2000000111111111');
  });

  it('sign the request as an ES256 token for this app', async () => {
    now = T0;
    const store = appStore({ body: subscription({ expires: T0 + 86400_000 }) });
    await verify(env(withApple()), A, store);
    const token = store.calls[0].auth!.replace('Bearer ', '');
    const [h, p, s] = token.split('.');
    const header = JSON.parse(atob(h.replace(/-/g, '+').replace(/_/g, '/')));
    const claims = JSON.parse(atob(p.replace(/-/g, '+').replace(/_/g, '/')));
    expect(header).toMatchObject({ alg: 'ES256', kid: 'ABC123DEFG', typ: 'JWT' });
    expect(claims).toMatchObject({
      iss: '69a6de70-0000-0000-0000-000000000000',
      aud: 'appstoreconnect-v1',
      bid: BUNDLE,
    });
    expect(claims.exp - claims.iat).toBeLessThanOrEqual(3600);
    expect(s.length).toBeGreaterThan(80); // 64 raw bytes, base64url
  });

  it('fall back to the sandbox for test purchases', async () => {
    now = T0;
    const store = appStore(
      { status: 404, body: {} },
      { body: subscription({ expires: T0 + 3600_000 }) },
    );
    const res = await verify(env(withApple()), A, store);
    expect(await res.json()).toMatchObject({ premium: true });
    expect(store.calls.map((c) => c.url.includes('sandbox'))).toEqual([false, true]);
  });

  it('reject a transaction Apple does not know', async () => {
    now = T0;
    const store = appStore({ status: 404, body: {} }, { status: 404, body: {} });
    expect((await verify(env(withApple()), A, store)).status).toBe(400);
  });

  it('reject a malformed transaction id without calling Apple', async () => {
    now = T0;
    const store = appStore({ body: subscription({ expires: T0 + 1e9 }) });
    const res = await verify(env(withApple()), A, store, 'x');
    expect(res.status).toBe(400);
    expect(store.calls).toHaveLength(0);
  });

  it('say so when the server has no App Store key', async () => {
    now = T0;
    const store = appStore({ body: subscription({ expires: T0 + 1e9 }) });
    expect((await verify(env(), A, store)).status).toBe(503);
  });

  it('reject another app, or a product that is not ours', async () => {
    now = T0;
    const e = env(withApple());
    const other = appStore({ body: subscription({ expires: T0 + 1e9, bundleId: 'com.someone.else' }) });
    expect((await verify(e, A, other)).status).toBe(400);
    const product = appStore({ body: subscription({ expires: T0 + 1e9, productId: 'coins_100' }) });
    expect((await verify(e, A, product)).status).toBe(400);
  });

  it('do not unlock expired, refunded or lapsed subscriptions', async () => {
    now = T0;
    const e = env(withApple());
    const cases = [
      subscription({ status: 2, expires: T0 - 1000 }),
      subscription({ status: 3, expires: T0 + 86400_000 }),
      subscription({ status: 5, expires: T0 + 86400_000, revocationDate: T0 - 5000 }),
      subscription({ status: 1, expires: T0 - 1000 }),
    ];
    for (const body of cases) {
      const res = await verify(e, A, appStore({ body }));
      expect(await res.json()).toMatchObject({ premium: false });
    }
  });

  it('keep premium during the billing grace period', async () => {
    now = T0;
    const store = appStore({ body: subscription({ status: 4, expires: T0 + 86400_000 }) });
    expect(await (await verify(env(withApple()), A, store)).json()).toMatchObject({ premium: true });
  });

  it('follow the Apple ID to a new install, but serve one install at a time', async () => {
    now = T0;
    const e = env(withApple());
    const store = appStore({ body: subscription({ expires: T0 + 40 * 86400_000 }) });
    await verify(e, A, store);
    await verify(e, B, store);
    expect(await (await call(e, '/v1/entitlement', A, {}, store.fn)).json()).toMatchObject({ premium: false });
    expect(await (await call(e, '/v1/entitlement', B, {}, store.fn)).json()).toMatchObject({ premium: true });
  });

  it('extend on renewal and end on refund, and survive an outage', async () => {
    now = T0;
    const e = env(withApple());
    await verify(e, A, appStore({ body: subscription({ expires: T0 + 30 * 60_000 }) }));

    now = T0 + 20 * 60_000; // close to the end: re-checked, and it renewed
    const renewed = appStore({ body: subscription({ expires: T0 + 30 * 86400_000 }) });
    expect(await (await call(e, '/v1/entitlement', A, {}, renewed.fn)).json()).toMatchObject({
      premium: true,
      premiumUntil: T0 + 30 * 86400_000,
    });

    now = T0 + 29 * 86400_000 + 23.5 * 3600_000;
    const down = appStore(new Error('offline'));
    expect(await (await call(e, '/v1/entitlement', A, {}, down.fn)).json()).toMatchObject({ premium: true });

    const refunded = appStore({
      body: subscription({ status: 5, expires: T0 + 30 * 86400_000, revocationDate: now - 1000 }),
    });
    expect(await (await call(e, '/v1/entitlement', A, {}, refunded.fn)).json()).toMatchObject({
      premium: false,
    });
  });
});
