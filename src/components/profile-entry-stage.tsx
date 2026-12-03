import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { AvatarImage } from "@/components/avatar-image";
import { useCoverNativeChrome } from "@/chrome/mac/use-native-chrome-cover";
import { isLinuxDesktop } from "@/lib/platform";
import {
  ENTRY_TIMELINES,
  discDuration,
  discFrames,
  entryColor,
  entryPalette,
  lightAt,
  registerProfileEntry,
  rushDepth,
  type EntryProfile,
  type EntryRequest,
  type EntryTimeline,
  type EntryVariant,
  type Rgb,
} from "@/lib/profile-entry";
import {
  createLight,
  lightNow,
  type LightMessage,
  type LightScene,
} from "@/lib/profile-entry-light";
import { playEntrySound, prepareEntrySound } from "@/lib/profile-entry-sound";
import { useProfiles } from "@/lib/profiles";
import { useSettings } from "@/lib/settings";

// The avatar's copy is drawn at this size and scaled, so it is still sharp as it grows.
const DISC = 512;
// The avatar's ring on a profile tile, which the copy carries.
const RING = 3;
// The avatar's size when it has no place on screen to start from (a switch).
const LOOSE_AVATAR = 104;

/** Each avatar picture's distinct colours, strongest first, read once; null where it cannot be read. */
const picturePalettes = new Map<string, string[] | null>();
/** Each avatar picture itself (its middle square, small), for the light to turn into strands. */
const pictureBitmaps = new Map<string, ImageBitmap>();
// The picture is handed to the light at this size: the avatar is small when it is seen whole.
const PICTURE = 224;

/**
 * Reads a loaded picture's distinct colours: its pixels sorted into twelve parts of the
 * colour wheel, greys left out, and the fullest parts returned as their average colour.
 * Returns null for a picture the page may not read (another site's, sent without leave)
 * or one with no colour in it.
 */
function readPalette(img: HTMLImageElement): string[] | null {
  try {
    if (!img.complete || !img.naturalWidth) return null;
    const size = 24;
    const canvas = document.createElement("canvas");
    canvas.width = size;
    canvas.height = size;
    const g = canvas.getContext("2d", { willReadFrequently: true });
    if (!g) return null;
    // The middle square, as the round avatar shows it.
    const side = Math.min(img.naturalWidth, img.naturalHeight);
    const sx = (img.naturalWidth - side) / 2;
    const sy = (img.naturalHeight - side) / 2;
    g.drawImage(img, sx, sy, side, side, 0, 0, size, size);
    const data = g.getImageData(0, 0, size, size).data;
    const parts = Array.from({ length: 12 }, () => ({ r: 0, g: 0, b: 0, w: 0 }));
    for (let i = 0; i < data.length; i += 4) {
      if (data[i + 3] < 128) continue;
      const r = data[i] / 255;
      const gr = data[i + 1] / 255;
      const b = data[i + 2] / 255;
      const max = Math.max(r, gr, b);
      const chroma = max - Math.min(r, gr, b);
      if (chroma < 0.12 || max < 0.16) continue;
      let hue: number;
      if (max === r) hue = ((gr - b) / chroma + 6) % 6;
      else if (max === gr) hue = (b - r) / chroma + 2;
      else hue = (r - gr) / chroma + 4;
      const part = parts[Math.min(11, Math.floor(hue * 2))];
      const weight = 0.2 + chroma;
      part.r += r * weight;
      part.g += gr * weight;
      part.b += b * weight;
      part.w += weight;
    }
    const all = parts.reduce((a, p) => a + p.w, 0);
    if (all <= 0) return null;
    const hex = (v: number) =>
      Math.round(v * 255)
        .toString(16)
        .padStart(2, "0");
    const found = parts
      .filter((p) => p.w / all >= 0.03)
      .sort((a, b) => b.w - a.w)
      .slice(0, 4)
      .map((p) => `#${hex(p.r / p.w)}${hex(p.g / p.w)}${hex(p.b / p.w)}`);
    return found.length ? found : null;
  } catch {
    return null;
  }
}

/** Reads a profile's picture ahead of time, so its colours are to hand at the press. */
function learnPicture(src: string): void {
  if (picturePalettes.has(src)) return;
  picturePalettes.set(src, null);
  const img = new Image();
  img.crossOrigin = "anonymous";
  img.decoding = "async";
  img.onload = () => {
    picturePalettes.set(src, readPalette(img));
    const side = Math.min(img.naturalWidth, img.naturalHeight);
    if (!side || typeof createImageBitmap !== "function") return;
    const sx = (img.naturalWidth - side) / 2;
    const sy = (img.naturalHeight - side) / 2;
    createImageBitmap(img, sx, sy, side, side, {
      resizeWidth: PICTURE,
      resizeHeight: PICTURE,
      resizeQuality: "high",
    })
      .then((bitmap) => void pictureBitmaps.set(src, bitmap))
      .catch(() => {});
  };
  img.src = src;
}

/**
 * Where the light can be drawn: in a worker (best: the page's own work cannot hold it
 * up), on the page, or not at all, in which case the entry is the dark and the avatar
 * only. Linux is never asked: its web view can say yes and then draw in software.
 */
