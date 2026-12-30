import { useContext, useState, type ReactNode } from "react";
import { ArrowLeft, Loader2 } from "@/views/settings/icons";
import { PANEL_ACTION, PANEL_CORNER_BUTTON, PANEL_RULE } from "@/components/panel-kit";
import { recoverIdentity } from "@/lib/account/identity";
import { RECOVERY_KEY_LENGTH } from "@/lib/account/recovery-key";
import { accountErrorMessage, type AccountErrorMessage } from "@/lib/account/error-messages";
import { FieldLook, PasswordField, TextField } from "./fields";
import { RecoveryKeyInput } from "./recovery-key-input";
import { useT } from "@/lib/i18n";
import { Section } from "@/views/settings/shared";
import { ROW_ACTION_PRIMARY } from "@/views/settings/kit";

const USERNAME_RE = /^[a-zA-Z0-9_]{3,24}$/;

type Mode = "key";

export function AccountRecoverForm({
  onBack,
  onReset,
  inline = false,
  onBusyChange,
  headingId,
  trailing,
}: {
  onBack: () => void;
  onReset: (newCode: string) => void;
  inline?: boolean;
  onBusyChange?: (busy: boolean) => void;
  /** Inside a panel: the id the dialog is labelled by, and what sits at the header's end. */
  headingId?: string;
  trailing?: ReactNode;
}) {
  const t = useT();
  const panel = useContext(FieldLook) === "panel";
  const [mode, setMode] = useState<Mode>("key");
  const [username, setUsername] = useState("");
  const [key, setKey] = useState("");
  const [password, setPassword] = useState("");
  const [repeat, setRepeat] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AccountErrorMessage | null>(null);

  const usernameOk = USERNAME_RE.test(username.trim());
  const keyReady =
    usernameOk && key.length >= RECOVERY_KEY_LENGTH && password.length >= 8 && repeat === password;
  const mismatch = repeat.length > 0 && repeat !== password;

  const submitKey = async () => {
    if (!keyReady || busy) return;
    setBusy(true);
    onBusyChange?.(true);
    setError(null);
    try {
      const { recoveryCode } = await recoverIdentity(username.trim(), key, password);
      onReset(recoveryCode);
    } catch (err) {
      setError(accountErrorMessage(err));
    } finally {
      setBusy(false);
      onBusyChange?.(false);
    }
  };

  const switchMode = (next: Mode) => {
    setMode(next);
    setError(null);
    setPassword("");
    setRepeat("");
  };

  const heading =
    mode === "key"
      ? t("Reset your password")
      : mode === "discord-request"
        ? t("Recover via Discord")
        : t("Enter your code");
  const subheading =
    mode === "key"
      ? t(
          "Enter your username and the recovery key you saved. We'll set a new password and sign you in.",
        )
      : mode === "discord-request"
        ? t(
            "If this account has Discord linked, we'll DM you a code to reset your password without the recovery key.",
          )
        : t("We sent a 6-digit code to your Discord DMs. It expires in 10 minutes.");

  if (panel && mode === "key") {
    return (
      <div className="flex flex-col">
        <div className="flex items-start gap-2 px-1.5 pb-2.5 pt-1.5">
          <button
            type="button"
            disabled={!!onBusyChange && busy}
            onClick={onBack}
            aria-label={t("Back")}
            className={`${PANEL_CORNER_BUTTON} mt-0.5`}
          >
            <ArrowLeft size={15} strokeWidth={2} className="rtl:rotate-180" />
          </button>
          <div className="min-w-0 flex-1 pt-1">
            <h2 id={headingId} className="text-[14px] font-semibold leading-tight text-ink">
              {heading}
            </h2>
            <p className="mt-1 text-[11.5px] leading-[16px] text-ink-subtle">{subheading}</p>
          </div>
          {trailing}
        </div>
        <div className={PANEL_RULE} />
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void submitKey();
          }}
          className="flex flex-col"
        >
          <div className="flex flex-col gap-3 px-2.5 pb-1.5 pt-1.5">
            <TextField
              label={t("Username")}
              value={username}
              onChange={setUsername}
              placeholder={t("yourname")}
              maxLength={24}
              autoComplete="username"
            />
            <RecoveryKeyInput onChange={setKey} />
            <PasswordField
              label={t("New password")}
              value={password}
              onChange={setPassword}
              placeholder={t("At least 8 characters")}
              onEnter={submitKey}
            />
            <PasswordField
              label={t("Re-enter password")}
              value={repeat}
              onChange={setRepeat}
              onEnter={submitKey}
              hint={mismatch ? t("Passwords don't match.") : undefined}
              tone={mismatch ? "danger" : "muted"}
            />
            {error && (
              <p
                role="alert"
                className="rounded-lg bg-danger/10 px-3 py-2 text-[12.5px] leading-snug text-danger"
              >
                {error.kind === "built-in" ? t(error.key) : error.detail}
              </p>
            )}
          </div>
          <div className={PANEL_RULE} />
          <button type="submit" disabled={!keyReady || busy} className={PANEL_ACTION}>
            {busy && <Loader2 size={15} className="animate-spin" />}
            {t("Reset password")}
          </button>
        </form>
      </div>
    );
  }

  const content = (
    <div
      className={inline ? "flex min-w-0 flex-col gap-6 pt-4" : "flex flex-col gap-6 bg-surface p-6"}
    >
      {!inline && (
        <div className="flex items-start gap-3">
          <button
            type="button"
            disabled={!!onBusyChange && busy}
            onClick={() => (mode === "key" ? onBack() : switchMode("key"))}
            aria-label={t("Back")}
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-lg text-ink-muted transition-colors hover:bg-elevated hover:text-ink"
          >
            <ArrowLeft size={17} strokeWidth={2} />
          </button>
          <div className="flex flex-col">
            <h2 className="text-[20px] font-semibold leading-7 tracking-tight text-ink">
              {heading}
            </h2>
            <p className="mt-1 text-[15px] leading-[22px] text-ink-muted">{subheading}</p>
          </div>
        </div>
      )}

      {mode === "key" && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void submitKey();
          }}
          className="flex flex-col gap-4"
        >
          <TextField
            label={t("Username")}
            value={username}
            onChange={setUsername}
            placeholder={t("yourname")}
            maxLength={24}
            autoComplete="username"
          />
          <RecoveryKeyInput onChange={setKey} inline={inline} />
          <PasswordField
            label={t("New password")}
            value={password}
            onChange={setPassword}
            placeholder={t("At least 8 characters")}
            onEnter={submitKey}
          />
          <PasswordField
            label={t("Re-enter password")}
            value={repeat}
            onChange={setRepeat}
            onEnter={submitKey}
            hint={mismatch ? t("Passwords don't match.") : undefined}
            tone={mismatch ? "danger" : "muted"}
          />

          {error && (
            <p
              role={inline ? "alert" : undefined}
              className={
                inline
                  ? "rounded-md bg-danger/10 px-3.5 py-3 text-[15.5px] leading-[22px] text-danger"
                  : "text-[12.5px] text-danger"
              }
            >
              {error.kind === "built-in" ? t(error.key) : error.detail}
            </p>
          )}

          <button
            type="submit"
            disabled={!keyReady || busy}
            className={
              inline
                ? `${ROW_ACTION_PRIMARY} self-end justify-center`
                : "flex h-11 items-center justify-center gap-2 rounded-md bg-accent text-[14px] font-semibold text-canvas transition-all duration-150 hover:opacity-90 active:scale-[0.99] disabled:opacity-40 disabled:active:scale-100"
            }
          >
            {busy && <Loader2 size={16} className="animate-spin" />}
            {t("Reset password")}
          </button>
        </form>
      )}
    </div>
  );

  if (!inline) return content;
  return (
    <div className="hset-account-auth relative w-full max-w-[560px] [&_.hset-section-title]:pe-14 [&_.harbor-settings-section>p]:pe-14 [&_label]:text-[16.5px] [&_label]:leading-6 [&_label~span]:text-[15.5px] [&_label~span]:leading-[22px] [&_input]:bg-elevated [&_input]:rounded-[10px]">
      <Section title={heading} subtitle={subheading}>
        {content}
      </Section>
      <button
        type="button"
        disabled={!!onBusyChange && busy}
        onClick={() => (mode === "key" ? onBack() : switchMode("key"))}
        aria-label={t("Back")}
        className="absolute end-0 top-0 grid h-11 w-11 place-items-center rounded-md text-ink-muted transition-colors hover:bg-elevated hover:text-ink"
      >
        <ArrowLeft size={17} strokeWidth={2} className="rtl:rotate-180" />
      </button>
    </div>
  );
}
