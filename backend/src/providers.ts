// Upstream LLM providers. Both expose OpenAI-compatible chat completions.
// Keys live only in Worker secrets; the app never sees them.

export interface Provider {
  id: 'gemini' | 'groq';
  baseUrl: string;
  /** Primary first; the next model has its own rate-limit bucket. */
  models: string[];
  keyName: 'GEMINI_API_KEY' | 'GROQ_API_KEY';
}

export const providers: Record<Provider['id'], Provider> = {
  // Primary provider; Groq is the backup.
  gemini: {
    id: 'gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    models: ['gemini-3.5-flash-lite'],
    keyName: 'GEMINI_API_KEY',
  },
  groq: {
    id: 'groq',
    baseUrl: 'https://api.groq.com/openai/v1',
    models: ['openai/gpt-oss-120b', 'openai/gpt-oss-20b'],
    keyName: 'GROQ_API_KEY',
  },
};

export interface Attempt {
  provider: Provider;
  model: string;
  key: string;
}

/** 'fast' for model answers; 'quality' for Mode 1 coaching. */
export type Tier = 'fast' | 'quality';

/** Stronger Gemini models tried first for 'quality' requests. */
export const defaultQualityModels = ['gemini-3.5-flash'];

/**
 * Every (provider, model) to try, in order, skipping providers with no key.
 * A 'quality' request tries the stronger Gemini models first, then falls
 * back to the usual chain, so it is never less available than 'fast'.
 */
export function attemptChain(
  env: {
    PROVIDER_ORDER?: string;
    GEMINI_API_KEY?: string;
    GROQ_API_KEY?: string;
    GEMINI_QUALITY_MODELS?: string;
  },
  tier: Tier = 'fast',
): Attempt[] {
  const order = (env.PROVIDER_ORDER ?? 'gemini,groq')
    .split(',')
    .map((s) => s.trim())
    .filter((s): s is Provider['id'] => s in providers);
  const out: Attempt[] = [];
  for (const id of order) {
    const provider = providers[id];
    const key = env[provider.keyName]?.trim();
    if (!key) continue;
    for (const model of provider.models) out.push({ provider, model, key });
  }
  const geminiKey = env.GEMINI_API_KEY?.trim();
  if (tier === 'quality' && geminiKey && order.includes('gemini')) {
    const quality = (env.GEMINI_QUALITY_MODELS ?? defaultQualityModels.join(','))
      .split(',')
      .map((m) => m.trim())
      .filter((m) => m && !providers.gemini.models.includes(m));
    out.unshift(
      ...quality.map((model) => ({ provider: providers.gemini, model, key: geminiKey })),
    );
  }
  return out;
}

export type ReasoningEffort = 'low' | 'medium';

export interface ChatInput {
  system: string;
  user: string;
  maxOutputTokens: number;
  reasoningEffort: ReasoningEffort;
  tier: Tier;
}

/**
 * Thinking models count reasoning tokens against the completion cap, so
 * they get headroom on top of the visible-output cap. Too little headroom is
 * what cuts answers off mid-sentence.
 */
export const reasoningHeadroomTokens = 2048;

export function isReasoningModel(model: string): boolean {
  return model.startsWith('openai/gpt-oss') || /^gemini-[3-9]/.test(model);
}

export function buildBody(
  model: string,
  input: ChatInput,
  headroomScale = 1,
): Record<string, unknown> {
  const reasoning = isReasoningModel(model);
  const headroom =
    reasoningHeadroomTokens * (input.reasoningEffort === 'medium' ? 2 : 1);
  return {
    model,
    stream: true,
    // Low, so answers stay close to the candidate's materials.
    temperature: 0.3,
    max_completion_tokens:
      input.maxOutputTokens + (reasoning ? headroom * headroomScale : 0),
    ...(reasoning ? { reasoning_effort: input.reasoningEffort } : {}),
    ...(model.startsWith('openai/gpt-oss') ? { include_reasoning: false } : {}),
    messages: [
      // Identical across a session's calls, so the provider can cache it.
      { role: 'system', content: input.system },
      { role: 'user', content: input.user },
    ],
  };
}

export type ErrorKind =
  | 'unauthorized'
  | 'rateLimited'
  | 'quota'
  | 'paywall'
  | 'network'
  | 'server'
  | 'badRequest';

export interface UpstreamError {
  kind: ErrorKind;
  status: number;
  message: string;
  retryAfterSeconds?: number;
  /** Worth trying the next model or provider. */
  tryNext: boolean;
}

export function classifyUpstream(
  status: number,
  body: string,
  retryAfter: string | null,
): UpstreamError {
  let message = body.slice(0, 500);
  try {
    const json = JSON.parse(body);
    const err = Array.isArray(json) ? json[0]?.error : json?.error;
    if (typeof err?.message === 'string') message = err.message;
  } catch {
    // keep raw text
  }
  const lower = message.toLowerCase();
  const retry = Number(retryAfter);
  const retryAfterSeconds = Number.isFinite(retry) && retry > 0 ? retry : undefined;
  if (
    status === 401 ||
    status === 403 ||
    (status === 400 &&
      (lower.includes('api key not valid') || lower.includes('api_key_invalid')))
  ) {
    // A bad server key: the next provider may still work.
    return { kind: 'server', status, message, tryNext: true };
  }
  if (status === 429) {
    return { kind: 'rateLimited', status, message, retryAfterSeconds, tryNext: true };
  }
  // 404: model retired or renamed; try the next one.
  if (status === 404 || status >= 500) {
    return { kind: 'server', status, message, tryNext: true };
  }
  return { kind: 'badRequest', status, message, tryNext: false };
}
