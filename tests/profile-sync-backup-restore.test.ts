// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import type { BackupSectionKey } from "../src/lib/backup.ts";
import { DEFAULT, Device, newAccount, profile, service } from "./helpers/sync-devices.ts";

const nav = (hidden: string[]) => ({ ...DEFAULT.navCustomization, hidden });
const primary = { isPrimary: true };
/** "other" is where the state of the sync itself goes. */
const ALL: BackupSectionKey[] = ["settings", "profiles", "other"];

/** Mum and Dad share their settings on a Mac and a PC, and the Mac makes a backup. */
async function household(parts: BackupSectionKey[], newestFirst: boolean) {
  newAccount(newestFirst);
  const mac = new Device([profile("Mum", primary), profile("Dad")]);
  await mac.sync();
  mac.set({ region: "IT", navCustomization: nav(["backup"]) });
  await mac.sync();
  const pc = new Device([profile("Guest", primary)]);
  await pc.sync();
  return { mac, pc, file: await mac.backup(parts) };
}

const show = (d: Device) =>
  ["Mum", "Dad"].map((n) => {
    const { region, navCustomization } = d.settings(n);
    return [region, ...navCustomization.hidden];
  });
const names = (d: Device) => d.profiles.map((p) => p.name).sort();
const inAccount = () => {
  const { profiles } = service.docs.get("account:profiles")!.value as {
    profiles: { name: string; deletedAt: number | null }[];
  };
  return profiles
    .filter((p) => p.deletedAt == null)
    .map((p) => p.name)
    .sort();
};

for (const newestFirst of [false, true]) {
  const order = newestFirst ? "newest first" : "oldest first";

  test(`restored settings reach the other device when the account has not moved on (${order})`, async () => {
    const { mac, pc, file } = await household(ALL, newestFirst);
    // Changed here while offline, so not sent when the backup is restored.
    mac.set({ region: "FR", navCustomization: nav(["later"]) });
    await mac.restore(file, false);
    for (const d of [mac, pc, mac, pc]) await d.sync();
    const restored = ["IT", "backup"];
    assert.deepEqual(show(mac), [restored, restored]);
    assert.deepEqual(show(pc), [restored, restored]);
    assert.equal(mac.waiting(), 0);
  });

  test(`settings restored alone are sent, though the page sent what it held as it closed (${order})`, async () => {
    const { mac, pc, file } = await household(["settings"], newestFirst);
    mac.set({ region: "FR", navCustomization: nav(["later"]) });
    await mac.sync();
    await pc.sync();
    await mac.restore(file);
    for (const d of [mac, pc, mac, pc]) await d.sync();
    const restored = ["IT", "backup"];
    assert.deepEqual(show(mac), [restored, restored]);
    assert.deepEqual(show(pc), [restored, restored]);
  });

  for (const [who, parts] of [
    ["everything", ALL],
    ["settings and profiles", ["settings", "profiles"]],
  ] as [string, BackupSectionKey[]][]) {
    test(`restored settings stand though they were changed and sent since: ${who} (${order})`, async () => {
      for (const onPc of [false, true]) {
        const { mac, pc, file } = await household(parts, newestFirst);
        (onPc ? pc : mac).set({ region: "FR", navCustomization: nav(["later"]) });
        for (const d of onPc ? [pc, mac] : [mac, pc]) await d.sync();
        await mac.restore(file);
        for (const d of [mac, pc, mac, pc]) await d.sync();
        const restored = ["IT", "backup"];
        assert.deepEqual(show(mac), [restored, restored]);
        assert.deepEqual(show(pc), [restored, restored]);
        assert.equal(mac.waiting(), 0);
      }
    });
  }

  test(`a restore gives a profile with its own settings its own back (${order})`, async () => {
    newAccount(newestFirst);
    const own = profile("Kid", { settingsLinked: false });
    const mac = new Device([profile("Mum", primary), profile("Dad"), own]);
    await mac.sync();
    mac.set({ region: "IT" });
    mac.use("Kid");
    mac.set({ region: "JP" });
    await mac.sync();
    const pc = new Device([profile("Guest", primary)]);
    await pc.sync();
    const file = await mac.backup(ALL);
    mac.set({ region: "KR" });
    mac.use("Mum");
    mac.set({ region: "FR" });
    for (const d of [mac, pc]) await d.sync();
    await mac.restore(file);
    for (const d of [mac, pc, mac, pc]) await d.sync();
    for (const d of [mac, pc])
      assert.deepEqual(
        ["Mum", "Dad", "Kid"].map((n) => d.settings(n).region),
        ["IT", "IT", "JP"],
      );
  });

  test(`the Mac's backup on the PC, after both changed, loses no profile (${order})`, async () => {
    const { mac, pc, file } = await household(ALL, newestFirst);
    pc.set({ region: "FR", navCustomization: nav(["later"]) });
    for (const d of [pc, mac]) await d.sync();
    await pc.restore(file);
    for (const d of [pc, mac, pc, mac]) await d.sync();
    for (const list of [names(mac), names(pc), inAccount()]) assert.deepEqual(list, ["Dad", "Mum"]);
    const restored = ["IT", "backup"];
    assert.deepEqual(show(mac), [restored, restored]);
    assert.deepEqual(show(pc), [restored, restored]);
  });

  test(`a backup without settings queues nothing (${order})`, async () => {
    const { mac, file } = await household(["profiles"], newestFirst);
    await mac.restore(file);
    assert.equal(mac.waiting(), 0);
  });

  test(`the Mac's backup on the PC doubles no profile (${order})`, async () => {
    const { mac, pc, file } = await household(ALL, newestFirst);
    await pc.restore(file);
    for (const d of [pc, mac, pc, mac]) await d.sync();
    for (const list of [names(mac), names(pc), inAccount()]) assert.deepEqual(list, ["Dad", "Mum"]);
    assert.deepEqual(show(pc), show(mac));
  });

  test(`a profile made after the backup is kept (${order})`, async () => {
    const { mac, pc, file } = await household(ALL, newestFirst);
    mac.profiles = [...mac.profiles, profile("Kid")];
    mac.edit(mac.id("Kid"), { color: "#22d3ee" });
    for (const d of [mac, mac, pc]) await d.sync();
    await mac.restore(file);
    for (const d of [mac, pc, mac, pc]) await d.sync();
    for (const list of [names(mac), names(pc), inAccount()])
      assert.deepEqual(list, ["Dad", "Kid", "Mum"]);
  });
}
