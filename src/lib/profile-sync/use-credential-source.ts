import { useEffect, useMemo, useReducer } from "react";
import { activeProfileId } from "@/lib/active-profile-id";
import { SECRETS_READY, subscribeSecretChanges } from "@/lib/secret-store";
import {
  holdsOwn,
  primaryProfileId,
  profileName,
  setSource,
  SIGNIN_KEYS,
  signinItem,
  sourceOf,
  subscribeSources,
  type Source,
} from "./account-signins";
import { isKeyField, primaryKeys } from "./profile-keys";

export type CredentialSourceState = {
  source: Source;
  primaryName: string;
  /** Whether the primary has one to share. */
  primaryHas: boolean;
  set: (v: Source) => void;
};

/**
 * Where the active profile takes `item` (a sign-in key or an API key field) from, for
 * Settings. Null when the active profile is the primary, which only ever uses its own.
 */
export function useCredentialSource(item: string): CredentialSourceState | null {
  const [rev, bump] = useReducer((n: number) => n + 1, 0);
  useEffect(() => {
    const stopSources = subscribeSources(bump);
    const stopSecrets = subscribeSecretChanges(bump);
    window.addEventListener(SECRETS_READY, bump);
    window.addEventListener("harbor:active-profile-changed", bump);
    return () => {
      stopSources();
      stopSecrets();
      window.removeEventListener(SECRETS_READY, bump);
      window.removeEventListener("harbor:active-profile-changed", bump);
    };
  }, []);
  return useMemo(() => {
    void rev;
    const active = activeProfileId();
    const primary = primaryProfileId();
    if (!primary || primary === active) return null;
    const primaryHas = isKeyField(item)
      ? !!primaryKeys()[item]
      : SIGNIN_KEYS.some((k) => signinItem(k) === item && holdsOwn(primary, k));
    return {
      source: sourceOf(active, item),
      primaryName: profileName(primary),
      primaryHas,
      set: (v: Source) => setSource(active, item, v),
    };
  }, [item, rev]);
}
