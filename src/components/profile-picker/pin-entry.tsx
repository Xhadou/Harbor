import { ChevronLeft, Delete } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { usePinWait } from "@/hooks/use-pin-wait";
import { useT } from "@/lib/i18n";
import { guardPin, type PinLock } from "@/lib/pin-guard";
import { PANEL, PANEL_CORNER_BUTTON, PANEL_KEY, PANEL_RULE } from "@/components/panel-kit";

type Stage = "enter" | "confirm";

export function PinEntry({
  title,
  subtitle,
  mode,
  onComplete,
  onBack,
  verify,
  lock,
  framed = true,
}: {
  title: string;
  subtitle: string;
  mode: "set" | "verify";
  onComplete: (pin: string) => Promise<boolean | void> | boolean | void;
  onBack: () => void;
  verify?: (pin: string) => Promise<boolean | { ok: boolean; message?: string }>;
  /** Whose tries wrong PINs count against; left out where the account counts them itself. */
  lock?: PinLock;
  /** False inside a panel that already frames it (the profile editor). */
  framed?: boolean;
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
  const inputRef = useRef<HTMLInputElement>(null);

  const focus = () => {
    try {
      inputRef.current?.focus();
    } catch {}
  };

  useEffect(() => {
    const id = setTimeout(focus, 40);
    return () => clearTimeout(id);
  }, [stage]);

  const triggerShake = () => {
    setShake(true);
    setTimeout(() => setShake(false), 360);
  };

  // Robust global keydown listener so typing digits on physical keyboard or numpad
  // works reliably regardless of focus, without dropping or duplicating characters.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (still) return;
      if (/^[0-9]$/.test(e.key)) {
        e.preventDefault();
        e.stopPropagation();
        setError(null);
        setPin((p) => {
          if (p.length >= 4) return p;
          const next = p + e.key;
          if (inputRef.current) inputRef.current.value = next;
          return next;
        });
      } else if (e.key === "Backspace") {
        e.preventDefault();
        e.stopPropagation();
        setError(null);
        setPin((p) => {
          const next = p.slice(0, -1);
          if (inputRef.current) inputRef.current.value = next;
          return next;
        });
      }
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [still]);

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
          const errMessage =
            typeof result === "object" && result?.message ? result.message : t("Wrong PIN");
          setError(errMessage);
          if (inputRef.current) inputRef.current.value = "";
          setPin("");
          triggerShake();
          focus();
        }
        return;
      }
      if (stage === "enter") {
        setFirst(pin);
        if (inputRef.current) inputRef.current.value = "";
        setPin("");
        setStage("confirm");
        setError(null);
        return;
      }
      if (pin !== first) {
        setError(t("PINs didn't match. Start over."));
        setFirst("");
        if (inputRef.current) inputRef.current.value = "";
        setPin("");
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

  const tap = (digit: string) => {
    if (still) return;
    setError(null);
    setPin((p) => {
      if (p.length >= 4) return p;
      const next = p + digit;
      if (inputRef.current) inputRef.current.value = next;
      return next;
    });
    focus();
  };

  const backspace = () => {
    setError(null);
    setPin((p) => {
      const next = p.slice(0, -1);
      if (inputRef.current) inputRef.current.value = next;
      return next;
    });
    focus();
  };

  const displayTitle = mode === "set" && stage === "confirm" ? t("Confirm your PIN") : title;
  const displaySub =
    mode === "set" && stage === "confirm" ? t("Type the same 4-digit PIN again.") : subtitle;

  return (
    <div
      onClick={focus}
      className={`mx-auto flex w-full max-w-[320px] flex-col ${framed ? `p-1.5 ${PANEL}` : ""} animate-in fade-in slide-in-from-bottom-2 duration-200`}
    >
      <div className="flex items-start gap-2 px-1.5 pb-2.5 pt-1.5">
        <button
          type="button"
          onClick={onBack}
          className={`${PANEL_CORNER_BUTTON} mt-0.5`}
          aria-label={t("common.back")}
        >
          <ChevronLeft size={15} strokeWidth={2.2} className="dir-icon" />
        </button>
        <div className="min-w-0 flex-1 pt-0.5">
          <span className="block text-[10.5px] font-bold uppercase tracking-[0.16em] text-ink-subtle rtl:tracking-normal">
            {t("Profile PIN")}
          </span>
          <h1 className="mt-1 text-[14px] font-semibold leading-tight text-ink">{displayTitle}</h1>
          <p className="mt-1 text-[11.5px] leading-[16px] text-ink-subtle">{displaySub}</p>
        </div>
      </div>
      <div className={PANEL_RULE} />

      <div
        className={`flex flex-col items-center gap-4 py-3 ${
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
              className={`pointer-events-none h-3 w-3 rounded-full ring-1 transition-all ${
                pin.length > i ? "scale-110 bg-ink ring-ink" : "bg-transparent ring-edge"
              }`}
            />
          ))}
        </button>
        {(error || wait > 0) && (
          <p className="text-[12px] font-medium text-danger">
            {wait > 0 ? t("Too many tries. Try again in {seconds}s.", { seconds: wait }) : error}
          </p>
        )}
        <div dir="ltr" className="grid grid-cols-3 gap-2.5 pt-1">
          {["1", "2", "3", "4", "5", "6", "7", "8", "9"].map((d) => (
            <PinKey key={d} onClick={() => tap(d)} disabled={still}>
              {d}
            </PinKey>
          ))}
          <span className="h-11 w-11" />
          <PinKey onClick={() => tap("0")} disabled={still}>
            0
          </PinKey>
          <PinKey onClick={backspace} disabled={busy || pin.length === 0} aria-label={t("Delete")}>
            <Delete size={17} strokeWidth={1.8} />
          </PinKey>
        </div>
      </div>

      <div className={PANEL_RULE} />
      <p className="px-2.5 pb-1 pt-0.5 text-center text-[11px] text-ink-subtle">
        {t("Type on your keyboard or tap the digits above.")}
      </p>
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

function PinKey({
  onClick,
  disabled,
  children,
  ...rest
}: {
  onClick: () => void;
  disabled?: boolean;
  children: React.ReactNode;
  "aria-label"?: string;
}) {
  return (
    <button type="button" onClick={onClick} disabled={disabled} className={PANEL_KEY} {...rest}>
      {children}
    </button>
  );
}
