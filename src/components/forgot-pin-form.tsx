import { useEffect, useRef, useState } from "react";
import { PANEL_ACTION, PANEL_QUIET } from "@/components/panel-kit";
import type { ForgotPin } from "@/hooks/use-forgot-pin";
import { useT } from "@/lib/i18n";
import { FieldLook, PasswordField } from "@/views/account/fields";

/** In place of the digits: the password that takes a forgotten PIN off. */
export function ForgotPinForm({
  forgot,
  onProved,
  onBack,
}: {
  forgot: ForgotPin;
  onProved: () => void;
  onBack: () => void;
}) {
  const t = useT();
  const [password, setPassword] = useState("");
  // Whoever goes back while it is being checked changed their mind.
  const here = useRef(true);
  useEffect(() => {
    here.current = true;
    return () => {
      here.current = false;
    };
  }, []);
  const submit = async () => {
    if ((await forgot.check(password)) && here.current) onProved();
  };
  return (
    <div className="mt-6 flex w-full max-w-[300px] flex-col gap-3">
      {forgot.proof && (
        <FieldLook.Provider value="panel">
          <PasswordField
            label={t("Password")}
            value={password}
            onChange={(v) => {
              forgot.clearError();
              setPassword(v);
            }}
            onEnter={() => void submit()}
            autoFocus
            hint={forgot.error ?? undefined}
            tone="danger"
          />
        </FieldLook.Provider>
      )}
      <div className="flex flex-col gap-1">
        {forgot.proof && (
          <button
            type="button"
            onClick={() => void submit()}
            disabled={!password || forgot.busy}
            className={PANEL_ACTION}
          >
            {forgot.busy ? t("Checking…") : t("Take the PIN off")}
          </button>
        )}
        <button type="button" onClick={onBack} className={PANEL_QUIET}>
          {t("Back to the PIN")}
        </button>
      </div>
    </div>
  );
}
