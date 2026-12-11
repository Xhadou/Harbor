import reviews from "./vi/reviews";
import playOrders from "./vi/play-orders";
import customArtwork from "./vi/custom-artwork";
import torrentDialog from "./vi/torrent-dialog";
import warhammerUniverse from "./vi/warhammer-universe";
import floatingPlayer from "./vi/floating-player";
import mediaStart from "./vi/media-start";
import spooktober from "./vi/spooktober";
import listenTogether from "./vi/listen-together";
import music from "./vi/music";
import sportsConsent from "./vi/sports-consent";
import sportsStatistics from "./vi/sports-statistics";
import sportsApi from "./vi/sports-api";
import esportsArena from "./vi/esports-arena";
import sportsHub from "./vi/sports-hub";
import contextActionsFallback from "./context-actions-fallback";

import ebookSources from "./vi/ebook-sources";
import settingsRefinements from "./vi/settings-refinements";
import coverage from "./vi/coverage";
import subtitles from "./vi/subtitles";
import gap from "./vi/gap";
import plurals from "./vi/plurals";
import settingsFill from "./vi/settings-fill";
import profileFill from "./vi/profile-fill";
import appFill from "./vi/app-fill";
import used from "./vi/used";
import sweep from "./vi/sweep";
import sourceWiring from "./vi/source-wiring";
import residual from "./vi/residual";
import residualFinal from "./vi/residual-final";
import chrome from "./vi/chrome";
import common from "./vi/common";
import catalog from "./vi/catalog";
import detail from "./vi/detail";
import player from "./vi/player";
import live from "./vi/live";
import settings from "./vi/settings";
import library from "./vi/library";
import sync from "./vi/sync";
import lists from "./vi/lists";
import downloads from "./vi/downloads";
import together from "./vi/together";
import rails from "./vi/rails";
import masthead from "./vi/masthead";
import discover from "./vi/discover";
import spotlights from "./vi/spotlights";
import misc from "./vi/misc";
import awards from "./vi/awards";
import addons from "./vi/addons";
import extra from "./vi/extra";
import manga from "./vi/manga";
import controllers from "./vi/controllers";
import bpSources from "./vi/bp-sources";
import ageGate from "./vi/age-gate";
import plugins from "./vi/plugins";
import brands from "./vi/brands";
import bpSports from "./vi/bp-sports";
import queueBasket from "./vi/queue-basket";
import liveWeb from "./vi/live-web";

import nytTv from "./vi/nyt-tv";

const vi: Record<string, string> = {
  "collections.feed.more": "Tải thêm bộ sưu tập",
  "collections.feed.error": "Không tải được bộ sưu tập. Hãy thử lại.",
  "Show content ratings?": "Hiển thị phân loại nội dung?",
  "Age ratings and content notes when playback starts.":
    "Phân loại độ tuổi và lưu ý về nội dung khi bắt đầu phát.",
  ...torrentDialog,
  ...floatingPlayer,
  Translations: "Bản dịch",
  "Translating…": "Đang dịch…",
  "Showing {lang}": "Đang hiển thị {lang}",
  "Show all": "Hiển thị tất cả",
  ...warhammerUniverse,
  ...mediaStart,
  ...spooktober,
  ...videoCast,
  ...music,
  ...contextActionsFallback,

  ...ebookSources,
  ...coverage,
  ...subtitles,
  ...gap,
  ...plurals,
  ...settingsFill,
  ...profileFill,
  ...appFill,
  ...used,
  ...sweep,
  ...sourceWiring,
  ...residual,
  ...residualFinal,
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
  ...extra,
  ...manga,
  ...controllers,
  ...bpSources,
  ...ageGate,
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

export default vi;
import videoCast from "./vi/video-cast";
