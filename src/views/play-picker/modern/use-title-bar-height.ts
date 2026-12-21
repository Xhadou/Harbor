import { useSyncExternalStore } from "react";
import { MAC_LAYOUT_APPLIED_EVENT } from "@/components/row";

function subscribe(changed: () => void): () => void {
  window.addEventListener("resize", changed);
  window.addEventListener(MAC_LAYOUT_APPLIED_EVENT, changed);
  return () => {
    window.removeEventListener("resize", changed);
    window.removeEventListener(MAC_LAYOUT_APPLIED_EVENT, changed);
  };
}

/** The strip the Mac window's own controls take at the top; 0 where there is none. */
function height(): number {
  const inset = getComputedStyle(document.documentElement).getPropertyValue("--mac-titlebar-inset");
  return Number.parseFloat(inset) || 0;
}

export function useTitleBarHeight(): number {
  return useSyncExternalStore(subscribe, height, () => 0);
}
