import { useEffect, useId, useLayoutEffect, useRef, useState, type MouseEvent } from "react";
import { createPortal } from "react-dom";
import { useEscape, useFocusTrap } from "@/components/modal-shell";
import { deviceOwner, ownerChange } from "@/lib/account/device-owner";
import { accountErrorMessage, messageIsAbout } from "@/lib/account/error-messages";
import {
  back,
  canGoBack,
  dots,
  forgetTyped,
  nameOf,
  next,
  openGate,
  placeOf,
  refused,
  rename,
  showCode,
  startOver,
  turn,
  typed,
  type Gate,
  type GatePlace,
} from "@/lib/account/gate-desk";
import { loginIdentity, recoverIdentity, registerIdentity } from "@/lib/account/identity";
import { takeChangeFailed } from "@/lib/account/parked-data";
import { cleanRecoveryKey, groupRecoveryKey } from "@/lib/account/recovery-key";
import { LANGUAGES, setUiLanguage, useT, type UiLanguage } from "@/lib/i18n";
import { advanceFocus, typeInto } from "@/lib/keyboard-navigation";
import { useOnboarding } from "@/lib/onboarding";
import { useSettings } from "@/lib/settings";
import { currentAuthor, endedUsername, sessionEnded } from "@/lib/theme-auth";
import { useVaultKey, type VaultKeyStep } from "@/views/account/use-vault-key";
import { ArrowLeft, ChevronDown } from "@/views/settings/icons";
import { CheckingStep, CodeStep, KeyStep } from "./after-steps";
import { AskStep, type GateActions } from "./ask-step";
import { StepDots } from "./step-parts";
import { StepStage, type Step } from "./step-stage";
import "./account-gate.css";

type PageStep = Step &
  (
    | { kind: "ask"; place: GatePlace }
    | { kind: "checking" }
    | { kind: "code"; code: string }
    | { kind: "key"; at: VaultKeyStep }
  );

function stepOf(gate: Gate, key: VaultKeyStep): PageStep {
  if (key !== "checking") {
    return { kind: "key", id: `key/${key}`, depth: key === "ask" ? 22 : 23, at: key };
  }
  if (gate.step === "checking") return { kind: "checking", id: "checking", depth: 20 };
  if (gate.step === "code") return { kind: "code", id: "code", depth: 21, code: gate.code };
  const place = placeOf(gate);
  return { kind: "ask", id: `${place.form}/${place.ask}`, depth: gate.trail.length, place };
}

