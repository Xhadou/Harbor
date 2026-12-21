import { Trash2 } from "lucide-react";
import { useRef } from "react";
import { Poster } from "@/components/poster";
import { useT } from "@/lib/i18n";
import { removeQueueShow, useQueueShows } from "@/lib/queue";
import { collapseRow } from "./collapse-row";

/** The shows whose new episodes join the queue by themselves. */
export function QueueShowsPanel({ buttonClass }: { buttonClass: string }) {
  const t = useT();
  const shows = useQueueShows();
  const rows = useRef(new Map<string, HTMLLIElement>());

  if (shows.length === 0)
    return (
      <p data-arrives="" className="px-6 py-14 text-center text-sm text-ink-subtle">
        {t("Right-click a show and choose Add new episodes to queue.")}
      </p>
    );

  return (
    <div className="min-h-0 flex-1 overflow-y-auto p-3">
      <p className="px-2 pb-3 pt-1 text-xs leading-relaxed text-ink-subtle">
        {t(
          "New episodes of these shows are added while Harbor is open. Removing a show keeps the episodes already in your queue.",
        )}
      </p>
      <ul className="space-y-2">
        {shows.map((show) => (
          <li
            key={show.id}
            ref={(node) => {
              if (node) rows.current.set(show.id, node);
              else rows.current.delete(show.id);
            }}
            className="flex items-center gap-3 rounded-xl bg-raised p-3"
          >
            <div className="h-[60px] w-10 shrink-0 overflow-hidden rounded-md">
              <Poster
                src={show.meta.poster}
                seed={show.meta.id}
                ratio="portrait"
                className="h-full w-full rounded-md"
              />
            </div>
            <p dir="auto" className="line-clamp-2 min-w-0 flex-1 text-sm font-semibold">
              {show.meta.name}
            </p>
            <button
              type="button"
              className={buttonClass}
              aria-label={`${t("Remove")}: ${show.meta.name}`}
              onClick={() => collapseRow(rows.current.get(show.id), () => removeQueueShow(show.id))}
            >
              <Trash2 size={17} aria-hidden="true" />
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}
