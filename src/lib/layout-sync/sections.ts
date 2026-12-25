// Concrete modules, never the @/lib/profile-sync barrel. The barrel re-exports
// ProfileSyncRunner, which imports this layer's register module, so going through it
// would close a cycle whose only protection is evaluation order.
import { dropFromQueue, queueEntries } from "@/lib/profile-sync/queue";
import { registerSection } from "@/lib/profile-sync/sections";
import type { ProfileSectionKey, SectionAdapter } from "@/lib/profile-sync/types";
import { DEFAULT as DEFAULT_SETTINGS } from "@/lib/settings/defaults";
import { primaryProfileId } from "@/lib/active-profile-id";
import { PRIMARY_SETTING_FIELDS, isPlainSyncedSetting, pickKnownSettings } from "./settings-fields";
import { vaultSection } from "./vault-section";
import { vaultKeysSection, vaultLinkSection } from "@/lib/profile-sync/vault-keys";
import { devicesSection } from "@/lib/profile-sync/sessions";
import { privateSections } from "./private-sections";
import type { Settings } from "@/lib/settings";
import { agreeSettings, keepUnsent } from "./settings-agreed";
import { repairSettings, settingsRepaired } from "./settings-repair";
import { layoutWired, readSettingsFor, writeSettingsFor } from "./store";

/**
 * Which Settings field each synced section carries. Only fields that live INSIDE the
 * settings blob are here. The install-global stores (pinned catalogs, page collection
 * rows, detail layout, per-page row configs) have no profile scope
 * at all on disk yet, so adapting them would sync one device's layout onto every
 * profile of every other device. They stay unregistered until they are scoped, and an
 * unregistered section is never transmitted and never applied.
 */
const SETTINGS_SECTIONS: Partial<Record<ProfileSectionKey, keyof Settings>> = {
  home: "homeRows",
  anime: "animeRows",
  nav: "navCustomization",
  services: "streaming",
};

/**
 * Returning null rather than a default means "this device has nothing to say", which the
 * engine treats as structurally empty and holds instead of pushing. That matters: an
 * adapter that answered with DEFAULT_SETTINGS.homeRows while the store was still loading
 * would look like a deliberate reset and overwrite the account.
 */
function settingsSection(field: keyof Settings): SectionAdapter {
  return {
    read: (profileId) => {
      if (!layoutWired()) return null;
      return readSettingsFor(profileId)?.[field] ?? null;
    },
    write: (profileId, value) => {
      if (!layoutWired()) return false;
      if (value == null || typeof value !== "object" || Array.isArray(value)) return false;
      return writeSettingsFor(profileId, { [field]: value } as Partial<Settings>);
    },
  };
}

/** What `profileId`'s own `settings` section carries. */
function carries(profileId: string): (field: string) => boolean {
  const primary = profileId === primaryProfileId();
  return (field) =>
    isPlainSyncedSetting(field) && (primary || !PRIMARY_SETTING_FIELDS.includes(field));
}

/**
 * Every setting that is neither the machine's own, nor sealed, nor carried by a section
 * above. Each is a choice of its own, so one changed here outlives another device's change to
 * a different one.
 */
const plainSettingsSection: SectionAdapter = {
  read: (profileId) => {
    const settings = readSettingsFor(profileId);
    if (!settings) return null;
    return pickKnownSettings(settings, DEFAULT_SETTINGS, carries(profileId));
  },
  write: (profileId, value) => {
    if (value == null || typeof value !== "object" || Array.isArray(value)) return false;
    const patch = pickKnownSettings(value, DEFAULT_SETTINGS, carries(profileId));
    return writeSettingsFor(profileId, patch as Partial<Settings>);
  },
  repair: (profileId, value, arriving) => {
    const settings = readSettingsFor(profileId);
    if (!settings) return null;
    const mine = pickKnownSettings(settings, DEFAULT_SETTINGS, carries(profileId));
    return repairSettings(profileId, mine, value, DEFAULT_SETTINGS, arriving);
  },
  keep: (profileId, value) => {
    const settings = readSettingsFor(profileId);
    if (!settings) return value;
    const mine = pickKnownSettings(settings, DEFAULT_SETTINGS, carries(profileId));
    return keepUnsent(profileId, mine, value);
  },
  agreed: (profileId, value) => {
    agreeSettings(profileId, value);
    settingsRepaired(profileId);
  },
};

export function registerLayoutSections(): void {
  for (const [section, field] of Object.entries(SETTINGS_SECTIONS)) {
    if (!field) continue;
    registerSection(section as ProfileSectionKey, settingsSection(field));
  }
  // Library tags, Continue Watching, watched marks and who watched what: sealed.
  for (const [section, adapter] of Object.entries(privateSections)) {
    registerSection(section, adapter);
  }
  registerSection("settings", plainSettingsSection);
  // Only the TV Settings page ever sent this one, and it no longer does (settings-repair.ts).
  for (const { key } of queueEntries()) if (key.endsWith(":playerlayout")) dropFromQueue(key);
  registerSection("vault", vaultSection);
  registerSection("vaultkeys", vaultKeysSection);
  registerSection("vaultlink", vaultLinkSection);
  registerSection("devices", devicesSection);
}

/** The settings fields a change to which must mark a section dirty. */
export const SYNCED_SETTINGS_FIELDS = Object.entries(SETTINGS_SECTIONS).map(
  ([section, field]) => [section as ProfileSectionKey, field as keyof Settings] as const,
);
