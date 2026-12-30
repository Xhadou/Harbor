import reviews from "./ar/reviews";
import playOrders from "./ar/play-orders";
import pickerModern from "./ar/picker-modern";
import editions from "./ar/editions";
import customArtwork from "./ar/custom-artwork";
import torrentDialog from "./ar/torrent-dialog";
import warhammerUniverse from "./ar/warhammer-universe";
import floatingPlayer from "./ar/floating-player";
import mediaStart from "./ar/media-start";
import listenTogether from "./ar/listen-together";
import sportsConsent from "./ar/sports-consent";
import sportsStatistics from "./ar/sports-statistics";
import sportsApi from "./ar/sports-api";
import esportsArena from "./ar/esports-arena";
import sportsHub from "./ar/sports-hub";
import bpSports from "./ar/bp-sports";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./ar/settings-refinements";
import watching from "./ar/watching";
import ownGround from "./ar/own-ground";
import signIn from "./ar/sign-in";
import genreRails from "./ar/genre-rails";
import uiFallback from "./ui-fallback";
import updateChannel from "./ar/update-channel";
import coverage from "./ar/coverage";
import subtitles from "./ar/subtitles";
import settingsFill from "./ar/settings-fill";
import profileFill from "./ar/profile-fill";
import appFill from "./ar/app-fill";
import used from "./ar/used";
import sweep from "./ar/sweep";
import newStrings from "./ar/new-strings";
import wired from "./ar/wired";

import chrome from "./ar/chrome";
import common from "./ar/common";
import catalog from "./ar/catalog";
import detail from "./ar/detail";
import player from "./ar/player";
import live from "./ar/live";
import settings from "./ar/settings";
import library from "./ar/library";
import carriedOver from "./ar/carried-over";
import sync from "./ar/sync";
import lists from "./ar/lists";
import downloads from "./ar/downloads";
import together from "./ar/together";
import rails from "./ar/rails";
import masthead from "./ar/masthead";
import discover from "./ar/discover";
import spotlights from "./ar/spotlights";
import misc from "./ar/misc";
import awards from "./ar/awards";
import addons from "./ar/addons";
import controllers from "./ar/controllers";
import bpSources from "./ar/bp-sources";
import ageGate from "./ar/age-gate";
import dynamic from "./ar/dynamic";
import plurals from "./ar/plurals";
import audit from "./ar/audit";
import plugins from "./ar/plugins";
import brands from "./ar/brands";
import contextActions from "./ar/context-actions";

import nytTv from "./ar/nyt-tv";

import queueBasket from "./ar/queue-basket";
import smartPicture from "./ar/smart-picture";
import windowsWords from "./ar/windows";
import liveWeb from "./ar/live-web";

const ar: Record<string, string> = {
  "Show content ratings?": "عرض تصنيفات المحتوى؟",
  "Age ratings and content notes when playback starts.":
    "التصنيف العمري وملاحظات المحتوى عند بدء التشغيل.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "الترجمات",
  "Showing {lang}": "عرض {lang}",
  "Show all": "عرض الكل",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

  ...uiFallback,
  ...coverage,
  ...subtitles,
  ...settingsFill,
  ...profileFill,
  ...appFill,
  ...used,
  ...newStrings,
  ...sweep,
  ...wired,

  ...chrome,
  ...common,
  ...catalog,
  ...detail,
  ...player,
  ...live,
  ...settings,
  ...library,
  ...carriedOver,
  ...sync,
  ...lists,
  ...downloads,
  ...together,
  ...rails,
  ...masthead,
  ...discover,
  ...spotlights,
  ...misc,
  ...awards,
  ...addons,
  ...controllers,
  ...bpSources,
  ...ageGate,
  ...dynamic,
  ...plurals,
  ...audit,
  ...updateChannel,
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
  ...contextActions,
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

export default ar;
import videoCast from "./ar/video-cast";
import usage from "./ar/usage";
