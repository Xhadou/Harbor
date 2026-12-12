export const RATE_LIMIT_DEFAULT_MS = 60_000;
export const RATE_LIMIT_MIN_MS = 1000;
export const RATE_LIMIT_MAX_MS = 10 * 60_000;

/** How long a 429 asks to wait: Retry-After as seconds or a date, clamped to 1 s .. 10 min. */
export function retryAfterDelayMs(header: string | null | undefined, now = Date.now()): number {
  const text = header?.trim() ?? "";
  // Date.parse reads a bare "-5" as a date, so only text with a month or weekday name counts.
  const delay = /^\d+$/.test(text)
    ? Number(text) * 1000
    : /[a-z]/i.test(text)
      ? Date.parse(text) - now
      : NaN;
  if (!Number.isFinite(delay) || delay < 0) return RATE_LIMIT_DEFAULT_MS;
  return Math.min(RATE_LIMIT_MAX_MS, Math.max(RATE_LIMIT_MIN_MS, delay));
}

/** The wait a rate-limited request's error asks for, or null for any other error. */
export function rateLimitDelayOf(error: unknown): number | null {
  const e = error as { status?: unknown; retryAfterMs?: unknown } | null;
  if (!e || e.status !== 429) return null;
  return typeof e.retryAfterMs === "number" ? e.retryAfterMs : RATE_LIMIT_DEFAULT_MS;
}

export function createRateLimitBackoff() {
  let until = 0;
  return {
    note(delayMs: number, now: number): void {
      until = Math.max(until, now + delayMs);
    },
    remaining(now: number): number {
      return Math.max(0, until - now);
    },
    clear(): void {
      until = 0;
    },
  };
}
