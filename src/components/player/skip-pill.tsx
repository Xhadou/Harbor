import { FastForward, Undo2, X } from "lucide-react";
import { Play } from "@/components/icons/play-filled";
import { AdSkipIcon } from "@/components/icons/adskip-icon";
import { useEffect, useState } from "react";
import type { SkipSegment } from "@/lib/skip-intro";
import type { SpoilerMask } from "@/lib/spoilers";
import type { PlayEpisode } from "@/lib/view";
import { parseKitsuId } from "@/lib/providers/kitsu";
import { splitFranchiseDisplaySeason } from "@/lib/streams/anime-identity-core";
import { useT } from "@/lib/i18n";
import { ThreeLiquidGlassSurface } from "@/components/ThreeLiquidGlassSurface";

export function SkipPill({
  engine,
  segment,
  hasNextEp,
  nextEp,
  nextEpMask,
  secondsLeft,
  countdownSec,
  visible,
  hideCountdownSec = 0,
  onSkip,
  onNextEpisode,
  onCancelAutoNext,
  onDismiss,
}: {
  engine: "html5" | "mpv";
  segment: SkipSegment | null;
  hasNextEp: boolean;
  nextEp: PlayEpisode | null;
  nextEpMask?: SpoilerMask;
  /** The Up Next card's seconds to the next episode; null when it doesn't count. */
  secondsLeft: number | null;
  countdownSec: number | null;
  visible: boolean;
  hideCountdownSec?: number;
  onSkip: () => void;
  onNextEpisode: () => void;
  onCancelAutoNext?: () => void;
  onDismiss?: () => void;
}) {
  const t = useT();
  const [mounted, setMounted] = useState<SkipSegment | null>(segment);
  const [show, setShow] = useState(false);
  const [hovered, setHovered] = useState(false);
  const hasCountdown = hideCountdownSec > 0;
  const hasNextEpisodeTarget = hasNextEp && !!nextEp;
  const [timeLeft, setTimeLeft] = useState(hasCountdown ? hideCountdownSec : 0);
  const isMountedOutroNext = mounted?.kind === "outro" && hasNextEpisodeTarget;
  const shouldCountdown = hasCountdown && !isMountedOutroNext;

  useEffect(() => {
    if (segment) {
      setMounted(segment);
      const isNextEpisodePrompt = segment.kind === "outro" && hasNextEpisodeTarget;
      setTimeLeft(hasCountdown && !isNextEpisodePrompt ? hideCountdownSec : 0);
      const id = window.requestAnimationFrame(() => setShow(true));
      return () => window.cancelAnimationFrame(id);
    }
    setShow(false);
    const timer = window.setTimeout(() => setMounted(null), 240);
    return () => window.clearTimeout(timer);
  }, [
    segment?.kind,
    segment?.startSec,
    segment?.endSec,
    hasCountdown,
    hideCountdownSec,
    hasNextEpisodeTarget,
  ]);

  useEffect(() => {
    if (!shouldCountdown || timeLeft <= 0 || hovered || !mounted) return;
    const intervalMs = 50;
    const timer = window.setInterval(() => {
      setTimeLeft((previous) => {
        const next = previous - intervalMs / 1000;
        if (next <= 0) {
          window.clearInterval(timer);
          onDismiss?.();
          return 0;
        }
        return next;
      });
    }, intervalMs);
    return () => window.clearInterval(timer);
  }, [hovered, mounted, onDismiss, shouldCountdown, timeLeft]);

  if (!mounted) return null;

  if (mounted.kind === "outro" && hasNextEp && nextEp) {
    return (
      <UpNextCard
        ep={nextEp}
        mask={nextEpMask}
        secondsLeft={secondsLeft}
        countdownSec={countdownSec}
        visible={visible && show}
        onPlay={onNextEpisode}
        onCancel={onCancelAutoNext}
      />
    );
  }

  const isAd = mounted.kind === "ad";
  const label = isAd
    ? t("Skip injected ad?")
    : mounted.kind === "intro"
      ? t("Skip Intro")
      : mounted.kind === "recap"
        ? t("Skip Recap")
        : t("Skip Credits");
  const isMpv = engine === "mpv";
  const countdownProgress = shouldCountdown
    ? Math.max(0, Math.min(1, 1 - timeLeft / hideCountdownSec))
    : 0;

  return (
    <div
      onMouseEnter={() => setHovered(true)}
      onMouseLeave={() => setHovered(false)}
      className={`pointer-events-none absolute end-7 z-30 flex items-center gap-2 transition-all duration-200 ease-out ${
        visible && show
          ? "bottom-44 opacity-100 translate-y-0"
          : "bottom-40 opacity-0 translate-y-2"
      }`}
    >
      <div className="relative inline-flex h-[42px] w-fit shrink-0 items-center justify-center">
        <ThreeLiquidGlassSurface
          radius="9999px"
          shaderRadius={0.48}
          intensity={0.3}
          refractionStrength={0.08}
          interactive={false}
          alwaysActive
          experimentalStyle={{
            background: isMpv ? "rgba(8,12,18,0.35)" : "transparent",
            backdropFilter: "blur(18px) saturate(1.25)",
            WebkitBackdropFilter: "blur(18px) saturate(1.25)",
          }}
          style={{
            boxShadow: "inset 0 1px 0 rgba(255,255,255,0.10), inset 0 -1px 0 rgba(0,0,0,0.05)",
          }}
          className="pointer-events-auto relative inline-flex h-full w-fit shrink-0 overflow-hidden"
          surfaceClassName={`border ${isAd ? "border-rose-400/50" : "border-white/[0.08]"}`}
          contentClassName="flex h-full w-full"
        >
          <button
            type="button"
            onClick={onSkip}
            className="inline-flex h-full w-full items-center gap-2 rounded-full bg-transparent px-5 pb-[2px] text-[14px] font-semibold text-white transition-transform active:scale-[0.97]"
          >
            {isAd ? (
              <AdSkipIcon className="h-[18px] w-[18px]" />
            ) : (
              <FastForward size={18} strokeWidth={2.2} />
            )}
            {label}
          </button>
        </ThreeLiquidGlassSurface>
        {shouldCountdown && (
          <div
            dir="ltr"
            className="pointer-events-none absolute inset-x-4 bottom-[3px] z-30 h-[2.5px] overflow-hidden rounded-full bg-white/20"
          >
            <div
              className="h-full rounded-full bg-white shadow-[0_0_8px_rgba(255,255,255,0.95)]"
              style={{
                width: `${countdownProgress * 100}%`,
                transition: hovered ? "none" : "width 50ms linear",
              }}
            />
          </div>
        )}
      </div>
      {onDismiss && (
        <ThreeLiquidGlassSurface
          radius="9999px"
          shaderRadius={0.48}
          intensity={0.3}
          refractionStrength={0.08}
          interactive={false}
          alwaysActive
          experimentalStyle={{
            background: isMpv ? "rgba(8,12,18,0.35)" : "transparent",
            backdropFilter: "blur(18px) saturate(1.25)",
            WebkitBackdropFilter: "blur(18px) saturate(1.25)",
          }}
          style={{
            boxShadow: "inset 0 1px 0 rgba(255,255,255,0.10), inset 0 -1px 0 rgba(0,0,0,0.05)",
          }}
          className="pointer-events-auto h-9 w-9 shrink-0"
          surfaceClassName="border border-white/[0.08]"
          contentClassName="flex h-full w-full"
        >
          <button
            type="button"
            onClick={onDismiss}
            aria-label={t("Hide this Skip button")}
            title={t("Hide this Skip button")}
            className="flex h-full w-full items-center justify-center rounded-full bg-transparent text-white/70 transition-[color,transform] hover:text-white active:scale-[0.97]"
          >
            <X size={16} strokeWidth={2.4} />
          </button>
        </ThreeLiquidGlassSurface>
      )}
    </div>
  );
}

