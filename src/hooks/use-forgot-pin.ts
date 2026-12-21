import { useMemo, useState } from "react";
import { accountErrorMessage } from "@/lib/account/error-messages";
import { useT } from "@/lib/i18n";
import { forgetTries, type PinLock } from "@/lib/pin-guard";
import {
  canResetPin,
  lockedProfileId,
  pinProof,
  proveOwner,
  withoutPin,
  type PinProof,
} from "@/lib/pin-reset";
import { useProfiles } from "@/lib/profiles";

export type ForgotPin = {
  /** Null when no account on this device can vouch for the PIN's owner. */
  proof: PinProof | null;
  /** What to ask for, and what it does. */
  text: string;
  busy: boolean;
  error: string | null;
  clearError: () => void;
  /** True once the password was right; the PIN is then still on, until `takeOff`. */
  check: (password: string) => Promise<boolean>;
  takeOff: () => void;
};

/** Taking off a PIN nobody remembers; null for one that is not Harbor's to reset. */
export function useForgotPin(lock: PinLock | null | undefined): ForgotPin | null {
  const t = useT();
  const { profiles, updateProfile } = useProfiles();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const proof = useMemo(
    () => (canResetPin(lock) ? pinProof(lock, profiles) : null),
    [lock, profiles],
  );
  if (!canResetPin(lock)) return null;

  return {
    proof,
    text: !proof
      ? t(
          "Your Harbor password takes a forgotten PIN off, but this device isn't signed in to Harbor. Sign in from Settings on another profile, then try again.",
        )
      : proof.by === "harbor"
        ? t("Type the Harbor password for {name}. It takes this PIN off on all your devices.", {
            name: proof.name,
          })
        : t("Type the Stremio password for {name}. It takes this PIN off.", { name: proof.name }),
    busy,
    error,
    clearError: () => setError(null),
    check: async (password) => {
      if (busy || !proof || !password) return false;
      setBusy(true);
      setError(null);
      try {
        await proveOwner(proof, password, lock, profiles);
        return true;
      } catch (e) {
        const said = accountErrorMessage(e);
        setError(said.kind === "built-in" ? t(said.key) : said.detail);
        return false;
      } finally {
        setBusy(false);
      }
    },
    takeOff: () => {
      const patch = withoutPin(lock, profiles);
      if (patch) updateProfile(lockedProfileId(lock), patch);
      forgetTries(lock);
    },
  };
}
