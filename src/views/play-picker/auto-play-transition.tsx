import { useEffect, useRef, useState } from "react";
import { FilmCover, LOAFING } from "@/components/film-cover";
import { useLeaveSoftly } from "@/lib/soft-leave";
import type { Meta } from "@/lib/cinemeta";
import { consumeRecentStubEvent } from "@/lib/dead-streams";
import { type PlayEpisode } from "@/lib/view";
import { parseKitsuId } from "@/lib/providers/kitsu";
import { splitFranchiseDisplaySeason } from "@/lib/streams/anime-identity-core";
import { useT } from "@/lib/i18n";

const P2P_SLOW_DELAY_MS = 25000;

export function AutoPlayTransition({
  meta,
  episode,
  resolving,
  p2p = false,
  attemptIdx,
  onCancel,
  download = false,
  waitingFor = null,
}: {
  meta: Meta;
  episode?: PlayEpisode;
  resolving: boolean;
  p2p?: boolean;
  attemptIdx?: number;
  onCancel: () => void;
  download?: boolean;
  waitingFor?: string | null;
}) {
  const t = useT();
  const [stubNotice, setStubNotice] = useState<string | null>(null);
  const [slow, setSlow] = useState(false);
  useEffect(() => {
    const ev = consumeRecentStubEvent(8000);
    if (!ev) return;
    setStubNotice(t("Last source wasn't actually cached on your debrid yet. Trying another."));
    const timer = window.setTimeout(() => setStubNotice(null), 6000);
    return () => window.clearTimeout(timer);
  }, [t]);
  useEffect(() => {
    setSlow(false);
    if (!resolving || !p2p) return;
    const timer = window.setTimeout(() => setSlow(true), P2P_SLOW_DELAY_MS);
    return () => window.clearTimeout(timer);
  }, [attemptIdx, p2p, resolving]);

  // One line, always: that it is loafing, until there is something better to know.
  const words = download
    ? t("Preparing download")
    : (stubNotice ??
      (slow
        ? t("This source is slow. Try another.")
        : waitingFor
          ? t("Waiting for {name}…", { name: waitingFor })
          : attemptIdx && attemptIdx > 0
            ? t("Trying source {n}", { n: attemptIdx + 1 })
            : LOAFING));
  const partSeason =
    episode != null
      ? splitFranchiseDisplaySeason(
          parseKitsuId(episode.kitsuStreamId ?? "") ?? parseKitsuId(meta.id),
        )
      : null;
  const epLabel =
    episode != null
      ? partSeason != null
        ? `S${partSeason} · E${String(episode.episode).padStart(2, "0")}`
        : `S${episode.imdbSeason ?? episode.season} · E${String(episode.imdbEpisode ?? episode.episode).padStart(2, "0")}`
      : null;
  const screenRef = useRef<HTMLElement>(null);
  useLeaveSoftly(screenRef);
  return (
    <main ref={screenRef} data-arrives="" className="fixed inset-0 z-[120]">
      <FilmCover
        waits
        art={[episode?.still, meta.background, meta.poster]}
        title={{
          name: meta.name,
          logo: meta.logo,
          line: epLabel && `${epLabel}${episode?.name ? ` · ${episode.name}` : ""}`,
        }}
        words={words}
        cancel={{
          label: slow && !download ? t("Choose another source") : t("Cancel"),
          press: onCancel,
        }}
      />
      <div data-tauri-drag-region className="absolute inset-x-0 top-0 h-16" />
    </main>
  );
}
