import { useEffect, useId, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { HarborMark } from "@/components/icons/harbor-mark";
import { useFocusTrap } from "@/components/modal-shell";
import { PANEL } from "@/components/panel-kit";
import { SoftDiv } from "@/components/soft-swap";
import { deviceOwner, ownerChange } from "@/lib/account/device-owner";
import { takeChangeFailed } from "@/lib/account/parked-data";
import { LANGUAGES, setUiLanguage, useT, type UiLanguage } from "@/lib/i18n";
import { useOnboarding } from "@/lib/onboarding";
import { useSettings } from "@/lib/settings";
import { currentAuthor, endedUsername, sessionEnded } from "@/lib/theme-auth";
import { AccountAuthForm } from "@/views/account/account-auth-form";
import { FieldLook } from "@/views/account/fields";
import { RecoveryCodePanel } from "@/views/account/recovery-code-panel";
import { VaultKeyPanel } from "@/views/account/vault-key-panel";
import { ChevronDown } from "@/views/settings/icons";

type Step = { kind: "form" } | { kind: "code"; code: string } | { kind: "key" };

/**
 * The page Harbor shows when nobody is signed in: sign in, make an account or reset a
 * forgotten password, in the panel the account menu uses. `onEnter` is called once the
 * account's profiles are here, or cannot be waited for any longer.
 */
export function SignInPage({
  state,
  settling,
  resting,
  onEnter,
}: {
  state: "arriving" | "shown" | "leaving";
  /** The sign-in was made before a restart: only its profiles have still to come. */
  settling: boolean;
  /** About to restart: nothing here is to be used any more. */
  resting: boolean;
  onEnter: () => void;
}) {
  const t = useT();
  const headingId = useId();
  const page = useRef<HTMLDivElement>(null);
  const { onboarded } = useOnboarding();
  const [step, setStep] = useState<Step>(settling ? { kind: "key" } : { kind: "form" });
  const [failed, setFailed] = useState(takeChangeFailed);
  const [known] = useState(() => deviceOwner() !== "" || sessionEnded());
  const [ended] = useState(sessionEnded);
  useFocusTrap(page);

  useEffect(() => {
    if (step.kind !== "form") return;
    const fields = [...(page.current?.querySelectorAll("input") ?? [])];
    fields.find((field) => !field.value)?.focus({ preventScroll: true });
  }, [step.kind]);

  // Another account's things are here: they are put away by a restart, and the rest follows it.
  const proceed = () => (ownerChange() ? onEnter() : setStep({ kind: "key" }));
  const settled = () => (currentAuthor() ? onEnter() : setStep({ kind: "form" }));

  const note = failed
    ? t("Something went wrong. Try again.")
    : ended
      ? t("Nothing on this Mac is syncing. Sign in again and it carries on.")
      : !known && onboarded
        ? t("Harbor now needs an account. Your profiles and settings on this Mac move into it.")
        : null;

  return createPortal(
    <div
      ref={page}
      role="dialog"
      aria-modal="true"
      aria-labelledby={headingId}
      data-sign-in-page={state}
      data-tauri-drag-region
      className="account-gate fixed inset-0 z-[235] flex flex-col items-center overflow-y-auto bg-canvas px-6 py-10 font-sans"
    >
      <div
        data-resting={resting ? "" : undefined}
        inert={resting || state === "leaving"}
        className="account-gate-body my-auto flex w-full max-w-[344px] flex-col items-center gap-8"
      >
        <div className="pointer-events-none flex flex-col items-center gap-4 text-center">
          <HarborMark className="h-14 w-14 text-ink" />
          <h1 className="font-display text-[34px] font-medium leading-tight tracking-tight text-ink">
            {ended ? t("You've been signed out.") : t("Welcome to Harbor")}
          </h1>
          {note && (
            <p role={failed ? "alert" : undefined} className="text-[14px] leading-5 text-ink-muted">
              {note}
            </p>
          )}
        </div>
        <GrowingPanel>
          <FieldLook.Provider value="panel">
            <SoftDiv key={step.kind} data-arrives="">
              {step.kind === "form" && (
                <AccountAuthForm
                  embedded
                  underMark
                  initialMode={known ? "signin" : "register"}
                  initialUsername={endedUsername() ?? ""}
                  headingId={headingId}
                  onSignIn={proceed}
                  onRecovery={(code) => setStep({ kind: "code", code })}
                  onBusyChange={(busy) => busy && setFailed(false)}
                />
              )}
              {step.kind === "code" && (
                <RecoveryCodePanel code={step.code} headingId={headingId} onDone={proceed} />
              )}
              {step.kind === "key" && <VaultKeyPanel headingId={headingId} onDone={settled} />}
            </SoftDiv>
          </FieldLook.Provider>
        </GrowingPanel>
        {step.kind === "form" && <LanguagePick />}
      </div>
    </div>,
    document.body,
  );
}

/**
 * The panel takes its contents' height over a moment (`.account-gate-panel`) instead of at once,
 * and the page, centred around it, glides along.
 */
function GrowingPanel({ children }: { children: ReactNode }) {
  const panel = useRef<HTMLDivElement>(null);
  const contents = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const [outer, inner] = [panel.current, contents.current];
    if (!outer || !inner) return;
    const fit = () => (outer.style.height = `${inner.offsetHeight}px`);
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(inner);
    return () => observer.disconnect();
  }, []);
  return (
    <div ref={panel} className={`${PANEL} account-gate-panel w-full shrink-0`}>
      <div ref={contents} className="p-1.5">
        {children}
      </div>
    </div>
  );
}

/** Setup asks for the language too, but only once there is an account to set up. */
function LanguagePick() {
  const t = useT();
  const { settings, update } = useSettings();
  return (
    <label className="relative flex h-8 items-center gap-1.5 rounded-lg px-2.5 text-[13px] font-medium text-ink-subtle transition-colors focus-within:text-ink hover:text-ink">
      {LANGUAGES.find((lang) => lang.code === settings.uiLanguage)?.nativeLabel}
      <ChevronDown size={14} />
      {/* As wide as its longest language, so it lies unseen over the one that is chosen. */}
      <select
        aria-label={t("Display language")}
        value={settings.uiLanguage}
        onChange={(e) => {
          const uiLanguage = e.target.value as UiLanguage;
          setUiLanguage(uiLanguage);
          update({ uiLanguage });
        }}
        className="absolute inset-0 h-full w-full cursor-pointer appearance-none opacity-0"
      >
        {LANGUAGES.map((lang) => (
          <option key={lang.code} value={lang.code}>
            {lang.nativeLabel}
          </option>
        ))}
      </select>
    </label>
  );
}
