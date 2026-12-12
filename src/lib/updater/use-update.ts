import { useSyncExternalStore } from "react";
import { check } from "@tauri-apps/plugin-updater";
import { isContextReview } from "@/lib/context-review";
import { HARBOR_API_BASE } from "@/lib/config/endpoints";
import { t } from "@/lib/i18n";
import {
  normalUpdateChannel,
  selectedUpdateChannel,
  writeUpdateChannel,
  UPDATE_CHANNEL_KEY,
  type UpdateChannel,
} from "./channel";
import { parseExperimentalRelease } from "./experimental";
import {
  currentExperimentalAccess,
  subscribeExperimentalAccess,
  verifyExperimentalAccess,
} from "./experimental-access";

const IS_TAURI = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
const DISMISS_KEY = "harbor.update.dismissed";
const PENDING_KEY = "harbor.update.pending";
const CHECK_INTERVAL_MS = 6 * 60 * 60 * 1000;
const NATIVE_CHECK_TIMEOUT_MS = 15_000;
// The plugin reuses the check's timeout for the whole download unless given another, which
// cut a 200 MB archive off after 15 seconds.
const NATIVE_DOWNLOAD_TIMEOUT_MS = 30 * 60 * 1000;

export type UpdateStatus =
  | "idle"
  | "checking"
  | "available"
  | "downloading"
  | "downloaded"
  | "installing"
  | "uptodate"
  | "unavailable"
  | "error";

export type UpdateState = {
  channel: UpdateChannel;
  buildId: string | null;
  experimentalVersion: string | null;
  status: UpdateStatus;
  version: string | null;
  notes: string | null;
  progress: number;
  downloadedBytes: number;
  totalBytes: number;
  error: string | null;
  installFailed: boolean;
  manualCheck: boolean;
  dismissed: string | null;
  panelOpen: boolean;
  size: number | null;
  errorStep: "check" | "download" | null;
  retrying: boolean;
  justUpdated: { version: string; from: string | null; notes: string | null } | null;
};

function readDismissed(channel = selectedUpdateChannel()): string | null {
  try {
    if (channel === "experimental") return localStorage.getItem(`${DISMISS_KEY}.experimental`);
    return localStorage.getItem(DISMISS_KEY);
  } catch {
    return null;
  }
}

let state: UpdateState = {
  channel: selectedUpdateChannel(),
  buildId: null,
  experimentalVersion: null,
  status: "idle",
  version: null,
  notes: null,
  progress: 0,
  downloadedBytes: 0,
  totalBytes: 0,
  error: null,
  installFailed: false,
  manualCheck: false,
  dismissed: readDismissed(),
  panelOpen: false,
  size: null,
  errorStep: null,
  retrying: false,
  justUpdated: null,
};

type UpdateHandle = {
  version: string;
  body?: string;
  rawJson?: Record<string, unknown>;
  download: (onEvent: (e: DownloadEvent) => void, options?: { timeout?: number }) => Promise<void>;
  install: () => Promise<void>;
  close: () => Promise<void>;
};

type DownloadEvent =
  | { event: "Started"; data?: { contentLength?: number } }
  | { event: "Progress"; data?: { chunkLength?: number } }
  | { event: "Finished" };

let handle: UpdateHandle | null = null;
let releaseDownloadUrl: string | null = null;
let simulated: "ok" | "fail" | null = null;
let revision = 0;
let checkedChannel = selectedUpdateChannel();
const listeners = new Set<() => void>();

function set(patch: Partial<UpdateState>): void {
  state = { ...state, ...patch };
  for (const fn of listeners) fn();
}

