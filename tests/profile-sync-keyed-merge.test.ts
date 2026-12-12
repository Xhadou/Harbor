// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import {
  emptyShadow,
  mergeKeyed,
  normalizeKeyedDoc,
  trackStore,
  trimKeyedPayload,
  type KeyedDoc,
  type Shadow,
} from "../src/lib/profile-sync/keyed-merge.ts";

const stamp = (v: unknown) => (v as { t?: number }).t;

/** One device's store and shadow, with the two operations the sync layer performs on it. */
function device(store: Record<string, unknown> | null = {}) {
  const d = {
    store: store as Record<string, unknown> | null,
    shadow: emptyShadow() as Shadow,
    send(now: number) {
      const out = trackStore(d.store, d.shadow, now, stamp);
      d.shadow = out.shadow;
      return normalizeKeyedDoc(JSON.parse(JSON.stringify(out.doc)));
    },
    receive(doc: ReturnType<typeof normalizeKeyedDoc>, now: number) {
      const out = mergeKeyed(d.store, d.shadow, doc, now, stamp);
      d.store = out.next;
      d.shadow = out.shadow;
      return out.changed;
    },
  };
  return d;
}

test("two devices of one profile end up with each other's entries, the later write winning", () => {
  const mac = device({ film: { t: 10, ms: 100 }, show: { t: 30, ms: 900 } });
  const tv = device({ show: { t: 20, ms: 500 }, anime: { t: 5, ms: 50 } });
  tv.receive(mac.send(40), 41);
  assert.deepEqual(tv.store, {
    film: { t: 10, ms: 100 },
    show: { t: 30, ms: 900 },
    anime: { t: 5, ms: 50 },
  });
  mac.receive(tv.send(42), 43);
  assert.deepEqual(mac.store, tv.store);
});

test("an entry removed on one device does not come back from the other", () => {
  const mac = device({ film: { t: 10 } });
  const tv = device();
  tv.receive(mac.send(11), 12);
  assert.ok("film" in tv.store);

  // Finished on the Mac: the entry is deleted there.
  mac.store = { other: { t: 15 } };
  tv.receive(mac.send(20), 21);
  assert.deepEqual(Object.keys(tv.store), ["other"]);

  // The TV's reply must not resurrect it on the Mac either.
  assert.equal(mac.receive(tv.send(22), 23), false);
  assert.deepEqual(Object.keys(mac.store), ["other"]);
});

test("watching it again after a removal brings it back everywhere", () => {
  const mac = device({ film: { t: 10 }, keep: { t: 1 } });
  const tv = device();
  tv.receive(mac.send(11), 12);
  mac.store = { keep: { t: 1 } };
  tv.receive(mac.send(20), 21);
  assert.equal("film" in tv.store, false);

  tv.store = { ...tv.store, film: { t: 30 } };
  mac.receive(tv.send(31), 32);
  assert.deepEqual(mac.store.film, { t: 30 });
});

test("a store emptied by a sign-out is not read as removing everything", () => {
  const mac = device({ a: { t: 1 }, b: { t: 2 } });
  const tv = device();
  tv.receive(mac.send(3), 4);

  // A sign-out removes the store itself; it is not there, rather than there and empty.
  mac.store = null;
  const sent = mac.send(10);
  assert.deepEqual(sent.gone, {});
  tv.receive(sent, 11);
  assert.deepEqual(Object.keys(tv.store!).sort(), ["a", "b"]);

  // And the history returns to the Mac the next time the TV's copy arrives.
  mac.receive(tv.send(12), 13);
  assert.deepEqual(Object.keys(mac.store!).sort(), ["a", "b"]);
});

test("the last entry removed stays gone when an older copy arrives", () => {
  const mac = device({ film: { t: 10 } });
  const tv = device();
  tv.receive(mac.send(11), 12);
  const older = tv.send(13);

  // Finished on the Mac: the store is still there, only empty.
  mac.store = {};
  assert.equal(mac.receive(older, 20), false);
  assert.deepEqual(mac.store, {});

  // The removal travels, so the TV drops it too and its copy cannot bring it back.
  const sent = mac.send(21);
  assert.deepEqual(sent.gone, { film: 20 });
  tv.receive(sent, 22);
  assert.deepEqual(tv.store, {});
  assert.equal(mac.receive(tv.send(23), 24), false);
  assert.deepEqual(mac.store, {});
});

const DAY = 24 * 60 * 60 * 1000;

test("removal records are kept 90 days and then expire", () => {
  const shadow = { seen: {}, gone: { old: 0, recent: 10 * DAY } };
  assert.deepEqual(trackStore({ x: { t: 1 } }, shadow, 89 * DAY, stamp).doc.gone, {
    old: 0,
    recent: 10 * DAY,
  });
  assert.deepEqual(trackStore({ x: { t: 1 } }, shadow, 91 * DAY, stamp).doc.gone, {
    recent: 10 * DAY,
  });
  const merged = mergeKeyed(
    { x: { t: 1 } },
    emptyShadow(),
    { items: {}, gone: { y: 0 } },
    91 * DAY,
    stamp,
  );
  assert.deepEqual(merged.shadow.gone, {});
});

