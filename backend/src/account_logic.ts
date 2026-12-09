// Practice-time rules for one install, kept free of the Workers runtime so
// they can be unit-tested.
//
// Free users get FREE_DAILY_SECONDS of practice a day. The app sends a
// heartbeat every 15 seconds while a practice screen is open and in the
// foreground; each heartbeat charges the time since the last one. AI answers
// are only given while a recent heartbeat exists, so the cap cannot be
// avoided by skipping heartbeats.

/** Chat is allowed while the last heartbeat is no older than this. */
export const ACTIVE_WINDOW_MS = 60_000;

/** The user's own time zone sets when "today" ends, but it can change this rarely. */
export const TZ_CHANGE_INTERVAL_MS = 7 * 24 * 60 * 60 * 1000;

export interface PremiumRecord {
  /** When the paid period ends, ms since epoch. */
  until: number;
  /** Google Play: the purchase token. App Store: the original transaction id. */
  token: string;
  productId: string;
  /** Last time the purchase was checked with the store. */
  checkedAtMs: number;
  /** Which store sold it; Google Play when missing (older records).
   * 'code': an access code, which ends at [until] and is never rechecked. */
  store?: 'google' | 'apple' | 'code';
}

export interface AccountState {
  tzOffsetMin: number;
  tzSetAtMs: number;
  /** Local calendar day the usage below belongs to (YYYY-MM-DD). */
  day: string;
  usedSeconds: number;
  /** Last heartbeat, ms since epoch; 0 when there has not been one. */
  lastBeatMs: number;
  premium?: PremiumRecord;
}

export interface Status {
  premium: boolean;
  premiumUntil: number | null;
  productId: string | null;
  freeSeconds: number;
  freeSecondsLeft: number;
}

export function clampOffset(minutes: unknown): number {
  const n = Number(minutes);
  if (!Number.isFinite(n)) return 0;
  return Math.max(-840, Math.min(840, Math.round(n)));
}

export function localDay(nowMs: number, tzOffsetMin: number): string {
  return new Date(nowMs + tzOffsetMin * 60_000).toISOString().slice(0, 10);
}

/** The state as of now: the day rolled over, the time zone applied. */
export function normalise(
  previous: AccountState | undefined,
  nowMs: number,
  requestedOffsetMin: number,
): AccountState {
  const state: AccountState = previous
    ? { ...previous }
    : {
        tzOffsetMin: requestedOffsetMin,
        tzSetAtMs: nowMs,
        day: '',
        usedSeconds: 0,
        lastBeatMs: 0,
      };
  // Changing the time zone to get an extra "day" is only allowed rarely.
  if (
    previous &&
    requestedOffsetMin !== state.tzOffsetMin &&
    nowMs - state.tzSetAtMs >= TZ_CHANGE_INTERVAL_MS
  ) {
    state.tzOffsetMin = requestedOffsetMin;
    state.tzSetAtMs = nowMs;
  }
  const day = localDay(nowMs, state.tzOffsetMin);
  if (state.day !== day) {
    state.day = day;
    state.usedSeconds = 0;
  }
  return state;
}

export function isPremium(state: AccountState, nowMs: number): boolean {
  return !!state.premium && state.premium.until > nowMs;
}

export function status(
  state: AccountState,
  nowMs: number,
  freeSeconds: number,
): Status {
  const premium = isPremium(state, nowMs);
  return {
    premium,
    premiumUntil: state.premium ? state.premium.until : null,
    productId: state.premium ? state.premium.productId : null,
    freeSeconds,
    freeSecondsLeft: Math.max(0, freeSeconds - state.usedSeconds),
  };
}

/**
 * Records a heartbeat. The time since the previous one is charged when it is
 * short enough to be the same practice session; a longer gap means the app
 * was closed or in the background and costs nothing.
 */
export function touch(
  state: AccountState,
  nowMs: number,
  freeSeconds: number,
): AccountState {
  const next = { ...state };
  const elapsedMs = nowMs - state.lastBeatMs;
  if (
    state.lastBeatMs > 0 &&
    elapsedMs > 0 &&
    elapsedMs <= ACTIVE_WINDOW_MS &&
    !isPremium(state, nowMs)
  ) {
    next.usedSeconds = Math.min(
      freeSeconds,
      state.usedSeconds + Math.round(elapsedMs / 1000),
    );
  }
  next.lastBeatMs = nowMs;
  return next;
}

/** Whether an AI answer may be given right now. */
export function canChat(
  state: AccountState,
  nowMs: number,
  freeSeconds: number,
): boolean {
  if (isPremium(state, nowMs)) return true;
  if (state.usedSeconds >= freeSeconds) return false;
  return nowMs - state.lastBeatMs <= ACTIVE_WINDOW_MS && state.lastBeatMs > 0;
}

/** Whether a purchase's state means the user has paid access. */
export function playStateActive(
  subscriptionState: string,
  expiryMs: number,
  nowMs: number,
): boolean {
  switch (subscriptionState) {
    case 'SUBSCRIPTION_STATE_ACTIVE':
    case 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD':
      return true;
    // Cancelled, but the paid period has not ended yet.
    case 'SUBSCRIPTION_STATE_CANCELED':
      return expiryMs > nowMs;
    default:
      return false;
  }
}
