import { Delete, Lock, X } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { usePinWait } from "@/hooks/use-pin-wait";
import { useT } from "@/lib/i18n";
import { isVisible } from "@/lib/keyboard-navigation/geometry";
import { guardPin, type PinLock } from "@/lib/pin-guard";
import { PANEL, PANEL_CORNER_BUTTON, PANEL_KEY, PANEL_RULE } from "@/components/panel-kit";

const LEAVE_MS = 180;

type Mode =
  | { kind: "unlock"; onUnlock: () => void; onCancel: () => void }
  | { kind: "set"; onSet: (pin: string) => Promise<void>; onCancel: () => void };

export function ParentalPinModal({
  mode,
  verify,
  lock,
  kids = false,
}: {
  mode: Mode;
  verify?: (pin: string) => Promise<boolean>;
  /** Whose tries wrong PINs count against. */
  lock?: PinLock;
  kids?: boolean;
}) {
  const t = useT();
  const [stage, setStage] = useState<"enter" | "confirm">("enter");
  const [first, setFirst] = useState("");
  const [pin, setPin] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [shake, setShake] = useState(false);
  const [busy, setBusy] = useState(false);
  const wait = usePinWait(mode.kind === "unlock" ? lock : null);
  const still = busy || wait > 0;
  const inputRef = useRef<HTMLInputElement>(null);
  // It goes the way it came (data-account-panel), then tells its owner.
  const [leaving, setLeaving] = useState(false);
  const leavingRef = useRef(false);
  const leave = (then: () => void) => {
    if (leavingRef.current) return;
    leavingRef.current = true;
    setLeaving(true);
    const reduce = !!window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    window.setTimeout(then, reduce ? 0 : LEAVE_MS);
  };

  const focus = () => inputRef.current?.focus();

  useEffect(() => {
    const t = setTimeout(focus, 30);
    return () => clearTimeout(t);
  }, [stage]);

  const triggerShake = () => {
    setShake(true);
    setTimeout(() => setShake(false), 360);
  };

  useEffect(() => {
    if (pin.length !== 4) return;
    let cancelled = false;
    (async () => {
      if (busy) return;
      if (mode.kind === "unlock") {
        setBusy(true);
        const ok = lock ? await guardPin(lock, () => verify!(pin)) : await verify!(pin);
        if (cancelled) return;
        setBusy(false);
        if (ok) {
          leave(mode.onUnlock);
        } else {
          setError(t("Wrong PIN"));
          setPin("");
          triggerShake();
          focus();
        }
        return;
      }
      if (stage === "enter") {
        setFirst(pin);
        setPin("");
        setStage("confirm");
        setError(null);
        return;
      }
      if (pin !== first) {
        setError(t("PINs didn't match. Start over."));
        setFirst("");
        setPin("");
        setStage("enter");
        triggerShake();
        focus();
        return;
      }
      setBusy(true);
      await mode.onSet(pin);
      if (cancelled) return;
      setBusy(false);
    })();
    return () => {
      cancelled = true;
    };
  }, [pin]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        e.preventDefault();
        leave(mode.onCancel);
      }
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [mode]);

  const headerLabel =
    mode.kind === "unlock"
      ? kids
        ? t("Grown-ups only")
        : t("Enter your PIN")
      : stage === "enter"
        ? t("Set a 4-digit PIN")
        : t("Confirm your PIN");
  const headerSub =
    mode.kind === "unlock"
      ? kids
        ? t("Ask a grown-up to enter the parent PIN.")
        : t("Parental controls are on. Enter your PIN to access settings.")
      : stage === "enter"
        ? t("You'll need this to access settings while controls are on.")
        : t("Type the same PIN one more time.");

  const tap = (digit: string) => {
    if (still) return;
    setError(null);
    setPin((p) => (p.length >= 4 ? p : p + digit));
    focus();
  };
  const backspace = () => {
    setError(null);
    setPin((p) => p.slice(0, -1));
    focus();
  };

  return createPortal(
    <div
      className={`pointer-events-auto fixed inset-0 z-[280] flex items-center justify-center bg-black/50 backdrop-blur-sm ${
        leaving ? "animate-scrim-out" : "animate-scrim-in"
      }`}
      onClick={(e) => {
        if (e.target === e.currentTarget) leave(mode.onCancel);
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={headerLabel}
        onKeyDown={(e) => {
          if (e.defaultPrevented || e.key !== "Tab") return;
          const controls = Array.from(
            e.currentTarget.querySelectorAll<HTMLElement>(
              'button:not([disabled]), input:not([disabled]), [tabindex="0"]',
            ),
          ).filter(isVisible);
          const first = controls[0];
          const last = controls[controls.length - 1];
          if (!first) {
            e.preventDefault();
            return;
          }
          if (e.shiftKey && e.target === first) {
            e.preventDefault();
            last.focus();
          } else if (!e.shiftKey && e.target === last) {
            e.preventDefault();
            first.focus();
          }
        }}
        data-account-panel={leaving ? "closing" : "open"}
        className={
          kids
            ? "relative flex w-full max-w-[420px] flex-col gap-7 overflow-hidden rounded-3xl px-9 py-9 text-white shadow-[0_30px_80px_-25px_rgba(0,0,0,0.85)]"
            : `relative flex w-full max-w-[320px] flex-col p-1.5 ${PANEL}`
        }
      >
        {kids && (
          <>
            <div className="pointer-events-none absolute inset-0 bg-gradient-to-b from-[#3aa6c4] via-[#1c789f] to-[#0c4a6e]" />
            <img
              src="/kids/doodles/lilbluewhale.png"
              alt=""
              draggable={false}
              className="pointer-events-none absolute -bottom-3 -right-3 h-24 w-auto opacity-90"
              style={{ transform: "scaleX(-1)" }}
            />
            <img
              src="/kids/doodles/lilpurpocto.png"
              alt=""
              draggable={false}
              className="pointer-events-none absolute -bottom-2 left-3 h-16 w-auto opacity-80"
            />
            <img
              src="/kids/doodles/lilorangestar2.png"
              alt=""
              draggable={false}
              className="pointer-events-none absolute right-6 top-5 h-8 w-auto opacity-90"
            />
          </>
        )}
        {kids ? (
          <div className="relative flex items-start justify-between gap-4">
            <div className="flex flex-col gap-0.5">
              <h2
                className={`text-[19px] font-medium tracking-tight ${kids ? "font-display text-[22px] font-bold text-white" : "text-ink"}`}
              >
                {headerLabel}
              </h2>
              <p
                className={`text-[12.5px] leading-relaxed ${kids ? "text-white/85" : "text-ink-muted"}`}
              >
                {headerSub}
              </p>
            </div>
            <button
              onClick={() => leave(mode.onCancel)}
              className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-full transition-colors ${
                kids
                  ? "bg-white/15 text-white/85 hover:bg-white/25 hover:text-white"
                  : "bg-canvas/40 text-ink-subtle hover:bg-canvas/60 hover:text-ink"
              }`}
              aria-label={t("Cancel")}
            >
              <X size={16} />
            </button>
          </div>
        ) : (
          <>
            <div className="flex items-start gap-3 px-2.5 pb-2.5 pt-2">
              <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-ink/[0.07] text-ink">
                <Lock size={15} strokeWidth={2.2} />
              </span>
              <div className="min-w-0 flex-1">
                <h2 className="text-[14px] font-semibold leading-tight text-ink">{headerLabel}</h2>
                <p className="mt-1 text-[11.5px] leading-[16px] text-ink-subtle">{headerSub}</p>
              </div>
              <button
                onClick={() => leave(mode.onCancel)}
                className={PANEL_CORNER_BUTTON}
                aria-label={t("Cancel")}
              >
                <X size={15} />
              </button>
            </div>
            <div className={PANEL_RULE} />
          </>
        )}

        <div
          className={`relative flex flex-col items-center ${kids ? "gap-5" : "gap-4 py-3"} ${
            shake ? "animate-[pin-shake_0.34s_ease]" : ""
          }`}
        >
          <button
            type="button"
            onClick={focus}
            aria-label={t("Focus PIN entry")}
            dir="ltr"
            className="relative flex cursor-text items-center gap-3 rounded-full px-3 py-2"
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
                const v = e.target.value.replace(/\D/g, "").slice(0, 4);
                setError(null);
                setPin(v);
              }}
              className="absolute inset-0 cursor-text rounded-full bg-transparent text-transparent caret-transparent outline-none [-webkit-text-security:disc] selection:bg-transparent"
              aria-label={t("PIN")}
            />
            {[0, 1, 2, 3].map((i) => (
              <span
                key={i}
                className={`pointer-events-none rounded-full ring-1 transition-all ${kids ? "h-4 w-4" : "h-3 w-3"} ${
                  pin.length > i
                    ? kids
                      ? "scale-110 bg-white ring-white"
                      : "scale-110 bg-ink ring-ink"
                    : kids
                      ? "bg-transparent ring-white/50"
                      : "bg-transparent ring-edge"
                }`}
              />
            ))}
          </button>
          {(error || wait > 0) && (
            <p className={`text-[12px] font-medium ${kids ? "text-amber-200" : "text-danger"}`}>
              {wait > 0 ? t("Too many tries. Try again in {seconds}s.", { seconds: wait }) : error}
            </p>
          )}
          <div dir="ltr" className="grid grid-cols-3 gap-2.5 pt-1">
            {["1", "2", "3", "4", "5", "6", "7", "8", "9"].map((d) => (
              <PinKey key={d} onClick={() => tap(d)} disabled={still} kids={kids}>
                {d}
              </PinKey>
            ))}
            <span className={kids ? "h-12 w-12" : "h-11 w-11"} />
            <PinKey onClick={() => tap("0")} disabled={still} kids={kids}>
              0
            </PinKey>
            <PinKey
              onClick={backspace}
              disabled={busy || pin.length === 0}
              kids={kids}
              aria-label={t("Delete")}
            >
              <Delete size={18} strokeWidth={1.8} />
            </PinKey>
          </div>
        </div>

        {!kids && <div className={PANEL_RULE} />}
        <p
          className={
            kids
              ? "relative text-center text-[11.5px] text-white/70"
              : "px-2.5 pb-1 pt-0.5 text-center text-[11px] text-ink-subtle"
          }
        >
          {t("Type on your keyboard or tap the digits above.")}
        </p>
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
    </div>,
    document.body,
  );
}

function PinKey({
  onClick,
  disabled,
  kids,
  children,
  ...rest
}: {
  onClick: () => void;
  disabled?: boolean;
  kids?: boolean;
  children: React.ReactNode;
  "aria-label"?: string;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      disabled={disabled}
      className={
        kids
          ? "flex h-12 w-12 items-center justify-center rounded-full bg-white/15 text-[20px] font-semibold tabular-nums text-white ring-1 ring-white/30 transition-all hover:bg-white/25 active:scale-95 disabled:cursor-not-allowed disabled:opacity-40"
          : PANEL_KEY
      }
      {...rest}
    >
      {children}
    </button>
  );
}
