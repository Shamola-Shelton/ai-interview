// HTTP API for the app.
//
//   GET  /v1/health
//   GET  /v1/app-config                                   -> {minBuildAndroid, minBuildIos}
//   POST /v1/register   {installId}                       -> {token}
//   POST /v1/chat       {system, user, maxOutputTokens,     -> text/event-stream
//                        reasoningEffort}   (Bearer token)
//
// The chat stream uses the OpenAI chunk format. The model that answered is
// in the X-Model header, and X-Fallback is "1" when it was not the first
// choice. Prompt text is never logged.

import { checkCode, parseCodes } from './access_codes';
import { recordChat, type MetricsSink } from './metrics';
import {
  attemptChain,
  buildBody,
  classifyUpstream,
  isReasoningModel,
  type Attempt,
  type ChatInput,
  type ErrorKind,
  type UpstreamError,
} from './providers';
import type { PremiumRecord, Status } from './account_logic';
import { legalPage } from './legal';
import {
  parseAppleConfig,
  transactionIdPattern,
  verifyAppleTransaction,
} from './apple';
import { acknowledge, parseConfig, sha256Hex, verifySubscription } from './play';
import type { QuotaResult } from './quota_logic';
import { chunk, doneEvent, errorEvent, parseUpstream } from './sse';
import { installIdPattern, issueToken, verifyToken } from './token';

export interface QuotaStub {
  consume(dailyLimit: number, minuteLimit: number, nowMs: number): Promise<QuotaResult>;
}

export interface AccountStub {
  start(nowMs: number, tz: number, freeSeconds: number): Promise<Status>;
  beat(nowMs: number, tz: number, freeSeconds: number): Promise<Status>;
  status(nowMs: number, tz: number, freeSeconds: number): Promise<Status>;
  canChat(nowMs: number, freeSeconds: number): Promise<boolean>;
  setPremium(record: PremiumRecord): Promise<void>;
  clearPremium(nowMs: number): Promise<void>;
  premiumRecord(): Promise<PremiumRecord | null>;
}

export interface OwnerStub {
  claim(installId: string): Promise<string | null>;
  owner(): Promise<string | null>;
  join(installId: string, seats: number): Promise<'joined' | 'already' | 'full'>;
}

export interface Env {
  TOKEN_SECRET?: string;
  GEMINI_API_KEY?: string;
  GROQ_API_KEY?: string;
  PROVIDER_ORDER?: string;
  /** Comma-separated Gemini models tried first for Mode 1 coaching. */
  GEMINI_QUALITY_MODELS?: string;
  DEVICE_DAILY_LIMIT?: string;
  DEVICE_MINUTE_LIMIT?: string;
  IP_DAILY_REGISTRATIONS?: string;
  GLOBAL_DAILY_LIMIT?: string;
  /** Free practice seconds per day (default 300). */
  FREE_DAILY_SECONDS?: string;
  /** "true" makes AI answers require free time or premium. */
  ENFORCE_USAGE?: string;
  PLAY_PACKAGE_NAME?: string;
  PLAY_PRODUCT_IDS?: string;
  GOOGLE_PLAY_SERVICE_ACCOUNT_JSON?: string;
  /** App Store: the app's bundle id and an In-App Purchase key. */
  APPLE_BUNDLE_ID?: string;
  APPLE_ISSUER_ID?: string;
  APPLE_KEY_ID?: string;
  APPLE_PRIVATE_KEY?: string;
  /** Oldest app build allowed to run; older ones are asked to update. */
  MIN_BUILD_ANDROID?: string;
  MIN_BUILD_IOS?: string;
  /** Public address of this service, for the legal pages. */
  SUPPORT_EMAIL?: string;
  /** JSON map of access codes (see access_codes.ts). */
  ACCESS_CODES?: string;
  /** Workers Analytics Engine dataset for per-request metrics (optional). */
  METRICS?: MetricsSink;
  QUOTA: { idFromName(name: string): any; get(id: any): QuotaStub };
  ACCOUNT: { idFromName(name: string): any; get(id: any): AccountStub };
  TOKEN_OWNER: { idFromName(name: string): any; get(id: any): OwnerStub };
}

export interface Deps {
  fetch: typeof fetch;
  now: () => number;
  waitUntil?: (p: Promise<unknown>) => void;
}

export const limits = {
  maxBodyBytes: 256 * 1024,
  maxSystemChars: 160_000,
  maxUserChars: 40_000,
  maxOutputTokens: 1500,
  upstreamTimeoutMs: 30_000,
  /** Headroom multiplier for the one retry when reasoning used the budget. */
  retryHeadroomScale: 3,
};

