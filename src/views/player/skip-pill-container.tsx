import { useEffect, useMemo, useRef, useState } from "react";
import { usePlaybackPosition } from "@/lib/player/playback-clock";
import { nextEpisodeLead, upNextFrom, upNextPlan, upNextSecondsLeft } from "@/lib/player/up-next";
import { SkipPill, UndoSkipPill } from "@/components/player/skip-pill";
import { BpSkipPill, BpUndoSkipPill } from "@/views/big-picture/player/bp-skip-pill";
import { createHotkeyMatcher, isPlayerHotkeyTarget, isTypingTarget } from "@/lib/hotkeys";
import { isPlayerInteractionLocked } from "@/lib/player/interaction-lock";
import { activeSegment, type SkipSegment } from "@/lib/skip-intro";
import {
  claimAutoSkip,
  markSkipped,
  skipKey,
  type SkippedOnce,
} from "@/lib/skip-intro/skipped-once";
import { useSettings } from "@/lib/settings";
import type { SpoilerMask } from "@/lib/spoilers";
import type { PlayEpisode } from "@/lib/view";

export { nextEpisodeLead };

const UNDO_SKIP_MS = 4000;

export function SkipPillContainer({
  engine,
  skipSegments,
  skipped,
  durationSec,
  hasNextEpisode,
  hasNextEpDisplay,
  nextEp,
  nextEpMask,
  visible,
  allowAutoSkip = true,
  autoPlay,
  tenFoot = false,
  onSkip,
  onNextEpisode,
  onCountdownNext,
  onCancelAutoNext,
}: {
  engine: "html5" | "mpv";
  skipSegments: SkipSegment[];
  /** Owned by the player, so it outlives this container's remounts during one video. */
  skipped: SkippedOnce;
  durationSec: number;
  hasNextEpisode: boolean;
  hasNextEpDisplay: boolean;
  nextEp: PlayEpisode | null;
  nextEpMask?: SpoilerMask;
  visible: boolean;
  allowAutoSkip?: boolean;
  /** The Up Next card counts down and starts the next episode itself. */
  autoPlay: boolean;
  /** Swap the mouse pill for the D-pad one. All the timing logic is shared. */
  tenFoot?: boolean;
  onSkip: (sec: number) => void;
  onNextEpisode: () => void;
  /** The player's auto-next path, so "Are you still watching?" applies to it. */
  /** True when the still-watching question held the next episode back. */
  onCountdownNext: () => boolean;
  onCancelAutoNext: () => void;
}) {
  const { settings } = useSettings();
  const positionSec = usePlaybackPosition();
  const realActiveSkip = activeSegment(skipSegments, positionSec);
  const leadSec = nextEpisodeLead(settings.nextEpisodeLeadSec, durationSec);
  const hasNext = hasNextEpisode && hasNextEpDisplay && nextEp != null && !skipped.upNextKept;
  const plan = useMemo(
    () =>
      upNextPlan({
        segments: skipSegments,
        durationSec,
        leadSec,
        hasNext,
        autoPlay,
        autoSkipOutro: settings.autoSkipOutro,
      }),
    [skipSegments, durationSec, leadSec, hasNext, autoPlay, settings.autoSkipOutro],
  );
  const upNextShowing =
    plan != null && positionSec >= plan.showAtSec && positionSec < durationSec - 0.5;
  const shownAtSec = Math.min(skipped.upNextShownAtSec ?? positionSec, positionSec);
  const secondsLeft =
    plan && upNextShowing
      ? upNextSecondsLeft(upNextFrom(plan, shownAtSec), positionSec, durationSec)
      : null;
  const upNextSegment = useMemo<SkipSegment | null>(() => {
    if (!plan) return null;
    const credits = plan.atCredits
      ? skipSegments.find((s) => s.kind === "outro" && s.startSec === plan.showAtSec)
      : undefined;
    return (
      credits ?? {
        kind: "outro",
        startSec: plan.showAtSec,
        endSec: durationSec,
        source: "chapters",
      }
    );
  }, [plan, skipSegments, durationSec]);

  useEffect(() => {
    if (!plan) return;
    if (upNextShowing) {
      if (skipped.upNextShownAtSec == null || positionSec < skipped.upNextShownAtSec)
        skipped.upNextShownAtSec = positionSec;
    } else if (positionSec < plan.showAtSec) {
      // Seeking back before the mark re-arms the card, to count in full when it shows again.
      skipped.upNextShownAtSec = null;
    }
  }, [plan, upNextShowing, positionSec, skipped]);

  const countdownDone = upNextShowing && secondsLeft === 0;
  useEffect(() => {
    if (!countdownDone || !allowAutoSkip || skipped.upNextFired) return;
    skipped.upNextFired = true;
    // Paused for the question, the card would sit at 0 s behind it: it goes, as on the TV.
    if (onCountdownNext()) skipped.upNextKept = true;
  }, [countdownDone, allowAutoSkip, skipped, onCountdownNext]);

  const [undo, setUndo] = useState<{ fromSec: number; key: string } | null>(null);
  useEffect(() => {
    if (!undo) return;
    const id = window.setTimeout(() => setUndo(null), UNDO_SKIP_MS);
    return () => window.clearTimeout(id);
  }, [undo]);
  // `skipped` is a new one for each video.
  useEffect(() => setUndo(null), [skipped]);

  useEffect(() => {
    if (!allowAutoSkip || positionSec <= 0 || !realActiveSkip) return;
    // With a next episode the card is the credits' skip: its countdown starts the episode.
    // Claiming the credits here keeps Keep watching from turning into a seek past them.
    if (realActiveSkip.kind === "outro" && plan) {
      claimAutoSkip(skipped, realActiveSkip);
      return;
    }
    const wantSkip =
      (realActiveSkip.kind === "intro" && settings.autoSkipIntro) ||
      (realActiveSkip.kind === "recap" && settings.autoSkipRecap) ||
      (realActiveSkip.kind === "outro" && settings.autoSkipOutro) ||
      (realActiveSkip.kind === "ad" && settings.autoSkipAd);
    if (!wantSkip) return;
    if (!claimAutoSkip(skipped, realActiveSkip)) return;
    setUndo({ fromSec: positionSec, key: skipKey(realActiveSkip) });
    onSkip(realActiveSkip.endSec);
  }, [
    settings.autoSkipIntro,
    settings.autoSkipRecap,
    settings.autoSkipOutro,
    settings.autoSkipAd,
    allowAutoSkip,
    positionSec,
    realActiveSkip,
    plan,
    skipped,
    onSkip,
  ]);

  const [autoHiddenKey, setAutoHiddenKey] = useState<string | null>(null);
  const [dismissedKeys, setDismissedKeys] = useState<Set<string>>(() => new Set());
  const prevSkipKeyRef = useRef<string | null>(null);
  useEffect(() => {
    setAutoHiddenKey(null);
    setDismissedKeys(new Set());
    prevSkipKeyRef.current = null;
  }, [skipSegments]);
  const buttonKey = realActiveSkip && settings.showSkipButton ? skipKey(realActiveSkip) : null;
  useEffect(() => {
    if (!buttonKey || settings.skipButtonHideSec <= 0) return;
    const id = window.setTimeout(
      () => setAutoHiddenKey(buttonKey),
      settings.skipButtonHideSec * 1000,
    );
    return () => window.clearTimeout(id);
  }, [buttonKey, settings.skipButtonHideSec]);
  useEffect(() => {
    if (prevSkipKeyRef.current && prevSkipKeyRef.current !== buttonKey) {
      const previousKey = prevSkipKeyRef.current;
      setAutoHiddenKey((prev) => (prev === previousKey ? null : prev));
      setDismissedKeys((prev) => {
        if (!prev.has(previousKey)) return prev;
        const next = new Set(prev);
        next.delete(previousKey);
        return next;
      });
    }
    prevSkipKeyRef.current = buttonKey;
  }, [buttonKey]);
  const skipHidden =
    buttonKey != null && (buttonKey === autoHiddenKey || dismissedKeys.has(buttonKey));
  // The card and the skip pill never show together; the card wins. With a next episode the
  // credits only ever show as the card.
  const displaySkip =
    settings.showSkipButton &&
    !skipHidden &&
    !upNextShowing &&
    !(plan && realActiveSkip?.kind === "outro")
      ? realActiveSkip
      : null;
  const activeSkip = upNextShowing ? upNextSegment : displaySkip;

  const shared = {
    segment: activeSkip,
    hasNextEp: plan != null,
    nextEp,
    nextEpMask,
    secondsLeft,
    countdownSec: plan?.countdownSec ?? null,
    visible,
    onSkip: () => {
      if (!activeSkip) return;
      if (displaySkip) {
        markSkipped(skipped, displaySkip);
        setUndo({ fromSec: positionSec, key: skipKey(displaySkip) });
      }
      onSkip(activeSkip.endSec);
    },
    onNextEpisode,
    onCancelAutoNext: () => {
      skipped.upNextKept = true;
      onCancelAutoNext();
    },
    onDismiss:
      displaySkip && buttonKey
        ? () => setDismissedKeys((prev) => new Set(prev).add(buttonKey))
        : undefined,
  };

  // Back inside the segment its Skip button is offered again, whatever had hidden it.
  const undoSkip = undo
    ? () => {
        setAutoHiddenKey((prev) => (prev === undo.key ? null : prev));
        setDismissedKeys((prev) => new Set([...prev].filter((key) => key !== undo.key)));
        setUndo(null);
        onSkip(undo.fromSec);
      }
    : undefined;

  const keysRef = useRef<Record<"skip" | "undo", () => boolean>>({
    skip: () => false,
    undo: () => false,
  });
  keysRef.current = {
    skip: () => {
      if (!realActiveSkip || (plan && realActiveSkip.kind === "outro")) return false;
      markSkipped(skipped, realActiveSkip);
      setUndo({ fromSec: positionSec, key: skipKey(realActiveSkip) });
      onSkip(realActiveSkip.endSec);
      return true;
    },
    undo: () => {
      undoSkip?.();
      return !!undoSkip;
    },
  };
  const overrides = settings.hotkeys;
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.repeat || !isPlayerHotkeyTarget(e) || isTypingTarget(e)) return;
      if (isPlayerInteractionLocked()) return;
      const match = createHotkeyMatcher(e, overrides ?? {}, "Player");
      if (
        match("playerSkipSegment")
          ? keysRef.current.skip()
          : match("playerUndoSkip") && keysRef.current.undo()
      )
        e.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [overrides]);

  const undoVisible = visible && !activeSkip;
  if (tenFoot)
    return (
      <>
        <BpSkipPill {...shared} />
        <BpUndoSkipPill visible={undoVisible} onUndo={undoSkip} />
      </>
    );
  return (
    <>
      <SkipPill engine={engine} {...shared} />
      <UndoSkipPill engine={engine} visible={undoVisible} onUndo={undoSkip} />
    </>
  );
}
