import { Expand, Loader2, RotateCcw } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { SoftDiv } from "@/components/soft-swap";
import { useT } from "@/lib/i18n";
import { embedUrl, type Game } from "./games";
import { PLAY_MAIN, PLAY_QUIET } from "./play-kit";

// Where Scratch draws the game in an embed of this size, inside its own bar and margin.
const STAGE_W = 461;
const STAGE_H = 346;
const EMBED_W = 485;
const EMBED_H = 402;
const CROP_TOP = 50;
const CROP_LEFT = 12;

export function GamePlayer({ game, onBack }: { game: Game; onBack: () => void }) {
  const t = useT();
  const areaRef = useRef<HTMLDivElement>(null);
  const frameHostRef = useRef<HTMLDivElement>(null);
  const frameRef = useRef<HTMLIFrameElement>(null);
  const [scale, setScale] = useState(1);
  const [state, setState] = useState<"loading" | "ready" | "failed">("loading");
  const [attempt, setAttempt] = useState(0);
  const [fullscreen, setFullscreen] = useState(false);

  useEffect(() => {
    const el = areaRef.current;
    if (!el) return;
    const update = () => {
      const rect = el.getBoundingClientRect();
      const s = Math.max(0.5, Math.min(rect.width / STAGE_W, rect.height / STAGE_H));
      setScale(s);
    };
    update();
    const ro = new ResizeObserver(update);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  useEffect(() => {
    if (state !== "loading") return;
    const id = window.setTimeout(() => {
      setState((s) => (s === "loading" ? "failed" : s));
    }, 15000);
    return () => window.clearTimeout(id);
  }, [state, attempt]);

  useEffect(() => {
    const onFs = () => setFullscreen(document.fullscreenElement === frameHostRef.current);
    document.addEventListener("fullscreenchange", onFs);
    return () => document.removeEventListener("fullscreenchange", onFs);
  }, []);

  const focusGame = () => {
    window.setTimeout(() => frameRef.current?.focus(), 60);
  };

  const toggleFullscreen = () => {
    const host = frameHostRef.current;
    if (!host) return;
    if (document.fullscreenElement) void document.exitFullscreen();
    else void host.requestFullscreen().catch(() => {});
    focusGame();
  };

  const restart = () => {
    setState("loading");
    setAttempt((a) => a + 1);
    focusGame();
  };

  return (
    <div className="flex h-full min-h-0 flex-col gap-4">
      <div
        ref={areaRef}
        className="relative flex min-h-0 w-full flex-1 items-center justify-center"
      >
        <div
          ref={frameHostRef}
          onClick={() => frameRef.current?.focus()}
          className="relative flex items-center justify-center overflow-hidden rounded-2xl bg-black"
          style={
            fullscreen
              ? { width: "100%", height: "100%", borderRadius: 0 }
              : { width: STAGE_W * scale, height: STAGE_H * scale }
          }
        >
          {state !== "failed" && (
            <FittedFrame
              key={attempt}
              game={game}
              frameRef={frameRef}
              fullscreen={fullscreen}
              scale={scale}
              onReady={() => {
                setState("ready");
                focusGame();
              }}
            />
          )}
          {state === "loading" && (
            <SoftDiv className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center gap-3 bg-black">
              <Loader2 size={26} className="animate-spin text-white/70" />
              <span className="text-[14px] text-white/70">
                {t("Loading {name}...", { name: game.name })}
              </span>
            </SoftDiv>
          )}
          {state === "failed" && (
            <div className="flex flex-col items-center gap-4 px-8 py-10 text-center">
              <p className="text-[17px] font-semibold text-white">
                {t("This game couldn't load right now.")}
              </p>
              <div className="flex items-center gap-3">
                <button type="button" onClick={restart} className={PLAY_MAIN}>
                  <RotateCcw size={16} strokeWidth={2.2} />
                  {t("Try again")}
                </button>
                <button type="button" onClick={onBack} className={PLAY_QUIET}>
                  {t("Pick another")}
                </button>
              </div>
            </div>
          )}
        </div>
      </div>
      <div className="flex shrink-0 items-center justify-center gap-3">
        <button type="button" onClick={restart} className={PLAY_QUIET}>
          <RotateCcw size={16} strokeWidth={2.2} />
          {t("Restart game")}
        </button>
        <button type="button" onClick={toggleFullscreen} className={PLAY_QUIET}>
          <Expand size={16} strokeWidth={2.2} />
          {t("Full screen")}
        </button>
      </div>
    </div>
  );
}

function FittedFrame({
  game,
  frameRef,
  fullscreen,
  scale,
  onReady,
}: {
  game: Game;
  frameRef: React.RefObject<HTMLIFrameElement | null>;
  fullscreen: boolean;
  scale: number;
  onReady: () => void;
}) {
  const hostRef = useRef<HTMLDivElement>(null);
  const [fsScale, setFsScale] = useState(1);

  useEffect(() => {
    if (!fullscreen) return;
    const update = () => {
      setFsScale(Math.min(window.innerWidth / STAGE_W, window.innerHeight / STAGE_H));
    };
    update();
    window.addEventListener("resize", update);
    return () => window.removeEventListener("resize", update);
  }, [fullscreen]);

  const s = fullscreen ? fsScale : scale;

  return (
    <div
      ref={hostRef}
      className="relative shrink-0 overflow-hidden"
      style={{ width: STAGE_W * s, height: STAGE_H * s }}
    >
      <div
        style={{
          transform: `scale(${s})`,
          transformOrigin: "top left",
          width: STAGE_W,
          height: STAGE_H,
          position: "relative",
          overflow: "hidden",
        }}
      >
        <iframe
          ref={frameRef}
          src={embedUrl(game.scratchId)}
          title={game.name}
          width={EMBED_W}
          height={EMBED_H}
          onLoad={onReady}
          sandbox="allow-scripts allow-same-origin allow-pointer-lock"
          allow="autoplay"
          allowFullScreen
          referrerPolicy="no-referrer"
          className="border-0"
          style={{ position: "absolute", top: -CROP_TOP, left: -CROP_LEFT }}
        />
      </div>
    </div>
  );
}