test("removal records stop growing at a hard cap, the newest kept", () => {
  const now = 200 * DAY;
  const gone: Record<string, number> = {};
  for (let i = 0; i < 6000; i += 1) gone[`k${i}`] = now - i;
  const out = trackStore({ x: { t: now } }, { seen: {}, gone }, now, stamp).doc.gone;
  assert.equal(Object.keys(out).length, 5000);
  assert.ok("k0" in out && "k4999" in out && !("k5000" in out));
});

test("a time far ahead of this device's clock counts as now, so a removal can still win", () => {
  const now = 100 * DAY;
  const tv = device({ keep: { t: now } });
  tv.receive({ items: { fast: { t: now + 3 * DAY, v: { t: now + 3 * DAY } } }, gone: {} }, now);
  assert.ok(tv.store && "fast" in tv.store);
  // Sending twice is stable: the clamped time is remembered, not taken again.
  assert.deepEqual(tv.send(now + 5).items.fast.t, now);
  assert.deepEqual(tv.send(now + 9).items.fast.t, now);

  tv.receive({ items: {}, gone: { fast: now + 60_000 } }, now + 120_000);
  assert.equal("fast" in tv.store!, false);

  // A removal stamped far ahead counts as now as well, so watching it again still wins.
  const mac = device({ film: { t: now } });
  mac.receive({ items: {}, gone: { film: now + 3 * DAY } }, now + 1);
  assert.equal("film" in mac.store!, false);
  mac.store = { ...mac.store, film: { t: now + 2 } };
  assert.ok("film" in mac.send(now + 3).items);
});

test("a set of marks keeps the time each mark was first seen, so sending twice is stable", () => {
  let shadow = emptyShadow();
  const first = trackStore({ "tt1|1|1": true }, shadow, 100, undefined, false);
  shadow = first.shadow;
  const second = trackStore({ "tt1|1|1": true, "tt1|1|2": true }, shadow, 200, undefined, false);
  assert.deepEqual(second.doc.items, { "tt1|1|1": { t: 100 }, "tt1|1|2": { t: 200 } });
  assert.deepEqual(
    trackStore({ "tt1|1|1": true, "tt1|1|2": true }, second.shadow, 300, undefined, false).doc,
    second.doc,
  );
});

test("a malformed document adds nothing", () => {
  assert.deepEqual(normalizeKeyedDoc({ items: { a: { t: "x" }, b: 3 }, gone: [1] }), {
    items: {},
    gone: {},
  });
});

const sizeOf = async (p: Record<string, KeyedDoc>) => JSON.stringify(p).length;

test("a payload is trimmed by its size, the oldest entries of every store first", async () => {
  const payload: Record<string, KeyedDoc> = {
    a: { items: {}, gone: { ag: 1 } },
    b: { items: {}, gone: {} },
  };
  for (let i = 0; i < 200; i += 1) {
    payload[i % 2 ? "a" : "b"].items[`k${i}`] = { t: i, v: { name: `title ${i}` } };
  }
  const full = await sizeOf(payload);
  assert.deepEqual(await trimKeyedPayload(payload, full, sizeOf), { payload, dropped: 0 });

  const budget = Math.floor(full * 0.6);
  const fit = await trimKeyedPayload(payload, budget, sizeOf);
  assert.ok(fit && fit.dropped > 0);
  assert.ok((await sizeOf(fit.payload)) <= budget);
  const kept = [...Object.values(fit.payload.a.items), ...Object.values(fit.payload.b.items)];
  assert.equal(kept.length, 200 - fit.dropped);
  const oldestKept = Math.min(...kept.map((e) => e.t));
  assert.equal(oldestKept, fit.dropped, "exactly the oldest went");
  assert.deepEqual(fit.payload.a.gone, { ag: 1 }, "removal records go last");
  assert.equal(Object.keys(payload.a.items).length, 100, "the input is left alone");
});

test("removal records are given up only once no entry is left, the newest kept", async () => {
  const payload: Record<string, KeyedDoc> = {
    a: { items: { x: { t: 9 } }, gone: { old: 1, newer: 5 } },
  };
  const budget = await sizeOf({ a: { items: {}, gone: { newer: 5 } } });
  const fit = await trimKeyedPayload(payload, budget, sizeOf);
  assert.deepEqual(fit?.payload, { a: { items: {}, gone: { newer: 5 } } });
  assert.equal(fit?.dropped, 2);
  assert.equal(await trimKeyedPayload(payload, 5, sizeOf), null, "nothing fits");
});
