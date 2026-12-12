// The service allows about 600 presence updates a day, and its "watching" entry goes stale
// after 10 minutes, so one keep-alive every 5 minutes keeps a long film live.
export const PRESENCE_KEEPALIVE_MS = 5 * 60_000;

type GatedPayload = { paused?: boolean } & Record<string, unknown>;

/** What makes two presence payloads the same update: the playback position moves on its own. */
export function presenceKey(payload: GatedPayload | null): string {
  if (!payload) return "null";
  return JSON.stringify(payload, (key, value) =>
    key === "positionAt" || key === "positionSec" ? undefined : value,
  );
}

/**
 * Decides which presence updates reach the service: every state or title change, and while
 * playing at most one keep-alive per interval. Paused or ended states are not kept alive.
 */
export function createPresenceGate() {
  let lastKey = "";
  let lastSentAt = 0;
  let hasShared = false;
  let blockedUntil = 0;
  return {
    check(payload: GatedPayload | null, now: number): boolean {
      if (now < blockedUntil) return false;
      const key = presenceKey(payload);
      if (payload === null && !hasShared) {
        lastKey = key;
        return false;
      }
      const changed = key !== lastKey;
      const keepAlive =
        !changed &&
        payload !== null &&
        !payload.paused &&
        now - lastSentAt >= PRESENCE_KEEPALIVE_MS;
      if (!changed && !keepAlive) return false;
      lastKey = key;
      lastSentAt = now;
      if (payload) hasShared = true;
      return true;
    },
    /** How much of a rate-limit wait is left at `now`. */
    blockedFor(now: number): number {
      return Math.max(0, blockedUntil - now);
    },
    /**
     * The send did not reach the service: the next check sends again, once any wait the
     * service asked for (a 429's Retry-After) is over.
     */
    failed(retryAfterMs?: number, now = Date.now()): void {
      lastKey = "";
      if (retryAfterMs) blockedUntil = Math.max(blockedUntil, now + retryAfterMs);
    },
  };
}
