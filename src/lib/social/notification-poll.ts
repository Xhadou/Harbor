import { socialGet } from "./client";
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

export type NotificationState = NotificationFeed & { pending: PendingRequest[] };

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
    fetchPendingRequests(signal).catch(() => [] as PendingRequest[]),
  ]);
  return { ...feed, pending };
}