function subscribe(fn: () => void): () => void {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

function snapshot(): UpdateState {
  return state;
}

export function useUpdate(): UpdateState {
  return useSyncExternalStore(subscribe, snapshot, snapshot);
}

export function updateAvailable(s: UpdateState): boolean {
  return s.status === "available" || s.status === "downloading" || s.status === "downloaded";
}

function currentRequest(request: number, channel: UpdateChannel): boolean {
  return request === revision && channel === selectedUpdateChannel();
}

function revokeExperimentalAccess(): void {
  if (selectedUpdateChannel() !== "experimental" && state.channel !== "experimental") return;
  if (selectedUpdateChannel() === "experimental") {
    writeUpdateChannel(normalUpdateChannel());
  }
  revision += 1;
  releaseDownloadUrl = null;
  checkedChannel = selectedUpdateChannel();
  if (handle) {
    void handle.close().catch(() => {});
    handle = null;
  }
  set({
    channel: selectedUpdateChannel(),
    buildId: null,
    experimentalVersion: null,
    status: "idle",
    version: null,
    notes: null,
    progress: 0,
    downloadedBytes: 0,
    totalBytes: 0,
    error: null,
    installFailed: false,
    manualCheck: false,
    dismissed: readDismissed(),
    panelOpen: false,
  });
}

async function verifyExperimentalAction(
  request: number,
  selected: UpdateChannel,
): Promise<boolean> {
  const access = await verifyExperimentalAccess();
  if (access === "denied") {
    revokeExperimentalAccess();
    return false;
  }
  if (!currentRequest(request, selected)) return false;
  if (access === "unavailable") {
    set({
      status: "error",
      error: t("Couldn't verify your Harbor account access. Check your connection and try again."),
    });
    return false;
  }
  return true;
}

export function updateChannelLocked(): boolean {
  return state.status === "downloading" || state.status === "installing";
}

export function setUpdateChannel(channel: UpdateChannel): boolean {
  if (channel === "experimental" && !currentExperimentalAccess()) return false;
  if (updateChannelLocked() || !writeUpdateChannel(channel)) return false;
  clearStagedUpdate();
  return true;
}

export function setExperimentalUpdates(enabled: boolean): boolean {
  return setUpdateChannel(enabled ? "experimental" : normalUpdateChannel());
}

async function readExperimentalManifest(path = "latest-experimental.json"): Promise<unknown> {
  // AbortSignal.timeout is unavailable in older supported macOS WebViews.
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 15_000);
  try {
    // Immutable history has no guaranteed browser CORS headers. Use native HTTP
    // for that recheck without changing normal-channel routes or proxying it.
    const manifestFetch =
      path === "latest-experimental.json" ? fetch : (await import("@tauri-apps/plugin-http")).fetch;
    const response = await manifestFetch(`${HARBOR_API_BASE}/updates/${path}`, {
      cache: "no-store",
      signal: controller.signal,
    });
    return response.ok && response.status !== 204 ? await response.json().catch(() => null) : null;
  } finally {
    clearTimeout(timer);
  }
}

export async function checkForUpdate(manual = false): Promise<void> {
  if (isContextReview()) return;
  if (!IS_TAURI) return;
  // The downloaded update package always installs to the real Harbor install
  // location regardless of this build's identifier, so in dev it would silently
  // update and relaunch the user's separately installed release build instead
  // of this one. Never check for updates from a dev build.
  if (import.meta.env.DEV) return;
  if (
    state.status === "checking" ||
    state.status === "downloading" ||
    state.status === "downloaded" ||
    state.status === "installing"
  ) {
    return;
  }
  clearStagedUpdate();
  const request = revision;
  const selected = selectedUpdateChannel();
  checkedChannel = selected;
  set({
    status: "checking",
    channel: selected,
    experimentalVersion: null,
    manualCheck: manual,
    error: null,
    errorStep: null,
  });
  let candidate: UpdateHandle | null = null;
  try {
    if (selected === "experimental") {
      if (!(await verifyExperimentalAction(request, selected))) return;
      const [platform, raw] = await Promise.all([platformKey(), readExperimentalManifest()]);
      if (!currentRequest(request, selected)) return;
      const release = platform ? parseExperimentalRelease(raw, platform) : null;
      if (release) {
        const { getVersion } = await import("@tauri-apps/api/app");
        const installedVersion = await getVersion();
        if (!currentRequest(request, selected)) return;
        if (cmpVersion(release.version, installedVersion) <= 0) {
          set({ status: "uptodate" });
          return;
        }
      }
      // Experimental builds only ever installed through the Windows installer, which is gone.
      set({
        status: "unavailable",
        error: t("No verified experimental build is available for this device yet."),
      });
      return;
    }
    const { discoverGithubUpdate } = await import("./github-update");
    const { getVersion } = await import("@tauri-apps/api/app");
    const release = await discoverGithubUpdate(await getVersion(), await platformKey(), selected);
    if (!currentRequest(request, selected)) return;
    if (!release) {
      set({ status: "uptodate", version: null, notes: null });
      return;
    }
    // On the Mac the release also carries a signed app archive (latest.json): the updater
    // downloads it, swaps the app in place and relaunches, as Mac apps update. A release
    // without one keeps the link to its page.
    try {
      const { isMacDesktop } = await import("@/lib/platform");
      if (isMacDesktop()) {
        candidate = (await check({ timeout: NATIVE_CHECK_TIMEOUT_MS })) as UpdateHandle | null;
        if (!currentRequest(request, selected)) return;
        if (candidate && candidate.version === release.version) {
          handle = candidate;
          candidate = null;
        }
      }
    } catch (e) {
      // Download asks again, so one failed request does not send the user to the browser.
      logFailure("check", e);
    }
    const dismissed = readDismissed();
    releaseDownloadUrl = release.url;
    set({
      status: "available",
      version: release.version,
      channel: release.channel,
      notes: release.notes,
      size: release.size,
      dismissed,
      panelOpen: manual || dismissed !== release.version,
    });
  } catch (e) {
    logFailure("check", e);
    if (currentRequest(request, selected)) {
      set({
        status: "error",
        errorStep: "check",
        error:
          selected === "experimental"
            ? t("Couldn't check experimental builds. Check your connection and try again.")
            : String(e),
      });
    }
  } finally {
    if (candidate) void candidate.close().catch(() => {});
    if (request === revision && selected !== selectedUpdateChannel()) clearStagedUpdate();
  }
}

