import { SoftDiv } from "@/components/soft-swap";
import { lazy, Suspense, useState } from "react";
import anilistLogo from "@/assets/anilist.png";
import malLogo from "@/assets/mal.png";
import simklLogo from "@/assets/simkl.png";
import traktLogo from "@/assets/trakt.png";
import letterboxdLogo from "@/assets/addon-logos/letterboxd.png";
import publicmetadbLogo from "@/assets/publicmetadb.svg";
import { useAnilist } from "@/lib/anilist/provider";
import { useMal } from "@/lib/mal/provider";
import { useSimkl } from "@/lib/simkl/provider";
import { useTrakt } from "@/lib/trakt/provider";
import { usePublicMetaDb } from "@/lib/publicmetadb/provider";
import { useLetterboxd } from "@/lib/stremboxd/provider";
import { useT } from "@/lib/i18n";
import { ROW_DESC } from "./kit";
import { consumeTracker } from "./tracker-request";
import { useSubTabs } from "./sub-tabs";
import { CredentialSource } from "./shared";
import { useCredentialSource } from "@/lib/profile-sync/use-credential-source";

const TraktPanel = lazy(() => import("./trakt-panel").then((m) => ({ default: m.TraktPanel })));
const AnilistPanel = lazy(() =>
  import("./anilist-panel").then((m) => ({ default: m.AnilistPanel })),
);
const MalPanel = lazy(() => import("./mal-panel").then((m) => ({ default: m.MalPanel })));
const SimklPanel = lazy(() => import("./simkl-panel").then((m) => ({ default: m.SimklPanel })));
const LetterboxdPanel = lazy(() =>
  import("./letterboxd-panel").then((m) => ({ default: m.LetterboxdPanel })),
);
const PublicMetaDbPanel = lazy(() =>
  import("./publicmetadb-panel").then((m) => ({ default: m.PublicMetaDbPanel })),
);

type TrackerId = "trakt" | "simkl" | "anilist" | "mal" | "letterboxd" | "publicmetadb";

/** The sign-in each tracker is stored as (account-signins.ts). Letterboxd is an addon, not one. */
const SIGNIN: Record<Exclude<TrackerId, "letterboxd">, string> = {
  trakt: "harbor.trakt.session.v1",
  simkl: "harbor.simkl.session.v1",
  anilist: "harbor.anilist.session.v1",
  mal: "harbor.mal.session.v1",
  publicmetadb: "harbor.publicmetadb.session.v1",
};

/**
 * A profile other than the primary picks the primary's connection or its own. Using the
 * primary's, the tracker's own panel stays hidden: its Disconnect would sign the primary out.
 */
function TrackerSource({ id, children }: { id: keyof typeof SIGNIN; children: React.ReactNode }) {
  const c = useCredentialSource(SIGNIN[id]);
  return (
    <>
      <CredentialSource item={SIGNIN[id]} kind="signin" />
      {c?.source !== "primary" && children}
    </>
  );
}

const TRACKERS: Array<{ id: TrackerId; name: string; logo: string; blurb: string }> = [
  {
    id: "trakt",
    name: "Trakt",
    logo: traktLogo,
    blurb: "Scrobbles what you play, syncs your watchlist, and powers recommendations.",
  },
  {
    id: "simkl",
    name: "Simkl",
    logo: simklLogo,
    blurb: "Marks finished shows as watched and keeps plan-to-watch in step across apps.",
  },
  {
    id: "anilist",
    name: "AniList",
    logo: anilistLogo,
    blurb: "Shows your anime lists as rails and keeps episode progress up to date.",
  },
  {
    id: "mal",
    name: "MyAnimeList",
    logo: malLogo,
    blurb: "Syncs anime progress and lets you browse your MAL list inside Loaf.",
  },
  {
    id: "letterboxd",
    name: "Letterboxd",
    logo: letterboxdLogo,
    blurb: "Your watchlist and lists, as an addon from stremboxd.com.",
  },
  {
    id: "publicmetadb",
    name: "PublicMetaDB",
    logo: publicmetadbLogo,
    blurb: "Scrobbles playback progress, resume points, and syncs watch history.",
  },
];

export function TrackersPanel() {
  const t = useT();
  const [active, setActive] = useState<TrackerId>(() => {
    const req = consumeTracker();
    return (TRACKERS.some((s) => s.id === req) ? req : "trakt") as TrackerId;
  });
  const letterboxd = useLetterboxd();
  const trakt = useTrakt();
  const simkl = useSimkl();
  const anilist = useAnilist();
  const mal = useMal();
  const publicmetadb = usePublicMetaDb();
  const connected: Record<TrackerId, boolean> = {
    trakt: trakt.isConnected,
    simkl: simkl.isConnected,
    anilist: anilist.isConnected,
    mal: mal.isConnected,
    letterboxd: letterboxd.isConnected,
    publicmetadb: publicmetadb.isConnected,
  };
  const total = TRACKERS.filter((s) => connected[s.id]).length;

  useSubTabs(
    TRACKERS.map((s) => ({ id: s.id, label: s.name, icon: s.logo, dot: connected[s.id] })),
    active,
    (id) => setActive(id as TrackerId),
  );

  return (
    <>
      {total > 0 && (
        <p className={`mb-5 flex items-center gap-2.5 tabular-nums ${ROW_DESC}`}>
          <span className="h-2 w-2 shrink-0 rounded-full bg-success" />
          {t("{n} of {total} connected", { n: total, total: TRACKERS.length })}
        </p>
      )}

      <SoftDiv key={active} className="harbor-cascade flex flex-col gap-10">
        <Suspense
          fallback={
            <div className="h-40 rounded-[10px] bg-elevated" aria-label={t("Loading settings")} />
          }
        >
          {active === "letterboxd" ? (
            <LetterboxdPanel />
          ) : (
            <TrackerSource id={active}>
              {active === "trakt" && <TraktPanel />}
              {active === "simkl" && <SimklPanel />}
              {active === "anilist" && <AnilistPanel />}
              {active === "mal" && <MalPanel />}
              {active === "publicmetadb" && <PublicMetaDbPanel />}
            </TrackerSource>
          )}
        </Suspense>
      </SoftDiv>
    </>
  );
}
