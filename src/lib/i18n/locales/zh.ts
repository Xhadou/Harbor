import reviews from "./zh/reviews";
import playOrders from "./zh/play-orders";
import customArtwork from "./zh/custom-artwork";
import torrentDialog from "./zh/torrent-dialog";
import warhammerUniverse from "./zh/warhammer-universe";
import floatingPlayer from "./zh/floating-player";
import mediaStart from "./zh/media-start";
import spooktober from "./zh/spooktober";
import listenTogether from "./zh/listen-together";
import music from "./zh/music";
import sportsConsent from "./zh/sports-consent";
import sportsStatistics from "./zh/sports-statistics";
import sportsApi from "./zh/sports-api";
import esportsArena from "./zh/esports-arena";
import sportsHub from "./zh/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import ebookSources from "./zh/ebook-sources";
import settingsRefinements from "./zh/settings-refinements";
import coverage from "./zh/coverage";
import subtitles from "./zh/subtitles";
import sweepA from "./zh/sweep-a";
import sweepB from "./zh/sweep-b";
import sweepC from "./zh/sweep-c";
import sweepD from "./zh/sweep-d";
import sweepE from "./zh/sweep-e";
import sweepF from "./zh/sweep-f";
import residual from "./zh/residual";
import core from "./zh/core";
import playback from "./zh/playback";
import discovery from "./zh/discovery";
import library from "./zh/library";
import settings from "./zh/settings";
import social from "./zh/social";
import live from "./zh/live";
import books from "./zh/books";
import system from "./zh/system";
import plugins from "./zh/plugins";
import brands from "./zh/brands";
import bpSports from "./zh/bp-sports";
import queueBasket from "./zh/queue-basket";
import liveWeb from "./zh/live-web";

import nytTv from "./zh/nyt-tv";

const zh: Record<string, string> = {
  "collections.feed.more": "加载更多合集",
  "collections.feed.error": "无法加载合集。请重试。",
  "Show content ratings?": "显示内容分级？",
  "Age ratings and content notes when playback starts.": "在播放开始时显示年龄分级和内容提示。",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "翻译",
  "Translating…": "正在翻译…",
  "Showing {lang}": "正在显示{lang}",
  "Show all": "显示全部",
  ...warhammerUniverse,
  ...mediaStart,
  ...spooktober,
  ...videoCast,
  ...music,
  ...contextActionsFallback,

  ...ebookSources,
  ...coverage,
  ...subtitles,
  ...sweepA,
  ...sweepB,
  ...sweepC,
  ...sweepD,
  ...sweepE,
  ...sweepF,
  ...residual,
  ...core,
  ...playback,
  ...discovery,
  ...library,
  ...settings,
  ...social,
  ...live,
  ...books,
  ...system,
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

export default zh;
import videoCast from "./zh/video-cast";
