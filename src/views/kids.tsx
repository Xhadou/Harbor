import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { BackToTop } from "@/components/back-to-top";
import { CatalogRows } from "@/components/catalog/catalog-rows";
import { CinemaHero } from "@/components/cinema-hero";
import { MacPageHero } from "@/components/mac-page-hero";
import { ScrollRootContext } from "@/components/row";
import { topMovies, type Meta } from "@/lib/cinemeta";
import { recentlyPlayed } from "@/lib/playback-history";
import { useT } from "@/lib/i18n";
import { listPager } from "@/lib/list-pager";
import { DEFAULT_KID, useActiveKid } from "@/lib/profiles";
import { closeKidsPlay, useKidsPlayOpen } from "@/lib/kids-play";
import { resetPageRows } from "@/lib/page-rows";
import { isHarborDesktop } from "@/lib/platform";
import { useSettings } from "@/lib/settings";
import { useScrollMemory } from "@/lib/view";
import { KidsContinue } from "./kids/kids-continue";
import { dropUnreleased, dropUnsafeCinemetaKids, dropUnsafeGenres } from "./kids/kids-filter";
import { KidsPlay } from "./kids/play/play-page";
import { buildKidsHero, kidsSpecs } from "./kids/kids-specs";

const MAX_PER_ROW = 120;

// A child gets the page as it is made: rows that could be hidden here had nobody to bring them back.
const AS_BUILT = resetPageRows();
const keepAsBuilt = () => {};

type KidsRow = {
  key: string;
  title: string;
  metas: Meta[];
  page: number;
  hasMore: boolean;
  fetcher?: (page: number) => Promise<Meta[]>;
};

export function Kids({ active = true }: { active?: boolean }) {
  const t = useT();
  const { settings } = useSettings();
  const age = useActiveKid()?.age ?? DEFAULT_KID.age;
  const [hero, setHero] = useState<Meta[]>([]);
  const [rows, setRows] = useState<KidsRow[]>([]);
  const playOpen = useKidsPlayOpen();
  const rowsRef = useRef<KidsRow[]>([]);
  const loadingRef = useRef<Set<string>>(new Set());
  const scrollRef = useRef<HTMLElement>(null);
  const [scrollEl, setScrollEl] = useState<HTMLElement | null>(null);

  useEffect(() => {
    rowsRef.current = rows;
  }, [rows]);

  useScrollMemory("kids", scrollRef, active);

  // Another profile, or this one later, starts on the page itself.
  useEffect(() => closeKidsPlay, []);

  const scrollCb = useCallback((el: HTMLElement | null) => {
    (scrollRef as { current: HTMLElement | null }).current = el;
    setScrollEl(el);
  }, []);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      const seen = recentlyPlayed();
      if (settings.tmdbKey) {
        const heroPool = await buildKidsHero(settings.tmdbKey, seen, age).catch(() => [] as Meta[]);
        if (cancelled) return;
        setHero(dropUnsafeGenres(dropUnreleased(heroPool)));
        const specs = kidsSpecs(settings.tmdbKey, age);
        const firstPages = await Promise.all(
          specs.map((s) => s.fetcher(1).catch(() => [] as Meta[])),
        );
        if (cancelled) return;
        const built: KidsRow[] = specs
          .map((spec, i) => ({
            key: spec.key,
            title: spec.title,
            metas: firstPages[i],
            page: 1,
            hasMore: firstPages[i].length >= 14,
            fetcher: spec.fetcher,
          }))
          .filter((r) => r.metas.length > 0);
        setRows(built);
      } else {
        const [animation, family] = await Promise.all(
          ["Animation", "Family"].map((genre) =>
            topMovies(genre)
              .then(dropUnreleased)
              .then(dropUnsafeCinemetaKids)
              .catch(() => [] as Meta[]),
          ),
        );
        if (cancelled) return;
        // Nothing here says what a title is rated, so the big picture keeps to ones people know.
        setHero(animation.filter((m) => m.background && Number(m.imdbRating) >= 6).slice(0, 5));
        setRows(
          [
            { key: "cinemeta-animation", title: "Animated Movies", metas: animation },
            { key: "cinemeta-family", title: "Family Movies", metas: family },
          ].map((row) => ({
            ...row,
            page: 1,
            hasMore: false,
            fetcher: listPager(row.metas),
          })),
        );
      }
    })().catch(console.error);
    return () => {
      cancelled = true;
    };
  }, [settings.tmdbKey, age]);

  const loadMore = useCallback((rowKey: string) => {
    if (loadingRef.current.has(rowKey)) return;
    const row = rowsRef.current.find((r) => r.key === rowKey);
    if (!row || !row.fetcher || !row.hasMore || row.metas.length >= MAX_PER_ROW) return;
    loadingRef.current.add(rowKey);
    const next = row.page + 1;
    row
      .fetcher(next)
      .then((more) => {
        setRows((rs) =>
          rs.map((r) => {
            if (r.key !== rowKey) return r;
            const ids = new Set(r.metas.map((m) => m.id));
            const fresh = more.filter((m) => !ids.has(m.id));
            const combined = [...r.metas, ...fresh];
            const reachedCap = combined.length >= MAX_PER_ROW;
            return {
              ...r,
              metas: reachedCap ? combined.slice(0, MAX_PER_ROW) : combined,
              page: next,
              hasMore: !reachedCap && more.length > 0,
            };
          }),
        );
      })
      .catch(() => {})
      .finally(() => {
        loadingRef.current.delete(rowKey);
      });
  }, []);

  const restRows = useMemo(() => {
    const seen = new Set<string>();
    for (const m of hero) seen.add(m.id);
    return rows
      .map((r) => {
        const dedupedMetas = dropUnsafeGenres(dropUnreleased(r.metas)).filter((m) => {
          if (seen.has(m.id)) return false;
          seen.add(m.id);
          return true;
        });
        return { ...r, metas: dedupedMetas };
      })
      .filter((r) => r.metas.length >= 4);
  }, [rows, hero]);

  const mac = isHarborDesktop();

  return (
    <div className="relative h-full">
      <main
        ref={scrollCb}
        data-mac-bleed
        className="relative h-full overflow-y-auto overflow-x-hidden bg-canvas"
      >
        <ScrollRootContext.Provider value={scrollEl}>
          {!mac && <CinemaHero slides={hero} eyebrow={t("Just for kids")} />}
          <div className="over-sunk-picture mac-pad relative flex w-full flex-col gap-12 px-12 pb-32 pt-12">
            {mac && <MacPageHero metas={hero} pull="-mt-12" />}
            <KidsContinue />
            <CatalogRows
              rows={restRows}
              editMode={false}
              custom={AS_BUILT}
              onPersist={keepAsBuilt}
              scrollPrefix="kids"
              onLoadMore={loadMore}
              kids
            />
          </div>
          <BackToTop scrollRef={scrollRef} />
        </ScrollRootContext.Provider>
      </main>
      {playOpen && <KidsPlay active={active} onClose={closeKidsPlay} />}
    </div>
  );
}
