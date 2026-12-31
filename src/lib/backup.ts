import { downloadText } from "@/lib/download-text";
import { writeSettingsFile } from "@/lib/settings/file-store";
import { buildSyncBackup, type SyncBackup } from "@/lib/profile-sync/backup-payload";
import { activeProfileId } from "@/lib/active-profile-id";
import {
  flushSecrets,
  getAllSecrets,
  isSecretKey,
  secretKeyForProfile,
  setSecret,
} from "@/lib/secret-store";
import { setItemWithRecovery } from "@/lib/storage-recovery";
import { keepSettingsProgress, noteSettingsRestored } from "@/lib/layout-sync/restored-settings";
import { isRemovedFeatureKey, REMOVED_FEATURES_PURGED_KEY } from "@/lib/removed-feature-keys";
import { PARKED_SECRETS_PREFIX } from "@/lib/account/device-owner";
import { localLibraryReady, readLocalLibrary, restoreLocalLibrary } from "@/lib/local-library";
import {
  isSealedEntries,
  openSealedEntries,
  sealEntries,
  type SealedEntries,
} from "@/lib/backup-seal";

declare const __APP_VERSION__: string;

const FORMAT = "harbor-backup";
const VERSION = 1;

export type BackupSectionKey =
  | "homeLayout"
  | "settings"
  | "addons"
  | "profiles"
  | "sessions"
  | "apiKeys"
  | "webhooks"
  | "watchlist"
  | "watchProgress"
  | "searchHistory"
  | "playerLayouts"
  | "feedDiscover"
  | "iptv"
  | "iptvCredentials"
  | "miscState"
  | "other";

type BackupSection = {
  key: BackupSectionKey;
  /** English source strings; the UI passes them through t() for translation. */
  label: string;
  description: string;
  /** Flags the section in the UI (e.g. it contains login credentials). */
  warning?: boolean;
  patterns: string[];
};

/**
 * How localStorage keys map to user-facing export sections.
 * Order matters: the first section whose pattern prefixes a key wins,
 * so `harbor.discover.libImported` (homeLayout) must be checked before
 * the broader `harbor.discover.` (feedDiscover).
 */
