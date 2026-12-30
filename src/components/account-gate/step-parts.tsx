import { Loader2 } from "lucide-react";
import {
  useEffect,
  useId,
  useRef,
  useState,
  type ButtonHTMLAttributes,
  type CSSProperties,
  type ReactNode,
} from "react";
import { HarborMark } from "@/components/icons/harbor-mark";
import { useT } from "@/lib/i18n";
import { typeInto } from "@/lib/keyboard-navigation";
import { navOwnsFocus } from "@/lib/keyboard-navigation/geometry";
import { ArrowRight, Eye, EyeOff } from "@/views/settings/icons";
import { StepPart } from "./step-stage";

// What the steps of the sign-in page are made of.

/** Harbor's mark as its icon has it: on a dark tile with a fine edge. */
export function StepMark() {
  return (
    <div className="gate-mark" aria-hidden>
      <span>
        <HarborMark />
      </span>
    </div>
  );
}

/** A step's question, large, and a line or two under it. */
export function StepHead({ id, title, text }: { id: string; title: string; text?: string | null }) {
  return (
    <>
      <StepPart order={0}>
        <h1
          id={id}
          tabIndex={-1}
          className="text-balance font-display text-[37px] font-bold leading-[44px] tracking-[-0.6px] text-ink rtl:tracking-normal"
        >
          {title}
        </h1>
      </StepPart>
      {text && (
        <StepPart order={1} className="mt-2.5">
          <StepText>{text}</StepText>
        </StepPart>
      )}
    </>
  );
}

export function StepText({ children }: { children: ReactNode }) {
  // The leading is between the lines, not around them: one line is 18 high.
  return (
    <p className="-my-0.5 max-w-[500px] text-[15px] leading-[22px] text-ink-muted">{children}</p>
  );
}

/** The one thing to type, with the arrow that carries on. Enter does the same. */
export function StepField({
  label,
  value,
  onChange,
  onGo,
  kind,
  username,
  lit,
  busy = false,
  wrong = false,
  describedBy,
}: {
  label: string;
  value: string;
  onChange: (value: string) => void;
  onGo: () => void;
  kind: "username" | "current-password" | "new-password" | "key";
  /** Whose password it is, for a password manager: the name was asked for before. */
  username?: string;
  /** What is typed will do. */
  lit: boolean;
  busy?: boolean;
  wrong?: boolean;
  describedBy: string;
}) {
  const t = useT();
  const field = useRef<HTMLInputElement>(null);
  const [shown, setShown] = useState(false);
  const secret = kind === "current-password" || kind === "new-password";
  const code = kind === "key" && value !== "";

  return (
    <form
      className="gate-field"
      onSubmit={(e) => {
        e.preventDefault();
        onGo();
      }}
      onPointerDown={(e) => {
        if (e.target === e.currentTarget) typeInto(field.current!);
      }}
    >
      {username !== undefined && (
        <input
          type="text"
          name="username"
          autoComplete="username"
          value={username}
          readOnly
          hidden
        />
      )}
      <input
        ref={field}
        type={secret && !shown ? "password" : "text"}
        name={secret ? "password" : kind}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        onKeyDown={(e) => {
          if (e.key !== "Enter" || e.nativeEvent.isComposing) return;
          // Held down, it is still the answer to the question before.
          if (e.repeat) e.preventDefault();
          // The arrow is off while nothing is typed, and a form with that is not sent by Enter.
          else if (!value && !navOwnsFocus(e.currentTarget)) onGo();
        }}
        placeholder={label}
        aria-label={label}
        aria-describedby={describedBy}
        aria-invalid={wrong || undefined}
        autoComplete={kind === "key" ? "off" : kind}
        autoCapitalize="off"
        spellCheck={false}
        dir={code ? "ltr" : undefined}
        className={code ? "font-mono text-[16px]" : "text-[17px]"}
      />
      {secret && (
        <button
          type="button"
          className="gate-eye"
          onClick={() => setShown((s) => !s)}
          title={shown ? t("Hide password") : t("Show password")}
          aria-label={shown ? t("Hide password") : t("Show password")}
        >
          {shown ? <EyeOff size={16} /> : <Eye size={16} />}
        </button>
      )}
      <button
        type="submit"
        className="gate-arrow"
        data-lit={lit || undefined}
        data-busy={busy || undefined}
        disabled={value === ""}
        title={t("Continue")}
        aria-label={busy ? t("Checking…") : t("Continue")}
      >
        <ArrowRight size={16} strokeWidth={2.7} className="rtl:-scale-x-100" />
        <Loader2 size={18} className="animate-spin" />
      </button>
    </form>
  );
}