function json(status: number, body: unknown, headers: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...headers },
  });
}

function fail(
  status: number,
  kind: ErrorKind,
  message: string,
  retryAfterSeconds?: number,
): Response {
  return json(
    status,
    { error: { kind, message } },
    retryAfterSeconds ? { 'Retry-After': String(Math.ceil(retryAfterSeconds)) } : {},
  );
}

function int(value: string | undefined, fallback: number): number {
  const n = Number(value);
  return Number.isFinite(n) && n >= 0 ? Math.floor(n) : fallback;
}

function quota(env: Env, name: string): QuotaStub {
  return env.QUOTA.get(env.QUOTA.idFromName(name));
}

export async function handle(request: Request, env: Env, deps: Deps): Promise<Response> {
  const { pathname } = new URL(request.url);
  if (request.method === 'GET' && pathname === '/v1/health') {
    return json(200, { ok: true, providers: attemptChain(env).length > 0 });
  }
  if (request.method === 'GET' && pathname === '/v1/app-config') {
    const build = (v?: string) => Math.max(0, Math.floor(Number(v) || 0));
    return json(200, {
      minBuildAndroid: build(env.MIN_BUILD_ANDROID),
      minBuildIos: build(env.MIN_BUILD_IOS),
    });
  }
  if (request.method === 'GET' && (pathname === '/legal/terms' || pathname === '/legal/privacy')) {
    return new Response(
      legalPage(pathname === '/legal/terms' ? 'terms' : 'privacy', env.SUPPORT_EMAIL),
      { headers: { 'Content-Type': 'text/html; charset=utf-8' } },
    );
  }
  if (request.method !== 'POST') return fail(405, 'badRequest', 'Method not allowed');
  if (!env.TOKEN_SECRET) return fail(500, 'server', 'Server is not configured');
  if (pathname === '/v1/register') return register(request, env, deps);
  if (pathname === '/v1/chat') return chat(request, env, deps);
  if (
    pathname === '/v1/session/start' ||
    pathname === '/v1/session/beat' ||
    pathname === '/v1/entitlement' ||
    pathname === '/v1/purchase/verify' ||
    pathname === '/v1/redeem'
  ) {
    return account(request, pathname, env, deps);
  }
  return fail(404, 'badRequest', 'Not found');
}

const freeSeconds = (env: Env) => int(env.FREE_DAILY_SECONDS, 300);

function accountStub(env: Env, installId: string): AccountStub {
  return env.ACCOUNT.get(env.ACCOUNT.idFromName(`acct:${installId}`));
}

async function installIdOf(request: Request, env: Env, deps: Deps): Promise<string | null> {
  const auth = request.headers.get('Authorization') ?? '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  return token
    ? verifyToken(env.TOKEN_SECRET!, token, Math.floor(deps.now() / 1000))
    : null;
}

/**
 * Re-checks the purchase with Google Play when it is about to end (or has),
 * so renewals extend premium and cancellations or refunds end it. Also drops
 * premium if the same purchase has since been claimed by another install.
 */
/** One purchase serves one install at a time; this names the purchase. */
async function ownerStub(env: Env, store: 'google' | 'apple', token: string): Promise<OwnerStub> {
  const key = store === 'apple' ? `apple:${token}` : token;
  return env.TOKEN_OWNER.get(env.TOKEN_OWNER.idFromName(`token:${await sha256Hex(key)}`));
}

async function refreshPremium(env: Env, installId: string, deps: Deps): Promise<void> {
  const acct = accountStub(env, installId);
  const record = await acct.premiumRecord();
  if (!record) return;
  const now = deps.now();
  // Access codes simply run out at `until`.
  if (record.store === 'code') return;
  const store = record.store ?? 'google';
  const owner = await (await ownerStub(env, store, record.token)).owner();
  if (owner && owner !== installId) {
    await acct.clearPremium(now);
    return;
  }
  if (record.until - now > 60 * 60 * 1000 || now - record.checkedAtMs < 10 * 60 * 1000) return;
  const result =
    store === 'apple'
      ? await refreshApple(env, record.token, deps)
      : await refreshGoogle(env, record.token, deps);
  if (!result) return;
  if (!result.ok) {
    // Only a definite "not valid" ends premium; a store outage does not.
    if (result.reason === 'invalid') await acct.clearPremium(now);
    return;
  }
  if (result.active) {
    await acct.setPremium({ ...record, until: result.expiryMs, checkedAtMs: now });
  } else {
    await acct.clearPremium(now);
  }
}

