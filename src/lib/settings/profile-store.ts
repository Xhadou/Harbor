import { loadStoredSettings, parseStoredSettings } from "./load";
import { setItemWithRecovery, setItemWithRecoveryDetailed } from "@/lib/storage-recovery";
import type { Settings } from "./types";
import { copySettingsSecrets, takeSecrets, writeSettingsSecrets } from "./secret-fields";

export const MIRROR_KEY = "harbor.settings";
export const SHARED_KEY = "harbor.settings.shared";
let lastSavedAt = 0;

export function profileKey(id: string): string {
  return `harbor.settings.${id}`;
}

export function sourceKeyFor(profileId: string, linked: boolean): string {
  return linked ? SHARED_KEY : profileKey(profileId);
}

export function serializeSettings(settings: Settings): string {
  return JSON.stringify(settings);
}

export function seedSharedFromLegacy(): void {
  try {
    if (localStorage.getItem(SHARED_KEY)) return;
    const legacy = localStorage.getItem(MIRROR_KEY);
    if (legacy) {
      localStorage.setItem(SHARED_KEY, legacy);
      copySettingsSecrets(MIRROR_KEY, SHARED_KEY);
    }
  } catch {
    return;
  }
}

export function loadEffective(profileId: string, linked: boolean): Settings {
  const key = sourceKeyFor(profileId, linked);
  if (localStorage.getItem(key) != null) return loadStoredSettings(key);
  if (localStorage.getItem(SHARED_KEY) != null) return loadStoredSettings(SHARED_KEY);
  if (localStorage.getItem(MIRROR_KEY) != null) return loadStoredSettings(MIRROR_KEY);
  return loadStoredSettings(key);
}

export function recoverableLegacyBlob(): string | null {
  return localStorage.getItem(SHARED_KEY) ?? localStorage.getItem(MIRROR_KEY);
}

function readActiveSourceForRecovery(): { profileId: string; linked: boolean } {
  try {
    const raw = localStorage.getItem("harbor.profiles.v1");
    if (!raw) return { profileId: "default", linked: true };
    const s = JSON.parse(raw) as {
      profiles?: Array<{ id: string; settingsLinked?: boolean }>;
      activeId?: string | null;
    };
    const id = s.activeId || "default";
    const p = s.profiles?.find((x) => x.id === id);
    return { profileId: id, linked: p?.settingsLinked !== false };
  } catch {
    return { profileId: "default", linked: true };
  }
}

export function applyLegacyToActive(): boolean {
  const blob = recoverableLegacyBlob();
  if (blob == null) return false;
  const from = localStorage.getItem(SHARED_KEY) != null ? SHARED_KEY : MIRROR_KEY;
  const { profileId, linked } = readActiveSourceForRecovery();
  const source = sourceKeyFor(profileId, linked);
  const ok = setItemWithRecovery(source, blob);
  setItemWithRecovery(MIRROR_KEY, blob);
  if (source !== from) copySettingsSecrets(from, source);
  if (from !== MIRROR_KEY) copySettingsSecrets(from, MIRROR_KEY);
  return ok;
}

export function persistEffective(settings: Settings, profileId: string, linked: boolean): string {
  const source = sourceKeyFor(profileId, linked);
  lastSavedAt = Math.max(Date.now(), lastSavedAt + 1);
  const stored = JSON.parse(serializeSettings(settings)) as Record<string, unknown>;
  // Keys and tokens are kept apart, in the secret store; every stored copy leaves them out.
  const secrets = takeSecrets(stored);
  writeSettingsSecrets(source, secrets);
  writeSettingsSecrets(MIRROR_KEY, secrets);
  const json = JSON.stringify({
    ...stored,
    _savedAt: lastSavedAt,
    _savedSource: source,
  });
  const ok = setItemWithRecoveryDetailed(source, json).ok;
  setItemWithRecoveryDetailed(MIRROR_KEY, json);
  if (!ok) {
    console.error(
      `[settings] blob of ${json.length} chars did not persist in browser storage; disk backup required`,
    );
  }
  return json;
}

/** Changes a profile's stored settings while another profile is on: the mirror stays the active one's. */
export function storeBlobFor(settings: Settings, profileId: string, linked: boolean): void {
  const source = sourceKeyFor(profileId, linked);
  lastSavedAt = Math.max(Date.now(), lastSavedAt + 1);
  const stored = JSON.parse(serializeSettings(settings)) as Record<string, unknown>;
  writeSettingsSecrets(source, takeSecrets(stored));
  setItemWithRecovery(
    source,
    JSON.stringify({ ...stored, _savedAt: lastSavedAt, _savedSource: source }),
  );
}

/** A failed browser write must not hide a newer disk copy on the next launch. */
export function recoverSettingsFile(
  raw: string | null,
  profileId: string,
  linked: boolean,
): Settings | null {
  if (!raw) return null;
  try {
    const disk = JSON.parse(raw);
    if (!disk || typeof disk !== "object" || Array.isArray(disk)) return null;
    const source = sourceKeyFor(profileId, linked);
    if (disk._savedSource && disk._savedSource !== source) return null;
    const existing = localStorage.getItem(source) ?? localStorage.getItem(MIRROR_KEY);
    if (existing) {
      const local = JSON.parse(existing);
      // Legacy files have no ordering information: keep the browser copy.
      if (!(typeof disk._savedAt === "number" && disk._savedAt > (local?._savedAt ?? 0)))
        return null;
    }
    const { settings } = parseStoredSettings(raw, source);
    setItemWithRecoveryDetailed(source, raw);
    setItemWithRecoveryDetailed(MIRROR_KEY, raw);
    // Hydrate directly even if browser storage is still full.
    return settings;
  } catch {
    return null;
  }
}

export function forkToProfile(profileId: string): void {
  const shared = localStorage.getItem(SHARED_KEY) ?? localStorage.getItem(MIRROR_KEY);
  if (shared == null) return;
  setItemWithRecovery(profileKey(profileId), shared);
  copySettingsSecrets(
    localStorage.getItem(SHARED_KEY) != null ? SHARED_KEY : MIRROR_KEY,
    profileKey(profileId),
  );
}

type Linkable = { id: string; settingsLinked?: boolean };

/**
 * Another device gave a profile settings of its own: they start from the shared ones here too.
 * What is stored for it can be from an earlier time it had its own, and would pass for choices
 * made on this device since.
 */
export function forkNewlyOwn(before: Linkable[], after: Linkable[]): void {
  const shared = new Set(before.filter((p) => p.settingsLinked !== false).map((p) => p.id));
  for (const p of after) if (p.settingsLinked === false && shared.has(p.id)) forkToProfile(p.id);
}

export function dropProfileBlob(profileId: string): void {
  try {
    localStorage.removeItem(profileKey(profileId));
    writeSettingsSecrets(profileKey(profileId), null);
  } catch {
    return;
  }
}
