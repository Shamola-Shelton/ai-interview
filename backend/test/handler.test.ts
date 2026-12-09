import { describe, expect, it } from 'vitest';
import { handle, type Env, type QuotaStub } from '../src/handler';
import { buildBody } from '../src/providers';
import { applyQuota, type QuotaState } from '../src/quota_logic';
import { issueToken, verifyToken } from '../src/token';
import { fakeAccounts, fakeOwners } from './fakes';

const NOW = Date.UTC(2026, 10, 13, 12, 0, 0);
const installId = 'install_0123456789abcdef';

function fakeQuota() {
  const states = new Map<string, QuotaState>();
  return {
    idFromName: (name: string) => name,
    get: (name: string): QuotaStub => ({
      consume: async (daily, minute, nowMs) => {
        const { state, result } = applyQuota(states.get(name), daily, minute, nowMs);
        if (result.ok) states.set(name, state);
        return result;
      },
    }),
  };
}

function env(extra: Partial<Env> = {}): Env {
  return {
    TOKEN_SECRET: 'test-secret',
    GEMINI_API_KEY: 'g-key',
    GROQ_API_KEY: 'q-key',
    QUOTA: fakeQuota(),
    ACCOUNT: fakeAccounts(),
    TOKEN_OWNER: fakeOwners(),
    ...extra,
  };
}

function sse(...events: unknown[]): Response {
  const body = events.map((e) => `data: ${typeof e === 'string' ? e : JSON.stringify(e)}\n\n`).join('');
  return new Response(body, { status: 200, headers: { 'Content-Type': 'text/event-stream' } });
}

const delta = (content: string, finish: string | null = null) => ({
  choices: [{ delta: { content }, finish_reason: finish }],
});

type Call = { url: string; body: any };

function fakeFetch(responses: Array<Response | Error>) {
  const calls: Call[] = [];
  const fn = (async (url: string, init: RequestInit) => {
    calls.push({ url, body: JSON.parse(String(init.body)) });
    const next = responses.shift();
    if (!next) throw new Error('no more responses');
    if (next instanceof Error) throw next;
    return next;
  }) as unknown as typeof fetch;
  return { fn, calls };
}

