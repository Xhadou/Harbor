import { invoke } from "@tauri-apps/api/core";
import { useCallback, useEffect, useRef, useState } from "react";
import { clearResurfaceCache } from "@/lib/cw-resurface";
import { clearDeadStreams } from "@/lib/dead-streams";
import { downloadsSnapshot, useDownloads } from "@/lib/download/downloads-store";
import { clearEpg } from "@/lib/iptv/epg-store";
import { clearPlaylistCache } from "@/lib/iptv/store";
import { clearSeriesInfoCache } from "@/lib/iptv/xtream-vod";
import { clearMediaCache, mediaCacheStats } from "@/lib/media-cache";
import { clearPickerCache } from "@/lib/picker-cache";
import { clearThumbCache, getThumbCacheSize } from "@/lib/remote-image-proxy";
import { useSettings } from "@/lib/settings";
import { freeStorageSpace, isPrunable } from "@/lib/storage-recovery";
import { torrentEngineHardReset } from "@/lib/torrent/local-engine";

export const CACHES = ["stream", "pictures", "lists", "temp"] as const;
export type CacheId = (typeof CACHES)[number];
export type PartId = "downloads" | CacheId;

export type StorageSizes = Record<PartId, number> & {
  settings: number;
  free: number | null;
  /** By download, with what isn't finished yet. */
  files: ReadonlyMap<string, number>;
};

/** Browser storage: what can be had again, and what is the person's own. In bytes, two a letter. */
function browserStorage(): { lists: number; settings: number } {
  let lists = 0;
  let settings = 0;
  try {
    for (let i = 0; i < localStorage.length; i += 1) {
      const key = localStorage.key(i);
      if (!key) continue;
      const bytes = 2 * (key.length + (localStorage.getItem(key)?.length ?? 0));
      if (isPrunable(key)) lists += bytes;
      else settings += bytes;
    }
  } catch {
    /* nothing to show */
  }
  return { lists, settings };
}

type NativeSizes = { files: (number | null)[]; streamCache: number; free: number | null };

export function useStorage() {
  const { settings } = useSettings();
  const { downloadDir, streamCacheDir, playerDiskCacheDir } = settings;
  const count = useDownloads().filter((item) => item.status === "done").length;
  const [sizes, setSizes] = useState<StorageSizes | null>(null);
  const asked = useRef(0);

  const refresh = useCallback(async () => {
    const turn = (asked.current += 1);
    const items = downloadsSnapshot();
    const [native, pictures, media, temp] = await Promise.all([
      (async () =>
        invoke<NativeSizes>("storage_sizes", {
          files: items.flatMap((item) => [item.path, `${item.path}.part`]),
          downloadsDir: downloadDir.trim() || (await invoke<string>("harbor_download_dir")),
          streamDir: streamCacheDir,
          playbackDir: playerDiskCacheDir,
        }))().catch(() => null),
      getThumbCacheSize().catch(() => null),
      mediaCacheStats().catch(() => null),
      invoke<number>("temp_usage_bytes").catch(() => 0),
    ]);
    if (turn !== asked.current) return;
    const files = new Map<string, number>();
    items.forEach((item, i) => {
      const bytes = (native?.files[2 * i] ?? 0) + (native?.files[2 * i + 1] ?? 0);
      if (bytes > 0) files.set(item.id, bytes);
    });
    const browser = browserStorage();
    setSizes({
      downloads: [...files.values()].reduce((sum, bytes) => sum + bytes, 0),
      stream: native?.streamCache ?? 0,
      pictures: pictures?.bytes ?? 0,
      lists: (media?.bytes ?? 0) + browser.lists,
      temp: temp || 0,
      settings: browser.settings,
      free: native?.free ?? null,
      files,
    });
  }, [downloadDir, streamCacheDir, playerDiskCacheDir]);

  useEffect(() => void refresh(), [refresh, count]);

  return { sizes, refresh };
}

/** Everything in it comes again by itself. Throws when something stayed. */
export async function clearCache(id: CacheId, playbackDir: string): Promise<void> {
  if (id === "stream") {
    if (!(await torrentEngineHardReset())) throw new Error("The stream cache stayed");
    await invoke("clear_playback_disk_cache", { dir: playbackDir.trim() || null });
  } else if (id === "pictures") {
    await clearThumbCache();
  } else if (id === "temp") {
    await invoke("temp_clear");
  } else {
    clearPickerCache();
    clearEpg();
    clearPlaylistCache();
    clearSeriesInfoCache();
    clearDeadStreams();
    clearResurfaceCache();
    freeStorageSpace();
    if (!(await clearMediaCache())) throw new Error("The lists could not be cleared");
  }
}
