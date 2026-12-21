import { useEffect, useRef, useState, type ReactNode } from "react";
import { ForgotPinForm } from "@/components/forgot-pin-form";
import { PANEL_QUIET } from "@/components/panel-kit";
import { SoftSwap } from "@/components/soft-swap";
import { useForgotPin } from "@/hooks/use-forgot-pin";
import { usePinWait } from "@/hooks/use-pin-wait";
import { growInto } from "@/lib/glide-height";
import { useT } from "@/lib/i18n";
import { guardPin, type PinLock } from "@/lib/pin-guard";

type Stage = "enter" | "confirm";

/** On a page of its own, as Who's watching is, or inside a panel. */
type Size = "page" | "panel";

const HEADING: Record<Size, string> = {
  page: "text-[34px]",
  panel: "text-[23px]",
};
const CELL: Record<Size, string> = {
  page: "h-[68px] w-[58px] rounded-[14px]",
  panel: "h-[56px] w-[48px] rounded-[12px]",
};
const DOT: Record<Size, string> = { page: "h-3.5 w-3.5", panel: "h-3 w-3" };

/** On a page of its own the parts come up one after the other, under the picture. */
const rise = (size: Size, step: number) =>
  size === "page"
    ? {
        className: "picker-rise",
        style: { animationDelay: `${120 + step * 70}ms` },
      }
    : { className: "", style: undefined };

/**
 * The one place a PIN is typed: whose it is, what it asks and four cells that fill from the
 * keyboard. Asks for a PIN (`verify`) or takes a new one, twice (`set`).
 */
