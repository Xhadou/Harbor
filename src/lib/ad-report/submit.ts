import type { PlayerStreamRef } from "@/lib/view";

export type AdRange = { startSec: number; endSec: number };

// Ad reports went to a Harbor service that no longer accepts them, so nothing is sent.
export async function submitAdReport(_input: {
  metaId: string;
  imdbId: string | null;
  streamRef: PlayerStreamRef | undefined;
  url: string;
  ranges: AdRange[];
}): Promise<boolean> {
  return false;
}
