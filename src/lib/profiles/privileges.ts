import { activeProfileId, primaryProfileId } from "@/lib/active-profile-id";
import { DEFAULT_SECONDARY_PRIVILEGES } from "@/lib/settings/defaults";
import { sourceKeyFor } from "@/lib/settings/profile-store";
import type { SecondaryProfilePrivileges, Settings } from "@/lib/settings/types";

/**
 * The permissions as the primary's stored settings have them, for when another profile is on:
 * that one's own copy of the field may be an old one, or the defaults.
 */
function primaryGrants(): Partial<SecondaryProfilePrivileges> | null {
  const primary = primaryProfileId();
  if (!primary || primary === activeProfileId()) return null;
  try {
    const { profiles } = JSON.parse(localStorage.getItem("harbor.profiles.v1") ?? "{}") as {
      profiles?: Array<{ id: string; settingsLinked?: boolean }>;
    };
    const linked = profiles?.find((p) => p.id === primary)?.settingsLinked !== false;
    const raw = localStorage.getItem(sourceKeyFor(primary, linked));
    return raw ? (JSON.parse(raw).secondaryPrivileges ?? null) : null;
  } catch {
    return null;
  }
}

export function getSecondaryPrivileges(
  settings?: Partial<
    Pick<Settings, "accountProvider" | "secondaryPrivileges" | "nuvioSecondaryPrivileges">
  > | null,
  isNuvioOverride?: boolean,
): SecondaryProfilePrivileges {
  let isNuvio = typeof isNuvioOverride === "boolean" ? isNuvioOverride : false;
  if (typeof isNuvioOverride !== "boolean") {
    if (settings?.accountProvider) {
      isNuvio = settings.accountProvider === "nuvio";
    } else {
      try {
        const explicit = localStorage.getItem("harbor.account-provider");
        isNuvio =
          explicit === "nuvio" ||
          Boolean(
            !explicit &&
            localStorage.getItem("harbor.settings.shared")?.includes('"accountProvider":"nuvio"'),
          );
      } catch {}
    }
  }

  let sharedBlob: {
    secondaryPrivileges?: Partial<SecondaryProfilePrivileges> | null;
    nuvioSecondaryPrivileges?: Partial<SecondaryProfilePrivileges> | null;
  } | null = null;
  try {
    const raw =
      localStorage.getItem("harbor.settings.shared") ?? localStorage.getItem("harbor.settings");
    if (raw) sharedBlob = JSON.parse(raw);
  } catch {}

  const directSource = isNuvio
    ? settings?.nuvioSecondaryPrivileges
    : (primaryGrants() ?? settings?.secondaryPrivileges);
  if (directSource) return { ...DEFAULT_SECONDARY_PRIVILEGES, ...directSource };

  const sharedSource = isNuvio
    ? sharedBlob?.nuvioSecondaryPrivileges
    : sharedBlob?.secondaryPrivileges;
  if (sharedSource) return { ...DEFAULT_SECONDARY_PRIVILEGES, ...sharedSource };

  return { ...DEFAULT_SECONDARY_PRIVILEGES };
}
