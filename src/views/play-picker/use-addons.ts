import { useEffect, useState } from "react";
import { fetchInstalledAddons, fetchManifestAt, filterEnabled } from "@/lib/addon-store";
import { getUserAddonsRaw, lastKnownUserAddons, withDebridKeys, type Addon } from "@/lib/addons";
import { resolveEffectiveStremioAuthKey } from "@/lib/auth";
import { isNuvioSignedIn, isNuvioProviderActive } from "@/lib/nuvio/nuvio-client";
import { fetchNuvioAddons } from "@/lib/nuvio/nuvio-sync";
import { recordStremioAddons, recordNuvioAddons } from "@/lib/nuvio/nuvio-addon-registry";
import { applyOrderToItems, loadDisplayOrder } from "@/lib/addons-store/reorder";
import type { useSettings } from "@/lib/settings";
import {
  loadStreamPlugins,
  pluginAddons,
  pluginListKey,
  setStreamPluginConfig,
  subscribeStreamPluginList,
} from "@/lib/streams/plugins";

type Settings = ReturnType<typeof useSettings>["settings"];

function hasAnyResources(a: Addon): boolean {
  return (a.manifest.resources ?? []).length > 0;
}

function declaresStream(a: Addon): boolean {
  return (a.manifest.resources ?? []).some((r) =>
    typeof r === "string" ? r === "stream" : r.name === "stream",
  );
}

async function resolveManifests(addons: Addon[]): Promise<Addon[]> {
  return Promise.all(
    addons.map(async (a) => {
      if (hasAnyResources(a)) return a;
      const manifest = await fetchManifestAt(a.transportUrl).catch(() => null);
      return manifest ? { ...a, manifest } : a;
    }),
  );
}

