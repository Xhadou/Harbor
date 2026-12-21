import { useEffect } from "react";
import "@/lib/layout-sync/register";
import { startPrivateTriggers } from "@/lib/layout-sync/private-triggers";
import { startSigninCarry } from "@/lib/layout-sync/signin-carry";
import { startVaultTriggers } from "@/lib/layout-sync/vault-section";
import { startSealedTriggers } from "./sealed-section";
import { startSessionTriggers } from "./session-triggers";
import { startProfileSync, stopProfileSync } from "./scheduler";

/**
 * Mount once, high in the tree, inside ProfilesProvider. Everything below is event
 * driven, so this renders nothing and never re-renders.
 *
 * Section adapters register themselves. For layout to reach the wire, the module that
 * calls registerSection has to be imported somewhere, and this is the natural place:
 * add `import "@/lib/layout-sync/register";` above once that module lands.
 */
export function ProfileSyncRunner() {
  useEffect(() => {
    const stop = startProfileSync();
    const stopVault = startVaultTriggers();
    const stopPrivate = startPrivateTriggers();
    const stopCarry = startSigninCarry();
    const stopSealed = startSealedTriggers();
    const stopSessions = startSessionTriggers();
    return () => {
      stopSessions();
      stopSealed();
      stopCarry();
      stopPrivate();
      stopVault();
      stop();
    };
  }, []);
  return null;
}

export { startProfileSync, stopProfileSync };
