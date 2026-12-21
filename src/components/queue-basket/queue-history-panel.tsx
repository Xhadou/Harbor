import { useMemo } from "react";
import { useT, useUiLanguage } from "@/lib/i18n";
import { useQueueHistory, type QueueHistoryItem } from "@/lib/queue";
import { QueueRowArt } from "./queue-row-art";

/** What played to its end from the queue, newest first. */
export function QueueHistoryPanel({ onPlay }: { onPlay: (item: QueueHistoryItem) => void }) {
  const t = useT();
  const language = useUiLanguage();
  const history = useQueueHistory();
  const day = useMemo(() => new Intl.DateTimeFormat(language, { dateStyle: "medium" }), [language]);

  if (history.length === 0)
    return (
      <p data-arrives="" className="px-6 py-14 text-center text-sm text-ink-subtle">
        {t("What you finish from the queue is listed here.")}
      </p>
    );

  return (
    <ol className="min-h-0 flex-1 space-y-2 overflow-y-auto p-3">
      {history.map((item) => (
        <li key={item.id} className="flex items-center gap-3 rounded-xl bg-raised p-3">
          <QueueRowArt
            item={item}
            label={t("Play {name}", { name: item.meta.name })}
            onPlay={() => onPlay(item)}
          />
          <div className="min-w-0 flex-1">
            <p className="line-clamp-1 text-sm font-semibold">{item.meta.name}</p>
            {item.episode && (
              <p className="mt-0.5 line-clamp-1 text-xs text-ink-subtle">
                {`S${item.episode.imdbSeason ?? item.episode.season} · E${item.episode.imdbEpisode ?? item.episode.episode}`}
                {item.episode.name ? ` · ${item.episode.name}` : ""}
              </p>
            )}
            <p className="mt-0.5 text-xs text-ink-subtle">
              {t("Finished {date}", { date: day.format(item.finishedAt) })}
            </p>
          </div>
        </li>
      ))}
    </ol>
  );
}
