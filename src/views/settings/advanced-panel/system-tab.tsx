import { useT } from "@/lib/i18n";
import { isWindowsDesktop } from "@/lib/platform";
import { Section } from "../shared";
import { TrayRow } from "../tray-row";
import { HarborLinksRow } from "../harbor-links-row";
import { DownloadsSection } from "../player-panel";
import { DesktopOnlyBlock, isTauri } from "../player-panel/internals";

export function SystemTab() {
  const t = useT();
  return (
    <>
      <Section
        title={t("Downloads")}
        subtitle={t("Choose where videos are saved, and how their folders are organized.")}
      >
        {isTauri ? (
          <DownloadsSection />
        ) : (
          <div data-tv-skip="">
            <DesktopOnlyBlock>
              <DownloadsSection />
            </DesktopOnlyBlock>
          </div>
        )}
      </Section>

      {isTauri && (
        <Section
          title={t("Window behavior")}
          subtitle={t("Choose what happens when you close, minimize, or switch away from Harbor.")}
        >
          <TrayRow />
        </Section>
      )}

      {isTauri && isWindowsDesktop() && (
        <Section title={t("Harbor links")}>
          <HarborLinksRow />
        </Section>
      )}
    </>
  );
}
