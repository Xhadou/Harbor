import { useEffect, useRef, useState } from "react";
import { useT } from "@/lib/i18n";
import { requestSyncPull } from "@/lib/profile-sync/scheduler";
import { getSyncStatus } from "@/lib/profile-sync/status";
import {
  cancelLink,
  checkLinkAnswer,
  requestLink,
  subscribeVaultState,
  unlockWithRecoveryKey,
  vaultState,
} from "@/lib/profile-sync/vault-keys";
import { deviceName } from "./vault-unlock-card";

export type VaultKeyStep = "checking" | "ask" | "linking" | "recovery";

const CHECK_MS = 500;
const CHECK_LIMIT_MS = 8000;
const POLL_MS = 4000;

/**
 * After a Harbor sign-in on a device that may not have the account's key yet. Without the key
 * the sealed Stremio sign-in cannot be opened, and the next thing the user would see is Stremio
 * asking them to sign in on a device that was about to have it. Calls `onDone` at once when there
 * is nothing to ask: the account has no key, or it is here. Looks only while `active`.
 */
export function useVaultKey(onDone: () => void, active = true) {
  const t = useT();
  const [step, setStep] = useState<VaultKeyStep>("checking");
  const [code, setCode] = useState("");
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const done = useRef(onDone);
  done.current = onDone;

  // Whether the account has a key is only known once a pull made after the sign-in is in.
  useEffect(() => {
    if (!active || step !== "checking") return;
    const startedAt = Date.now();
    let alive = true;
    requestSyncPull();
    const timer = setInterval(() => {
      void vaultState().then((state) => {
        if (!alive) return;
        // The pull may be what unlocks: the password's key is applied at its end.
        const pulled = getSyncStatus().lastPullAt >= startedAt;
        if (!pulled && Date.now() - startedAt <= CHECK_LIMIT_MS) return;
        stop();
        if (state === "locked") setStep("ask");
        else done.current();
      });
    }, CHECK_MS);
    const stop = () => {
      alive = false;
      clearInterval(timer);
    };
    return stop;
  }, [active, step]);

  // The key arriving by either way ends the step, and so does the account turning out to have none.
  useEffect(() => {
    if (!active || step === "checking") return;
    let alive = true;
    const read = () =>
      void vaultState().then((state) => {
        if (alive && state !== "locked") done.current();
      });
    const off = subscribeVaultState(read);
    return () => {
      alive = false;
      off();
    };
  }, [active, step]);

  useEffect(() => {
    if (step !== "linking") return;
    const timer = setInterval(() => void checkLinkAnswer(), POLL_MS);
    return () => clearInterval(timer);
  }, [step]);

  useEffect(() => () => cancelLink(), []);

  const run = async (work: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    try {
      await work();
    } catch (e) {
      setError((e as { message?: string })?.message ?? String(e));
    } finally {
      setBusy(false);
    }
  };

  const turn = (to: VaultKeyStep) => {
    cancelLink();
    setInput("");
    setError(null);
    setStep(to);
  };

  return {
    step,
    /** What to type on the other device. */
    code,
    input,
    /** Typing takes back what was said about it. */
    type: (value: string) => {
      setInput(value);
      setError(null);
    },
    busy,
    error,
    link: () =>
      void run(async () => {
        setCode(await requestLink(deviceName()));
        setStep("linking");
      }),
    typeKey: () => turn("recovery"),
    back: () => turn("ask"),
    /** Looks again, for a sign-in made after this one was given up. */
    reset: () => turn("checking"),
    unlock: () =>
      void run(async () => {
        if (!(await unlockWithRecoveryKey(input))) {
          throw new Error(t("That recovery key didn't work."));
        }
      }),
  };
}