export const BACKUP_SECTIONS: readonly BackupSection[] = [
  {
    key: "homeLayout",
    label: "Home layout",
    description: "Home and detail view layout, page rows, pinned catalogs, and scroll memory.",
    patterns: [
      "harbor.pageRows.",
      "harbor.pagecollrows.v1",
      "harbor.pinnedcatalogs.v1",
      "harbor.discover.libImported",
      "harbor.detailLayout",
      "harbor.library.tab",
      "harbor.library.hide-watched",
      "harbor.scroll.v1",
    ],
  },
  {
    key: "settings",
    label: "Settings",
    description: "App settings and preferences, including parental controls.",
    patterns: ["harbor.settings", "harbor.settingsNew.v1", "harbor.parental"],
  },
  {
    key: "addons",
    label: "Addons",
    description: "Your installed addons, their order, and which ones are disabled.",
    // An addon's address often has a debrid key or a password in it.
    warning: true,
    patterns: [
      "harbor.installed-addons",
      "harbor.addons.",
      "harbor.addonOrder",
      "harbor.addonOrderBackups",
      "harbor.addon_origins.",
      "harbor.sa.v1.",
    ],
  },
  {
    key: "profiles",
    label: "Profiles",
    description: "Your profiles, the active profile, and the profile picker.",
    patterns: ["harbor.profiles.v1", "harbor.profile.lastSelectAt", "harbor.pickerShown"],
  },
  {
    key: "sessions",
    label: "Service sign-ins",
    description:
      "Your saved Trakt, Simkl, MAL, AniList, Letterboxd, Nuvio, Last.fm and media server logins, and the Harbor account.",
    warning: true,
    patterns: [
      "harbor.trakt.session.v1",
      "harbor.simkl.session.v1",
      "harbor.mal.session.v1",
      "harbor.anilist.session.v1",
      "harbor.letterboxd.session.v1",
      "harbor.nuvio.state",
      "harbor.theme-session",
      "harbor.lastfm.v1",
      "harbor.media-server.token.v1",
      "harbor.plex-auth.device.v1",
      "harbor.publicmetadb.session.v1",
      "harbor.sports.api-sports.v1",
      "harbor.tvdb.token.v1",
    ],
  },
  {
    key: "apiKeys",
    label: "API keys",
    description:
      "The keys and tokens typed into Settings: TMDB, debrid services, subtitles and the rest.",
    warning: true,
    patterns: ["harbor.settings-secrets.v1", "harbor.profile-keys.v1", "harbor.plugin.secret.v1"],
  },
  {
    // They are part of the settings, which are saved without them (`withoutWebhooks`).
    key: "webhooks",
    label: "Webhook addresses",
    description: "Where your alerts go on Discord and Telegram.",
    warning: true,
    patterns: [],
  },
  {
    key: "watchlist",
    label: "Watchlist & favorites",
    description: "Your watchlist, local library, custom lists, collections, and favorites.",
    patterns: [
      "harbor.watchlist.",
      "harbor.localwatchlist.",
      "harbor.libowner.v1.",
      "harbor.localcw.",
      "harbor.favorites.",
      "harbor.charfavorites.",
      "harbor.library.local.v1",
      "harbor.library.local.removed.v1",
      "harbor.customlists",
      "harbor.collections",
    ],
  },
  {
    key: "watchProgress",
    label: "Watch progress & history",
    description: "Resume positions, watched flags, playback history, and manual watch marks.",
    patterns: [
      "harbor.resume",
      "harbor.watchedFlag.v1",
      "harbor.watchedby.v1",
      "harbor.watchevents.v1",
      "harbor.moviewatched.v1",
      "harbor.moviewatched.at.v1",
      "harbor.manualwatched",
      "harbor.manualunwatched",
      "harbor.hiddenepisodes.v1",
      "harbor.lastseason.v1",
      "harbor.playback-history.v1",
    ],
  },
  {
    key: "searchHistory",
    label: "Search history",
    description: "Your recent search queries.",
    patterns: ["harbor.search.recent"],
  },
  {
    key: "playerLayouts",
    label: "Player layouts & prefs",
    description: "Player UI layout, volume, subtitle presets, and player preferences.",
    patterns: ["harbor.player.", "harbor.sub.presets.v1"],
  },
  {
    key: "iptv",
    label: "Live TV",
    description: "M3U URLs, favorites, the EPG guide style, and stats.",
    patterns: ["harbor.iptv.", "harbor.guide.style"],
  },
  {
    key: "iptvCredentials",
    label: "Xtream credentials",
    description: "Usernames and passwords for Xtream playlists.",
    warning: true,
    patterns: [],
  },
  {
    key: "feedDiscover",
    label: "Feed & Discover",
    description: "Feed preferences and Discover row state.",
    patterns: ["harbor.feed", "harbor.discover."],
  },
  {
    key: "miscState",
    label: "Onboarding & interface state",
    description:
      "Onboarding flags, dismissed tips, reminders, the discovery queue, and watch party name.",
    patterns: [
      "harbor.onboarding",
      "harbor.hero-muted.v1",
      "harbor.hero-known-audio.v1",
      "harbor.surprise.recent.v1",
      "harbor.voyage.v1",
      "harbor.reminders.",
      "harbor.auto-download.v1",
      "harbor.queue.",
      "harbor.custom-hover.v1",
      "harbor.awardpacks.v1",
      "harbor.cw.dismissed",
      "harbor.advisory.ignored",
      "harbor.calendar.filtersOpen",
      "harbor.multiview.",
      "harbor.memoryHud.open",
      "harbor.webhook.lastTick",
      "harbor.relayBannerDismissed",
      "harbor.presence.status",
      "harbor.kids.learn.v1",
      "harbor.curfew.",
      "harbor.avatar-synced.",
      "harbor.libraryNameRepair.v1.",
      "harbor.together.name",
      "harbor.together.followHostExit",
    ],
  },
  {
    key: "other",
    label: "Cached lookups & misc",
    description: "Recomputable caches like IMDb/TMDB ID maps and award data, plus small UI flags.",
    patterns: [],
  },
];

export const ALL_SECTION_KEYS: readonly BackupSectionKey[] = BACKUP_SECTIONS.map((s) => s.key);

