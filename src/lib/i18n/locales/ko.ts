import reviews from "./ko/reviews";
import playOrders from "./ko/play-orders";
import pickerModern from "./ko/picker-modern";
import editions from "./ko/editions";
import customArtwork from "./ko/custom-artwork";
import torrentDialog from "./ko/torrent-dialog";
import warhammerUniverse from "./ko/warhammer-universe";
import floatingPlayer from "./ko/floating-player";
import mediaStart from "./ko/media-start";
import listenTogether from "./ko/listen-together";
import sportsConsent from "./ko/sports-consent";
import sportsStatistics from "./ko/sports-statistics";
import sportsApi from "./ko/sports-api";
import esportsArena from "./ko/esports-arena";
import sportsHub from "./ko/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./ko/settings-refinements";
import watching from "./ko/watching";
import ownGround from "./ko/own-ground";
import signIn from "./ko/sign-in";
import genreRails from "./ko/genre-rails";
import coverage from "./ko/coverage";
import subtitles from "./ko/subtitles";
import newStrings from "./ko/new-strings";
import catalog01 from "./ko/catalog-01";
import catalog02 from "./ko/catalog-02";
import catalog03 from "./ko/catalog-03";
import catalog04 from "./ko/catalog-04";
import catalog05 from "./ko/catalog-05";
import catalog06 from "./ko/catalog-06";
import catalog07 from "./ko/catalog-07";
import catalog08 from "./ko/catalog-08";
import catalog09 from "./ko/catalog-09";
import catalog10 from "./ko/catalog-10";
import catalog11 from "./ko/catalog-11";
import catalog12 from "./ko/catalog-12";
import catalog13 from "./ko/catalog-13";
import currentTail from "./ko/current-tail";
import plugins from "./ko/plugins";
import brands from "./ko/brands";
import bpSports from "./ko/bp-sports";
import queueBasket from "./ko/queue-basket";
import smartPicture from "./ko/smart-picture";
import windowsWords from "./ko/windows";
import liveWeb from "./ko/live-web";

import nytTv from "./ko/nyt-tv";

const ko: Record<string, string> = {
  "Show content ratings?": "콘텐츠 등급을 표시할까요?",
  "Age ratings and content notes when playback starts.":
    "재생이 시작될 때 연령 등급과 콘텐츠 안내를 표시합니다.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "번역",
  "Showing {lang}": "{lang} 표시 중",
  "Show all": "모두 표시",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

  ...coverage,
  ...subtitles,
  ...newStrings,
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
  ...currentTail,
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
  ...watching,
  ...ownGround,
  ...signIn,
  ...genreRails,
  ...usage,
};

export default ko;
import videoCast from "./ko/video-cast";
import usage from "./ko/usage";