async function refreshGoogle(env: Env, token: string, deps: Deps) {
  const cfg = parseConfig(env);
  return cfg ? verifySubscription(cfg, token, deps) : null;
}

async function refreshApple(env: Env, token: string, deps: Deps) {
  const cfg = parseAppleConfig(env);
  return cfg ? verifyAppleTransaction(cfg, token, deps) : null;
}

async function account(
  request: Request,
  pathname: string,
  env: Env,
  deps: Deps,
): Promise<Response> {
  const installId = await installIdOf(request, env, deps);
  if (!installId) return fail(401, 'unauthorized', 'Install token missing or expired');
  const body = await readJson(request);
  if (body instanceof Response) return body;
  const now = deps.now();
  const tz = body?.tzOffsetMin ?? 0;
  const acct = accountStub(env, installId);

  if (pathname === '/v1/redeem') {
    const entered = body?.code;
    if (typeof entered !== 'string' || entered.length < 3 || entered.length > 64) {
      return fail(400, 'badRequest', 'Enter an access code');
    }
    // Guessing codes is limited per install.
    const tries = await quota(env, `redeem:${installId}`).consume(10, 0, now);
    if (!tries.ok) return fail(429, 'rateLimited', 'Too many tries today', tries.retryAfterSeconds);
    const check = checkCode(parseCodes(env.ACCESS_CODES), entered, now);
    if (!check.ok) {
      return fail(
        400,
        'badRequest',
        check.reason === 'expired' ? 'This access code has expired' : 'This access code is not valid',
      );
    }
    const seat = await env.TOKEN_OWNER.get(
      env.TOKEN_OWNER.idFromName(`code:${check.code}`),
    ).join(installId, check.grant.seats);
    if (seat === 'full') return fail(409, 'badRequest', 'All places on this access code are taken');
    const current = await acct.premiumRecord();
    const until = now + check.grant.days * 24 * 60 * 60 * 1000;
    // Never shorten premium the user already has.
    if (!current || current.until < until) {
      await acct.setPremium({
        until,
        token: `code:${check.code}`,
        productId: 'access_code',
        checkedAtMs: now,
        store: 'code',
      });
    }
    console.log(`access code redeemed: org=${check.grant.org ?? '-'} seat=${seat}`);
    return json(200, await acct.status(now, tz, freeSeconds(env)));
  }

  if (pathname === '/v1/purchase/verify' && body?.store === 'apple') {
    const { productId, purchaseToken } = body;
    if (typeof purchaseToken !== 'string' || !transactionIdPattern.test(purchaseToken)) {
      return fail(400, 'badRequest', 'A valid App Store transaction id is required');
    }
    const cfg = parseAppleConfig(env);
    if (!cfg) return fail(503, 'server', 'Purchases are not set up on the server yet');
    const result = await verifyAppleTransaction(cfg, purchaseToken, deps);
    if (!result.ok) {
      return result.reason === 'invalid'
        ? fail(400, 'badRequest', 'This purchase could not be verified')
        : fail(502, 'server', 'The App Store could not be reached; try again');
    }
    if (typeof productId === 'string' && productId !== result.productId) {
      return fail(400, 'badRequest', 'Purchase does not match the product');
    }
    if (result.active) {
      // The newest install to claim a subscription owns it.
      await (await ownerStub(env, 'apple', result.originalTransactionId)).claim(installId);
      await acct.setPremium({
        until: result.expiryMs,
        token: result.originalTransactionId,
        productId: result.productId,
        checkedAtMs: now,
        store: 'apple',
      });
    }
    return json(200, await acct.status(now, tz, freeSeconds(env)));
  }

  if (pathname === '/v1/purchase/verify') {
    const { productId, purchaseToken } = body ?? {};
    if (typeof purchaseToken !== 'string' || purchaseToken.length < 10 || purchaseToken.length > 4096) {
      return fail(400, 'badRequest', 'purchaseToken is required');
    }
    const cfg = parseConfig(env);
    if (!cfg) return fail(503, 'server', 'Purchases are not set up on the server yet');
    const result = await verifySubscription(cfg, purchaseToken, deps);
    if (!result.ok) {
      return result.reason === 'invalid'
        ? fail(400, 'badRequest', 'This purchase could not be verified')
        : fail(502, 'server', 'Google Play could not be reached; try again');
    }
    if (typeof productId === 'string' && productId !== result.productId) {
      return fail(400, 'badRequest', 'Purchase does not match the product');
    }
    if (result.active) {
      // The newest install to claim a purchase owns it.
      await (await ownerStub(env, 'google', purchaseToken)).claim(installId);
      await acct.setPremium({
        until: result.expiryMs,
        token: purchaseToken,
        productId: result.productId,
        checkedAtMs: now,
      });
      if (result.ackPending) await acknowledge(cfg, result.productId, purchaseToken, deps);
    }
    return json(200, await acct.status(now, tz, freeSeconds(env)));
  }

  await refreshPremium(env, installId, deps);
  const status =
    pathname === '/v1/session/start'
      ? await acct.start(now, tz, freeSeconds(env))
      : pathname === '/v1/session/beat'
        ? await acct.beat(now, tz, freeSeconds(env))
        : await acct.status(now, tz, freeSeconds(env));
  return json(200, status);
}

