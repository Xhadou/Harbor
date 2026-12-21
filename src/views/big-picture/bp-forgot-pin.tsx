import { useEffect, useRef, useState } from "react";
import type { ForgotPin } from "@/hooks/use-forgot-pin";
import { pushBpBack } from "./bp-back";
import { useBpT } from "./bp-i18n";
import { BpOnboardField } from "./onboarding/bp-onboard-field";
import { BpOnboardKeyboard } from "./onboarding/bp-onboard-keyboard";
import { BpDecisionAction, BpDecisionNote, BpDecisionRow } from "./onboarding/bp-step-parts";
import { setBpFocus } from "./use-bp-focus";

const MAX = 200;

/** The password that takes a forgotten PIN off, typed with the remote. */
export function BpForgotPin({
  forgot,
  onProved,
  onBack,
}: {
  forgot: ForgotPin;
  onProved: () => void;
  onBack: () => void;
}) {
  const t = useBpT();
  const ref = useRef<HTMLDivElement | null>(null);
  const [password, setPassword] = useState("");
  const [reveal, setReveal] = useState(false);
  const here = useRef(true);

  useEffect(() => {
    here.current = true;
    const id = window.setTimeout(() => {
      const first = ref.current?.querySelector<HTMLElement>("[data-bp-focusable]");
      if (first) setBpFocus(first, { silent: true });
    }, 30);
    return () => {
      here.current = false;
      window.clearTimeout(id);
    };
  }, []);

  useEffect(
    () =>
      pushBpBack(() => {
        onBack();
        return true;
      }),
    [onBack],
  );

  const write = (next: string) => {
    forgot.clearError();
    setPassword(next.slice(0, MAX));
  };
  const submit = async () => {
    // Whoever goes back while it is being checked changed their mind.
    if ((await forgot.check(password)) && here.current) onProved();
  };

  return (
    <div
      ref={ref}
      className="flex w-full max-w-[min(88vw,980px)] flex-col gap-[clamp(12px,1.7vh,26px)]"
    >
      <h2
        className="font-display text-ink"
        style={{ fontSize: "clamp(19px, 2.6vh, 38px)", fontWeight: 500, lineHeight: 1.1 }}
      >
        {t("Forgot PIN?")}
      </h2>
      <BpDecisionNote text={forgot.error ?? forgot.text} alert={forgot.error !== null} />
      {forgot.proof && (
        <BpOnboardField
          label={t("Password")}
          value={password}
          placeholder=""
          secret
          revealed={reveal}
          onReveal={() => setReveal((r) => !r)}
          onChange={write}
          onSubmit={() => void submit()}
          active
        />
      )}
      <BpDecisionRow>
        {forgot.proof && (
          <BpDecisionAction
            label={forgot.busy ? t("Checking…") : t("Take the PIN off")}
            onSelect={() => void submit()}
            disabled={forgot.busy || !password}
          />
        )}
        <BpDecisionAction label={t("Back to the PIN")} tone="quiet" onSelect={onBack} />
      </BpDecisionRow>
      {forgot.proof && (
        <BpOnboardKeyboard
          onChar={(c) => write(password + c)}
          onBackspace={() => write(password.slice(0, -1))}
          onClear={() => write("")}
        />
      )}
    </div>
  );
}
