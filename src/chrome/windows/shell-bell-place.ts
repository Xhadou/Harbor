// The bell stands beside the gear, in the shell, but what it opens and counts belongs to the
// app, which is a page root of its own (main.tsx). The foot offers the place, the app fills it.

let place: HTMLElement | null = null;
const listeners = new Set<() => void>();

/** For the element in the sidebar's foot that the bell goes into. */
export function offerBellPlace(el: HTMLElement | null): void {
  place = el;
  for (const listener of listeners) listener();
}

function subscribe(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

export const bellPlaceStore = [subscribe, () => place] as const;