/** Takes the Skip button's place for a few seconds after a skip, and gives it back. */
export function UndoSkipPill({
  engine,
  visible,
  onUndo,
}: {
  engine: "html5" | "mpv";
  visible: boolean;
  onUndo?: () => void;
}) {
  const t = useT();
  const { mounted, show } = usePillPresence(!!onUndo, 240);
  if (!mounted) return null;
  return (
    <div
      className={`pointer-events-none absolute end-7 z-30 transition-all duration-200 ease-out ${
        visible && show
          ? "bottom-44 opacity-100 translate-y-0"
          : "bottom-40 opacity-0 translate-y-2"
      }`}
    >
      <ThreeLiquidGlassSurface
        radius="9999px"
        shaderRadius={0.48}
        intensity={0.3}
        refractionStrength={0.08}
        interactive={false}
        alwaysActive
        experimentalStyle={{
          background: engine === "mpv" ? "rgba(8,12,18,0.35)" : "transparent",
          backdropFilter: "blur(18px) saturate(1.25)",
          WebkitBackdropFilter: "blur(18px) saturate(1.25)",
        }}
        style={{
          boxShadow: "inset 0 1px 0 rgba(255,255,255,0.10), inset 0 -1px 0 rgba(0,0,0,0.05)",
        }}
        className={`relative inline-flex h-[42px] w-fit overflow-hidden ${visible && show ? "pointer-events-auto" : ""}`}
        surfaceClassName="border border-white/[0.08]"
        contentClassName="flex h-full w-full"
      >
        <button
          type="button"
          onClick={onUndo}
          className="inline-flex h-full w-full items-center gap-2 rounded-full bg-transparent px-5 pb-[2px] text-[14px] font-semibold text-white transition-transform active:scale-[0.97]"
        >
          <Undo2 size={18} strokeWidth={2.2} />
          {t("Undo skip")}
        </button>
      </ThreeLiquidGlassSurface>
    </div>
  );
}

