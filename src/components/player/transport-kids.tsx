import {
  ArrowLeft,
  Captions,
  Maximize,
  Minimize,
  Pause,
  Play,
  RotateCcw,
  RotateCw,
  Shuffle,
  Volume2,
  VolumeX,
} from "lucide-react";
import { useRef, useState } from "react";
import type { PlayerCapabilities, PlayerSnapshot } from "@/lib/player/bridge";
import { useT } from "@/lib/i18n";
import { fmtTime } from "./transport/transport-utils";
import { FullscreenClock } from "./fullscreen-clock";
import { useReportPlayerControlsInset } from "@/lib/player/controls-inset";

const clamp01 = (n: number) => Math.min(1, Math.max(0, n));

export function TransportKids({
  snap,
  visible,
  fullscreen,
  title,
  resolution,
  onBack,
  onPlayPause,
  onSeek,
  onSeekStep,
  onMute,
  onVolume,
  onSubtitle,
  onFullscreen,
  onPickAnother,
  canPickAnother,
}: {
  snap: PlayerSnapshot;
  capabilities: PlayerCapabilities;
  visible: boolean;
  fullscreen: boolean;
  title: string;
  resolution?: string | null;
  onBack: () => void;
  onPlayPause: () => void;
  onSeek: (sec: number) => void;
  onSeekStep: (delta: number) => void;
  onMute: () => void;
  onVolume: (v: number) => void;
  onSubtitle: (id: string | null) => void;
  onFullscreen: () => void;
  onPickAnother: () => void;
  canPickAnother: boolean;
}) {
  const t = useT();
  const controlsRef = useRef<HTMLDivElement>(null);
  useReportPlayerControlsInset(controlsRef, visible);
  const playing = snap.status === "playing";
  const subActive = snap.subtitleTracks.some((s) => s.selected);
  const firstSub = snap.subtitleTracks[0];
  const toggleSub = () => {
    if (subActive) onSubtitle(null);
    else if (firstSub) onSubtitle(firstSub.id);
  };
  return (
    <>
      <div
        data-tauri-drag-region={fullscreen ? undefined : ""}
        className={`pointer-events-none absolute inset-x-0 top-0 z-20 flex items-center justify-between bg-gradient-to-b from-black/65 via-black/20 to-transparent px-7 pb-12 pt-5 transition-opacity duration-300 ${
          visible ? "opacity-100" : "opacity-0"
        }`}
      >
        <button
          onClick={onBack}
          className="pointer-events-auto flex h-11 items-center gap-2 rounded-full bg-black/45 ps-3.5 pe-5 text-[15px] font-semibold text-white backdrop-blur-md transition-colors duration-200 hover:bg-black/65"
        >
          <ArrowLeft size={19} strokeWidth={2.2} className="dir-icon" />
          {t("common.back")}
        </button>
        <div className="pointer-events-none flex min-w-0 items-center gap-3 text-white drop-shadow-[0_2px_8px_rgba(0,0,0,0.6)]">
          <span className="truncate text-[17px] font-semibold">{title}</span>
          {resolution && (
            <span className="shrink-0 text-[13px] font-medium text-white/70">{resolution}</span>
          )}
        </div>
        <div className="flex min-w-[7rem] shrink-0 justify-end">
          {fullscreen && (
            <FullscreenClock
              variant="kids"
              durationSec={snap.durationSec}
              playbackRate={snap.rate}
              active={visible}
            />
          )}
        </div>
      </div>

      <div
        ref={controlsRef}
        className={`pointer-events-none absolute inset-x-0 bottom-0 z-20 flex flex-col gap-5 bg-gradient-to-t from-black/85 via-black/50 to-transparent px-8 pb-8 pt-14 transition-opacity duration-300 ${
          visible ? "opacity-100" : "opacity-0"
        }`}
      >
        <div className="pointer-events-auto flex items-center gap-5">
          <span className="w-[60px] shrink-0 text-[14px] font-medium tabular-nums text-white">
            {fmtTime(snap.positionSec)}
          </span>
          <KidsSeekBar
            position={snap.positionSec}
            duration={snap.durationSec}
            buffered={snap.bufferedSec}
            onSeek={onSeek}
          />
          <span className="w-[60px] shrink-0 text-end text-[14px] font-medium tabular-nums text-white">
            {fmtTime(snap.durationSec)}
          </span>
        </div>

        <div className="pointer-events-auto grid grid-cols-[1fr_auto_1fr] items-center gap-4">
          <div className="flex items-center justify-self-start">
            <KidsVolume
              volume={snap.volume}
              muted={snap.muted}
              onMute={onMute}
              onVolume={onVolume}
            />
          </div>

          <div className="flex items-center gap-6 justify-self-center">
            <SeekBtn dir={-1} onClick={() => onSeekStep(-10)} label={t("Back 10s")} />
            <button
              onClick={onPlayPause}
              aria-label={playing ? t("Pause") : t("Play")}
              className="flex h-20 w-20 shrink-0 items-center justify-center rounded-full bg-white text-black transition-transform duration-200 hover:scale-[1.04]"
            >
              {playing ? (
                <Pause size={36} strokeWidth={0} fill="currentColor" />
              ) : (
                <Play size={36} strokeWidth={0} fill="currentColor" className="ms-1" />
              )}
            </button>
            <SeekBtn dir={1} onClick={() => onSeekStep(10)} label={t("Forward 10s")} />
          </div>

          <div className="flex items-center gap-3 justify-self-end">
            {snap.subtitleTracks.length > 0 && (
              <RoundBtn onClick={toggleSub} active={subActive} label={t("Subtitles")}>
                <Captions size={24} strokeWidth={2.2} />
              </RoundBtn>
            )}
            {canPickAnother && (
              <button
                onClick={onPickAnother}
                className="flex h-14 shrink-0 items-center gap-2 rounded-full bg-black/45 backdrop-blur-md ps-4 pe-5 text-[15px] font-semibold text-white transition-colors duration-200 hover:bg-black/65"
              >
                <Shuffle size={20} strokeWidth={2.2} />
                {t("Switch")}
              </button>
            )}
            <RoundBtn onClick={onFullscreen} label={t("Fullscreen")}>
              {fullscreen ? (
                <Minimize size={24} strokeWidth={2.2} />
              ) : (
                <Maximize size={24} strokeWidth={2.2} />
              )}
            </RoundBtn>
          </div>
        </div>
      </div>
    </>
  );
}

