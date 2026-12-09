import { beforeAll, describe, expect, it } from 'vitest';
import {
  ACTIVE_WINDOW_MS,
  canChat,
  localDay,
  normalise,
  playStateActive,
  status,
  touch,
  type AccountState,
} from '../src/account_logic';
import { handle, type Env } from '../src/handler';
import { issueToken } from '../src/token';
import { fakeAccounts, fakeOwners } from './fakes';

const FREE = 300;
const T0 = Date.UTC(2026, 10, 15, 10, 0, 0);

/** Heartbeats every 15 seconds for [seconds]; returns the final state. */
function practise(state: AccountState, from: number, seconds: number): AccountState {
  let s = state;
  for (let t = 0; t <= seconds; t += 15) s = touch(s, from + t * 1000, FREE);
  return s;
}

describe('practice time rules', () => {
  const fresh = () => normalise(undefined, T0, 0);

  it('charges the time between heartbeats and stops at the free limit', () => {
    let s = practise(fresh(), T0, 150);
    expect(status(s, T0 + 150_000, FREE).freeSecondsLeft).toBe(150);
    expect(canChat(s, T0 + 150_000, FREE)).toBe(true);
    s = practise(s, T0 + 165_000, 300);
    expect(status(s, T0 + 465_000, FREE).freeSecondsLeft).toBe(0);
    expect(canChat(s, T0 + 465_000, FREE)).toBe(false);
  });

  it('does not charge a long gap (the app was closed or in the background)', () => {
    let s = touch(fresh(), T0, FREE);
    s = touch(s, T0 + 10 * 60_000, FREE);
    expect(status(s, T0 + 10 * 60_000, FREE).freeSecondsLeft).toBe(FREE);
  });

  it('cannot be dodged by opening a new session instead of sending heartbeats', () => {
    let s = touch(fresh(), T0, FREE);
    s = touch(s, T0 + 40_000, FREE);
    s = touch(s, T0 + 80_000, FREE);
    expect(status(s, T0 + 80_000, FREE).freeSecondsLeft).toBe(FREE - 80);
  });

  it('answers only while a recent heartbeat exists', () => {
    const s = touch(fresh(), T0, FREE);
    expect(canChat(s, T0 + ACTIVE_WINDOW_MS, FREE)).toBe(true);
    expect(canChat(s, T0 + ACTIVE_WINDOW_MS + 1, FREE)).toBe(false);
    expect(canChat(fresh(), T0, FREE)).toBe(false);
  });

  it('starts a new day at local midnight', () => {
    // 23:50 in UTC+3 is 20:50 UTC.
    const evening = Date.UTC(2026, 10, 15, 20, 50, 0);
    let s = normalise(undefined, evening, 180);
    expect(localDay(evening, 180)).toBe('2026-11-15');
    s = practise(s, evening, 120);
    expect(status(s, evening + 120_000, FREE).freeSecondsLeft).toBe(FREE - 120);
    const next = normalise(s, evening + 30 * 60_000, 180); // 00:20 local
    expect(next.day).toBe('2026-11-16');
    expect(status(next, evening + 30 * 60_000, FREE).freeSecondsLeft).toBe(FREE);
  });

  it('ignores time zone changes made to get an extra day', () => {
    const s = touch(normalise(undefined, T0, 0), T0, FREE);
    const hopped = normalise(s, T0 + 60_000, 600);
    expect(hopped.tzOffsetMin).toBe(0);
    const later = normalise(s, T0 + 8 * 24 * 3600_000, 600);
    expect(later.tzOffsetMin).toBe(600);
  });

  it('never charges premium and always answers', () => {
    let s = fresh();
    s.premium = { until: T0 + 30 * 86400_000, token: 't', productId: 'premium_monthly', checkedAtMs: T0 };
    s = practise(s, T0, 900);
    expect(status(s, T0 + 900_000, FREE)).toMatchObject({ premium: true, freeSecondsLeft: FREE });
    expect(canChat(s, T0 + 5000 * 1000, FREE)).toBe(true);
  });

  it('maps Google Play states to paid access', () => {
    const later = T0 + 1000;
    expect(playStateActive('SUBSCRIPTION_STATE_ACTIVE', T0, T0)).toBe(true);
    expect(playStateActive('SUBSCRIPTION_STATE_IN_GRACE_PERIOD', T0, T0)).toBe(true);
    expect(playStateActive('SUBSCRIPTION_STATE_CANCELED', later, T0)).toBe(true);
    expect(playStateActive('SUBSCRIPTION_STATE_CANCELED', T0 - 1, T0)).toBe(false);
    expect(playStateActive('SUBSCRIPTION_STATE_EXPIRED', later, T0)).toBe(false);
    expect(playStateActive('SUBSCRIPTION_STATE_ON_HOLD', later, T0)).toBe(false);
  });
});

