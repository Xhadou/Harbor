import { useMemo, useState } from "react";
import type { DownloadItem } from "@/lib/download/downloads-store";
import { useT } from "@/lib/i18n";
import { apart, useSize } from "@/lib/usage/size";
import { savedTitles, type SavedFilm, type SavedTitle } from "@/lib/usage/storage-rules";
import { ChevronDown, Trash2 } from "../icons";
import { ROW_ACTION_DANGER } from "../kit";
import { Fold, useLeaving } from "./fold";

/** Downloads by title, the biggest first. A show opens to its episodes. */
export function DownloadsList({
  films,
  items,
  playing,
  onDelete,
}: {
  films: SavedFilm[];
  items: ReadonlyMap<string, DownloadItem>;
  playing: ReadonlySet<string>;
  onDelete: (ids: string[], name: string) => void;
}) {
  const titles = useMemo(() => savedTitles(films), [films]);
  const rows = useLeaving(titles, (title) => title.id);
  return (
    <div className="hset-list">
      {rows.map(({ id, row, gone }) => (
        <Fold key={id} open={!gone}>
          <TitleRow
            title={row}
            films={films.filter((film) => film.title === id)}
            items={items}
            playing={playing}
            onDelete={onDelete}
          />
        </Fold>
      ))}
    </div>
  );
}

function TitleRow({
  title,
  films,
  items,
  playing,
  onDelete,
}: {
  title: SavedTitle;
  films: SavedFilm[];
  items: ReadonlyMap<string, DownloadItem>;
  playing: ReadonlySet<string>;
  onDelete: (ids: string[], name: string) => void;
}) {
  const t = useT();
  const size = useSize();
  const [open, setOpen] = useState(false);
  const first = items.get(title.items[0]);
  const show = first?.season != null;
  const place = ({ id }: SavedFilm) =>
    (items.get(id)?.season ?? 0) * 1e5 + (items.get(id)?.episode ?? 0);
  const episodes = useLeaving(
    [...films].sort((a, b) => place(a) - place(b)),
    (film) => film.id,
  );
  const poster = title.items.map((id) => items.get(id)?.poster).find(Boolean);
  const under = [
    show && title.count > 1 ? t("{n} episodes", { n: title.count }) : (first?.subtitle ?? ""),
    title.watched === 0
      ? ""
      : title.watched === title.count
        ? t("Watched")
        : t("{n} watched", { n: title.watched }),
  ]
    .filter(Boolean)
    .map(apart)
    .join(" · ");
  return (
    <div>
      <div className="hset-title-row">
        {poster ? (
          <img src={poster} alt="" loading="lazy" className="hset-title-poster" />
        ) : (
          <span aria-hidden className="hset-title-poster" />
        )}
        <span className="flex min-w-0 flex-1 flex-col items-start gap-0.5">
          <span className="max-w-full truncate text-[16.5px] font-medium text-ink" dir="auto">
            {title.name}
          </span>
          {under && (
            <span className="max-w-full truncate text-[14.5px] text-ink-subtle">{under}</span>
          )}
        </span>
        <span className="hset-part-size">{size(title.bytes)}</span>
        {show && (
          <button
            type="button"
            aria-expanded={open}
            aria-label={`${title.name}, ${under}`}
            onClick={() => setOpen((value) => !value)}
            className="hset-title-open harbor-press-pop grid h-11 w-11 shrink-0 place-items-center rounded-[8px] text-ink-subtle transition-colors hover:bg-raised hover:text-ink"
          >
            <ChevronDown size={18} strokeWidth={2.2} />
          </button>
        )}
        <DeleteButton
          name={title.name}
          disabled={title.items.every((id) => playing.has(id))}
          onClick={() =>
            onDelete(
              title.items.filter((id) => !playing.has(id)),
              title.name,
            )
          }
        />
      </div>
      {show && (
        <Fold open={open}>
          <div className="pb-2 ps-[66px]">
            {episodes.map(({ id, row, gone }) => (
              <Fold key={id} open={!gone}>
                <div className="flex min-h-[52px] items-center gap-3.5 pe-4">
                  <span className="min-w-0 flex-1 truncate text-[15.5px] text-ink-muted">
                    <bdi>{items.get(id)?.subtitle ?? row.name}</bdi>
                  </span>
                  {row.watchedAt != null && (
                    <span className="shrink-0 text-[14.5px] text-ink-subtle">{t("Watched")}</span>
                  )}
                  <span className="hset-part-size ms-0">{size(row.bytes)}</span>
                  <DeleteButton
                    name={items.get(id)?.subtitle ?? row.name}
                    disabled={playing.has(id)}
                    onClick={() => onDelete([id], title.name)}
                  />
                </div>
              </Fold>
            ))}
          </div>
        </Fold>
      )}
    </div>
  );
}

function DeleteButton({
  name,
  disabled,
  onClick,
}: {
  name: string;
  disabled: boolean;
  onClick: () => void;
}) {
  const t = useT();
  return (
    <button
      type="button"
      disabled={disabled}
      aria-label={t("Delete {name}", { name })}
      onClick={onClick}
      className={`${ROW_ACTION_DANGER} hset-ready !w-11 justify-center !px-0`}
    >
      <Trash2 size={18} strokeWidth={1.9} />
    </button>
  );
}
