// Concrete modules, never the @/lib/profile-sync barrel (see sections.ts).
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import { enforcePins, pinToSend, takePin, type SharedPin } from "@/lib/profile-sync/shared-pins";
import { makeSealedSection } from "@/lib/profile-sync/sealed-section";
import { forgetVaultKeyOnSignOut } from "@/lib/profile-sync/vault-keys";
import { DEFAULT as DEFAULT_SETTINGS } from "@/lib/settings/defaults";
import type { Settings } from "@/lib/settings";
import { currentAuthor } from "@/lib/theme-auth";
import {
  applySignins,
  applySources,
  buildSignins,
  primaryProfileId,
  sourcesFor,
  startSigninTriggers,
  type Signins,
  type SourceEntry,
} from "@/lib/profile-sync/account-signins";
import {
  isKeyField,
  isOwnKeysEntry,
  primaryKeys,
  readOwnKeys,
  writeOwnKey,
} from "@/lib/profile-sync/profile-keys";
import { subscribeSecretChanges } from "@/lib/secret-store";
import { SEALED_SETTING_FIELDS, pickKnownSettings } from "./settings-fields";
import { readSettingsFor, writeSettingsFor } from "./store";

const STREMIO_PREFIX = "harbor.auth.";
const SEALED = new Set<string>(SEALED_SETTING_FIELDS);

export const STREMIO_SESSION_ADOPTED = "harbor:stremio-session-adopted";

type VaultPayload = {
  /** The profile's own Stremio session, as stored under harbor.auth.<profileId>. */
  stremio?: { authKey: string; user: unknown };
  /** Sealed settings that hold something. */
  settings?: Record<string, unknown>;
  /** The profile's own sign-ins to other services (account-signins.ts), newest change winning. */
  signins?: Signins;
  /** Which sign-ins and keys the profile takes from the primary instead (not on the primary's). */
  sources?: Record<string, SourceEntry>;
  /** The profile's PIN hash (shared-pins.ts). */
  pin?: SharedPin;
  /** The hash of the parent PIN that holds a child's profile. */
  parentPin?: SharedPin;
};

function isEmptyValue(v: unknown): boolean {
  return (
    v == null ||
    v === "" ||
    (Array.isArray(v) && v.length === 0) ||
    (typeof v === "object" && !Array.isArray(v) && Object.keys(v as object).length === 0)
  );
}

function readStremio(profileId: string): VaultPayload["stremio"] {
  try {
    const raw = localStorage.getItem(STREMIO_PREFIX + profileId);
    const s = raw ? (JSON.parse(raw) as { authKey?: unknown; user?: unknown }) : null;
    return s && typeof s.authKey === "string" && s.authKey && s.user
      ? { authKey: s.authKey, user: s.user }
      : undefined;
  } catch {
    return undefined;
  }
}

export function buildVaultPayload(profileId: string): VaultPayload {
  const out: VaultPayload = {};
  const stremio = readStremio(profileId);
  if (stremio) out.stremio = stremio;
  // Another profile's settings are often the primary's (linked); its keys are its own ones.
  const primaryId = primaryProfileId();
  const choosing = !!primaryId && primaryId !== profileId;
  const settings = readSettingsFor(profileId);
  if (settings) {
    const picked = pickKnownSettings(settings, DEFAULT_SETTINGS, (f) => SEALED.has(f));
    for (const [field, value] of Object.entries(picked)) {
      if (isEmptyValue(value) || (choosing && isKeyField(field))) continue;
      (out.settings ??= {})[field] = value;
    }
  }
  if (choosing) {
    for (const [field, value] of Object.entries(readOwnKeys(profileId))) {
      if (value) (out.settings ??= {})[field] = value;
    }
  }
  const signins = buildSignins(profileId);
  if (signins) out.signins = signins;
  const sources = sourcesFor(profileId);
  if (sources) out.sources = sources;
  const pin = pinToSend("own", profileId);
  if (pin) out.pin = pin;
  const parentPin = pinToSend("parent", profileId);
  if (parentPin) out.parentPin = parentPin;
  return out;
}

/**
 * Whether the value here gives way to the other device's: it is missing, or nobody changed it
 * here since the server last had it (`seen`) and someone did elsewhere.
 */
function givesWay(mine: unknown, theirs: unknown, seen: unknown): boolean {
  if (isEmptyValue(mine)) return true;
  if (seen === undefined) return false;
  const same = JSON.stringify(mine) === JSON.stringify(seen);
  return same && JSON.stringify(theirs) !== JSON.stringify(seen);
}

/** A key the server had, that nobody changed here, and that another device has since removed. */
function removedElsewhere(mine: unknown, theirs: unknown, seen: unknown): boolean {
  return theirs === undefined && !isEmptyValue(seen) && mine === seen;
}

/**
 * Takes what this device does not have, and what another device changed that nobody changed
 * here (`seen` is the document the server last held). So a key typed or removed on the TV
 * arrives, and one typed here stays. Signing out on one device does not sign the others out.
 * False when the profile's settings could not be read, so nothing counts as taken.
 */
