import { useSyncExternalStore } from "react";
import type { AwardSourceId, AwardWin } from "@/lib/anime-awards";

type MasterIds = {
  imdb?: string;
  tmdb?: number;
  kitsu?: number;
  mal?: number;
  anilist?: number;
  anidb?: number;
};

type MasterWin = {
  source: AwardSourceId;
  year: number;
  categoryKey: string;
  categoryName: string;
  isAOTY: boolean;
};

type MasterEntry = { title: string; ids: MasterIds | null; wins: MasterWin[] };
type Master = { updatedAt?: string; entries?: MasterEntry[] };

let idIndex: Map<string, AwardWin[]> | null = null;
let loading: Promise<void> | null = null;
let version = 0;
const listeners = new Set<() => void>();

function idForms(ids: MasterIds): string[] {
  const out: string[] = [];
  if (ids.imdb) out.push(ids.imdb);
  if (ids.tmdb != null) out.push(`tmdb:tv:${ids.tmdb}`, `tmdb:movie:${ids.tmdb}`);
  if (ids.kitsu != null) out.push(`kitsu:${ids.kitsu}`);
  if (ids.mal != null) out.push(`mal:${ids.mal}`);
  if (ids.anilist != null) out.push(`anilist:${ids.anilist}`);
  if (ids.anidb != null) out.push(`anidb:${ids.anidb}`);
  return out;
}

function build(master: Master | null): Map<string, AwardWin[]> {
  const idx = new Map<string, AwardWin[]>();
  for (const e of master?.entries ?? []) {
    if (!e.ids) continue;
    const wins: AwardWin[] = e.wins.map((w) => ({
      source: w.source,
      year: w.year,
      categoryKey: w.categoryKey,
      categoryName: w.categoryName,
      title: e.title,
      isAOTY: w.isAOTY,
    }));
    for (const form of idForms(e.ids)) {
      const arr = idx.get(form);
      if (arr) arr.push(...wins);
      else idx.set(form, [...wins]);
    }
  }
  return idx;
}

// The award list came from a Harbor service that no longer runs, so the index is built empty and
// no award badges show, as when that list could not be fetched.
async function load(): Promise<void> {
  idIndex = build(null);
  version += 1;
  for (const l of listeners) l();
}

export function ensureAwardMaster(): Promise<void> {
  if (idIndex) return Promise.resolve();
  if (!loading) loading = load();
  return loading;
}

export function peekAwardWinsById(id: string | undefined | null): AwardWin[] | null {
  if (!id || !idIndex) return null;
  return idIndex.get(id) ?? null;
}

export function useAwardMasterVersion(): number {
  return useSyncExternalStore(
    (cb) => {
      listeners.add(cb);
      return () => listeners.delete(cb);
    },
    () => version,
  );
}