// The name release assets give this machine, as in "darwin-aarch64".
async function platformKey(): Promise<string | null> {
  try {
    const { arch, platform } = await import("@tauri-apps/plugin-os");
    const os = platform();
    return `${os === "macos" ? "darwin" : os}-${arch()}`;
  } catch {
    return null;
  }
}

// The installed app's console goes nowhere, so the last failure is also kept where it can be read.
function logFailure(step: string, error: unknown): void {
  console.warn(`[update] ${step} failed`, error);
  try {
    localStorage.setItem(
      "harbor.update.last-failure",
      JSON.stringify({ step, error: String(error), at: new Date().toISOString() }),
    );
  } catch {
    /* private mode */
  }
}

function downloadFailed(error: unknown): void {
  logFailure("download", error);
  set({ status: "error", errorStep: "download", error: String(error) });
}

/** One press: checks again, and carries on to the download if that is what had failed. */
export async function retryUpdate(): Promise<void> {
  if (state.status !== "error" || state.retrying) return;
  const download = state.errorStep === "download";
  set({ retrying: true });
  try {
    await checkForUpdate(true);
    if (download) await downloadUpdate();
  } finally {
    // A check that fails again must leave its card up rather than let it vanish.
    set(state.status === "error" ? { retrying: false, panelOpen: true } : { retrying: false });
  }
}

export function dismissJustUpdated(): void {
  set({ justUpdated: null, panelOpen: false });
}

// Development builds never touch the installed app; ?simulate-update walks the card instead.
function simulateDownload(): void {
  let progress = 0;
  const total = state.size ?? 0;
  set({ status: "downloading", progress: 0, downloadedBytes: 0, totalBytes: total });
  const timer = window.setInterval(() => {
    progress = Math.min(1, progress + 0.02);
    if (simulated === "fail" && progress > 0.45) {
      window.clearInterval(timer);
      simulated = "ok";
      set({ status: "error", errorStep: "download", error: "Simulated: the connection dropped." });
      return;
    }
    set({ progress, downloadedBytes: Math.round(total * progress) });
    if (progress >= 1) {
      window.clearInterval(timer);
      set({ status: "downloaded" });
    }
  }, 100);
}