type LightHome = "worker" | "page" | "none";
let lightHome: LightHome = "none";
let lightWorker: Worker | null = null;
let lightAsked = false;

function findLightHome(): void {
  if (lightAsked) return;
  lightAsked = true;
  try {
    if (isLinuxDesktop()) return;
  } catch {
    return;
  }
  const onPage = () => {
    try {
      if (document.createElement("canvas").getContext("webgl2")) lightHome = "page";
    } catch {}
  };
  if (
    typeof OffscreenCanvas === "undefined" ||
    !("transferControlToOffscreen" in HTMLCanvasElement.prototype)
  ) {
    onPage();
    return;
  }
  try {
    const worker = new Worker(new URL("../lib/profile-entry-light.worker.ts", import.meta.url), {
      type: "module",
    });
    worker.onerror = () => {
      worker.terminate();
      onPage();
    };
    worker.onmessage = (event: MessageEvent<{ type: string; ok?: boolean }>) => {
      if (event.data.type !== "probe") return;
      if (event.data.ok) {
        lightHome = "worker";
        lightWorker = worker;
      } else {
        worker.terminate();
        onPage();
      }
    };
    worker.postMessage({ type: "probe" } satisfies LightMessage);
  } catch {
    onPage();
  }
}

/** The ring's colour as the light needs it. */
function ringColor(hex: string): Rgb {
  const n = parseInt(hex.replace("#", "").padEnd(6, "0").slice(0, 6), 16);
  return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
}

type Run = {
  key: number;
  variant: EntryVariant;
  timeline: EntryTimeline;
  profile: EntryProfile;
  color: string;
  palette: Rgb[];
  picture: ImageBitmap | null;
  home: LightHome;
  pressedAt: number;
  /** The avatar's centre, from the middle of the window, and its diameter with the ring. */
  from: { x: number; y: number; size: number };
  /** The diameter that covers the window from its middle. */
  cover: number;
  width: number;
  height: number;
  under: HTMLElement | null;
};

/**
 * Plays lib/profile-entry: the light on a canvas over the whole window (lib/
 * profile-entry-light), and over it a copy of the avatar that travels to the middle and
 * grows into the light. The timers here only make the switch and clear up.
 */