/** Mounted from the first ask until the exit has played. */
export function usePillPresence(wanted: boolean, exitMs: number) {
  const [mounted, setMounted] = useState(wanted);
  const [show, setShow] = useState(false);
  useEffect(() => {
    if (wanted) {
      setMounted(true);
      const id = window.requestAnimationFrame(() => setShow(true));
      return () => window.cancelAnimationFrame(id);
    }
    setShow(false);
    const timer = window.setTimeout(() => setMounted(false), exitMs);
    return () => window.clearTimeout(timer);
  }, [wanted, exitMs]);
  return { mounted, show };
}

function UpNextCard({
  ep,
  mask,
  secondsLeft,
  countdownSec,
  visible,
  onPlay,
  onCancel,
}: {
  ep: PlayEpisode;
  mask?: SpoilerMask;
  secondsLeft: number | null;
  countdownSec: number | null;
  visible: boolean;
  onPlay: () => void;
  onCancel?: () => void;
}) {
  const t = useT();
  const counting = secondsLeft != null && countdownSec != null && countdownSec > 0;
  const seconds = counting ? Math.max(0, Math.ceil(secondsLeft)) : 0;
  const progress = counting ? Math.min(1, Math.max(0, 1 - secondsLeft / countdownSec)) : 0;
  const partSeason = splitFranchiseDisplaySeason(parseKitsuId(ep.kitsuStreamId ?? ""));
  const epLabel =
    typeof ep.season === "number" && typeof ep.episode === "number"
      ? partSeason != null
        ? `S${partSeason} · E${ep.episode}`
        : `S${ep.imdbSeason ?? ep.season} · E${ep.imdbEpisode ?? ep.episode}`
      : t("Up Next");
  const title = mask?.title ? epLabel : ep.name?.trim() || epLabel;
  const hideStill = mask?.thumb === true;

  return (
    <div
      className={`pointer-events-none absolute end-7 z-30 transition-all duration-200 ease-out ${
        visible ? "bottom-44 opacity-100 translate-y-0" : "bottom-40 opacity-0 translate-y-2"
      }`}
    >
      <div className="pointer-events-auto relative flex w-[360px] overflow-hidden rounded-2xl border border-white/15 bg-black/80 shadow-[0_24px_60px_-15px_rgba(0,0,0,0.9)] backdrop-blur-md">
        <div className="relative aspect-[16/10] w-[148px] shrink-0 overflow-hidden bg-white/5">
          {ep.still && !hideStill ? (
            <img
              src={ep.still}
              alt=""
              draggable={false}
              loading="lazy"
              className="h-full w-full object-cover"
            />
          ) : (
            <div className="grid h-full place-items-center text-[11px] uppercase tracking-[0.18em] text-white/45">
              {epLabel}
            </div>
          )}
          <div className="absolute inset-0 bg-gradient-to-r from-transparent via-transparent to-black/60" />
        </div>
        <div className="flex flex-1 flex-col gap-1.5 px-4 py-3">
          <div className="flex items-start justify-between gap-2">
            <div className="min-w-0">
              <div className="text-[10.5px] font-semibold uppercase tracking-[0.16em] text-white/55">
                {counting ? t("Up next in {s}s", { s: seconds }) : t("Up Next")}
              </div>
              <div className="mt-0.5 truncate text-[13.5px] font-semibold text-white">{title}</div>
              {title !== epLabel && (
                <div className="truncate text-[11.5px] text-white/55">{epLabel}</div>
              )}
            </div>
            {onCancel && (
              <button
                type="button"
                onClick={onCancel}
                aria-label={t("Cancel autoplay")}
                className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-white/60 transition-colors hover:bg-white/10 hover:text-white"
              >
                <X size={13} strokeWidth={2.2} />
              </button>
            )}
          </div>
          <button
            type="button"
            onClick={onPlay}
            className="mt-auto inline-flex h-9 items-center justify-center gap-1.5 self-start rounded-full bg-white px-4 text-[12.5px] font-semibold text-black transition-opacity hover:opacity-90"
          >
            <Play size={12} strokeWidth={2.4} className="fill-current" />
            {t("Play now")}
          </button>
        </div>
        {counting && (
          <div
            dir="ltr"
            className="absolute inset-x-0 bottom-0 z-30 h-[3.5px] overflow-hidden bg-white/20"
          >
            <div
              className="h-full rounded-full bg-white shadow-[0_0_10px_rgba(255,255,255,0.95)] origin-left transition-transform duration-200 ease-linear motion-reduce:transition-none"
              style={{ transform: `scaleX(${progress})` }}
            />
          </div>
        )}
      </div>
    </div>
  );
}
