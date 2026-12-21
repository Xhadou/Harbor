import { SoftDiv } from "@/components/soft-swap";
import { useMemo, useState } from "react";
import { useT } from "@/lib/i18n";
import { PLAY_MAIN, PLAY_QUIET, PLAY_WON } from "./play-kit";

const LEVELS = [3, 4, 5, 6, 7, 8, 9, 10];
const COLORS = ["#2f8fe6", "#8a5cf0", "#e0559a", "#e8803a", "#1fa88b"];

type Bubble = { n: number; left: number; top: number; size: number; bob: number };

/** The numbers land in shuffled places over the whole page, so each one has to be found. */
function layoutBubbles(count: number, salt: number): Bubble[] {
  let seed = salt * 7919 + count;
  const random = () => {
    seed = (seed * 16807) % 2147483647;
    return seed / 2147483647;
  };
  const cols = Math.ceil(Math.sqrt(count * 1.6));
  const rows = Math.ceil(count / cols);
  const places = Array.from({ length: cols * rows }, (_, i) => i);
  for (let i = places.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [places[i], places[j]] = [places[j], places[i]];
  }
  const drift = (room: number) => (random() - 0.5) * (room / 100) * 24;
  return places.slice(0, count).map((place, i) => ({
    n: i + 1,
    left: ((place % cols) + 0.5) * (100 / cols) + drift(100 / cols),
    top: (Math.floor(place / cols) + 0.5) * (100 / rows) + drift(100 / rows),
    size: 100 + Math.round(random() * 20),
    bob: 2.6 + random() * 1.4,
  }));
}

export function BubblePop() {
  const t = useT();
  const [levelIdx, setLevelIdx] = useState(0);
  const [salt, setSalt] = useState(() => 1 + Math.floor(Math.random() * 10000));
  const [nextUp, setNextUp] = useState(1);
  const [wrongKey, setWrongKey] = useState<number | null>(null);
  const count = LEVELS[levelIdx];
  const bubbles = useMemo(() => layoutBubbles(count, salt), [count, salt]);
  const done = nextUp > count;

  const startLevel = (idx: number) => {
    setLevelIdx(idx);
    setSalt((s) => s + 1);
    setNextUp(1);
    setWrongKey(null);
  };

  const pop = (n: number) => {
    if (done) return;
    if (n !== nextUp) {
      setWrongKey(n);
      window.setTimeout(() => setWrongKey(null), 450);
      return;
    }
    setNextUp((v) => v + 1);
  };

  return (
    <div className="relative flex h-full flex-col items-center gap-2">
      <p className="text-[17px] text-ink-muted">
        {done ? " " : t("Pop the bubbles in order. Find number {n}!", { n: nextUp })}
      </p>
      <div className="relative w-full max-w-[860px] flex-1">
        {bubbles.map((b) => {
          const popped = b.n < nextUp;
          return (
            <button
              key={`${salt}-${b.n}`}
              type="button"
              onClick={() => pop(b.n)}
              disabled={popped}
              aria-label={String(b.n)}
              className="absolute grid place-items-center rounded-full text-[34px] font-semibold text-white transition-[transform,opacity] duration-300"
              style={{
                left: `calc(${b.left}% - ${b.size / 2}px)`,
                top: `calc(${b.top}% - ${b.size / 2}px)`,
                width: b.size,
                height: b.size,
                background: `radial-gradient(circle at 32% 26%, rgba(255,255,255,0.75) 0 6%, rgba(255,255,255,0.18) 16%, transparent 42%), ${COLORS[(b.n + salt) % COLORS.length]}`,
                opacity: popped ? 0 : 1,
                transform: popped ? "scale(1.5)" : "none",
                pointerEvents: popped ? "none" : undefined,
                animation:
                  wrongKey === b.n
                    ? "curfew-shake 0.4s ease-in-out"
                    : `curfew-bob ${b.bob}s ease-in-out infinite`,
              }}
            >
              {b.n}
            </button>
          );
        })}
      </div>
      {done && (
        <SoftDiv
          data-arrives=""
          className="absolute inset-0 z-30 grid place-items-center bg-canvas/75"
        >
          <div className={`picker-rise ${PLAY_WON}`}>
            <span aria-hidden className="text-[52px] leading-none">
              🎉
            </span>
            <p className="mt-2 text-[24px] font-semibold text-ink">
              {t("You counted to {n}!", { n: count })}
            </p>
            <div className="mt-4 flex items-center gap-3">
              <button type="button" onClick={() => startLevel(levelIdx)} className={PLAY_QUIET}>
                {t("Play again")}
              </button>
              {levelIdx < LEVELS.length - 1 && (
                <button
                  type="button"
                  onClick={() => startLevel(levelIdx + 1)}
                  className={PLAY_MAIN}
                >
                  {t("Bigger numbers")}
                </button>
              )}
            </div>
          </div>
        </SoftDiv>
      )}
    </div>
  );
}
