import { useMemo, useState } from "react";
import { Dropdown } from "@/components/dropdown";
import { SoftSwap } from "@/components/soft-swap";
import { activeScopedProfileId } from "@/lib/active-profile-id";
import { downloadCapabilities, useDownloads } from "@/lib/download/downloads-store";
import {
  noteWatched,
  playingIds,
  removeDownloads,
  savedByOthers,
  savedFilms,
  watchedToDelete,
} from "@/lib/download/making-room";
import {
  deleteWatchedRule,
  downloadsLimitGb,
  setDeleteWatchedRule,
  setDownloadsLimitGb,
} from "@/lib/download/storage-prefs";
import { useT } from "@/lib/i18n";
import { useActiveKid } from "@/lib/profiles";
import { useSettings } from "@/lib/settings";
import { apart, useSize } from "@/lib/usage/size";
import { DELETE_WATCHED, dueFilms, type DeleteWatched } from "@/lib/usage/storage-rules";
import { useView } from "@/lib/view";
import { Check, Loader2, Trash2 } from "./icons";
import {
  ModalButton,
  ROW_ACTION,
  ROW_ACTION_DANGER,
  ROW_DESC,
  SettingGroup,
  SettingRow,
  SettingsModal,
} from "./kit";
import { StreamCacheSection } from "./player-panel/p2p-advanced-section";
import { Section } from "./shared";
import { DownloadsList } from "./storage/downloads-list";
import { Ring, SHADES, Swatch, type RingPart } from "./storage/ring";
import { CACHES, clearCache, useStorage, type PartId } from "./storage/use-storage";

const PARTS: { id: PartId; label: string; shade: string }[] = [
  { id: "downloads", label: "Downloads", shade: SHADES.downloads },
  { id: "stream", label: "Stream cache", shade: SHADES.stream },
  { id: "pictures", label: "Pictures", shade: SHADES.pictures },
  { id: "lists", label: "Lists and pages", shade: SHADES.lists },
  { id: "temp", label: "Temporary files", shade: SHADES.temp },
];

const RULES: Record<DeleteWatched, string> = {
  never: "Never",
  now: "At once",
  day: "After a day",
  week: "After a week",
};

const LIMITS_GB = [25, 50, 100, 200, 500, 1000];

/** Something that waits for a yes. */
type Question = { title: string; sub?: string; others?: boolean; yes: () => void };

/** A child's profile is led elsewhere; until then it is shown nothing. */
export function StoragePanel() {
  return useActiveKid() ? null : <Storage />;
}

