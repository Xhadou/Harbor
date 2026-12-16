import { memo } from "react";
import type { ComponentProps } from "react";
import { ClipChooser } from "@/components/player/clip-chooser";
import { GifRecordPill } from "@/components/player/gif-record-pill";
import { QuickTools } from "@/components/player/quick-tools";
import type { PlayEpisode } from "@/lib/view";
import { SkipPillContainer } from "./skip-pill-container";
import type { useClipRecorder } from "./hooks/use-clip-recorder";
import type { useGifRecorder } from "./hooks/use-gif-recorder";

type SkipProps = ComponentProps<typeof SkipPillContainer>;
type QuickToolsProps = ComponentProps<typeof QuickTools>;

export const ToolsLayer = memo(function ToolsLayer({
  tenFoot,
  engine,
  pipMode,
  drawMode,
  showWaiting,
  pendingResumeSec,
  pendingSeekSec,
  skipSegments,
  skipped,
  durationSec,
  hasNextEpisode,
  hasNextEpDisplay,
  nextEp,
  nextEpMask,
  autoPlayNext,
  pillsVisible,
  allowAutoSkip,
  onSkip,
  onNextEpisode,
  onCountdownNext,
  onCancelAutoNext,
  showChrome,
  ab,
  frameGrabToast,
  gif,
  clip,
}: {
  /** Big Picture renders its own skip pill through BpTenFoot. */
  tenFoot: boolean;
  engine: "html5" | "mpv";
  pipMode: boolean;
  drawMode: boolean;
  showWaiting: boolean;
  pendingResumeSec: number | null;
  pendingSeekSec: number | null;
  skipSegments: SkipProps["skipSegments"];
  skipped: SkipProps["skipped"];
  durationSec: number;
  hasNextEpisode: boolean;
  hasNextEpDisplay: boolean;
  nextEp: PlayEpisode | null;
  nextEpMask: SkipProps["nextEpMask"];
  autoPlayNext: boolean;
  pillsVisible: boolean;
  allowAutoSkip: boolean;
  onSkip: (sec: number) => void;
  onNextEpisode: () => void;
  /** True when the still-watching question held the next episode back. */
  onCountdownNext: () => boolean;
  onCancelAutoNext: () => void;
  showChrome: boolean;
  ab: QuickToolsProps["ab"];
  frameGrabToast: QuickToolsProps["toast"];
  gif: ReturnType<typeof useGifRecorder>;
  clip: ReturnType<typeof useClipRecorder>;
}) {
  return (
    <>
      {!tenFoot &&
        !pipMode &&
        !drawMode &&
        !showWaiting &&
        pendingResumeSec == null &&
        pendingSeekSec == null && (
          <SkipPillContainer
            engine={engine}
            skipSegments={skipSegments}
            skipped={skipped}
            durationSec={durationSec}
            hasNextEpisode={hasNextEpisode}
            hasNextEpDisplay={hasNextEpDisplay}
            nextEp={nextEp}
            nextEpMask={nextEpMask}
            visible={pillsVisible}
            allowAutoSkip={allowAutoSkip}
            autoPlay={autoPlayNext}
            onSkip={onSkip}
            onNextEpisode={onNextEpisode}
            onCountdownNext={onCountdownNext}
            onCancelAutoNext={onCancelAutoNext}
          />
        )}

      {!pipMode && !drawMode && (
        <QuickTools
          visible={showChrome}
          ab={ab}
          toast={frameGrabToast}
          gifToast={gif.toast}
          clipToast={clip.toast}
        />
      )}
      {!pipMode && !drawMode && (
        <GifRecordPill
          state={gif.state}
          elapsedSec={gif.elapsedSec}
          onStop={gif.stop}
          onAbort={gif.abort}
        />
      )}
      {!pipMode && !drawMode && (
        <ClipChooser
          open={clip.chooserOpen}
          saving={clip.saving}
          onPick={clip.saveClip}
          onClose={clip.closeChooser}
        />
      )}
    </>
  );
});
