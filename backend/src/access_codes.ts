// Access codes for coaches, bootcamps and universities: a code grants
// premium for a number of days, to at most `seats` installs, until it
// expires. Codes live in the ACCESS_CODES secret as JSON, e.g.
//   {"UNI-SPRING27": {"days": 120, "seats": 300, "expires": "2027-06-30", "org": "uni-x"}}
// Set it with: npx wrangler secret put ACCESS_CODES

export interface AccessCode {
  days: number;
  seats: number;
  /** Last day the code can be redeemed (YYYY-MM-DD, UTC), optional. */
  expires?: string;
  /** Who it was issued to, for reporting. */
  org?: string;
}

/** Codes are matched case-insensitively, ignoring spaces. */
export function normaliseCode(code: string): string {
  return code.toUpperCase().replace(/\s+/g, '');
}

export function parseCodes(json: string | undefined): Map<string, AccessCode> {
  const out = new Map<string, AccessCode>();
  if (!json?.trim()) return out;
  let raw: unknown;
  try {
    raw = JSON.parse(json);
  } catch {
    return out;
  }
  if (!raw || typeof raw !== 'object') return out;
  for (const [code, value] of Object.entries(raw as Record<string, any>)) {
    const days = Number(value?.days);
    const seats = Number(value?.seats);
    if (!Number.isInteger(days) || days < 1 || days > 730) continue;
    if (!Number.isInteger(seats) || seats < 1) continue;
    out.set(normaliseCode(code), {
      days,
      seats,
      expires: typeof value.expires === 'string' ? value.expires : undefined,
      org: typeof value.org === 'string' ? value.org : undefined,
    });
  }
  return out;
}

export type RedeemCheck =
  | { ok: true; code: string; grant: AccessCode }
  | { ok: false; reason: 'unknown' | 'expired' };

export function checkCode(
  codes: Map<string, AccessCode>,
  entered: string,
  nowMs: number,
): RedeemCheck {
  const code = normaliseCode(entered);
  const grant = codes.get(code);
  if (!grant) return { ok: false, reason: 'unknown' };
  if (grant.expires) {
    const end = Date.parse(`${grant.expires}T23:59:59Z`);
    if (Number.isFinite(end) && nowMs > end) return { ok: false, reason: 'expired' };
  }
  return { ok: true, code, grant };
}
