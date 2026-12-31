import { readResumeEntry, saveResumeBatch } from "@/lib/resume";
import { privateCwProfileId } from "@/lib/cw-profile";
import { holdResume, releaseResume } from "@/lib/player/resume-hold";
import { episodeFromVideoId, libraryGetOneStrict, type LibraryItem } from "@/lib/stremio";

// Same ratio that marks an episode watched (PLAYBACK_FINISH_RATIO), so anything still unwatched resumes.
const RESTART_THRESHOLD = 0.85;
const REMOTE_CACHE_TTL_MS = 30_000;
const MAX_CACHE_KEYS_PER_ACCOUNT = 24;
// A stored local resume is enough to start playback. A cold Stremio lookup
// should not hold the media open; a warm lookup still wins inside this budget.
const LOCAL_RESUME_REMOTE_BUDGET_MS = 500;
// With no place of its own the PC waits longer: starting a film over is worse than a short wait.
const UNKNOWN_RESUME_REMOTE_BUDGET_MS = 4000;

type ResumeIdentity = {
  metaId: string;
  authKey: string | null;
  imdbId: string | null;
  imdbVerified: boolean;
};

type ResolveStartArgs = ResumeIdentity & {
  season: number | undefined;
  episode: number | undefined;
  openingVid: string | null;
  finishRatio?: number;
};

type RemoteEntry = {
  at: number;
  promise: Promise<LibraryItem | null>;
  settled: boolean;
  failed: boolean;
};

const remoteByAccount = new Map<string, Map<string, RemoteEntry>>();

function lookupIds(identity: ResumeIdentity): string[] {
  const out: string[] = [];
  if (identity.metaId.startsWith("tt")) out.push(identity.metaId);
  else if (identity.imdbVerified && identity.imdbId?.startsWith("tt")) {
    out.push(identity.imdbId, identity.metaId);
  } else {
    out.push(identity.metaId);
  }
  return [...new Set(out)];
}

export function resumeLibraryGetOne(authKey: string, id: string): Promise<LibraryItem | null> {
  let account = remoteByAccount.get(authKey);
  if (!account) {
    account = new Map();
    remoteByAccount.set(authKey, account);
  }
  const now = Date.now();
  const cached = account.get(id);
  if (cached && now - cached.at < REMOTE_CACHE_TTL_MS) return cached.promise;
  const entry: RemoteEntry = {
    at: now,
    promise: Promise.resolve(null),
    settled: false,
    failed: false,
  };
  entry.promise = libraryGetOneStrict(authKey, id)
    .catch(() => {
      entry.failed = true;
      return null;
    })
    .finally(() => {
      entry.settled = true;
    });
  account.set(id, entry);
  while (account.size > MAX_CACHE_KEYS_PER_ACCOUNT) {
    const oldest = account.keys().next().value as string | undefined;
    if (!oldest) break;
    account.delete(oldest);
  }
  return entry.promise;
}

export function isResumeStartReady(identity: ResumeIdentity): boolean {
  if (privateCwProfileId()) return true;
  if (!identity.authKey) return true;
  const account = remoteByAccount.get(identity.authKey);
  if (!account) return false;
  const now = Date.now();
  return lookupIds(identity).every((id) => {
    const entry = account.get(id);
    return !!entry && entry.settled && now - entry.at < REMOTE_CACHE_TTL_MS;
  });
}

function remoteItems(identity: ResumeIdentity): Promise<Array<LibraryItem | null>> {
  if (!identity.authKey) return Promise.resolve([]);
  return Promise.all(lookupIds(identity).map((id) => resumeLibraryGetOne(identity.authKey!, id)));
}

export function prefetchResumeStart(identity: ResumeIdentity): void {
  if (privateCwProfileId()) return;
  if (!identity.authKey) return;
  void remoteItems(identity);
}

function remoteItemsWithin(
  promise: Promise<Array<LibraryItem | null>>,
  budgetMs: number,
): Promise<Array<LibraryItem | null> | null> {
  return new Promise((resolve) => {
    const timer = setTimeout(() => resolve(null), budgetMs);
    promise.then(
      (items) => {
        clearTimeout(timer);
        resolve(items);
      },
      () => {
        clearTimeout(timer);
        resolve(null);
      },
    );
  });
}

