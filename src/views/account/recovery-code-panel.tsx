import { useState, type ReactNode } from "react";
import { Check, Copy, KeyRound } from "@/views/settings/icons";
import { useT } from "@/lib/i18n";
import { PANEL_ACTION, PANEL_QUIET, PANEL_ROW, PANEL_RULE } from "@/components/panel-kit";

/**
 * The one-time recovery code, shown inside the sign-in panel right after an account is made
 * or a password reset. The Settings copy of this step (RecoveryReveal) keeps its own dialog.
 */
export function RecoveryCodePanel({
  code,
  headingId,
  onDone,
  trailing,
}: {
  code: string;
  headingId: string;
  onDone: () => void;
  trailing?: ReactNode;
}) {
  const t = useT();
  const [copied, setCopied] = useState(false);
  const [saved, setSaved] = useState(false);

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(code);
      setCopied(true);
      setTimeout(() => setCopied(false), 1500);
    } catch {
      /* ignore */
    }
  };

  return (
    <div className="flex flex-col">
      <div className="flex items-start gap-3 px-2.5 pb-2.5 pt-2">
        <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-ink/[0.07] text-ink">
          <KeyRound size={16} strokeWidth={2} />
        </span>
        <div className="min-w-0 flex-1">
          <h2 id={headingId} className="text-[14px] font-semibold leading-tight text-ink">
            {t("Save your recovery code")}
          </h2>
          <p className="mt-1 text-[11.5px] leading-[16px] text-ink-subtle">
            {t(
              "This is the only time you'll see it. If you ever forget your password, this code is the only way back into your account. Store it somewhere safe.",
            )}
          </p>
        </div>
        {trailing}
      </div>
      <div className={PANEL_RULE} />
      <div className="flex flex-col gap-1.5 px-1 pt-1">
        <div className="flex flex-col items-center gap-1 rounded-lg bg-ink/[0.05] px-3 pb-1.5 pt-3 ring-1 ring-edge-soft">
          <span className="animate-badge-pop select-all break-all text-center font-mono text-[15px] font-semibold tracking-[0.12em] text-ink">
            {code}
          </span>
          <button type="button" onClick={copy} className={`${PANEL_QUIET} h-8 py-0 text-[12.5px]`}>
            {copied ? <Check size={14} /> : <Copy size={14} />}
            {copied ? t("Copied") : t("Copy code")}
          </button>
        </div>
        <button
          type="button"
          onClick={() => setSaved((s) => !s)}
          aria-pressed={saved}
          className={`${PANEL_ROW} text-[12.5px] leading-[17px]`}
        >
          <span
            className={`flex h-[18px] w-[18px] shrink-0 items-center justify-center rounded-[5px] transition-colors duration-150 ${
              saved ? "bg-accent text-canvas" : "bg-ink/[0.07] ring-1 ring-edge"
            }`}
          >
            {saved && <Check size={12} strokeWidth={3} />}
          </span>
          {t("I've saved my recovery code somewhere safe.")}
        </button>
      </div>
      <div className={PANEL_RULE} />
      <button type="button" onClick={onDone} disabled={!saved} className={PANEL_ACTION}>
        {t("Continue")}
      </button>
    </div>
  );
}
