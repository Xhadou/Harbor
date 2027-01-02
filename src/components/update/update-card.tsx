import {
  ArrowDownToLine,
  Check,
  ChevronDown,
  Loader2,
  RotateCw,
  X,
  type LucideIcon,
} from "lucide-react";
import type { ReactNode } from "react";
import {
  closeUpdatePanel,
  dismissJustUpdated,
  dismissUpdate,
  downloadUpdate,
  installUpdate,
  openManualDownload,
  retryUpdate,
  type UpdateState,
} from "@/lib/updater/use-update";
import { updateNotes } from "@/lib/updater/update-notes";
import { useT } from "@/lib/i18n";
import { Swap } from "./update-surface";
import { useSmoothProgress } from "./use-smooth-progress";

export function mb(bytes: number): string {
  return `${(bytes / 1024 / 1024).toFixed(0)} MB`;
}

/** The card's face. `done` is the one shown after Loaf has reopened on the new version. */
export function UpdateCard({ u, done }: { u: UpdateState; done: UpdateState["justUpdated"] }) {
  const t = useT();
  const status = done ? "done" : u.status;
  const from = done ? done.from : __APP_VERSION__;
  const to = done ? done.version : u.version;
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
            className="absolute end-2.5 top-2.5 flex h-8 w-8 items-center justify-center rounded-full border border-white/15 bg-black/30 text-white/90 transition-colors hover:bg-black/55 hover:text-white active:bg-black/70"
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
  const version = done ? done.version : u.version;
  const title =
    status === "done"
      ? t("Up to date")
      : status === "downloaded"
        ? t("update.ready")
        : status === "installing"
          ? t("update.installing")
          : status === "downloading"
            ? t("update.downloading")
            : status === "error"
              ? u.installFailed
                ? t("Finish updating Loaf")
                : t("update.failed")
              : t("update.available");
  return (
    <div className="flex flex-col gap-3">
      <div>
        <div className="text-[15px] font-semibold text-ink">{title}</div>
        {version && (
          <div className="flex items-center gap-2 text-[12.5px] text-ink-subtle">
            <span>
              {t("update.harborVersion", { version })}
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
          {t("update.restartAuto")}
        </div>
      )}

      {status === "error" && <Failure u={u} />}
      <Actions u={u} done={!!done} />
    </div>
  );
}

/** What changed. */
export function UpdateNotes({ u, done }: { u: UpdateState; done: UpdateState["justUpdated"] }) {
  if (!done && u.status !== "available") return null;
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
    </div>
  );
}

function Actions({ u, done }: { u: UpdateState; done: boolean }) {
  const t = useT();
  if (done)
    return (
      <Row>
        <Primary icon={Check} onClick={dismissJustUpdated}>
          {t("Done")}
        </Primary>
      </Row>
    );
  if (u.status === "available")
    return (
      <Row>
        <Ghost onClick={dismissUpdate}>{t("update.later")}</Ghost>
        <Primary icon={ArrowDownToLine} onClick={() => void downloadUpdate()}>
          {t("update.download")}
        </Primary>
      </Row>
    );
  if (u.status === "downloaded")
    return (
      <Row>
        <Ghost onClick={dismissUpdate}>{t("update.later")}</Ghost>
        <Primary icon={RotateCw} onClick={() => void installUpdate()}>
          {t("update.installRestart")}
        </Primary>
      </Row>
    );
  if (u.status !== "error") return null;
  const installer = u.installFailed;
  return (
    <div className="flex flex-col gap-2.5">
      <Row>
        <Ghost onClick={closeUpdatePanel}>{t("common.close")}</Ghost>
        {installer ? (
          <Primary icon={ArrowDownToLine} onClick={() => void openManualDownload()}>
            {t("Download installer")}
          </Primary>
        ) : (
          <Primary icon={RotateCw} onClick={() => void retryUpdate()} busy={u.retrying}>
            {t("Retry")}
          </Primary>
        )}
      </Row>
      {u.errorStep === "download" && (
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

export function Row({ children }: { children: ReactNode }) {
  return <div className="flex flex-wrap items-center justify-end gap-2 pt-1">{children}</div>;
}

export function Primary({
  children,
  onClick,
  busy,
  icon: Icon,
}: {
  children: ReactNode;
  onClick: () => void;
  busy?: boolean;
  icon?: LucideIcon;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={busy}
      className="flex min-h-9 items-center justify-center gap-2 rounded-full bg-ink px-4 py-2 text-[13px] font-semibold text-canvas transition-opacity hover:opacity-90 active:opacity-75 disabled:opacity-60"
    >
      {busy ? (
        <Loader2 size={15} className="animate-spin" />
      ) : (
        Icon && <Icon size={15} strokeWidth={2.4} aria-hidden />
      )}
      {children}
    </button>
  );
}

export function Ghost({ children, onClick }: { children: ReactNode; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="flex min-h-9 items-center rounded-full border border-ink/10 bg-ink/[0.08] px-4 py-2 text-[13px] font-semibold text-ink transition-colors hover:bg-ink/15 active:bg-ink/20"
    >
      {children}
    </button>
  );
}