export function isSectionKey(value: unknown): value is BackupSectionKey {
  return typeof value === "string" && (ALL_SECTION_KEYS as readonly string[]).includes(value);
}

/** The section a localStorage key belongs to; "other" is the catch-all. */
export function sectionOf(key: string): BackupSectionKey {
  // A key that holds a credential is placed first, whatever broader prefix it also has
  // (`harbor.settings-secrets.v1` under Settings).
  for (const section of CREDENTIAL_SECTIONS) {
    if (section.patterns.some((p) => key.startsWith(p))) return section.key;
  }
  // Any other kept secret is a key too, so that one added later is never written as plain text.
  if (isSecretKey(key) && !isPlaylistsKey(key)) return "apiKeys";
  for (const section of BACKUP_SECTIONS) {
    if (section.patterns.some((p) => key.startsWith(p))) return section.key;
  }
  return "other";
}

const CREDENTIAL_SECTIONS = BACKUP_SECTIONS.filter((section) => section.warning);

/**
 * What a backup holds unless sign-ins and keys are asked for. They are kept in the
 * keychain on purpose; a backup file is plain text wherever it is put.
 */
export const DEFAULT_BACKUP_SECTIONS: readonly BackupSectionKey[] = BACKUP_SECTIONS.filter(
  (section) => !section.warning,
).map((section) => section.key);

export function backupSectionLabel(key: BackupSectionKey): string {
  return BACKUP_SECTIONS.find((s) => s.key === key)?.label ?? "Cached lookups & misc";
}

export function backupSectionDescription(key: BackupSectionKey): string {
  return BACKUP_SECTIONS.find((s) => s.key === key)?.description ?? "";
}

export type Backup = {
  format: string;
  version: number;
  app: string;
  exportedAt: string;
  data: Record<string, string>;
  /** Which sections this backup contains. Absent on legacy files (= everything). */
  sections?: BackupSectionKey[];
  /**
   * A resolved snapshot of everything account sync owns, so the server side never
   * becomes the only copy of a household's customisation. That is the standing wound on
   * the :8799 community sync service and it must not repeat here with higher stakes.
   */
  sync?: SyncBackup;
  /**
   * Sign-ins and keys, sealed with a passphrase (backup-seal.ts). `data` never
   * holds them in a file written by this build.
   */
  sealed?: SealedEntries;
};

function isPortable(key: string): boolean {
  if (!key.startsWith("harbor.")) return false;
  // Update enrollment and staged-install state belong to this installation.
  if (key.startsWith("harbor.update.")) return false;
  if (key === "harbor.auth" || key.startsWith("harbor.auth.")) return false;
  if (key === "harbor.together.clientId") return false;
  // Who this device belongs to, and what it keeps for accounts that are signed out.
  if (key.startsWith("harbor.account.") || key.startsWith(PARKED_SECRETS_PREFIX)) return false;
  // Got again from the password at each sign-in, so neither ever needs to travel. The first
  // opens everything the account keeps sealed.
  if (key.startsWith("harbor.vault-key.")) return false;
  if (key.startsWith("harbor.vault-password.")) return false;
  if (key === REMOVED_FEATURES_PURGED_KEY) return false;
  if (isRemovedFeatureKey(key)) return false;
  // A link back to a watch party on this device, not something to restore elsewhere.
  if (key === "harbor.together.lastRoom") return false;
  return true;
}

