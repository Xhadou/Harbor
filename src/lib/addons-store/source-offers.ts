import { loadInstalled } from "@/lib/addon-store";
import { userAddons } from "@/lib/addons";
import { resolveEffectiveStremioAuthKey } from "@/lib/auth";
import { isAdultAddon, listAddons, type SAAddon } from "@/lib/providers/stremio-addons";
import { isAdultText } from "./adult-filter";

export type SourceOffer = {
  id: string;
  name: string;
  logo?: string;
  manifestUrl: string;
  /** It has an options page, which opens in place of adding it as it is. */
  configurable: boolean;
};

export type AddonRef = { id: string; transportUrl: string };

const MAX_OFFERS = 6;

function findsFilmsOrShows({ manifest }: SAAddon): boolean {
  return (manifest.resources ?? []).some((resource) => {
    if (typeof resource === "string") {
      return resource === "stream" && playsHere(manifest.types);
    }
    return resource.name === "stream" && playsHere(resource.types ?? manifest.types);
  });
}

function playsHere(types: string[] | undefined): boolean {
  return (types ?? []).some((type) => type === "movie" || type === "series");
}

/** The directory's own order is kept; nothing is known here about any one add-on. */
export function pickSourceOffers(directory: SAAddon[], have: AddonRef[]): SourceOffer[] {
  const taken = new Set(have.flatMap((a) => [a.id, a.transportUrl]));
  const offers: SourceOffer[] = [];
  for (const addon of directory) {
    const { manifest, manifestUrl } = addon;
    if (!manifest?.id || !manifest.name || !manifestUrl || !findsFilmsOrShows(addon)) continue;
    if (isAdultAddon(addon) || isAdultText(manifest.id, manifest.name)) continue;
    if (taken.has(manifest.id) || taken.has(manifestUrl)) continue;
    taken.add(manifest.id);
    const hints = manifest.behaviorHints;
    offers.push({
      id: manifest.id,
      name: manifest.name,
      logo: manifest.logo,
      manifestUrl,
      configurable: hints?.configurable === true || hints?.configurationRequired === true,
    });
    if (offers.length === MAX_OFFERS) break;
  }
  return offers;
}

/** The best-starred add-ons that find streams and that the profile doesn't have. */
export async function loadSourceOffers(authKey: string | null): Promise<SourceOffer[]> {
  const key = resolveEffectiveStremioAuthKey(authKey);
  const [directory, account] = await Promise.all([
    listAddons({ limit: 50, sort_by: "stars", order: "desc", nsfw: "exclude" }),
    key ? userAddons(key).catch(() => []) : [],
  ]);
  return pickSourceOffers(directory.addons, [
    ...loadInstalled(),
    ...account.map((a) => ({ id: a.manifest.id, transportUrl: a.transportUrl })),
  ]);
}
