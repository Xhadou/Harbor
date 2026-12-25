import { flushSecrets } from "@/lib/secret-store";
import { flushPendingTorrentRemovals } from "@/lib/torrent/local-engine";
import { flushCloudSync } from "@/views/player/hooks/use-stremio-sync";

const LIMIT_MS = 3000;

/**
 * Starting the installer on Windows ends Harbor there and then: the page is never told that it
 * is going, and Harbor's own quit, which has the page save first, does not run. So everything
 * that saves when the page goes is told so here, and what goes to a server gets a moment.
 */
export async function saveBeforeExit(): Promise<void> {
  window.dispatchEvent(new Event("pagehide"));
  await Promise.race([
    Promise.allSettled([flushSecrets(), flushCloudSync(), flushPendingTorrentRemovals()]),
    new Promise((resolve) => setTimeout(resolve, LIMIT_MS)),
  ]);
}