async function readJson(request: Request): Promise<any | Response> {
  const declared = Number(request.headers.get('Content-Length') ?? 0);
  if (declared > limits.maxBodyBytes) return fail(413, 'badRequest', 'Request too large');
  const text = await request.text();
  if (text.length > limits.maxBodyBytes) return fail(413, 'badRequest', 'Request too large');
  try {
    return JSON.parse(text);
  } catch {
    return fail(400, 'badRequest', 'Body must be JSON');
  }
}

async function register(request: Request, env: Env, deps: Deps): Promise<Response> {
  const body = await readJson(request);
  if (body instanceof Response) return body;
  const installId = body?.installId;
  if (typeof installId !== 'string' || !installIdPattern.test(installId)) {
    return fail(400, 'badRequest', 'installId must be 16-64 letters, digits, - or _');
  }
  const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
  const allowed = await quota(env, `ip:${ip}`).consume(
    int(env.IP_DAILY_REGISTRATIONS, 50),
    0,
    deps.now(),
  );
  if (!allowed.ok) {
    return fail(429, 'quota', 'Too many new installs from this network today', allowed.retryAfterSeconds);
  }
  const token = await issueToken(env.TOKEN_SECRET!, installId, Math.floor(deps.now() / 1000));
  return json(200, { token });
}

function validateChat(body: any): ChatInput | string {
  const { system, user, maxOutputTokens, reasoningEffort, tier } = body ?? {};
  if (typeof system !== 'string' || typeof user !== 'string' || !user.trim()) {
    return 'system and user must be strings';
  }
  if (system.length > limits.maxSystemChars || user.length > limits.maxUserChars) {
    return 'Prompt too long';
  }
  if (
    !Number.isInteger(maxOutputTokens) ||
    maxOutputTokens < 1 ||
    maxOutputTokens > limits.maxOutputTokens
  ) {
    return `maxOutputTokens must be 1-${limits.maxOutputTokens}`;
  }
  return {
    system,
    user,
    maxOutputTokens,
    reasoningEffort: reasoningEffort === 'medium' ? 'medium' : 'low',
    tier: tier === 'quality' ? 'quality' : 'fast',
  };
}

