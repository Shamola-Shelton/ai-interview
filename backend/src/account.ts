import { DurableObject } from 'cloudflare:workers';
import {
  canChat,
  clampOffset,
  normalise,
  status,
  touch,
  type AccountState,
  type PremiumRecord,
  type Status,
} from './account_logic';

/**
 * One instance per install (`acct:<installId>`): today's practice time and
 * the Google Play purchase, if any. A Durable Object handles one call at a
 * time, so the counts are exact.
 */
export class Account extends DurableObject {
  private async load(nowMs: number, tz: number): Promise<AccountState> {
    const previous = await this.ctx.storage.get<AccountState>('s');
    return normalise(previous, nowMs, clampOffset(tz));
  }

  /** Opens a practice session: the first heartbeat. */
  async start(nowMs: number, tz: number, freeSeconds: number): Promise<Status> {
    const state = touch(await this.load(nowMs, tz), nowMs, freeSeconds);
    await this.ctx.storage.put('s', state);
    return status(state, nowMs, freeSeconds);
  }

  async beat(nowMs: number, tz: number, freeSeconds: number): Promise<Status> {
    return this.start(nowMs, tz, freeSeconds);
  }

  /** Reads the status without charging anything. */
  async status(nowMs: number, tz: number, freeSeconds: number): Promise<Status> {
    const state = await this.load(nowMs, tz);
    await this.ctx.storage.put('s', state);
    return status(state, nowMs, freeSeconds);
  }

  async canChat(nowMs: number, freeSeconds: number): Promise<boolean> {
    const previous = await this.ctx.storage.get<AccountState>('s');
    if (!previous) return false;
    const state = normalise(previous, nowMs, previous.tzOffsetMin);
    return canChat(state, nowMs, freeSeconds);
  }

  async setPremium(record: PremiumRecord): Promise<void> {
    const state = await this.load(record.checkedAtMs, 0);
    state.premium = record;
    await this.ctx.storage.put('s', state);
  }

  async clearPremium(nowMs: number): Promise<void> {
    const state = await this.load(nowMs, 0);
    delete state.premium;
    await this.ctx.storage.put('s', state);
  }

  async premiumRecord(): Promise<PremiumRecord | null> {
    const state = await this.ctx.storage.get<AccountState>('s');
    return state?.premium ?? null;
  }
}

/**
 * One instance per purchase token (`token:<sha256>`): which install owns it
 * now. A subscription follows the Google account to a new phone, but it can
 * only serve one install at a time, so the newest claim wins.
 */
export class TokenOwner extends DurableObject {
  /** Records [installId] as the owner; returns the previous owner, if any. */
  async claim(installId: string): Promise<string | null> {
    const previous = (await this.ctx.storage.get<string>('owner')) ?? null;
    await this.ctx.storage.put('owner', installId);
    return previous;
  }

  async owner(): Promise<string | null> {
    return (await this.ctx.storage.get<string>('owner')) ?? null;
  }

  /**
   * Access codes reuse this object (`code:<code>`) as a seat counter: adds
   * [installId] unless all [seats] are taken. An install that already joined
   * keeps its seat.
   */
  async join(installId: string, seats: number): Promise<'joined' | 'already' | 'full'> {
    const members = (await this.ctx.storage.get<string[]>('members')) ?? [];
    if (members.includes(installId)) return 'already';
    if (members.length >= seats) return 'full';
    members.push(installId);
    await this.ctx.storage.put('members', members);
    return 'joined';
  }
}
