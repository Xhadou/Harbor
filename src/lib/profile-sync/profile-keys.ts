import { getSecret, setSecret } from "@/lib/secret-store";
import { loadEffective, MIRROR_KEY } from "@/lib/settings/profile-store";
import {
  readSettingsSecrets,
  SECRET_SETTING_FIELDS,
  writeSettingsSecrets,
} from "@/lib/settings/secret-fields";
import type { Settings } from "@/lib/settings/types";
import { primaryProfileId, registerCredentialItems, sourceOf } from "./account-signins";
import { readLocalRoster } from "./roster-store";

/**
 * The API keys typed into Settings (TMDB, OMDb, MDBList, debrid, AI…), per profile: each
 * profile other than the primary uses the primary's key or its own, field by field
 * (account-signins.ts keeps the choice). The primary's keys stay where they always were,
 * in its settings; another profile's own keys are kept apart from the settings, which
 * linked profiles share with the primary, so typing one never changes the primary's.
 */

/**
 * The keys Settings has a field for. The other secret settings stay with the settings as
 * before: the Trakt tokens are an old build's, and the Together relay's token, the Trakt
 * client secret and the rest have no key field a profile could fill in.
 */
export const KEY_FIELDS = [
  "tmdbKey",
  "omdbKey",
  "tvdbKey",
  "mdblistKey",
  "fanartKey",
  "rpdbKey",
  "nytKey",
  "songIdAiKey",
  "auddKey",
  "rdKey",
  "tbKey",
  "adKey",
  "pmKey",
  "dlKey",
  "aiSearchKey",
  "aiGroqKey",
  "keenableKey",
  "jinaKey",
  "theIntroDbKey",
  "seekrApiKey",
  "opensubtitlesApiKey",
  "subdlApiKey",
  "subsourceApiKey",
] as const satisfies readonly (typeof SECRET_SETTING_FIELDS)[number][];
export type KeyField = (typeof KEY_FIELDS)[number];

const KEY_SET = new Set<string>(KEY_FIELDS);

export function isKeyField(field: string): field is KeyField {
  return KEY_SET.has(field);
}

const OWN_PREFIX = "harbor.profile-keys.v1";

/** The secret-store entry holding a profile's own keys. */
export function ownKeysEntry(profileId: string): string {
  return `${OWN_PREFIX}.${profileId}`;
}

export function isOwnKeysEntry(storedKey: string): boolean {
  return storedKey.startsWith(`${OWN_PREFIX}.`);
}

export function readOwnKeys(profileId: string): Partial<Record<KeyField, string>> {
  try {
    const parsed = JSON.parse(getSecret(ownKeysEntry(profileId)) ?? "{}") as unknown;
    if (!parsed || typeof parsed !== "object") return {};
    const out: Partial<Record<KeyField, string>> = {};
    for (const [f, v] of Object.entries(parsed as Record<string, unknown>)) {
      if (isKeyField(f) && typeof v === "string" && v) out[f] = v;
    }
    return out;
  } catch {
    return {};
  }
}

export function writeOwnKey(profileId: string, field: KeyField, value: string): void {
  const keys = readOwnKeys(profileId);
  const next = value.trim();
  if ((keys[field] ?? "") === next) return;
  if (next) keys[field] = next;
  else delete keys[field];
  setSecret(ownKeysEntry(profileId), Object.keys(keys).length > 0 ? JSON.stringify(keys) : null);
}

function linked(profileId: string): boolean {
  return readLocalRoster().find((p) => p.id === profileId)?.settingsLinked !== false;
}

/** The primary profile's keys, as its settings hold them. */
export function primaryKeys(): Partial<Record<KeyField, string>> {
  const primary = primaryProfileId();
  if (!primary) return {};
  return pickKeys(loadEffective(primary, linked(primary)));
}

function pickKeys(settings: Settings): Partial<Record<KeyField, string>> {
  const s = settings as unknown as Record<string, unknown>;
  const out: Partial<Record<KeyField, string>> = {};
  for (const f of KEY_FIELDS) {
    const v = s[f];
    if (typeof v === "string" && v) out[f] = v;
  }
  return out;
}

/** Whether a profile that isn't the primary is active: only then do its keys differ from the settings. */
function choosing(profileId: string): boolean {
  const primary = primaryProfileId();
  return !!primary && primary !== profileId;
}

/**
 * `settings`, as the active profile `profileId` reads them: each key from the primary or the
 * profile's own. The primary's settings come back as they are.
 */
export function resolveKeys(settings: Settings, profileId: string): Settings {
  if (!choosing(profileId)) return settings;
  const primary = primaryProfileId()!;
  // Linked profiles share the primary's stored settings, and these are the freshest copy of them.
  let theirs: Partial<Record<KeyField, string>> | null =
    linked(profileId) && linked(primary) ? pickKeys(settings) : null;
  const own = readOwnKeys(profileId);
  const out = { ...settings } as unknown as Record<string, unknown>;
  for (const f of KEY_FIELDS) {
    out[f] =
      sourceOf(profileId, f) === "primary" ? ((theirs ??= primaryKeys())[f] ?? "") : (own[f] ?? "");
  }
  return out as unknown as Settings;
}

/**
 * A settings change made while `profileId` is active, without its keys when that profile
 * isn't the primary: a key it uses of its own is kept with its own keys; one it takes from
 * the primary isn't its to change.
 */
export function routeKeyPatch(patch: Partial<Settings>, profileId: string): Partial<Settings> {
  if (!choosing(profileId)) return patch;
  let rest: Record<string, unknown> | null = null;
  for (const f of KEY_FIELDS) {
    if (!(f in patch)) continue;
    rest ??= { ...(patch as Record<string, unknown>) };
    const v = rest[f];
    delete rest[f];
    if (sourceOf(profileId, f) === "own") writeOwnKey(profileId, f, typeof v === "string" ? v : "");
  }
  return (rest as Partial<Settings> | null) ?? patch;
}

/**
 * The stored copy other code reads the active settings from (harbor.settings) gets the keys
 * the active profile uses, not the shared settings' ones.
 */
export function mirrorResolvedKeys(resolved: Settings, profileId: string): void {
  if (!choosing(profileId)) return;
  const kept = readSettingsSecrets(MIRROR_KEY) ?? {};
  const fields = { ...kept.fields };
  const s = resolved as unknown as Record<string, unknown>;
  for (const f of KEY_FIELDS) {
    const v = s[f];
    if (typeof v === "string" && v) fields[f] = v;
    else delete fields[f];
  }
  writeSettingsSecrets(MIRROR_KEY, {
    ...kept,
    fields: Object.keys(fields).length > 0 ? fields : undefined,
  });
}

registerCredentialItems(KEY_FIELDS, (profileId, item, primary) => {
  if (!isKeyField(item) || profileId === primary) return false;
  const theirs = primaryKeys()[item] ?? "";
  const own = readOwnKeys(profileId)[item];
  if (own) return own !== theirs;
  // A profile with settings of its own kept its keys there: a different one becomes its own.
  if (linked(profileId)) return false;
  const mine = pickKeys(loadEffective(profileId, false))[item];
  if (!mine || mine === theirs) return false;
  writeOwnKey(profileId, item, mine);
  return true;
});
