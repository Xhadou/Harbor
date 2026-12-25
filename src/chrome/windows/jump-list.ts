import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { IS_TAURI, type NativeEventPayloads } from "@/chrome/mac/native-events";
import type { DockChoice, QuitMenu } from "@/lib/dock-menu";
import { isWindowsDesktop } from "@/lib/platform";
import { makeSafeTauriUnlisten } from "@/lib/tauri-unlisten";
import { shellBus } from "./shell-bus";

// The taskbar button's menu on Windows, which does what the Dock icon's does on a Mac.

export const hasJumpList = (): boolean => IS_TAURI && isWindowsDesktop();

export function setJumpList(menu: Partial<QuitMenu>): void {
  void invoke("windows_jump_list_set", { payload: JSON.stringify(menu) }).catch((e) =>
    console.warn("[harbor] windows_jump_list_set failed", e),
  );
}

/** What Harbor was started with from that menu; given once. */
export const takeJumpListChoice = () => invoke<DockChoice | null>("windows_jump_list_take");

type Chosen = NativeEventPayloads["dock"];

/** Hands a choice made while Harbor is open to whoever listens for the Dock's. */
export function startJumpList(): () => void {
  if (!hasJumpList()) return () => {};
  let gone = false;
  let stop: (() => void) | undefined;
  void listen<Chosen>("mac-native://dock", (e) => shellBus.report("dock", e.payload))
    .then((off) => {
      stop = makeSafeTauriUnlisten(off);
      if (gone) stop();
    })
    .catch((e) => console.warn("[harbor] the taskbar menu can't be heard", e));
  return () => {
    gone = true;
    stop?.();
  };
}
