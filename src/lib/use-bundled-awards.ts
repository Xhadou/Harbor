import { useEffect, useState, useSyncExternalStore } from "react";
import {
  bundledAwardsForTitle,
  bundledAwardsSettled,
  bundledAwardsVersion,
  loadBundledAwards,
  subscribeBundledAwards,
} from "./awards-history";

const NEVER = () => () => {};

/**
 * Re-render when the bundled award table arrives. It is read after the first screen, and
 * anything that merges bundled awards into live ones has to be told, or the marks stay
 * missing until some unrelated state happens to move.
 */
export function useBundledAwardsVersion(enabled = true): number {
  return useSyncExternalStore(
    enabled ? subscribeBundledAwards : NEVER,
    bundledAwardsVersion,
    bundledAwardsVersion,
  );
}

/** The same for one title: a page of cards draws again only those that have an award. */
export function useBundledAwardsVersionFor(title: string): number {
  const read = () =>
    bundledAwardsVersion() > 0 && bundledAwardsForTitle(title).length > 0
      ? bundledAwardsVersion()
      : 0;
  return useSyncExternalStore(subscribeBundledAwards, read, read);
}

/** False while the table may still arrive; always true when `matters` is not. */
export function useBundledAwardsSettled(matters = true): boolean {
  const settled = useSyncExternalStore(
    matters ? subscribeBundledAwards : NEVER,
    bundledAwardsSettled,
    bundledAwardsSettled,
  );
  return settled || !matters;
}

/** For a page that is about awards or laid out around them: asks for the table at once. */
export function useBundledAwardsWanted(): boolean {
  useEffect(() => void loadBundledAwards(), []);
  return useBundledAwardsSettled();
}

/** `data-arrives` for what was not there yet when its owner was first drawn. */
export function useArrivedLate(present: boolean): true | undefined {
  const [late] = useState(!present);
  return late || undefined;
}
