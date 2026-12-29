// How the current app picks podcast episodes about a film (src/lib/providers/podcast-criticism) and reads
// a film's page at ShotOnWhat (shotonwhat-parser.ts), for the Swift port to be held against.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-background-goldens.mjs

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src/lib/providers", p)).href);
const { rankEpisodes, riskyTitle } = await src("podcast-criticism/match.ts");
const { parseProductionFacts, productionSlugs } = await src("shotonwhat-parser.ts");

let count = 0;
const ep = (collectionName, trackName, more = {}) => ({
  trackId: ++count,
  trackName,
  collectionName,
  trackViewUrl: `https://podcasts.example/${count}`,
  episodeUrl: `https://audio.example/${count}.mp3`,
  episodeContentType: "audio",
  trackTimeMillis: 3_600_000 + count * 1000,
  releaseDate: `20${String(10 + (count % 14))}-0${1 + (count % 9)}-01T00:00:00Z`,
  description: "",
  artworkUrl600: "https://art.example/600.jpg",
  artworkUrl160: "https://art.example/160.jpg",
  genres: [{ name: "Podcasts" }],
  ...more,
});
const film = { genres: [{ name: "Film Reviews" }] };
const searches = [
  {
    titles: ["Alien"],
    year: 1979,
    directors: ["Ridley Scott"],
    raw: [
      ep("The Rewatchables", "'Alien' With Bill and Chris"),
      ep("The Rewatchables", "‘Alien’ again, 1979", film),
      ep("The Rewatchables", "Alien (1979)", film),
      ep("Verbal Diorama", "Alien"),
      ep("Movie Night", "Alien: Covenant (dir. Ridley Scott)", film),
      ep("Movie Night", "Alien 3", film),
      ep("Movie Night", "Alien Resurrection", film),
      ep("Movie Night", "Ridley Scott's Alien", film),
      ep("Movie Night", "The alien in the room", film),
      ep("UFO Weekly", "Alien"),
      ep("Kino Kast", "Folge 12 – Alien", { trackTimeMillis: 900_000 }),
      ep("Kino Kast", "Alien", { trackTimeMillis: 300_000 }),
      ep("Kino Kast", "Alien | Ridley Scott", { episodeContentType: "video" }),
      ep("Blank Check with Griffin & David", "Alien with a guest", {
        description: "Ridley Scott, 1979",
      }),
    ],
  },
  {
    titles: ["Sátántangó", "Satan's Tango"],
    year: 1994,
    directors: ["Béla Tarr"],
    raw: [
      ep("Filmspotting", "#512: Satantango / Top 5"),
      ep("Weird Studies", "On Béla Tarr's Sátántangó", { genres: [{ name: "Arts" }] }),
      ep("Cinéma Club", "Satan’s Tango, part two", film),
      ep("Cinéma Club", "Satan's Tango Part Two", film),
      ep("Cinéma Club", "SÁTÁNTANGÓ", film),
    ],
  },
  {
    titles: ["Dune"],
    year: 2021,
    directors: ["Denis Villeneuve"],
    raw: [
      ep("The Big Picture", "Dune 2021 and the year in films"),
      ep("The Big Picture", "Dune 1984", film),
      ep("The Big Picture", "Dune Villeneuve special", film),
      ep("The Big Picture", "Dune: Part One", film),
      ep("Reel Talk", "Beach and dune holidays"),
      ep("Синема", "Дюна / Dune"),
    ],
  },
  { titles: [""], year: null, directors: [], raw: [ep("Filmspotting", "Anything")] },
];

const row = (label, value) =>
  `<div class="tablediv"> ${label} </div>\n <div class="tablediv_content">${value}</div>`;
const pad = `<!-- ${"x".repeat(2100)} -->`;
const page = (body, head = "") => `<html><head>${head}</head><body>${pad}${body}</body></html>`;
const og = (t) => `<meta property="og:title" content="${t}" />`;
const full = page(
  row("Acquisition", '<a href="/a/">Celluloid</a>') +
    row(
      "Cameras",
      '<a href="/cameras/x/">Arriflex 435 Camera</a><br/><a href="/c">Panavision Panaflex Camera</a><br><a class="addinfonow">Add</a>',
    ) +
    `<div class="single_page_group"><div class="tablediv">B Unit</div><a href="https://s.com/cameras/b/">IMAX MSM 9802 Camera</a><a href="/lenses/p/">Panavision Primo Lenses</a></div>` +
    `<div class="single_page_group"><div class="tablediv">A Unit</div><a href="https://s.com/cameras/a/">Beaumont VistaVision Camera</a><a href="/cameras/q/" class="addinfonow">Add</a></div>` +
    row("Lenses", "<a href='/l'>Panavision C-Series Lenses</a><br />Panavision primo lenses") +
    row(
      "Film Negative Stock",
      "<a>Kodak Vision3 500T 5219 Neg. Film</a><br>Kodak Vision3 500T 5219 Neg Film<br>Kodak 50D &amp; more<br>Third",
    ) +
    row("Film Negative Width", "<a>65mm Film Negative Width</a>") +
    row("Camera Aperture", "<a>5-perf Camera Aperture</a>") +
    row("Distributed Aspect Ratio", "<a>2.39:1</a>") +
    row("Finishing Method", "<a>Digital Intermediate Finishing Process</a> <small>(4K)</small>") +
    '<a href="https://www.imdb.com/title/tt01375666/">IMDb</a>',
);
const pages = [
  { html: full, expect: { imdbId: "tt1375666", titles: ["Inception"], year: "2010" } },
  { html: full, expect: { imdbId: "tt0000001", titles: ["Inception"], year: "2010" } },
  {
    html: page(row("Acquisition", "Digital Cinema"), og("Amélie &amp; Co (2001)")),
    expect: { imdbId: null, titles: ["Amelie & Co"], year: "2001" },
  },
  {
    html: page(row("Acquisition", "Digital Cinema"), og("Amélie (2002)")),
    expect: { imdbId: null, titles: ["Amelie"], year: "2001" },
  },
  {
    html: page("nothing", og("Bare (2001)")),
    expect: { imdbId: null, titles: ["Bare"], year: "2001" },
  },
  { html: "short", expect: { imdbId: null, titles: ["Bare"], year: "2001" } },
];
const out = {
  risky: [
    "Her",
    "Up",
    "Dune",
    "Blade Runner",
    "The Big One",
    "Big Night",
    "Sátántangó",
    "",
    "…",
  ].map((title) => ({ title, risky: riskyTitle(title) })),
  searches: searches.map((s) => ({
    ...s,
    kept: rankEpisodes(s.raw, s.titles, s.year, s.directors).map((e) => e.id),
  })),
  slugs: [
    ["Dune: Part Two", undefined, "2024"],
    ["Amélie", "Le Fabuleux Destin d'Amélie Poulain", "2001"],
    ["Mission: Impossible - Fallout", "Mission: Impossible - Fallout", "2018"],
    ["…", "", "2018"],
  ].map((a) => ({
    title: a[0],
    original: a[1] ?? null,
    year: Number(a[2]),
    slugs: productionSlugs(...a),
  })),
  pages: pages.map((p) => ({ ...p, facts: parseProductionFacts(p.html, "https://s/x", p.expect) })),
};
writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/title-background.json"),
  JSON.stringify(out, null, 1) + "\n",
);
console.log(`${out.searches.length} searches, ${out.pages.length} pages`);