export async function downloadUpdate(): Promise<void> {
  if (import.meta.env.DEV) {
    if (simulated && state.status === "available") simulateDownload();
    return;
  }
  if (state.status !== "available") return;
  const request = revision;
  const selected = checkedChannel;
  if (!currentRequest(request, selected)) {
    clearStagedUpdate();
    return;
  }
  const { isMacDesktop } = await import("@/lib/platform");
  // A second click, or a new check, may have arrived while that loaded.
  if (!currentRequest(request, selected) || state.status !== "available") return;
  if (!handle && !(selected !== "experimental" && isMacDesktop())) {
    await openManualDownload();
    return;
  }
  set({ status: "downloading", progress: 0, downloadedBytes: 0, totalBytes: 0, error: null });
  try {
    if (!handle) {
      const found = (await check({ timeout: NATIVE_CHECK_TIMEOUT_MS })) as UpdateHandle | null;
      if (!currentRequest(request, selected) || found?.version !== state.version) {
        void found?.close().catch(() => {});
        if (!currentRequest(request, selected)) return;
        // This release carries no archive to install in place; its page is all there is.
        set({ status: "available" });
        await openManualDownload();
        return;
      }
      handle = found!;
    }
    let total = 0;
    let got = 0;
    await handle.download(
      (e) => {
        if (!currentRequest(request, selected)) return;
        if (e.event === "Started") {
          total = e.data?.contentLength ?? 0;
          set({ totalBytes: total });
        } else if (e.event === "Progress") {
          got += e.data?.chunkLength ?? 0;
          set({ downloadedBytes: got, progress: total > 0 ? Math.min(1, got / total) : 0 });
        } else if (e.event === "Finished") {
          set({ progress: 1 });
        }
      },
      { timeout: NATIVE_DOWNLOAD_TIMEOUT_MS },
    );
    if (currentRequest(request, selected)) set({ status: "downloaded", progress: 1 });
    else {
      set({ status: "idle" });
      clearStagedUpdate();
    }
  } catch (e) {
    downloadFailed(e);
    if (!currentRequest(request, selected)) clearStagedUpdate();
  }
}

export async function installUpdate(): Promise<void> {
  if (import.meta.env.DEV) {
    if (simulated && state.status === "downloaded") set({ status: "installing" });
    return;
  }
  if (state.status !== "downloaded") return;
  const request = revision;
  const selected = checkedChannel;
  if (!currentRequest(request, selected)) {
    clearStagedUpdate();
    return;
  }
  if (!handle) return;
  set({ status: "installing", error: null, installFailed: false });
  try {
    try {
      const { getVersion } = await import("@tauri-apps/api/app");
      localStorage.setItem(
        PENDING_KEY,
        JSON.stringify({
          from: await getVersion(),
          notes: state.notes,
          version: handle.version,
          channel: state.channel,
          buildId: state.buildId,
          at: Date.now(),
        }),
      );
    } catch {
      /* private mode: we just lose next-launch failure detection */
    }
    try {
      const { invoke } = await import("@tauri-apps/api/core");
      await invoke("close_aux_windows").catch(() => {});
      await invoke("stop_stremio_sidecar");
      await new Promise((r) => setTimeout(r, 600));
    } catch {
      /* best-effort */
    }
    if (!currentRequest(request, selected)) {
      clearPending();
      set({ status: "idle" });
      clearStagedUpdate();
      return;
    }
    await handle.install();
    const { relaunch } = await import("@tauri-apps/plugin-process");
    await relaunch();
  } catch (e) {
    logFailure("install", e);
    set({ status: "error", error: String(e), installFailed: true, panelOpen: true });
  }
}

function cmpVersion(a: string, b: string): number {
  const pa = a.split(".").map((n) => parseInt(n, 10) || 0);
  const pb = b.split(".").map((n) => parseInt(n, 10) || 0);
  for (let i = 0; i < 3; i++) {
    const d = (pa[i] ?? 0) - (pb[i] ?? 0);
    if (d !== 0) return d > 0 ? 1 : -1;
  }
  return 0;
}

export async function openManualDownload(): Promise<void> {
  // Experimental downloads must go through signature verification in the app.
  if (selectedUpdateChannel() === "experimental" || state.channel === "experimental") {
    await checkForUpdate(true);
    return;
  }
  if (import.meta.env.DEV) return;
  const { openUrl } = await import("@/lib/window");
  openUrl(releaseDownloadUrl || "https://github.com/Xhadou/Harbor/releases");
}

function clearPending(): void {
  try {
    localStorage.removeItem(PENDING_KEY);
  } catch {}
}

