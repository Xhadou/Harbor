import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";
import {
  bundledAwardsForPerson,
  bundledAwardsForTitle,
  bundledAwardsSettled,
  bundledAwardsVersion,
  loadBundledAwards,
  mergeBundledAwards,
  readAwardHistory,
} from "../src/lib/awards-history";
import {
  useArrivedLate,
  useBundledAwardsSettled,
  useBundledAwardsVersionFor,
} from "../src/lib/use-bundled-awards";

const read = (file: string) => readFileSync(new URL(`../${file}`, import.meta.url), "utf8");

const TABLE = {
  oscar: {
    best_picture: {
      name: "Best Picture",
      entries: [
        { year: 2023, title: "Amélie's Boat", recipients: ["Ann Lee"], won: true, imdb: "tt1" },
        { year: 2023, title: "Second Boat", recipients: ["Bo Day"], won: false, imdb: "tt2" },
      ],
    },
  },
};

// One store for the whole app, so its life is told in one go: missing, failed, retried, in.
test("awards that could not be read are asked for again, and reach whoever showed none", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const dom = new JSDOM("<div id='root'></div>", { url: "http://localhost/" });
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    IS_REACT_ACT_ENVIRONMENT: true,
  });
  const drawn: Record<string, number> = {};
  function Card({ title }: { title: string }) {
    drawn[title] = (drawn[title] ?? 0) + 1;
    useBundledAwardsVersionFor(title);
    const wins = bundledAwardsForTitle(title).length;
    const late = useArrivedLate(wins > 0);
    return wins > 0 ? <b data-arrives={late}>{title}</b> : null;
  }
  function Waiting() {
    return useBundledAwardsSettled() ? <i>settled</i> : null;
  }
  const root = createRoot(document.getElementById("root")!);
  await React.act(async () =>
    root.render(
      <>
        <Card title="Amelie's boat" />
        <Card title="Never Honoured" />
        <Waiting />
      </>,
    ),
  );
  const html = () => document.getElementById("root")!.innerHTML;
  assert.equal(html(), "");
  assert.equal(bundledAwardsSettled(), false);
  assert.deepEqual(bundledAwardsForPerson("Ann Lee"), []);

  let asked = 0;
  let broken = true;
  const table = async () => {
    asked += 1;
    if (broken) throw new Error("unreadable");
    return TABLE;
  };
  await React.act(async () => {
    const both = [loadBundledAwards(table), loadBundledAwards(table)];
    assert.deepEqual(await Promise.all(both), [false, false]);
  });
  assert.equal(asked, 1, "one load is shared");
  assert.equal(bundledAwardsVersion(), 0, "a failure is not a table without awards");
  assert.equal(html(), "<i>settled</i>", "nothing is held back by a table that cannot be read");

  t.mock.timers.tick(4_999);
  assert.equal(asked, 1);
  broken = false;
  await React.act(async () => {
    t.mock.timers.tick(1);
    assert.equal(await loadBundledAwards(table), true);
  });
  assert.equal(asked, 2, "the retry comes by itself, and whoever asks meanwhile joins it");
  assert.equal(html(), `<b data-arrives="true">Amelie's boat</b><i>settled</i>`);
  assert.equal(drawn["Never Honoured"], 1, "a card without an award is not drawn again");

  assert.equal(await loadBundledAwards(table), true);
  assert.equal(asked, 2, "what is in is not read again");
  assert.deepEqual(
    bundledAwardsForTitle("Second Boat", 2024).map((e) => [e.type, e.result]),
    [["oscar", "nominated"]],
  );
  assert.equal(bundledAwardsForTitle("Second Boat", 1999).length, 0);
  assert.equal(bundledAwardsForPerson("Ann Lee").length, 1);
  assert.equal(mergeBundledAwards(null, "Amélie's Boat", 2023)[0].workImdb, "tt1");
  const [group] = readAwardHistory("oscar", [{ key: "best_picture", name: "Best Picture" }]);
  assert.equal(group.entries[0].nominees?.[0].title, "Second Boat");
  await React.act(async () => root.unmount());
});

test("an award page is not remembered as empty because it came before the awards", () => {
  const source = read("src/lib/awards/award-page.ts");
  for (const loader of ["loadAwardPeople", "loadAwardFilms"]) {
    const body = source.slice(source.indexOf(`export async function ${loader}`));
    assert.ok(
      body.indexOf("await loadBundledAwards()") < body.search(/getSeeds\(|filmStateFor\(/),
      `${loader} waits for the table before it reads it`,
    );
  }
});

test("nothing at launch brings the awards table along", () => {
  const importers = readdirSync(new URL("../src", import.meta.url), {
    recursive: true,
    encoding: "utf8",
  })
    .filter((file) => /\.tsx?$/.test(file))
    .filter((file) => read(`src/${file}`).includes("@/data/awards.json"));
  assert.deepEqual(importers, ["lib/awards-history.ts"]);
  assert.match(read("src/lib/awards-history.ts"), /^\s+import\("@\/data\/awards\.json"\)/m);
  const mount = read("src/main.tsx").split("async function mount()")[1];
  assert.doesNotMatch(mount, /wards/, "the root is mounted without them");
});
