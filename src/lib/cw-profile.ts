type CwProfile = {
  id: string;
  isPrimary?: boolean;
  shareStremioWith?: string | null;
  settingsLinked?: boolean;
};

let rosterRaw: string | null = null;
let roster: { activeId?: string; profiles?: CwProfile[] } | null = null;
let settingsRaw: string | null = null;
let settingsFlags: { cwPerProfile: boolean; libraryPerProfile: boolean } = {
  cwPerProfile: false,
  libraryPerProfile: true,
};

/**
 * The profile whose login the device's first resume list (`harbor.resume`) belongs to. Written
 * down once: it stays with that login when another profile becomes the primary.
 */
export const RESUME_OWNER_KEY = "harbor.resume.owner.v1";

type SharedLoginScope = {
  profileId: string;
  /** The profile holding the Stremio login this one uses; itself when it has its own. */
  sharedId: string;
  /** Whether this profile holds the login: what the cloud holds untagged is then its own. */
  holdsLogin: boolean;
  /** Whether the login has no session: what the profile keeps then lives in its own stores. */
  signedOut: boolean;
  /** Whose login `harbor.resume` belongs to; null without profiles. */
  resumeOwner: string | null;
  /** Other local profile ids signed in through the same Stremio login. */
  sharers: string[];
  flags: { cwPerProfile: boolean; libraryPerProfile: boolean };
};

function isNuvioActive(): boolean {
  return (
    typeof localStorage !== "undefined" &&
    (localStorage.getItem("harbor.account-provider") === "nuvio" ||
      localStorage.getItem("harbor.settings.shared")?.includes('"accountProvider":"nuvio"') ===
        true)
  );
}

const LOGIN_PREFIX = "harbor.auth.";
const logins = new Map<string, { raw: string | null; authKey: string | null }>();

/** The key of the Stremio session a profile stores itself; null when it has none. */
export function storedStremioKey(profileId: string): string | null {
  const raw = localStorage.getItem(LOGIN_PREFIX + profileId);
  const known = logins.get(profileId);
  if (known && known.raw === raw) return known.authKey;
  let authKey: string | null = null;
  try {
    const key = (JSON.parse(raw ?? "null") as { authKey?: unknown } | null)?.authKey;
    if (typeof key === "string" && key) authKey = key;
  } catch {
    /* an unreadable session is no session */
  }
  logins.set(profileId, { raw, authKey });
  return authKey;
}

/** Roster and settings as seen by persistence modules, without React providers. */
function sharedLoginScope(ownerId?: string): SharedLoginScope {
  const rawRoster = localStorage.getItem("harbor.profiles.v1");
  if (rawRoster !== rosterRaw) {
    roster = JSON.parse(rawRoster ?? "null");
    rosterRaw = rawRoster;
  }
  const profiles = Array.isArray(roster?.profiles) ? roster.profiles : [];
  const active =
    profiles.find((p) => p.id === (ownerId ?? roster?.activeId)) ??
    profiles.find((p) => p.isPrimary);
  const profileId = ownerId ?? active?.id ?? "";
  const source = (p: CwProfile) =>
    profiles.some((other) => other.id === p.shareStremioWith) ? p.shareStremioWith! : p.id;
  const sharedId = active ? source(active) : profileId;
  const sharers = profiles
    .filter((p) => p.id !== profileId && source(p) === sharedId)
    .map((p) => p.id);
  const settingsKey =
    active?.settingsLinked === false ? `harbor.settings.${profileId}` : "harbor.settings.shared";
  const rawSettings =
    localStorage.getItem(settingsKey) ??
    localStorage.getItem("harbor.settings.shared") ??
    localStorage.getItem("harbor.settings");
  // Every CW card reads this scope; only parse the settings/roster blobs when changed.
  if (rawSettings !== settingsRaw) {
    const parsed = JSON.parse(rawSettings ?? "null");
    settingsFlags = {
      cwPerProfile: !!parsed?.cwPerProfile,
      // On unless chosen off; a blob from before the default changed reads as on, as the
      // settings loader migrates it.
      libraryPerProfile: !parsed?._libraryPerProfileV1 || parsed.libraryPerProfile !== false,
    };
    settingsRaw = rawSettings;
  }
  const primary = profiles.find((p) => p.isPrimary);
  const recorded = localStorage.getItem(RESUME_OWNER_KEY);
  return {
    profileId,
    sharedId,
    holdsLogin: profileId === sharedId,
    signedOut: active?.id === profileId && profileId !== "" && !storedStremioKey(sharedId),
    resumeOwner: profiles.some((p) => p.id === recorded)
      ? recorded
      : primary
        ? source(primary)
        : null,
    sharers,
    flags: settingsFlags,
  };
}

/**
 * Whether Continue Watching comes from the profile's private stores instead of the shared
 * cloud. A separate library makes it private for every profile but the one holding the
 * login, which keeps the cloud's: with the library separated, nobody else writes progress there.
 */
