import reviews from "./hi/reviews";
import playOrders from "./hi/play-orders";
import pickerModern from "./hi/picker-modern";
import editions from "./hi/editions";
import customArtwork from "./hi/custom-artwork";
import torrentDialog from "./hi/torrent-dialog";
import warhammerUniverse from "./hi/warhammer-universe";
import floatingPlayer from "./hi/floating-player";
import mediaStart from "./hi/media-start";
import listenTogether from "./hi/listen-together";
import sportsConsent from "./hi/sports-consent";
import sportsStatistics from "./hi/sports-statistics";
import sportsApi from "./hi/sports-api";
import esportsArena from "./hi/esports-arena";
import sportsHub from "./hi/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./hi/settings-refinements";
import watching from "./hi/watching";
import ownGround from "./hi/own-ground";
import signIn from "./hi/sign-in";
import genreRails from "./hi/genre-rails";
import catalogSymbols from "./hi/catalog-symbols";
import catalogAC from "./hi/catalog-a-c";
import catalogDF from "./hi/catalog-d-f";
import catalogGI from "./hi/catalog-g-i";
import catalogJL from "./hi/catalog-j-l";
import catalogMO from "./hi/catalog-m-o";
import catalogPR from "./hi/catalog-p-r";
import catalogSU from "./hi/catalog-s-u";
import catalogVZ from "./hi/catalog-v-z";
import coverage from "./hi/coverage";
import subtitles from "./hi/subtitles";
import plugins from "./hi/plugins";
import brands from "./hi/brands";
import bpSports from "./hi/bp-sports";
import queueBasket from "./hi/queue-basket";
import smartPicture from "./hi/smart-picture";
import windowsWords from "./hi/windows";
import liveWeb from "./hi/live-web";

import nytTv from "./hi/nyt-tv";

const hi: Record<string, string> = {
  "Show content ratings?": "कॉन्टेंट की रेटिंग दिखाएँ?",
  "Age ratings and content notes when playback starts.":
    "प्लेबैक शुरू होने पर उम्र की रेटिंग और कॉन्टेंट की जानकारी।",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "अनुवाद",
  "Showing {lang}": "{lang} दिखाया जा रहा है",
  "Show all": "सभी दिखाएँ",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

  ...catalogSymbols,
  ...catalogAC,
  ...catalogDF,
  ...catalogGI,
  ...catalogJL,
  ...catalogMO,
  ...catalogPR,
  ...catalogSU,
  ...catalogVZ,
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

export default hi;
import videoCast from "./hi/video-cast";
import newStrings from "./hi/new-strings";
import usage from "./hi/usage";
