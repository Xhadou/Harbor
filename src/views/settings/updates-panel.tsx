import { useT } from "@/lib/i18n";
import { ExperimentalChangelog } from "@/components/update/experimental-changelog";
import { isLinuxDesktop, isMacDesktop } from "@/lib/platform";
import { Section } from "./shared";
import { BetaChannelRow, ModifyInstallationRow, UpdatesRow } from "./advanced-panel";
import { RollbackRow } from "./rollback-row";
import { BuildFeedback } from "./build-feedback";
import { BackupRow } from "./backup-row";
import { SettingsRecoverRow } from "./settings-recover-row";
import { ExperimentalBuildsSection } from "./experimental-builds-section";
import { readBetaReturnContext } from "@/lib/updater/beta-return";
import { useExperimentalAccess } from "@/lib/updater/experimental-access";

const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

export function UpdatesPanel() {
  const t = useT();
  const supportsInAppUpdates = isTauri && !isLinuxDesktop();
  const experimentalInstalled = readBetaReturnContext(__APP_VERSION__) !== null;
  const experimentalAccess = useExperimentalAccess();

  return (
    <>
      {/* The Mac's releases are built here and published on GitHub: no upstream test
          builds, installer or build ratings. */}
      {!isMacDesktop() && <ExperimentalChangelog />}
      {supportsInAppUpdates && (
        <Section
          title={t("Updates")}
          subtitle={
            isMacDesktop()
              ? t(
                  "Harbor checks its releases on GitHub for new versions. Nothing downloads until you choose to, and a dismissed update never nags you again.",
                )
              : t(
                  "Harbor checks harborcommunity.site for new versions and installs them in place. Nothing installs until you choose to, and a dismissed update never nags you again.",
                )
          }
        >
          <UpdatesRow />
          <BetaChannelRow />
          {!isMacDesktop() && <ModifyInstallationRow />}
          {!experimentalInstalled && <RollbackRow />}
          {!isMacDesktop() && <BuildFeedback />}
        </Section>
      )}

      {!isMacDesktop() && (experimentalAccess || experimentalInstalled) && (
        <ExperimentalBuildsSection />
      )}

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
