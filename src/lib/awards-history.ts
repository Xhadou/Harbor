import type { AwardCategory } from "./awards-catalog";
import type { AwardEntry, AwardType } from "./providers/wikidata";

export type CategoryWinner = {
  year: number;
  workTitle: string;
  recipients: string[];
  imdb?: string;
  nominees?: Array<{ title: string; imdb?: string }>;
};

export type CategoryHistory = {
  category: AwardCategory;
  entries: CategoryWinner[];
};

type RawEntry = {
  year: number;
  title: string | null;
  recipients: string[];
  won?: boolean;
  imdb?: string;
};

type RawData = Record<string, Record<string, { name: string; entries: RawEntry[] }>>;

// data/awards.json is 4.2 MB (2.3 MB as built), so nothing at launch may import it. The app
// asks for it once the first screen is up, and whatever cannot be right without it asks
// sooner; all of them share one load. Until it is in, every reader below answers as if there
// were no awards, and components hear of its arrival through use-bundled-awards.
let data: RawData = {};
let version = 0;
let failed = false;
let loading: Promise<boolean> | null = null;
const listeners = new Set<() => void>();

const FIRST_RETRY_MS = 5_000;
const LONGEST_RETRY_MS = 5 * 60_000;
let retryMs = FIRST_RETRY_MS;
let retry: ReturnType<typeof setTimeout> | undefined;

/** 0 until the table is in. */
export function bundledAwardsVersion(): number {
  return version;
}

/** Whether there is nothing to wait for: the table is in, or it could not be read for now. */
export function bundledAwardsSettled(): boolean {
  return version > 0 || failed;
}

export function subscribeBundledAwards(fn: () => void): () => void {
  listeners.add(fn);
  return () => listeners.delete(fn);
}

const readTable = (): Promise<unknown> =>
  import("@/data/awards.json").then((module) => module.default);

/**
 * Loads the table unless it is in or on its way, and says whether it is in. A failure is not
 * an answer about awards: it is tried again by whoever asks next, and by itself after a while.
 */
export function loadBundledAwards(read = readTable): Promise<boolean> {
  if (version > 0) return Promise.resolve(true);
  if (loading) return loading;
  clearTimeout(retry);
  loading = (async () => {
    try {
      const table = (await read()) as RawData;
      titleIndex = await buildTitleIndex(table);
      data = table;
      version += 1;
      return true;
    } catch {
      failed = true;
      retry = setTimeout(() => void loadBundledAwards(read), retryMs);
      retryMs = Math.min(retryMs * 2, LONGEST_RETRY_MS);
      return false;
    } finally {
      loading = null;
      for (const fn of listeners) fn();
    }
  })();
  return loading;
}

export function readAwardHistory(
  awardType: AwardType,
  categories: AwardCategory[],
): CategoryHistory[] {
  const bucket = data[awardType] ?? {};
  return categories
    .map((cat) => {
      const raw = bucket[cat.key];
      if (!raw) return null;
      const nomineesByYear = new Map<number, Array<{ title: string; imdb?: string }>>();
      for (const e of raw.entries) {
        if (e.won !== false || !e.title) continue;
        const list = nomineesByYear.get(e.year) ?? [];
        list.push({ title: e.title, imdb: e.imdb });
        nomineesByYear.set(e.year, list);
      }
      const entries: CategoryWinner[] = raw.entries
        .filter((e) => e.won !== false)
        .filter((e) => e.title || e.recipients.length > 0)
        .map((e) => ({
          year: e.year,
          workTitle: e.title ?? e.recipients[0] ?? "",
          recipients: e.recipients,
          imdb: e.imdb,
          nominees: nomineesByYear.get(e.year),
        }))
        .filter((e) => e.workTitle.length > 0);
      return { category: cat, entries };
    })
    .filter((g): g is CategoryHistory => g !== null && g.entries.length > 0);
}

const BUNDLED_AWARD_NAME: Partial<Record<AwardType, string>> = {
  oscar: "Academy Award",
  bafta: "BAFTA Award",
  golden_globe: "Golden Globe Award",
  emmy: "Primetime Emmy Award",
  sag: "Screen Actors Guild Award",
  critics_choice: "Critics' Choice Award",
  cannes: "Cannes Film Festival",
  venice: "Venice Film Festival",
  berlin: "Berlin International Film Festival",
  bafta_tv: "BAFTA Television Award",
  annie: "Annie Award",
  spirit: "Independent Spirit Award",
  saturn: "Saturn Award",
  cesar: "César Award",
  goya: "Goya Award",
  blue_dragon: "Blue Dragon Film Award",
  baeksang: "Baeksang Arts Award",
  bifa: "British Independent Film Award",
};

