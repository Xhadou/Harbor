import { useEffect } from "react";
import { subscribeActivity, type ActivityState } from "@/lib/discord/presence";
import { socialPatch } from "./client";
import { currentAuthor, isAccountOwnerProfile, subscribeAuthor } from "@/lib/theme-auth";
import { useSettings } from "@/lib/settings";
import { createPresenceGate } from "./presence-gate";
import { rateLimitDelayOf } from "./rate-limit";

const DEBOUNCE_MS = 2500;
const KEEPALIVE_CHECK_MS = 60000;

type WatchingPayload = {
  kind: "watching" | "party";
  title?: string;
  metaId?: string;
  metaType?: string;
  sub?: string;
  posterUrl?: string;
  partySize?: number;
  paused?: boolean;
  startedAt?: number;
  positionSec?: number;
  positionAt?: number;
  durationSec?: number;
};

let enabled = false;
let current: WatchingPayload | null = null;
let startedAt = 0;
const gate = createPresenceGate();
let debounceTimer: number | null = null;
let blockTimer: number | null = null;

function buildPayload(s: ActivityState): WatchingPayload | null {
  const partySize = s.party ? Math.max(1, s.party.size) : 0;
  if (s.playback) {
    const sub = s.playback.subtitle || (s.playback.year ? String(s.playback.year) : "");
    const dur = s.playback.durationSec > 0 ? Math.floor(s.playback.durationSec) : 0;
    return {
      kind: partySize ? "party" : "watching",
      title: s.playback.title.slice(0, 120),
      metaId: s.playback.metaId,
      metaType: s.playback.metaType,
      sub: sub ? sub.slice(0, 60) : undefined,
      posterUrl:
        s.playback.posterUrl && /^https:\/\//i.test(s.playback.posterUrl)
          ? s.playback.posterUrl.slice(0, 300)
          : undefined,
      partySize: partySize || undefined,
      paused: s.playback.paused || undefined,
      durationSec: dur || undefined,
      positionSec: dur ? Math.max(0, Math.floor(s.playback.positionSec)) : undefined,
      positionAt: dur ? Date.now() : undefined,
    };
  }
  if (partySize) return { kind: "party", partySize };
  return null;
}

async function push(payload: WatchingPayload | null): Promise<void> {
  if (!currentAuthor() || !isAccountOwnerProfile()) return;
  await socialPatch("/social/me/profile", { watching: payload });
}

function clearBlockTimer(): void {
  if (blockTimer != null) window.clearTimeout(blockTimer);
  blockTimer = null;
}

// While a 429 wait is running the gate refuses everything, and nothing else wakes the sender
// when playback has stopped. One timer sends whatever the state is once the wait is over.
function sendWhenUnblocked(): void {
  const wait = gate.blockedFor(Date.now());
  if (wait <= 0) return;
  clearBlockTimer();
  blockTimer = window.setTimeout(() => {
    blockTimer = null;
    if (currentAuthor()) send();
  }, wait);
}

function send(): void {
  const payload = current ? { ...current, startedAt: startedAt || undefined } : null;
  if (!gate.check(payload, Date.now())) {
    sendWhenUnblocked();
    return;
  }
  void push(payload).catch((error: unknown) => {
    gate.failed(rateLimitDelayOf(error) ?? undefined, Date.now());
    sendWhenUnblocked();
  });
}

function onActivity(s: ActivityState): void {
  const next = enabled ? buildPayload(s) : null;
  if (next && !current) startedAt = Date.now();
  if (!next) startedAt = 0;
  current = next;
  if (debounceTimer != null) window.clearTimeout(debounceTimer);
  debounceTimer = window.setTimeout(() => send(), DEBOUNCE_MS);
}

export function useWatchShare(): void {
  const { settings } = useSettings();
  const on = settings.shareWatchPresence;
  useEffect(() => {
    enabled = on;
    if (!on) {
      current = null;
      startedAt = 0;
      if (debounceTimer != null) window.clearTimeout(debounceTimer);
      send();
      return;
    }
    const offActivity = subscribeActivity(onActivity);
    const offAuthor = subscribeAuthor(() => {
      if (!currentAuthor()) clearBlockTimer();
    });
    const beat = window.setInterval(() => {
      if (current) send();
    }, KEEPALIVE_CHECK_MS);
    return () => {
      offActivity();
      offAuthor();
      clearBlockTimer();
      window.clearInterval(beat);
    };
  }, [on]);
}
