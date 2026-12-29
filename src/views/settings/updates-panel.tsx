import { useT } from "@/lib/i18n";
import { isHarborDesktop, isMacDesktop } from "@/lib/platform";
import { Section } from "./shared";
import { BetaChannelRow, UpdatesRow } from "./advanced-panel";
import { RollbackRow } from "./rollback-row";
import { BuildFeedback } from "./build-feedback";
import { BackupRow } from "./backup-row";
import { SettingsRecoverRow } from "./settings-recover-row";
import { EditionSection } from "./edition-section";

const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

export function UpdatesPanel() {
  const t = useT();
  const supportsInAppUpdates = isTauri;

  return (
    <>
      {/* The Mac's releases are built here and published on GitHub: no installer or
          build ratings. */}
      {supportsInAppUpdates && (
        <Section
          title={t("Updates")}
          subtitle={
            isHarborDesktop()
              ? t(
                  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.",
                )
              : t(
                  "Harbor checks for new versions and installs them in place. Nothing installs until you choose to, and a dismissed update never nags you again.",
                )
          }
        >
          <UpdatesRow />
          <BetaChannelRow />
          <RollbackRow />
          {!isHarborDesktop() && <BuildFeedback />}
        </Section>
      )}

      {isMacDesktop() && (isTauri || import.meta.env.DEV) && <EditionSection />}

      <Section
        title={t("Backup & restore")}
        subtitle={t(
          "Export your entire Harbor setup to a single file, then restore it on a new computer or keep it as a backup. Everything is included except your Stremio sign-in.",
        )}
      >
        <SettingsRecoverRow />
        <BackupRow />
      </Section>
    </>
  );
}
