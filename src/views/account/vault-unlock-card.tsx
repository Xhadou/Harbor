import { KeyRound } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { getSyncStatus, subscribeSyncStatus } from "@/lib/profile-sync/status";
import { requestSyncPull } from "@/lib/profile-sync/scheduler";
import { formatCode } from "@/lib/profile-sync/vault-crypto";
import {
  approveLink,
  cancelLink,
  checkLinkAnswer,
  hasPasswordKey,
  replaceRecoveryKey,
  requestLink,
  setUpVault,
  subscribeVaultState,
  unlockWithRecoveryKey,
  vaultState,
  type VaultState,
} from "@/lib/profile-sync/vault-keys";
import { useT } from "@/lib/i18n";
import { accountErrorMessage } from "@/lib/account/error-messages";
import { confirmPassword } from "@/lib/account/identity";
import { SettingRow } from "@/views/settings/kit";
import { SButton } from "@/views/settings/ui";
import { PasswordField, TextField } from "./fields";

type Step =
  | { kind: "idle" }
  | { kind: "recovery-shown"; code: string }
  | { kind: "linking"; code: string }
  | { kind: "enter-recovery" }
  | { kind: "add-device" }
  | { kind: "sent" };

export function deviceName(): string {
  const ua = typeof navigator !== "undefined" ? navigator.userAgent : "";
  if (/Mac/.test(ua)) return "Mac";
  if (/Windows/.test(ua)) return "Windows PC";
  if (/Android/.test(ua)) return "Android";
  if (/Linux/.test(ua)) return "Linux PC";
  return "Device";
}

const POLL_MS = 4000;

/**
 * The account vault's key, on this device. Each sealed sign-in is readable only with a key
 * the server never sees, so a device gets it from another device (the user types the code
 * this one shows) or from the recovery key. See lib/profile-sync/vault-crypto.ts.
 */
