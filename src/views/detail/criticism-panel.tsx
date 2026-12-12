import type { RefObject } from "react";
import { ExternalLink } from "lucide-react";
import { AnchoredMenu } from "@/components/anchored-menu";
import { Poster } from "@/components/poster";
import { useT } from "@/lib/i18n";
import type { CriticismEpisode } from "@/lib/providers/podcast-criticism";
import { openUrl } from "@/lib/window";

const PANEL_WIDTH = 340;

export function CriticismPanel({
  anchorRef,
  open,
  onClose,
  title,
  episodes,
}: {
  anchorRef: RefObject<HTMLElement | null>;
  open: boolean;
  onClose: () => void;
  title: string;
  episodes: CriticismEpisode[];
}) {
  const t = useT();

  return (
    <AnchoredMenu anchorRef={anchorRef} open={open} onClose={onClose} width={PANEL_WIDTH}>
      <div
        role="dialog"
        aria-label={title}
        className="overflow-hidden rounded-xl border border-edge bg-elevated shadow-[0_18px_50px_-15px_rgba(0,0,0,0.7)] animate-popover-in"
      >
        <div className="flex flex-col gap-0.5 border-b border-edge-soft px-3.5 py-2.5">
          <h3 className="truncate text-[13.5px] font-semibold leading-tight text-ink">{title}</h3>
          <p className="truncate text-[10.5px] text-ink-muted">
            {episodes.length === 1
              ? t("One episode · Apple Podcasts")
              : t("{n} episodes · Apple Podcasts", { n: episodes.length })}
          </p>
        </div>
        <ul className="max-h-[300px] overflow-y-auto px-1.5 py-1.5 [scrollbar-width:thin]">
          {episodes.map((episode) => (
            <li key={episode.id}>
              <EpisodeRow episode={episode} />
            </li>
          ))}
        </ul>
      </div>
    </AnchoredMenu>
  );
}

function EpisodeRow({ episode }: { episode: CriticismEpisode }) {
  const t = useT();

  const facts = [
    episode.show,
    t("{n} min", { n: episode.minutes }),
    episode.year != null ? String(episode.year) : "",
  ].filter((fact) => fact.length > 0);

  const content = (
    <>
      <span className="block w-10 shrink-0 overflow-hidden rounded-md">
        <Poster
          src={episode.artwork}
          seed={episode.id}
          ratio="square"
          className="w-full [--poster-radius:0px]"
          lazy
        />
      </span>
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="truncate text-[12px] font-semibold text-ink">{episode.title}</span>
        <span className="truncate text-[10.5px] leading-snug text-ink-muted">
          {facts.join(" · ")}
        </span>
      </span>
    </>
  );
  const rowClass =
    "group flex min-h-11 w-full items-center gap-2.5 rounded-lg px-1.5 py-1.5 text-start";

  if (episode.pageUrl.length === 0) return <div className={rowClass}>{content}</div>;
  return (
    <button
      type="button"
      onClick={() => openUrl(episode.pageUrl)}
      title={t("Open in Apple Podcasts")}
      className={`${rowClass} transition-colors hover:bg-canvas/60 focus-visible:bg-canvas/60 focus-visible:outline-none`}
    >
      {content}
      <span className="flex h-6 w-6 shrink-0 items-center justify-center text-ink-subtle transition-colors group-hover:text-ink">
        <ExternalLink size={13} strokeWidth={2.2} />
      </span>
    </button>
  );
}
