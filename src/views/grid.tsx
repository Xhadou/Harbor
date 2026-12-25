import { useEffect, useRef, useState } from "react";
import { BackToTop } from "@/components/back-to-top";
import { PickCard } from "@/components/pick-card";
import { TV_CARD_MIN } from "@/components/row";
import type { Meta } from "@/lib/cinemeta";
import { useT } from "@/lib/i18n";
import { useActiveKid } from "@/lib/profiles";
import { useSettings } from "@/lib/settings";
import { isHarborDesktop } from "@/lib/platform";
import { useScrollMemory, type GridSpec } from "@/lib/view";

const PAGE_CAP = 40;

export function GridView({ grid }: { grid: GridSpec }) {
  const { settings } = useSettings();
  const t = useT();
  const scrollRef = useRef<HTMLElement>(null);
  const sentinelRef = useRef<HTMLDivElement>(null);
  const [metas, setMetas] = useState<Meta[]>(grid.initial ?? []);
  const initialPage = grid.initialPage ?? (grid.initial?.length ? 1 : 0);
  const [page, setPage] = useState(initialPage);
  const [done, setDone] = useState(initialPage >= PAGE_CAP);
  // Preview seeds are not complete pages. Provider offsets count raw results,
  // including duplicates, rather than the number of visible cards.
  const loadedRef = useRef(initialPage === 0 ? 0 : (grid.initial?.length ?? 0));
  const loadingRef = useRef(false);
  useScrollMemory(`grid:${grid.title}`, scrollRef);

  useEffect(() => {
    if (done) return;
    const el = sentinelRef.current;
    if (!el) return;
    const io = new IntersectionObserver(
      (entries) => {
        if (!entries[0]?.isIntersecting || loadingRef.current) return;
        loadingRef.current = true;
        const next = page + 1;
        grid
          .fetcher(next, loadedRef.current)
          .then((batch) => {
            setPage(next);
            loadedRef.current += batch.length;
            if (batch.length === 0 || next >= PAGE_CAP) setDone(true);
            const seen = new Set(metas.map((m) => m.id));
            const fresh = batch.filter((m) => {
              if (seen.has(m.id)) return false;
              seen.add(m.id);
              return true;
            });
            if (fresh.length > 0) setMetas((prev) => [...prev, ...fresh]);
          })
          .catch(() => setDone(true))
          .finally(() => {
            loadingRef.current = false;
          });
      },
      { rootMargin: "900px 0px" },
    );
    io.observe(el);
    return () => io.disconnect();
  }, [grid, page, done, metas]);

  const kids = useActiveKid() !== null;

  const body = (
    <>
      <div
        className="grid gap-x-4 gap-y-8"
        style={{
          // macOS: posters here are the size they are in the row this grid was opened from.
          gridTemplateColumns: `repeat(auto-fill, minmax(${
            settings.rowCardStyle === "tv" && !kids ? TV_CARD_MIN : isHarborDesktop() ? 168 : 150
          }px, 1fr))`,
        }}
      >
        {metas.map((m, i) => (
          <PickCard key={`${m.id}-${i}`} meta={m} kids={kids} />
        ))}
      </div>
      {!done && <div ref={sentinelRef} className="h-24" />}
      {done && metas.length === 0 && (
        <p className="py-20 text-center text-[14px] text-ink-subtle">{t("Nothing here yet.")}</p>
      )}
    </>
  );

  return (
    <main ref={scrollRef} className="absolute inset-0 z-30 overflow-y-auto bg-canvas">
      <div className="flex w-full flex-col gap-8 px-12 pb-24 pt-24">
        <div className="flex items-center gap-4">
          <h1 className="mac-page-title font-display text-[30px] font-medium leading-none tracking-tight text-ink">
            {grid.title}
          </h1>
          <span className="text-[14px] text-ink-subtle">
            {metas.length} {metas.length === 1 ? t("title") : t("titles")}
          </span>
        </div>
        {body}
      </div>
      <BackToTop scrollRef={scrollRef} />
    </main>
  );
}
