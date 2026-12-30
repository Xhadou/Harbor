import reviews from "./es/reviews";
import playOrders from "./es/play-orders";
import pickerModern from "./es/picker-modern";
import editions from "./es/editions";
import customArtwork from "./es/custom-artwork";
import torrentDialog from "./es/torrent-dialog";
import warhammerUniverse from "./es/warhammer-universe";
import floatingPlayer from "./es/floating-player";
import mediaStart from "./es/media-start";
import listenTogether from "./es/listen-together";
import sportsConsent from "./es/sports-consent";
import sportsStatistics from "./es/sports-statistics";
import sportsApi from "./es/sports-api";
import esportsArena from "./es/esports-arena";
import sportsHub from "./es/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./es/settings-refinements";
import watching from "./es/watching";
import ownGround from "./es/own-ground";
import signIn from "./es/sign-in";
import genreRails from "./es/genre-rails";
import sweep from "./es/sweep";
import used from "./es/used";
import newStrings from "./es/new-strings";
import extra from "./es/extra";
import appFill from "./es/app-fill";
import profileFill from "./es/profile-fill";
import settingsFill from "./es/settings-fill";
import misc from "./es/misc";
import catalog from "./es/catalog";
import chrome from "./es/chrome";
import common from "./es/common";
import detail from "./es/detail";
import player from "./es/player";
import live from "./es/live";
import settings from "./es/settings";
import library from "./es/library";
import sync from "./es/sync";
import lists from "./es/lists";
import downloads from "./es/downloads";
import together from "./es/together";
import rails from "./es/rails";
import masthead from "./es/masthead";
import discover from "./es/discover";
import spotlights from "./es/spotlights";
import awards from "./es/awards";
import addons from "./es/addons";
import carriedOver from "./es/carried-over";
import controllers from "./es/controllers";
import bpSources from "./es/bp-sources";
import coverage from "./es/coverage";
import subtitles from "./es/subtitles";
import plugins from "./es/plugins";
import brands from "./es/brands";
import bpSports from "./es/bp-sports";
import queueBasket from "./es/queue-basket";
import smartPicture from "./es/smart-picture";
import windowsWords from "./es/windows";
import liveWeb from "./es/live-web";

import nytTv from "./es/nyt-tv";

const es: Record<string, string> = {
  "Show content ratings?": "¿Mostrar clasificaciones de contenido?",
  "Age ratings and content notes when playback starts.":
    "Clasificaciones por edad y avisos de contenido al iniciar la reproducción.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Traducciones",
  "Showing {lang}": "Mostrando {lang}",
  "Show all": "Mostrar todo",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

  ...sweep,
  ...used,
  ...newStrings,
  ...extra,
  ...appFill,
  ...profileFill,
  ...settingsFill,
  ...misc,
  ...catalog,
  ...chrome,
  ...common,
  ...detail,
  ...player,
  ...live,
  ...settings,
  ...library,
  ...sync,
  ...lists,
  ...downloads,
  ...together,
  ...rails,
  ...masthead,
  ...discover,
  ...spotlights,
  ...awards,
  ...addons,
  ...carriedOver,
  ...controllers,
  ...bpSources,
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
  ...watching,
  ...ownGround,
  ...signIn,
  ...genreRails,
  ...usage,
};

export default es;
import videoCast from "./es/video-cast";
import usage from "./es/usage";
