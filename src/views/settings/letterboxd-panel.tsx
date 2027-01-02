import { ExternalLink, Loader2, Plus, Trash2 } from "./icons";
import { useState } from "react";
import { useSettings } from "@/lib/settings";
import { installStremboxd, removeStremboxd, STREMBOXD_SITE } from "@/lib/stremboxd/addon";
import { useLetterboxd } from "@/lib/stremboxd/provider";
import { openUrl } from "@/lib/window";
import { useT } from "@/lib/i18n";
import { Section, ToggleRow } from "./shared";
import { SettingGroup, SettingRow } from "./kit";
import { SButton } from "./ui";

export function LetterboxdPanel() {
  const t = useT();
  const { settings, update } = useSettings();
  const { isConnected, ready, addons } = useLetterboxd();
  const [address, setAddress] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const run = async (failed: string, work: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try {
      await work();
    } catch (e) {
      setError(t(e instanceof Error ? e.message : failed));
    }
    setBusy(false);
  };

  const add = () =>
    run("Install failed.", async () => {
      await installStremboxd(address);
      setAddress("");
    });

  const remove = () =>
    run("Couldn't remove. Try again.", async () => {
      await removeStremboxd(addons);
      // Removed on purpose, so the "set up again" line has nothing to say.
      update({ letterboxd: { ...settings.letterboxd, enabled: false } });
    });

  const site = (
    <SButton onClick={() => openUrl(STREMBOXD_SITE)}>
      <ExternalLink size={18} />
      {t("Open stremboxd.com")}
    </SButton>
  );

  return (
    <Section
      title={t("Letterboxd")}
      subtitle={t("Letterboxd comes into Loaf as an addon, with an address from stremboxd.com.")}
    >
      <SettingGroup label={t("Connection")}>
        {isConnected ? (
          <SettingRow
            wide
            label={t("Connected")}
            desc={t("The Stremboxd addon is installed. Change what it shows on stremboxd.com.")}
            warn={error ?? undefined}
          >
            <div className="flex flex-wrap items-center gap-2.5">
              {site}
              <SButton variant="danger" onClick={remove} disabled={busy}>
                <Trash2 size={18} />
                {t("Remove")}
              </SButton>
            </div>
          </SettingRow>
        ) : ready ? (
          <>
            <SettingRow
              label={t("Get your address")}
              desc={t("Set up what you want on stremboxd.com and copy the address it gives you.")}
              warn={
                settings.letterboxd.enabled
                  ? t("Letterboxd has to be set up again with an address from stremboxd.com.")
                  : undefined
              }
            >
              {site}
            </SettingRow>
            <SettingRow
              wide
              label={t("Addon address")}
              desc={t("Paste the address from stremboxd.com.")}
              warn={error ?? undefined}
            >
              <div className="flex w-full max-w-[520px] flex-wrap items-center gap-2.5">
                <input
                  type="text"
                  value={address}
                  onChange={(e) => setAddress(e.target.value)}
                  onKeyDown={(e) => e.key === "Enter" && !busy && address.trim() && void add()}
                  placeholder="https://…/manifest.json"
                  spellCheck={false}
                  autoComplete="off"
                  className="h-11 min-w-[220px] flex-1 rounded-[10px] border border-edge-soft bg-elevated px-4 text-[16.5px] text-ink outline-none placeholder:text-ink-subtle/55 focus-visible:border-edge focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
                />
                <SButton variant="primary" onClick={add} disabled={busy || !address.trim()}>
                  {busy ? <Loader2 size={18} className="animate-spin" /> : <Plus size={18} />}
                  {t("Add")}
                </SButton>
              </div>
            </SettingRow>
          </>
        ) : null}
      </SettingGroup>

      <SettingGroup label={t("On screen")}>
        <ToggleRow
          label={t("Blur comments and reviews by default")}
          sub={t(
            "Comments and reviews on detail pages stay blurred until you reveal them, even when they are not tagged as spoilers. This one switch covers Trakt and Letterboxd.",
          )}
          value={!!settings.blurComments}
          onChange={(on) => update({ blurComments: on })}
        />
      </SettingGroup>
    </Section>
  );
}
