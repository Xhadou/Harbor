import assert from "node:assert/strict";
import test from "node:test";
import { pickSourceOffers } from "../src/lib/addons-store/source-offers.ts";
import type { SAAddon } from "../src/lib/providers/stremio-addons.ts";

const entry = (id: string, manifest: Record<string, unknown> = {}, more = {}): SAAddon =>
  ({
    uuid: id,
    slug: id,
    manifestUrl: `https://${id}.example.test/manifest.json`,
    categories: [],
    manifest: { id, name: id, types: ["movie"], resources: ["stream"], ...manifest },
    ...more,
  }) as unknown as SAAddon;

const ids = (list: SAAddon[], have: { id: string; transportUrl: string }[] = []) =>
  pickSourceOffers(list, have).map((o) => o.id);

test("only add-ons that find films or shows are offered, in the directory's order", () => {
  assert.deepEqual(
    ids([
      entry("lists", { resources: ["catalog", "meta"] }),
      entry("shows", { types: ["series"], resources: [{ name: "stream" }] }),
      entry("live", { types: ["tv"] }),
      entry("films", { types: [], resources: ["meta", { name: "stream", types: ["movie"] }] }),
      entry("live-streams", { resources: [{ name: "stream", types: ["tv"] }] }),
      entry("empty", { types: undefined, resources: undefined }),
      entry("plain"),
    ]),
    ["shows", "films", "plain"],
  );
});

test("adult add-ons are never offered", () => {
  assert.deepEqual(
    ids([
      entry("a", { behaviorHints: { adult: true } }),
      entry("b", { name: "Hentai Streams" }),
      entry("c", {}, { categories: [{ name: "nsfw", slug: "nsfw" }] }),
      entry("d"),
    ]),
    ["d"],
  );
});

test("what the profile has is left out, by id and by address, and nothing comes twice", () => {
  const have = [
    { id: "own", transportUrl: "https://own.example.test/key/manifest.json" },
    { id: "renamed", transportUrl: "https://moved.example.test/manifest.json" },
  ];
  assert.deepEqual(ids([entry("own"), entry("moved"), entry("new"), entry("new")], have), ["new"]);
});

test("at most six, and each says whether it has options", () => {
  const list = Array.from({ length: 9 }, (_, i) =>
    entry(`n${i}`, {
      behaviorHints: [{ configurable: true }, { configurationRequired: true }, undefined][i % 3],
    }),
  );
  const offers = pickSourceOffers(list, []);
  assert.equal(offers.length, 6);
  assert.deepEqual(
    offers.map((o) => o.configurable),
    [true, true, false, true, true, false],
  );
});

test("a directory without an answer offers nothing", () => {
  assert.deepEqual(pickSourceOffers([], []), []);
});