// --- Endpoints -----------------------------------------------------------

let pem = '';
beforeAll(async () => {
  const pair = (await crypto.subtle.generateKey(
    {
      name: 'RSASSA-PKCS1-v1_5',
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: 'SHA-256',
    },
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

const A = 'install_aaaaaaaaaaaaaaaa';
const B = 'install_bbbbbbbbbbbbbbbb';

function env(extra: Partial<Env> = {}): Env {
  return {
    TOKEN_SECRET: 'test-secret',
    GROQ_API_KEY: 'q-key',
    PROVIDER_ORDER: 'groq',
    QUOTA: {
      idFromName: (n: string) => n,
      get: () => ({ consume: async () => ({ ok: true as const, remaining: 99 }) }),
    },
    ACCOUNT: fakeAccounts(),
    TOKEN_OWNER: fakeOwners(),
    PLAY_PACKAGE_NAME: 'com.shelnova.aiinterview',
    PLAY_PRODUCT_IDS: 'premium_monthly,premium_yearly',
    ...extra,
  };
}

const withPlay = () => ({
  GOOGLE_PLAY_SERVICE_ACCOUNT_JSON: JSON.stringify({
    client_email: 'billing@example.iam.gserviceaccount.com',
    private_key: pem,
  }),
});

let now = T0;
const clock = () => now;

async function call(
  e: Env,
  path: string,
  who: string,
  body: unknown = {},
  fetchFn: typeof fetch = fetch,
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

const groqOk = () =>
  new Response(
    'data: {"choices":[{"delta":{"content":"Hi."},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
  );

const chatBody = { system: 'S', user: 'U', maxOutputTokens: 100, reasoningEffort: 'low' };

/** A Google that knows [subscription] and records acknowledgements. */
function google(subscription: Record<string, unknown> | null) {
  const acknowledged: string[] = [];
  const fn = (async (url: string) => {
    if (url.includes('oauth2.googleapis.com')) {
      return new Response(JSON.stringify({ access_token: 'at', expires_in: 3600 }));
    }
    if (url.includes(':acknowledge')) {
      acknowledged.push(url);
      return new Response('{}');
    }
    if (url.includes('subscriptionsv2/tokens/')) {
      return subscription
        ? new Response(JSON.stringify(subscription))
        : new Response('{}', { status: 404 });
    }
    return groqOk();
  }) as unknown as typeof fetch;
  return { fn, acknowledged };
}

const active = (expiry: number, state = 'SUBSCRIPTION_STATE_ACTIVE', ack = 'ACKNOWLEDGEMENT_STATE_ACKNOWLEDGED') => ({
  subscriptionState: state,
  acknowledgementState: ack,
  lineItems: [{ productId: 'premium_monthly', expiryTime: new Date(expiry).toISOString() }],
});

describe('session endpoints', () => {
  it('require an install token', async () => {
    now = T0;
    const res = await handle(
      new Request('https://api.test/v1/session/start', { method: 'POST', body: '{}' }),
      env(),
      { fetch, now: clock },
    );
    expect(res.status).toBe(401);
  });

  it('count free time from heartbeats', async () => {
    now = T0;
    const e = env();
    const first = await (await call(e, '/v1/session/start', A)).json();
    expect(first).toMatchObject({ premium: false, freeSeconds: 300, freeSecondsLeft: 300 });
    now = T0 + 15_000;
    const second = await (await call(e, '/v1/session/beat', A)).json();
    expect(second).toMatchObject({ freeSecondsLeft: 285 });
    const peek = await (await call(e, '/v1/entitlement', A)).json();
    expect(peek).toMatchObject({ freeSecondsLeft: 285 });
    // Another install has its own allowance.
    expect(await (await call(e, '/v1/session/start', B)).json()).toMatchObject({ freeSecondsLeft: 300 });
  });
});

describe('AI answers and the free limit', () => {
  it('are not enforced until ENFORCE_USAGE is "true"', async () => {
    now = T0;
    const res = await call(env(), '/v1/chat', A, chatBody, (async () => groqOk()) as unknown as typeof fetch);
    expect(res.status).toBe(200);
  });

  it('need an open practice session when enforced', async () => {
    now = T0;
    const e = env({ ENFORCE_USAGE: 'true' });
    const fetchFn = (async () => groqOk()) as unknown as typeof fetch;
    const blocked = await call(e, '/v1/chat', A, chatBody, fetchFn);
    expect(blocked.status).toBe(402);
    expect(((await blocked.json()) as any).error.kind).toBe('paywall');

    await call(e, '/v1/session/start', A);
    expect((await call(e, '/v1/chat', A, chatBody, fetchFn)).status).toBe(200);
  });

  it('stop once the free 5 minutes are used', async () => {
    now = T0;
    const e = env({ ENFORCE_USAGE: 'true' });
    const fetchFn = (async () => groqOk()) as unknown as typeof fetch;
    await call(e, '/v1/session/start', A);
    for (let t = 15; t <= 300; t += 15) {
      now = T0 + t * 1000;
      await call(e, '/v1/session/beat', A);
    }
    const res = await call(e, '/v1/chat', A, chatBody, fetchFn);
    expect(res.status).toBe(402);
    // Tomorrow it works again.
    now = T0 + 24 * 3600_000;
    await call(e, '/v1/session/start', A);
    expect((await call(e, '/v1/chat', A, chatBody, fetchFn)).status).toBe(200);
  });
});

describe('purchases', () => {
  const verify = (e: Env, who: string, g: ReturnType<typeof google>, token = 'purchase-token-123456') =>
    call(e, '/v1/purchase/verify', who, { productId: 'premium_monthly', purchaseToken: token }, g.fn);

  it('say so when the server has no Google credentials', async () => {
    now = T0;
    const res = await verify(env(), A, google(null));
    expect(res.status).toBe(503);
  });

  it('unlock premium for a verified subscription and acknowledge it', async () => {
    now = T0;
    const e = env({ ...withPlay(), ENFORCE_USAGE: 'true' });
    const g = google(active(T0 + 30 * 86400_000, 'SUBSCRIPTION_STATE_ACTIVE', 'ACKNOWLEDGEMENT_STATE_PENDING'));
    const res = await verify(e, A, g);
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ premium: true, productId: 'premium_monthly' });
    expect(g.acknowledged).toHaveLength(1);
    // Premium is answered without any practice session or free time.
    const chat = await call(e, '/v1/chat', A, chatBody, g.fn);
    expect(chat.status).toBe(200);
  });

  it('reject a token Google does not know, and a different product', async () => {
    now = T0;
    const e = env(withPlay());
    expect((await verify(e, A, google(null))).status).toBe(400);
    const other = {
      subscriptionState: 'SUBSCRIPTION_STATE_ACTIVE',
      lineItems: [{ productId: 'something_else', expiryTime: new Date(T0 + 1e9).toISOString() }],
    };
    expect((await verify(e, A, google(other))).status).toBe(400);
  });

  it('do not unlock premium for an expired or on-hold subscription', async () => {
    now = T0;
    const e = env(withPlay());
    const res = await verify(e, A, google(active(T0 - 1000, 'SUBSCRIPTION_STATE_EXPIRED')));
    expect(await res.json()).toMatchObject({ premium: false });
  });

  it('follow the Google account to a new install, but serve one install at a time', async () => {
    now = T0;
    const e = env(withPlay());
    const g = google(active(T0 + 40 * 86400_000));
    await verify(e, A, g);
    await verify(e, B, g); // restored on a second install
    // The first install loses premium the next time it is checked.
    const a = await (await call(e, '/v1/entitlement', A, {}, g.fn)).json();
    expect(a).toMatchObject({ premium: false });
    const b = await (await call(e, '/v1/entitlement', B, {}, g.fn)).json();
    expect(b).toMatchObject({ premium: true });
  });

  it('extend on renewal and end on cancellation or refund', async () => {
    now = T0;
    const e = env(withPlay());
    await verify(e, A, google(active(T0 + 30 * 60_000)));
    // Close to the end: re-checked with Google, which now says it renewed.
    now = T0 + 20 * 60_000;
    const renewed = google(active(T0 + 30 * 86400_000));
    expect(await (await call(e, '/v1/entitlement', A, {}, renewed.fn)).json()).toMatchObject({
      premium: true,
      premiumUntil: T0 + 30 * 86400_000,
    });
    // Later Google reports it expired (refund or lapsed payment).
    now = T0 + 29 * 86400_000 + 23.5 * 3600_000;
    const lapsed = google(active(T0 + 29 * 86400_000, 'SUBSCRIPTION_STATE_EXPIRED'));
    expect(await (await call(e, '/v1/entitlement', A, {}, lapsed.fn)).json()).toMatchObject({
      premium: false,
    });
  });

  it('keep premium through a Google outage', async () => {
    now = T0;
    const e = env(withPlay());
    await verify(e, A, google(active(T0 + 30 * 60_000)));
    now = T0 + 25 * 60_000;
    const down = (async (url: string) =>
      url.includes('oauth2') ? new Response('{}', { status: 500 }) : new Response('', { status: 500 })) as unknown as typeof fetch;
    expect(await (await call(e, '/v1/entitlement', A, {}, down)).json()).toMatchObject({ premium: true });
  });
});

describe('legal pages', () => {
  it('are public', async () => {
    for (const path of ['/legal/terms', '/legal/privacy']) {
      const res = await handle(new Request(`https://api.test${path}`), env({ SUPPORT_EMAIL: 'help@example.com' }), {
        fetch,
        now: clock,
      });
      expect(res.status).toBe(200);
      expect(res.headers.get('Content-Type')).toContain('text/html');
      expect(await res.text()).toContain('help@example.com');
    }
  });

  it('describe the subscription honestly', async () => {
    const res = await handle(new Request('https://api.test/legal/terms'), env(), { fetch, now: clock });
    const text = await res.text();
    expect(text).toContain('5 minutes');
    expect(text).toContain('cancel');
    expect(text).toContain('Google Play');
  });
});

describe('access codes', () => {
  const codes = JSON.stringify({
    'uni-spring': { days: 90, seats: 2, org: 'uni-x' },
    OLD: { days: 30, seats: 5, expires: '2026-01-31' },
  });
  const redeem = (e: Env, who: string, code: string) => call(e, '/v1/redeem', who, { code });

  it('unlock premium for the code days, matching case and spaces loosely', async () => {
    now = T0;
    const e = env({ ACCESS_CODES: codes, ENFORCE_USAGE: 'true' });
    const res = await redeem(e, A, ' Uni-Spring ');
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ premium: true });
    expect((await call(e, '/v1/chat', A, chatBody, google(null).fn)).status).toBe(200);
    // Still premium before the end, not after it.
    now = T0 + 89 * 86400_000;
    expect(await (await call(e, '/v1/entitlement', A)).json()).toMatchObject({ premium: true });
    now = T0 + 91 * 86400_000;
    expect(await (await call(e, '/v1/entitlement', A)).json()).toMatchObject({ premium: false });
  });

  it('refuse unknown and expired codes', async () => {
    now = T0;
    const e = env({ ACCESS_CODES: codes });
    expect((await redeem(e, A, 'nope')).status).toBe(400);
    expect((await redeem(e, A, 'old')).status).toBe(400);
    expect((await redeem(env(), A, 'uni-spring')).status).toBe(400);
  });

  it('give each code only its number of seats, keeping a redeemer\'s seat', async () => {
    now = T0;
    const e = env({ ACCESS_CODES: codes });
    expect((await redeem(e, A, 'uni-spring')).status).toBe(200);
    expect((await redeem(e, A, 'uni-spring')).status).toBe(200);
    expect((await redeem(e, B, 'uni-spring')).status).toBe(200);
    expect((await redeem(e, 'install-c-123456', 'uni-spring')).status).toBe(409);
  });
});
