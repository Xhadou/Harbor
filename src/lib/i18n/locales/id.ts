import reviews from "./id/reviews";
import playOrders from "./id/play-orders";
import pickerModern from "./id/picker-modern";
import editions from "./id/editions";
import customArtwork from "./id/custom-artwork";
import torrentDialog from "./id/torrent-dialog";
import warhammerUniverse from "./id/warhammer-universe";
import floatingPlayer from "./id/floating-player";
import mediaStart from "./id/media-start";
import listenTogether from "./id/listen-together";
import sportsConsent from "./id/sports-consent";
import sportsStatistics from "./id/sports-statistics";
import sportsApi from "./id/sports-api";
import esportsArena from "./id/esports-arena";
import sportsHub from "./id/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import settingsRefinements from "./id/settings-refinements";
import watching from "./id/watching";
import ownGround from "./id/own-ground";
import signIn from "./id/sign-in";
import genreRails from "./id/genre-rails";
import coverage from "./id/coverage";
import subtitles from "./id/subtitles";
import catalog01 from "./id/catalog-01";
import catalog02 from "./id/catalog-02";
import catalog03 from "./id/catalog-03";
import catalog04 from "./id/catalog-04";
import catalog05 from "./id/catalog-05";
import catalog06 from "./id/catalog-06";
import catalog07 from "./id/catalog-07";
import catalog08 from "./id/catalog-08";
import catalog09 from "./id/catalog-09";
import catalog10 from "./id/catalog-10";
import catalog11 from "./id/catalog-11";
import catalog12 from "./id/catalog-12";
import catalog13 from "./id/catalog-13";
import audit from "./id/audit";
import identityAudit from "./id/identity-audit";
import plugins from "./id/plugins";
import brands from "./id/brands";
import bpSports from "./id/bp-sports";
import queueBasket from "./id/queue-basket";
import smartPicture from "./id/smart-picture";
import windowsWords from "./id/windows";
import liveWeb from "./id/live-web";

import nytTv from "./id/nyt-tv";

const id: Record<string, string> = {
  "Show content ratings?": "Tampilkan rating konten?",
  "Age ratings and content notes when playback starts.":
    "Batas usia dan keterangan konten saat pemutaran dimulai.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Terjemahan",
  "Showing {lang}": "Menampilkan {lang}",
  "Show all": "Tampilkan semua",
  ...warhammerUniverse,
  ...mediaStart,
  ...videoCast,
  ...contextActionsFallback,

  ...coverage,
  ...subtitles,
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
  ...audit,
  ...identityAudit,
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

export default id;
import videoCast from "./id/video-cast";
import newStrings from "./id/new-strings";
import usage from "./id/usage";
