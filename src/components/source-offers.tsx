import { useEffect, useState } from "react";
import { AddonLogo, resolveAddonLogo } from "@/components/addon-logo";
import { openInstallerViewport } from "@/components/installer-viewport";
import { manifestToConfigureUrl } from "@/lib/addon-store";
import { loadSourceOffers, type SourceOffer } from "@/lib/addons-store/source-offers";
import { useAuth } from "@/lib/auth";
import { useT } from "@/lib/i18n";

/** Empty while the directory is read, and when it has nothing to say. */
export function useSourceOffers(wanted: boolean): SourceOffer[] {
  const { authKey } = useAuth();
  const [offers, setOffers] = useState<SourceOffer[]>([]);
  useEffect(() => {
    if (!wanted) return;
    let gone = false;
    const read = () =>
      loadSourceOffers(authKey).then(
        (found) => {
          if (!gone) setOffers(found);
        },
        () => {},
      );
    void read();
    window.addEventListener("harbor:addons-changed", read);
    return () => {
      gone = true;
      window.removeEventListener("harbor:addons-changed", read);
    };
  }, [wanted, authKey]);
  return offers;
}

/** Unfolds when the directory has answered; until then it takes no room. */
export function SourceOffers({
  offers,
  adding,
  onAdd,
}: {
  offers: SourceOffer[];
  /** The address of the one being added. */
  adding: string | null;
  onAdd: (manifestUrl: string) => void;
}) {
  const t = useT();
  const open = offers.length > 0;
  return (
    <div
      inert={!open}
      className={`grid transition-[grid-template-rows,opacity] duration-500 ease-[cubic-bezier(0.32,0.72,0,1)] motion-reduce:transition-none ${
        open ? "grid-rows-[1fr] opacity-100" : "grid-rows-[0fr] opacity-0"
      }`}
    >
      <div className="min-h-0 overflow-hidden">
        <ul className="mac-setup-list mb-4">
          {offers.map((offer) => (
            <li key={offer.id}>
              <AddonLogo
                addonId={offer.id}
                addonName={offer.name}
                manifestLogo={resolveAddonLogo(offer.logo, offer.manifestUrl)}
              />
              <span className="min-w-0 flex-1 truncate">{offer.name}</span>
              <button
                type="button"
                disabled={adding !== null}
                aria-label={`${offer.configurable ? t("Set up") : t("Add")}: ${offer.name}`}
                onClick={() =>
                  offer.configurable
                    ? openInstallerViewport(
                        manifestToConfigureUrl(offer.manifestUrl),
                        offer.name,
                        resolveAddonLogo(offer.logo, offer.manifestUrl),
                      )
                    : onAdd(offer.manifestUrl)
                }
                className="mac-btn mac-btn-secondary flex shrink-0"
              >
                {offer.configurable
                  ? t("Set up")
                  : adding === offer.manifestUrl
                    ? t("Adding…")
                    : t("Add")}
              </button>
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
