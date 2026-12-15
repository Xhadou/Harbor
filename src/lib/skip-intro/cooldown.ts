const DEFAULT_COOLDOWN_MS = 60 * 1000;
const MAX_COOLDOWN_MS = 30 * 60 * 1000;

type FailedResponse = { headers?: { get(name: string): string | null } };

function retryAfterMs(res: FailedResponse, now: number): number | null {
  const raw = res.headers?.get("retry-after")?.trim();
  if (!raw) return null;
  const seconds = Number(raw);
  const ms = Number.isFinite(seconds) ? seconds * 1000 : Date.parse(raw) - now;
  if (!Number.isFinite(ms)) return null;
  return Math.min(MAX_COOLDOWN_MS, Math.max(0, ms));
}

/** Per-query cooldowns: one title failing leaves every other title free to ask. */
export function createCooldowns() {
  const until = new Map<string, number>();
  return {
    active(key: string): boolean {
      const end = until.get(key);
      if (end == null) return false;
      if (Date.now() < end) return true;
      until.delete(key);
      return false;
    },
    fail(key: string, res: FailedResponse): void {
      const now = Date.now();
      until.set(key, now + (retryAfterMs(res, now) ?? DEFAULT_COOLDOWN_MS));
    },
    clear(): void {
      until.clear();
    },
  };
}
