import { useCallback, useEffect, useRef, useState } from "react";
import { currentAuthor, subscribeAuthor } from "@/lib/theme-auth";
import { acceptFriend, declineFriend, type PendingRequest } from "./friends";
import { markAllNotificationsRead, type CenterNotif } from "./notifications";
import {
  fetchNotificationState,
  forgetMissingPollRoute,
  forgetPollBackoff,
  msUntilPollAllowed,
  windowIsActive,
} from "./notification-poll";
import { dismissNotifs, isDismissed, subscribeDismissed } from "./dismissed-notifications";
import { setUnreadCount } from "./unread-bridge";
import { useProfiles } from "@/lib/profiles";

export function useNotificationCenter() {
  const { activeId } = useProfiles(),
    profile = activeId ?? "default";
  const [authed, setAuthed] = useState(() => !!currentAuthor());
  const [items, setItems] = useState<CenterNotif[]>([]);
  const [pending, setPending] = useState<PendingRequest[]>([]);
  const [unread, setUnread] = useState(0);
  const [loading, setLoading] = useState(false);
  const acRef = useRef<AbortController | null>(null);

  const [, setDismTick] = useState(0);

  useEffect(() => subscribeAuthor(() => setAuthed(!!currentAuthor())), []);
  useEffect(() => subscribeDismissed(() => setDismTick((t) => t + 1)), []);

  const refresh = useCallback(async () => {
    if (!currentAuthor()) {
      setItems([]);
      setPending([]);
      setUnread(0);
      return;
    }
    acRef.current?.abort();
    const ac = new AbortController();
    acRef.current = ac;
    setLoading(true);
    try {
      const state = await fetchNotificationState(ac.signal, Date.now(), windowIsActive(document));
      if (ac.signal.aborted) return;
      setItems(state.items);
      setUnread(state.unread);
      if (state.pending) setPending(state.pending);
    } catch {
      // A failed poll keeps what is shown; the next one tries again.
    } finally {
      if (!ac.signal.aborted) setLoading(false);
    }
  }, []);

  useEffect(() => {
    if (!authed) {
      setItems([]);
      setPending([]);
      setUnread(0);
      return;
    }
    forgetMissingPollRoute();
    forgetPollBackoff();
    let lastAt = 0;
    let stopped = false;
    let timer = 0;
    const run = () => {
      lastAt = Date.now();
      // Armed again once the poll has settled, so a 429's wait is known when the next is set.
      void refresh().finally(arm);
      arm();
    };
    // One timer for the whole hook; it is re-armed whenever the window gains or loses use,
    // so the interval always matches the window's current state.
    const arm = () => {
      if (stopped) return;
      window.clearTimeout(timer);
      timer = window.setTimeout(
        run,
        msUntilPollAllowed(lastAt, Date.now(), windowIsActive(document)),
      );
    };
    run();
    // Coming back to the window refreshes at once, but never inside the active interval.
    const onActivity = () => {
      if (windowIsActive(document) && msUntilPollAllowed(lastAt, Date.now(), true) === 0) run();
      else arm();
    };
    document.addEventListener("visibilitychange", onActivity);
    window.addEventListener("focus", onActivity);
    window.addEventListener("blur", arm);
    return () => {
      stopped = true;
      window.clearTimeout(timer);
      document.removeEventListener("visibilitychange", onActivity);
      window.removeEventListener("focus", onActivity);
      window.removeEventListener("blur", arm);
    };
  }, [authed, refresh]);

  const markRead = useCallback(async () => {
    if (!unread) return;
    setItems((prev) => prev.map((n) => ({ ...n, read: true })));
    setUnread(0);
    await markAllNotificationsRead();
  }, [unread]);

  const accept = useCallback(
    async (edgeId: string) => {
      setPending((prev) => prev.filter((p) => p.edgeId !== edgeId));
      await acceptFriend(edgeId).catch(() => {});
      void refresh();
    },
    [refresh],
  );

  const decline = useCallback(
    async (edgeId: string) => {
      setPending((prev) => prev.filter((p) => p.edgeId !== edgeId));
      await declineFriend(edgeId).catch(() => {});
      void refresh();
    },
    [refresh],
  );

  const dismiss = useCallback((id: string) => dismissNotifs([id]), []);

  const clearAll = useCallback(async () => {
    dismissNotifs(items.map((n) => n.id));
    await markRead();
  }, [items, markRead]);

  const visibleItems = items
    .filter((n) => !isDismissed(n.id) && n.kind !== "friend-request")
    .sort((a, b) => b.createdAt - a.createdAt);
  const unreadCount = visibleItems.filter((n) => !n.read).length;
  const badge = unreadCount + pending.length;

  useEffect(() => setUnreadCount(badge), [badge]);

  return {
    authed,
    profile,
    items: visibleItems,
    pending,
    unread: unreadCount,
    badge,
    loading,
    refresh,
    markRead,
    accept,
    decline,
    dismiss,
    clearAll,
  };
}