function KidsSeekBar({
  position,
  duration,
  buffered,
  onSeek,
}: {
  position: number;
  duration: number;
  buffered: number;
  onSeek: (sec: number) => void;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const [drag, setDrag] = useState<number | null>(null);
  const frac = drag != null ? drag : duration > 0 ? clamp01(position / duration) : 0;
  const bufferedEnd = duration > 0 ? clamp01((position + buffered) / duration) : 0;
  const fromX = (clientX: number) => {
    const el = ref.current;
    if (!el) return 0;
    const r = el.getBoundingClientRect();
    return clamp01((clientX - r.left) / r.width);
  };
  return (
    <div
      ref={ref}
      data-player-seekbar
      onClick={(e) => {
        if (!e.isTrusted && duration > 0) onSeek(fromX(e.clientX) * duration);
      }}
      onPointerDown={(e) => {
        e.currentTarget.setPointerCapture(e.pointerId);
        setDrag(fromX(e.clientX));
      }}
      onPointerMove={(e) => {
        if (!(e.buttons & 1)) return;
        setDrag(fromX(e.clientX));
      }}
      onPointerUp={(e) => {
        e.currentTarget.releasePointerCapture(e.pointerId);
        if (drag != null && duration > 0) onSeek(drag * duration);
        setDrag(null);
      }}
      className="relative h-2.5 flex-1 cursor-pointer rounded-full bg-white/35"
    >
      <div
        className="pointer-events-none absolute inset-y-0 left-0 rounded-full bg-white/45"
        style={{ width: `${bufferedEnd * 100}%` }}
      />
      <div
        className="pointer-events-none absolute inset-y-0 left-0 rounded-full bg-white"
        style={{ width: `${frac * 100}%` }}
      />
      <div
        className="pointer-events-none absolute top-1/2 h-6 w-6 -translate-x-1/2 -translate-y-1/2 rounded-full bg-white shadow-[0_2px_10px_rgba(0,0,0,0.5)]"
        style={{ left: `${frac * 100}%` }}
      />
    </div>
  );
}

function KidsVolume({
  volume,
  muted,
  onMute,
  onVolume,
}: {
  volume: number;
  muted: boolean;
  onMute: () => void;
  onVolume: (v: number) => void;
}) {
  const t = useT();
  const ref = useRef<HTMLDivElement>(null);
  const v = muted ? 0 : clamp01(volume);
  const fromX = (clientX: number) => {
    const el = ref.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    onVolume(Math.round(clamp01((clientX - r.left) / r.width) * 100) / 100);
  };
  return (
    <div className="flex items-center gap-3">
      <button
        onClick={onMute}
        aria-label={v === 0 ? t("Unmute") : t("Mute")}
        className="flex h-14 w-14 shrink-0 items-center justify-center rounded-full bg-black/45 backdrop-blur-md text-white transition-colors duration-200 hover:bg-black/65"
      >
        {v === 0 ? (
          <VolumeX size={24} strokeWidth={2.2} />
        ) : (
          <Volume2 size={24} strokeWidth={2.2} />
        )}
      </button>
      <div
        ref={ref}
        onPointerDown={(e) => {
          e.currentTarget.setPointerCapture(e.pointerId);
          fromX(e.clientX);
        }}
        onPointerMove={(e) => {
          if (!(e.buttons & 1)) return;
          fromX(e.clientX);
        }}
        className="relative h-2 w-32 cursor-pointer rounded-full bg-white/35"
      >
        <div
          className="pointer-events-none absolute inset-y-0 left-0 rounded-full bg-white"
          style={{ width: `${v * 100}%` }}
        />
        <div
          className="pointer-events-none absolute top-1/2 h-6 w-6 -translate-x-1/2 -translate-y-1/2 rounded-full bg-white shadow-[0_2px_8px_rgba(0,0,0,0.5)]"
          style={{ left: `${v * 100}%` }}
        />
      </div>
    </div>
  );
}

function SeekBtn({ dir, onClick, label }: { dir: -1 | 1; onClick: () => void; label: string }) {
  const Icon = dir < 0 ? RotateCcw : RotateCw;
  return (
    <button
      onClick={onClick}
      aria-label={label}
      className="relative flex h-14 w-14 shrink-0 items-center justify-center rounded-full bg-black/45 backdrop-blur-md text-white transition-colors duration-200 hover:bg-black/65"
    >
      <Icon size={36} strokeWidth={1.8} />
      <span className="absolute text-[12px] font-semibold">10</span>
    </button>
  );
}

function RoundBtn({
  onClick,
  active,
  label,
  children,
}: {
  onClick: () => void;
  active?: boolean;
  label: string;
  children: React.ReactNode;
}) {
  return (
    <button
      onClick={onClick}
      aria-label={label}
      className={`flex h-14 w-14 shrink-0 items-center justify-center rounded-full transition-colors duration-200 ${
        active ? "bg-white text-black" : "bg-black/45 backdrop-blur-md text-white hover:bg-black/65"
      }`}
    >
      {children}
    </button>
  );
}
