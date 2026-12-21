import { ArrowLeft } from "lucide-react";
import { useEffect, useState, type ReactNode } from "react";
import { Play } from "@/components/icons/play-filled";
import { SoftDiv, SoftSwap } from "@/components/soft-swap";
import { useT } from "@/lib/i18n";
import { useSectionBack } from "@/lib/section-back";
import { BubblePop } from "./bubble-pop";
import { GamePlayer } from "./game-player";
import { GAME_FILTERS, GAMES, thumbUrl, type Game, type GameFilter } from "./games";
import { MemoryMatch } from "./memory-match";
import { OceanFacts } from "./ocean-facts";

type Activity = "memory" | "bubbles" | "facts";

const ACTIVITIES: { id: Activity; name: string; blurb: string; pals: string[]; ground: string }[] =
  [
    {
      id: "memory",
      name: "Match the Pals",
      blurb: "Find the matching pairs",
      pals: ["🐙", "🐠", "🐙"],
      ground: "linear-gradient(135deg, #5b4bd6, #8a3fc4)",
    },
    {
      id: "bubbles",
      name: "Bubble Numbers",
      blurb: "Pop the bubbles in order",
      pals: ["🫧", "🔢", "🫧"],
      ground: "linear-gradient(135deg, #1769d1, #1aa3d9)",
    },
    {
      id: "facts",
      name: "Ocean Wonders",
      blurb: "Amazing true sea facts",
      pals: ["🐢", "🐳", "🪼"],
      ground: "linear-gradient(135deg, #0c7f7a, #2ba66b)",
    },
  ];

type Opened = { kind: "activity"; id: Activity } | { kind: "game"; game: Game };

/** A child's Play page: Harbor's own activities, then the games. Over the Kids page, not in its place. */
export function KidsPlay({ active, onClose }: { active: boolean; onClose: () => void }) {
  const t = useT();
  const [opened, setOpened] = useState<Opened | null>(null);
  const [filter, setFilter] = useState<GameFilter>("All");
  useSectionBack(() => (opened ? setOpened(null) : onClose()), active);

  const activity =
    opened?.kind === "activity" ? ACTIVITIES.find((a) => a.id === opened.id) : undefined;
  const games = filter === "All" ? GAMES : GAMES.filter((g) => g.cat === filter);

  return (
    <SoftDiv
      data-arrives=""
      data-mac-bleed="absolute"
      className="absolute inset-0 z-20 overflow-hidden bg-canvas"
    >
      <main className="mac-pad h-full overflow-y-auto px-12 pb-24 pt-20" inert={opened !== null}>
        <h1 className="mac-page-title font-display text-[34px] font-semibold text-ink">
          {t("Play")}
        </h1>
        <div className="mt-6 grid grid-cols-3 gap-4">
          {ACTIVITIES.map((a) => (
            <button
              key={a.id}
              type="button"
              onClick={() => setOpened({ kind: "activity", id: a.id })}
              className="group relative flex h-[190px] flex-col justify-end overflow-hidden rounded-2xl p-5 text-start text-white transition-[filter] duration-300 hover:brightness-110"
              style={{ background: a.ground }}
            >
              <span aria-hidden className="absolute end-4 top-4 flex text-[44px] leading-none">
                {a.pals.map((pal, i) => (
                  <span
                    key={i}
                    className="-ms-1 transition-transform duration-500 ease-[var(--ease-out)] group-hover:-translate-y-1.5"
                    style={{ transitionDelay: `${i * 60}ms` }}
                  >
                    {pal}
                  </span>
                ))}
              </span>
              <span className="text-[20px] font-semibold leading-tight">{t(a.name)}</span>
              <span className="mt-1 text-[14px] text-white/80">{t(a.blurb)}</span>
            </button>
          ))}
        </div>

        <h2 className="mac-type-heading mt-11 text-[21px] font-semibold text-ink">{t("Games")}</h2>
        <div className="mt-4 flex flex-wrap gap-2">
          {GAME_FILTERS.map((f) => (
            <button
              key={f}
              type="button"
              aria-pressed={f === filter}
              onClick={() => setFilter(f)}
              className={`h-9 rounded-full px-4 text-[14px] font-medium transition-colors duration-200 ${
                f === filter
                  ? "bg-ink text-canvas"
                  : "bg-ink/[0.07] text-ink-muted hover:bg-ink/[0.12] hover:text-ink"
              }`}
            >
              {t(f)}
            </button>
          ))}
        </div>
        <SoftSwap
          swapKey={filter}
          className="mt-6 grid grid-cols-[repeat(auto-fill,minmax(190px,1fr))] gap-x-4 gap-y-7"
        >
          {games.map((g) => (
            <GameCard
              key={g.scratchId}
              game={g}
              onOpen={() => setOpened({ kind: "game", game: g })}
            />
          ))}
        </SoftSwap>
      </main>

      {opened && (
        <SoftDiv
          data-arrives="rise"
          className="mac-pad absolute inset-0 flex flex-col bg-canvas px-12 pb-8 pt-16"
        >
          <div className="flex shrink-0 items-center gap-4">
            <BackButton onClick={() => setOpened(null)} />
            <h1 className="mac-page-title truncate font-display text-[30px] font-semibold text-ink">
              {opened.kind === "game" ? opened.game.name : activity && t(activity.name)}
            </h1>
            {opened.kind === "game" && (
              <span className="shrink-0 pt-1 text-[14px] text-ink-subtle">{t("on Scratch")}</span>
            )}
          </div>
          <div className="mt-5 min-h-0 flex-1">
            {opened.kind === "game" ? (
              <GamePlayer game={opened.game} onBack={() => setOpened(null)} />
            ) : (
              PAGES[opened.id]
            )}
          </div>
        </SoftDiv>
      )}
    </SoftDiv>
  );
}

const PAGES: Record<Activity, ReactNode> = {
  memory: <MemoryMatch />,
  bubbles: <BubblePop />,
  facts: <OceanFacts />,
};

function BackButton({ onClick }: { onClick: () => void }) {
  const t = useT();
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={t("Back")}
      className="grid h-10 w-10 shrink-0 place-items-center rounded-full bg-ink/[0.09] text-ink transition-colors duration-200 hover:bg-ink/[0.16]"
    >
      <ArrowLeft size={19} strokeWidth={2.2} className="dir-icon" />
    </button>
  );
}

function GameCard({ game, onOpen }: { game: Game; onOpen: () => void }) {
  const t = useT();
  const [failed, setFailed] = useState(false);
  useEffect(() => setFailed(false), [game.scratchId]);
  return (
    <button type="button" onClick={onOpen} className="group flex min-w-0 flex-col text-start">
      <span className="relative block aspect-[4/3] w-full overflow-hidden rounded-xl bg-elevated">
        {!failed && (
          <img
            src={thumbUrl(game.scratchId)}
            alt=""
            draggable={false}
            loading="lazy"
            onError={() => setFailed(true)}
            className="h-full w-full object-cover"
          />
        )}
        <span className="absolute inset-0 grid place-items-center bg-black/35 opacity-0 transition-opacity duration-200 group-hover:opacity-100 group-focus-visible:opacity-100">
          <span className="grid h-12 w-12 place-items-center rounded-full bg-white text-black">
            <Play size={20} fill="currentColor" className="ms-0.5" />
          </span>
        </span>
      </span>
      <span className="mt-2.5 truncate text-[15px] font-medium text-ink">{game.name}</span>
      <span className="mt-0.5 truncate text-[13px] text-ink-subtle">{t(game.blurb)}</span>
    </button>
  );
}