async function chat(request: Request, env: Env, deps: Deps): Promise<Response> {
  const auth = request.headers.get('Authorization') ?? '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  const installId = token
    ? await verifyToken(env.TOKEN_SECRET!, token, Math.floor(deps.now() / 1000))
    : null;
  if (!installId) return fail(401, 'unauthorized', 'Install token missing or expired');

  const body = await readJson(request);
  if (body instanceof Response) return body;
  const input = validateChat(body);
  if (typeof input === 'string') return fail(400, 'badRequest', input);

  const attempts = attemptChain(env, input.tier);
  if (attempts.length === 0) return fail(503, 'server', 'No AI provider is configured');

  const now = deps.now();
  // Free users may only be answered during open practice time; premium
  // users always. Off until the app that sends heartbeats is installed.
  if (
    env.ENFORCE_USAGE === 'true' &&
    !(await accountStub(env, installId).canChat(now, freeSeconds(env)))
  ) {
    return fail(402, 'paywall', "Today's free practice time is used up");
  }
  const device = await quota(env, `device:${installId}`).consume(
    int(env.DEVICE_DAILY_LIMIT, 150),
    int(env.DEVICE_MINUTE_LIMIT, 15),
    now,
  );
  if (!device.ok) {
    return device.scope === 'day'
      ? fail(429, 'quota', "You've reached today's practice limit", device.retryAfterSeconds)
      : fail(429, 'rateLimited', 'Too many requests; slow down a little', device.retryAfterSeconds);
  }
  const global = await quota(env, 'global').consume(int(env.GLOBAL_DAILY_LIMIT, 20000), 0, now);
  if (!global.ok) {
    return fail(503, 'rateLimited', 'The service is at capacity today', global.retryAfterSeconds);
  }

  const startedAt = deps.now();
  const promptChars = input.system.length + input.user.length;
  const record = (model: string, attempt: number, outcome: string, outputChars: number) =>
    recordChat(env.METRICS, {
      installId,
      tier: input.tier,
      model,
      outcome,
      attempt,
      promptChars,
      outputChars,
      latencyMs: deps.now() - startedAt,
    });

  let last: UpstreamError | undefined;
  for (let i = 0; i < attempts.length; i++) {
    const attempt = attempts[i];
    const res = await callUpstream(attempt, input, deps, 1);
    if (res instanceof Response && res.ok && res.body) {
      return streamResponse(attempt, res, input, deps, i > 0, (outcome, chars) =>
        record(attempt.model, i + 1, outcome, chars),
      );
    }
    last =
      res instanceof Response
        ? classifyUpstream(res.status, await res.text().catch(() => ''), res.headers.get('Retry-After'))
        : res;
    console.log(`upstream ${attempt.model} failed: ${last.status} ${last.kind}`);
    if (!last.tryNext || i === attempts.length - 1) {
      record(attempt.model, i + 1, `error:${last.kind}`, 0);
    }
    if (!last.tryNext) break;
  }
  return last?.kind === 'badRequest'
    ? fail(400, 'badRequest', last.message)
    : last?.kind === 'rateLimited'
      ? fail(429, 'rateLimited', 'The AI service is busy; try again shortly', last.retryAfterSeconds)
      : fail(502, last?.kind === 'network' ? 'network' : 'server', 'The AI service had an error');
}

async function callUpstream(
  attempt: Attempt,
  input: ChatInput,
  deps: Deps,
  headroomScale: number,
): Promise<Response | UpstreamError> {
  try {
    return await deps.fetch(`${attempt.provider.baseUrl}/chat/completions`, {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${attempt.key}`,
        'Content-Type': 'application/json',
        Accept: 'text/event-stream',
      },
      body: JSON.stringify(buildBody(attempt.model, input, headroomScale)),
      signal: AbortSignal.timeout(limits.upstreamTimeoutMs),
    });
  } catch (e) {
    return { kind: 'network', status: 0, message: String(e), tryNext: true };
  }
}

function streamResponse(
  attempt: Attempt,
  first: Response,
  input: ChatInput,
  deps: Deps,
  fallback: boolean,
  onFinish: (outcome: string, outputChars: number) => void = () => {},
): Response {
  const { readable, writable } = new TransformStream<Uint8Array, Uint8Array>();
  const writer = writable.getWriter();
  let outputChars = 0;
  let outcome = 'stream_error';
  const pump = (async () => {
    try {
      let upstream = first;
      let headroomScale = 1;
      for (;;) {
        let emitted = false;
        let cut = false;
        for await (const delta of parseUpstream(upstream.body!)) {
          if (delta.error) {
            await writer.write(errorEvent(delta.error));
            return;
          }
          if (delta.content) {
            emitted = true;
            outputChars += delta.content.length;
            await writer.write(chunk(delta.content));
          }
          if (delta.finishReason === 'length') cut = true;
        }
        // Reasoning used the whole budget before any answer text. Nothing
        // has reached the app yet, so ask once more with extra room.
        if (cut && !emitted && headroomScale === 1 && isReasoningModel(attempt.model)) {
          headroomScale = limits.retryHeadroomScale;
          const again = await callUpstream(attempt, input, deps, headroomScale);
          if (again instanceof Response && again.ok && again.body) {
            upstream = again;
            continue;
          }
          await writer.write(errorEvent('The AI service had an error'));
          return;
        }
        outcome = cut ? 'cut' : 'ok';
        await writer.write(chunk('', cut ? 'length' : 'stop'));
        await writer.write(doneEvent);
        return;
      }
    } catch (e) {
      await writer.write(errorEvent('The connection to the AI service dropped')).catch(() => {});
    } finally {
      onFinish(outcome, outputChars);
      await writer.close().catch(() => {});
    }
  })();
  deps.waitUntil?.(pump);
  return new Response(readable, {
    headers: {
      'Content-Type': 'text/event-stream; charset=utf-8',
      'Cache-Control': 'no-cache',
      'X-Model': attempt.model,
      'X-Fallback': fallback ? '1' : '0',
    },
  });
}