export function ProfileEntryStage() {
  const [run, setRun] = useState<Run | null>(null);
  const [covering, setCovering] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const timers = useRef<number[]>([]);
  const count = useRef(0);
  const hidden = useRef<Animation | null>(null);
  const { settings } = useSettings();
  const sound = useRef(settings.profileEntrySound);
  sound.current = settings.profileEntrySound;
  const { profiles } = useProfiles();
  useCoverNativeChrome("profile-entry", covering);

  useEffect(() => {
    for (const p of profiles) if (p.avatar) learnPicture(p.avatar);
  }, [profiles]);

  useEffect(() => {
    if (!settings.profileEntrySound) return;
    // Rendered ahead of any press, when the page is next idle.
    const id = window.setTimeout(() => {
      prepareEntrySound(ENTRY_TIMELINES.launch, "launch");
      prepareEntrySound(ENTRY_TIMELINES.switch, "switch");
    }, 200);
    return () => window.clearTimeout(id);
  }, [settings.profileEntrySound]);

  useEffect(() => {
    findLightHome();
    const clear = () => {
      timers.current.forEach((id) => window.clearTimeout(id));
      timers.current = [];
    };
    registerProfileEntry((req: EntryRequest) => {
      clear();
      const timeline = ENTRY_TIMELINES[req.variant];
      const w = window.innerWidth;
      const h = window.innerHeight;
      const o = req.origin;
      const picture =
        (req.profile.avatar ? picturePalettes.get(req.profile.avatar) : null) ??
        (req.picture ? readPalette(req.picture) : null);
      count.current += 1;
      setRun({
        key: count.current,
        variant: req.variant,
        timeline,
        profile: req.profile,
        color: entryColor(req.profile.color),
        palette: entryPalette(req.profile.color, picture),
        picture:
          lightHome !== "none" && req.profile.avatar
            ? (pictureBitmaps.get(req.profile.avatar) ?? null)
            : null,
        home: lightHome,
        pressedAt: lightNow(),
        from: o
          ? {
              x: o.left + o.width / 2 - w / 2,
              y: o.top + o.height / 2 - h / 2,
              size: o.width + RING * 2,
            }
          : { x: 0, y: 0, size: LOOSE_AVATAR + RING * 2 },
        cover: Math.hypot(w, h) * 1.14,
        width: w,
        height: h,
        under: req.under ?? null,
      });
      setCovering(true);
      if (sound.current) {
        // In case the entry came before the idle rendering below.
        prepareEntrySound(timeline, req.variant);
        playEntrySound(req.variant);
      }
      const at = (ms: number, fn: () => void) => timers.current.push(window.setTimeout(fn, ms));
      at(timeline.commitAt, req.commit);
      at(timeline.commitAt + 60, () => req.onCovered?.());
      at(timeline.uncoverAt, () => setCovering(false));
      at(timeline.endAt + 120, () => {
        // If what the entry started over is somehow still there (the switch was refused),
        // it must not stay behind as an invisible layer that swallows every press.
        hidden.current?.cancel();
        hidden.current = null;
        setRun(null);
      });
    });
    return () => {
      registerProfileEntry(null);
      clear();
    };
  }, []);

  useLayoutEffect(() => {
    const el = root.current;
    if (!run || !el) return;
    const t = run.timeline;
    const total = discDuration(t);

    el.querySelector('[data-entry="disc"]')?.animate(
      discFrames(t, run.from, run.cover, run.picture != null).map((f) => ({
        offset: f.offset,
        opacity: f.opacity,
        transform: `translate3d(${f.x.toFixed(2)}px, ${f.y.toFixed(2)}px, 0) scale(${(f.size / DISC).toFixed(5)})`,
      })),
      { duration: total, fill: "both", easing: "linear" },
    );
    // What the entry started over is gone from sight once the window is black, whenever
    // the page gets round to taking it away.
    hidden.current =
      run.under?.animate([{ opacity: 1 }, { opacity: 0 }], {
        delay: t.coverIn + 10,
        duration: 1,
        fill: "forwards",
      }) ?? null;

    const depth = rushDepth(run.from.size, run.cover);
    const canvas = el.querySelector<HTMLCanvasElement>('[data-entry="light"]');
    if (!canvas) {
      // No light to be had here: the dark alone, by the same clock.
      const steps = 24;
      el.querySelector('[data-entry="dark"]')?.animate(
        Array.from({ length: steps + 1 }, (_, i) => ({
          offset: i / steps,
          opacity: lightAt(t, depth, (i / steps) * t.endAt).cover,
        })),
        { duration: t.endAt, fill: "both", easing: "linear" },
      );
      return;
    }
    const scale = Math.max(1, Math.min(2, window.devicePixelRatio || 1) * 0.8);
    canvas.width = Math.round(run.width * scale);
    canvas.height = Math.round(run.height * scale);
    const scene: LightScene = {
      timeline: t,
      palette: run.palette,
      picture: run.picture,
      ring: ringColor(run.color),
      ringFrom: (run.from.size - RING * 2) / run.from.size,
      size: run.from.size,
      cover: run.cover,
      width: run.width,
      height: run.height,
      seed: [...run.profile.id].reduce((a, c) => a + c.charCodeAt(0), 0),
    };
    // For looking at one moment of it while working on it.
    const debug = import.meta.env.DEV
      ? (window as unknown as { __entryHold?: (ms: number) => void })
      : null;
    if (run.home === "worker" && lightWorker) {
      const off = canvas.transferControlToOffscreen();
      const message: LightMessage = { type: "start", canvas: off, scene, pressedAt: run.pressedAt };
      lightWorker.postMessage(message, [off]);
      if (debug) {
        debug.__entryHold = (ms) =>
          lightWorker?.postMessage({ type: "hold", ms } satisfies LightMessage);
      }
      return;
    }
    const gl = canvas.getContext("webgl2", {
      alpha: true,
      premultipliedAlpha: true,
      antialias: false,
    });
    const draw = gl ? createLight(gl, scene) : null;
    if (!draw) return;
    let held: number | null = null;
    let frame = 0;
    const tick = () => {
      const ms = held ?? lightNow() - run.pressedAt;
      draw(ms);
      if (held == null && ms > t.endAt + 200) return;
      frame = requestAnimationFrame(tick);
    };
    tick();
    if (debug) debug.__entryHold = (ms) => void (held = ms);
    return () => cancelAnimationFrame(frame);
  }, [run]);

  if (!run) return null;
  const { profile, color } = run;
  return createPortal(
    <div
      key={run.key}
      ref={root}
      aria-hidden
      data-profile-entry={run.variant}
      className={`fixed inset-0 z-[190] overflow-hidden ${covering ? "pointer-events-auto" : "pointer-events-none"}`}
    >
      {run.home === "none" ? (
        <div data-entry="dark" className="absolute inset-0 bg-black opacity-0" />
      ) : (
        <canvas data-entry="light" className="absolute inset-0 h-full w-full" />
      )}
      <div className="absolute left-1/2 top-1/2 h-0 w-0">
        <div
          data-entry="disc"
          className="absolute overflow-hidden rounded-full will-change-transform"
          style={{
            left: -DISC / 2,
            top: -DISC / 2,
            width: DISC,
            height: DISC,
            backgroundColor: color,
          }}
        >
          <span
            className="absolute flex items-center justify-center overflow-hidden rounded-full bg-elevated"
            style={{ inset: `${((RING / run.from.size) * 100).toFixed(3)}%` }}
          >
            {!profile.avatar && profile.initials ? (
              <span
                className="flex h-full w-full items-center justify-center text-[138px] font-bold text-white"
                style={{ backgroundColor: color }}
              >
                {profile.initials}
              </span>
            ) : (
              <AvatarImage
                src={profile.avatar}
                decoding="sync"
                className="h-full w-full object-cover"
              />
            )}
          </span>
        </div>
      </div>
    </div>,
    document.body,
  );
}
