// Concrete modules, never the @/lib/profile-sync barrel (see sections.ts).
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import { makeSealedSection } from "@/lib/profile-sync/sealed-section";
import { forgetVaultKeyOnSignOut } from "@/lib/profile-sync/vault-keys";
import { DEFAULT as DEFAULT_SETTINGS } from "@/lib/settings/defaults";
import type { Settings } from "@/lib/settings";
import { currentAuthor } from "@/lib/theme-auth";
import {
  applySignins,
  buildSignins,
  startSigninTriggers,
  type Signins,
} from "@/lib/profile-sync/account-signins";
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
  /**
   * The account's sign-ins to other services (account-signins.ts), in the primary profile's
   * vault only: they belong to the whole account, and every device has the primary.
   */
  signins?: Signins;
};

function isPrimary(profileId: string): boolean {
  return readLocalRoster().find((x) => x.id === profileId)?.isPrimary === true;
}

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
  const settings = readSettingsFor(profileId);
  if (settings) {
    const picked = pickKnownSettings(settings, DEFAULT_SETTINGS, (f) => SEALED.has(f));
    for (const [field, value] of Object.entries(picked)) {
      if (isEmptyValue(value)) continue;
      (out.settings ??= {})[field] = value;
    }
  }
  if (isPrimary(profileId)) {
    const signins = buildSignins();
    if (signins) out.signins = signins;
  }
  return out;
}

/**
 * Fills what this device does not have and never overwrites what it does: a signed-in
 * profile keeps its own Stremio session, a key typed here stays. Signing out on one
 * device therefore does not sign the others out.
 */
export function applyVaultPayload(profileId: string, payload: unknown): void {
  if (!payload || typeof payload !== "object") return;
  const p = payload as VaultPayload;
  // Newest wins for these, wherever they came from; a change here reseals what was sent.
  if (p.signins && applySignins(p.signins)) scheduleVaultRefresh();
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
    !readStremio(profileId)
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
  const current = readSettingsFor(profileId) as unknown as Record<string, unknown> | null;
  if (!current) return;
  const patch: Record<string, unknown> = {};
  for (const [field, value] of Object.entries(incoming)) {
    if (!isEmptyValue(value) && isEmptyValue(current[field])) patch[field] = value;
  }
  if (Object.keys(patch).length > 0) writeSettingsFor(profileId, patch as Partial<Settings>);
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
  readPlain: buildVaultPayload,
  applyPlain: applyVaultPayload,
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
  window.addEventListener("harbor:harbor-signed-out", onSignedOut);
  const stopSignins = startSigninTriggers(refresh);
  return () => {
    stopSignins();
    window.removeEventListener(STREMIO_SESSION_CHANGED, refresh);
    window.removeEventListener("harbor:harbor-signed-out", onSignedOut);
  };
}

export const vaultSection = vault.adapter;