export async function buildBackup(selected?: BackupSectionKey[]): Promise<Backup> {
  const sectionSet = selected && selected.length > 0 ? new Set<BackupSectionKey>(selected) : null;
  const data: Record<string, string> = {};
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (!key || !isPortable(key)) continue;
    if (sectionSet && !sectionSet.has(sectionOf(key))) continue;
    const value = localStorage.getItem(key);
    if (value != null) data[key] = value;
  }
  for (const [key, value] of Object.entries(getAllSecrets())) {
    // One this file doesn't know to be a secret would be saved, and restored, as plain text.
    if (!isPortable(key) || !isSecretKey(key)) continue;
    if (sectionSet && !sectionSet.has(sectionOf(key))) continue;
    if (data[key] == null) data[key] = value;
  }
  if (!sectionSet || sectionSet.has("watchlist")) {
    await localLibraryReady();
    data["harbor.library.local.v1"] = JSON.stringify(readLocalLibrary());
  }
  // Playlists with a password, webhook addresses and addon addresses never leave the device
  // unless their own section is chosen.
  if (sectionSet) {
    const addresses = addonAddresses(storedAddonEntries());
    for (const { key, open, sections } of openVersions(data, addresses)) {
      if (sections.every((section) => sectionSet.has(section))) continue;
      if (open === null) delete data[key];
      else data[key] = open;
    }
  }
  return {
    format: FORMAT,
    version: VERSION,
    app: typeof __APP_VERSION__ === "string" ? __APP_VERSION__ : "dev",
    exportedAt: new Date().toISOString(),
    data,
    sync: buildSyncBackup(),
    sections: sectionSet
      ? (ALL_SECTION_KEYS.filter((k) => sectionSet.has(k)) as BackupSectionKey[])
      : [...ALL_SECTION_KEYS],
  };
}

const PLAYLISTS_KEY = "harbor.iptv.playlists.v1";

/** The playlists of one profile (`<key>.<profileId>`), or an older build's of the whole device. */
function isPlaylistsKey(key: string): boolean {
  return key === PLAYLISTS_KEY || key.startsWith(`${PLAYLISTS_KEY}.`);
}

/** Whether a playlist's address or guide carries a user name and password, as Xtream's own links do. */
function addressHasPassword(playlist: { url?: unknown; epgUrl?: unknown }): boolean {
  return [playlist.url, playlist.epgUrl].some(
    (at) =>
      typeof at === "string" &&
      (/[?&]password=[^&]/i.test(at) || /^\w+:\/\/[^/@]*:[^/@]*@/.test(at)),
  );
}

/** The playlists without those that hold a password; null when none are left. Malformed data is kept as it is. */
function withoutXtream(raw: string): string | null {
  try {
    const parsed = JSON.parse(raw);
    if (!Array.isArray(parsed)) return raw;
    const filtered = parsed.filter(
      (p: { kind?: string; xtream?: unknown; url?: unknown; epgUrl?: unknown }) =>
        p?.kind !== "xtream" && !p?.xtream && !addressHasPassword(p ?? {}),
    );
    if (filtered.length === parsed.length) return raw;
    return filtered.length === 0 ? null : JSON.stringify(filtered);
  } catch {
    return raw;
  }
}

const isSettingsKey = (key: string) =>
  key === "harbor.settings" || key.startsWith("harbor.settings.");

/** Settings without the webhooks when those hold an address: whoever has it can post to the channel. */
function withoutWebhooks(raw: string): string {
  try {
    const { webhooks, ...rest } = JSON.parse(raw) as Record<string, unknown>;
    const filled = Object.values(webhooks ?? {}).some((v) => typeof v === "string" && v.trim());
    return filled ? JSON.stringify(rest) : raw;
  } catch {
    return raw;
  }
}

/** Everything this device keeps of its addons, chosen for the backup or not. */
function storedAddonEntries(): Record<string, string> {
  const out: Record<string, string> = {};
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (key && sectionOf(key) === "addons") out[key] = localStorage.getItem(key) ?? "";
  }
  return out;
}

/** The addon addresses in `data` that say more than a host, longest first, without `/manifest.json`. */
function addonAddresses(data: Record<string, string>): string[] {
  const found = new Set<string>();
  const add = (at: unknown) => {
    if (typeof at !== "string") return;
    const base = at.replace(/\/manifest\.json$/, "").replace(/\/+$/, "");
    if (/^\w+:\/\/[^/?]+[/?]./.test(base) || /^\w+:\/\/[^/]*@/.test(base)) found.add(base);
  };
  for (const [key, raw] of Object.entries(data)) {
    if (sectionOf(key) !== "addons") continue;
    try {
      const parsed = JSON.parse(raw) as unknown;
      for (const entry of Array.isArray(parsed) ? parsed : []) {
        add(entry);
        add(entry?.transportUrl);
        add(entry?.url);
        for (const url of Array.isArray(entry?.urls) ? entry.urls : []) add(url);
      }
    } catch {
      // Nothing in it that an addon could be reached by.
    }
  }
  return [...found].sort((a, b) => b.length - a.length);
}

