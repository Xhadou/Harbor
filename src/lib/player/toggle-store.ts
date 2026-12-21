import { useSyncExternalStore } from "react";

/** An on/off state shared by a player panel, its hotkey and its menu row. */
export function createToggleStore() {
  let on = false;
  const subs = new Set<() => void>();
  const subscribe = (fn: () => void) => {
    subs.add(fn);
    return () => {
      subs.delete(fn);
    };
  };
  const set = (next: boolean) => {
    if (on === next) return;
    on = next;
    for (const fn of subs) fn();
  };
  return {
    set,
    toggle: () => set(!on),
    use: () => useSyncExternalStore(subscribe, () => on),
  };
}
