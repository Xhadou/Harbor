// Everything the demo build shows is made up here: names, people and pictures.

const NAMES = [
  "Harbour Lights",
  "The Long Tide",
  "Northern Post",
  "Saltwater",
  "Paper Moons",
  "Quiet Engines",
  "The Cartographer",
  "Low Winter Sun",
  "Glass Orchard",
  "Nine Bridges",
  "Copper Field",
  "A Slow Parade",
  "Lanterns",
  "The Ninth Room",
  "Ember Coast",
  "Distant Rooms",
  "Blue Hour",
  "Ferryman",
  "Old Roads",
  "The Beekeeper",
  "Static",
  "Wildfire Season",
  "Halfway Home",
  "Marble Hill",
  "The Understudy",
  "Sundial",
  "Riverbed",
  "Cold Harbour",
  "Small Hours",
  "The Archivist",
];
export const TITLE_COUNT = NAMES.length;

const STORY =
  "A lighthouse keeper finds a ledger that lists every ship that never came home, and the town that would rather it stayed lost.";
const DAY = 24 * 60 * 60 * 1000;
/** The moment every demo run starts at, so its pictures can be laid beside each other. */
export const DEMO_NOW = Date.UTC(2026, 11, 25, 10, 0, 0);

export type DemoType = "movie" | "series";
type Picture = "poster" | "back";

const SIZE: Record<Picture, [number, number]> = { poster: [300, 450], back: [1280, 720] };

/** A hill, a sun and two colours, drawn from the title's number. */
export function picture(kind: Picture, index: number): string {
  const [w, h] = SIZE[kind];
  const a = (index * 47) % 360;
  const b = (a + 50) % 360;
  const svg =
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">` +
    `<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">` +
    `<stop offset="0" stop-color="hsl(${a},45%,45%)"/><stop offset="1" stop-color="hsl(${b},50%,18%)"/>` +
    `</linearGradient></defs><rect width="${w}" height="${h}" fill="url(#g)"/>` +
    `<circle cx="${w * 0.68}" cy="${h * 0.38}" r="${h * 0.2}" fill="hsl(${a},70%,75%)" opacity=".55"/>` +
    `<path d="M0 ${h * 0.8} Q${w * 0.3} ${h * 0.6} ${w * 0.55} ${h * 0.78} T${w} ${h * 0.7} V${h} H0Z" fill="hsl(${b},40%,10%)" opacity=".7"/></svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
}

const pad = (n: number) => String(n).padStart(2, "0");
const iso = (at: number) => new Date(at).toISOString();

export function titleId(type: DemoType, index: number): string {
  return `tt9${type === "movie" ? 1 : 2}000${pad(index)}`;
}

/** The title an id stands for, if it is one of ours. */
export function titleOf(id: string): { type: DemoType; index: number } | null {
  const match = /^tt9([12])000(\d\d)/.exec(id);
  if (!match || Number(match[2]) >= TITLE_COUNT) return null;
  return { type: match[1] === "1" ? "movie" : "series", index: Number(match[2]) };
}

export function titleName(type: DemoType, index: number): string {
  return NAMES[index % TITLE_COUNT] + (type === "series" ? " Stories" : "");
}

/** Eight weekly episodes, the fifth of them in the days around "today". */
function episodes(id: string, index: number) {
  const first = DEMO_NOW + ((index % 9) - 4) * DAY - 4 * 7 * DAY;
  return Array.from({ length: 8 }, (_, i) => ({
    id: `${id}:1:${i + 1}`,
    season: 1,
    episode: i + 1,
    number: i + 1,
    name: `Chapter ${i + 1}`,
    title: `Chapter ${i + 1}`,
    released: iso(first + i * 7 * DAY),
    thumbnail: picture("back", index + i + 3),
    overview: "The town wakes to fog.",
  }));
}

export function meta(type: DemoType, index: number) {
  const id = titleId(type, index);
  const year = String(2000 + (index % 24));
  return {
    id,
    imdb_id: id,
    type,
    name: titleName(type, index),
    poster: picture("poster", index),
    background: picture("back", index),
    description: STORY,
    releaseInfo: year,
    year,
    imdbRating: (6 + (index % 30) / 10).toFixed(1),
    genres: ["Drama", "Mystery"],
    genre: ["Drama", "Mystery"],
    runtime: "112 min",
    cast: ["Ana Reyes", "Tom Field", "Lena Ko"],
    director: ["M. Hale"],
    released: "2020-03-01T00:00:00.000Z",
    trailers: [],
    popularity: 100 - index,
    ...(type === "series" ? { videos: episodes(id, index) } : {}),
  };
}

export function anime(index: number) {
  const name = titleName("series", index);
  return {
    id: 900_000 + index,
    idMal: null,
    title: { romaji: name, english: name, native: name, userPreferred: name },
    coverImage: {
      extraLarge: picture("poster", index),
      large: picture("poster", index),
      medium: picture("poster", index),
    },
    bannerImage: picture("back", index),
    format: "TV",
    episodes: 12,
    averageScore: 70 + (index % 20),
    seasonYear: 2026 - (index % 12),
    countryOfOrigin: "JP",
    description: STORY,
    status: "FINISHED",
    genres: ["Drama", "Mystery"],
  };
}

/** What the invented account has saved: some films and shows, a few of them begun. */
export function libraryItems() {
  return Array.from({ length: 14 }, (_, i) => {
    const type: DemoType = i % 2 ? "series" : "movie";
    const index = (i * 5 + 2) % TITLE_COUNT;
    const id = titleId(type, index);
    const begun = i < 6;
    const at = iso(DEMO_NOW - (i + 1) * DAY);
    const duration = 6_720_000;
    return {
      _id: id,
      type,
      name: titleName(type, index),
      poster: picture("poster", index),
      background: picture("back", index),
      removed: false,
      temp: false,
      _ctime: iso(DEMO_NOW - 40 * DAY),
      _mtime: at,
      state: {
        timeOffset: begun ? Math.round(duration * (0.2 + i * 0.08)) : 0,
        duration,
        timeWatched: 0,
        flaggedWatched: 0,
        timesWatched: 0,
        lastWatched: at,
        video_id: type === "series" ? `${id}:1:${(i % 3) + 1}` : id,
        ...(type === "series" ? { season: 1, episode: (i % 3) + 1 } : {}),
      },
    };
  });
}