/**
 * The entries that can't be written in the open as they are, with what can (null: nothing)
 * and the sections that must be chosen for the whole entry to be saved, sealed.
 */
function openVersions(
  data: Record<string, string>,
  addresses: string[],
): Array<{ key: string; open: string | null; sections: BackupSectionKey[] }> {
  const out: ReturnType<typeof openVersions> = [];
  for (const [key, full] of Object.entries(data)) {
    if (sectionsHoldCredentials([sectionOf(key)])) continue;
    const sections: BackupSectionKey[] = [];
    let open: string | null = full;
    const step = (section: BackupSectionKey, next: string | null) => {
      if (next !== open) sections.push(section);
      open = next;
    };
    if (isPlaylistsKey(key)) step("iptvCredentials", withoutXtream(full));
    if (isSettingsKey(key)) step("webhooks", withoutWebhooks(full));
    // Wherever else an address may have ended up.
    if (open !== null)
      step(
        "addons",
        addresses.reduce((s, at) => s.replaceAll(at, ""), open),
      );
    if (sections.length > 0) out.push({ key, open, sections });
  }
  return out;
}

/** Whether a backup of these sections carries sign-ins or keys, and so needs a passphrase. */
export function sectionsHoldCredentials(sections: Iterable<BackupSectionKey>): boolean {
  for (const key of sections) {
    if (CREDENTIAL_SECTIONS.some((section) => section.key === key)) return true;
  }
  return false;
}

/**
 * Moves the sign-ins and keys out of `data` into `sealed`. Playlists and settings that
 * hold one go into `sealed` whole, and `data` keeps them without it, so that Live TV and
 * the settings still restore without the passphrase.
 */
export async function sealBackupCredentials(
  backup: Backup,
  passphrase: string | null,
): Promise<Backup> {
  const data = { ...backup.data };
  const secret: Record<string, string> = {};
  // What wasn't chosen is out already (`buildBackup`).
  for (const { key, open } of openVersions(data, addonAddresses(data))) {
    secret[key] = data[key];
    if (open === null) delete data[key];
    else data[key] = open;
  }
  for (const [key, value] of Object.entries(data)) {
    if (!sectionsHoldCredentials([sectionOf(key)])) continue;
    secret[key] = value;
    delete data[key];
  }
  if (Object.keys(secret).length === 0) return { ...backup, data };
  if (!passphrase) throw new Error("A passphrase is needed to save sign-ins in a backup.");
  return { ...backup, data, sealed: await sealEntries(secret, passphrase) };
}

/** The backup with its sealed sign-ins opened into `data`; throws `WrongPassphraseError`. */
export async function openBackupCredentials(backup: Backup, passphrase: string): Promise<Backup> {
  if (!backup.sealed) return backup;
  const opened = await openSealedEntries(backup.sealed, passphrase);
  const data: Record<string, string> = { ...backup.data };
  for (const [key, value] of Object.entries(opened)) if (isPortable(key)) data[key] = value;
  const { sealed: _opened, ...rest } = backup;
  void _opened;
  return { ...rest, data };
}

export async function downloadBackup(
  selected?: BackupSectionKey[],
  passphrase: string | null = null,
): Promise<boolean> {
  const backup = await sealBackupCredentials(await buildBackup(selected), passphrase);
  const text = JSON.stringify(backup, null, 2);
  const stamp = new Date().toISOString().slice(0, 10);
  return downloadText(`harbor-backup-${stamp}.harbx`, text, ["harbx"], "Harbor backup");
}

/**
 * Opens the native picker and returns the backup file's text, or null when the
 * user cancels. The web `<input type="file">` builds its filter from known MIME
 * types, which hides `.harbx` files in the Linux file chooser, so restoring must
 * use the native dialog with an extension filter.
 */
export async function pickBackupFile(): Promise<string | null> {
  const { open } = await import("@tauri-apps/plugin-dialog");
  const path = await open({
    multiple: false,
    directory: false,
    filters: [{ name: "Harbor backup", extensions: ["harbx", "json"] }],
  });
  if (typeof path !== "string") return null;
  const { readTextFile } = await import("@tauri-apps/plugin-fs");
  return readTextFile(path);
}

