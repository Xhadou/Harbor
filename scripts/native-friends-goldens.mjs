// What the current app makes of addresses and marks people write on their pages, for the native
// Mac app's tests (macos/Harbor/Tests/HarborKitTests/Social). From the root:
// node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-friends-goldens.mjs [--check]
import { readFileSync, writeFileSync } from "node:fs";
import { renderBbcode, spotifyEmbed, ytId } from "../src/lib/social/bbcode.ts";
import { parseExternalLink } from "../src/lib/social/external-link-policy.ts";
import { profileTitleId } from "../src/views/profile/profile-title-meta.ts";

const id = "dQw4w9WgXcQ";
const youtube = [
  id,
  ` ${id} `,
  `https://youtu.be/${id}?t=3`,
  `https://www.youtube.com/watch?v=${id}&list=x`,
  `https://m.youtube.com/watch?v=${id}`,
  `https://youtube-nocookie.com/embed/${id}`,
  `https://youtube.com/shorts/${id}`,
  `https://youtube.com/live/${id}`,
  "https://youtube.com/watch?v=short",
  `https://example.com/watch?v=${id}`,
  `https://youtu.be/${id}/more`,
  "https://youtu.be/",
  "nothing",
  "",
];
const spotify = [
  "spotify:track:4uLU6hMCjMI75M1A2tKUQC",
  "SPOTIFY:Album:abc",
  "https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=x",
  "https://open.spotify.com/intl-de/playlist/37i9dQ",
  "https://www.open.spotify.com/show/abc",
  "https://open.spotify.com/user/abc",
  "https://open.spotify.com/track/a-b",
  "https://spotify.com/track/abc",
  "",
];
const links = [
  "https://Example.com/a?b=c#d",
  "http://example.com",
  "  https://example.com/a b  ",
  "https://user:pass@example.com/",
  "https://user@example.com/",
  "ftp://example.com/",
  "javascript:alert(1)",
  "example.com",
  "https://",
  "",
];
const titles = [
  ["tmdb:movie:550"],
  ["tmdb:series:1399"],
  ["tmdb:tv:1399", "anime"],
  ["tt0944947:1:2", "series"],
  ["imdb:tt0137523"],
  ["tt0137523", "manga"],
  ["kitsu:1"],
  ["tmdb:movie:x"],
  [undefined],
];
const abouts = [
  "[img]https://a.test/p.png[/img] text [youtube]" + id + "[/youtube]",
  "[video]https://a.test/v.mp4[/video][spotify]spotify:track:abc[/spotify][media]tt1|movie|Alien|https://a.test/p.jpg[/media]",
  "[img]http://a.test/p.png[/img][youtube]nope[/youtube][media]tt1|movie[/media]",
  "[b][img]https://a.test/1.png[/img][/b][img]https://bit.ly/x[/img]",
  "[img]https://a.test/p.png[/img]".repeat(10),
  "[img]https://a.test/open.png",
  "[code][img]https://a.test/p.png[/img][/code]",
];
/** The embeds of a rendered text in their order. */
const embeds = (html) =>
  [
    ...html.matchAll(
      /data-harbor-youtube-frame="|<video |open\.spotify\.com\/embed|data-harbor-media="|<img src="https:\/\/a\.test\/[^"]*" alt="" loading="lazy" referrerpolicy="no-referrer" style="max-width/g,
    ),
  ].map(([m]) =>
    m.startsWith("<img")
      ? "picture"
      : m.startsWith("<video")
        ? "video"
        : m.includes("spotify")
          ? "spotify"
          : m.includes("youtube")
            ? "youtube"
            : "title",
  );

const out =
  JSON.stringify(
    {
      youtube: youtube.map((s) => [s, ytId(s)]),
      spotify: spotify.map((s) => {
        const e = spotifyEmbed(s);
        return [s, e && `${e.type}/${e.id}`];
      }),
      links: links.map((s) => {
        const r = parseExternalLink(s);
        return [s, r.ok ? [r.link.hostname, r.link.canOpenInHarbor] : r.reason];
      }),
      titles: titles.map(([i, k]) => [i ?? null, k ?? null, profileTitleId(i, k) ?? null]),
      abouts: abouts.map((s) => [s, embeds(renderBbcode(s))]),
    },
    null,
    1,
  ) + "\n";
const file = new URL(
  "../macos/Harbor/Tests/HarborKitTests/Fixtures/friends-pages.json",
  import.meta.url,
);
if (process.argv.includes("--check")) {
  if (readFileSync(file, "utf8") !== out) {
    console.error("friends-pages.json is out of date");
    process.exit(1);
  }
} else writeFileSync(file, out);
