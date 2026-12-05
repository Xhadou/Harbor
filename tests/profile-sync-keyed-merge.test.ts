// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import {
  capKeyedDoc,
  emptyShadow,
  mergeKeyed,
  normalizeKeyedDoc,
  trackStore,
  type Shadow,
} from "../src/lib/profile-sync/keyed-merge.ts";

const stamp = (v: unknown) => (v as { t?: number }).t;

/** One device's store and shadow, with the two operations the sync layer performs on it. */
function device(store: Record<string, unknown> = {}) {
  const d = {
    store,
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

  mac.store = {};
  const sent = mac.send(10);
  assert.deepEqual(sent.gone, {});
  tv.receive(sent, 11);
  assert.deepEqual(Object.keys(tv.store).sort(), ["a", "b"]);

  // And the history returns to the Mac the next time the TV's copy arrives.
  mac.receive(tv.send(12), 13);
  assert.deepEqual(Object.keys(mac.store).sort(), ["a", "b"]);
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

test("a malformed document adds nothing, and a long one is cut to its newest entries", () => {
  assert.deepEqual(normalizeKeyedDoc({ items: { a: { t: "x" }, b: 3 }, gone: [1] }), {
    items: {},
    gone: {},
  });
  const doc = { items: { a: { t: 1 }, b: { t: 3 }, c: { t: 2 } }, gone: { z: 9 } };
  assert.deepEqual(capKeyedDoc(doc, 2), { items: { b: { t: 3 }, c: { t: 2 } }, gone: { z: 9 } });
});
