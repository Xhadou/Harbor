import { useEffect, useRef, useState } from "react";
import { FilmCover, LOAFING } from "@/components/film-cover";
import type { PlayerSnapshot } from "@/lib/player/bridge";
import { isLivePlaybackSrc } from "@/lib/player/live-src";
import { usePlaybackPositionGated } from "@/lib/player/playback-clock";
import type { PlayerSrc } from "@/lib/view";
import { Topbar } from "@/chrome/topbar";
import { useT } from "@/lib/i18n";
import { useActiveKid } from "@/lib/profiles";
import { resolveLogo } from "@/lib/logo";
import { useSettings } from "@/lib/settings";
import { useTitleLogo } from "@/lib/title-logo";
import { readinessScore, type EngineStats } from "@/lib/torrent/engine-stats";
import { isBundledEngineUrl, isLocalEngineUrl } from "@/lib/stremio-server";
import { useP2pPreparingStatus } from "./use-p2p-preparing-status";

function fmtSpeed(bps: number): string {
  if (bps >= 1024 ** 2) return `${(bps / 1024 ** 2).toFixed(1)} MB/s`;
  if (bps >= 1024) return `${(bps / 1024).toFixed(0)} KB/s`;
  return `${Math.round(bps)} B/s`;
}

export function CinematicPlayerLoader({
  src,
  snap,
  forceShow,
  failed,
  onCancel,
  engineStats,
  onShowingChange,
}: {
  src: PlayerSrc;
  snap: PlayerSnapshot;
  forceShow?: boolean;
  failed?: boolean;
  onCancel: () => void;
  engineStats?: EngineStats | null;
  onShowingChange?: (showing: boolean) => void;
}) {
  const t = useT();
  const kid = useActiveKid();
  const { settings } = useSettings();
  const pinnedLogo = useTitleLogo(src.meta.id);
  const [localizedLogo, setLocalizedLogo] = useState<string | undefined>();
  useEffect(() => {
    let cancelled = false;
    setLocalizedLogo(undefined);
    if (pinnedLogo) return;
    void resolveLogo(settings.tmdbKey, src.meta)
      .then((logo) => {
        if (!cancelled) setLocalizedLogo(logo);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [pinnedLogo, settings.tmdbKey, src.meta]);
  const isInfoHash =
    (isBundledEngineUrl(src.url) || isLocalEngineUrl(src.url)) && !src.url.includes("/hlsv2/");
  const isLocalEngine = isLocalEngineUrl(src.url) && !!src.streamRef?.infoHash;
  const enginePeers = engineStats
    ? engineStats.unchoked > 0
      ? engineStats.unchoked
      : engineStats.peers
    : 0;
  const engineSpeed = engineStats?.downloadSpeed ?? 0;
  const streamBytes = src.streamRef?.size ?? engineStats?.streamLen ?? null;
  const ready = isInfoHash ? readinessScore(engineStats ?? null, true) : 0;
  const heavyForP2p = isInfoHash && streamBytes != null && streamBytes > 20 * 1024 ** 3;
  const clockTick = usePlaybackPositionGated(true);
  void clockTick;
  const everPlayedRef = useRef(false);
  if (snap.firstFrameReady) {
    everPlayedRef.current = true;
  }
  const sessionKey = `${src.meta.id}::${src.episode?.season ?? ""}:${src.episode?.episode ?? ""}`;
  const lastSessionRef = useRef(sessionKey);
  if (lastSessionRef.current !== sessionKey) {
    lastSessionRef.current = sessionKey;
    everPlayedRef.current = false;
  }
  const showing =
    forceShow ||
    (!everPlayedRef.current && !failed && snap.errorCode == null && snap.status !== "ended");
  const prep = useP2pPreparingStatus({
    url: src.url,
    infoHash: src.streamRef?.infoHash ?? null,
    fileIdx: src.streamRef?.fileIdx ?? null,
    active: showing && isLocalEngine,
  });
  const ep = src.episode;
  const line = ep
    ? `S${ep.imdbSeason ?? ep.season} · E${String(ep.imdbEpisode ?? ep.episode).padStart(2, "0")}${ep.name ? ` · ${ep.name}` : ""}`
    : null;
  const stuck = isLocalEngine && prep.phase === "no-peers";
  // One line, always: that it is loafing, until there is something better to know.
  const words = () => {
    if (!isLocalEngine || prep.phase !== "slow") {
      const share = Math.round(ready);
      return share > 0 ? `${LOAFING} ${share}%` : LOAFING;
    }
    if (!kid && heavyForP2p)
      return t(
        "Heads up: this is a large file for peer-to-peer streaming, so it can take a while to start. A 1080p source or a debrid service will load faster.",
      );
    if (prep.downloadSpeed <= 0) return t("Found peers but no data yet. The torrent may be slow.");
    const from =
      enginePeers > 0
        ? ` (${enginePeers} ${enginePeers === 1 ? t("peer") : t("peers")}, ${fmtSpeed(engineSpeed)})`
        : "";
    return t("This source is slow. Try another.") + from;
  };
  return (
    <FilmCover
      waits={showing}
      // Changing channels has to be quick, and an error is no film to open into.
      leaves={everPlayedRef.current && !isLivePlaybackSrc(src) ? "opens" : "fades"}
      art={[ep?.still, src.meta.background, src.meta.poster]}
      title={{
        name: src.meta.name ?? src.title,
        logo: pinnedLogo ?? localizedLogo ?? src.meta.logo,
        line,
      }}
      words={words()}
      share={isInfoHash ? ready / 100 : undefined}
      cancel={stuck ? null : { label: t("Cancel"), press: onCancel }}
      onStands={onShowingChange}
      chrome={<Topbar connecting />}
      instead={
        stuck ? (
          <div className="flex flex-col items-center gap-2.5">
            <p className="text-[18px] font-semibold">{t("No peers found")}</p>
            <p className="text-[14px] leading-relaxed text-white/70">
              {t(
                "Couldn't connect to any peers for this torrent. It may be unreachable on your network (some ISPs and VPNs block torrent traffic).",
              )}
            </p>
            <div className="mt-2 flex items-center gap-2.5">
              <button
                onClick={onCancel}
                className="flex h-10 cursor-pointer items-center rounded-full bg-white/12 px-[22px] text-[14px] font-semibold text-white transition-colors hover:bg-white/20"
              >
                {t("Go back")}
              </button>
              <button
                onClick={prep.retry}
                className="flex h-10 cursor-pointer items-center rounded-full bg-white px-[22px] text-[14px] font-semibold text-black transition-colors hover:bg-white/85"
              >
                {t("Try again")}
              </button>
            </div>
          </div>
        ) : null
      }
    />
  );
}
