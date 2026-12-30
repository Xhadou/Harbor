import { invoke } from "@tauri-apps/api/core";
import { useSyncExternalStore } from "react";
import { downloadsSnapshot, type DownloadItem } from "@/lib/download/downloads-store";
import type { UsageBook } from "./book";
import { noteLoads, takeWindowUses } from "./counted";
import {
  UsageMeter,
  type NativeUse,
  type Playing,
  type TorrentBase,
  type TorrentTraffic,
  type UseOwner,
} from "./meter";

const TAKE_MS = 15_000;
const WRITE_MS = 30_000;
const BASE_KEY = "harbor-internal.usage.torrents.v1";

function savedOwner(item: DownloadItem): UseOwner {
  return {
    kind: "download",
    title: item.metaId,
    named: { name: item.title, ...(item.poster ? { poster: item.poster } : {}) },
    ...(item.savedBy ? { profile: item.savedBy } : {}),
    ...(item.sourceRef?.resolution ? { quality: item.sourceRef.resolution } : {}),
  };
}

/** Also of downloads that were removed since: what they fetched last is still to be counted. */
const owners = new Map<string, UseOwner>();

function downloadOwner(id: string): UseOwner | null {
  const item = downloadsSnapshot().find((d) => d.id === id);
  if (item) owners.set(id, savedOwner(item));
  return owners.get(id) ?? null;
}

function torrentDownloadOwner(infoHash: string): UseOwner | null {
  const item = downloadsSnapshot().find((d) => d.torrentInfoHash?.toLowerCase() === infoHash);
  return item ? savedOwner(item) : null;
}

const meter = new UsageMeter({
  read: () => invoke<string | null>("usage_read"),
  write: (content) => invoke("usage_write", { content }),
  native: () => invoke<NativeUse[]>("usage_take"),
  window: takeWindowUses,
  torrents: () => invoke<TorrentTraffic[]>("torrent_engine_traffic"),
  download: downloadOwner,
  torrentDownload: torrentDownloadOwner,
  torrentBase: () => {
    try {
      return JSON.parse(sessionStorage.getItem(BASE_KEY) ?? "{}") as TorrentBase;
    } catch {
      return {};
    }
  },
  keepTorrentBase: (base) => {
    try {
      sessionStorage.setItem(BASE_KEY, JSON.stringify(base));
    } catch {
      /* counted twice after the page is loaded again, at worst */
    }
  },
  now: () => new Date(),
});

let started = false;
let nowPlaying = false;

const settle = () => meter.settle().catch(() => {});

async function writeDown(): Promise<void> {
  await settle();
  await meter.save().catch(() => {});
}

/** Only in the main window: the others share its native side, and would take its numbers. */
export function startUsage(): void {
  if (started || !("__TAURI_INTERNALS__" in window)) return;
  started = true;
  watchLoads();
  // A download may be over and removed between two looks.
  window.setInterval(() => {
    for (const item of downloadsSnapshot())
      if (item.status === "downloading") downloadOwner(item.id);
    void settle();
  }, TAKE_MS);
  window.setInterval(() => void meter.save().catch(() => {}), WRITE_MS);
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") void writeDown();
  });
  window.addEventListener("pagehide", () => void writeDown());
}

function watchLoads(): void {
  try {
    new PerformanceObserver((list) => noteLoads(list.getEntries(), nowPlaying)).observe({
      type: "resource",
      buffered: true,
    });
  } catch {
    /* This web view doesn't say. */
  }
}

export function setUsagePlaying(playing: Playing | null): void {
  if (!started) return;
  nowPlaying = playing !== null;
  meter.setPlaying(playing);
}

export function noteSecondsPlayed(seconds: number): void {
  if (started) meter.played(seconds);
}

/** Before the program ends. */
export function flushUsage(): Promise<void> {
  return started ? writeDown() : Promise.resolve();
}

export function resetUsage(): Promise<void> {
  return meter.reset();
}

export function forgetUsageOf(profile: string): void {
  if (started) void meter.forget(profile).catch(() => {});
}

/** The newest numbers, for the page that shows them. */
export function refreshUsage(): Promise<void> {
  return settle();
}

export function useUsageBook(): UsageBook | null {
  return useSyncExternalStore(
    meter.subscribe,
    () => meter.book,
    () => null,
  );
}