export type BackupValidationError =
  | "That file is not valid JSON."
  | "Unrecognized file."
  | "This is not a Harbor backup file."
  | "This backup has no data in it."
  | "This backup contained nothing restorable.";

export type ParsedBackup =
  | { ok: true; backup: Backup }
  | { ok: false; error: BackupValidationError };

export function parseBackup(text: string): ParsedBackup {
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch {
    return { ok: false, error: "That file is not valid JSON." };
  }
  if (!json || typeof json !== "object") {
    return { ok: false, error: "Unrecognized file." };
  }
  const b = json as Partial<Backup>;
  if (b.format !== FORMAT) {
    return { ok: false, error: "This is not a Harbor backup file." };
  }
  if (!b.data || typeof b.data !== "object") {
    return { ok: false, error: "This backup has no data in it." };
  }
  const data: Record<string, string> = {};
  for (const [k, v] of Object.entries(b.data)) {
    if (typeof v === "string" && isPortable(k)) data[k] = v;
  }
  const sealed = isSealedEntries(b.sealed) ? b.sealed : undefined;
  if (Object.keys(data).length === 0 && !sealed) {
    return { ok: false, error: "This backup contained nothing restorable." };
  }
  // Files made before the look became fixed may list a section that no longer exists. A file
  // that listed only that section still names a section, so it must not read as a full backup.
  const listed = Array.isArray(b.sections) ? (b.sections as unknown[]) : undefined;
  const known = listed?.filter(isSectionKey) as BackupSectionKey[] | undefined;
  const sections =
    known && known.length === 0 && listed && listed.length > 0 ? ["other" as const] : known;
  return {
    ok: true,
    backup: {
      format: FORMAT,
      version: typeof b.version === "number" ? b.version : VERSION,
      app: typeof b.app === "string" ? b.app : "unknown",
      exportedAt: typeof b.exportedAt === "string" ? b.exportedAt : "",
      data,
      ...(sections && sections.length > 0 ? { sections } : {}),
      ...(sealed ? { sealed } : {}),
    },
  };
}

export function backupKeyCount(backup: Backup): number {
  return Object.keys(backup.data).length;
}

/**
 * Sections this backup actually restores. Legacy files without a sections
 * field restore everything, which keeps old backups working unchanged.
 */
export function backupSections(backup: Backup): BackupSectionKey[] {
  return backup.sections && backup.sections.length > 0 ? backup.sections : [...ALL_SECTION_KEYS];
}

/**
 * Final-segment shape of a stored profile id: the fallback "default", or a
 * generated id like "p_mqxx2agk_ez1zro" (see createProfile in profiles.tsx).
 */
const PROFILE_ID_RE = /^(?:default|p_[a-z0-9]+_[a-z0-9]+)$/;
const PROFILES_STATE_KEY = "harbor.profiles.v1";

function profileSuffixOf(key: string): string | null {
  const dot = key.lastIndexOf(".");
  if (dot < 0) return null;
  const id = key.slice(dot + 1);
  return PROFILE_ID_RE.test(id) ? id : null;
}

/**
 * Rewrites per-profile entries so a backup taken elsewhere lands where this
 * build reads it. Most domains are read back with the active profile id
 * appended, so foreign ids are swapped for it; when several source profiles
 * collapse onto one target key, the entry with more data wins instead of
 * whichever came last in key order.
 * Legacy watchlists used a bare global key, while current builds store them
 * per profile. A scoped restore maps either shape onto the active profile;
 * full backups retain their original profile layout.
 */
const BARE_BASES = new Set(["harbor.watchlist.v1", "harbor.watchlist.aggregate.v1"]);

function retargetProfileKeys(data: Record<string, string>): Record<string, string> {
  const target = activeProfileId();
  const profilesIncluded = data[PROFILES_STATE_KEY] != null;
  const out: Record<string, string> = {};
  const setMerged = (key: string, value: string) => {
    const prev = out[key];
    out[key] = prev != null && prev.length >= value.length ? prev : value;
  };
  for (const [key, value] of Object.entries(data)) {
    const from = profileSuffixOf(key);
    if (!from) {
      if (!profilesIncluded && BARE_BASES.has(key)) {
        setMerged(`${key}.${target}`, value);
      } else {
        out[key] = value;
      }
      continue;
    }
    const base = key.slice(0, key.length - from.length - 1);
    if (profilesIncluded) {
      out[key] = value;
      continue;
    }
    setMerged(`${base}.${target}`, value);
  }
  return out;
}

