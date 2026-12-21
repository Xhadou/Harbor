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

type SharedLoginScope = {
  profileId: string;
  sharedId: string;
  isPrimary: boolean;
  /** The primary profile, when it is in this login's group. */
  primaryId: string | null;
  /** Whether the household has a primary profile at all. */
  hasPrimary: boolean;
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
  return {
    profileId,
    sharedId,
    isPrimary: !!profiles.find((p) => p.id === profileId)?.isPrimary,
    primaryId:
      profiles.find((p) => p.isPrimary && (p.id === profileId || sharers.includes(p.id)))?.id ??
      null,
    hasPrimary: profiles.some((p) => p.isPrimary),
    sharers,
    flags: settingsFlags,
  };
}

/**
 * Whether Continue Watching comes from the profile's private stores instead of the shared
 * cloud. A separate library makes it private for every profile but the primary, which
 * keeps the cloud's: with the library separated, nobody else writes progress there.
 */
export function cwIsPrivate(
  flags: { cwPerProfile?: boolean; libraryPerProfile?: boolean },
  sharesLogin: boolean,
  isPrimary: boolean,
): boolean {
  if (!sharesLogin) return false;
  return !!flags.cwPerProfile || (!!flags.libraryPerProfile && !isPrimary);
}

/** Read the playback owner without pulling React providers into persistence modules. */
export function cwProfileScope(ownerId?: string): {
  profileId: string;
  sharedId: string;
  private: boolean;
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
      private: cwIsPrivate(s.flags, s.sharers.length > 0, s.isPrimary),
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
  /** The profile whose own list holds the positions; null for the primary's list. */
  own: string | null;
  /** Set when the profile keeps its progress apart from its login: whose that login is. */
  apart: false | "primary" | "other";
};

/**
 * Which list of resume positions a profile reads and writes (the active one, or `ownerId`).
 * Only the primary's login uses the primary's list: a profile keeping its progress apart has
 * its own, and so has one with a Stremio login of its own.
 */
export function resumeStore(ownerId?: string): ResumeStore {
  try {
    if (isNuvioActive()) return { own: cwProfileScope(ownerId).profileId, apart: false };
    const s = sharedLoginScope(ownerId);
    if (cwIsPrivate(s.flags, s.sharers.length > 0, s.isPrimary))
      return { own: s.profileId, apart: s.primaryId ? "primary" : "other" };
    const elsewhere = s.hasPrimary && s.primaryId === null && s.sharedId !== "";
    return { own: elsewhere ? s.sharedId : null, apart: false };
  } catch {
    return { own: null, apart: false };
  }
}

/**
 * Set when "Keep each profile's library separate" is on and the active profile shares its
 * Stremio login with another profile. Nuvio has real per-profile slots, so it never needs this.
 */
export function separateLibraryScope(): {
  profileId: string;
  isPrimary: boolean;
  primaryId: string | null;
  sharers: string[];
} | null {
  try {
    if (isNuvioActive()) return null;
    const s = sharedLoginScope();
    if (!s.flags.libraryPerProfile || s.sharers.length === 0 || !s.profileId) return null;
    return {
      profileId: s.profileId,
      isPrimary: s.isPrimary,
      primaryId: s.primaryId,
      sharers: s.sharers,
    };
  } catch {
    return null;
  }
}
