import { ChevronDown, Loader2, X } from "lucide-react";
import type { ReactNode } from "react";
import {
  closeUpdatePanel,
  dismissJustUpdated,
  dismissUpdate,
  downloadUpdate,
  installUpdate,
  openHandoffDownload,
  openManualDownload,
  retryUpdate,
  type UpdateState,
} from "@/lib/updater/use-update";
import { experimentalReleaseNote } from "@/lib/updater/experimental-notes";
import { updateNotes } from "@/lib/updater/update-notes";
import { isWindowsDesktop } from "@/lib/platform";
import { useT } from "@/lib/i18n";
import { RichNote } from "./rich-notes";
import { Swap } from "./update-surface";
import { useSmoothProgress } from "./use-smooth-progress";

export function mb(bytes: number): string {
  return `${(bytes / 1024 / 1024).toFixed(0)} MB`;
}

/** The card's face. `done` is the one shown after Harbor has reopened on the new version. */
export function UpdateCard({ u, done }: { u: UpdateState; done: UpdateState["justUpdated"] }) {
  const t = useT();
  const status = done ? "done" : u.status;
  const from = done ? done.from : __APP_VERSION__;
  const to = done ? done.version : (u.experimentalVersion ?? u.version);
  const glide = useSmoothProgress(u.progress, status === "downloading");
  // Where the sun stands: at the old version, crossing with the download, or arrived.
  const sun =
    status === "downloading" || status === "error"
      ? 14 + glide * 72
      : status === "available"
        ? 14
        : 86;

  return (
    <div className="w-[372px] max-w-[calc(100vw-2.5rem-2px)]">
      <div
        className="harbor-update-sky relative h-[132px]"
        {...(status === "downloading"
          ? {
              role: "progressbar",
              "aria-label": t("update.downloading"),
              "aria-valuenow": Math.round(u.progress * 100),
            }
          : {})}
      >
        <div
          aria-hidden
          style={{ insetInlineStart: `calc(${sun}% - 11px)` }}
          className={`harbor-update-sun absolute top-[84px] h-[22px] w-[22px] rounded-full ${
            status === "installing" || (status === "downloading" && !u.totalBytes)
              ? "animate-pulse"
              : ""
          }`}
        />
        {from && from !== to && <Version className="start-4">{from}</Version>}
        <Version className="end-4">{to}</Version>
        {status !== "installing" && (
          <button
            type="button"
            onClick={done ? dismissJustUpdated : closeUpdatePanel}
            aria-label={t(status === "downloading" ? "chrome.minimize" : "common.close")}
            className="absolute end-2 top-2 flex h-8 w-8 items-center justify-center rounded-full text-white/75 transition-colors hover:bg-white/15 hover:text-white"
          >
            {status === "downloading" ? <ChevronDown size={16} /> : <X size={16} />}
          </button>
        )}
      </div>
      <div className="p-[18px] pt-3.5">
        <Swap k={status}>
          <Body u={u} done={done} />
        </Swap>
      </div>
    </div>
  );
}

function Version({ className, children }: { className: string; children: ReactNode }) {
  return (
    <span className={`absolute bottom-2 text-[11.5px] font-semibold text-[#2a2336] ${className}`}>
      {children}
    </span>
  );
}

function Body({ u, done }: { u: UpdateState; done: UpdateState["justUpdated"] }) {
  const t = useT();
  const status = done ? "done" : u.status;
  const experimental = !done && u.channel === "experimental";
  const version = done ? done.version : u.version;
  const title =
    status === "done"
      ? t("Up to date")
      : u.intent === "return-beta"
        ? t("Return to beta")
        : status === "downloaded"
          ? t("update.ready")
          : status === "installing"
            ? t("update.installing")
            : status === "downloading"
              ? t("update.downloading")
              : status === "error"
                ? u.installFailed
                  ? t("Finish updating Harbor")
                  : t("update.failed")
                : t("update.available");
  return (
    <div className="flex flex-col gap-3">
      <div>
        <div className="text-[15px] font-semibold text-ink">{title}</div>
        {version && (
          <div className="flex items-center gap-2 text-[12.5px] text-ink-subtle">
            <span>
              {experimental && u.experimentalVersion
                ? t("Experimental {version} · Build {buildId}", {
                    version: u.experimentalVersion,
                    buildId: u.buildId ?? "—",
                  })
                : t("update.harborVersion", { version })}
              {status === "available" && u.size ? ` · ${mb(u.size)}` : ""}
            </span>
            {!done && u.channel === "beta" && (
              <span className="rounded-full bg-accent/15 px-2 py-0.5 text-[10px] font-semibold text-accent">
                {t("Beta")}
              </span>
            )}
          </div>
        )}
      </div>

      {!done && u.handoff && status !== "error" && (
        <p className="text-[12px] leading-relaxed text-ink-subtle">
          {u.handoff.verifiable
            ? t(
                "This one also replaces Harbor's bundled players and tools, so it installs through Harbor Shipyard. Harbor closes, the installer finishes, then Harbor reopens.",
              )
            : t(
                "This one installs through Harbor Shipyard, but the update manifest carries no signature for it. Harbor will not run an installer it cannot verify. Download it and run it yourself.",
              )}
        </p>
      )}

      <UpdateNotes u={u} done={done} />

      {status === "downloading" && (
        <div className="text-center text-[12.5px] tabular-nums text-ink-subtle">
          <div className="text-ink-muted">
            {u.totalBytes > 0
              ? `${t("update.of", {
                  downloaded: mb(u.downloadedBytes),
                  total: mb(u.totalBytes),
                })} · ${Math.round(u.progress * 100)}%`
              : t("update.fetching")}
          </div>
          <div className="mt-1">{t("update.keepUsing")}</div>
        </div>
      )}

      {status === "installing" && (
        <div className="flex items-center gap-2.5 text-[12.5px] text-ink-muted">
          <Loader2 size={16} className="animate-spin text-accent" />
          {u.handoff
            ? t("Harbor is closing. Harbor Shipyard will finish and reopen it.")
            : t("update.restartAuto")}
        </div>
      )}

      {status === "error" && <Failure u={u} />}
      <Actions u={u} done={!!done} />
    </div>
  );
}

