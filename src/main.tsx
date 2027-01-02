import { startWindowsOpening } from "@/lib/windows-opening";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { StrictMode, Suspense, lazy, useCallback, useEffect, useRef, useState } from "react";
import { createRoot } from "react-dom/client";
import { App } from "@/App";
import { getUiLanguage } from "@/lib/i18n/store";
import { ensureUiLocale } from "@/lib/i18n/load-locale";
import { registerWording } from "@/lib/i18n/translate";
import { WINDOWS_WORDING } from "@/lib/windows-wording";
import { applyOsDataset, isHarborDesktop, isWindowsDesktop } from "@/lib/platform";
import { firstScreenPainted } from "@/lib/first-screen";
import { loadBundledAwards } from "@/lib/awards-history";
import { loadLottie } from "@/lib/lottie-lazy";
import { settleOwnerChange } from "@/lib/account/parked-data";
import { loadSecrets } from "@/lib/secret-store";
import { moveSecretsOutOfStoredSettings } from "@/lib/settings/secret-fields";
import { loadInstallFeatures } from "@/lib/features/install";
import { initSubtitleCache } from "@/lib/subtitles/subtitle-cache";
import "@/index.css";
import "flag-icons/css/flag-icons.min.css";
import { startTaskbarProgress } from "@/lib/download/taskbar-progress";
import { readEditionNotice } from "@/lib/updater/edition-notice";
import { proactiveStorageCleanup } from "@/lib/storage-recovery";
import { startRequestLog } from "@/lib/request-log";
import { startTitleArt } from "@/lib/title-art";
import { startUsage } from "@/lib/usage/desk";

// The small windows (captions, overlays, picture in picture) load this same page. Each is
// fetched by the window that shows it, because between them they import the whole player
// interface, which the main window would otherwise carry through every launch.
const CaptionsApp = lazy(() =>
  import("@/views/captions-app").then((module) => ({ default: module.CaptionsApp })),
);
const ModalOverlayApp = lazy(() =>
  import("@/views/modal-overlay-app").then((module) => ({ default: module.ModalOverlayApp })),
);
const PipApp = lazy(() => import("@/views/pip").then((module) => ({ default: module.PipApp })));
const VideoPipApp = lazy(() =>
  import("@/views/video-pip").then((module) => ({ default: module.VideoPipApp })),
);

// Drawn by the page on Windows, where a Mac has its native sidebar and window buttons.
const WindowsShell = lazy(() =>
  import("@/chrome/windows/windows-shell").then((module) => ({ default: module.WindowsShell })),
);

function detectRemoteMode(): boolean {
  try {
    const path = window.location.pathname.replace(/\/+$/, "") || "/";
    if (path === "/remote" || path.endsWith("/remote")) return true;
    if (path === "/reader" || path.endsWith("/reader")) return true;
    const q = new URLSearchParams(window.location.search);
    if (q.get("remote") === "1" || q.get("reader") === "1") return true;
  } catch {}
  return false;
}

function detectPipMode(): boolean {
  if (new URLSearchParams(window.location.search).get("pip") === "1") return true;
  try {
    const w = getCurrentWindow();
    if (w.label === "harbor-pip") return true;
  } catch {}
  return false;
}

/** The detached player window: chrome only, with the live mpv surface behind it. */
function detectVideoPip(): boolean {
  if (new URLSearchParams(window.location.search).get("harbor-video-pip") === "1") return true;
  try {
    const w = getCurrentWindow();
    if (w.label === "harbor-video-pip") return true;
  } catch {}
  return false;
}

function detectModalOverlay(): boolean {
  if (new URLSearchParams(window.location.search).get("harbor-modal") === "1") return true;
  try {
    const w = getCurrentWindow();
    if (w.label === "harbor-modal-overlay") return true;
  } catch {}
  return false;
}

function detectCaptions(): boolean {
  if (new URLSearchParams(window.location.search).get("harbor-captions") === "1") return true;
  try {
    const w = getCurrentWindow();
    if (w.label === "harbor-captions") return true;
  } catch {}
  return false;
}

const isPip = detectPipMode();
const isVideoPip = detectVideoPip();
const isModal = detectModalOverlay();
const isCaptions = detectCaptions();
const isRemote = detectRemoteMode();
const isAuxWindow = isPip || isVideoPip || isModal || isCaptions;
const openingMark = document.querySelector<SVGSVGElement>("#harbor-boot.word > svg");
const opening =
  openingMark && !isAuxWindow && !isRemote && isWindowsDesktop()
    ? startWindowsOpening(openingMark)
    : null;
applyOsDataset();
if (isWindowsDesktop()) registerWording(WINDOWS_WORDING);
startTitleArt();
readEditionNotice();
// Ask for the window now: the splash is on the page already. Waiting for the page to finish
// loading would wait for whatever it has fetched by then (see harbor_page_started in lib.rs).
if ("__TAURI_INTERNALS__" in window && !isRemote && getCurrentWindow().label === "main") {
  void import("@tauri-apps/api/core")
    .then(({ invoke }) => invoke("harbor_page_started"))
    .catch(() => {});
}
if (isRemote) {
  document.documentElement.style.overflow = "auto";
  document.body.style.overflow = "auto";
  document.body.style.userSelect = "auto";
  document.body.style.cursor = "auto";
}
if (isModal || isVideoPip) {
  document.documentElement.style.background = "transparent";
  document.body.style.background = "transparent";
  document.body.style.backgroundColor = "transparent";
  const root = document.getElementById("root");
  if (root) {
    root.style.background = "transparent";
    root.style.backgroundColor = "transparent";
  }
}
if (import.meta.env.DEV)
  console.log(
    "[harbor] entry: pip =",
    isPip,
    "modal =",
    isModal,
    "remote =",
    isRemote,
    "label =",
    (() => {
      try {
        return getCurrentWindow().label;
      } catch {
        return "?";
      }
    })(),
  );
