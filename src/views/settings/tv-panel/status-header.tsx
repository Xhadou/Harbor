import { useEffect, useState } from "react";
import { CloudOff } from "../icons";
import { useT } from "@/lib/i18n";
import { useProfiles } from "@/lib/profiles";
import { useSyncStatus } from "@/lib/profile-sync/use-sync-status";
import { settingsAnchor, useSettingsActiveContext } from "../shared";
import { SettingRow } from "../kit";
import { SButton } from "../ui";
import { readTvSync } from "./sync-read";
import { pushTvNow, tvSyncReady, tvWiresBlocked, type TvWireName } from "./store";

function BlockedBanner({ blocked }: { blocked: TvWireName[] }) {
  const t = useT();
  return (
    <div className="flex items-start gap-3 rounded-[10px] bg-danger/15 px-4 py-3.5">
      <CloudOff size={18} strokeWidth={2.2} className="mt-[3px] shrink-0 text-danger" />
      <div className="flex min-w-0 flex-col gap-1">
        <span className="text-[16.5px] font-medium leading-[24px] tracking-[-0.1px] text-danger">
          {t("This page cannot reach your TV")}
        </span>
        <span className="max-w-[70ch] text-[15.5px] font-normal leading-[22px] text-ink-muted">
          {t(
            "Some TV settings cannot sync in this build. Your changes remain saved on this computer.",
          )}{" "}
          {t("Affected settings:")}{" "}
          <span className="font-medium text-ink">
            {blocked
              .map((wire) => t(wire === "settings" ? "TV options" : "Player layout"))
              .join(", ")}
          </span>
          .
        </span>
      </div>
    </div>
  );
}

function Dot({ tone }: { tone: "on" | "off" | "warn" }) {
  const cls = tone === "on" ? "bg-accent" : tone === "warn" ? "bg-danger" : "bg-ink-subtle";
  return <span className={`h-2 w-2 shrink-0 rounded-full ${cls}`} />;
}

export function TvStatusHeader() {
  const t = useT();
  const status = useSyncStatus();
  const { activeProfile, activeId } = useProfiles();
  const { setActive } = useSettingsActiveContext();
  const [now, setNow] = useState(() => Date.now());
  const blocked = tvWiresBlocked();
  const ready = tvSyncReady();

  useEffect(() => {
    const id = window.setInterval(() => setNow(Date.now()), 15000);
    return () => window.clearInterval(id);
  }, []);

  const scoped = !!activeId && activeId !== "default";

  const read = readTvSync(status, { ready, scoped, now });

  return (
    <div
      id={settingsAnchor("The link to your TV")}
      className="flex flex-col gap-3 border-b border-edge-soft pb-5"
    >
      {blocked.length > 0 && <BlockedBanner blocked={blocked} />}
      <SettingRow
        icon={<Dot tone={read.tone} />}
        label={
          scoped && activeProfile
            ? t("TV settings for {name}", { name: activeProfile.name })
            : t("TV settings sync")
        }
        desc={t(read.line)}
      >
        <SButton
          onClick={pushTvNow}
          disabled={!ready || !scoped || !status.armed || !!read.fix || status.phase === "pushing"}
        >
          {status.phase === "pushing" ? t("Syncing…") : t("Sync now")}
        </SButton>
        {read.fix && (
          <SButton
            variant="primary"
            onClick={() => setActive("account", settingsAnchor("Harbor account"))}
          >
            {t("Open Harbor account")}
          </SButton>
        )}
      </SettingRow>
    </div>
  );
}
