import { sendQueued } from "@/lib/profile-sync/scheduler";
import { sealWaiting } from "@/lib/profile-sync/sealed-section";
import { flushSecrets } from "@/lib/secret-store";
import { flushPendingTorrentRemovals } from "@/lib/torrent/local-engine";
import { flushUsage } from "@/lib/usage/desk";
import { flushCloudSync } from "@/views/player/hooks/use-stremio-sync";

const LIMIT_MS = 3000;

/**
 * Closing Harbor on Windows ends it, and so does starting the installer: the page is never told
 * that it is going. On a Mac it stays running with its window closed and sends what is waiting
 * in its own time. So everything that saves when the page goes is told so here, and what goes
 * to a server gets a moment: a film stopped on the PC carries on from there on the Mac.
 */
export async function saveBeforeExit(): Promise<void> {
  window.dispatchEvent(new Event("pagehide"));
  await Promise.race([
    Promise.allSettled([
      flushCloudSync(),
      flushPendingTorrentRemovals(),
      flushSecrets(),
      flushUsage(),
      sealWaiting().then(sendQueued),
    ]),
    new Promise((resolve) => setTimeout(resolve, LIMIT_MS)),
  ]);
}
