import { useEffect } from "react";
import { invoke } from "@tauri-apps/api/core";
import type { PlayerSnapshot } from "@/lib/player/bridge";

let last: Promise<unknown> = Promise.resolve();

/** One after the other: an overtaken "off" would let the screen sleep in the middle of a film. */
function keepAwake(on: boolean): void {
  last = last.then(() => invoke("power_inhibit", { on })).catch(() => {});
}

export function usePowerInhibit(snap: PlayerSnapshot) {
  const playing = snap.status === "playing";
  useEffect(() => {
    keepAwake(playing);
    return () => keepAwake(false);
  }, [playing]);
}
