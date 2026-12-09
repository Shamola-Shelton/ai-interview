import {
  canChat,
  clampOffset,
  normalise,
  status,
  touch,
  type AccountState,
} from '../src/account_logic';
import type { AccountStub, OwnerStub } from '../src/handler';

/** In-memory stand-ins for the Account and TokenOwner Durable Objects. */
export function fakeAccounts() {
  const states = new Map<string, AccountState>();
  return {
    states,
    idFromName: (name: string) => name,
    get: (name: string): AccountStub => {
      const load = (now: number, tz: number) =>
        normalise(states.get(name), now, clampOffset(tz));
      const heartbeat = async (now: number, tz: number, free: number) => {
        const s = touch(load(now, tz), now, free);
        states.set(name, s);
        return status(s, now, free);
      };
      return {
        start: heartbeat,
        beat: heartbeat,
        status: async (now, tz, free) => {
          const s = load(now, tz);
          states.set(name, s);
          return status(s, now, free);
        },
        canChat: async (now, free) => {
          const p = states.get(name);
          return !!p && canChat(normalise(p, now, p.tzOffsetMin), now, free);
        },
        setPremium: async (record) => {
          const s = load(record.checkedAtMs, 0);
          s.premium = record;
          states.set(name, s);
        },
        clearPremium: async (now) => {
          const s = load(now, 0);
          delete s.premium;
          states.set(name, s);
        },
        premiumRecord: async () => states.get(name)?.premium ?? null,
      };
    },
  };
}

export function fakeOwners() {
  const owners = new Map<string, string>();
  const members = new Map<string, string[]>();
  return {
    idFromName: (name: string) => name,
    get: (name: string): OwnerStub => ({
      join: async (installId, seats) => {
        const list = members.get(name) ?? [];
        if (list.includes(installId)) return 'already';
        if (list.length >= seats) return 'full';
        members.set(name, [...list, installId]);
        return 'joined';
      },
      claim: async (installId) => {
        const previous = owners.get(name) ?? null;
        owners.set(name, installId);
        return previous;
      },
      owner: async () => owners.get(name) ?? null,
    }),
  };
}
