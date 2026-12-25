// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import { markSent, setRev } from "../src/lib/profile-sync/revs.ts";
import {
  DEFAULT,
  Device,
  held,
  newAccount,
  profile,
  service,
  writeAlone,
} from "./helpers/sync-devices.ts";

const primary = { isPrimary: true };
const own = { settingsLinked: false };
/** A device that has just been installed: a guest, and no profile of the account known yet. */
const fresh = () => new Device([profile("Guest", primary)]);
const nav = (hidden: string[]) => ({ ...DEFAULT.navCustomization, hidden });

/** Each, whichever way round the service lists its documents. */
function both(name: string, run: () => Promise<void>): void {
  for (const newestFirst of [false, true])
    test(`${name} (${newestFirst ? "newest" : "oldest"} first)`, async () => {
      newAccount(newestFirst);
      await run();
    });
}

/** Mum and Kid share their settings; as an account from 1.0.54 their documents differ. */
async function differing() {
  const mac = new Device([profile("Mum", primary), profile("Kid")]);
  await mac.sync();
  const old = held(mac, "Mum");
  writeAlone(mac, "Mum", { ...old, region: "FR" });
  writeAlone(mac, "Mum", nav(["sports"]), "nav");
  return { mac, old };
}

both("a new device takes the settings written last, whoever shares them", async () => {
  await differing();
  const pc = fresh();
  await pc.sync();
  assert.equal(pc.live.region, "FR");
  assert.deepEqual(pc.live.navCustomization, nav(["sports"]));
});

both("written last by the profile that is not on screen, too", async () => {
  const { mac, old } = await differing();
  writeAlone(mac, "Kid", { ...old, region: "DE" });
  const pc = fresh();
  await pc.sync();
  assert.equal(pc.live.region, "DE");
});

both("a change on the new device doesn't bring an old value back to the first", async () => {
  const { mac } = await differing();
  await mac.sync();
  const pc = fresh();
  await pc.sync();
  pc.set({ sfxVolume: 11 });
  await pc.sync();
  await mac.sync();
  assert.equal(mac.live.region, "FR");
  assert.equal(mac.live.sfxVolume, 11);
});

both("settings of one's own and shared ones stay apart on a new device", async () => {
  const mac = new Device([profile("Mum", { ...primary, ...own }), profile("Dad"), profile("Kid")]);
  await mac.sync();
  mac.set({ region: "FR", navCustomization: nav(["sports"]) });
  await mac.sync();
  mac.use("Dad").set({ region: "DE" });
  await mac.sync();
  mac.use("Mum").set({ sfxVolume: 13 });
  await mac.sync();
  const pc = fresh();
  await pc.sync();
  assert.equal(pc.settings("Mum").region, "FR");
  assert.equal(pc.settings("Dad").region, "DE");
  assert.equal(pc.settings("Kid").region, "DE");
  assert.deepEqual(pc.settings("Kid").navCustomization, DEFAULT.navCustomization);
  pc.use("Mum").set({ sfxVolume: 15 });
  await pc.sync();
  pc.use("Dad").set({ sfxVolume: 14 });
  await pc.sync();
  await mac.sync();
  assert.deepEqual([mac.settings("Mum").region, mac.live.sfxVolume], ["FR", 15]);
  assert.deepEqual([mac.settings("Dad").region, mac.live.sfxVolume], ["DE", 14]);
});

/** A Mac and a PC that both have the household. */
async function household(...profiles: ReturnType<typeof profile>[]) {
  const mac = new Device(profiles);
  await mac.sync();
  const pc = fresh();
  await pc.sync();
  return { mac, pc };
}

both("a profile given its own settings elsewhere gets them, and only it does", async () => {
  const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
  mac.share(false).set({ region: "FR", navCustomization: nav(["sports"]) });
  await mac.sync();
  await pc.sync();
  assert.equal(pc.settings("Mum").region, "FR");
  assert.equal(pc.settings("Kid").region, DEFAULT.region);
  assert.deepEqual(pc.live.navCustomization, DEFAULT.navCustomization);
  await pc.sync();
  await mac.sync();
  assert.equal(mac.settings("Kid").region, DEFAULT.region);
});

