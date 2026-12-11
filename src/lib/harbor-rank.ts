import { evictLocalPrefix, idbCacheGet } from "@/lib/idb-cache";
import type { KnownForEntry } from "./rankings";

export type RankSource =
  | "harbor"
  | "trending"
  | "rising"
  | "contenders"
  | "tmdb"
  | "imdb"
  | "consensus";

export type PeopleDept = "Acting" | "Directing" | "Production" | "Writing";

export type ScoreComponents = {
  quality: number;
  acclaim: number;
  awards: number;
  roles: number;
};

export type TopTitle = {
  metaId: string;
  tmdbId?: number | null;
  mediaType?: string | null;
  title: string;
  year: number | null;
  role: "Lead" | "Director" | "Supporting" | "Producer" | "Writer";
  rating: number | null;
  votes: number | null;
  awardWinner: boolean;
  awardType?: string | null;
  posterPath: string | null;
};

export type PersonAward = { type: string; wins: number };

export type HarborRankExplanation = {
  id: number;
  rank: number;
  name: string;
  profilePath: string | null;
  department: PeopleDept;
  country: string | null;
  score: number | null;
  components: ScoreComponents;
  modifier: number;
  acclaimedCount8: number;
  acclaimedCount9: number;
  majorAwardWins: number;
  majorAwardNoms: number;
  leadRoles: number;
  avgRating: number | null;
  ratedTitles: number;
  localTitles?: number;
  awardsDataMissing: boolean;
  topTitles: TopTitle[];
  stills?: string[];
  awards?: PersonAward[];
  genres?: string[];
  genreScores?: Record<string, number>;
};

export type PersonRankEntry = {
  id: number;
  rank: number;
  name: string;
  profilePath: string | null;
  department: PeopleDept;
  knownFor?: KnownForEntry[];
  blendSources?: RankSource[];
  delta?: number | null;
  previousRank?: number | null;
  stills?: string[];
  genres?: string[];
  genreScores?: Record<string, number>;
  country?: string | null;
};

export type FeaturedListRef = { key: string; title: string; file: string };

export type FeaturedPerson = {
  id: number;
  rank: number;
  name: string;
  profilePath: string | null;
  department: PeopleDept;
  deathday?: string | null;
  knownFor?: KnownForEntry[];
};

export type RankManifest = {
  computedAt: number;
  sources: RankSource[];
  departments: PeopleDept[];
  featured?: FeaturedListRef[];
  countries: Array<{
    iso: string;
    name: string;
    code?: string | null;
    depts?: Partial<Record<PeopleDept, number>>;
    file?: boolean;
    enough?: boolean;
  }>;
};

export type RankListResult =
  | { source: "harbor"; list: HarborRankExplanation[] }
  | { source: Exclude<RankSource, "harbor">; list: PersonRankEntry[] };

export const HARBOR_RANK_WEIGHTS: ScoreComponents = {
  quality: 0.3,
  acclaim: 0.34,
  awards: 0.24,
  roles: 0.12,
};

// The rankings were published by a Harbor service that no longer runs. Only the snapshots saved
// on this device are read; nothing is requested.
const MANIFEST_KEY = "harbor.rank.manifest.v1";

evictLocalPrefix("harbor.rank.", (key) => key === MANIFEST_KEY);

function listKey(source: RankSource, dept: PeopleDept, country: string | null): string {
  return `${source}:${dept}:${country ?? "all"}`;
}

function snapshotKey(source: RankSource, dept: PeopleDept, country: string | null): string {
  return `harbor.rank.${listKey(source, dept, country)}.v1`;
}

type MemEntry = { at: number; result: RankListResult };

const listMem = new Map<string, MemEntry>();

function readManifestSnapshot(): RankManifest | null {
  try {
    const raw = localStorage.getItem(MANIFEST_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as { at: number; manifest: RankManifest };
    if (!parsed?.manifest?.sources) return null;
    return parsed.manifest;
  } catch {
    return null;
  }
}

export async function fetchRankManifest(): Promise<RankManifest | null> {
  return readManifestSnapshot();
}

export async function fetchFeaturedPeople(_file: string): Promise<FeaturedPerson[]> {
  return [];
}

export function peekRankSnapshot(
  source: RankSource,
  dept: PeopleDept,
  country: string | null,
): RankListResult | null {
  const key = listKey(source, dept, country);
  const mem = listMem.get(key);
  if (mem) return mem.result;
  void warmRankSnapshot(source, dept, country);
  return null;
}

const warming = new Set<string>();

function warmRankSnapshot(source: RankSource, dept: PeopleDept, country: string | null): void {
  const key = listKey(source, dept, country);
  if (listMem.has(key) || warming.has(key)) return;
  warming.add(key);
  void idbCacheGet(snapshotKey(source, dept, country))
    .then((entry) => {
      const result = (entry?.data as RankListResult | undefined) ?? null;
      if (result?.list && !listMem.has(key)) listMem.set(key, { at: entry!.at, result });
    })
    .finally(() => warming.delete(key));
}

export async function fetchRankList(
  source: RankSource,
  dept: PeopleDept,
  country: string | null,
): Promise<RankListResult | null> {
  const key = listKey(source, dept, country);
  const mem = listMem.get(key);
  if (mem) return mem.result;
  const entry = await idbCacheGet(snapshotKey(source, dept, country)).catch(() => null);
  const result = (entry?.data as RankListResult | undefined) ?? null;
  if (!result?.list) return null;
  if (!listMem.has(key)) listMem.set(key, { at: entry!.at, result });
  return result;
}