export function useAddons(
  authKey: string | null,
  settings: Settings,
): {
  addons: Addon[] | null;
  userHasStreamAddons: boolean;
} {
  const [addons, setAddons] = useState<Addon[] | null>(null);
  const [userHasStreamAddons, setUserHasStreamAddons] = useState(false);
  const [pluginTick, setPluginTick] = useState(0);
  const [nuvioTick, setNuvioTick] = useState(0);
  const [addonsTick, setAddonsTick] = useState(0);
  useEffect(() => {
    const onNuvioChange = () => setNuvioTick((n) => n + 1);
    window.addEventListener("harbor:nuvio-profile-changed", onNuvioChange);
    window.addEventListener("harbor:nuvio-state-changed", onNuvioChange);
    window.addEventListener("harbor:nuvio-addons-changed", onNuvioChange);
    window.addEventListener("harbor:account-provider-changed", onNuvioChange);
    return () => {
      window.removeEventListener("harbor:nuvio-profile-changed", onNuvioChange);
      window.removeEventListener("harbor:nuvio-state-changed", onNuvioChange);
      window.removeEventListener("harbor:nuvio-addons-changed", onNuvioChange);
      window.removeEventListener("harbor:account-provider-changed", onNuvioChange);
    };
  }, []);
  // An addon added while the picker is open (the "add a streaming source"
  // dialog does that) must reach it without a reload.
  useEffect(() => {
    const onAddonsChange = () => setAddonsTick((n) => n + 1);
    window.addEventListener("harbor:addons-changed", onAddonsChange);
    return () => window.removeEventListener("harbor:addons-changed", onAddonsChange);
  }, []);
  useEffect(() => {
    let last = pluginListKey();
    return subscribeStreamPluginList(() => {
      const next = pluginListKey();
      if (next === last) return;
      last = next;
      setPluginTick((n) => n + 1);
    });
  }, []);
  useEffect(() => {
    let cancelled = false;
    const debridKeys = {
      rdKey: settings.rdKey,
      tbKey: settings.tbKey,
      adKey: settings.adKey,
      pmKey: settings.pmKey,
      dlKey: settings.dlKey,
    };
    let shown: string | null = null;
    const isNuvio = isNuvioProviderActive();
    const nuvioAddonMode = settings.nuvioAddonMode ?? "separate";
    const stremioKey =
      !isNuvio || nuvioAddonMode === "combined" ? resolveEffectiveStremioAuthKey(authKey) : null;
    const wantsNuvio = (isNuvio || nuvioAddonMode === "combined") && isNuvioSignedIn();
    const publish = async (account: Addon[], nuvio: Addon[]) => {
      const stremioAddons = filterEnabled(account);
      const nuvioAddons = filterEnabled(nuvio);
      const installed = filterEnabled(await fetchInstalledAddons().catch(() => []));
      if (cancelled) return;
      if (!isNuvio || nuvioAddonMode === "combined") {
        recordStremioAddons(stremioAddons);
      }
      if (nuvioAddons.length > 0) recordNuvioAddons(nuvioAddons);
      const merged: Addon[] = [];
      const idxByUrl = new Map<string, number>();
      const candidateAddons =
        isNuvio && nuvioAddonMode === "separate"
          ? [...nuvioAddons, ...installed]
          : !isNuvio
            ? [...stremioAddons, ...installed]
            : [...stremioAddons, ...nuvioAddons, ...installed];
      for (const a of candidateAddons) {
        const existingIdx = idxByUrl.get(a.transportUrl);
        if (existingIdx === undefined) {
          idxByUrl.set(a.transportUrl, merged.length);
          merged.push(a);
          continue;
        }
        if (!hasAnyResources(merged[existingIdx]) && hasAnyResources(a)) {
          merged[existingIdx] = a;
        }
      }
      const resolved = await resolveManifests(merged);
      if (cancelled) return;
      merged.length = 0;
      merged.push(...resolved);
      const savedOrder = loadDisplayOrder();
      if (savedOrder.length > 0) {
        const ordered = applyOrderToItems(merged, savedOrder);
        merged.length = 0;
        merged.push(...ordered);
      }
      const userStreamCount = merged.filter(declaresStream).length;
      const list = withDebridKeys(merged, debridKeys);
      console.info(
        `[picker] authKey=${authKey ? "yes" : "no"} tbKey=${settings.tbKey ? "set" : "EMPTY"} stremioAddons=${stremioAddons.length} installed=${installed.length} merged=${merged.length} userStreamCount=${userStreamCount}`,
      );
      // The store is read even while the switch keeps the extensions back: an item that names the
      // plugin that listed it is still that plugin's to answer, and answering needs the installed
      // set. Reading it starts no runtime; only querying one does.
      await loadStreamPlugins();
      if (cancelled) return;
      setStreamPluginConfig({ tmdbKey: settings.tmdbKey });
      if (settings.pluginsEnabled) {
        // The switch holds back the extensions that have a page of their own. A plugin with no rows
        // of its own is asked either way: holding it back would leave it unreachable.
        list.push(
          ...pluginAddons({
            groupByRepo: settings.pluginsGroupByRepo,
            includeExtensions: settings.pluginsOutsideTab,
          }),
        );
        void import("@/lib/plugins/auto-check").then((m) =>
          m.schedulePluginAutoCheck(settings.pluginsAutoCheck),
        );
      }
      console.info(
        `[picker] final addon list (${list.length}): ${list.map((a) => a.manifest.name).join(", ")}`,
      );
      // A new list starts the source search over, so an unchanged one is not handed out.
      const signature = JSON.stringify(list.map((a) => [a.transportUrl, a.manifest]));
      if (signature === shown) return;
      shown = signature;
      setUserHasStreamAddons(userStreamCount > 0);
      setAddons(list);
    };
    (async () => {
      const fresh = stremioKey ? getUserAddonsRaw(stremioKey).catch(() => null) : null;
      const known = stremioKey ? lastKnownUserAddons(stremioKey) : null;
      if (known && !wantsNuvio) await publish(known, []);
      const nuvio = wantsNuvio ? await fetchNuvioAddons().catch(() => []) : [];
      // Read again: a removal made meanwhile has already left the last known list.
      const account = stremioKey ? ((await fresh) ?? lastKnownUserAddons(stremioKey) ?? []) : [];
      if (cancelled) return;
      await publish(account, nuvio);
    })();
    return () => {
      cancelled = true;
    };
  }, [
    authKey,
    settings.rdKey,
    settings.tbKey,
    settings.adKey,
    settings.pmKey,
    settings.dlKey,
    settings.tmdbKey,
    settings.pluginsEnabled,
    settings.pluginsOutsideTab,
    settings.pluginsGroupByRepo,
    pluginTick,
    nuvioTick,
    addonsTick,
    settings.nuvioAddonMode,
    settings.accountProvider,
  ]);

  return { addons, userHasStreamAddons };
}
