import stremioLogo from "@/assets/stremio.png";
import nuvioLogo from "@/assets/nuvio.webp";
import { useT } from "@/lib/i18n";
import { useSettings } from "@/lib/settings";
import { isNuvioProviderActive } from "@/lib/active-profile-id";
import { sessionEnded } from "@/lib/theme-auth";
import { Section, settingsAnchor, useSettingsActiveContext } from "@/views/settings/shared";
import { ROW_ACTION, ROW_ACTION_PRIMARY } from "@/views/settings/kit";

export function SignedOutHero({ onSignIn }: { onSignIn: (mode: "register" | "signin") => void }) {
  const t = useT();
  const { setActive } = useSettingsActiveContext();
  const { settings } = useSettings();
  const ended = sessionEnded();
  const isNuvio = settings.accountProvider === "nuvio" || isNuvioProviderActive();
  return (
    <Section title={t("Harbor account")}>
      <div className="hset-account-welcome">
        <div className="flex min-w-0 flex-col items-start gap-6">
          <div className="flex flex-col gap-3">
            <h3 className="text-[28px] font-semibold leading-[34px] tracking-[-0.65px] text-ink">
              {ended ? t("You've been signed out.") : t("A little more you.")}
            </h3>
            <p className="max-w-[34ch] text-[16px] leading-[25px] text-ink-muted">
              {ended
                ? t("Nothing on this Mac is syncing. Sign in again and it carries on.")
                : t("Keep your settings and profiles in sync across your devices.")}
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-3">
            {!ended && (
              <button
                type="button"
                onClick={() => onSignIn("register")}
                className={ROW_ACTION_PRIMARY}
              >
                {t("Create your account")}
              </button>
            )}
            <button
              type="button"
              onClick={() => onSignIn("signin")}
              className={ended ? ROW_ACTION_PRIMARY : ROW_ACTION}
            >
              {t("Sign in")}
            </button>
          </div>
        </div>
      </div>
      <div className="flex flex-wrap items-center gap-x-6 gap-y-4 border-t border-edge-soft py-6">
        <img
          src={isNuvio ? nuvioLogo : stremioLogo}
          alt=""
          className="h-8 w-8 shrink-0 object-contain rounded-md"
        />
        <div className="min-w-[220px] flex-1">
          <p className="text-[15.5px] font-medium leading-[23px] text-ink">
            {isNuvio ? t("Bringing your Nuvio library?") : t("Bringing your Stremio library?")}
          </p>
          <p className="mt-1 text-[15px] leading-[22px] text-ink-muted">
            {isNuvio
              ? t("Connect Nuvio to sync your profiles, watchlist, and addons.")
              : t("Connect Stremio to bring in your library and addons.")}
          </p>
        </div>
        <button
          type="button"
          className={ROW_ACTION}
          onClick={() => setActive("account", settingsAnchor(isNuvio ? "Nuvio" : "Stremio"))}
        >
          {isNuvio ? t("Open Nuvio settings") : t("Open Stremio settings")}
        </button>
      </div>
    </Section>
  );
}
