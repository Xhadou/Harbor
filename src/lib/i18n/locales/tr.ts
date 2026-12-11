import reviews from "./tr/reviews";
import playOrders from "./tr/play-orders";
import customArtwork from "./tr/custom-artwork";
import torrentDialog from "./tr/torrent-dialog";
import warhammerUniverse from "./tr/warhammer-universe";
import floatingPlayer from "./tr/floating-player";
import mediaStart from "./tr/media-start";
import spooktober from "./tr/spooktober";
import listenTogether from "./tr/listen-together";
import music from "./tr/music";
import sportsConsent from "./tr/sports-consent";
import sportsStatistics from "./tr/sports-statistics";
import sportsApi from "./tr/sports-api";
import esportsArena from "./tr/esports-arena";
import sportsHub from "./tr/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import ebookSources from "./tr/ebook-sources";
import settingsRefinements from "./tr/settings-refinements";
import miscA from "./tr/misc-a";
import miscB from "./tr/misc-b";
import miscC from "./tr/misc-c";
import common from "./tr/common";
import playback from "./tr/playback";
import settings from "./tr/settings";
import personalization from "./tr/personalization";
import library from "./tr/library";
import social from "./tr/social";
import discovery from "./tr/discovery";
import addons from "./tr/addons";
import recent from "./tr/recent";
import residual from "./tr/residual";
import finalResidual from "./tr/final";
import coverage from "./tr/coverage";
import subtitles from "./tr/subtitles";
import plugins from "./tr/plugins";
import brands from "./tr/brands";
import bpSports from "./tr/bp-sports";
import queueBasket from "./tr/queue-basket";
import liveWeb from "./tr/live-web";

import nytTv from "./tr/nyt-tv";

const tr: Record<string, string> = {
  "collections.feed.more": "Daha fazla koleksiyon yükle",
  "collections.feed.error": "Koleksiyonlar yüklenemedi. Tekrar deneyin.",
  "Show content ratings?": "İçerik derecelendirmeleri gösterilsin mi?",
  "Age ratings and content notes when playback starts.":
    "Oynatma başladığında yaş sınırları ve içerik uyarıları.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Çeviriler",
  "Translating…": "Çevriliyor…",
  "Showing {lang}": "{lang} gösteriliyor",
  "Show all": "Tümünü göster",
  ...warhammerUniverse,
  ...mediaStart,
  ...spooktober,
  ...videoCast,
  ...music,
  ...contextActionsFallback,

  ...ebookSources,
  ...miscA,
  ...miscB,
  ...miscC,
  ...common,
  ...playback,
  ...settings,
  ...personalization,
  ...library,
  ...social,
  ...discovery,
  ...addons,
  ...recent,
  ...residual,
  ...finalResidual,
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

export default tr;
import videoCast from "./tr/video-cast";
