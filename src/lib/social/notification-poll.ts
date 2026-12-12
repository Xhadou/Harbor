import { socialGet } from "./client";
import { createRateLimitBackoff, rateLimitDelayOf } from "./rate-limit";
import { fetchPendingRequests, type PendingRequest } from "./friends";
import {
  fetchAllNotifications,
  toNotificationFeed,
  type NotificationFeed,
  type SocialNotif,
} from "./notifications";

export const POLL_ACTIVE_MS = 2 * 60_000;
export const POLL_IDLE_MS = 10 * 60_000;
export const POLL_ROUTE_RETRY_MS = 60 * 60_000;

export function pollIntervalMs(active: boolean): number {
  return active ? POLL_ACTIVE_MS : POLL_IDLE_MS;
}

export function windowIsActive(doc: { hidden: boolean; hasFocus(): boolean }): boolean {
  return !doc.hidden && doc.hasFocus();
}

export function msUntilNextPoll(lastAt: number, now: number, active: boolean): number {
  return Math.max(0, lastAt + pollIntervalMs(active) - now);
}

// A 429 on any of the calls holds every poll back for the time the service asked (at most ten
// minutes), so a refocus or a timer cannot keep asking while it is limiting this account.
const pollBackoff = createRateLimitBackoff();

export function forgetPollBackoff(): void {
  pollBackoff.clear();
}

/** The interval since the last poll, or the rest of a 429 wait if that is longer. */
export function msUntilPollAllowed(lastAt: number, now: number, active: boolean): number {
  return Math.max(msUntilNextPoll(lastAt, now, active), pollBackoff.remaining(now));
}

// `pending` is null when the pending-requests call failed, so the list on screen stays as it was.
export type NotificationState = NotificationFeed & { pending: PendingRequest[] | null };

// A server that has not been updated answers the poll with a 404. That is remembered so the
// two old calls are not preceded by a failing one every cycle; it is asked again after an hour
// (the server may have been updated) and at sign-in.
let pollMissingSince: number | null = null;

export function forgetMissingPollRoute(): void {
  pollMissingSince = null;
}

function pollRouteWorthAsking(now: number): boolean {
  return pollMissingSince === null || now - pollMissingSince >= POLL_ROUTE_RETRY_MS;
}

// Only a poll made while the window is in use marks the account online; a hidden window still
// polls for notifications without showing the person as present.
export async function fetchNotificationState(
  signal?: AbortSignal,
  now = Date.now(),
  active = false,
): Promise<NotificationState> {
  const wait = pollBackoff.remaining(now);
  if (wait > 0)
    throw Object.assign(new Error("Notifications are rate limited."), {
      status: 429,
      retryAfterMs: wait,
    });
  try {
    return await requestNotificationState(signal, now, active);
  } catch (error) {
    const delay = rateLimitDelayOf(error);
    if (delay !== null) pollBackoff.note(delay, now);
    throw error;
  }
}

async function requestNotificationState(
  signal: AbortSignal | undefined,
  now: number,
  active: boolean,
): Promise<NotificationState> {
  if (pollRouteWorthAsking(now)) {
    try {
      const body = await socialGet<{
        notifications?: SocialNotif[];
        unread?: number;
        pending?: PendingRequest[];
      }>(active ? "/social/me/poll?active=1" : "/social/me/poll", signal);
      pollMissingSince = null;
      return { ...toNotificationFeed(body), pending: body.pending ?? [] };
    } catch (error) {
      if ((error as { status?: number } | null)?.status !== 404) throw error;
      pollMissingSince = now;
    }
  }
  const [feed, pending] = await Promise.all([
    fetchAllNotifications(signal),
    // A failed pending call reports no list, but a rate limit has to reach the poll.
    fetchPendingRequests(signal).catch((error: unknown) => {
      if (rateLimitDelayOf(error) !== null) throw error;
      return null;
    }),
  ]);
  return { ...feed, pending };
}
