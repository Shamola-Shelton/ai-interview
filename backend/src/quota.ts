import { DurableObject } from 'cloudflare:workers';
import { applyQuota, type QuotaResult, type QuotaState } from './quota_logic';

/**
 * One instance per counter name (`device:<id>`, `ip:<addr>`, `global`).
 * A Durable Object processes calls one at a time, so counts are exact.
 */
export class Quota extends DurableObject {
  async consume(
    dailyLimit: number,
    minuteLimit: number,
    nowMs: number,
  ): Promise<QuotaResult> {
    const previous = await this.ctx.storage.get<QuotaState>('s');
    const { state, result } = applyQuota(previous, dailyLimit, minuteLimit, nowMs);
    if (result.ok) await this.ctx.storage.put('s', state);
    return result;
  }
}
