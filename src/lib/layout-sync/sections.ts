// Concrete modules, never the @/lib/profile-sync barrel. The barrel re-exports
// ProfileSyncRunner, which imports this layer's register module, so going through it
// would close a cycle whose only protection is evaluation order.
import { dropFromQueue, queueEntries } from "@/lib/profile-sync/queue";
import { markSectionDirty } from "@/lib/profile-sync/scheduler";
import { registerSection } from "@/lib/profile-sync/sections";
import type { ProfileSectionKey, SectionAdapter } from "@/lib/profile-sync/types";
import { DEFAULT as DEFAULT_SETTINGS } from "@/lib/settings/defaults";
import { primaryProfileId } from "@/lib/profile-sync/account-signins";
import {
  PRIMARY_SETTING_FIELDS,
  SETTINGS_SECTIONS,
  isPlainSyncedSetting,
  pickKnownSettings,
} from "./settings-fields";
import { vaultSection } from "./vault-section";
import { vaultKeysSection, vaultLinkSection } from "@/lib/profile-sync/vault-keys";
import { devicesSection } from "@/lib/profile-sync/sessions";
import { privateSections } from "./private-sections";
import type { Settings } from "@/lib/settings";
import { agreeSettings, keepUnsent } from "./settings-agreed";
import { cutShort, repairSettings, settingsRepaired } from "./settings-repair";
import { layoutWired, readSettingsFor, sharingSettings, writeSettingsFor } from "./store";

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
    sharedWith: sharingSettings,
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
  sharedWith: sharingSettings,
  cutShort: (profileId, value) => {
    const settings = readSettingsFor(profileId);
    if (!settings || !value || typeof value !== "object") return false;
    return cutShort(
      value as Record<string, unknown>,
      pickKnownSettings(settings, DEFAULT_SETTINGS, carries(profileId)),
    );
  },
};

export function registerLayoutSections(): void {
  for (const [section, field] of Object.entries(SETTINGS_SECTIONS)) {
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

/** The sections a change to these settings belongs in. */
export function sectionsOf(patch: Partial<Settings>): ProfileSectionKey[] {
  const own = Object.entries(SETTINGS_SECTIONS).filter(([, field]) => field in patch);
  const sections = own.map(([section]) => section as ProfileSectionKey);
  if (Object.keys(patch).some(isPlainSyncedSetting)) sections.push("settings");
  return sections;
}

/**
 * The write-side trigger: `profileId`, whose settings are live, had these changed on this device.
 * Every profile sharing them has a document of its own with them, so each of those is sent.
 */
export function markSettingsChanged(profileId: string, patch: Partial<Settings>): void {
  const sharing = sharingSettings(profileId);
  for (const section of sectionsOf(patch)) {
    // Before the providers are up there is only the profile on screen to go by.
    if (sharing.length === 0) markSectionDirty(section);
    for (const id of sharing) markSectionDirty(section, id);
  }
}
