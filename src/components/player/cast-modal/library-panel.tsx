import { SoftSwap } from "@/components/soft-swap";
import { useEffect, useRef, useState } from "react";
import { useT } from "@/lib/i18n";
import { useAnilist } from "@/lib/anilist/provider";
import { useLetterboxd } from "@/lib/stremboxd/provider";
import { useMal } from "@/lib/mal/provider";
import { useSimkl } from "@/lib/simkl/provider";
import { useTrakt } from "@/lib/trakt/provider";
import { AnilistTab } from "@/views/library/anilist-tab";
import { HistoryTab } from "@/views/library/history-tab";
import { LetterboxdTab } from "@/views/library/letterboxd-tab";
import { LocalTab } from "@/views/library/local-tab";
import { MalTab } from "@/views/library/mal-tab";
import { SimklTab } from "@/views/library/simkl-tab";
import { TabBtn, type Tab } from "@/views/library/shared";
import { TraktTab } from "@/views/library/trakt-tab";
import { adoptWatchlistTab, WatchlistTab } from "@/views/library/watchlist-tab";

const TAB_KEY = "harbor.library.tab";

function readSavedTab(): Tab {
  try {
    const v = adoptWatchlistTab(localStorage.getItem(TAB_KEY));
    const known: Tab[] = [
      "library",
      "history",
      "local",
      "trakt",
      "anilist",
      "simkl",
      "letterboxd",
      "mal",
    ];
    if (v && (known as string[]).includes(v)) return v as Tab;
  } catch {}
  return "library";
}

export function LibraryPanel() {
  const t = useT();
  const [tab, setTab] = useState<Tab>(readSavedTab);
  // This panel renders a subset of the library tabs, so readSavedTab falls back to "library" for a
  // tab it cannot show (torbox, media-servers). Persisting that fallback would overwrite the tab
  // the full Library view saved, so only write back a value that actually changed here.
  const savedTab = useRef(tab);
  const { isConnected: traktConnected } = useTrakt();
  const { isConnected: anilistConnected } = useAnilist();
  const { isConnected: malConnected } = useMal();
  const { isConnected: simklConnected } = useSimkl();
  const lb = useLetterboxd();

  useEffect(() => {
    if (tab === savedTab.current) return;
    try {
      localStorage.setItem(TAB_KEY, tab);
    } catch {}
  }, [tab]);

  useEffect(() => {
    if (tab === "trakt" && !traktConnected) setTab("library");
    else if (tab === "anilist" && !anilistConnected) setTab("library");
    else if (tab === "simkl" && !simklConnected) setTab("library");
    else if (tab === "letterboxd" && lb.ready && !lb.isConnected) setTab("library");
    else if (tab === "mal" && !malConnected) setTab("library");
  }, [
    tab,
    traktConnected,
    anilistConnected,
    simklConnected,
    malConnected,
    lb.ready,
    lb.isConnected,
  ]);

  return (
    <div className="flex flex-col gap-5 px-5 pb-8">
      <div className="flex flex-wrap items-center gap-1.5">
        <TabBtn active={tab === "library"} onClick={() => setTab("library")}>
          {t("Library")}
        </TabBtn>
        <TabBtn active={tab === "history"} onClick={() => setTab("history")}>
          {t("History")}
        </TabBtn>
        <TabBtn active={tab === "local"} onClick={() => setTab("local")}>
          {t("Local")}
        </TabBtn>
        {traktConnected && (
          <TabBtn active={tab === "trakt"} onClick={() => setTab("trakt")}>
            Trakt
          </TabBtn>
        )}
        {anilistConnected && (
          <TabBtn active={tab === "anilist"} onClick={() => setTab("anilist")}>
            AniList
          </TabBtn>
        )}
        {malConnected && (
          <TabBtn active={tab === "mal"} onClick={() => setTab("mal")}>
            MyAnimeList
          </TabBtn>
        )}
        {simklConnected && (
          <TabBtn active={tab === "simkl"} onClick={() => setTab("simkl")}>
            Simkl
          </TabBtn>
        )}
        {lb.isConnected && (
          <TabBtn active={tab === "letterboxd"} onClick={() => setTab("letterboxd")}>
            Letterboxd
          </TabBtn>
        )}
      </div>

      <SoftSwap swapKey={tab} className="flex flex-col">
        {tab === "library" && <WatchlistTab />}
        {tab === "history" && <HistoryTab />}
        {tab === "local" && <LocalTab />}
        {tab === "trakt" && traktConnected && <TraktTab />}
        {tab === "anilist" && anilistConnected && <AnilistTab />}
        {tab === "simkl" && simklConnected && <SimklTab />}
        {tab === "letterboxd" && lb.isConnected && <LetterboxdTab />}
        {tab === "mal" && malConnected && <MalTab />}
      </SoftSwap>
    </div>
  );
}
