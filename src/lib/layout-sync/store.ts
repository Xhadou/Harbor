import { isNuvioProviderActive } from "@/lib/active-profile-id";
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import { loadEffective, sourceKeyFor, storeBlobFor } from "@/lib/settings/profile-store";
import type { Settings } from "@/lib/settings";

/**
 * Injected by SettingsProvider, for the same reason the roster store is injected by
 * ProfilesProvider: the provider holds settings in React state and rewrites its own blob
 * on every change, so an external localStorage write to the ACTIVE profile is silently
 * clobbered on the next render. That goes for every profile sharing the active one's
 * settings too. A write for any other profile is safe to do on disk, because no live state
 * is holding it.
 */
export type LayoutStore = {
  activeProfileId: () => string;
  isLinked: (profileId: string) => boolean;
  readActive: () => Settings;
  writeActive: (patch: Partial<Settings>) => void;
};

/** What SettingsProvider holds: the live settings and whose they are. */
export type LiveSettings = {
  source: () => { profileId: string; linked: boolean };
  switchTo: (profileId: string, linked: boolean) => void;
  read: () => Settings;
  write: (patch: Partial<Settings>) => void;
};

/**
 * A pull brings the profiles before their settings, and nothing is rendered in between. So a
 * switch between shared and own settings made on another device is followed as soon as the
 * store is asked, or one profile's settings would be written into another's.
 */
export function liveLayoutStore(live: LiveSettings): LayoutStore {
  const linkedOf = (profileId: string) => {
    const profile = readLocalRoster().find((p) => p.id === profileId);
    return profile && profile.settingsLinked !== false;
  };
  const source = () => {
    const { profileId, linked } = live.source();
    // With Nuvio every profile uses the same settings (settings-profile-bridge.tsx).
    const now = isNuvioProviderActive() ? linked : (linkedOf(profileId) ?? linked);
    if (now !== linked) live.switchTo(profileId, now);
    return live.source();
  };
  return {
    activeProfileId: () => source().profileId,
    isLinked: (profileId) => {
      const { profileId: active, linked } = source();
      return profileId === active ? linked : (linkedOf(profileId) ?? true);
    },
    readActive: live.read,
    writeActive: live.write,
  };
}

let store: LayoutStore | null = null;

export function configureLayoutStore(next: LayoutStore | null): void {
  store = next;
}

export function layoutWired(): boolean {
  return store != null;
}

const keyOf = (from: LayoutStore, id: string) => sourceKeyFor(id, from.isLinked(id));

/** Whether the live state holds `profileId`'s settings: it is the active profile, or shares them. */
function isLive(from: LayoutStore, profileId: string): boolean {
  const active = from.activeProfileId();
  return profileId === active || keyOf(from, profileId) === keyOf(from, active);
}

/** The profiles that use the same settings as `profileId`, itself included. */
export function sharingSettings(profileId: string): string[] {
  const from = store;
  if (!from) return [];
  const key = keyOf(from, profileId);
  return readLocalRoster()
    .map((p) => p.id)
    .filter((id) => keyOf(from, id) === key);
}

export function readSettingsFor(profileId: string): Settings | null {
  if (!store) return null;
  if (isLive(store, profileId)) return store.readActive();
  try {
    return loadEffective(profileId, store.isLinked(profileId));
  } catch {
    return null;
  }
}

/**
 * A LINKED profile resolves to harbor.settings.shared, so its layout genuinely belongs
 * to every other linked profile too. That is not a bug to route around here: it is what
 * settingsLinked means, and two linked profiles converging on one layout is correct.
 * Per-profile layouts only diverge once a profile is unlinked.
 */
export function writeSettingsFor(profileId: string, patch: Partial<Settings>): boolean {
  if (!store) return false;
  if (isLive(store, profileId)) {
    store.writeActive(patch);
    return true;
  }
  try {
    const linked = store.isLinked(profileId);
    storeBlobFor({ ...loadEffective(profileId, linked), ...patch }, profileId, linked);
    return true;
  } catch {
    return false;
  }
}
