import { useEffect, useId, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { useMedia } from "@/components/hover-preview/scene";
import { useFarPicture, type FarPicture } from "@/lib/loaf/far-picture";
import { loafFigure, LOAF_VIEW } from "@/lib/loaf/figure";
import { mixedCoat, paintOf, SILVER_COAT, type LoafCoat } from "@/lib/loaf/light";
import { loafPose, LOAF_REST, rideFrom, type LoafPose } from "@/lib/loaf/scene";
import { LOAF_OPENS, loafAway, loafEdge } from "@/lib/loaf/opening";
import { CustomArtwork } from "./custom-artwork";
import "./film-cover.css";

/** The app's own word, in every language. */
export const LOAFING = "Loafing…";

type FilmCoverProps = {
  /** The film isn't there yet. */
  waits: boolean;
  /** How the page goes: it opens into the film, or it fades. */
  leaves?: "opens" | "fades";
  /** The title's pictures, of which the first that can be had is shown. */
  art: readonly (string | null | undefined)[];
  title: { name: string; logo?: string | null; line?: string | null };
  /** One line. Anything longer goes in `instead`. */
  words: string;
  /** What is said where nothing is on its way any more: cat and bar lie still. */
  instead?: ReactNode;
  /** From 0 to 1; without it there is nothing to count. */
  share?: number;
  cancel?: { label: string; press: () => void } | null;
  /** What of the window stands over it while it waits. */
  chrome?: ReactNode;
  /** Whether any of it is there: what belongs to the film comes once it is gone. */
  onStands?: (stands: boolean) => void;
};

/** What stands on screen while a film is on its way: its picture out of focus, the cat on the bar, and one line. */
export function FilmCover({ waits, leaves = "opens", chrome, onStands, ...shown }: FilmCoverProps) {
  const [stands, setStands] = useState(waits);
  if (waits && !stands) setStands(true);
  const [began, setBegan] = useState<number | null>(null);
  if (waits && began != null) setBegan(null);
  const still = useMedia("(prefers-reduced-motion: reduce)");
  const page = useRef<HTMLDivElement>(null);

  const tell = useRef(onStands);
  useEffect(() => {
    tell.current = onStands;
  });
  useEffect(() => tell.current?.(stands), [stands]);
  useEffect(() => () => tell.current?.(false), []);

  const fades = still || leaves === "fades" || shown.instead != null;
  useEffect(() => {
    if (waits || !stands) return;
    if (!fades) return steady(setBegan);
    const fade = page.current?.animate([{ opacity: 1 }, { opacity: 0 }], {
      duration: 260,
      fill: "forwards",
    });
    if (!fade) return setStands(false);
    fade.onfinish = () => setStands(false);
    return () => fade.cancel();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- how it goes is settled when it goes
  }, [waits, stands]);

  useLayoutEffect(() => {
    if (began == null || !page.current) return;
    return open(page.current, began, () => setStands(false));
  }, [began]);

  if (!stands) return null;
  return (
    <div
      ref={page}
      data-tauri-drag-region
      className="film-cover z-[80]"
      style={
        waits
          ? undefined
          : { pointerEvents: "none", background: began == null ? undefined : "transparent" }
      }
    >
      {waits && chrome}
      <Stage {...shown} still={still} began={began} />
    </div>
  );
}

function Stage({
  art,
  title,
  words,
  instead,
  share,
  cancel,
  still,
  began,
}: Omit<FilmCoverProps, "waits" | "leaves" | "chrome" | "onStands"> & {
  still: boolean;
  began: number | null;
}) {
  const far = useFarPicture(art);
  const stuck = instead != null;
  const cat = <Cat coat={far?.coat ?? null} loafs={!still && !stuck} began={began} />;
  return (
    <div className="film-cover-stage" data-tauri-drag-region>
      <div className="film-cover-half" data-half="up">
        <Far far={far} />
        <div className="film-cover-edge" />
        <div className="film-cover-cat" aria-hidden>
          <CustomArtwork role="loading" className="h-full w-full" fallback={cat} />
        </div>
        <div className="film-cover-bar" aria-hidden>
          {stuck ? null : share != null && share > 0.01 ? (
            <i style={{ width: `${Math.min(1, share) * 100}%` }} />
          ) : (
            <i data-runs="" />
          )}
        </div>
      </div>
      <div className="film-cover-half" data-half="down">
        <Far far={far} />
        <div className="film-cover-edge" />
        <div className="film-cover-words" role="status">
          {instead ?? (
            // Only another sentence fades in; a number that counts on doesn't.
            <p key={words.replaceAll(/\d+/g, "")} className="film-cover-line">
              {words}
            </p>
          )}
        </div>
        <Title key={title.logo} {...title} tight={stuck} />
        {cancel && (
          <button
            onClick={cancel.press}
            className="absolute right-7 bottom-7 flex h-10 cursor-pointer items-center gap-2 rounded-full bg-white/12 px-[22px] text-[13px] font-medium text-white/90 transition-colors hover:bg-white/20"
          >
            <svg width="13" height="13" viewBox="0 0 14 14" fill="none" aria-hidden>
              <path
                d="M3.5 3.5l7 7M10.5 3.5l-7 7"
                stroke="currentColor"
                strokeWidth="1.7"
                strokeLinecap="round"
              />
            </svg>
            {cancel.label}
          </button>
        )}
      </div>
    </div>
  );
}

/** The page's picture. Each half has a copy of it, cut to its own part. */
function Far({ far }: { far: FarPicture | null }) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const [first] = useState(far);
  useLayoutEffect(() => {
    const to = canvas.current;
    if (!to || !far) return;
    to.width = far.picture.width;
    to.height = far.picture.height;
    to.getContext("2d")?.drawImage(far.picture, 0, 0);
  }, [far]);
  return (
    <div className="film-cover-far" data-comes={far && far !== first ? "" : undefined} aria-hidden>
      {far && <canvas ref={canvas} />}
    </div>
  );
}

