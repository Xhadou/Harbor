import { useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { KeyRound, Loader2, LogIn, X } from "@/views/settings/icons";
import { HarborMark } from "@/components/icons/harbor-mark";
import { PANEL_ACTION, PANEL_RULE } from "@/components/panel-kit";
import { ModalShell, useModalExit } from "@/components/modal-shell";
import { loginIdentity, registerIdentity } from "@/lib/account/identity";
import { accountErrorMessage, type AccountErrorMessage } from "@/lib/account/error-messages";
import { PasswordField, TextField } from "./fields";
import { AccountRecoverForm } from "./account-recover-form";
import { AccountTerms } from "./account-terms";
import { AccountValueProps } from "./account-value-props";
import { useT } from "@/lib/i18n";
import { Section } from "@/views/settings/shared";
import { ROW_ACTION_PRIMARY } from "@/views/settings/kit";

type Mode = "signin" | "register";

const MODES: { id: Mode; label: string; action: string }[] = [
  { id: "signin", label: "Sign in", action: "Sign in" },
  { id: "register", label: "Create account", action: "Create my account" },
];

const USERNAME_RE = /^[a-zA-Z0-9_]{3,24}$/;

function Shell({
  inline,
  embedded = false,
  closing,
  onDismiss,
  children,
  heading,
  subtitle,
  dismissible = false,
}: {
  inline: boolean;
  embedded?: boolean;
  closing: boolean;
  onDismiss: () => void;
  children: React.ReactNode;
  heading?: string;
  subtitle?: string;
  dismissible?: boolean;
}) {
  const t = useT();
  if (embedded) return <>{children}</>;
  if (!inline) {
    return (
      <ModalShell closing={closing} onDismiss={onDismiss}>
        {children}
      </ModalShell>
    );
  }
  return (
    <div className="hset-account-auth animate-lift-in relative w-full max-w-[560px] [&_label]:text-[16.5px] [&_label]:leading-6 [&_label~span]:text-[15.5px] [&_label~span]:leading-[22px] [&_input]:bg-elevated [&_input]:rounded-[10px]">
      {heading ? (
        <div
          className={
            dismissible
              ? "[&_.hset-section-title]:pe-14 [&_.harbor-settings-section>p]:pe-14"
              : undefined
          }
        >
          <Section title={heading} subtitle={subtitle}>
            {children}
          </Section>
        </div>
      ) : (
        children
      )}
      {dismissible && (
        <button
          type="button"
          onClick={onDismiss}
          aria-label={t("Close")}
          className="absolute end-0 top-0 grid h-11 w-11 place-items-center rounded-md text-ink-muted transition-colors hover:bg-elevated hover:text-ink"
        >
          <X size={16} />
        </button>
      )}
    </div>
  );
}

export function AccountAuthForm({
  onRecovery,
  onClose,
  inline = false,
  initialMode = "register",
  initialUsername = "",
  embedded = false,
  onSignIn,
  onBusyChange,
  headingId,
  trailing,
  underMark = false,
}: {
  onRecovery?: (code: string) => void;
  onClose?: () => void;
  inline?: boolean;
  initialMode?: Mode;
  initialUsername?: string;
  embedded?: boolean;
  onSignIn?: () => void;
  onBusyChange?: (busy: boolean) => void;
  /** Embedded only: the id the panel's dialog is labelled by, and what sits at the header's end. */
  headingId?: string;
  trailing?: ReactNode;
  /** Embedded only: the page already shows Harbor's mark over the panel. */
  underMark?: boolean;
}) {
  const t = useT();
  const { closing, close } = useModalExit(() => onClose?.());
  const switchRef = useRef<HTMLDivElement | null>(null);
  const modeRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const thumbRef = useRef<HTMLSpanElement | null>(null);
  const prevMode = useRef(-1);
  const [view, setView] = useState<"auth" | "recover">("auth");
  const [mode, setMode] = useState<Mode>(initialMode);
  const [username, setUsername] = useState(initialUsername);
  const [password, setPassword] = useState("");
  const [repeat, setRepeat] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AccountErrorMessage | null>(null);

  const trimmed = username.trim();
  const usernameOk = USERNAME_RE.test(trimmed);
  const passwordOk =
    mode === "register" ? password.length >= 8 && repeat === password : password.length > 0;
  const mismatch = mode === "register" && repeat.length > 0 && repeat !== password;
  const ready = usernameOk && passwordOk;
  const usernameHint =
    mode === "register" && trimmed.length > 0 && !usernameOk
      ? "3 to 24 letters, numbers, or underscores."
      : undefined;

  const submit = async () => {
    if (!ready || busy) return;
    setBusy(true);
    onBusyChange?.(true);
    setError(null);
    try {
      if (mode === "register") {
        const { recoveryCode } = await registerIdentity(trimmed, password);
        onRecovery?.(recoveryCode);
      } else {
        await loginIdentity(trimmed, password);
        onSignIn?.();
      }
    } catch (err) {
      setError(accountErrorMessage(err));
    } finally {
      setBusy(false);
      onBusyChange?.(false);
    }
  };

  const active = MODES.find((m) => m.id === mode)!;
  const modeIndex = MODES.findIndex((m) => m.id === mode);

  useLayoutEffect(() => {
    if (view !== "auth") return;
    const thumb = thumbRef.current;
    const to = modeRefs.current[modeIndex];
    if (!thumb || !to) return;
    const from = prevMode.current >= 0 ? modeRefs.current[prevMode.current] : null;
    prevMode.current = modeIndex;
    const measure = () => {
      thumb.style.left = `${to.offsetLeft}px`;
      thumb.style.top = `${to.offsetTop}px`;
      thumb.style.width = `${to.offsetWidth}px`;
      thumb.style.height = `${to.offsetHeight}px`;
      thumb.style.opacity = "1";
    };
    measure();
    const switcher = switchRef.current;
    const observer = typeof ResizeObserver !== "undefined" ? new ResizeObserver(measure) : null;
    if (observer && switcher) observer.observe(switcher);
    else window.addEventListener("resize", measure);

    if (from && from !== to && !window.matchMedia?.("(prefers-reduced-motion: reduce)").matches) {
      const edge = Math.min(from.offsetLeft, to.offsetLeft);
      const far = Math.max(from.offsetLeft + from.offsetWidth, to.offsetLeft + to.offsetWidth);
      thumb.animate(
        [
          { left: `${from.offsetLeft}px`, width: `${from.offsetWidth}px` },
          { left: `${edge}px`, width: `${far - edge}px`, offset: 0.48 },
          { left: `${to.offsetLeft}px`, width: `${to.offsetWidth}px` },
        ],
        { duration: 440, easing: "ease-in-out" },
      );
    }
    return () => {
      observer?.disconnect();
      window.removeEventListener("resize", measure);
    };
  }, [modeIndex, view]);

  if (view === "recover") {
    return (
      <Shell inline={inline} embedded={embedded} closing={closing} onDismiss={close}>
        <div className="overflow-y-auto">
          <AccountRecoverForm
            inline={inline}
            headingId={headingId}
            trailing={trailing}
            onBusyChange={onBusyChange}
            onBack={() => setView("auth")}
            onReset={(code) => {
              setView("auth");
              onRecovery?.(code);
            }}
          />
        </div>
      </Shell>
    );
  }

  const heading = mode === "register" ? t("Create your Harbor account") : t("Sign in to Harbor");
  const subtitle =
    mode === "register"
      ? t("Keep your settings and profiles in sync across your devices.")
      : t("Sign in to pick up where you left off.");

  const switcher = (compact: boolean) => (
    <div
      ref={switchRef}
      className={
        compact
          ? "relative flex items-center gap-1 rounded-lg bg-ink/[0.05] p-0.5"
          : "relative flex items-center gap-1 rounded-md bg-canvas p-1"
      }
    >
      <span
        ref={thumbRef}
        aria-hidden
        className={
          compact
            ? "pointer-events-none absolute rounded-md bg-ink/[0.13] opacity-0 shadow-[0_1px_2px_rgba(0,0,0,0.3)]"
            : "pointer-events-none absolute rounded-[4px] bg-ink opacity-0"
        }
      />
      {MODES.map((m, i) => (
        <button
          key={m.id}
          type="button"
          disabled={!!onBusyChange && busy}
          aria-pressed={mode === m.id}
          ref={(el) => {
            modeRefs.current[i] = el;
          }}
          onClick={() => {
            setMode(m.id);
            setError(null);
          }}
          className={
            compact
              ? `relative z-10 h-7 flex-1 rounded-md text-[12.5px] font-medium transition-colors duration-200 ${
                  mode === m.id ? "text-ink" : "text-ink-subtle hover:text-ink"
                }`
              : `relative z-10 h-11 flex-1 rounded-[4px] text-[15px] font-semibold transition-colors duration-200 ${
                  mode === m.id ? "text-canvas" : "text-ink-muted hover:text-ink"
                }`
          }
        >
          {t(m.label)}
        </button>
      ))}
    </div>
  );

  const fields = (
    <>
      <TextField
        label={t("Username")}
        value={username}
        onChange={setUsername}
        placeholder={t("yourname")}
        maxLength={24}
        hint={usernameHint ? t(usernameHint) : undefined}
        tone={usernameHint ? "danger" : "muted"}
        autoComplete="username"
      />
      <PasswordField
        label={t("Password")}
        value={password}
        onChange={setPassword}
        placeholder={mode === "register" ? t("At least 8 characters") : t("Your password")}
        onEnter={submit}
      />
      {mode === "register" && (
        <PasswordField
          label={t("Re-enter password")}
          value={repeat}
          onChange={setRepeat}
          onEnter={submit}
          hint={mismatch ? t("Passwords don't match.") : undefined}
          tone={mismatch ? "danger" : "muted"}
        />
      )}
    </>
  );

  const recoveryNote = t(
    "We'll show a one-time recovery key right after you sign up. Save it: it's the only way back in if you forget your password.",
  );

  if (embedded) {
    // The panel look of the account menu: a header like the menu's, hairline rules, the
    // fields in soft wells and the one thing it asks for as the soft button at the foot.
    return (
      <div className="flex flex-col">
        <div className="flex items-center gap-3 px-2.5 pb-2.5 pt-2">
          {!underMark && (
            <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-ink/[0.07] text-ink">
              <HarborMark className="h-[18px] w-[18px]" />
            </span>
          )}
          <div className="min-w-0 flex-1">
            <h2
              id={headingId}
              className="truncate text-[14px] font-semibold leading-tight text-ink"
            >
              {heading}
            </h2>
            <p
              className={`mt-0.5 text-[11.5px] text-ink-subtle ${underMark ? "leading-4" : "truncate"}`}
            >
              {subtitle}
            </p>
          </div>
          {trailing}
        </div>
        <div className={PANEL_RULE} />
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void submit();
          }}
          className="flex flex-col"
        >
          <div className="flex flex-col gap-3 px-2.5 pb-1 pt-1.5">
            {switcher(true)}
            {fields}
            {mode === "signin" && (
              <button
                type="button"
                disabled={!!onBusyChange && busy}
                onClick={() => {
                  setView("recover");
                  setError(null);
                }}
                className="-mt-1.5 min-h-7 self-end rounded-md px-1 text-[12px] font-medium text-ink-subtle transition-colors hover:text-ink"
              >
                {t("Forgot password?")}
              </button>
            )}
            {error && (
              <p
                role="alert"
                className="rounded-lg bg-danger/10 px-3 py-2 text-[12.5px] leading-snug text-danger"
              >
                {error.kind === "built-in" ? t(error.key) : error.detail}
              </p>
            )}
            {mode === "register" && (
              <p className="flex items-start gap-2 text-[11.5px] leading-[16px] text-ink-subtle">
                <KeyRound size={12} className="mt-0.5 shrink-0" />
                {recoveryNote}
              </p>
            )}
            {mode === "register" && (
              <AccountTerms className="text-[11.5px] leading-[16px] text-ink-subtle" />
            )}
          </div>
          <div className={PANEL_RULE} />
          <button type="submit" disabled={!ready || busy} className={PANEL_ACTION}>
            {busy ? (
              <Loader2 size={15} className="animate-spin" />
            ) : (
              <LogIn size={15} strokeWidth={2} className="rtl:-scale-x-100" />
            )}
            {t(active.action)}
          </button>
        </form>
      </div>
    );
  }

  return (
    <Shell
      inline={inline}
      embedded={embedded}
      closing={closing}
      onDismiss={close}
      heading={heading}
      subtitle={subtitle}
      dismissible={!!onClose}
    >
      {!inline && (
        <div className="flex items-start gap-4 px-6 pt-6">
          <div className="flex min-w-0 flex-1 flex-col gap-1">
            <h2 className="text-[20px] font-semibold leading-7 tracking-tight text-ink">
              {heading}
            </h2>
            <p className="text-[15px] leading-[22px] text-ink-muted">{subtitle}</p>
          </div>
          {onClose && (
            <button
              type="button"
              onClick={close}
              aria-label={t("Close")}
              className="grid h-11 w-11 shrink-0 place-items-center rounded-md text-ink-muted transition-colors hover:bg-elevated hover:text-ink"
            >
              <X size={16} />
            </button>
          )}
        </div>
      )}

      <div
        className={
          inline
            ? "flex min-w-0 flex-col gap-6 pt-4"
            : "flex min-h-0 flex-1 flex-col gap-5 overflow-y-auto p-6"
        }
      >
        {!inline && !embedded && mode === "register" && <AccountValueProps />}

        {switcher(false)}

        <form
          onSubmit={(e) => {
            e.preventDefault();
            void submit();
          }}
          className="flex flex-col gap-4"
        >
          {fields}

          {mode === "signin" && (
            <button
              type="button"
              disabled={!!onBusyChange && busy}
              onClick={() => {
                setView("recover");
                setError(null);
              }}
              className={
                inline
                  ? "-mt-1 min-h-11 self-end text-[15px] font-medium text-ink-muted transition-colors hover:text-ink"
                  : "-mt-1 min-h-11 self-end text-[14px] font-medium text-ink-muted transition-colors hover:text-ink"
              }
            >
              {t("Forgot password?")}
            </button>
          )}

          {error && (
            <p
              role="alert"
              className={
                inline
                  ? "rounded-md bg-danger/10 px-3.5 py-3 text-[15.5px] leading-[22px] text-danger"
                  : "rounded-md bg-danger/10 px-3.5 py-2.5 text-[14px] leading-snug text-danger"
              }
            >
              {error.kind === "built-in" ? t(error.key) : error.detail}
            </p>
          )}

          {mode === "register" && (
            <p
              className={
                inline
                  ? "flex items-start gap-2.5 text-[15.5px] leading-[22px] text-ink-muted"
                  : "flex items-start gap-2 rounded-md bg-canvas px-3.5 py-3 text-[14px] leading-[21px] text-ink-muted"
              }
            >
              <KeyRound size={13} className="mt-0.5 shrink-0" />
              {recoveryNote}
            </p>
          )}
          {mode === "register" && (
            <AccountTerms
              className={
                inline
                  ? "text-[15.5px] leading-[22px] text-ink-muted"
                  : "text-[14px] leading-[21px] text-ink-muted"
              }
            />
          )}

          <div className="flex items-center justify-end gap-3">
            <button
              type="submit"
              disabled={!ready || busy}
              className={
                inline
                  ? ROW_ACTION_PRIMARY
                  : "harbor-press-pop flex min-h-11 items-center justify-center gap-2 rounded-md bg-ink px-4 py-2 text-[15px] font-semibold text-canvas transition-opacity duration-150 hover:opacity-90 disabled:opacity-40"
              }
            >
              {busy && <Loader2 size={16} className="animate-spin" />}
              {t(active.action)}
            </button>
          </div>
        </form>
      </div>
    </Shell>
  );
}
