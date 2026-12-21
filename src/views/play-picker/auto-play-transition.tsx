import { useEffect, useRef, useState } from "react";
import { useLeaveSoftly } from "@/lib/soft-leave";
import { HarborLoader } from "@/components/harbor-loader";
import type { Meta } from "@/lib/cinemeta";
import { consumeRecentStubEvent } from "@/lib/dead-streams";
import { type PlayEpisode } from "@/lib/view";
import { parseKitsuId } from "@/lib/providers/kitsu";
import { splitFranchiseDisplaySeason } from "@/lib/streams/anime-identity-core";
import { LogoOrText } from "./logo-or-text";
import { useT } from "@/lib/i18n";

const P2P_SEARCHING_DELAY_MS = 6000;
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
  const backdrop = episode?.still || meta.background || meta.poster;
  const [stubNotice, setStubNotice] = useState<string | null>(null);
  const [p2pStage, setP2pStage] = useState<0 | 1 | 2>(0);
  useEffect(() => {
    const ev = consumeRecentStubEvent(8000);
    if (!ev) return;
    setStubNotice(t("Last source wasn't actually cached on your debrid yet. Trying another."));
    const timer = window.setTimeout(() => setStubNotice(null), 6000);
    return () => window.clearTimeout(timer);
  }, [t]);
  useEffect(() => {
    setP2pStage(0);
    if (!resolving || !p2p) return;
    const searchingTimer = window.setTimeout(() => setP2pStage(1), P2P_SEARCHING_DELAY_MS);
    const slowTimer = window.setTimeout(() => setP2pStage(2), P2P_SLOW_DELAY_MS);
    return () => {
      window.clearTimeout(searchingTimer);
      window.clearTimeout(slowTimer);
    };
  }, [attemptIdx, p2p, resolving]);

  const caption = download
    ? t("Preparing download")
    : waitingFor
      ? t("Waiting for {name}…", { name: waitingFor })
      : p2pStage === 2
        ? `P2P · ${t("Stream is taking a while")}`
        : p2pStage === 1
          ? `P2P · ${t("Searching sources…")}`
          : attemptIdx && attemptIdx > 0
            ? t("Trying source {n}", { n: attemptIdx + 1 })
            : t("Connecting");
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
    <main
      ref={screenRef}
      data-arrives=""
      className="harbor-connecting fixed inset-0 z-[120] overflow-hidden bg-black"
    >
      <div data-tauri-drag-region className="absolute inset-x-0 top-0 z-20 h-16" />
      {backdrop && (
        <img
          src={backdrop}
          alt=""
          aria-hidden
          className="harbor-connecting-art absolute inset-0 h-full w-full object-cover opacity-40 blur-[28px] saturate-150"
        />
      )}
      <div className="harbor-connecting-veil absolute inset-0 bg-gradient-to-b from-black/65 via-black/55 to-black/85" />
      <div className="harbor-connecting-body relative flex h-full flex-col items-center justify-center gap-7 px-8 text-center">
        <LogoOrText
          logo={meta.logo ?? null}
          fallbackText={meta.name}
          imgClass="max-h-44 w-auto max-w-[72%] animate-loader-pulse object-contain drop-shadow-[0_24px_60px_rgba(0,0,0,0.65)]"
          textClass="animate-loader-pulse font-display text-[64px] font-medium leading-[0.96] tracking-tight text-white drop-shadow-[0_18px_45px_rgba(0,0,0,0.7)]"
        />
        {episode && epLabel && (
          <p className="text-[12.5px] font-semibold uppercase tracking-[0.32em] text-white/70">
            {epLabel}
            {episode.name ? ` · ${episode.name}` : ""}
          </p>
        )}
        <HarborLoader size="md" caption={caption} />
        {waitingFor && !download && (
          <p className="max-w-md text-[13px] leading-relaxed text-white/60" role="status">
            {t("Keeping the source you were watching.")}
          </p>
        )}
        {p2pStage === 2 && !download && (
          <p className="max-w-md text-[13px] leading-relaxed text-white/60" role="status">
            {t("This source is slow. Try another.")}
          </p>
        )}
        {stubNotice && (
          <p className="max-w-md text-[13px] leading-relaxed text-amber-200/80">{stubNotice}</p>
        )}
      </div>
      <button
        onClick={onCancel}
        className="harbor-connecting-btn absolute bottom-10 left-1/2 z-10 flex h-11 -translate-x-1/2 cursor-pointer items-center gap-2 rounded-full bg-[#34343b] px-6 text-[13.5px] font-medium text-white/85 transition-colors hover:bg-[#41414a]"
      >
        <svg width="14" height="14" viewBox="0 0 14 14" fill="none" aria-hidden>
          <path
            d="M3.5 3.5l7 7M10.5 3.5l-7 7"
            stroke="currentColor"
            strokeWidth="1.7"
            strokeLinecap="round"
          />
        </svg>
        {p2pStage === 2 && !download ? t("Choose another source") : t("Cancel")}
      </button>
    </main>
  );
}
