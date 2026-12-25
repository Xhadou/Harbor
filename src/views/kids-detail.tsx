import { smartPlayEpisode } from "@/lib/smart-play";
import { useInProgress } from "@/hooks/use-in-progress";
import { Play } from "@/components/icons/play-filled";
import { useEffect, useMemo, useRef, useState } from "react";
import { PickCard } from "@/components/pick-card";
import { Row } from "@/components/row";
import { meta as fetchMeta, narrowMediaType, type Meta } from "@/lib/cinemeta";
import { useT } from "@/lib/i18n";
import { episodesFromMeta } from "@/lib/kids-episodes";
import { tmdbDetails, type TmdbDetail } from "@/lib/providers/tmdb";
import { isHarborDesktop } from "@/lib/platform";
import { useSettings } from "@/lib/settings";
import { useView } from "@/lib/view";
import { CollectionRow } from "./detail/collection-row";
import { dropUnreleased, dropUnsafeGenres } from "./kids/kids-filter";
import { KidsEpisodes } from "./kids-detail/kids-episodes";

export function KidsDetailView({
  meta,
  episodeHint,
}: {
  meta: Meta;
  episodeHint?: { season: number; episode: number };
}) {
  const t = useT();
  const { settings } = useSettings();
  const { openPicker } = useView();
  const leftAt = smartPlayEpisode(meta);
  // Opened for an episode, Play is a Resume only when that is the one left part-way.
  const inProgress =
    useInProgress(meta) &&
    (!episodeHint ||
      (episodeHint.season === leftAt?.season && episodeHint.episode === leftAt?.episode));
  const [base, setBase] = useState<Meta | null>(null);
  const [detail, setDetail] = useState<TmdbDetail | null>(null);
  const scrollRef = useRef<HTMLElement>(null);

  useEffect(() => {
    let cancelled = false;
    setBase(null);
    setDetail(null);
    scrollRef.current?.scrollTo({ top: 0 });
    fetchMeta(narrowMediaType(meta.type), meta.id)
      .then((full) => !cancelled && full && setBase(full))
      .catch(() => {});
    if (settings.tmdbKey) {
      tmdbDetails(settings.tmdbKey, meta)
        .then((d) => !cancelled && d && setDetail(d))
        .catch(() => {});
    }
    return () => {
      cancelled = true;
    };
  }, [meta.id, meta.type, settings.tmdbKey]);

  const backdrop = detail?.backdrop || base?.background || meta.background || meta.poster;
  const logo = detail?.logo || base?.logo || meta.logo;
  const overview =
    detail?.overview ||
    base?.description ||
    (meta.id.startsWith("tmdb:") ? "" : meta.description) ||
    "";
  const genres = (detail?.genres?.length ? detail.genres : base?.genres) ?? [];
  const runtime = detail?.runtime;
  const year = meta.releaseInfo || base?.releaseInfo;
  const recs = dropUnsafeGenres(
    dropUnreleased(
      dedupe([...(detail?.recommendations ?? []), ...(detail?.similar ?? [])], meta.id),
    ),
  );

  const onPlay = () => {
    openPicker(meta, episodeHint ?? leftAt, { autoPlay: true, resume: true });
  };

  const tvId = detail?.seasons.length ? detail.id : null;
  // With a key the title's own list waits for TMDB, so the row doesn't change under the child.
  const own = useMemo(
    () => (detail || !settings.tmdbKey ? episodesFromMeta(base ?? meta) : []),
    [detail, settings.tmdbKey, base, meta],
  );
  const seasons = detail?.seasons.length
    ? detail.seasons.map((s) => s.seasonNumber)
    : [...new Set(own.map((ep) => ep.season))];

  const facts = [year, runtime, ...genres.slice(0, 2).map((g) => t(g))].filter(Boolean);
  const mac = isHarborDesktop();

  return (
    <main
      ref={scrollRef}
      data-mac-bleed="absolute"
      className="harbor-detail-enter absolute inset-0 overflow-y-auto overflow-x-hidden bg-canvas"
    >
      <section className="relative h-[72vh] min-h-[520px] w-full overflow-hidden">
        {backdrop && (
          <img
            src={backdrop}
            alt=""
            draggable={false}
            className="absolute inset-0 h-full w-full object-cover"
          />
        )}
        <div className="absolute inset-0 bg-gradient-to-t from-canvas via-canvas/45 via-45% to-transparent" />
        <div className="absolute inset-0 bg-gradient-to-r from-canvas/80 via-canvas/25 to-transparent rtl:bg-gradient-to-l" />
        <div className="mac-pad absolute inset-x-0 bottom-0 flex flex-col items-start px-12 pb-10">
          {logo ? (
            <img
              src={logo}
              alt={meta.name}
              draggable={false}
              className="max-h-36 w-auto max-w-[min(56%,520px)] object-contain"
            />
          ) : (
            <h1 className="max-w-3xl font-display text-[clamp(34px,5vw,60px)] font-semibold leading-none tracking-tight text-ink">
              {meta.name}
            </h1>
          )}
          {facts.length > 0 && (
            <p className="mt-5 text-[15px] font-medium text-ink-muted">{facts.join(" · ")}</p>
          )}
          {overview && (
            <p className="mt-3 line-clamp-3 max-w-2xl text-[16px] leading-relaxed text-ink/85">
              {overview}
            </p>
          )}
          <button
            type="button"
            onClick={onPlay}
            className={`mt-7 ${
              mac
                ? "mac-btn mac-btn-lg mac-btn-onart flex"
                : "flex h-12 items-center gap-2.5 rounded-full bg-ink px-7 text-[15px] font-semibold text-canvas"
            }`}
          >
            <Play size={mac ? 13 : 18} fill="currentColor" />
            {inProgress ? t("Resume") : t("Play")}
          </button>
        </div>
      </section>

      <div className="mac-pad flex flex-col gap-12 px-12 pb-32 pt-6">
        {meta.type === "series" && seasons.length > 0 && (
          <KidsEpisodes key={tvId ?? "own"} meta={meta} tvId={tvId} seasons={seasons} own={own} />
        )}
        {detail?.collection && <CollectionRow collection={detail.collection} currentId={meta.id} />}
        {recs.length > 0 && (
          <Row
            title={t("More to explore")}
            min={148}
            shape="portrait"
            scrollKey={`kids-detail:${meta.id}`}
          >
            {recs.map((m) => (
              <PickCard key={m.id} meta={m} kids />
            ))}
          </Row>
        )}
      </div>
    </main>
  );
}

function dedupe(list: Meta[], excludeId: string): Meta[] {
  const seen = new Set<string>([excludeId]);
  const out: Meta[] = [];
  for (const m of list) {
    if (seen.has(m.id)) continue;
    seen.add(m.id);
    out.push(m);
  }
  return out.slice(0, 24);
}
