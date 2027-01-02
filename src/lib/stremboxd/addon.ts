import { installFromUrl, setAddonEnabled, uninstallAddon } from "@/lib/addon-store";
import { fetchCatalogRow, type Addon } from "@/lib/addons";
import type { Meta } from "@/lib/cinemeta";

// Stremboxd's developer allows another app one thing: installing an address its user got from
// stremboxd.com, and using it as a Stremio addon. So nothing here builds an address or calls
// their server for anything else.

export const STREMBOXD_ADDON_ID = "community.stremboxd";
export const STREMBOXD_SITE = "https://stremboxd.com";

export function stremboxdAddons(addons: Addon[]): Addon[] {
  return addons.filter((a) => a.manifest?.id === STREMBOXD_ADDON_ID);
}

function announce(installed: boolean): void {
  window.dispatchEvent(
    new CustomEvent("harbor:addons-changed", {
      detail: { id: STREMBOXD_ADDON_ID, installed },
    }),
  );
}

export async function installStremboxd(address: string): Promise<void> {
  const { addon } = await installFromUrl(address, { onlyId: STREMBOXD_ADDON_ID });
  // A copy switched off earlier would otherwise stay off and read as not connected.
  setAddonEnabled(addon.transportUrl, true);
  announce(true);
}

export async function removeStremboxd(addons: Addon[]): Promise<void> {
  for (const a of addons) await uninstallAddon(a.manifest.id, a.transportUrl);
  announce(false);
}

/** The films of the address's watchlist; null when it has none. */
export async function loadLetterboxdWatchlist(addon: Addon): Promise<Meta[] | null> {
  const catalog = addon.manifest.catalogs?.find((c) => c.id.includes("watchlist"));
  if (!catalog) return null;
  const load = await fetchCatalogRow(addon, catalog);
  if (!load.ok) throw new Error("watchlist");
  return load.value?.metas ?? [];
}