export function VaultUnlockCard() {
  const t = useT();
  const [state, setState] = useState<VaultState | null>(null);
  const [pulled, setPulled] = useState(() => getSyncStatus().everPulled);
  const [step, setStep] = useState<Step>({ kind: "idle" });
  const [input, setInput] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const stepRef = useRef(step);
  stepRef.current = step;

  useEffect(() => {
    let alive = true;
    const read = () => void vaultState().then((s) => alive && setState(s));
    read();
    const offVault = subscribeVaultState(read);
    const offStatus = subscribeSyncStatus(() => setPulled(getSyncStatus().everPulled));
    return () => {
      alive = false;
      offVault();
      offStatus();
    };
  }, []);

  // The new device waits for the other one's answer.
  useEffect(() => {
    if (step.kind !== "linking") return;
    const timer = setInterval(() => {
      void checkLinkAnswer().then((done) => {
        if (done && stepRef.current.kind === "linking") setStep({ kind: "idle" });
      });
    }, POLL_MS);
    return () => clearInterval(timer);
  }, [step.kind]);

  useEffect(() => () => cancelLink(), []);

  // Until the first pull this device cannot know whether the account already has a key,
  // and offering "Turn on" then would make a second, competing one.
  if (!pulled || state == null) return null;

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

  const reset = () => {
    setInput("");
    setError(null);
    setStep({ kind: "idle" });
  };

  const errorLine = error && (
    <p
      role="alert"
      className="rounded-md bg-danger/10 px-3.5 py-2.5 text-[14px] leading-snug text-danger"
    >
      {error}
    </p>
  );

  const codeBlock = (code: string) => (
    <p className="select-all rounded-md bg-elevated px-3.5 py-3 text-center font-mono text-[17px] tracking-wider text-ink">
      {formatCode(code)}
    </p>
  );

  if (step.kind === "recovery-shown") {
    return (
      <div className="flex flex-col gap-3 px-1 pb-2">
        <SettingRow
          label={t("Your recovery key")}
          desc={t(
            "Save it in a password manager or write it down. Harbor can't show it again, and it's the way back in if none of your devices are around.",
          )}
          icon={<KeyRound className="h-[18px] w-[18px]" />}
        />
        {codeBlock(step.code)}
        <div className="flex gap-2">
          <SButton onClick={() => void navigator.clipboard?.writeText(formatCode(step.code))}>
            {t("Copy")}
          </SButton>
          <SButton variant="primary" onClick={reset}>
            {t("I've saved it")}
          </SButton>
        </div>
      </div>
    );
  }

  if (step.kind === "linking") {
    return (
      <div className="flex flex-col gap-3 px-1 pb-2">
        <SettingRow
          label={t("Approve from another device")}
          desc={t(
            "On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:",
          )}
          icon={<KeyRound className="h-[18px] w-[18px]" />}
        />
        {codeBlock(step.code)}
        <p className="text-[14px] text-ink-subtle">{t("Waiting for your other device…")}</p>
        <div className="flex gap-2">
          <SButton
            onClick={() => {
              cancelLink();
              reset();
            }}
          >
            {t("Cancel")}
          </SButton>
        </div>
      </div>
    );
  }

  if (step.kind === "enter-recovery" || step.kind === "add-device") {
    const recovery = step.kind === "enter-recovery";
    const submit = () =>
      void run(async () => {
        if (recovery) {
          if (await unlockWithRecoveryKey(input)) return reset();
          throw new Error(t("That recovery key didn't work."));
        }
        // The new device's request may not have reached this one yet.
        for (let attempt = 0; attempt < 4; attempt += 1) {
          if (await approveLink(input)) {
            setInput("");
            setStep({ kind: "sent" });
            return;
          }
          requestSyncPull();
          await new Promise((r) => setTimeout(r, 2500));
        }
        throw new Error(t("No device is asking with that code yet. Check it and try again."));
      });
    return (
      <div className="flex flex-col gap-3 px-1 pb-2">
        <SettingRow
          label={recovery ? t("Use recovery key") : t("Add a device")}
          desc={recovery ? undefined : t("Type the code the new device shows.")}
          icon={<KeyRound className="h-[18px] w-[18px]" />}
        />
        <TextField
          label={recovery ? t("Recovery key") : t("Code")}
          value={input}
          onChange={setInput}
          onEnter={submit}
        />
        {errorLine}
        <div className="flex gap-2">
          <SButton variant="primary" onClick={submit} disabled={!input || busy}>
            {t("Confirm")}
          </SButton>
          <SButton onClick={reset}>{t("Cancel")}</SButton>
        </div>
      </div>
    );
  }

  if (step.kind === "sent") {
    return (
      <SettingRow
        label={t("Add a device")}
        desc={t("Sent. The other device finishes on its own.")}
        icon={<KeyRound className="h-[18px] w-[18px]" />}
      >
        <SButton onClick={reset}>{t("Done")}</SButton>
      </SettingRow>
    );
  }

  // Signed in before the password unlocked the vault: asked for once, no sign-out needed.
  const submitPassword = () =>
    void run(async () => {
      try {
        await confirmPassword(input);
      } catch (e) {
        const message = accountErrorMessage(e);
        throw new Error(message.kind === "built-in" ? t(message.key) : message.detail);
      }
      setInput("");
    });

  const passwordUnlock = (state === "off" || state === "locked") && !hasPasswordKey() && (
    <div className="flex flex-col gap-3 px-1 pb-2">
      <SettingRow
        label={t("Use your Harbor password")}
        desc={t(
          "Type it once and your sign-ins follow you to your other devices. The password itself is never sent.",
        )}
        icon={<KeyRound className="h-[18px] w-[18px]" />}
      />
      <PasswordField
        label={t("Password")}
        value={input}
        onChange={setInput}
        onEnter={submitPassword}
      />
      <div className="flex gap-2">
        <SButton variant="primary" onClick={submitPassword} disabled={!input || busy}>
          {t("Confirm")}
        </SButton>
      </div>
    </div>
  );

  if (state === "off" && passwordUnlock) {
    return (
      <>
        {passwordUnlock}
        {errorLine}
      </>
    );
  }

  if (state === "off") {
    return (
      <>
        <SettingRow
          label={t("Bring your sign-ins to your other devices")}
          desc={t(
            "Harbor locks your Stremio sign-ins and keys with a key only your devices hold, so Harbor's server can't read them.",
          )}
          icon={<KeyRound className="h-[18px] w-[18px]" />}
        >
          <SButton
            disabled={busy}
            onClick={() =>
              void run(async () => setStep({ kind: "recovery-shown", code: await setUpVault() }))
            }
          >
            {t("Turn on")}
          </SButton>
        </SettingRow>
        {errorLine}
      </>
    );
  }

  if (state === "locked") {
    return (
      <>
        {passwordUnlock}
        <SettingRow
          label={t("This device needs your key")}
          desc={t(
            "Approve it from a device that already has your sign-ins, or use your recovery key.",
          )}
          icon={<KeyRound className="h-[18px] w-[18px]" />}
        >
          <SButton
            disabled={busy}
            onClick={() =>
              void run(async () =>
                setStep({ kind: "linking", code: await requestLink(deviceName()) }),
              )
            }
          >
            {t("Approve from another device")}
          </SButton>
          <SButton onClick={() => setStep({ kind: "enter-recovery" })}>
            {t("Use recovery key")}
          </SButton>
        </SettingRow>
        {errorLine}
      </>
    );
  }

  return (
    <>
      <SettingRow
        label={t("Bring your sign-ins to your other devices")}
        desc={t(
          "Harbor locks your Stremio sign-ins and keys with a key only your devices hold, so Harbor's server can't read them.",
        )}
        icon={<KeyRound className="h-[18px] w-[18px]" />}
      >
        <SButton onClick={() => setStep({ kind: "add-device" })}>{t("Add a device")}</SButton>
        <SButton
          disabled={busy}
          onClick={() =>
            void run(async () =>
              setStep({ kind: "recovery-shown", code: await replaceRecoveryKey() }),
            )
          }
        >
          {t("New recovery key")}
        </SButton>
      </SettingRow>
      {errorLine}
    </>
  );
}