async function chatRequest(e: Env, fetchFn: typeof fetch, body: Record<string, unknown> = {}) {
  const token = await issueToken(e.TOKEN_SECRET!, installId, Math.floor(NOW / 1000));
  return handle(
    new Request('https://api.test/v1/chat', {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}` },
      body: JSON.stringify({
        system: 'CV text',
        user: 'Tell me about yourself',
        maxOutputTokens: 260,
        reasoningEffort: 'low',
        ...body,
      }),
    }),
    e,
    { fetch: fetchFn, now: () => NOW },
  );
}

describe('tokens', () => {
  it('round-trips and rejects tampering and age', async () => {
    const t = await issueToken('s', installId, 1000);
    expect(await verifyToken('s', t, 1000)).toBe(installId);
    expect(await verifyToken('other', t, 1000)).toBeNull();
    expect(await verifyToken('s', t.replace(installId, 'install_ffffffffffffffff'), 1000)).toBeNull();
    expect(await verifyToken('s', t, 1000 + 91 * 86400)).toBeNull();
    expect(await verifyToken('s', 'garbage', 1000)).toBeNull();
  });
});

describe('app-config', () => {
  const get = (e: Env) =>
    handle(new Request('https://api.test/v1/app-config'), e, { fetch, now: () => NOW });

  it('reports no minimum build by default', async () => {
    expect(await (await get(env())).json()).toEqual({ minBuildAndroid: 0, minBuildIos: 0 });
  });

  it('reports the configured minimum builds, ignoring junk', async () => {
    const e = env({ MIN_BUILD_ANDROID: '7', MIN_BUILD_IOS: 'abc' });
    expect(await (await get(e)).json()).toEqual({ minBuildAndroid: 7, minBuildIos: 0 });
  });
});

describe('register', () => {
  it('issues a token and limits installs per IP', async () => {
    const e = env({ IP_DAILY_REGISTRATIONS: '2' });
    const reg = () =>
      handle(
        new Request('https://api.test/v1/register', {
          method: 'POST',
          headers: { 'CF-Connecting-IP': '1.2.3.4' },
          body: JSON.stringify({ installId }),
        }),
        e,
        { fetch, now: () => NOW },
      );
    const first = await reg();
    expect(first.status).toBe(200);
    const { token } = (await first.json()) as { token: string };
    expect(await verifyToken('test-secret', token, NOW / 1000)).toBe(installId);
    expect((await reg()).status).toBe(200);
    const third = await reg();
    expect(third.status).toBe(429);
    expect(Number(third.headers.get('Retry-After'))).toBeGreaterThan(0);
  });

  it('rejects bad install ids', async () => {
    const res = await handle(
      new Request('https://api.test/v1/register', {
        method: 'POST',
        body: JSON.stringify({ installId: 'short' }),
      }),
      env(),
      { fetch, now: () => NOW },
    );
    expect(res.status).toBe(400);
  });
});

describe('chat', () => {
  it('requires a valid token', async () => {
    const res = await handle(
      new Request('https://api.test/v1/chat', { method: 'POST', body: '{}' }),
      env(),
      { fetch, now: () => NOW },
    );
    expect(res.status).toBe(401);
  });

  it('streams the primary model in OpenAI chunk format', async () => {
    const f = fakeFetch([sse(delta('Hello '), delta('there.'), delta('', 'stop'), '[DONE]')]);
    const res = await chatRequest(env(), f.fn);
    expect(res.status).toBe(200);
    expect(res.headers.get('X-Model')).toBe('gemini-3.5-flash-lite');
    expect(res.headers.get('X-Fallback')).toBe('0');
    const text = await res.text();
    expect(text).toContain('"content":"Hello "');
    expect(text).toContain('"finish_reason":"stop"');
    expect(text.trim().endsWith('data: [DONE]')).toBe(true);
    expect(f.calls[0].url).toContain('generativelanguage.googleapis.com');
    expect(f.calls[0].body.messages[0]).toEqual({ role: 'system', content: 'CV text' });
  });

  it('falls back from Gemini to Groq, then to the next Groq model', async () => {
    const f = fakeFetch([
      new Response('{"error":{"message":"quota"}}', { status: 429 }),
      new Response('oops', { status: 503 }),
      sse(delta('From Groq.'), delta('', 'stop')),
    ]);
    const res = await chatRequest(env(), f.fn);
    expect(res.headers.get('X-Model')).toBe('openai/gpt-oss-20b');
    expect(res.headers.get('X-Fallback')).toBe('1');
    expect(await res.text()).toContain('From Groq.');
    expect(f.calls.map((c) => c.body.model)).toEqual([
      'gemini-3.5-flash-lite',
      'openai/gpt-oss-120b',
      'openai/gpt-oss-20b',
    ]);
    expect(f.calls[1].url).toContain('api.groq.com');
    expect(f.calls[2].body.include_reasoning).toBe(false);
  });

  it('uses Groq alone when no Gemini key is set', async () => {
    const f = fakeFetch([sse(delta('Hi.'), delta('', 'stop'))]);
    const res = await chatRequest(env({ GEMINI_API_KEY: '' }), f.fn);
    expect(res.headers.get('X-Model')).toBe('openai/gpt-oss-120b');
    expect(res.headers.get('X-Fallback')).toBe('0');
  });

  it('does not fall back on a bad request', async () => {
    const f = fakeFetch([new Response('{"error":{"message":"bad field"}}', { status: 400 })]);
    const res = await chatRequest(env(), f.fn);
    expect(res.status).toBe(400);
    expect(f.calls).toHaveLength(1);
  });

  it('retries once with more headroom when reasoning used the budget', async () => {
    const f = fakeFetch([
      sse(delta('', 'length')),
      sse(delta('Real answer.'), delta('', 'stop')),
    ]);
    const res = await chatRequest(env(), f.fn);
    const text = await res.text();
    expect(text).toContain('Real answer.');
    expect(text).not.toContain('"finish_reason":"length"');
    expect(f.calls[1].body.max_completion_tokens).toBeGreaterThan(
      f.calls[0].body.max_completion_tokens,
    );
  });

  it('passes a real length cut through to the app', async () => {
    const f = fakeFetch([sse(delta('Half an ans'), delta('', 'length'))]);
    const text = await (await chatRequest(env(), f.fn)).text();
    expect(text).toContain('"finish_reason":"length"');
  });

  it('enforces the daily per-device limit', async () => {
    const e = env({ DEVICE_DAILY_LIMIT: '1' });
    const ok = await chatRequest(e, fakeFetch([sse(delta('a', 'stop'))]).fn);
    await ok.text();
    const blocked = await chatRequest(e, fakeFetch([]).fn);
    expect(blocked.status).toBe(429);
    expect(((await blocked.json()) as any).error.kind).toBe('quota');
  });

  it('coaching asks for the quality tier: the stronger model first', async () => {
    const f = fakeFetch([sse(delta('Score: 7/10'), delta('', 'stop'))]);
    const res = await chatRequest(env(), f.fn, { tier: 'quality' });
    expect(res.headers.get('X-Model')).toBe('gemini-3.5-flash');
    expect(res.headers.get('X-Fallback')).toBe('0');
  });

  it('a retired quality model falls through to the usual chain', async () => {
    const f = fakeFetch([
      new Response('{"error":{"message":"not found"}}', { status: 404 }),
      sse(delta('Score: 7/10'), delta('', 'stop')),
    ]);
    const res = await chatRequest(env(), f.fn, { tier: 'quality' });
    expect(res.headers.get('X-Model')).toBe('gemini-3.5-flash-lite');
    expect(f.calls.map((c) => c.body.model)).toEqual([
      'gemini-3.5-flash',
      'gemini-3.5-flash-lite',
    ]);
  });

  it('quality models are configurable, and need a Gemini key', async () => {
    const f = fakeFetch([sse(delta('x'), delta('', 'stop'))]);
    const res = await chatRequest(env({ GEMINI_QUALITY_MODELS: 'gemini-9-pro' }), f.fn, {
      tier: 'quality',
    });
    expect(res.headers.get('X-Model')).toBe('gemini-9-pro');
    const g = fakeFetch([sse(delta('x'), delta('', 'stop'))]);
    const groq = await chatRequest(env({ GEMINI_API_KEY: '' }), g.fn, { tier: 'quality' });
    expect(groq.headers.get('X-Model')).toBe('openai/gpt-oss-120b');
  });

  it('an unknown tier is treated as fast', async () => {
    const f = fakeFetch([sse(delta('x'), delta('', 'stop'))]);
    const res = await chatRequest(env(), f.fn, { tier: 'premium-plus' });
    expect(res.headers.get('X-Model')).toBe('gemini-3.5-flash-lite');
  });

  it('records each request for monitoring, labels and sizes only', async () => {
    const points: any[] = [];
    const e = env({ METRICS: { writeDataPoint: (p) => points.push(p) } });
    const ok = await chatRequest(e, fakeFetch([sse(delta('Hello '), delta('there.'), delta('', 'stop'))]).fn);
    await ok.text();
    expect(points).toHaveLength(1);
    expect(points[0].indexes).toEqual([installId]);
    expect(points[0].blobs).toEqual(['gemini-3.5-flash-lite', 'ok', 'fast']);
    expect(points[0].doubles[0]).toBe(1);
    expect(points[0].doubles[2]).toBe('Hello there.'.length);
    expect(JSON.stringify(points)).not.toContain('Tell me about yourself');

    const fallback = await chatRequest(
      e,
      fakeFetch([
        new Response('{"error":{"message":"quota"}}', { status: 429 }),
        sse(delta('From Groq.'), delta('', 'stop')),
      ]).fn,
    );
    await fallback.text();
    expect(points[1].blobs.slice(0, 2)).toEqual(['openai/gpt-oss-120b', 'ok']);
    expect(points[1].doubles[0]).toBe(2);

    const failed = await chatRequest(
      e,
      fakeFetch([new Response('{"error":{"message":"bad"}}', { status: 400 })]).fn,
    );
    expect(failed.status).toBe(400);
    expect(points[2].blobs[1]).toBe('error:badRequest');
  });

  it('a broken metrics sink never breaks a request', async () => {
    const e = env({
      METRICS: {
        writeDataPoint: () => {
          throw new Error('down');
        },
      },
    });
    const res = await chatRequest(e, fakeFetch([sse(delta('Hi.'), delta('', 'stop'))]).fn);
    expect(await res.text()).toContain('Hi.');
  });

  it('validates the output cap', async () => {
    const res = await chatRequest(env(), fakeFetch([]).fn, { maxOutputTokens: 99999 });
    expect(res.status).toBe(400);
  });
});

describe('buildBody', () => {
  it('adds reasoning headroom for thinking models only', () => {
    const input = {
      system: 's',
      user: 'u',
      maxOutputTokens: 260,
      reasoningEffort: 'medium' as const,
      tier: 'fast' as const,
    };
    expect(buildBody('gemini-3.5-flash-lite', input).max_completion_tokens).toBe(260 + 4096);
    expect(buildBody('gemini-3.5-flash-lite', input).reasoning_effort).toBe('medium');
    expect(buildBody('gemini-3.5-flash-lite', input).include_reasoning).toBeUndefined();
    expect(buildBody('some-other', input).max_completion_tokens).toBe(260);
  });
});

describe('quota', () => {
  it('resets per minute and per day', () => {
    let s = applyQuota(undefined, 3, 2, NOW);
    s = applyQuota(s.state, 3, 2, NOW + 1000);
    expect(applyQuota(s.state, 3, 2, NOW + 2000).result.ok).toBe(false);
    const nextMinute = applyQuota(s.state, 3, 2, NOW + 61_000);
    expect(nextMinute.result.ok).toBe(true);
    expect(applyQuota(nextMinute.state, 3, 2, NOW + 122_000).result).toMatchObject({ ok: false, scope: 'day' });
    expect(applyQuota(nextMinute.state, 3, 2, NOW + 86_400_000).result.ok).toBe(true);
  });
});
