import { useEffect, useRef, useState } from "react";
import { KeyRound } from "@/views/settings/icons";
import { useT } from "@/lib/i18n";
import { PANEL_ACTION, PANEL_QUIET, PANEL_RULE } from "@/components/panel-kit";
import { requestSyncPull } from "@/lib/profile-sync/scheduler";
import { getSyncStatus } from "@/lib/profile-sync/status";
import { formatCode } from "@/lib/profile-sync/vault-crypto";
import {
  cancelLink,
  checkLinkAnswer,
  requestLink,
  subscribeVaultState,
  unlockWithRecoveryKey,
  vaultState,
} from "@/lib/profile-sync/vault-keys";
import { TextField } from "./fields";
import { deviceName } from "./vault-unlock-card";

type Step = "checking" | "ask" | "linking" | "recovery";

const CHECK_MS = 500;
const CHECK_LIMIT_MS = 8000;
const POLL_MS = 4000;

/**
 * The step after a Harbor sign-in on a device that does not have the account's key yet.
 * Without the key the sealed Stremio sign-in cannot be opened, and the next thing the user
 * would see is Stremio asking them to sign in on a device that was about to have it. Calls
 * `onDone` at once when there is nothing to ask: the account has no key, or it is here.
 */
export function VaultKeyPanel({ headingId, onDone }: { headingId: string; onDone: () => void }) {
  const t = useT();
  const [step, setStep] = useState<Step>("checking");
  const [code, setCode] = useState("");
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const done = useRef(onDone);
  done.current = onDone;

  // Whether the account has a key is only known once a pull made after the sign-in is in.
  useEffect(() => {
    if (step !== "checking") return;
    const startedAt = Date.now();
    let alive = true;
    requestSyncPull();
    const timer = setInterval(() => {
      void vaultState().then((state) => {
        if (!alive) return;
        // The pull may be what unlocks: the password's key is applied at its end.
        const pulled = getSyncStatus().lastPullAt >= startedAt;
        if (!pulled && Date.now() - startedAt <= CHECK_LIMIT_MS) return;
        if (state === "locked") setStep("ask");
        else done.current();
      });
    }, CHECK_MS);
    return () => {
      alive = false;
      clearInterval(timer);
    };
  }, [step]);

  // The key arriving by either way ends the step, and so does the account turning out to have none.
  useEffect(() => {
    if (step === "checking") return;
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
  }, [step]);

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

  const back = () => {
    cancelLink();
    setInput("");
    setError(null);
    setStep("ask");
  };

  const submitRecovery = () =>
    void run(async () => {
      if (!(await unlockWithRecoveryKey(input))) {
        throw new Error(t("That recovery key didn't work."));
      }
    });

  const header = (title: string, body?: string) => (
    <div className="flex items-start gap-3 px-2.5 pb-2.5 pt-2">
      <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-ink/[0.07] text-ink">
        <KeyRound size={16} strokeWidth={2} />
      </span>
      <div className="min-w-0 flex-1">
        <h2 id={headingId} className="text-[14px] font-semibold leading-tight text-ink">
          {title}
        </h2>
        {body && <p className="mt-1 text-[11.5px] leading-[16px] text-ink-subtle">{body}</p>}
      </div>
    </div>
  );

  const errorLine = error && (
    <p role="alert" className="px-2.5 pb-1 text-[12px] leading-[16px] text-danger">
      {error}
    </p>
  );

  if (step === "checking") {
    return <div className="flex flex-col">{header(t("Signed in to Harbor"), t("Checking…"))}</div>;
  }

  if (step === "linking") {
    return (
      <div key={step} className="flex animate-fade-in flex-col">
        {header(
          t("Approve from another device"),
          t(
            "On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:",
          ),
        )}
        <div className={PANEL_RULE} />
        <div className="mx-1 rounded-lg bg-ink/[0.05] px-3 py-3 ring-1 ring-edge-soft">
          <p className="animate-badge-pop select-all break-all text-center font-mono text-[15px] font-semibold tracking-[0.12em] text-ink">
            {formatCode(code)}
          </p>
        </div>
        <p className="px-2.5 pt-2 text-[11.5px] leading-[16px] text-ink-subtle">
          {t("Waiting for your other device…")}
        </p>
        <div className={PANEL_RULE} />
        <button type="button" onClick={back} className={PANEL_QUIET}>
          {t("Cancel")}
        </button>
      </div>
    );
  }

  if (step === "recovery") {
    return (
      <div key={step} className="flex animate-fade-in flex-col">
        {header(t("Use recovery key"))}
        <div className={PANEL_RULE} />
        <div className="px-1 pb-1.5 pt-1">
          <TextField
            label={t("Recovery key")}
            value={input}
            onChange={setInput}
            onEnter={submitRecovery}
          />
        </div>
        {errorLine}
        <button
          type="button"
          onClick={submitRecovery}
          disabled={!input || busy}
          className={PANEL_ACTION}
        >
          {t("Confirm")}
        </button>
        <button type="button" onClick={back} className={`${PANEL_QUIET} mt-1`}>
          {t("Cancel")}
        </button>
      </div>
    );
  }

  return (
    <div key={step} className="flex animate-fade-in flex-col">
      {header(
        t("This device needs your key"),
        t("Approve it from a device that already has your sign-ins, or use your recovery key."),
      )}
      <div className={PANEL_RULE} />
      {errorLine}
      <button
        type="button"
        disabled={busy}
        onClick={() =>
          void run(async () => {
            setCode(await requestLink(deviceName()));
            setStep("linking");
          })
        }
        className={PANEL_ACTION}
      >
        {t("Approve from another device")}
      </button>
      <button type="button" onClick={() => setStep("recovery")} className={`${PANEL_QUIET} mt-1`}>
        {t("Use recovery key")}
      </button>
      <div className={PANEL_RULE} />
      <button type="button" onClick={() => done.current()} className={PANEL_QUIET}>
        {t("Not now")}
      </button>
    </div>
  );
}
