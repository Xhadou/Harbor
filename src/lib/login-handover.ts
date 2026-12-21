import { withoutStremioLogin } from "./cw-profile";
import { inheritLocalCw, listLocalCw, type LocalCwEntry } from "./local-cw";
import { inheritResume } from "./resume";
import { libraryGetOneStrict, type LibraryItem } from "./stremio";
import { cloudLibraryPut } from "./stremio-write-queue";

const AUTH_PREFIX = "harbor.auth.";

/** Kept under the profile that holds the login, for everyone on it. */
const LOGIN_STORES = [
  "harbor.installed-addons.",
  "harbor.addons.disabled.",
  "harbor.watchlist.aggregate.v1.",
  "harbor.stremio.freshwatched.v1.",
  "harbor.playback-history.v1.",
];

/** Kept there too, unless each profile's library is separate: then the heir has its own. */
const SHARED_MARKS = [
  "harbor.watchlist.v1.",
  "harbor.moviewatched.v1.",
  "harbor.moviewatched.at.v1.",
  "harbor.watchedFlag.v1.",
  "harbor.manualwatched.v1.",
  "harbor.manualunwatched.v1.",
  "harbor.manualwatched.meta.v1.",
  "harbor.manualwatched.at.v1.",
  "harbor.manualunwatched.at.v1.",
  "harbor.watchevents.v1.",
];

/**
 * `heir` takes over the Stremio login `from` holds, before `from` is deleted: the sign-in, what
 * this device keeps for everyone on it, and the login's Continue Watching and resume positions,
 * where the heir's own win. Call while both profiles are still on the roster and linked as they
 * were. `replace` is off when another device deleted the profile: a sign-in the heir already
 * has came from there, and is the right one.
 */
export function inheritLogin(from: string, heir: string, replace = true): void {
  const session = localStorage.getItem(AUTH_PREFIX + from);
  if (session && (replace || !localStorage.getItem(AUTH_PREFIX + heir)))
    localStorage.setItem(AUTH_PREFIX + heir, session);
  for (const prefix of [...LOGIN_STORES, ...SHARED_MARKS]) {
    const value = localStorage.getItem(prefix + from);
    if (value == null) continue;
    if (LOGIN_STORES.includes(prefix) || localStorage.getItem(prefix + heir) == null)
      localStorage.setItem(prefix + heir, value);
  }
  // Without a session there is no login to take over, and what `from` watched is its own.
  if (!session && withoutStremioLogin(from)) return;
  inheritLocalCw(from, heir);
  inheritResume(from, heir);
}

/** The titles a profile keeping its progress apart is part-way through that the cloud can hold. */
export function progressToShare(profileId: string): LocalCwEntry[] {
  return listLocalCw(true, profileId).filter((e) => e.id.startsWith("tt") && e.positionMs > 0);
}

/**
 * Puts progress a profile kept apart on the Stremio login it now holds, where every device
 * reads it from. A title already there keeps everything but the place in it. What can't be
 * sent now is queued (stremio-write-queue.ts).
 *
 * `onlyNewer` leaves a title alone whose place in the cloud is as recent or later. Answers
 * whether every title could be read, so the caller can try the rest again.
 */
export async function shareProgress(
  authKey: string,
  entries: readonly LocalCwEntry[],
  onlyNewer = false,
): Promise<boolean> {
  let read = true;
  for (const e of [...entries].sort((a, b) => a.t - b.t)) {
    const base = await libraryGetOneStrict(authKey, e.id).catch(() => undefined);
    // Unread is not absent: writing over it could drop the title from the library.
    if (base === undefined) {
      read = false;
      continue;
    }
    if (onlyNewer && base && Date.parse(String(base.state?.lastWatched ?? "")) >= e.t) continue;
    await cloudLibraryPut(authKey, progressItem(e, base, new Date().toISOString()));
  }
  return read;
}

export function progressItem(e: LocalCwEntry, base: LibraryItem | null, now: string): LibraryItem {
  const removed = base?.removed ?? true;
  const episode = e.season != null && e.episode != null ? `${e.id}:${e.season}:${e.episode}` : e.id;
  return {
    ...(base ?? {
      _id: e.id,
      type: e.type,
      name: e.name,
      poster: e.poster ?? null,
      posterShape: "poster",
      _ctime: now,
    }),
    removed,
    // Out of the library but in Continue Watching, as playback leaves it (use-stremio-sync.ts).
    temp: removed || base?.temp === true,
    _mtime: now,
    state: {
      overallTimeWatched: 0,
      timesWatched: 0,
      watched: null,
      lastVidReleased: null,
      noNotif: false,
      ...base?.state,
      flaggedWatched: 0,
      lastWatched: new Date(e.t).toISOString(),
      timeOffset: e.positionMs,
      timeWatched: e.positionMs,
      duration: e.durationMs,
      video_id: e.videoId ?? episode,
    },
  } as unknown as LibraryItem;
}