export async function resolveStartMs({
  metaId,
  season,
  episode,
  authKey,
  imdbId,
  imdbVerified,
  openingVid,
  finishRatio = RESTART_THRESHOLD,
}: ResolveStartArgs): Promise<{ ms: number; fromRemote: boolean; finished: boolean }> {
  const isEpisode = typeof season === "number" && typeof episode === "number";
  const own = readResumeEntry(metaId, season, episode);
  // A film opened from a TMDB catalog keeps its progress under its IMDb id once that is
  // known (use-resume-autosave, localProgressId); the newer of the two places wins.
  const twin =
    !isEpisode && imdbVerified && imdbId?.startsWith("tt") && imdbId !== metaId
      ? readResumeEntry(imdbId)
      : null;
  const localEntry = twin && (!own || twin.t > own.t) ? twin : own;
  const local = localEntry?.ms ?? 0;
  releaseResume(metaId, season, episode);
  if (!authKey || privateCwProfileId()) return { ms: local, fromRemote: false, finished: false };
  const matchesEpisode = (item: LibraryItem | null) => {
    if (!item) return false;
    if (typeof season !== "number" || typeof episode !== "number") return true;
    const vid = item.state?.video_id;
    if (openingVid && vid && vid === openingVid) return true;
    const fromVid = episodeFromVideoId(vid);
    const se = item.state?.season ?? fromVid?.season;
    const ep = item.state?.episode ?? fromVid?.episode;
    return se === season && ep === episode;
  };
  const lookup = remoteItems({ metaId, authKey, imdbId, imdbVerified });
  const remotes = await remoteItemsWithin(
    lookup,
    local > 0 ? LOCAL_RESUME_REMOTE_BUDGET_MS : UNKNOWN_RESUME_REMOTE_BUDGET_MS,
  );
  if (!remotes && local <= 0) {
    const answer = holdResume(metaId, season, episode);
    void lookup.then((items) => {
      const account = remoteByAccount.get(authKey);
      // A lookup that failed says nothing about the server's place, so the hold stays.
      const ids = lookupIds({ metaId, authKey, imdbId, imdbVerified });
      if (ids.some((id) => account?.get(id)?.failed)) return;
      const item = items.find((entry) => entry && matchesEpisode(entry));
      const ms = item?.state?.timeOffset ?? 0;
      const duration = item?.state?.duration ?? 0;
      answer(duration > 0 && ms / duration >= finishRatio ? 0 : ms);
    });
  }
  if (!remotes) {
    const pct = localEntry?.pct;
    return {
      ms: local,
      fromRemote: false,
      finished: typeof pct === "number" && pct >= finishRatio,
    };
  }
  for (const remote of remotes) {
    if (!remote || !matchesEpisode(remote)) continue;
    const remoteMs = remote.state?.timeOffset ?? 0;
    if (remoteMs <= 0) continue;
    const remoteDuration = remote.state?.duration ?? 0;
    const localPct = localEntry?.pct;
    const effectiveLocal =
      typeof localPct === "number" && Number.isFinite(localPct) && remoteDuration > 0
        ? localPct * remoteDuration
        : local;
    // Trackers can leave flaggedWatched set during a rewatch. Completion must
    // describe the selected progress, not an unrelated historical watched flag.
    const finishedAt = (ms: number) =>
      isEpisode && remoteDuration > 0 && ms / remoteDuration >= finishRatio;
    const rawMtime = remote.state?.lastWatched ?? (remote as { _mtime?: unknown })._mtime;
    const remoteMtime =
      typeof rawMtime === "number" ? rawMtime : Date.parse(String(rawMtime ?? ""));
    const useRemote =
      !localEntry ||
      (Number.isFinite(remoteMtime) ? remoteMtime > localEntry.t : remoteMs >= effectiveLocal);
    if (useRemote) {
      saveResumeBatch([
        {
          id: metaId,
          ms: remoteMs,
          season,
          episode,
          t: Number.isFinite(remoteMtime) ? remoteMtime : undefined,
        },
      ]);
      return { ms: remoteMs, fromRemote: true, finished: finishedAt(remoteMs) };
    }
    return { ms: effectiveLocal, fromRemote: false, finished: finishedAt(effectiveLocal) };
  }
  return { ms: local, fromRemote: false, finished: false };
}
