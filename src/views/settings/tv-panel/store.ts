import { useSyncExternalStore } from "react";
import { flushSyncNow } from "@/lib/profile-sync/scheduler";
import { pushConfigToPairedHarbors } from "@/components/play-on-send";
import type { TvDoc, TvValue, TvWire } from "./model";

export type TvWireName = TvWire;

export type TvBundle = {
  settings: TvDoc;
  playerlayout: TvDoc;
};

const LS = "harbor.tvsettings.v1.";
const EMPTY: TvBundle = { settings: {}, playerlayout: {} };

const cache = new Map<string, TvBundle>();
const subs = new Set<() => void>();

const TV_WIRES: TvWire[] = ["settings", "playerlayout"];

export function tvSyncReady(): boolean {
  return tvWiresBlocked().length === 0;
}

function slot(profileId: string): string {
  return LS + (profileId || "default");
}

function coerceDoc(raw: unknown): TvDoc {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const out: TvDoc = {};
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    if (typeof v === "boolean" || typeof v === "string") out[k] = v;
    else if (Array.isArray(v) && v.every((e) => typeof e === "string")) out[k] = v as string[];
  }
  return out;
}

function load(profileId: string): TvBundle {
  const held = cache.get(profileId);
  if (held) return held;
  let parsed: TvBundle = EMPTY;
  try {
    const raw = JSON.parse(localStorage.getItem(slot(profileId)) ?? "null");
    if (raw && typeof raw === "object") {
      parsed = {
        settings: coerceDoc((raw as Record<string, unknown>).settings),
        playerlayout: coerceDoc((raw as Record<string, unknown>).playerlayout),
      };
    }
  } catch {
    parsed = EMPTY;
  }
  cache.set(profileId, parsed);
  return parsed;
}

function commit(profileId: string, next: TvBundle): void {
  cache.set(profileId, next);
  try {
    localStorage.setItem(slot(profileId), JSON.stringify(next));
  } catch {}
  for (const fn of subs) fn();
}

function send(profileId: string): void {
  void pushConfigToPairedHarbors(load(profileId));
}

export function writeTvSettings(profileId: string, patch: TvDoc): void {
  const held = load(profileId);
  commit(profileId, { ...held, settings: { ...held.settings, ...patch } });
  send(profileId);
}

export function writeTvLayout(profileId: string, patch: TvDoc): void {
  const held = load(profileId);
  commit(profileId, { ...held, playerlayout: { ...held.playerlayout, ...patch } });
  send(profileId);
}

export function writeTvValue(profileId: string, wire: TvWire, key: string, value: TvValue): void {
  if (wire === "playerlayout") writeTvLayout(profileId, { [key]: value });
  else writeTvSettings(profileId, { [key]: value });
}

export function pushTvNow(): void {
  flushSyncNow();
}

function subscribe(cb: () => void): () => void {
  subs.add(cb);
  return () => {
    subs.delete(cb);
  };
}

export function useTvBundle(profileId: string): TvBundle {
  return useSyncExternalStore(
    subscribe,
    () => load(profileId),
    () => EMPTY,
  );
}

/**
 * What this page can't send through the account: all of it. The TV app reads the profile's own
 * settings, and this page's copy of them holds neither numbers nor groups, so it must never answer
 * for the `settings` section. What is set here stays on this computer. It is offered to paired
 * Harbors on this network as `setConfig`, which nothing in Harbor takes in.
 */
export function tvWiresBlocked(): TvWire[] {
  return TV_WIRES;
}