export function PinEntry({
  title,
  subtitle,
  mode,
  onComplete,
  onBack,
  verify,
  lock,
  onForgotten,
  face,
  size = "panel",
  escapes = false,
}: {
  title: string;
  subtitle: string;
  mode: "set" | "verify";
  onComplete: (pin: string) => Promise<boolean | void> | boolean | void;
  onBack: () => void;
  verify?: (pin: string) => Promise<boolean | { ok: boolean; message?: string }>;
  /** Whose tries wrong PINs count against; left out where the account counts them itself. */
  lock?: PinLock;
  /** Once a forgotten PIN is off; as after the right PIN when left out. */
  onForgotten?: () => void;
  /** Whose PIN it is, above the question. */
  face?: ReactNode;
  size?: Size;
  /** Escape goes back; left out where what holds the pad sees to it. */
  escapes?: boolean;
}) {
  const t = useT();
  const [stage, setStage] = useState<Stage>("enter");
  const [first, setFirst] = useState("");
  const [pin, setPin] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [shake, setShake] = useState(false);
  const [busy, setBusy] = useState(false);
  const wait = usePinWait(mode === "verify" ? lock : null);
  const still = busy || wait > 0;
  const forgot = useForgotPin(mode === "verify" ? lock : null);
  const [forgetting, setForgetting] = useState(false);
  const inputRef = useRef<HTMLInputElement>(null);
  // The password is shorter than the pad it takes the place of: the change in height is seen.
  const bodyRef = useRef<HTMLDivElement>(null);
  const swapTo = (next: boolean) => growInto(bodyRef.current, () => setForgetting(next));

  const focus = () => {
    try {
      inputRef.current?.focus();
    } catch {}
  };

  useEffect(() => {
    if (forgetting) return;
    const id = setTimeout(focus, 40);
    return () => clearTimeout(id);
  }, [stage, forgetting]);

  const triggerShake = () => {
    setShake(true);
    setTimeout(() => setShake(false), 360);
  };

  const type = (change: (pin: string) => string) => {
    setError(null);
    setPin((p) => {
      const next = change(p).slice(0, 4);
      if (inputRef.current) inputRef.current.value = next;
      return next;
    });
  };

  // Robust global keydown listener so typing digits on physical keyboard or numpad
  // works reliably regardless of focus, without dropping or duplicating characters.
  const back = useRef(onBack);
  back.current = onBack;
  useEffect(() => {
    const take = (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopImmediatePropagation();
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape" && (forgetting || escapes)) {
        take(e);
        if (forgetting) swapTo(false);
        else back.current();
        return;
      }
      // The password being typed has digits of its own.
      if (forgetting || still) return;
      if (/^[0-9]$/.test(e.key)) {
        take(e);
        type((p) => p + e.key);
      } else if (e.key === "Backspace") {
        take(e);
        type((p) => p.slice(0, -1));
      }
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [still, forgetting, escapes]);

  useEffect(() => {
    if (pin.length !== 4) return;
    let cancelled = false;
    (async () => {
      if (busy) return;
      if (mode === "verify") {
        if (!verify) return;
        setBusy(true);
        const result = lock
          ? await guardPin(lock, async () => (await verify(pin)) === true)
          : await verify(pin);
        if (cancelled) return;
        setBusy(false);
        const isOk = typeof result === "boolean" ? result : Boolean(result?.ok);
        if (isOk) {
          await onComplete(pin);
        } else {
          type(() => "");
          setError(typeof result === "object" && result?.message ? result.message : t("Wrong PIN"));
          triggerShake();
          focus();
        }
        return;
      }
      if (stage === "enter") {
        setFirst(pin);
        type(() => "");
        setStage("confirm");
        return;
      }
      if (pin !== first) {
        setFirst("");
        type(() => "");
        setError(t("PINs didn't match. Start over."));
        setStage("enter");
        triggerShake();
        focus();
        return;
      }
      setBusy(true);
      await onComplete(pin);
      if (cancelled) return;
      setBusy(false);
    })();
    return () => {
      cancelled = true;
    };
  }, [pin]);

  const resetting = forgetting && forgot;
  const confirming = mode === "set" && stage === "confirm";
  const heading = resetting ? t("Forgot PIN?") : confirming ? t("Confirm your PIN") : title;
  const text = resetting
    ? resetting.text
    : confirming
      ? t("Type the same 4-digit PIN again.")
      : subtitle;

  return (
    <div className="mx-auto flex w-full max-w-[400px] flex-col items-center gap-6">
      {face}
      <div ref={bodyRef} className="w-full">
        <SoftSwap
          swapKey={resetting ? "forgot" : "pin"}
          onClick={resetting ? undefined : focus}
          className="w-full"
        >
          <div className="flex w-full flex-col items-center">
            <div {...rise(size, 0)}>
              <SoftSwap
                swapKey={confirming ? "confirm" : "enter"}
                className="flex flex-col items-center gap-2 text-center"
              >
                <h1
                  className={`text-balance font-display font-medium leading-tight tracking-tight text-ink ${HEADING[size]}`}
                >
                  {heading}
                </h1>
                <p
                  className={`max-w-[380px] text-balance text-ink-muted ${size === "page" ? "text-[14px]" : "text-[13px]"}`}
                >
                  {text}
                </p>
              </SoftSwap>
            </div>

            {resetting ? (
              <ForgotPinForm
                forgot={resetting}
                onBack={() => swapTo(false)}
                onProved={() => {
                  resetting.takeOff();
                  if (onForgotten) onForgotten();
                  else void onComplete("");
                }}
              />
            ) : (
              <>
                <div {...rise(size, 1)}>
                  <div className={`mt-7 ${shake ? "animate-[pin-shake_0.34s_ease]" : ""}`}>
                    <button
                      type="button"
                      onClick={focus}
                      aria-label={t("Focus PIN entry")}
                      dir="ltr"
                      className={`relative flex cursor-text items-center gap-3 transition-opacity duration-200 ${still ? "opacity-60" : ""}`}
                    >
                      <input
                        ref={inputRef}
                        type="tel"
                        inputMode="numeric"
                        pattern="[0-9]*"
                        autoFocus
                        autoComplete="one-time-code"
                        maxLength={4}
                        value={pin}
                        readOnly={still}
                        onChange={(e) => {
                          if (still) return;
                          const digits = e.target.value.replace(/\D/g, "");
                          type(() => digits);
                        }}
                        className="absolute inset-0 cursor-text rounded-full bg-transparent text-transparent caret-transparent outline-none [-webkit-text-security:disc] selection:bg-transparent"
                        aria-label={t("PIN")}
                      />
                      {[0, 1, 2, 3].map((i) => (
                        <span
                          key={i}
                          className={`pointer-events-none grid place-items-center transition-[background-color,box-shadow] duration-200 ${CELL[size]} ${
                            error
                              ? "bg-danger/10 ring-1 ring-danger/60"
                              : pin.length === i && !still
                                ? "bg-ink/[0.1] ring-2 ring-ink/55"
                                : "bg-ink/[0.06] ring-1 ring-edge"
                          }`}
                        >
                          <span
                            className={`rounded-full bg-ink transition-transform duration-200 ease-[cubic-bezier(0.34,1.56,0.64,1)] motion-reduce:transition-none ${DOT[size]} ${
                              pin.length > i ? "scale-100" : "scale-0"
                            }`}
                          />
                        </span>
                      ))}
                    </button>
                  </div>
                </div>
                <p
                  role="status"
                  className="mt-3 min-h-5 text-center text-[13px] font-medium text-danger"
                >
                  {wait > 0
                    ? t("Too many tries. Try again in {seconds}s.", { seconds: wait })
                    : error}
                </p>
                <div
                  {...rise(size, 2)}
                  className={`mt-3 flex items-center justify-center gap-1 ${rise(size, 2).className}`}
                >
                  <button type="button" onClick={onBack} className={PANEL_QUIET}>
                    {t("common.back")}
                  </button>
                  {forgot && (
                    <button
                      type="button"
                      onClick={() => {
                        type(() => "");
                        swapTo(true);
                      }}
                      className={PANEL_QUIET}
                    >
                      {t("Forgot PIN?")}
                    </button>
                  )}
                </div>
              </>
            )}
          </div>
        </SoftSwap>
      </div>
      <style>{`
        @keyframes pin-shake {
          0%, 100% { transform: translateX(0); }
          20% { transform: translateX(-8px); }
          40% { transform: translateX(8px); }
          60% { transform: translateX(-5px); }
          80% { transform: translateX(5px); }
        }
      `}</style>
    </div>
  );
}