/** What is on its way, small and in the corner: the episode, and under it the film's own lettering, or its name. */
function Title({
  name,
  logo,
  line,
  tight,
}: FilmCoverProps["title"] & {
  /** Buttons are in the middle, which need the room in a small window. */ tight: boolean;
}) {
  const [failed, setFailed] = useState(false);
  return (
    <div className="film-cover-title" data-room={tight ? "" : undefined}>
      {line && <p className="mb-1.5 truncate text-[14px] font-medium text-white/80">{line}</p>}
      {logo && !failed ? (
        <img
          src={logo}
          alt={name}
          onError={() => setFailed(true)}
          className="max-h-[58px] max-w-[220px] object-contain object-left-bottom"
        />
      ) : (
        <p className="truncate text-[24px] leading-tight font-bold">{name}</p>
      )}
    </div>
  );
}

/** One clock for every cat: a page that comes over another carries on where that one is. */
const clock = {
  began: 0,
  last: -Infinity,
  at(now: number) {
    if (now - this.last > 1000) this.began = now;
    this.last = Math.max(this.last, now);
    return Math.max(0, now - this.began) / 1000;
  },
};
const FRAME = 1000 / 60;
const LIT = 900;

function Cat({
  coat,
  loafs,
  began,
}: {
  coat: LoafCoat | null;
  loafs: boolean;
  /** When the film came. */
  began: number | null;
}) {
  const svg = useRef<SVGSVGElement>(null);
  const id = `loaf-${useId().replaceAll(/\W/g, "")}`;
  const pose = useRef<LoafPose>(LOAF_REST);
  // A colour that is there from the start is simply worn; another comes up on the silver.
  const [first] = useState(coat);
  const lit = useRef<number | null>(null);

  useLayoutEffect(() => {
    if (coat && coat !== first && lit.current == null) lit.current = performance.now();
    const ride = began == null ? null : rideFrom(pose.current);
    let frame = 0;
    let last = -Infinity;
    const draw = (now: number) => {
      const seconds = began == null ? 0 : (now - began) / 1000;
      if (ride) pose.current = ride(seconds);
      else if (loafs) pose.current = loafPose("loafing", clock.at(now));
      else pose.current = LOAF_REST;
      const share = lit.current == null ? 1 : Math.min(1, Math.max(0, (now - lit.current) / LIT));
      const worn = mixedCoat(SILVER_COAT, coat ?? SILVER_COAT, share * share * (3 - 2 * share));
      if (svg.current) svg.current.innerHTML = loafFigure(pose.current, paintOf(worn), id);
      return ride ? seconds < LOAF_OPENS : loafs || share < 1;
    };
    const next = (now: number) => {
      // On a fast screen sixty pictures a second are plenty while it dozes.
      const due = ride || now - last >= FRAME - 4;
      if (due) last = now;
      if (!due || draw(now)) frame = requestAnimationFrame(next);
    };
    if (draw(performance.now())) frame = requestAnimationFrame(next);
    return () => cancelAnimationFrame(frame);
  }, [coat, first, loafs, began, id]);
  return <svg ref={svg} viewBox={LOAF_VIEW} />;
}

/** Says when three frames in a row came on time, or after 400 ms: a film's first picture is a busy moment. */
function steady(say: (now: number) => void): () => void {
  let from = 0;
  let last = 0;
  let good = 0;
  let frame = requestAnimationFrame(function next(now) {
    good = last && now - last < 25 ? good + 1 : 0;
    from ||= now;
    last = now;
    if (good >= 3 || now - from > 400) say(now);
    else frame = requestAnimationFrame(next);
  });
  return () => cancelAnimationFrame(frame);
}

/** Moves the two halves apart. The browser does it on its own, however busy the page is with the player. */
function open(page: HTMLElement, began: number, done: () => void): () => void {
  const running: Animation[] = [];
  const run = (el: Element | null, frames: Keyframe[], seconds = LOAF_OPENS) => {
    const a = el?.animate(frames, { duration: seconds * 1000, fill: "forwards" });
    if (!a) return;
    a.startTime = began;
    running.push(a);
    return a;
  };
  const steps = Array.from({ length: 67 }, (_, i) => i / 66);
  const { clientWidth: width, clientHeight: height } = page;
  const up = page.querySelector<HTMLElement>('[data-half="up"]');
  const bar = page.querySelector<HTMLElement>(".film-cover-bar");
  const seam = up?.offsetHeight ?? height / 2;
  const slide = (by: number): Keyframe[] =>
    steps.map((s) => ({
      transform: `translateY(${(loafAway(s * LOAF_OPENS) * by).toFixed(2)}px)`,
    }));
  const share = (bar?.offsetWidth ?? 0) / Math.max(1, width);
  for (const edge of page.querySelectorAll(".film-cover-edge"))
    run(
      edge,
      steps.map((s) => {
        const { wide, seen } = loafEdge(s * LOAF_OPENS, share);
        return { transform: `scaleX(${wide.toFixed(4)})`, opacity: seen };
      }),
    );
  run(bar, [{ opacity: 1 }, { opacity: 0 }], 0.15);
  run(page.querySelector('[data-half="down"]'), slide(height * 1.02 - seam));
  const last = run(up, slide(-(seam + height * 0.12)));
  if (last) last.onfinish = done;
  else done();
  return () => {
    for (const a of running) a.cancel();
  };
}
