import { noteOpeningPress } from "@/lib/page-opening";
import { hasNativeShell, type NativeOriginRect } from "./native-events";
import { currentSidebarControlBox } from "./native-layout";

const ID = "mac-native-origin";

/**
 * A page opened from a native control (the sidebar's Settings gear) opens out of
 * it, as one opened from a card does, and closes back into it. The control is
 * not part of the page, so the page keeps an empty box where it is to grow from
 * and shrink into. The box sits under the sidebar's glass and draws nothing;
 * it moves with the pane, so while the pane is away it is out of the window and
 * the page cross-fades instead.
 */
export function noteNativeOrigin(rect: NativeOriginRect): void {
  let box = document.getElementById(ID);
  if (!box) {
    box = document.createElement("div");
    box.id = ID;
    box.setAttribute("aria-hidden", "true");
    box.style.position = "fixed";
    box.style.pointerEvents = "none";
    box.style.borderRadius = "8px";
    document.body.append(box);
  }
  const { left, ...place } = currentSidebarControlBox(rect);
  // The native sidebar is on the left in every language; the page's own is where reading starts.
  Object.assign(box.style, place, hasNativeShell() ? { left } : { insetInlineStart: left });
  noteOpeningPress(box);
}
