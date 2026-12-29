/** What an update and a change of edition both do around the plugin's install. */
export async function quietBeforeInstall(): Promise<void> {
  try {
    const { invoke } = await import("@tauri-apps/api/core");
    await invoke("close_aux_windows").catch(() => {});
    const { isWindowsDesktop } = await import("@/lib/platform");
    if (isWindowsDesktop()) {
      const { saveBeforeExit } = await import("./save-before-exit");
      await saveBeforeExit();
    }
    await invoke("stop_stremio_sidecar");
    await new Promise((r) => setTimeout(r, 600));
  } catch {
    /* best-effort */
  }
}

/** On the Mac Harbor's own command also sees to the app's file name. */
export async function relaunchHarbor(): Promise<void> {
  const { isMacDesktop } = await import("@/lib/platform");
  if (isMacDesktop()) {
    const { invoke } = await import("@tauri-apps/api/core");
    await invoke("app_update_relaunch");
    return;
  }
  const { relaunch } = await import("@tauri-apps/plugin-process");
  await relaunch();
}