export function applyVaultPayload(profileId: string, payload: unknown, seen?: unknown): boolean {
  if (!payload || typeof payload !== "object") return true;
  const p = payload as VaultPayload;
  const before = seen && typeof seen === "object" ? (seen as VaultPayload) : undefined;
  // Newest wins for these, wherever they came from; a change here reseals what was sent.
  const tookSignins = p.signins ? applySignins(profileId, p.signins) : false;
  const tookSources = p.sources ? applySources(profileId, p.sources) : false;
  if (tookSignins || tookSources) scheduleVaultRefresh();
  if (p.pin) takePin("own", profileId, p.pin);
  if (p.parentPin) takePin("parent", profileId, p.parentPin);
  const profile = readLocalRoster().find((x) => x.id === profileId);
  const sharesLogin = !!profile?.shareStremioWith;
  const s = p.stremio as { authKey?: unknown; user?: unknown } | undefined;
  if (
    !sharesLogin &&
    s &&
    typeof s.authKey === "string" &&
    s.authKey &&
    s.user &&
    typeof s.user === "object" &&
    givesWay(readStremio(profileId)?.authKey, s.authKey, before?.stremio?.authKey)
  ) {
    try {
      localStorage.setItem(
        STREMIO_PREFIX + profileId,
        JSON.stringify({ authKey: s.authKey, user: s.user }),
      );
      window.dispatchEvent(new CustomEvent(STREMIO_SESSION_ADOPTED, { detail: { profileId } }));
    } catch {
      /* the next pull tries again */
    }
  }
  const incoming = pickKnownSettings(p.settings, DEFAULT_SETTINGS, (f) => SEALED.has(f));
  const had = before?.settings ?? {};
  const removed = Object.keys(had).filter((f) => isKeyField(f) && !p.settings?.[f]);
  if (primaryProfileId() && profileId !== primaryProfileId()) {
    // Another profile's keys are its own ones. A key equal to the primary's is an older
    // build's copy of the shared settings, not one the profile chose.
    const own = readOwnKeys(profileId);
    const theirs = primaryKeys();
    for (const [field, value] of Object.entries(incoming)) {
      if (!isKeyField(field)) continue;
      delete (incoming as Record<string, unknown>)[field];
      if (
        typeof value === "string" &&
        value &&
        value !== theirs[field] &&
        givesWay(own[field], value, had[field])
      )
        writeOwnKey(profileId, field, value);
    }
    for (const field of removed) {
      if (isKeyField(field) && removedElsewhere(own[field], undefined, had[field]))
        writeOwnKey(profileId, field, "");
    }
  }
  const current = readSettingsFor(profileId) as unknown as Record<string, unknown> | null;
  if (!current) return false;
  const patch: Record<string, unknown> = {};
  for (const [field, value] of Object.entries(incoming)) {
    if (!isEmptyValue(value) && givesWay(current[field], value, had[field])) patch[field] = value;
  }
  const primaryId = primaryProfileId();
  if (!primaryId || profileId === primaryId) {
    for (const field of removed) {
      if (removedElsewhere(current[field], incoming[field], had[field])) patch[field] = "";
    }
  }
  if (Object.keys(patch).length > 0) writeSettingsFor(profileId, patch as Partial<Settings>);
  return true;
}

/**
 * The seal is bound to the account and the profile's syncId (local ids differ per device),
 * so the server cannot hand one profile another profile's sign-in. Prefix and binding are
 * the ones the first vault build used, so what it sealed still opens.
 */
const vault = makeSealedSection({
  section: "vault",
  cachePrefix: "harbor.sync.vault.",
  context: (account, syncId) => `${account}|${syncId}`,
  // Settings that could not be read would seal as "no keys", which other devices act on.
  readPlain: (profileId) => (readSettingsFor(profileId) ? buildVaultPayload(profileId) : null),
  applyPlain: applyVaultPayload,
  threeWay: true,
});

/** Debounced: sign-ins and settings saves come in bursts. */
export function scheduleVaultRefresh(delayMs = 1500): void {
  vault.schedule(undefined, delayMs);
}

export const STREMIO_SESSION_CHANGED = "harbor:stremio-session-changed";

/** Reseal when a Stremio sign-in changes; forget the key on a Harbor sign-out. Returns a stop. */
export function startVaultTriggers(): () => void {
  const refresh = () => scheduleVaultRefresh();
  const onSignedOut = (e: Event) => {
    const id = (e as CustomEvent<{ accountId?: string }>).detail?.accountId;
    // The Harbor sign-in is one for every profile, so it is either still here or gone.
    if (id) forgetVaultKeyOnSignOut(id, (accountId) => currentAuthor()?.id === accountId);
  };
  window.addEventListener(STREMIO_SESSION_CHANGED, refresh);
  // A PIN set or removed in the profile editor, or a profile one was waiting for.
  const onProfiles = () => {
    enforcePins();
    refresh();
  };
  window.addEventListener("harbor:profiles-updated", onProfiles);
  enforcePins();
  window.addEventListener("harbor:harbor-signed-out", onSignedOut);
  const stopSignins = startSigninTriggers(refresh);
  const stopKeys = subscribeSecretChanges((key) => {
    if (isOwnKeysEntry(key)) refresh();
  });
  return () => {
    stopSignins();
    stopKeys();
    window.removeEventListener(STREMIO_SESSION_CHANGED, refresh);
    window.removeEventListener("harbor:profiles-updated", onProfiles);
    window.removeEventListener("harbor:harbor-signed-out", onSignedOut);
  };
}

/** The key of the Stremio login the account holds for a profile; null when it was signed out of. */
export async function accountStremioKey(profileId: string): Promise<string | null> {
  const doc = (await vault.peek(profileId)) as VaultPayload | null;
  return doc?.stremio?.authKey ?? null;
}

export const vaultSection = vault.adapter;
