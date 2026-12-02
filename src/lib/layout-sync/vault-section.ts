// Concrete modules, never the @/lib/profile-sync barrel (see sections.ts).
import { markSectionDirty } from "@/lib/profile-sync/scheduler";
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import type { SectionAdapter } from "@/lib/profile-sync/types";
import {
  isSealedVault,
  onVaultKeyChanged,
  openVault,
  sealVault,
  vaultKeyFor,
  type SealedVault,
} from "@/lib/profile-sync/vault-crypto";
import { DEFAULT as DEFAULT_SETTINGS } from "@/lib/settings/defaults";
import type { Settings } from "@/lib/settings";
import { currentAuthor, subscribeAuthor } from "@/lib/theme-auth";
import { SEALED_SETTING_FIELDS, pickKnownSettings } from "./settings-fields";
import { readSettingsFor, writeSettingsFor } from "./store";

/** This device's last seal per profile. Ciphertext only; the read side of the section. */
const CACHE_PREFIX = "harbor.sync.vault.";
const STREMIO_PREFIX = "harbor.auth.";
const SEALED = new Set<string>(SEALED_SETTING_FIELDS);

export const STREMIO_SESSION_ADOPTED = "harbor:stremio-session-adopted";

type VaultPayload = {
  /** The profile's own Stremio session, as stored under harbor.auth.<profileId>. */
  stremio?: { authKey: string; user: unknown };
  /** Sealed settings that hold something. */
  settings?: Record<string, unknown>;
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
  const settings = readSettingsFor(profileId);
  if (settings) {
    const picked = pickKnownSettings(settings, DEFAULT_SETTINGS, (f) => SEALED.has(f));
    for (const [field, value] of Object.entries(picked)) {
      if (isEmptyValue(value)) continue;
      (out.settings ??= {})[field] = value;
    }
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

function readCache(profileId: string): SealedVault | null {
  try {
    const raw = localStorage.getItem(CACHE_PREFIX + profileId);
    const parsed = raw ? (JSON.parse(raw) as unknown) : null;
    return isSealedVault(parsed) ? parsed : null;
  } catch {
    return null;
  }
}

async function accountKey(): Promise<CryptoKey | null> {
  return vaultKeyFor(currentAuthor()?.id);
}

/** Reseal one profile when what it holds changed, and queue it for the account. */
export async function refreshVault(profileId: string): Promise<void> {
  const key = await accountKey();
  if (!key) return;
  const payload = buildVaultPayload(profileId);
  if (!payload.stremio && !payload.settings) return;
  const cached = readCache(profileId);
  if (cached) {
    const before = await openVault(key, cached);
    if (JSON.stringify(before) === JSON.stringify(payload)) return;
  }
  const sealed = await sealVault(key, payload);
  try {
    localStorage.setItem(CACHE_PREFIX + profileId, JSON.stringify(sealed));
  } catch {
    return;
  }
  markSectionDirty("vault", profileId);
}

let timer: ReturnType<typeof setTimeout> | null = null;

/** Debounced: sign-ins and settings saves come in bursts. */
export function scheduleVaultRefresh(delayMs = 1500): void {
  if (timer) clearTimeout(timer);
  timer = setTimeout(() => {
    timer = null;
    for (const p of readLocalRoster()) void refreshVault(p.id);
  }, delayMs);
}

export const STREMIO_SESSION_CHANGED = "harbor:stremio-session-changed";

/** Reseal whenever something the vault carries may have changed. Returns a stop. */
export function startVaultTriggers(): () => void {
  const refresh = () => scheduleVaultRefresh();
  window.addEventListener(STREMIO_SESSION_CHANGED, refresh);
  const offKey = onVaultKeyChanged(refresh);
  const offAuthor = subscribeAuthor(refresh);
  refresh();
  return () => {
    window.removeEventListener(STREMIO_SESSION_CHANGED, refresh);
    offKey();
    offAuthor();
  };
}

export const vaultSection: SectionAdapter = {
  read: (profileId) => readCache(profileId),
  write: (profileId, value) => {
    if (!isSealedVault(value)) return true;
    void (async () => {
      const key = await accountKey();
      if (!key) return;
      const payload = await openVault(key, value);
      // Sealed under another password: this device reseals its own on the next change.
      if (payload == null) return;
      applyVaultPayload(profileId, payload);
      scheduleVaultRefresh();
    })();
    return true;
  },
};
