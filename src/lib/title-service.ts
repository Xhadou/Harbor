import type { Meta } from "@/lib/cinemeta";
import { HARBOR_API_BASE } from "@/lib/config/endpoints";
import { safeFetch } from "@/lib/safe-fetch";

/**
 * Harbor's own title service, and Cinemeta behind it for the one question the service can't
 * answer. Both speak the same format. Whoever asks for a title, a list or a search goes through
 * here; an installed Cinemeta add-on's own rows don't.
 */
const SERVICE = `${HARBOR_API_BASE}/titles`;
const CINEMETA = "https://v3-cinemeta.strem.io";
const WAIT_MS = 5_000;
const PAUSE_MS = 10 * 60_000;

export type TitleKind = "movie" | "series";
export type ListQuery = { genre?: string; skip?: number; search?: string };

let pausedUntil = 0;

async function read<T>(url: string, signal: AbortSignal): Promise<T> {
  const res = await safeFetch(url, { signal });
  if (res.status !== 200) throw new Error(`status ${res.status}`);
  return (await res.json()) as T;
}

type Heard<T> = { answer: T | null; failed: boolean };

async function askService<T>(path: string): Promise<Heard<T>> {
  if (Date.now() < pausedUntil) return { answer: null, failed: false };
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => {
    timer = setTimeout(() => {
      reject(new Error("no answer in time"));
      controller.abort();
    }, WAIT_MS);
  });
  try {
    const answer = await Promise.race([read<T>(`${SERVICE}${path}`, controller.signal), late]);
    return { answer, failed: false };
  } catch {
    return { answer: null, failed: true };
  } finally {
    clearTimeout(timer);
  }
}

/**
 * Called once Cinemeta has answered what the service failed at. With both silent it is this
 * device's connection, and says nothing of the service.
 */
function leaveAlone(own: Heard<unknown>): void {
  if (own.failed) pausedUntil = Date.now() + PAUSE_MS;
}

function listPath(type: TitleKind, { genre, skip = 0, search }: ListQuery): string {
  const extra: string[] = [];
  if (search) extra.push(`search=${encodeURIComponent(search)}`);
  if (genre) extra.push(`genre=${encodeURIComponent(genre)}`);
  if (skip > 0) extra.push(`skip=${skip}`);
  return `/catalog/${type}/top${extra.length > 0 ? `/${extra.join("&")}` : ""}.json`;
}

/** Rejects only when Cinemeta was needed and can't be reached. */
export async function titleList(type: TitleKind, query: ListQuery = {}): Promise<Meta[]> {
  const path = listPath(type, query);
  const own = await askService<{ metas?: Meta[] }>(path);
  const metas = own.answer?.metas;
  // An empty later page is the end of the list; an empty first one may only mean it has no such list.
  if (Array.isArray(metas) && (metas.length > 0 || (query.skip ?? 0) > 0)) return metas;
  const res = await safeFetch(`${CINEMETA}${path}`);
  if (!res.ok) return [];
  const json = (await res.json()) as { metas?: Meta[] };
  leaveAlone(own);
  return Array.isArray(json?.metas) ? json.metas : [];
}

/** `settled` is false when there was no real answer, so nothing may be remembered of it. */
type TitleAnswer = { meta: Meta | null; settled: boolean };

export async function titleMeta(type: TitleKind, id: string): Promise<TitleAnswer> {
  const path = metaPath(type, id);
  const own = await askService<{ meta?: Meta | null }>(path);
  if (own.answer?.meta) return { meta: own.answer.meta, settled: true };
  const theirs = await cinemetaMeta(path);
  if (theirs.answered) leaveAlone(own);
  return theirs;
}

/**
 * For what every card of a page asks on its own: Cinemeta first. The service signs people in
 * too, and shares its free requests with that, so it is left for when Cinemeta fails.
 */
export async function titleMetaForCard(type: TitleKind, id: string): Promise<TitleAnswer> {
  const path = metaPath(type, id);
  const theirs = await cinemetaMeta(path).catch(() => null);
  if (theirs?.answered) return theirs;
  const own = await askService<{ meta?: Meta | null }>(path);
  if (own.answer?.meta) return { meta: own.answer.meta, settled: true };
  return theirs ?? { meta: null, settled: false };
}

function metaPath(type: TitleKind, id: string): string {
  return `/meta/${type}/${id}.json`;
}

async function cinemetaMeta(path: string): Promise<TitleAnswer & { answered: boolean }> {
  const res = await safeFetch(`${CINEMETA}${path}`);
  if (!res.ok) {
    const settled = res.status >= 400 && res.status < 500 && res.status !== 429;
    return { meta: null, settled, answered: false };
  }
  const json = (await res.json()) as { meta?: Meta | null };
  return { meta: json?.meta ?? null, settled: true, answered: true };
}
