import reviews from "./it/reviews";
import playOrders from "./it/play-orders";
import pickerModern from "./it/picker-modern";
import editions from "./it/editions";
import customArtwork from "./it/custom-artwork";
import torrentDialog from "./it/torrent-dialog";
import warhammerUniverse from "./it/warhammer-universe";
import floatingPlayer from "./it/floating-player";
import mediaStart from "./it/media-start";
import listenTogether from "./it/listen-together";
import sportsConsent from "./it/sports-consent";
import sportsStatistics from "./it/sports-statistics";
import sportsApi from "./it/sports-api";
import esportsArena from "./it/esports-arena";
import sportsHub from "./it/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./it/settings-refinements";
import watching from "./it/watching";
import ownGround from "./it/own-ground";
import signIn from "./it/sign-in";
import genreRails from "./it/genre-rails";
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
import smartPicture from "./it/smart-picture";
import windowsWords from "./it/windows";
import liveWeb from "./it/live-web";
import newStrings from "./it/new-strings";

import nytTv from "./it/nyt-tv";

const it: Record<string, string> = {
  "Show content ratings?": "Mostrare le classificazioni dei contenuti?",
  "Age ratings and content notes when playback starts.":
    "Classificazioni per età e avvisi all’avvio della riproduzione.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Traduzioni",
  "Showing {lang}": "Visualizzazione: {lang}",
  "Show all": "Mostra tutto",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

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
  ...pickerModern,
  ...editions,
  ...reviews,
  ...queueBasket,
  ...smartPicture,
  ...windowsWords,
  ...liveWeb,
  ...newStrings,
  ...watching,
  ...ownGround,
  ...signIn,
  ...genreRails,
  ...usage,
};

export default it;
import videoCast from "./it/video-cast";
import usage from "./it/usage";
