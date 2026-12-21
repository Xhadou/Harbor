import { useSyncExternalStore } from "react";

/** Whether the child's Play page (views/kids/play) is over the Kids page; the sidebar opens it. */
let open = false;
const listeners = new Set<() => void>();

function set(next: boolean): void {
  if (open === next) return;
  open = next;
  for (const listener of listeners) listener();
}

export const openKidsPlay = (): void => set(true);
export const closeKidsPlay = (): void => set(false);

function subscribe(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

export function useKidsPlayOpen(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => open,
    () => false,
  );
}
