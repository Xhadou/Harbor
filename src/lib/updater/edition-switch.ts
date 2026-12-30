import { useSyncExternalStore } from "react";
import { noteUse } from "@/lib/usage/counted";
import { isMacDesktop } from "@/lib/platform";
import { settleEditionNotice } from "./edition-notice";
import { quietBeforeInstall, relaunchHarbor } from "./install-steps";
import { check } from "./native-check";
import { isSwitching, setSwitching } from "./switch-lock";
import { forgetPendingUpdate, logFailure, updateChannelLocked } from "./use-update";

const IS_TAURI = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
const FEED_TIMEOUT_MS = 15_000;
const DOWNLOAD_TIMEOUT_MS = 30 * 60 * 1000;

/** `older`: the other edition is behind this one. `reopen`: it is in place, only not open yet. */
export type SwitchFailure = "feed" | "older" | "download" | "signature" | "install" | "reopen";

export type SwitchState =
  | { status: "idle" | "checking" | "installing" }
  | { status: "downloading"; downloadedBytes: number; totalBytes: number }
  | { status: "failed"; reason: SwitchFailure };

let state: SwitchState = { status: "idle" };
const listeners = new Set<() => void>();

function set(next: SwitchState): void {
  state = next;
  setSwitching(next.status !== "idle" && next.status !== "failed");
  for (const fn of listeners) fn();
}

function subscribe(fn: () => void): () => void {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

export function editionSwitchState(): SwitchState {
  return state;
}

export function useEditionSwitch(): SwitchState {
  return useSyncExternalStore(subscribe, editionSwitchState, editionSwitchState);
}

/** Downloads the Swift edition, puts it in this app's place and opens it. */
export async function switchToSwift(): Promise<void> {
  if (isSwitching() || updateChannelLocked()) return;
  if (!import.meta.env.DEV && (!IS_TAURI || !isMacDesktop())) return;
  settleEditionNotice();
  // The download installs over the installed release, which a dev build must never touch.
  if (import.meta.env.DEV) {
    simulateSwitch();
    return;
  }
  if (state.status === "failed" && state.reason === "reopen") {
    await reopen();
    return;
  }
  set({ status: "checking" });
  let step: SwitchFailure = "feed";
  let found: Awaited<ReturnType<typeof check>> = null;
  try {
    found = await check({ timeout: FEED_TIMEOUT_MS, edition: "swift" });
    if (!found) {
      set({ status: "failed", reason: "older" });
      return;
    }
    step = "download";
    let totalBytes = 0;
    let downloadedBytes = 0;
    set({ status: "downloading", downloadedBytes, totalBytes });
    await found.download(
      (e) => {
        if (e.event === "Started") totalBytes = e.data.contentLength ?? 0;
        else if (e.event === "Progress") {
          downloadedBytes += e.data.chunkLength;
          noteUse("other", "https://github.com/", e.data.chunkLength);
        } else return;
        set({ status: "downloading", downloadedBytes, totalBytes });
      },
      { timeout: DOWNLOAD_TIMEOUT_MS },
    );
    step = "install";
    set({ status: "installing" });
    await quietBeforeInstall();
    await found.install();
  } catch (e) {
    logFailure(`switch ${step}`, e);
    // The plugin checks the signature at the end of its download.
    if (step === "download" && /signature|minisign/i.test(String(e))) step = "signature";
    set({ status: "failed", reason: step });
    void found?.close().catch(() => {});
    return;
  }
  // An update that had failed before would otherwise be reported on the way back.
  forgetPendingUpdate();
  await reopen();
}

async function reopen(): Promise<void> {
  set({ status: "installing" });
  try {
    await relaunchHarbor();
  } catch (e) {
    logFailure("switch reopen", e);
    set({ status: "failed", reason: "reopen" });
  }
}

/** `?simulate-edition=fail` breaks the first download off; the next one goes through. */
let failsOnce =
  import.meta.env.DEV &&
  typeof window !== "undefined" &&
  new URLSearchParams(window.location.search).get("simulate-edition") === "fail";

function simulateSwitch(): void {
  const totalBytes = 118_000_000;
  let downloadedBytes = 0;
  set({ status: "checking" });
  window.setTimeout(() => {
    const timer = window.setInterval(() => {
      downloadedBytes = Math.min(totalBytes, downloadedBytes + totalBytes / 60);
      if (failsOnce && downloadedBytes > totalBytes * 0.45) {
        window.clearInterval(timer);
        failsOnce = false;
        set({ status: "failed", reason: "download" });
        return;
      }
      set({ status: "downloading", downloadedBytes, totalBytes });
      if (downloadedBytes < totalBytes) return;
      window.clearInterval(timer);
      set({ status: "installing" });
      window.setTimeout(() => set({ status: "idle" }), 3000);
    }, 100);
  }, 900);
}