/**
 * The rule for what is typed, and in its place what is wrong with it. One line is kept free, so that
 * nothing under it moves.
 */
export function StepWord({
  id,
  rule,
  trouble,
}: {
  id?: string;
  rule?: string | null;
  trouble?: string | null;
}) {
  const [last, setLast] = useState(trouble);
  if (trouble && trouble !== last) setLast(trouble);
  return (
    <div id={id} className="gate-word" data-wrong={trouble ? "" : undefined}>
      <p aria-hidden={!!trouble}>{rule}</p>
      {/* Kept while it fades; what is read out is said beside it. */}
      <div aria-hidden>
        <p>{trouble || last}</p>
      </div>
      <span role="alert" className="sr-only">
        {trouble}
      </span>
    </div>
  );
}

/** The quiet words under a field. */
export function StepLink({
  className = "",
  ...rest
}: { className?: string } & ButtonHTMLAttributes<HTMLButtonElement>) {
  return <button type="button" className={`gate-link ${className}`} {...rest} />;
}

/** The one thing to press on a step where nothing is typed. Enter presses it from anywhere on the page. */
export function StepButton({
  title,
  busy = false,
  disabled,
  onClick,
}: {
  title: string;
  busy?: boolean;
  disabled?: boolean;
  onClick: () => void;
}) {
  const t = useT();
  const button = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== "Enter" || e.repeat || e.altKey || e.ctrlKey || e.metaKey) return;
      const at = document.activeElement;
      if (!button.current || button.current.closest("[inert]")) return;
      if (at?.closest("button, a, input, select, textarea")) return;
      e.preventDefault();
      button.current.click();
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, []);
  return (
    <button
      ref={button}
      type="button"
      data-tv-initial-focus
      className="gate-button"
      data-busy={busy || undefined}
      disabled={disabled}
      onClick={() => !busy && onClick()}
      aria-label={busy ? t("Checking…") : undefined}
    >
      <span>{title}</span>
      <Loader2 size={18} className="animate-spin" />
    </button>
  );
}

/** How far along this is. All of them are there; the ones a form has no use for are not seen. */
export function StepDots({ count, at }: { count: number; at: number | null }) {
  const t = useT();
  const most = 5;
  return (
    <div
      role="img"
      aria-label={t("Step {n} of {total}", { n: (at ?? count - 1) + 1, total: count })}
      aria-hidden={at === null}
      data-off={at === null ? "" : undefined}
      className="gate-dots"
    >
      {Array.from({ length: most }, (_, i) => (
        <i
          key={i}
          data-on={i === (at ?? count - 1) ? "" : undefined}
          data-off={i >= count ? "" : undefined}
          style={{ "--from-middle": i - (count - 1) / 2 } as CSSProperties}
        />
      ))}
    </div>
  );
}

/** A code to read off. */
export function StepCode({ children }: { children: string }) {
  return (
    <p
      dir="ltr"
      data-selects
      className="pointer-events-auto select-all break-words text-center font-mono text-[22px] font-semibold leading-[30px] tracking-[1.4px] text-ink"
    >
      {children}
    </p>
  );
}

export const useStepIds = () => {
  const id = useId();
  return { title: `${id}title`, word: `${id}word` };
};