both("own settings from an earlier time don't come back with the switch", async () => {
  const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
  for (const name of ["Mum", "Kid"]) {
    mac.use(name).share(false).set({ region: "JP" });
    await mac.sync();
    await pc.sync();
    mac.share(true);
    await mac.sync();
    await pc.sync();
    assert.equal(pc.settings(name).region, DEFAULT.region);
    pc.use("Mum");
    mac.share(false).set({ sfxVolume: 21 });
    await mac.sync();
    await pc.sync();
    assert.deepEqual([pc.settings(name).region, pc.live.sfxVolume], [DEFAULT.region, 21], name);
    pc.use("Mum");
  }
});

both("a profile that shares again leaves nothing of its own in the shared settings", async () => {
  const mac = new Device([profile("Mum", primary), profile("Dad")]);
  await mac.sync();
  mac.use("Dad").share(false).set({ region: "JP" });
  await mac.sync();
  mac.share(true);
  await mac.sync();
  assert.equal(mac.waiting(), 0);
  assert.equal(held(mac, "Dad").region, DEFAULT.region);
  const pc = fresh();
  await pc.sync();
  assert.equal(pc.live.region, DEFAULT.region);
});

both("a setting another sharing profile puts back stays put back", async () => {
  const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
  mac.set({ region: "FR", navCustomization: nav(["sports"]) });
  await mac.sync();
  await pc.sync();
  assert.equal(pc.live.region, "FR");
  mac.use("Kid").set({ region: DEFAULT.region, navCustomization: nav(["anime"]) });
  await mac.sync();
  await pc.sync();
  assert.equal(pc.live.region, DEFAULT.region);
  assert.deepEqual(pc.live.navCustomization, nav(["anime"]));
  pc.set({ sfxVolume: 12 });
  await pc.sync();
  await mac.sync();
  assert.deepEqual([mac.live.region, mac.live.sfxVolume], [DEFAULT.region, 12]);
  const { secondaryPrivileges: _, ...mum } = held(mac, "Mum");
  assert.deepEqual(held(mac, "Kid"), mum);
});

both("a change another app wrote for one profile reaches those sharing its settings", async () => {
  const { mac, pc } = await household(profile("Mum", primary), profile("Kid"), profile("Own", own));
  writeAlone(mac, "Kid", { ...held(mac, "Kid"), region: "FR" });
  await mac.sync();
  assert.equal(held(mac, "Mum").region, "FR");
  assert.equal(held(mac, "Own").region, DEFAULT.region);
  const sent = JSON.stringify([held(mac, "Mum"), held(mac, "Kid")]);
  for (const d of [pc, mac, pc, mac]) await d.sync();
  assert.equal(JSON.stringify([held(mac, "Mum"), held(mac, "Kid")]), sent);
  assert.equal(pc.live.region, "FR");
});

both("one sharing document refused and the other taken leaves both devices alike", async () => {
  const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
  mac.set({ navCustomization: nav(["live"]) });
  await mac.sync();
  await pc.pull();
  pc.set({ navCustomization: nav(["anime"]) });
  for (const name of ["Mum", "Kid"]) {
    const { newestFirst } = service;
    if ((name === "Mum") === newestFirst) writeAlone(mac, name, nav(["sports"]), "nav");
  }
  await pc.push();
  assert.deepEqual(held(mac, "Mum", "nav"), held(mac, "Kid", "nav"));
  await mac.sync();
  await pc.sync();
  assert.deepEqual(mac.live.navCustomization, pc.live.navCustomization);
});

/** 1.0.54 on this device: it knows `value` as `name`'s document, whatever its settings are. */
async function known(mac: Device, name: string, value: unknown) {
  const key = mac.on().key(name);
  if (JSON.stringify(held(mac, name)) !== JSON.stringify(value)) writeAlone(mac, name, value);
  setRev(key, service.docs.get(key)!.rev);
  markSent(key, JSON.stringify(value));
  localStorage.removeItem("harbor.sync.shared-settings.v1");
  localStorage.removeItem(`harbor.sync.settings.agreed.${mac.id(name)}`);
}

both(
  "what 1.0.54 never sent, as Kid's document had it already, is sent at the first start",
  async () => {
    const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
    await known(mac, "Mum", { ...held(mac, "Mum"), region: "FR" });
    await mac.sync();
    assert.equal(held(mac, "Mum").region, DEFAULT.region);
    await pc.sync();
    assert.equal(pc.live.region, DEFAULT.region);
  },
);

