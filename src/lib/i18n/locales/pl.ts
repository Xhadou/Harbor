import reviews from "./pl/reviews";
import playOrders from "./pl/play-orders";
import pickerModern from "./pl/picker-modern";
import editions from "./pl/editions";
import customArtwork from "./pl/custom-artwork";
import torrentDialog from "./pl/torrent-dialog";
import warhammerUniverse from "./pl/warhammer-universe";
import floatingPlayer from "./pl/floating-player";
import mediaStart from "./pl/media-start";
import listenTogether from "./pl/listen-together";
import sportsConsent from "./pl/sports-consent";
import sportsStatistics from "./pl/sports-statistics";
import sportsApi from "./pl/sports-api";
import esportsArena from "./pl/esports-arena";
import sportsHub from "./pl/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./pl/settings-refinements";
import watching from "./pl/watching";
import ownGround from "./pl/own-ground";
import signIn from "./pl/sign-in";
import genreRails from "./pl/genre-rails";
import catalog01 from "./pl/catalog-01";
import catalog02 from "./pl/catalog-02";
import catalog03 from "./pl/catalog-03";
import catalog04 from "./pl/catalog-04";
import catalog05 from "./pl/catalog-05";
import catalog06 from "./pl/catalog-06";
import catalog07 from "./pl/catalog-07";
import catalog08 from "./pl/catalog-08";
import catalog09 from "./pl/catalog-09";
import catalog10 from "./pl/catalog-10";
import catalog11 from "./pl/catalog-11";
import catalog12 from "./pl/catalog-12";
import catalog13 from "./pl/catalog-13";
import catalog14 from "./pl/catalog-14";
import catalog15 from "./pl/catalog-15";
import catalog16 from "./pl/catalog-16";
import coverage from "./pl/coverage";
import subtitles from "./pl/subtitles";
import plurals from "./pl/plurals";
import plugins from "./pl/plugins";
import brands from "./pl/brands";
import bpSports from "./pl/bp-sports";
import queueBasket from "./pl/queue-basket";
import smartPicture from "./pl/smart-picture";
import windowsWords from "./pl/windows";
import liveWeb from "./pl/live-web";
import newStrings from "./pl/new-strings";

import nytTv from "./pl/nyt-tv";

const pl: Record<string, string> = {
  "Show content ratings?": "Pokazywać klasyfikację treści?",
  "Age ratings and content notes when playback starts.":
    "Ograniczenia wiekowe i informacje o treści na początku odtwarzania.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Tłumaczenia",
  "Showing {lang}": "Wyświetlanie: {lang}",
  "Show all": "Pokaż wszystkie",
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
  ...catalog13,
  ...catalog14,
  ...catalog15,
  ...catalog16,
  ...coverage,
  ...subtitles,
  ...plurals,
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

export default pl;
import videoCast from "./pl/video-cast";
import usage from "./pl/usage";