/**
 * The page Harbor shows when nobody is signed in: sign in, make an account or reset a forgotten
 * password, one question at a time (lib/account/gate-desk.ts). The dots and the language stay where
 * they are. `onEnter` is called once the account's profiles are here, or cannot be
 * waited for any longer.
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
  const [failed] = useState(takeChangeFailed);
  const [gate, setGate] = useState(() =>
    openGate({
      known: deviceOwner() !== "" || sessionEnded(),
      ended: sessionEnded() ? (endedUsername() ?? "") : null,
      onboarded,
      failed,
      settling,
    }),
  );
  // An answer comes back to what the page is at by then.
  const now = useRef(gate);
  const put = (to: Gate) => {
    now.current = to;
    setGate(to);
  };

  // There is an account: whether it has its key here is still to be seen.
  const [arrived, setArrived] = useState(settling);
  const keys = useVaultKey(() => {
    if (currentAuthor()) return onEnter();
    setArrived(false);
    keys.reset();
    put(startOver(now.current));
  }, arrived);
  const atKey = keys.step !== "checking";
  useEffect(() => {
    if (atKey) put(forgetTyped(now.current));
  }, [atKey]);

  // Another account's things are here: they are put away by a restart, and the rest follows it.
  const proceed = () => {
    put({ ...now.current, busy: true });
    if (ownerChange()) onEnter();
    else setArrived(true);
  };

  const send = async (g: Gate) => {
    try {
      if (g.form === "signIn") {
        await loginIdentity(nameOf(g), g.password);
        return proceed();
      }
      const { recoveryCode } =
        g.form === "create"
          ? await registerIdentity(nameOf(g), g.password)
          : await recoverIdentity(nameOf(g), cleanRecoveryKey(g.key), g.password);
      put(showCode(now.current, recoveryCode));
    } catch (e) {
      const why = accountErrorMessage(e);
      put(refused(now.current, why, messageIsAbout(why)));
    }
  };

  const act: GateActions = {
    type: (what) => put(typed(now.current, what)),
    next: () => {
      const to = next(now.current);
      const sends = to.busy && !now.current.busy;
      put(to);
      if (sends) void send(to);
    },
    rename: () => put(rename(now.current)),
    turn: (form) => put(turn(now.current, form)),
    pasteKey: () =>
      void navigator.clipboard
        .readText()
        .then((text) => {
          if (text) put(typed(now.current, { key: groupRecoveryKey(text) }));
          const field = page.current?.querySelector<HTMLElement>("[data-step] input");
          if (field) typeInto(field);
        })
        .catch(() => {}),
  };

  const step = stepOf(gate, keys.step);
  const goesBack =
    state !== "leaving" &&
    !resting &&
    (step.kind === "key" ? step.at !== "ask" && !keys.busy : canGoBack(gate));
  // Beside a link that leads to the same place there is no arrow; Escape still goes back.
  const arrow = goesBack && step.kind === "ask" && step.place.ask !== "name";
  const goBack = () => (step.kind === "key" ? keys.back() : put(back(now.current)));

  // Into the step's field; where nothing is typed, onto its title, and Enter presses its button.
  const takeKeyboard = () => {
    const at = page.current?.querySelector("[data-step]");
    const field = at?.querySelector<HTMLElement>("input:not([hidden])");
    if (field) return typeInto(field);
    const ring = page.current?.querySelector("[data-tv-focused]");
    const target = at?.querySelector<HTMLElement>(ring ? "button:enabled" : "h1");
    if (target) advanceFocus(target);
  };
  useLayoutEffect(takeKeyboard, [step.id]);

  useFocusTrap(page);
  useEscape(
    () => {
      if (goesBack) goBack();
      // Escape has taken the keyboard out of a field that was being typed in, with nowhere to go.
      else if (document.activeElement instanceof HTMLInputElement) typeInto(document.activeElement);
    },
    state !== "leaving",
    page,
  );

  // The pointer leaves the keyboard where it is, as on a Mac: after a press on a button or on the
  // page, which moves the window, what is typed still goes into the field.
  const keepTyping = () => {
    const at = document.activeElement;
    if (at instanceof HTMLInputElement && page.current?.contains(at)) typeInto(at);
  };
  const holdKeyboard = (e: MouseEvent) => {
    if (!(e.target as Element).closest("input, select, [data-selects]")) e.preventDefault();
  };

  return createPortal(
    <div
      ref={page}
      onPointerDown={keepTyping}
      onMouseDown={holdKeyboard}
      role="dialog"
      aria-modal="true"
      aria-labelledby={headingId}
      data-sign-in-page={state}
      data-harbor-modal
      data-tauri-drag-region
      className="account-gate fixed inset-0 z-[235] overflow-y-auto bg-canvas font-sans"
    >
      <div
        data-resting={resting ? "" : undefined}
        inert={resting || state === "leaving"}
        className="account-gate-body"
      >
        <StepStage step={step}>
          {(s, here) => {
            const id = here ? headingId : `${headingId}${s.id}`;
            switch (s.kind) {
              case "ask":
                return <AskStep gate={gate} place={s.place} headingId={id} act={act} />;
              case "checking":
                return <CheckingStep headingId={id} />;
              case "code":
                return <CodeStep code={s.code} busy={gate.busy} headingId={id} onDone={proceed} />;
              case "key":
                return <KeyStep keys={keys} at={s.at} headingId={id} onLater={onEnter} />;
            }
          }}
        </StepStage>
        {/* After the step, so that Tab comes to it there. */}
        <button
          type="button"
          className="gate-back"
          disabled={!arrow}
          onClick={goBack}
          title={t("Back")}
          aria-label={t("Back")}
        >
          <ArrowLeft size={16} strokeWidth={2.2} className="rtl:-scale-x-100" />
        </button>
        <div className="gate-foot">
          <StepDots {...(step.kind === "key" ? { ...dots(gate), at: null } : dots(gate))} />
          <LanguagePick />
        </div>
      </div>
    </div>,
    document.body,
  );
}

/** Setup asks for the language too, but only once there is an account to set up. */
function LanguagePick() {
  const t = useT();
  const { settings, update } = useSettings();
  return (
    <label className="gate-language">
      {LANGUAGES.find((lang) => lang.code === settings.uiLanguage)?.nativeLabel}
      <ChevronDown size={10} strokeWidth={2.4} />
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