if (import.meta.env.DEV && !isPip && !isVideoPip && !isModal && !isRemote) {
  void import("./lib/streams/__fixtures__/verify").then((m) => m.logVerificationReport());
}
function revealRoot() {
  const root = document.getElementById("root");
  if (root instanceof HTMLElement) {
    root.removeAttribute("data-startup-hidden");
    root.inert = false;
  }
}

/** Cards and heroes are drawn without the awards table; it joins them once nothing else waits. */
function loadAwardsWhenIdle() {
  const load = () => void loadBundledAwards();
  if (typeof requestIdleCallback === "function") requestIdleCallback(load, { timeout: 3000 });
  else window.setTimeout(load, 500);
}

function StartupReady() {
  useEffect(() => {
    requestAnimationFrame(() => {
      document.getElementById("harbor-boot")?.remove();
      document.getElementById("harbor-boot-chrome")?.remove();
      revealRoot();
    });
  }, []);
  return null;
}

/**
 * Minimum time the boot splash stays up before the app is revealed.
 *
 * The seconds after mount are the heaviest in the app's life: the home feed loads dozens of rows
 * and every background runner starts at once. Revealing during that window shows the user raw
 * loading jank; holding the splash through it means the first frame they see is a settled one.
 * This is the one constant to tune — raise it to hide more of the load, lower it to reach content
 * sooner.
 */
const MIN_BOOT_MS = 1800;

/**
 * macOS does not hold the splash for a fixed time. It lifts when the first screen's pictures
 * are in (lib/first-screen.ts), and waits for them no longer than this after the app is ready.
 */
const MAC_FIRST_SCREEN_CAP_MS = 1200;

function MainRoot() {
  const [appReady, setAppReady] = useState(false);
  const markAppReady = useCallback(() => setAppReady(true), []);
  const mountedAt = useRef(performance.now());

  // Acknowledge startup and take focus as soon as the app is mounted. The window is already on
  // screen showing the splash, and holding focus back would let the user click elsewhere first.
  useEffect(() => {
    if (!appReady || !("__TAURI_INTERNALS__" in window)) return;
    void import("@tauri-apps/api/core").then(async ({ invoke }) => {
      await invoke("harbor_startup_ready").catch(() => {});
    });
  }, [appReady]);

  useEffect(() => {
    if (!appReady) return;
    const reveal = () => {
      revealRoot();
      loadAwardsWhenIdle();
      const boot = document.getElementById("harbor-boot");
      if (boot) {
        boot.classList.add("gone");
        setTimeout(() => boot.remove(), boot.classList.contains("word") ? 620 : 280);
      }
    };
    if (isHarborDesktop()) {
      let cancelled = false;
      void Promise.all([firstScreenPainted(MAC_FIRST_SCREEN_CAP_MS), opening]).then(() => {
        if (!cancelled) reveal();
      });
      return () => {
        cancelled = true;
      };
    }
    const wait = Math.max(0, MIN_BOOT_MS - (performance.now() - mountedAt.current));
    const timer = window.setTimeout(reveal, wait);
    return () => window.clearTimeout(timer);
  }, [appReady]);

  return <App onReady={markAppReady} />;
}

async function mount() {
  // Must run before anything writes: on a full localStorage every setItem throws, and the
  // first unguarded one during the initial render kills the tree before onReady fires, so
  // the boot splash never clears. Cleaning up from inside a component is too late.
  if (!isAuxWindow) proactiveStorageCleanup();
  if (!isAuxWindow) startRequestLog();
  if (!isAuxWindow) startUsage();
  await loadInstallFeatures();
  await Promise.all([loadSecrets(), ensureUiLocale(getUiLanguage())]);
  if (!isAuxWindow && !isRemote && (await settleOwnerChange().catch(() => false))) {
    window.location.reload();
    return;
  }
  // Keys an older build left in stored copies of the settings move to the secret store.
  if (!isAuxWindow && "__TAURI_INTERNALS__" in window) moveSecretsOutOfStoredSettings();
  if (!isModal && !isCaptions) void initSubtitleCache();
  if (!isModal && !isCaptions && !isPip && !isVideoPip) startTaskbarProgress();
  // The loading animation's player is fetched on first use; fetch it once the launch is over
  // so the first loader a page shows starts moving at once.
  if (!isAuxWindow) window.setTimeout(() => void loadLottie().catch(() => {}), 4000);
  createRoot(document.getElementById("root")!).render(
    <StrictMode>
      {isAuxWindow ? (
        // One boundary around the window's app and StartupReady, so the splash is taken
        // down when the app is on screen and not while its script is still arriving.
        <Suspense fallback={null}>
          {isCaptions ? (
            <CaptionsApp />
          ) : isModal ? (
            <ModalOverlayApp />
          ) : isVideoPip ? (
            <VideoPipApp />
          ) : (
            <PipApp />
          )}
          <StartupReady />
        </Suspense>
      ) : (
        <MainRoot />
      )}
    </StrictMode>,
  );
  if (!isAuxWindow && isWindowsDesktop() && !isRemote) mountWindowsShell();
}
/** A root of its own: neither the app nor the window's buttons take the other down with them. */
function mountWindowsShell() {
  createRoot(document.body.appendChild(document.createElement("div"))).render(
    <StrictMode>
      <Suspense fallback={null}>
        <WindowsShell />
      </Suspense>
    </StrictMode>,
  );
}
void mount().catch(() => {
  console.error("[harbor] application startup failed");
});