function normTitle(s: string): string {
  return s
    .normalize("NFKD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

let titleIndex = new Map<string, AwardEntry[]>();

const SLICE_MS = 6;

/** Over 16,000 entries: in slices, so that a page in use never waits for all of them. */
async function buildTitleIndex(table: RawData): Promise<Map<string, AwardEntry[]>> {
  const idx = new Map<string, AwardEntry[]>();
  let sliceEnd = performance.now() + SLICE_MS;
  for (const [type, cats] of Object.entries(table)) {
    const at = type as AwardType;
    const prefix = BUNDLED_AWARD_NAME[at] ?? "Award";
    for (const cat of Object.values(cats)) {
      for (const e of cat.entries) {
        if (!e.title) continue;
        const key = normTitle(e.title);
        const list = idx.get(key) ?? [];
        list.push({
          type: at,
          awardName: `${prefix}: ${cat.name}`,
          category: cat.name,
          year: e.year,
          result: e.won === false ? "nominated" : "won",
          workTitle: e.title,
          workImdb: e.imdb,
          recipients: e.recipients.length > 0 ? e.recipients : undefined,
        });
        idx.set(key, list);
      }
      if (performance.now() < sliceEnd) continue;
      await new Promise((resolve) => setTimeout(resolve, 0));
      sliceEnd = performance.now() + SLICE_MS;
    }
  }
  return idx;
}

export function bundledAwardsForTitle(title: string | undefined, year?: number): AwardEntry[] {
  if (!title) return [];
  const hits = titleIndex.get(normTitle(title)) ?? [];
  if (year == null) return hits;
  return hits.filter((e) => typeof e.year !== "number" || Math.abs(e.year - year) <= 1);
}

export function mergeBundledAwards(
  live: AwardEntry[] | null | undefined,
  title: string | undefined,
  year?: number,
): AwardEntry[] {
  const liveList = live ?? [];
  const bundled = bundledAwardsForTitle(title, year);
  if (bundled.length === 0) return liveList;
  const liveTypes = new Set(liveList.map((e) => e.type));
  const extra = bundled.filter((b) => !liveTypes.has(b.type));
  return extra.length > 0 ? [...liveList, ...extra] : liveList;
}

let personIndex: Map<string, AwardEntry[]> | null = null;

function buildPersonIndex(): Map<string, AwardEntry[]> {
  const idx = new Map<string, AwardEntry[]>();
  for (const [type, cats] of Object.entries(data)) {
    const at = type as AwardType;
    const prefix = BUNDLED_AWARD_NAME[at] ?? "Award";
    for (const cat of Object.values(cats)) {
      for (const e of cat.entries) {
        for (const r of e.recipients) {
          const key = normTitle(r);
          if (!key) continue;
          const list = idx.get(key) ?? [];
          list.push({
            type: at,
            awardName: `${prefix}: ${cat.name}`,
            category: cat.name,
            year: e.year,
            result: e.won === false ? "nominated" : "won",
            workTitle: e.title ?? undefined,
            workImdb: e.imdb,
            recipient: r,
            recipients: [r],
          });
          idx.set(key, list);
        }
      }
    }
  }
  return idx;
}

export function bundledAwardsForPerson(name: string | undefined): AwardEntry[] {
  if (!name || version === 0) return [];
  if (!personIndex) personIndex = buildPersonIndex();
  return personIndex.get(normTitle(name)) ?? [];
}

const CATEGORY_STOPWORDS = new Set([
  "outstanding",
  "performance",
  "by",
  "a",
  "an",
  "the",
  "in",
  "of",
  "for",
  "role",
  "award",
  "awards",
  "best",
  "achievement",
  "motion",
  "picture",
  "television",
  "tv",
  "miniseries",
  "series",
  "mini",
  "and",
  "or",
  "at",
  "as",
  "to",
]);

function normCategoryKey(s: string): string {
  return s
    .toLowerCase()
    .replace(/mini[\s-]?series/g, " ")
    .replace(/[^a-z0-9]+/g, " ")
    .split(" ")
    .filter((w) => w && !CATEGORY_STOPWORDS.has(w))
    .join(" ")
    .trim();
}

export function dedupePersonAwards(entries: AwardEntry[]): AwardEntry[] {
  const best = new Map<string, AwardEntry>();
  const order: string[] = [];
  for (const e of entries) {
    const work = normTitle(e.workTitle ?? e.recipient ?? "");
    const key = `${e.type}|${work}|${normCategoryKey(e.category ?? "")}|${e.year ?? ""}`;
    const prev = best.get(key);
    if (!prev) {
      best.set(key, e);
      order.push(key);
      continue;
    }
    const prevWon = prev.result === "won" ? 1 : 0;
    const curWon = e.result === "won" ? 1 : 0;
    const take = curWon !== prevWon ? curWon > prevWon : (e.year ?? 0) > (prev.year ?? 0);
    const base = take ? e : prev;
    const other = take ? prev : e;
    best.set(key, {
      ...base,
      workImdb: base.workImdb ?? other.workImdb,
      workTitle: base.workTitle ?? other.workTitle,
    });
  }
  return order.map((k) => best.get(k)!);
}

export function mergeBundledPersonAwards(
  live: AwardEntry[] | null | undefined,
  name: string | undefined,
): AwardEntry[] {
  const liveList = live ?? [];
  const bundled = bundledAwardsForPerson(name);
  const k3 = (e: AwardEntry) =>
    `${e.type}|${normTitle(e.workTitle ?? e.recipient ?? "")}|${normCategoryKey(e.category ?? "")}`;
  const liveImdb = new Map<string, string>();
  for (const e of liveList) {
    const k = k3(e);
    if (e.workImdb && !liveImdb.has(k)) liveImdb.set(k, e.workImdb);
  }
  const enriched = bundled.map((b) => {
    const imdb = liveImdb.get(k3(b));
    return imdb && !b.workImdb ? { ...b, workImdb: imdb } : b;
  });
  const bundledKeys = new Set(bundled.map(k3));
  const liveExtra = liveList.filter((e) => !bundledKeys.has(k3(e)));
  return dedupePersonAwards([...enriched, ...liveExtra]);
}
