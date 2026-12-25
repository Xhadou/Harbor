import { anime, libraryItems, meta, titleId, titleOf, TITLE_COUNT, type DemoType } from "./titles";

/** What one invented server says, as JSON; null where the demo has nothing to say. */
type Answer = (url: URL, body: string) => unknown;

export const SOURCES_ADDON = "https://sources.demo.invalid/manifest.json";

const every = <T>(make: (index: number) => T, count = TITLE_COUNT): T[] =>
  Array.from({ length: count }, (_, index) => make(index));

const cinemetaManifest = {
  id: "com.linvo.cinemeta",
  version: "3.0.0",
  name: "Cinemeta",
  types: ["movie", "series"],
  resources: ["catalog", "meta"],
  catalogs: [
    { type: "movie", id: "top", name: "Popular" },
    { type: "series", id: "top", name: "Popular" },
  ],
  idPrefixes: ["tt"],
};

export const sourcesManifest = {
  id: "invalid.demo.sources",
  version: "1.0.0",
  name: "Demo Sources",
  description: "Invented sources for pictures of Harbor.",
  types: ["movie", "series"],
  resources: ["stream"],
  catalogs: [],
  idPrefixes: ["tt"],
};

// Each catalog, genre and search starts at another title, so no two rows look alike.
const CATALOG_START: Record<string, number> = { top: 0, imdbRating: 7, year: 13 };
const lettersOf = (text: string) => [...text].reduce((sum, c) => sum + c.charCodeAt(0), 0);

function cinemeta(url: URL): unknown {
  const path = decodeURIComponent(url.pathname);
  const catalog = /\/catalog\/(movie|series)\/([^/.]+)(?:\/(.+))?\.json$/.exec(path);
  if (catalog) {
    const [, type, id, extra = ""] = catalog;
    if (extra.includes("skip=")) return { metas: [] };
    const start = (CATALOG_START[id] ?? 4) + (lettersOf(extra) % 17);
    return { metas: every((i) => meta(type as DemoType, (start + i) % TITLE_COUNT), 26) };
  }
  const title = titleOf(/\/meta\/(?:movie|series)\/([^/.]+)/.exec(path)?.[1] ?? "");
  if (title) return { meta: meta(title.type, title.index) };
  return path.endsWith("/manifest.json") ? cinemetaManifest : null;
}

const SOURCES: [quality: string, detail: string, gigabytes: number][] = [
  ["2160p", "WEB-DL HEVC DV Atmos", 18.4],
  ["2160p", "BluRay REMUX HEVC HDR10", 58.1],
  ["1080p", "WEB-DL H264 DDP5.1", 6.2],
  ["1080p", "BluRay x265 10bit AAC", 3.4],
  ["1080p", "WEBRip x264 AAC", 2.1],
  ["720p", "WEB-DL H264 AAC", 1.3],
];

function sources(url: URL): unknown {
  if (url.pathname.endsWith("/manifest.json")) return sourcesManifest;
  const title = titleOf(/\/stream\/(?:movie|series)\/([^/.]+)/.exec(url.pathname)?.[1] ?? "");
  if (!title) return null;
  const file = meta(title.type, title.index).name.replaceAll(" ", ".");
  return {
    streams: SOURCES.map(([quality, detail, gigabytes], i) => ({
      name: `Demo Sources\n${quality}`,
      title: `${file}.${quality}.${detail.replaceAll(" ", ".")}-DEMO\n${gigabytes} GB`,
      url: `https://sources.demo.invalid/${titleId(title.type, title.index)}/${i}.mkv`,
      behaviorHints: {
        filename: `${file}.${quality}.${detail.replaceAll(" ", ".")}-DEMO.mkv`,
        videoSize: Math.round(gigabytes * 1e9),
      },
    })),
  };
}

export const DEMO_USER = { _id: "demo", email: "mara@demo.invalid", fullname: "Mara Holt" };

const stremio: Answer = (url, body) => {
  const method = url.pathname.split("/").pop();
  const items = libraryItems();
  if (method === "datastoreMeta") {
    return { result: items.map((item) => [item._id, Date.parse(item._mtime)]) };
  }
  if (method === "datastoreGet") return { result: body.includes("libraryItem") ? items : [] };
  if (method === "getUser") return { result: DEMO_USER };
  if (method === "addonCollectionGet") {
    const addons = [
      { transportUrl: "https://v3-cinemeta.strem.io/manifest.json", manifest: cinemetaManifest },
      { transportUrl: SOURCES_ADDON, manifest: sourcesManifest },
    ];
    return { result: { addons, lastModified: "2026-12-01T00:00:00.000Z" } };
  }
  return { result: { success: true } };
};

const anilist: Answer = (_url, body) =>
  body.includes("media(") ? { data: { Page: { media: every(anime, 26) } } } : null;

const ANSWERS: Record<string, Answer> = {
  "v3-cinemeta.strem.io": cinemeta,
  "sources.demo.invalid": sources,
  "api.strem.io": stremio,
  "graphql.anilist.co": anilist,
  // Nothing newer than this build.
  "api.github.com": (url) => (url.pathname.endsWith("/releases") ? [] : null),
};

export function answer(url: URL, body: string): unknown {
  return ANSWERS[url.hostname]?.(url, body) ?? null;
}
