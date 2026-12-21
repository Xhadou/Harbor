import { RotateCcw } from "lucide-react";
import { useRef, useState } from "react";
import { SoftDiv } from "@/components/soft-swap";
import { useT } from "@/lib/i18n";
import { PLAY_MAIN, PLAY_QUIET, PLAY_WON } from "./play-kit";

const PALS = ["🐳", "🐙", "🐠", "🦀", "🐢", "⭐️"];

type Card = { key: number; pal: string };

function buildDeck(): Card[] {
  const deck = [...PALS, ...PALS].map((pal, key) => ({ key, pal }));
  for (let i = deck.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [deck[i], deck[j]] = [deck[j], deck[i]];
  }
  return deck;
}

export function MemoryMatch() {
  const t = useT();
  const [deck, setDeck] = useState<Card[]>(() => buildDeck());
  const [flipped, setFlipped] = useState<number[]>([]);
  const [matched, setMatched] = useState<Set<number>>(new Set());
  const [moves, setMoves] = useState(0);
  const lockRef = useRef(false);
  const won = matched.size === deck.length;

  const reset = () => {
    setDeck(buildDeck());
    setFlipped([]);
    setMatched(new Set());
    setMoves(0);
    lockRef.current = false;
  };

  const tap = (key: number) => {
    if (lockRef.current || matched.has(key) || flipped.includes(key)) return;
    const next = [...flipped, key];
    setFlipped(next);
    if (next.length < 2) return;
    setMoves((m) => m + 1);
    const [a, b] = next.map((k) => deck.find((c) => c.key === k));
    if (a?.pal === b?.pal) {
      setMatched((prev) => new Set([...prev, ...next]));
      setFlipped([]);
      return;
    }
    lockRef.current = true;
    window.setTimeout(() => {
      lockRef.current = false;
      setFlipped([]);
    }, 850);
  };

  return (
    <div className="relative flex h-full flex-col items-center justify-center gap-5">
      <div className="grid h-[min(100%-64px,660px)] max-w-full grid-cols-4 grid-rows-3 gap-3 [aspect-ratio:4/3.3]">
        {deck.map((card) => {
          const isMatched = matched.has(card.key);
          const isUp = isMatched || flipped.includes(card.key);
          return (
            <button
              key={card.key}
              type="button"
              onClick={() => tap(card.key)}
              aria-label={isUp ? card.pal : t("Hidden card")}
              className="min-h-0 [perspective:700px]"
            >
              <span
                className="relative block h-full w-full transition-transform duration-[420ms] ease-[var(--ease-out)] [transform-style:preserve-3d]"
                style={{ transform: isUp ? "rotateY(180deg)" : "none" }}
              >
                <span className="absolute inset-0 grid place-items-center rounded-2xl bg-gradient-to-br from-[#5b4bd6] to-[#8a3fc4] text-[30px] font-semibold text-white/70 [backface-visibility:hidden]">
                  ?
                </span>
                <span
                  className={`absolute inset-0 grid place-items-center rounded-2xl text-[clamp(40px,8vh,72px)] leading-none transition-colors duration-500 [backface-visibility:hidden] [transform:rotateY(180deg)] ${
                    isMatched ? "bg-ink/[0.16]" : "bg-elevated"
                  }`}
                >
                  {card.pal}
                </span>
              </span>
            </button>
          );
        })}
      </div>
      <div className="flex shrink-0 items-center gap-5">
        <span className="text-[15px] tabular-nums text-ink-muted">
          {t("Moves: {moves}", { moves })}
        </span>
        <button type="button" onClick={reset} className={PLAY_QUIET}>
          <RotateCcw size={16} strokeWidth={2.2} />
          {t("Shuffle")}
        </button>
      </div>
      {won && (
        <SoftDiv
          data-arrives=""
          className="absolute inset-0 z-30 grid place-items-center bg-canvas/75"
        >
          <div className={`picker-rise ${PLAY_WON}`}>
            <span aria-hidden className="text-[52px] leading-none">
              🎉
            </span>
            <p className="mt-2 text-[24px] font-semibold text-ink">{t("You found them all!")}</p>
            <p className="text-[15px] text-ink-muted">
              {t("{moves} moves. Amazing memory!", { moves })}
            </p>
            <button type="button" onClick={reset} className={`mt-4 ${PLAY_MAIN}`}>
              {t("Play again")}
            </button>
          </div>
        </SoftDiv>
      )}
    </div>
  );
}
