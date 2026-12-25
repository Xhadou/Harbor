import { useSyncExternalStore } from "react";
import type { NativeStateCommand } from "@/chrome/mac/native-events";
import { shellBus } from "./shell-bus";

/** The last state a bridge pushed for `command`, or null before the first. */
export function useShellState<T>(command: NativeStateCommand): T | null {
  return useSyncExternalStore(
    shellBus.subscribe,
    () => shellBus.read<T>(command),
    () => shellBus.read<T>(command),
  );
}
