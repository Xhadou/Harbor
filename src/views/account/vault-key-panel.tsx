import { KeyRound } from "@/views/settings/icons";
import { useT } from "@/lib/i18n";
import { PANEL_ACTION, PANEL_QUIET, PANEL_RULE } from "@/components/panel-kit";
import { formatCode } from "@/lib/profile-sync/vault-crypto";
import { TextField } from "./fields";
import { useVaultKey } from "./use-vault-key";

/** The step after a Harbor sign-in that brings the account's key here, as a panel (use-vault-key.ts). */
export function VaultKeyPanel({ headingId, onDone }: { headingId: string; onDone: () => void }) {
  const t = useT();
  const { step, code, input, type, busy, error, link, typeKey, back, unlock } = useVaultKey(onDone);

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
          <TextField label={t("Recovery key")} value={input} onChange={type} onEnter={unlock} />
        </div>
        {errorLine}
        <button type="button" onClick={unlock} disabled={!input || busy} className={PANEL_ACTION}>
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
      <button type="button" disabled={busy} onClick={link} className={PANEL_ACTION}>
        {t("Approve from another device")}
      </button>
      <button type="button" onClick={typeKey} className={`${PANEL_QUIET} mt-1`}>
        {t("Use recovery key")}
      </button>
      <div className={PANEL_RULE} />
      <button type="button" onClick={onDone} className={PANEL_QUIET}>
        {t("Not now")}
      </button>
    </div>
  );
}
