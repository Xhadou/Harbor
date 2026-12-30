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

/** Null when it has no answer; then it is left alone for ten minutes. */
async function askService<T>(path: string): Promise<T | null> {
  if (Date.now() < pausedUntil) return null;
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => {
    timer = setTimeout(() => {
      reject(new Error("no answer in time"));
      controller.abort();
    }, WAIT_MS);
  });
  try {
    return await Promise.race([read<T>(`${SERVICE}${path}`, controller.signal), late]);
  } catch {
    pausedUntil = Date.now() + PAUSE_MS;
    return null;
  } finally {
    clearTimeout(timer);
  }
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
  // An empty later page is the end of the list; an empty first one may only mean it has no such list.
  if (Array.isArray(own?.metas) && (own.metas.length > 0 || (query.skip ?? 0) > 0)) {
    return own.metas;
  }
  const res = await safeFetch(`${CINEMETA}${path}`);
  if (!res.ok) return [];
  const json = (await res.json()) as { metas?: Meta[] };
  return Array.isArray(json?.metas) ? json.metas : [];
}

/** `settled` is false when there was no real answer, so nothing may be remembered of it. */
export async function titleMeta(
  type: TitleKind,
  id: string,
): Promise<{ meta: Meta | null; settled: boolean }> {
  const path = `/meta/${type}/${id}.json`;
  const own = await askService<{ meta?: Meta | null }>(path);
  if (own?.meta) return { meta: own.meta, settled: true };
  const res = await safeFetch(`${CINEMETA}${path}`);
  if (!res.ok) {
    return { meta: null, settled: res.status >= 400 && res.status < 500 && res.status !== 429 };
  }
  const json = (await res.json()) as { meta?: Meta | null };
  return { meta: json?.meta ?? null, settled: true };
}