/** A file whose settings came without the webhooks leaves those in use as they are. */
function keepWebhooks(data: Record<string, string>): void {
  const parse = (raw: string | null) => {
    try {
      return JSON.parse(raw ?? "{}") as Record<string, unknown>;
    } catch {
      return {};
    }
  };
  for (const key of Object.keys(data).filter(isSettingsKey)) {
    const next = parse(data[key]);
    const { webhooks } = parse(localStorage.getItem(key) ?? localStorage.getItem(SETTINGS_KEY));
    if (webhooks && !("webhooks" in next) && Object.keys(next).length > 0)
      data[key] = JSON.stringify({ ...next, webhooks });
  }
}

export async function applyBackup(backup: Backup): Promise<void> {
  const data = retargetProfileKeys(backup.data);
  keepSettingsProgress(data);
  keepWebhooks(data);
  const localLibrary = data["harbor.library.local.v1"];
  if (localLibrary != null) {
    restoreLocalLibrary(localLibrary);
    delete data["harbor.library.local.v1"];
  }

  // Whole-domain wiping is reserved for legacy full backups (no sections
  // field): there, "restore everything" must also clear items the source
  // install had deleted. Sectioned files replace only the exact entries they
  // carry and never touch anything else, matching the restore dialog's promise.
  let wipeSections: Set<BackupSectionKey> | null = null;
  if (backup.sections == null || backup.sections.length === 0) {
    const filled = new Set<BackupSectionKey>();
    for (const key of Object.keys(backup.data)) {
      if (!isPortable(key)) continue;
      filled.add(sectionOf(key));
    }
    wipeSections = new Set<BackupSectionKey>(
      [...ALL_SECTION_KEYS].filter((key) => filled.has(key)),
    );
    const stale: string[] = [];
    for (let i = 0; i < localStorage.length; i++) {
      const key = localStorage.key(i);
      if (!key || !isPortable(key)) continue;
      if (!wipeSections.has(sectionOf(key))) continue;
      stale.push(key);
    }
    for (const key of stale) localStorage.removeItem(key);
    for (const key of Object.keys(getAllSecrets())) {
      if (!isPortable(key)) continue;
      if (!wipeSections.has(sectionOf(key))) continue;
      if (data[key] == null) setSecret(key, null);
    }
  }
  // Restore localStorage-backed entries first so a restored profiles list can
  // change which profile the sign-ins land on. Small personal keys are written
  // before bulky recomputable caches so a full storage degrades by dropping
  // caches instead of user data; recovery prunes quotas and retries.
  const entries = Object.entries(data)
    .filter(([k]) => isPortable(k) && !isSecretKey(k))
    .sort(([, a], [, b]) => a.length - b.length);
  for (const [k, v] of entries) {
    try {
      if (!setItemWithRecovery(k, v)) {
        console.warn(`[backup] storage refused "${k}" during restore`);
      }
    } catch (e) {
      console.warn(`[backup] failed to restore "${k}"`, e);
    }
  }
  // Sign-ins are stored per profile; place them on the profile that is active
  // after this restore so they come back regardless of where the backup was made.
  const targetProfile = activeProfileId();
  for (const [k, v] of Object.entries(backup.data)) {
    if (!isPortable(k) || !isSecretKey(k)) continue;
    try {
      setSecret(secretKeyForProfile(k, targetProfile), v);
    } catch {
      /* keep restoring the rest even if one entry is rejected */
    }
  }
  await flushSecrets();
  // The copy on disk is read back at launch when it is the newer one, and settings from a
  // backup carry the time they were saved: without this they would be undone by it.
  if (!Object.keys(data).some((key) => key.startsWith(SETTINGS_KEY) && !isSecretKey(key))) return;
  noteSettingsRestored();
  const settings = localStorage.getItem(SETTINGS_KEY);
  if (settings != null) await writeSettingsFile(settings);
}

/** The settings in use, which the copy on disk mirrors (`MIRROR_KEY` in settings/profile-store). */
const SETTINGS_KEY = "harbor.settings";
