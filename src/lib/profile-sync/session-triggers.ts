import { onSignOutWithToken, subscribeAuthor } from "@/lib/theme-auth";
import { announceSignOut, settleEnds, touchOwnSession } from "./sessions";
import { getSyncStatus, subscribeSyncStatus } from "./status";

const HEARTBEAT_MS = 10 * 60_000;

/**
 * Keeps this device's session on the account: registered after its first pull (so it
 * takes its place after the sessions already there), refreshed while the app is open,
 * checked for end requests after every pull, and announced at an explicit sign-out.
 */
export function startSessionTriggers(): () => void {
  let lastPullAt = getSyncStatus().lastPullAt;
  const afterPull = () => {
    const status = getSyncStatus();
    if (status.lastPullAt === lastPullAt) return;
    lastPullAt = status.lastPullAt;
    // Ends first: a device back after months must judge its idleness before it is refreshed.
    void settleEnds().then(() => touchOwnSession());
  };
  const offStatus = subscribeSyncStatus(afterPull);
  const offAuthor = subscribeAuthor(() => {
    if (getSyncStatus().everPulled) touchOwnSession();
  });
  const offSignOut = onSignOutWithToken(announceSignOut);
  const timer = window.setInterval(() => {
    if (document.visibilityState === "visible" && getSyncStatus().everPulled) touchOwnSession();
  }, HEARTBEAT_MS);
  return () => {
    offStatus();
    offAuthor();
    offSignOut();
    window.clearInterval(timer);
  };
}