async function detectFailedUpdate(): Promise<boolean> {
  if (!IS_TAURI) return false;
  let pending: {
    version?: string;
    channel?: UpdateChannel;
    from?: string;
    notes?: string | null;
  } | null = null;
  try {
    pending = JSON.parse(localStorage.getItem(PENDING_KEY) ?? "null");
  } catch {
    pending = null;
  }
  if (!pending?.version) return false;
  let current: string | null = null;
  try {
    const { getVersion } = await import("@tauri-apps/api/app");
    current = await getVersion();
  } catch {
    current = null;
  }
  if (current && cmpVersion(current, pending.version) >= 0) {
    try {
      localStorage.removeItem(PENDING_KEY);
    } catch {
      /* ignore */
    }
    set({
      justUpdated: { version: current, from: pending.from ?? null, notes: pending.notes ?? null },
    });
    return false;
  }
  set({
    status: "error",
    installFailed: true,
    version: pending.version,
    channel: pending.channel ?? selectedUpdateChannel(),
    error: t("Harbor {version} downloaded but did not install on its own.", {
      version: pending.version,
    }),
    panelOpen: true,
  });
  return true;
}

export function openUpdatePanel(): void {
  set({ panelOpen: true });
}

export function closeUpdatePanel(): void {
  set({ panelOpen: false });
}

export function dismissUpdate(): void {
  if (state.version) {
    try {
      localStorage.setItem(
        state.channel === "experimental" ? `${DISMISS_KEY}.experimental` : DISMISS_KEY,
        state.version,
      );
    } catch {
      /* private mode */
    }
  }
  set({ dismissed: state.version, panelOpen: false });
}

export function clearStagedUpdate(): void {
  if (updateChannelLocked()) return;
  revision += 1;
  releaseDownloadUrl = null;
  checkedChannel = selectedUpdateChannel();
  if (handle) {
    void handle.close().catch(() => {});
    handle = null;
  }
  set({
    status: "idle",
    version: null,
    experimentalVersion: null,
    notes: null,
    progress: 0,
    downloadedBytes: 0,
    totalBytes: 0,
    error: null,
    panelOpen: false,
    size: null,
    errorStep: null,
    buildId: null,
    channel: selectedUpdateChannel(),
    dismissed: readDismissed(),
    installFailed: false,
    manualCheck: false,
  });
}

let started = false;
export async function simulateUpdate(channel: "stable" | "beta" = "stable"): Promise<void> {
  if (!import.meta.env.DEV || updateChannelLocked()) return;
  clearStagedUpdate();
  const { selectGithubUpdate } = await import("./github-update");
  const parts = __APP_VERSION__.split(".").map(Number);
  const version = `${parts[0]}.${parts[1]}.${parts[2] + 1}`;
  const release = selectGithubUpdate(
    [
      {
        tag_name: `v${version}-${channel}`,
        body: "- Simulated release.\n- Downloads and installation are not real in development.",
      },
    ],
    __APP_VERSION__,
    channel,
  );
  if (!release) return;
  simulated ??= "ok";
  set({
    status: "available",
    size: 205_455_854,
    version: release.version,
    notes: release.raw.body ?? null,
    channel: release.channel,
    dismissed: null,
    panelOpen: true,
  });
}

export function startUpdateWatcher(): void {
  if (import.meta.env.DEV && new URLSearchParams(window.location.search).has("simulate-update")) {
    if (!started) {
      started = true;
      const wanted = new URLSearchParams(window.location.search).get("simulate-update");
      if (wanted === "done") {
        set({
          justUpdated: { version: __APP_VERSION__, from: null, notes: "- Simulated release." },
        });
        return;
      }
      simulated = wanted === "fail" ? "fail" : "ok";
      void simulateUpdate(wanted === "beta" ? "beta" : "stable");
    }
    return;
  }
  if (import.meta.env.DEV || isContextReview()) return;
  if (started || !IS_TAURI) return;
  started = true;
  subscribeExperimentalAccess(() => {
    if (!currentExperimentalAccess()) revokeExperimentalAccess();
  });
  if (!currentExperimentalAccess()) revokeExperimentalAccess();
  window.addEventListener("storage", (event) => {
    if (event.key !== UPDATE_CHANNEL_KEY && event.key !== null) return;
    // An auxiliary window may change consent while a native download is in
    // flight. Let verification finish, but invalidate its install permission.
    if (updateChannelLocked()) revision += 1;
    else clearStagedUpdate();
  });
  void (async () => {
    const failed = await detectFailedUpdate();
    if (!failed) void checkForUpdate(false);
    window.setInterval(() => void checkForUpdate(false), CHECK_INTERVAL_MS);
  })();
}