for (const first of ["the Mac", "the PC"])
  both(
    `what was put back unsent survives a PC that starts the new version too, ${first} first`,
    async () => {
      const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
      await known(mac, "Mum", { ...held(mac, "Mum"), region: "FR" });
      await known(pc, "Mum", held(mac, "Mum"));
      await known(mac, "Mum", held(mac, "Mum"));
      pc.on().live = { ...pc.live, region: "FR" };
      pc.render();
      const order = first === "the Mac" ? [mac, pc] : [pc, mac];
      for (const d of [...order, ...order]) await d.sync();
      assert.deepEqual([mac.live.region, pc.live.region], [DEFAULT.region, DEFAULT.region]);
    },
  );

both("two devices making them alike at the same moment settle on one", async () => {
  const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
  const old = held(mac, "Mum");
  await known(mac, "Mum", { ...old, region: "FR" });
  await known(pc, "Kid", { ...held(mac, "Kid"), region: "DE" });
  mac.on().live = { ...mac.live, region: "IT" };
  pc.on().live = { ...pc.live, region: "ES" };
  const revs = () => JSON.stringify([...service.docs.values()].map((d) => [d.key, d.rev]));
  let before = "";
  for (let round = 0; round < 4; round += 1) {
    before = revs();
    await mac.pull();
    await pc.pull();
    await mac.push();
    await pc.push();
  }
  assert.equal(revs(), before, "nothing more is sent");
  assert.equal(mac.live.region, pc.live.region);
  assert.equal(held(mac, "Mum").region, held(mac, "Kid").region);
});

both("crossed documents, one won by each device, settle on one", async () => {
  const { mac, pc } = await household(profile("Mum", primary), profile("Kid"));
  mac.set({ navCustomization: nav(["live"]) });
  await mac.sync();
  await pc.sync();
  mac.set({ navCustomization: nav(["sports"]) });
  pc.set({ navCustomization: nav(["anime"]) });
  // The two pushes run through each other: the Mac's is first at Mum's, the PC's at Kid's.
  mac.drop(mac.key("Kid", "nav"));
  await mac.push();
  pc.drop(pc.key("Mum", "nav"));
  await pc.push();
  const revs = () => JSON.stringify([...service.docs.values()].map((d) => [d.key, d.rev]));
  let before = "";
  for (let round = 0; round < 5; round += 1) {
    before = revs();
    await mac.pull();
    await pc.pull();
    await mac.push();
    await pc.push();
  }
  assert.equal(revs(), before, "nothing more is sent");
  assert.deepEqual(mac.live.navCustomization, pc.live.navCustomization);
  assert.deepEqual(held(mac, "Mum", "nav"), held(mac, "Kid", "nav"));
});

both("an old cut-short document takes nothing back when the TV adds to it", async () => {
  const { mac } = await household(profile("Mum", primary), profile("Kid"));
  mac.set({ autoSkipIntro: !DEFAULT.autoSkipIntro });
  await mac.sync();
  const old = { ...cut(held(mac, "Kid")), autoSkipIntro: DEFAULT.autoSkipIntro };
  await known(mac, "Kid", old);
  writeAlone(mac, "Kid", { ...old, region: "FR" });
  await mac.sync();
  assert.equal(mac.live.autoSkipIntro, !DEFAULT.autoSkipIntro);
  assert.equal(held(mac, "Kid").autoSkipIntro, !DEFAULT.autoSkipIntro);
});

/** What 1.0.54 sends seconds after it starts: no numbers and no groups. */
const cut = (doc: Record<string, unknown>) =>
  Object.fromEntries(
    Object.entries(doc).filter(([, v]) => typeof v === "boolean" || typeof v === "string"),
  );

both("a document 1.0.54 cut short is whole again after the first start", async () => {
  const { mac } = await household(profile("Mum", primary), profile("Kid"), profile("Own", own));
  const whole = Object.keys(held(mac, "Own")).length;
  for (const name of ["Mum", "Kid", "Own"]) await known(mac, name, cut(held(mac, name)));
  await mac.sync();
  for (const name of ["Kid", "Own"]) assert.equal(Object.keys(held(mac, name)).length, whole, name);
  writeAlone(mac, "Own", { ...held(mac, "Own"), region: "FR" });
  await mac.sync();
  assert.equal(mac.settings("Own").region, "FR");
});

both("a change on the TV is taken where only a cut-short document was ever known", async () => {
  const mac = new Device([profile("Mum", primary)]);
  await mac.sync();
  const doc = cut(held(mac, "Mum"));
  writeAlone(mac, "Mum", doc);
  const pc = fresh();
  await pc.sync();
  writeAlone(mac, "Mum", { ...doc, region: "FR" });
  await pc.sync();
  assert.equal(pc.live.region, "FR");
});
