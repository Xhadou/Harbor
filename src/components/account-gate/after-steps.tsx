import { Loader2 } from "lucide-react";
import { useEffect, useState } from "react";
import { useT } from "@/lib/i18n";
import { formatCode } from "@/lib/profile-sync/vault-crypto";
import type { useVaultKey, VaultKeyStep } from "@/views/account/use-vault-key";
import { Check, Copy } from "@/views/settings/icons";
import {
  StepButton,
  StepCode,
  StepField,
  StepHead,
  StepLink,
  StepWord,
  useStepIds,
} from "./step-parts";
import { StepPart } from "./step-stage";

// The steps of the sign-in page that come after the account.

/** Signed in before a restart: its profiles have still to come. */
export function CheckingStep({ headingId }: { headingId: string }) {
  const t = useT();
  return (
    <>
      <StepHead id={headingId} title={t("Signed in to Harbor")} text={t("Checking…")} />
      <StepPart order={2} className="mt-[30px] text-ink-muted">
        <Loader2 size={18} className="animate-spin" />
      </StepPart>
    </>
  );
}

/** The recovery key, shown this once: on only when it is said to be saved. */
export function CodeStep({
  code,
  busy,
  headingId,
  onDone,
}: {
  code: string;
  busy: boolean;
  headingId: string;
  onDone: () => void;
}) {
  const t = useT();
  const [saved, setSaved] = useState(false);
  return (
    <>
      <StepHead
        id={headingId}
        title={t("Save your recovery code")}
        text={t(
          "This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe.",
        )}
      />
      <StepPart order={2} className="mt-[26px] flex flex-col items-center gap-1.5">
        <StepCode>{code}</StepCode>
        <CopyLink code={code} />
      </StepPart>
      <StepPart order={3} className="mt-4">
        <StepLink
          aria-pressed={saved}
          onClick={() => setSaved((s) => !s)}
          className="flex items-center gap-2.5 text-start"
        >
          <span className="gate-tick">
            <span>
              <Check size={13} strokeWidth={3} />
            </span>
          </span>
          {t("I've saved my recovery code somewhere safe.")}
        </StepLink>
      </StepPart>
      <StepPart order={4} className="mb-5 mt-[18px]">
        <StepButton title={t("Continue")} busy={busy} disabled={!saved} onClick={onDone} />
      </StepPart>
    </>
  );
}

function CopyLink({ code }: { code: string }) {
  const t = useT();
  const [copied, setCopied] = useState(0);
  useEffect(() => {
    if (!copied) return;
    const timer = window.setTimeout(() => setCopied(0), 1500);
    return () => window.clearTimeout(timer);
  }, [copied]);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(code);
      setCopied((n) => n + 1);
    } catch {
      /* The code is there to be read off. */
    }
  };
  return (
    <StepLink onClick={copy}>
      <span className="gate-either">
        <span data-off={copied ? "" : undefined} aria-hidden={copied > 0}>
          <Copy size={14} />
          {t("Copy code")}
        </span>
        <span data-off={copied ? undefined : ""} aria-hidden={!copied}>
          <Check size={14} />
          {t("Copied")}
        </span>
      </span>
      <span role="status" className="sr-only">
        {copied ? t("Copied") : ""}
      </span>
    </StepLink>
  );
}

/** Brings the account's key to this device, which still lacks it. */
export function KeyStep({
  keys,
  at,
  headingId,
  onLater,
}: {
  keys: ReturnType<typeof useVaultKey>;
  at: VaultKeyStep;
  headingId: string;
  onLater: () => void;
}) {
  const t = useT();
  const ids = useStepIds();
  const trouble = keys.step === at ? keys.error : null;
  const cancel = (
    <StepPart order={4} className="mt-2">
      <StepLink disabled={keys.busy} onClick={keys.back}>
        {t("Cancel")}
      </StepLink>
    </StepPart>
  );

  if (at === "linking") {
    return (
      <>
        <StepHead
          id={headingId}
          title={t("Approve from another device")}
          text={t(
            "On a device that has your sign-ins, open Settings › Harbor account › Add a device and type this code:",
          )}
        />
        <StepPart order={2} className="mt-7">
          <StepCode>{formatCode(keys.code)}</StepCode>
        </StepPart>
        <StepPart order={3} className="mt-3.5">
          <StepWord rule={t("Waiting for your other device…")} />
        </StepPart>
        {cancel}
      </>
    );
  }

  if (at === "recovery") {
    return (
      <>
        <StepHead id={headingId} title={t("What's your recovery key?")} />
        <StepPart order={2} className="mt-[26px]">
          <StepField
            kind="key"
            label={t("Recovery key")}
            value={keys.input}
            onChange={keys.type}
            onGo={() => {
              if (keys.step === at && keys.input && !keys.busy) keys.unlock();
            }}
            lit={keys.input !== ""}
            busy={keys.busy}
            wrong={!!trouble}
            describedBy={`${headingId} ${ids.word}`}
          />
        </StepPart>
        <StepPart order={3} className="mt-3">
          <StepWord id={ids.word} trouble={trouble} />
        </StepPart>
        {cancel}
      </>
    );
  }

  return (
    <>
      <StepHead
        id={headingId}
        title={t("This device needs your key")}
        text={t(
          "Approve it from a device that already has your sign-ins, or use your recovery key.",
        )}
      />
      <StepPart order={2} className="mt-7">
        <StepButton title={t("Approve from another device")} busy={keys.busy} onClick={keys.link} />
      </StepPart>
      <StepPart order={3} className="mt-3">
        <StepWord trouble={trouble} />
      </StepPart>
      <StepPart order={3} className="mt-1">
        <StepLink onClick={keys.typeKey}>{t("Use recovery key")}</StepLink>
      </StepPart>
      <StepPart order={4}>
        <StepLink onClick={onLater}>{t("Not now")}</StepLink>
      </StepPart>
    </>
  );
}
