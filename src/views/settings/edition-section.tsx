import { useRef, type ReactNode } from "react";
import { mb } from "@/components/update/update-card";
import { Swap } from "@/components/update/update-surface";
import { confirmAction } from "@/lib/confirm-action";
import { useT } from "@/lib/i18n";
import {
  switchToSwift,
  useEditionSwitch,
  type SwitchFailure,
  type SwitchState,
} from "@/lib/updater/edition-switch";
import { useUpdate } from "@/lib/updater/use-update";
import { ROW_ACTION, SettingRow } from "./kit";
import { RowNote, Section } from "./shared";

/** The two Mac editions of Harbor, and the change to the Swift one. This app is the React one. */
export function EditionSection() {
  const t = useT();
  const state = useEditionSwitch();
  const update = useUpdate().status;
  const updating = update === "downloading" || update === "installing";
  const busy = state.status !== "idle" && state.status !== "failed";
  const failed = state.status === "failed";

  const change = async () => {
    const sure = await confirmAction({
      title: t("Switch to the Swift edition?"),
      message: t(
        "Harbor downloads the Swift edition, replaces this one and opens again. You stay signed in, and your settings, profiles and progress come along with your Harbor account. You can switch back in Settings. What you downloaded here stays on disk, but isn't in the Swift edition's list.",
      ),
      confirmLabel: t("Switch to {edition}", { edition: "Swift" }),
    });
    if (sure) void switchToSwift();
  };

  return (
    <Section
      title={t("Edition")}
      subtitle={t(
        "Harbor for the Mac comes in two editions. They share your Harbor account and are updated together.",
      )}
    >
      <SettingRow
        label="Swift"
        desc={
          <>
            {t("Made for the Mac: lighter and quicker.")}
            <Unfold open={busy || failed || updating}>
              <Swap k={failed ? "failed" : busy ? "busy" : "updating"}>
                {failed ? (
                  <Failure reason={state.reason} />
                ) : busy ? (
                  <Progress state={state} />
                ) : (
                  <span>{t("Finish the update first, then you can switch.")}</span>
                )}
              </Swap>
            </Unfold>
          </>
        }
      >
        <button
          type="button"
          onClick={() => void (failed ? switchToSwift() : change())}
          disabled={busy || updating}
          className={ROW_ACTION}
        >
          <Swap k={failed ? "again" : "switch"}>
            {failed ? t("Try again") : t("Switch to {edition}", { edition: "Swift" })}
          </Swap>
        </button>
      </SettingRow>
      <SettingRow
        label={
          <span className="inline-flex flex-wrap items-center gap-2">
            React
            <span className="rounded-[6px] bg-raised px-2 text-[12px] font-semibold leading-[20px] text-ink">
              {t("In use")}
            </span>
          </span>
        }
        desc={t("The Harbor you know.")}
      />
    </Section>
  );
}

function Failure({ reason }: { reason: SwitchFailure }) {
  const t = useT();
  return (
    <span role="alert">
      <RowNote>
        {reason === "feed"
          ? t("The Swift edition couldn't be found. Check your connection, then try again.")
          : reason === "older"
            ? t(
                "The Swift edition on offer is older than this Harbor. Try again after its next update.",
              )
            : reason === "download"
              ? t("The download broke off. Check your connection, then try again.")
              : reason === "signature"
                ? t("The download isn't a genuine Harbor file, so nothing was changed.")
                : reason === "install"
                  ? t(
                      "Harbor couldn't be replaced where it is. Move it to the Applications folder, then try again.",
                    )
                  : t("The Swift edition is in place. Quit Harbor and open it again.")}
      </RowNote>
    </span>
  );
}

function Progress({ state }: { state: SwitchState }) {
  const t = useT();
  const loading = state.status === "downloading" ? state : null;
  const part = loading?.totalBytes ? loading.downloadedBytes / loading.totalBytes : 0;
  const share = state.status === "installing" ? 1 : Math.min(1, part);
  const pct = Math.round(share * 100);
  return (
    <span className="flex max-w-[420px] flex-col gap-2 tabular-nums">
      <span className="flex justify-between gap-4 text-ink">
        {state.status === "installing"
          ? t("Installing. Harbor will restart.")
          : loading
            ? t("Downloading {pct}%", { pct })
            : t("Checking…")}
        {!!loading?.totalBytes && (
          <span className="text-ink-subtle">
            {t("update.of", {
              downloaded: mb(loading.downloadedBytes),
              total: mb(loading.totalBytes),
            })}
          </span>
        )}
      </span>
      <span
        role="progressbar"
        aria-label={t("update.downloading")}
        aria-valuenow={pct}
        className="block h-1 overflow-hidden rounded-full bg-edge"
      >
        <span
          className="block h-full rounded-full bg-ink transition-[width] duration-300 ease-linear"
          style={{ width: `${share * 100}%` }}
        />
      </span>
    </span>
  );
}

/** Opens to its content's height, and closes over the content it had. */
function Unfold({ open, children }: { open: boolean; children: ReactNode }) {
  const last = useRef(children);
  if (open) last.current = children;
  return (
    <span
      inert={!open}
      className={`grid transition-[grid-template-rows,opacity] duration-500 ease-[cubic-bezier(0.32,0.72,0,1)] motion-reduce:transition-none ${
        open ? "grid-rows-[1fr] opacity-100" : "grid-rows-[0fr] opacity-0"
      }`}
    >
      <span className="block min-h-0 overflow-hidden">
        <span className="block pt-2.5">{last.current}</span>
      </span>
    </span>
  );
}