/** What changed. An experimental build keeps its notes up while it downloads, for testers. */
export function UpdateNotes({ u, done }: { u: UpdateState; done: UpdateState["justUpdated"] }) {
  const experimental = !done && u.channel === "experimental";
  const wanted =
    !!done ||
    u.status === "available" ||
    (experimental && (u.status === "downloading" || u.status === "downloaded"));
  if (!wanted) return null;
  if (experimental) {
    const rich = experimentalReleaseNote(u.version);
    return (
      <div className="max-h-[168px] overflow-y-auto">
        {rich ? (
          <RichNote note={rich} />
        ) : (
          <p className="whitespace-pre-line text-[12.5px] leading-relaxed text-ink-muted">
            {u.notes?.trim()}
          </p>
        )}
      </div>
    );
  }
  const listed = updateNotes(done ? done.notes : u.notes);
  if (!listed.length) return null;
  return (
    <ul className="flex max-h-[168px] flex-col gap-1.5 overflow-y-auto">
      {listed.map((item, i) => (
        <li key={i} className="flex gap-2.5 text-[13px] leading-snug text-ink">
          <span aria-hidden className="mt-[6px] h-1.5 w-1.5 shrink-0 rounded-full bg-accent" />
          <span className="min-w-0 break-words">{item}</span>
        </li>
      ))}
    </ul>
  );
}

function Failure({ u }: { u: UpdateState }) {
  const t = useT();
  const download = u.errorStep === "download" && !u.installFailed;
  return (
    <div className="text-[12.5px] leading-relaxed text-ink-muted">
      {download ? (
        <>
          <p>{t("The update didn't download. Check your connection, then retry.")}</p>
          {u.error && (
            <p className="mt-1 line-clamp-2 break-all text-[11.5px] text-ink-subtle">{u.error}</p>
          )}
        </>
      ) : (
        <p className="line-clamp-4 break-words">{u.error ?? t("update.errorServer")}</p>
      )}
      {u.installFailed &&
        u.channel !== "experimental" &&
        u.intent !== "return-beta" &&
        isWindowsDesktop() && (
          <p className="mt-1.5 text-ink-subtle">
            {t(
              "Download and run the installer to finish updating. If it keeps failing, run it as administrator once.",
            )}
          </p>
        )}
    </div>
  );
}

function Actions({ u, done }: { u: UpdateState; done: boolean }) {
  const t = useT();
  if (done)
    return (
      <Row>
        <Primary onClick={dismissJustUpdated}>{t("Done")}</Primary>
      </Row>
    );
  if (u.status === "available")
    return (
      <Row>
        <Ghost onClick={dismissUpdate}>{t("update.later")}</Ghost>
        <Primary onClick={() => void downloadUpdate()}>
          {u.handoff && !u.handoff.verifiable ? t("Download installer") : t("update.download")}
        </Primary>
      </Row>
    );
  if (u.status === "downloaded")
    return (
      <Row>
        <Ghost onClick={dismissUpdate}>{t("update.later")}</Ghost>
        <Primary onClick={() => void installUpdate()}>
          {u.handoff ? t("Install and reopen") : t("update.installRestart")}
        </Primary>
      </Row>
    );
  if (u.status !== "error") return null;
  const installer = u.installFailed && u.channel !== "experimental";
  return (
    <div className="flex flex-col gap-2.5">
      <Row>
        <Ghost onClick={closeUpdatePanel}>{t("common.close")}</Ghost>
        {u.intent === "return-beta" ? null : installer ? (
          <Primary onClick={() => void (u.handoff ? openHandoffDownload() : openManualDownload())}>
            {t("Download installer")}
          </Primary>
        ) : (
          <Primary onClick={() => void retryUpdate()} busy={u.retrying}>
            {t("Retry")}
          </Primary>
        )}
      </Row>
      {u.errorStep === "download" && u.channel !== "experimental" && !u.handoff && (
        <button
          type="button"
          onClick={() => void openManualDownload()}
          className="self-center text-[12.5px] text-ink-muted underline underline-offset-4 hover:text-ink"
        >
          {t("Download from GitHub")}
        </button>
      )}
    </div>
  );
}

function Row({ children }: { children: ReactNode }) {
  return <div className="flex items-center gap-2">{children}</div>;
}

function Primary({
  children,
  onClick,
  busy,
}: {
  children: ReactNode;
  onClick: () => void;
  busy?: boolean;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={busy}
      className="flex h-10 flex-1 items-center justify-center gap-2 whitespace-nowrap rounded-xl bg-accent px-4 text-[14px] font-semibold text-canvas transition-[filter] hover:brightness-105"
    >
      {busy && <Loader2 size={15} className="animate-spin" />}
      {children}
    </button>
  );
}

function Ghost({ children, onClick }: { children: ReactNode; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="flex h-10 items-center whitespace-nowrap rounded-xl px-4 text-[14px] font-medium text-ink-muted transition-colors hover:bg-raised hover:text-ink"
    >
      {children}
    </button>
  );
}
