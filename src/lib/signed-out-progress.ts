import {
  keepsProgressApart,
  profileLogin,
  RESUME_OWNER_KEY,
  resumeStore,
  withoutStremioLogin,
} from "./cw-profile";
import { loginHolder, primaryLoginHolder, type LoginProfile } from "./shared-login";
import { setItemWithRecovery } from "./storage-recovery";

/**
 * A profile with no Stremio login keeps its progress in its own stores, the ones that travel
 * over the Harbor account (layout-sync/private-sections.ts). With a login it reads the
 * login's lists instead. This carries what this device holds across that line, both ways.
 */
const SHARED_CW = "harbor.localcw.v1.";
const LEGACY_CW = "harbor.localcw.v1";
const PRIVATE_CW = "harbor.localcw.private.v1.";
const SHARED_RESUME = "harbor.resume";
const PRIVATE_RESUME = "harbor.resume.private.v1.";
const SHARED_DISMISSED = "harbor.cw.dismissed.v1";
const PRIVATE_DISMISSED = "harbor.cw.dismissed.private.v1.";
const SHADOW = "harbor.sync.shadow.";
const MOVED_KEY = "harbor.signedout.moved.v1";

type Entries = Record<string, unknown>;

function read(key: string): Entries {
  try {
    const raw = JSON.parse(localStorage.getItem(key) ?? "null") as unknown;
    if (Array.isArray(raw)) {
      // The oldest dismissals were a plain list of ids.
      const now = Date.now();
      return Object.fromEntries(raw.filter((id) => typeof id === "string").map((id) => [id, now]));
    }
    return raw && typeof raw === "object" ? { ...(raw as Entries) } : {};
  } catch {
    return {};
  }
}

const timeOf = (v: unknown): number => {
  const t = typeof v === "number" ? v : (v as { t?: unknown } | null)?.t;
  return typeof t === "number" ? t : 0;
};

/** Adds `from` to the list at `key`, the later entry winning. False when it could not be saved. */
function merge(key: string, from: Entries): boolean {
  const next = read(key);
  let changed = false;
  for (const [id, entry] of Object.entries(from)) {
    if (id in next && timeOf(next[id]) >= timeOf(entry)) continue;
    next[id] = entry;
    changed = true;
  }
  if (!changed) return true;
  const encoded = JSON.stringify(next);
  setItemWithRecovery(key, encoded);
  return localStorage.getItem(key) === encoded;
}

/** Leaves out what the profile removed from its own list since: the shared copy is stale. */
function notRemoved(store: string, profileId: string, own: Entries, from: Entries): Entries {
  const shadow = read(`${SHADOW}${store}.${profileId}`) as {
    seen?: Record<string, number>;
    gone?: Record<string, number>;
  };
  return Object.fromEntries(
    Object.entries(from).filter(([id, entry]) => {
      const seen = id in own ? undefined : shadow.seen?.[id];
      return Math.max(shadow.gone?.[id] ?? -1, seen ?? -1) < timeOf(entry);
    }),
  );
}

function announce(): void {
  if (typeof window !== "undefined") {
    window.dispatchEvent(new CustomEvent("harbor:profile-watching-synced"));
  }
}

/**
 * Once: builds before this one kept the progress of a profile without a Stremio login in the
 * lists every profile on a login shares. It moves to the profile that holds the login, so two
 * of them never get each other's. Dismissals had one list for the device, so each has a copy.
 */
export function moveSignedOutProgress(profiles: readonly LoginProfile[]): void {
  try {
    if (localStorage.getItem(MOVED_KEY)) return;
    const first = primaryLoginHolder(profiles);
    let done = true;
    let moved = false;
    for (const { id } of profiles) {
      if (!withoutStremioLogin(id)) continue;
      moved = true;
      if (!keepsProgressApart(id))
        done = merge(PRIVATE_DISMISSED + id, read(SHARED_DISMISSED)) && done;
      if (loginHolder(profiles, id) !== id) continue;
      const lists = [
        { store: "cw", from: SHARED_CW + id, to: PRIVATE_CW + id },
        ...(id === first ? [{ store: "cw", from: LEGACY_CW, to: PRIVATE_CW + id }] : []),
        ...(ownsFirstResumeList(profiles, id)
          ? [{ store: "resume", from: SHARED_RESUME, to: PRIVATE_RESUME + id }]
          : []),
      ];
      for (const { store, from, to } of lists) {
        const shared = read(from);
        for (const key of Object.keys(shared)) {
          if ((shared[key] as { external?: unknown } | null)?.external === "nuvio")
            delete shared[key];
        }
        if (merge(to, notRemoved(store, id, read(to), shared))) localStorage.removeItem(from);
        else done = false;
      }
    }
    if (done) localStorage.setItem(MOVED_KEY, "1");
    if (moved) announce();
  } catch {
    /* the next launch tries again */
  }
}

function ownsFirstResumeList(profiles: readonly LoginProfile[], id: string): boolean {
  const recorded = localStorage.getItem(RESUME_OWNER_KEY);
  const owner = profiles.some((p) => p.id === recorded) ? recorded : primaryLoginHolder(profiles);
  return owner === id;
}

/**
 * The profile has just signed in to Stremio and reads the login's lists from here on: what it
 * kept joins them, the later entry winning. Titles Stremio can hold go to its cloud instead
 * (signin-carry.ts). A profile that keeps its progress apart goes on reading its own.
 */
export function joinLoginProgress(profileId: string): void {
  const login = profileLogin(profileId);
  if (!login?.authKey || keepsProgressApart(profileId)) return;
  const kept = Object.entries(read(PRIVATE_CW + profileId)).filter(([id]) => !id.startsWith("tt"));
  merge(SHARED_CW + login.holderId, Object.fromEntries(kept));
  const { own } = resumeStore(profileId);
  const positions = own ? PRIVATE_RESUME + own : SHARED_RESUME;
  if (own !== profileId) merge(positions, read(PRIVATE_RESUME + profileId));
  merge(SHARED_DISMISSED, read(PRIVATE_DISMISSED + profileId));
  announce();
}
