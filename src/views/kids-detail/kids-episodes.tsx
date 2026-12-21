import { useEffect, useState } from "react";
import { Dropdown } from "@/components/dropdown";
import { Play } from "@/components/icons/play-filled";
import { SoftSwap } from "@/components/soft-swap";
import type { Meta } from "@/lib/cinemeta";
import { useT } from "@/lib/i18n";
import type { KidsEpisode } from "@/lib/kids-episodes";
import { tmdbSeasonEpisodes, type Episode } from "@/lib/providers/tmdb";
import { useSettings } from "@/lib/settings";
import { useView } from "@/lib/view";

const STILL = "https://image.tmdb.org/t/p/w500";

const fromTmdb = (ep: Episode): KidsEpisode => ({
  season: ep.seasonNumber,
  episode: ep.episodeNumber,
  name: ep.name,
  still: ep.stillPath ? `${STILL}${ep.stillPath}` : null,
});

export function KidsEpisodes({
  meta,
  tvId,
  seasons,
  own,
}: {
  meta: Meta;
  /** The show at TMDB; without it the title's own episodes are listed. */
  tvId: number | null;
  seasons: number[];
  own: KidsEpisode[];
}) {
  const t = useT();
  const { settings } = useSettings();
  const { openPicker } = useView();
  const [season, setSeason] = useState(seasons[0] ?? 1);
  const [loaded, setLoaded] = useState<{ season: number; eps: KidsEpisode[] } | null>(null);

  useEffect(() => {
    if (!settings.tmdbKey || tvId === null) return;
    let cancelled = false;
    const show = (eps: Episode[]) => !cancelled && setLoaded({ season, eps: eps.map(fromTmdb) });
    tmdbSeasonEpisodes(settings.tmdbKey, tvId, season)
      .then(show)
      .catch(() => show([]));
    return () => {
      cancelled = true;
    };
  }, [tvId, season, settings.tmdbKey]);

  const play = (ep: KidsEpisode) =>
    openPicker(
      meta,
      { season: ep.season, episode: ep.episode },
      { autoPlay: settings.instantPlay, resume: settings.instantPlay },
    );
  const ownHere = own.filter((ep) => ep.season === season);
  const eps = tvId === null ? ownHere : loaded?.season === season ? loaded.eps : null;

  return (
    <div className="flex flex-col gap-5">
      <div className="flex items-center gap-5">
        <h2 className="mac-type-heading text-[21px] font-semibold text-ink">{t("Episodes")}</h2>
        {seasons.length > 1 && (
          <Dropdown
            value={String(season)}
            ariaLabel={t("Season")}
            options={seasons.map((s) => ({
              value: String(s),
              label: t("Season {n}", { n: s }),
            }))}
            onChange={(v) => setSeason(Number(v))}
          />
        )}
      </div>
      <SoftSwap
        swapKey={`${season}:${eps ? "here" : "coming"}`}
        className="grid grid-cols-[repeat(auto-fill,minmax(230px,1fr))] gap-x-4 gap-y-7"
      >
        {eps
          ? eps.map((ep) => <EpisodeCard key={ep.episode} ep={ep} onPlay={() => play(ep)} />)
          : Array.from({ length: 6 }, (_, i) => (
              <div key={i} className="aspect-video rounded-xl bg-elevated/50" />
            ))}
      </SoftSwap>
    </div>
  );
}

function EpisodeCard({ ep, onPlay }: { ep: KidsEpisode; onPlay: () => void }) {
  const t = useT();
  return (
    <button type="button" onClick={onPlay} className="group flex min-w-0 flex-col text-start">
      <span className="relative block aspect-video w-full overflow-hidden rounded-xl bg-elevated">
        {ep.still && (
          <img
            src={ep.still}
            alt=""
            loading="lazy"
            draggable={false}
            className="absolute inset-0 h-full w-full object-cover"
          />
        )}
        <span className="absolute inset-0 grid place-items-center bg-black/35 opacity-0 transition-opacity duration-200 group-hover:opacity-100 group-focus-visible:opacity-100">
          <span className="grid h-12 w-12 place-items-center rounded-full bg-white text-black">
            <Play size={20} fill="currentColor" className="ms-0.5" />
          </span>
        </span>
      </span>
      <span className="mt-2.5 truncate text-[15px] font-medium text-ink">
        {ep.name || t("Episode {n}", { n: ep.episode })}
      </span>
      <span className="mt-0.5 text-[13px] text-ink-subtle">{t("Ep {n}", { n: ep.episode })}</span>
    </button>
  );
}
