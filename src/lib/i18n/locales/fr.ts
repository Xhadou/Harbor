import reviews from "./fr/reviews";
import playOrders from "./fr/play-orders";
import pickerModern from "./fr/picker-modern";
import editions from "./fr/editions";
import customArtwork from "./fr/custom-artwork";
import torrentDialog from "./fr/torrent-dialog";
import warhammerUniverse from "./fr/warhammer-universe";
import floatingPlayer from "./fr/floating-player";
import mediaStart from "./fr/media-start";
import listenTogether from "./fr/listen-together";
import sportsConsent from "./fr/sports-consent";
import sportsStatistics from "./fr/sports-statistics";
import sportsApi from "./fr/sports-api";
import esportsArena from "./fr/esports-arena";
import sportsHub from "./fr/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./fr/settings-refinements";
import watching from "./fr/watching";
import ownGround from "./fr/own-ground";
import signIn from "./fr/sign-in";
import genreRails from "./fr/genre-rails";
import inventory from "./fr/inventory";
import wired from "./fr/wired";
import sweep from "./fr/sweep";
import used from "./fr/used";
import newStrings from "./fr/new-strings";
import extra from "./fr/extra";
import appFill from "./fr/app-fill";
import profileFill from "./fr/profile-fill";
import settingsFill from "./fr/settings-fill";
import chrome from "./fr/chrome";
import common from "./fr/common";
import catalog from "./fr/catalog";
import detail from "./fr/detail";
import player from "./fr/player";
import live from "./fr/live";
import settings from "./fr/settings";
import library from "./fr/library";
import sync from "./fr/sync";
import lists from "./fr/lists";
import downloads from "./fr/downloads";
import together from "./fr/together";
import rails from "./fr/rails";
import masthead from "./fr/masthead";
import discover from "./fr/discover";
import spotlights from "./fr/spotlights";
import misc from "./fr/misc";
import awards from "./fr/awards";
import addons from "./fr/addons";
import carriedOver from "./fr/carried-over";
import controllers from "./fr/controllers";
import plurals from "./fr/plurals";
import bpSources from "./fr/bp-sources";
import coverage from "./fr/coverage";
import subtitles from "./fr/subtitles";
import plugins from "./fr/plugins";
import brands from "./fr/brands";
import bpSports from "./fr/bp-sports";
import queueBasket from "./fr/queue-basket";
import smartPicture from "./fr/smart-picture";
import windowsWords from "./fr/windows";
import liveWeb from "./fr/live-web";

import nytTv from "./fr/nyt-tv";

const fr: Record<string, string> = {
  "Show content ratings?": "Afficher les classifications du contenu ?",
  "Age ratings and content notes when playback starts.":
    "Âge conseillé et avertissements au début de la lecture.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Traductions",
  "Showing {lang}": "Affichage : {lang}",
  "Show all": "Tout afficher",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

  ...inventory,
  ...wired,
  ...sweep,
  ...used,
  ...newStrings,
  ...extra,
  ...appFill,
  ...profileFill,
  ...settingsFill,
  ...chrome,
  ...common,
  ...catalog,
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
  ...misc,
  ...awards,
  ...addons,
  ...carriedOver,
  ...controllers,
  ...plurals,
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

export default fr;
import videoCast from "./fr/video-cast";
import usage from "./fr/usage";