export function cwIsPrivate(
  flags: { cwPerProfile?: boolean; libraryPerProfile?: boolean },
  sharesLogin: boolean,
  holdsLogin: boolean,
): boolean {
  if (!sharesLogin) return false;
  return !!flags.cwPerProfile || (!!flags.libraryPerProfile && !holdsLogin);
}

/**
 * Who holds the Stremio login `ownerId` (or the active profile) uses, and its key when signed
 * in. Null under Nuvio and for a profile that is not on the roster.
 */
export function profileLogin(ownerId?: string): {
  profileId: string;
  holderId: string;
  authKey: string | null;
} | null {
  try {
    if (isNuvioActive()) return null;
    const s = sharedLoginScope(ownerId);
    const authKey = s.profileId ? storedStremioKey(s.sharedId) : null;
    if (!authKey && !s.signedOut) return null;
    return { profileId: s.profileId, holderId: s.sharedId, authKey };
  } catch {
    return null;
  }
}

/** Whether the profile uses Harbor without a Stremio login. Nuvio is an account of its own. */
export function withoutStremioLogin(ownerId?: string): boolean {
  const login = profileLogin(ownerId);
  return login !== null && login.authKey === null;
}

/**
 * Whether the profile keeps its progress apart from the others on its login, signed in or
 * not. Without a login its stores are private too, but it still shows what its trackers say.
 */
export function keepsProgressApart(ownerId?: string): boolean {
  try {
    if (isNuvioActive()) return true;
    const s = sharedLoginScope(ownerId);
    return cwIsPrivate(s.flags, s.sharers.length > 0, s.holdsLogin);
  } catch {
    return false;
  }
}

/** Read the playback owner without pulling React providers into persistence modules. */
export function cwProfileScope(ownerId?: string): {
  profileId: string;
  sharedId: string;
  private: boolean;
  /** Set without a Stremio login: there is no shared list, only the profile's own. */
  signedOut?: boolean;
} {
  try {
    const isNuvio = isNuvioActive();
    if (isNuvio) {
      let slot = 1;
      try {
        const raw = localStorage.getItem("harbor.nuvio.state.v1");
        if (raw) {
          const idx = JSON.parse(raw)?.activeProfileIndex;
          if (typeof idx === "number" && idx >= 1 && idx <= 6) slot = idx;
        }
      } catch {}
      const pid = ownerId ?? `nuvio-${slot}`;
      return { profileId: pid, sharedId: pid, private: true };
    }
    const s = sharedLoginScope(ownerId);
    return {
      profileId: s.profileId,
      sharedId: s.sharedId,
      private: s.signedOut || cwIsPrivate(s.flags, s.sharers.length > 0, s.holdsLogin),
      ...(s.signedOut ? { signedOut: true } : {}),
    };
  } catch {
    return { profileId: ownerId ?? "", sharedId: ownerId ?? "", private: false };
  }
}

export function privateCwProfileId(): string | null {
  const scope = cwProfileScope();
  return scope.private ? scope.profileId : null;
}

export type ResumeStore = {
  /** The profile whose own list holds the positions; null for the device's first list. */
  own: string | null;
  /** Set when the profile keeps its progress apart from its login: the login's own list. */
  apart: false | { own: string | null };
};

/**
 * Which list of resume positions a profile reads and writes (the active one, or `ownerId`).
 * Only the login `harbor.resume` belongs to uses that list: a profile keeping its progress
 * apart has its own, and so has one with another Stremio login or with none.
 */
export function resumeStore(ownerId?: string): ResumeStore {
  try {
    if (isNuvioActive()) return { own: cwProfileScope(ownerId).profileId, apart: false };
    const s = sharedLoginScope(ownerId);
    const elsewhere = s.resumeOwner !== null && s.resumeOwner !== s.sharedId && s.sharedId !== "";
    const own = elsewhere ? s.sharedId : null;
    if (cwIsPrivate(s.flags, s.sharers.length > 0, s.holdsLogin))
      return { own: s.profileId, apart: { own } };
    if (s.signedOut) return { own: s.profileId, apart: false };
    return { own, apart: false };
  } catch {
    return { own: null, apart: false };
  }
}

/**
 * Set when "Keep each profile's library separate" is on and the active profile shares its
 * Stremio login with another profile (`ownerId` asks for another one). Nuvio has real per-profile slots, so it never needs this.
 */
export function separateLibraryScope(ownerId?: string): {
  profileId: string;
  /** The profile holding the login: a title with no record is its own. */
  holderId: string;
  sharers: string[];
} | null {
  try {
    if (isNuvioActive()) return null;
    const s = sharedLoginScope(ownerId);
    if (!s.flags.libraryPerProfile || s.sharers.length === 0 || !s.profileId) return null;
    return {
      profileId: s.profileId,
      holderId: s.sharedId,
      sharers: s.sharers,
    };
  } catch {
    return null;
  }
}
