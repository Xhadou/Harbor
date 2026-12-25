import { useEffect, useSyncExternalStore } from "react";
import { useT } from "@/lib/i18n";
import { isMacDesktop, isWindowsDesktop } from "@/lib/platform";
import { installerMode, resumedInstallerPhase } from "@/lib/updater/installer-plan";
import {
  downloadVersionInstaller,
  resolveSavedInstaller,
  revealInstaller,
  type InstallerProgress,
} from "@/lib/updater/version-download";
import { versionDownloadSession, type InstallerPhase } from "@/lib/updater/version-download-state";
import { installerUrl, type VersionEntry } from "@/lib/updater/versions";
import { openUrl } from "@/lib/window";
import { ArrowDownToLine, FolderOpen } from "../icons";
import { SButton } from "../ui";

const IS_TAURI = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

export function VersionDownloadButton({
  entry,
  label,
  title,
  variant = "secondary",
}: {
  entry: VersionEntry;
  label: string;
  title?: string;
  variant?: "secondary" | "primary";
}) {
  const t = useT();
  const url = installerUrl(entry);
  const mode = installerMode(entry, {
    tauri: IS_TAURI,
    mac: isMacDesktop(),
    windows: isWindowsDesktop(),
  });
  const session = versionDownloadSession(entry.version, url, mode);
  const { phase, progress, savedPath } = useSyncExternalStore(
    session.subscribe,
    session.snapshot,
    session.snapshot,
  );
  const setPhase = (phase: InstallerPhase) => session.set({ phase });
  const setProgress = (progress: InstallerProgress) => session.set({ progress });
  const setSavedPath = (savedPath: string) => session.set({ savedPath });

  useEffect(() => {
    const initial = session.snapshot();
    if (initial.phase === "downloading") return;
    let live = true;
    if (!IS_TAURI || mode === "browser" || !url) {
      session.set({ phase: "idle" });
      return;
    }
    void (async () => {
      const saved = await resolveSavedInstaller(entry.version, url);
      if (!live || session.snapshot() !== initial) return;
      const next = resumedInstallerPhase(mode, saved !== null);
      session.set({ phase: next, savedPath: saved });
    })().catch(() => {
      if (live && session.snapshot() === initial) session.set({ phase: "idle" });
    });
    return () => {
      live = false;
    };
  }, [entry.version, mode, url, session]);

  if (!url) return null;

  const percent =
    progress.total && progress.total > 0
      ? Math.min(100, Math.round((progress.received / progress.total) * 100))
      : null;

  const start = async () => {
    if (session.snapshot().phase !== "idle") return;
    if (IS_TAURI && mode !== "browser") {
      const report = (next: InstallerProgress) => {
        setProgress(next);
        setPhase("downloading");
      };
      setPhase("downloading");
      setProgress({ received: 0, total: null });
      try {
        const path = await downloadVersionInstaller(entry, url, report);
        setSavedPath(path);
        setPhase("saved");
        void revealInstaller(path).catch(() => {});
        return;
      } catch {
        setPhase("idle");
      }
    }
    openUrl(url);
  };

  if (phase === "downloading") {
    return (
      <span className="text-[12px] leading-relaxed text-ink-subtle">
        {percent !== null ? t("Downloading {pct}%", { pct: percent }) : t("Downloading…")}
      </span>
    );
  }

  if (phase === "saved") {
    return (
      <SButton variant={variant} onClick={() => savedPath && void revealInstaller(savedPath)}>
        <FolderOpen size={16} strokeWidth={2.4} /> {t("Show in folder")}
      </SButton>
    );
  }

  return (
    <SButton
      variant={variant}
      onClick={() => void start()}
      title={title}
      disabled={phase === "checking"}
    >
      <ArrowDownToLine size={16} strokeWidth={2.4} /> {label}
    </SButton>
  );
}
