// Pure counting rules for the Quota Durable Object, kept separate so they can
// be unit-tested without the Workers runtime.

export interface QuotaState {
  day: string;
  count: number;
  minute: number;
  minuteCount: number;
}

export type QuotaResult =
  | { ok: true; remaining: number }
  | { ok: false; scope: 'day' | 'minute'; retryAfterSeconds: number };

/** Counts one request. A limit of 0 disables that check. */
export function applyQuota(
  previous: QuotaState | undefined,
  dailyLimit: number,
  minuteLimit: number,
  nowMs: number,
): { state: QuotaState; result: QuotaResult } {
  const now = new Date(nowMs);
  const day = now.toISOString().slice(0, 10);
  const minute = Math.floor(nowMs / 60_000);
  const state: QuotaState = {
    day,
    count: previous?.day === day ? previous.count : 0,
    minute,
    minuteCount: previous?.minute === minute ? previous.minuteCount : 0,
  };
  if (dailyLimit > 0 && state.count >= dailyLimit) {
    const midnight = Date.UTC(
      now.getUTCFullYear(),
      now.getUTCMonth(),
      now.getUTCDate() + 1,
    );
    return {
      state,
      result: {
        ok: false,
        scope: 'day',
        retryAfterSeconds: Math.ceil((midnight - nowMs) / 1000),
      },
    };
  }
  if (minuteLimit > 0 && state.minuteCount >= minuteLimit) {
    return {
      state,
      result: {
        ok: false,
        scope: 'minute',
        retryAfterSeconds: Math.max(1, 60 - Math.floor((nowMs % 60_000) / 1000)),
      },
    };
  }
  state.count++;
  state.minuteCount++;
  return {
    state,
    result: {
      ok: true,
      remaining: dailyLimit > 0 ? dailyLimit - state.count : Infinity,
    },
  };
}
