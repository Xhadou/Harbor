import reviews from "./pt/reviews";
import playOrders from "./pt/play-orders";
import pickerModern from "./pt/picker-modern";
import editions from "./pt/editions";
import customArtwork from "./pt/custom-artwork";
import torrentDialog from "./pt/torrent-dialog";
import warhammerUniverse from "./pt/warhammer-universe";
import floatingPlayer from "./pt/floating-player";
import mediaStart from "./pt/media-start";
import listenTogether from "./pt/listen-together";
import sportsConsent from "./pt/sports-consent";
import sportsStatistics from "./pt/sports-statistics";
import sportsApi from "./pt/sports-api";
import esportsArena from "./pt/esports-arena";
import sportsHub from "./pt/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./pt/settings-refinements";
import watching from "./pt/watching";
import ownGround from "./pt/own-ground";
import signIn from "./pt/sign-in";
import genreRails from "./pt/genre-rails";
import updateChannel from "./pt/update-channel";
import coverage from "./pt/coverage";
import subtitles from "./pt/subtitles";
import chrome from "./pt/chrome";
import common from "./pt/common";
import catalog from "./pt/catalog";
import detail from "./pt/detail";
import player from "./pt/player";
import live from "./pt/live";
import settings from "./pt/settings";
import settingsFill from "./pt/settings-fill";
import profileFill from "./pt/profile-fill";
import appFill from "./pt/app-fill";
import library from "./pt/library";
import sync from "./pt/sync";
import lists from "./pt/lists";
import downloads from "./pt/downloads";
import together from "./pt/together";
import rails from "./pt/rails";
import masthead from "./pt/masthead";
import discover from "./pt/discover";
import spotlights from "./pt/spotlights";
import misc from "./pt/misc";
import awards from "./pt/awards";
import addons from "./pt/addons";
import extra from "./pt/extra";
import carriedOver from "./pt/carried-over";
import controllers from "./pt/controllers";

import bpSources from "./pt/bp-sources";
import used from "./pt/used";
import newStrings from "./pt/new-strings";
import sweep from "./pt/sweep";
import sourceCoverage from "./pt/source-coverage";
import wired from "./pt/wired";
import wiringSweep from "./pt/wiring-sweep";
import wiringSweep2 from "./pt/wiring-sweep-2";
import wiringSweep3 from "./pt/wiring-sweep-3";
import wiringSweep4 from "./pt/wiring-sweep-4";
import plugins from "./pt/plugins";
import brands from "./pt/brands";
import bpSports from "./pt/bp-sports";
import queueBasket from "./pt/queue-basket";
import smartPicture from "./pt/smart-picture";
import windowsWords from "./pt/windows";
import liveWeb from "./pt/live-web";

import nytTv from "./pt/nyt-tv";

const pt: Record<string, string> = {
  "Show content ratings?": "Mostrar classificações de conteúdo?",
  "Age ratings and content notes when playback starts.":
    "Classificação etária e avisos de conteúdo no início da reprodução.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Traduções",
  "Showing {lang}": "Mostrando {lang}",
  "Show all": "Mostrar tudo",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

  ...coverage,
  ...subtitles,
  ...chrome,
  ...common,
  ...catalog,
  ...detail,
  ...player,
  ...live,
  ...settings,
  ...settingsFill,
  ...profileFill,
  ...appFill,
  ...library,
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
  ...extra,
  ...carriedOver,
  ...controllers,
  ...bpSources,
  ...used,
  ...newStrings,
  ...sweep,
  ...sourceCoverage,
  ...wired,
  ...wiringSweep,
  ...wiringSweep2,
  ...wiringSweep3,
  ...wiringSweep4,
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

export default pt;
import videoCast from "./pt/video-cast";
import usage from "./pt/usage";
