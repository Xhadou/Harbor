import reviews from "./it/reviews";
import playOrders from "./it/play-orders";
import customArtwork from "./it/custom-artwork";
import torrentDialog from "./it/torrent-dialog";
import warhammerUniverse from "./it/warhammer-universe";
import floatingPlayer from "./it/floating-player";
import mediaStart from "./it/media-start";
import spooktober from "./it/spooktober";
import listenTogether from "./it/listen-together";
import music from "./it/music";
import sportsConsent from "./it/sports-consent";
import sportsStatistics from "./it/sports-statistics";
import sportsApi from "./it/sports-api";
import esportsArena from "./it/esports-arena";
import sportsHub from "./it/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import ebookSources from "./it/ebook-sources";
import settingsRefinements from "./it/settings-refinements";
import catalog01 from "./it/catalog-01";
import catalog02 from "./it/catalog-02";
import catalog03 from "./it/catalog-03";
import catalog04 from "./it/catalog-04";
import catalog05 from "./it/catalog-05";
import catalog06 from "./it/catalog-06";
import catalog07 from "./it/catalog-07";
import catalog08 from "./it/catalog-08";
import catalog09 from "./it/catalog-09";
import catalog10 from "./it/catalog-10";
import catalog11 from "./it/catalog-11";
import catalog12 from "./it/catalog-12";
import coverage from "./it/coverage";
import subtitles from "./it/subtitles";
import plugins from "./it/plugins";
import brands from "./it/brands";
import bpSports from "./it/bp-sports";
import queueBasket from "./it/queue-basket";
import liveWeb from "./it/live-web";

import nytTv from "./it/nyt-tv";

const it: Record<string, string> = {
  "collections.feed.more": "Carica altre raccolte",
  "collections.feed.error": "Impossibile caricare le raccolte. Riprova.",
  "Show content ratings?": "Mostrare le classificazioni dei contenuti?",
  "Age ratings and content notes when playback starts.":
    "Classificazioni per età e avvisi all’avvio della riproduzione.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Traduzioni",
  "Translating…": "Traduzione in corso…",
  "Showing {lang}": "Visualizzazione: {lang}",
  "Show all": "Mostra tutto",
  ...warhammerUniverse,
  ...mediaStart,
  ...spooktober,
  ...videoCast,
  ...music,
  ...contextActionsFallback,

  ...ebookSources,
  ...catalog01,
  ...catalog02,
  ...catalog03,
  ...catalog04,
  ...catalog05,
  ...catalog06,
  ...catalog07,
  ...catalog08,
  ...catalog09,
  ...catalog10,
  ...catalog11,
  ...catalog12,
  ...coverage,
  ...subtitles,
  ...settingsRefinements,
  ...plugins,
  ...brands,
  ...sportsHub,
  ...sportsConsent,
  ...sportsStatistics,
  ...sportsApi,
  ...esportsArena,
  ...bpSports,
  ...listenTogether,
  ...nytTv,
  ...customArtwork,
  ...playOrders,
  ...reviews,
  ...queueBasket,
  ...liveWeb,
};

export default it;
import videoCast from "./it/video-cast";