function Storage() {
  const t = useT();
  const size = useSize();
  const { settings } = useSettings();
  const { player } = useView();
  const playerUrl = player?.url;
  const downloads = useDownloads();
  const { sizes, refresh } = useStorage();
  const [ticked, setTicked] = useState<ReadonlySet<PartId>>(() => new Set(CACHES));
  const [busy, setBusy] = useState(false);
  const [trouble, setTrouble] = useState<string | null>(null);
  const [question, setQuestion] = useState<Question | null>(null);
  const [rule, setRule] = useState(() => deleteWatchedRule(activeScopedProfileId()));
  const [limit, setLimit] = useState(downloadsLimitGb);

  const items = useMemo(() => new Map(downloads.map((item) => [item.id, item])), [downloads]);
  const playing = useMemo(() => playingIds(playerUrl), [downloads, playerUrl]);
  const finished = downloads
    .filter((item) => item.status === "done")
    .map((item) => `${item.id}:${item.watchedAt ?? ""}`)
    .join();
  const films = useMemo(
    () => savedFilms().map((film) => ({ ...film, bytes: sizes?.files.get(film.id) ?? film.bytes })),
    // eslint-disable-next-line react-hooks/exhaustive-deps -- a running download's progress is no change here
    [finished, sizes],
  );
  const watched = watchedToDelete(films, playing);
  const watchedBytes = watched.reduce((sum, film) => sum + film.bytes, 0);

  /** Everything that takes room and isn't on its way or being played. */
  const clearable = downloads.filter(
    (item) =>
      sizes?.files.has(item.id) &&
      !playing.has(item.id) &&
      item.status !== "downloading" &&
      item.status !== "paused" &&
      downloadCapabilities(item.id)?.delete,
  );
  const clearableBytes = clearable.reduce((sum, item) => sum + (sizes?.files.get(item.id) ?? 0), 0);

  const parts: RingPart[] = [
    ...PARTS.map((part) => ({
      id: part.id,
      label: t(part.label),
      shade: part.shade,
      bytes: sizes?.[part.id] ?? 0,
      pale: !ticked.has(part.id),
    })),
    {
      id: "settings",
      label: t("Settings"),
      shade: SHADES.settings,
      bytes: sizes?.settings ?? 0,
      pale: true,
    },
  ];
  const total = parts.reduce((sum, part) => sum + part.bytes, 0);
  const chosen = PARTS.filter((part) => ticked.has(part.id)).reduce(
    (sum, part) => sum + (part.id === "downloads" ? clearableBytes : (sizes?.[part.id] ?? 0)),
    0,
  );

  const tick = (id: PartId) =>
    setTicked((before) => {
      const next = new Set(before);
      if (!next.delete(id)) next.add(id);
      return next;
    });

  const work = async (job: () => Promise<void>) => {
    setBusy(true);
    setTrouble(null);
    try {
      await job();
    } finally {
      await refresh().catch(() => {});
      setBusy(false);
    }
  };

  const remove = async (ids: string[]) => {
    const { failed } = await removeDownloads(ids, () => playerUrl);
    if (failed.length > 0) setTrouble(failed[0].error);
  };

  const clear = () =>
    work(async () => {
      const streams = downloads.some(
        (item) => item.torrentInfoHash && ["downloading", "paused"].includes(item.status),
      );
      for (const id of CACHES) {
        if (!ticked.has(id)) continue;
        if (id === "stream" && (playerUrl || streams)) {
          if ((sizes?.stream ?? 0) > 0) {
            setTrouble(
              "The stream cache is in use. Stop what plays, and let torrent downloads finish.",
            );
          }
          continue;
        }
        await clearCache(id, settings.playerDiskCacheDir).catch(() =>
          setTrouble("Could not clear this cache. Try again."),
        );
      }
      if (ticked.has("downloads")) await remove(clearable.map((item) => item.id));
    });

  const askToDelete = (ids: string[], bytes: number, yes: () => void, sub?: string) => {
    const only = ids.length === 1 ? items.get(ids[0]) : undefined;
    const others = savedByOthers(ids);
    setQuestion(
      only
        ? {
            title: t("Delete {name}", { name: only.title }),
            sub: [only.subtitle, size(bytes)].filter(Boolean).map(String).map(apart).join(" · "),
            others,
            yes,
          }
        : {
            title: t("Delete {n} downloads, {size}?", { n: ids.length, size: size(bytes) }),
            sub,
            others,
            yes,
          },
    );
  };

  const pickRule = (next: DeleteWatched) => {
    const profile = activeScopedProfileId();
    const apply = () => {
      setDeleteWatchedRule(profile, next);
      setRule(next);
    };
    noteWatched();
    const due = dueFilms(savedFilms(), next, profile, Date.now(), playing);
    if (due.length === 0) {
      apply();
      return;
    }
    const bytes = films
      .filter((film) => due.includes(film.id))
      .reduce((sum, film) => sum + film.bytes, 0);
    setQuestion({
      title: t("Delete by itself after watching"),
      sub: t("{size} you have already watched goes now.", { size: size(bytes) }),
      yes: () => {
        apply();
        void work(() => remove(due));
      },
    });
  };

  return (
    <div className="harbor-cascade flex flex-col gap-10">
      <div className="hset-overview-frame">
        <div className="hset-overview">
          <Ring
            parts={parts}
            name={t("Storage")}
            total={sizes ? size(total) : ""}
            size={size}
            under={
              sizes?.free != null ? t("{size} still free", { size: size(sizes.free) }) : undefined
            }
          />
          <div className="flex flex-col gap-3">
            <div className="hset-panel" role="group" aria-label={t("Clear")}>
              {PARTS.map((part) => (
                <button
                  key={part.id}
                  type="button"
                  role="checkbox"
                  aria-checked={ticked.has(part.id)}
                  onClick={() => tick(part.id)}
                  className="hset-part"
                >
                  <span
                    aria-hidden
                    className="hset-tick"
                    data-on={ticked.has(part.id) ? "" : undefined}
                    style={{ "--shade": part.shade } as React.CSSProperties}
                  >
                    <Check size={14} strokeWidth={3} />
                  </span>
                  <span className="min-w-0">{t(part.label)}</span>
                  <PartSize text={sizes ? size(sizes[part.id]) : ""} />
                </button>
              ))}
              <div className="hset-part">
                <span aria-hidden className="grid w-[21px] shrink-0 place-items-center">
                  <Swatch shade={SHADES.settings} />
                </span>
                <span className="min-w-0 text-ink-muted">{t("Settings are always kept")}</span>
                <PartSize text={sizes ? size(sizes.settings) : ""} />
              </div>
            </div>
            <button
              type="button"
              disabled={busy || chosen === 0}
              onClick={() => {
                if (!ticked.has("downloads") || clearable.length === 0) void clear();
                else
                  askToDelete(
                    clearable.map((item) => item.id),
                    clearableBytes,
                    () => void clear(),
                  );
              }}
              className={`${ROW_ACTION} hset-ready w-full justify-center`}
            >
              {busy ? (
                <Loader2 size={18} className="animate-spin" />
              ) : (
                <Trash2 size={18} strokeWidth={1.9} />
              )}
              <span className="hset-swap">
                <SoftSwap swapKey={size(chosen)}>
                  {t("Clear {size}", { size: size(chosen) })}
                </SoftSwap>
              </span>
            </button>
            {trouble && (
              <SoftSwap swapKey={trouble}>
                <p role="alert" className="text-[15px] text-danger">
                  {t(trouble)}
                </p>
              </SoftSwap>
            )}
          </div>
        </div>
      </div>

      {films.length > 0 && (
        <Section title={t("Downloads, biggest first")}>
          <DownloadsList
            films={films}
            items={items}
            playing={playing}
            onDelete={(ids, name) =>
              askToDelete(
                ids,
                films
                  .filter((film) => ids.includes(film.id))
                  .reduce((sum, film) => sum + film.bytes, 0),
                () => void work(() => remove(ids)),
                name,
              )
            }
          />
        </Section>
      )}

      <Section title={t("Downloads")}>
        <SettingGroup>
          <SettingRow label={t("Delete what I've watched")}>
            <button
              type="button"
              disabled={busy || watched.length === 0}
              onClick={() => {
                const ids = watched.map((film) => film.id);
                askToDelete(ids, watchedBytes, () => void work(() => remove(ids)));
              }}
              className={`${ROW_ACTION_DANGER} hset-ready`}
            >
              <Trash2 size={18} strokeWidth={1.9} />
              <span className="hset-swap">
                <SoftSwap swapKey={size(watchedBytes)}>{size(watchedBytes)}</SoftSwap>
              </span>
            </button>
          </SettingRow>
          <SettingRow
            label={t("Delete by itself after watching")}
            desc={t("Only downloads this profile saved go by themselves.")}
          >
            <Dropdown
              value={rule}
              onChange={(next) => pickRule(next as DeleteWatched)}
              ariaLabel={t("Delete by itself after watching")}
              className="w-[220px] max-w-full"
              options={DELETE_WATCHED.map((id) => ({ value: id, label: t(RULES[id]) }))}
            />
          </SettingRow>
          <SettingRow label={t("Limit for all downloads")}>
            <Dropdown
              value={String(limit ?? 0)}
              onChange={(next) => {
                const picked = Number(next) || null;
                setDownloadsLimitGb(picked);
                setLimit(picked);
              }}
              ariaLabel={t("Limit for all downloads")}
              className="w-[220px] max-w-full"
              options={[
                { value: "0", label: t("No limit") },
                ...LIMITS_GB.map((gb) => ({ value: String(gb), label: size(gb * 1e9) })),
              ]}
            />
          </SettingRow>
        </SettingGroup>
      </Section>

      <StreamCacheSection />

      <SettingsModal
        open={question !== null}
        onClose={() => setQuestion(null)}
        title={question?.title ?? ""}
        width={460}
        actions={
          <>
            <ModalButton ghost onClick={() => setQuestion(null)}>
              {t("Cancel")}
            </ModalButton>
            <button
              type="button"
              onClick={() => {
                question?.yes();
                setQuestion(null);
              }}
              className={ROW_ACTION_DANGER}
            >
              {t("Delete")}
            </button>
          </>
        }
      >
        {question?.sub ? (
          <p className={ROW_DESC} dir="auto">
            {question.sub}
          </p>
        ) : null}
        {question?.others ? (
          <p className={ROW_DESC}>{t("Some of these were saved by other profiles.")}</p>
        ) : null}
      </SettingsModal>
    </div>
  );
}

function PartSize({ text }: { text: string }) {
  return (
    <span className="hset-part-size hset-swap">
      <SoftSwap swapKey={text}>{text}</SoftSwap>
    </span>
  );
}
