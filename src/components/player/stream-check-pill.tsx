import { SoftDiv } from "@/components/soft-swap";
import { Check, AlertCircle } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { useT } from "@/lib/i18n";
import { isHarborDesktop } from "@/lib/platform";
import { useActiveKid } from "@/lib/profiles";

/** How long the "does this look right" question stays when nobody answers it. */
export const STREAM_CHECK_MS = 5500;
/** The pill's leaving transition (index.css, .mac-stream-check). */
const LEAVE_MS = 220;

type Variant = "check" | "stalled" | "failed";

export function StreamCheckPill({
  variant,
  visible,
  onDismiss,
  onPickAnother,
  live,
}: {
  variant: Variant;
  visible: boolean;
  onDismiss: () => void;
  onPickAnother: () => void;
  live?: boolean;
}) {
  const t = useT();
  const kid = useActiveKid();
  if (isHarborDesktop()) {
    return (
      <MacStreamCheck
        variant={variant}
        visible={visible && !kid}
        onDismiss={onDismiss}
        onPickAnother={onPickAnother}
        live={live}
      />
    );
  }
  if (!visible || kid) return null;

  const copy = live
    ? variant === "check"
      ? {
          title: t("Is the channel playing right?"),
          sub: t("Wrong channel or source?"),
          icon: Check,
          accent: "rgba(255,255,255,0.85)",
        }
      : variant === "stalled"
        ? {
            title: t("Channel is taking a while"),
            sub: t("This source is slow. Try another."),
            icon: AlertCircle,
            accent: "#f59e0b",
          }
        : {
            title: t("Channel won't load"),
            sub: t("Try another source."),
            icon: AlertCircle,
            accent: "#ef4444",
          }
    : variant === "check"
      ? {
          title: t("Does this stream look right?"),
          sub: t("Wrong episode or quality?"),
          icon: Check,
          accent: "rgba(255,255,255,0.85)",
        }
      : variant === "stalled"
        ? {
            title: t("Stream is taking a while"),
            sub: t("Probably not cached. Pick another?"),
            icon: AlertCircle,
            accent: "#f59e0b",
          }
        : {
            title: t("Stream failed to load"),
            sub: t("Try a different source."),
            icon: AlertCircle,
            accent: "#ef4444",
          };

  const Icon = copy.icon;

  return (
    <SoftDiv
      className={`pointer-events-auto absolute left-1/2 z-40 flex -translate-x-1/2 items-center gap-3 rounded-2xl border border-white/12 bg-black/85 py-2.5 ps-3.5 pe-2.5 shadow-[0_18px_48px_-18px_rgba(0,0,0,0.85),inset_0_1px_0_rgba(255,255,255,0.06)] backdrop-blur-2xl animate-in fade-in slide-in-from-top-2 duration-300 top-7`}
      role="status"
    >
      <span
        className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full"
        style={{ background: variant === "check" ? "rgba(255,255,255,0.08)" : `${copy.accent}26` }}
      >
        <Icon size={14} strokeWidth={2.4} style={{ color: copy.accent }} />
      </span>
      <div className="flex min-w-0 flex-col leading-tight">
        <span className="text-[13px] font-semibold text-white">{copy.title}</span>
        <span className="text-[11px] text-white/55">{copy.sub}</span>
      </div>
      <div className="flex items-center gap-1.5 ps-1">
        <button
          onClick={onDismiss}
          className="flex h-7 items-center gap-1 rounded-full px-3 text-[11.5px] font-semibold text-white/75 transition-colors hover:bg-white/8 hover:text-white"
          aria-label={t("Dismiss")}
        >
          {variant === "check" ? t("Looks good") : t("Dismiss")}
        </button>
        <button
          onClick={onPickAnother}
          className="flex h-7 items-center gap-1.5 rounded-full bg-white/12 px-3 text-[11.5px] font-semibold text-white transition-colors hover:bg-white/22"
        >
          {live ? t("Other sources") : t("Pick another")}
        </button>
      </div>
    </SoftDiv>
  );
}

type Copy = { title: string; accent: string; icon: typeof Check };

function copyFor(t: (key: string) => string, variant: Variant, live?: boolean): Copy {
  if (variant === "check")
    return {
      title: live ? t("Is the channel playing right?") : t("Does this stream look right?"),
      accent: "#fff",
      icon: Check,
    };
  if (variant === "stalled")
    return {
      title: live ? t("Channel is taking a while") : t("Stream is taking a while"),
      accent: "#f5a524",
      icon: AlertCircle,
    };
  return {
    title: live ? t("Channel won't load") : t("Stream failed to load"),
    accent: "#ff5f57",
    icon: AlertCircle,
  };
}

/**
 * macOS: one line in a frosted pill, the family of the volume pop-up. It comes and
 * goes the same way, and the question closes itself after a while: a line drains to
 * say when, and it waits while the pointer is on it (someone reaching for Pick
 * another should not have it leave under the pointer).
 */
function MacStreamCheck({
  variant,
  visible,
  onDismiss,
  onPickAnother,
  live,
}: {
  variant: Variant;
  visible: boolean;
  onDismiss: () => void;
  onPickAnother: () => void;
  live?: boolean;
}) {
  const t = useT();
  // Kept through the leaving transition, then unmounted.
  const [shown, setShown] = useState<Variant | null>(visible ? variant : null);
  const [on, setOn] = useState(false);
  const [held, setHeld] = useState(false);
  const dismiss = useRef(onDismiss);
  dismiss.current = onDismiss;

  useEffect(() => {
    if (visible) {
      setShown(variant);
      const frame = requestAnimationFrame(() => setOn(true));
      return () => cancelAnimationFrame(frame);
    }
    setOn(false);
    const timer = window.setTimeout(() => setShown(null), LEAVE_MS);
    return () => window.clearTimeout(timer);
  }, [visible, variant]);

  const timed = shown === "check";
  useEffect(() => {
    if (!timed || !on || held) return;
    const timer = window.setTimeout(() => dismiss.current(), STREAM_CHECK_MS);
    return () => window.clearTimeout(timer);
  }, [timed, on, held]);

  if (!shown) return null;
  const copy = copyFor(t, shown, live);
  const Icon = copy.icon;
  return (
    <div
      role="status"
      className="mac-stream-check"
      data-visible={on ? "" : undefined}
      data-held={held ? "" : undefined}
      onPointerEnter={() => setHeld(true)}
      onPointerLeave={() => setHeld(false)}
      style={{ "--mac-stream-check-accent": copy.accent } as React.CSSProperties}
    >
      <Icon size={15} strokeWidth={2.4} className="mac-stream-check-icon" aria-hidden />
      <span className="mac-stream-check-title">{copy.title}</span>
      <button type="button" className="mac-stream-check-quiet" onClick={onDismiss}>
        {shown === "check" ? t("Looks good") : t("Dismiss")}
      </button>
      <button type="button" className="mac-stream-check-main" onClick={onPickAnother}>
        {live ? t("Other sources") : t("Pick another")}
      </button>
      {timed && (
        <span
          className="mac-stream-check-timer"
          aria-hidden
          style={{ animationDuration: `${STREAM_CHECK_MS}ms` }}
        />
      )}
    </div>
  );
}
