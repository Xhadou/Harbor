import assert from "node:assert/strict";
import test from "node:test";
import { flushPromises, hookHarness } from "./helpers/hook-harness.ts";
import * as pages from "../src/lib/streams/web-page.ts";

const page = { externalUrl: "https://example.com/watch", name: "Page", addonId: "a" };
const file = { url: "https://example.com/live.m3u8", name: "File", addonId: "a" };
const both = { ...page, infoHash: "a".repeat(40), name: "Both" };
const row = {
  key: "a:1",
  match: "event",
  meta: { id: "event", type: "tv", name: "Match" },
  addon: { transportUrl: "https://a.example/manifest.json", manifest: { name: "A" } },
};
const child = { age: 7 };

/** What the two pages reach for; anything else answers with nothing. */
function around(who: { kid: unknown }) {
  const opened: string[] = [];
  const handed: string[] = [];
  // The panel is drawn in place, so that one harness keeps its state; what it holds stays as it is.
  const jsx = (type: any, props: any) =>
    type?.name === "AddonSources" ? type(props) : { type, props };
  const known: Record<string, unknown> = {
    "react/jsx-runtime": { jsx, jsxs: jsx, Fragment: "fragment" },
    "@/lib/addon-store": { isAddonEnabled: () => true },
    "@/lib/addons": { gatherCatalogAddons: async () => [row.addon] },
    "@/lib/auth": { useAuth: () => ({ authKey: null }) },
    "@/lib/i18n": { useT: () => (words: string) => words },
    "@/lib/profiles": { useActiveKid: () => who.kid, useProfiles: () => ({ activeId: "p" }) },
    "@/lib/streams/web-page": pages,
    "@/lib/view": { useView: () => ({ openPicker: (m: any) => handed.push(m.id) }) },
    "@/lib/window": { openUrl: (url: string) => opened.push(url) },
    "@/lib/sports/addon-sources-model": { sportsAddonCatalogs: () => [{}] },
    "@/lib/sports/addon-sources": {
      loadSportsAddonStreams: async () => [page, file, both],
      refreshSportsAddonManifests: async (addons: unknown) => ({ addons, failed: 0 }),
      loadSportsAddonListings: async () => ({ rows: [row], failed: 0 }),
    },
    "./access-gate": { useSportsConsent: () => ({ status: "accepted" }) },
  };
  const nothing = new Proxy({}, { get: () => () => undefined });
  const mocks = new Proxy(known, {
    has: () => true,
    get: (own, name: string) => own[name] ?? nothing,
  }) as Record<string, any>;
  return { opened, handed, mocks };
}

/** The buttons under a node, by their words. */
function buttons(node: any): { words: string; press: () => void }[] {
  if (Array.isArray(node)) return node.flatMap(buttons);
  if (!node?.props) return [];
  const inside = buttons(node.props.children);
  return node.type === "button" ? [{ words: words(node), press: node.props.onClick }] : inside;
}
function words(node: any): string {
  if (Array.isArray(node)) return node.map(words).join(" ");
  return node?.props ? words(node.props.children) : typeof node === "string" ? node : "";
}

async function panel(kid: unknown) {
  const who = { kid };
  const { opened, handed, mocks } = around(who);
  const hook = hookHarness("src/views/sports/addon-source-panel.tsx", "SportsAddonSources", mocks, {
    requestAnimationFrame: () => 0,
  });
  const game = { id: "g", league: "l", state: "pre", home: {}, away: {} };
  const draw = () => buttons(hook.render({ game }));
  const press = async (name: string) => {
    const button = draw().find((b) => b.words.includes(name));
    assert.ok(button, `no button "${name}"`);
    button.press();
    await flushPromises();
  };
  draw();
  await flushPromises();
  await press("Match");
  const names = () =>
    draw()
      .map((b) => b.words.trim().split(/\s+/)[0])
      .filter((w) => ["Page", "File", "Both"].includes(w));
  return { who, opened, handed, names, press };
}

test("an event's page offers a child no source that is only a web page", async () => {
  const adult = await panel(null);
  assert.deepEqual(adult.names(), ["Page", "File", "Both"]);
  await adult.press("Page");
  assert.deepEqual(adult.opened, [page.externalUrl]);

  const kid = await panel(child);
  assert.deepEqual(kid.names(), ["File", "Both"]);
  // One that has a torrent as well goes on to the picker.
  await kid.press("Both");
  assert.deepEqual([kid.opened, kid.handed], [[], ["event"]]);
});

test("a list that was read before a child came in opens no page for the child", async () => {
  const { who, opened, press } = await panel(null);
  who.kid = child;
  await press("Page");
  assert.deepEqual(opened, []);
});

test("nor does the event's page on a big screen", async () => {
  const pick = async (kid: unknown) => {
    const who = { kid };
    const { opened, handed, mocks } = around(who);
    const hook = hookHarness(
      "src/views/big-picture/sports/bp-sports-addon-play.ts",
      "useBpSportsAddonPick",
      mocks,
    );
    const sources = { reload: () => {}, enabledProviders: () => [] };
    hook.render(sources).choose(row);
    await flushPromises();
    return { who, opened, handed, now: () => hook.render(sources) };
  };
  const adult = await pick(null);
  assert.deepEqual(adult.now().streams, [page, file, both]);
  adult.now().play(page, 0);
  assert.deepEqual(adult.opened, [page.externalUrl]);
  adult.who.kid = child;
  adult.now().play(page, 0);
  assert.equal(adult.opened.length, 1);

  const kid = await pick(child);
  assert.deepEqual(kid.now().streams, [file, both]);
  kid.now().play(both, 1);
  assert.deepEqual(kid.opened, []);
  assert.equal(kid.now().handoff?.id, "event");
});
