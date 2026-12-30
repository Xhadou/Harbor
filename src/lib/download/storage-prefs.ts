import { DELETE_WATCHED, type DeleteWatched } from "@/lib/usage/storage-rules";

/** This device's own: its disk, its downloads. Never in the account or a backup, which take
 * only keys that begin with "harbor.". */
const KEY = "harbor-internal.storage.v1";

type StoragePrefs = {
  /** For all downloads, in gigabytes. */
  limitGb: number | null;
  /** By profile: everybody says yes to losing their own downloads, and to no one else's. */
  deleteWatched: Record<string, DeleteWatched>;
};

function read(): StoragePrefs {
  try {
    const raw = JSON.parse(localStorage.getItem(KEY) ?? "{}") as Partial<StoragePrefs>;
    const limit = raw.limitGb;
    return {
      limitGb: typeof limit === "number" && limit > 0 ? limit : null,
      deleteWatched: Object.fromEntries(
        Object.entries(raw.deleteWatched ?? {}).filter(([, rule]) => DELETE_WATCHED.includes(rule)),
      ),
    };
  } catch {
    return { limitGb: null, deleteWatched: {} };
  }
}

function write(next: StoragePrefs): void {
  try {
    localStorage.setItem(KEY, JSON.stringify(next));
  } catch {
    /* as it was */
  }
}

export const downloadsLimitGb = (): number | null => read().limitGb;

export function setDownloadsLimitGb(limitGb: number | null): void {
  write({ ...read(), limitGb });
}

export const deleteWatchedRule = (profile: string): DeleteWatched =>
  read().deleteWatched[profile] ?? "never";

export function setDeleteWatchedRule(profile: string, rule: DeleteWatched): void {
  const prefs = read();
  const { [profile]: _before, ...others } = prefs.deleteWatched;
  write({
    ...prefs,
    deleteWatched: rule === "never" ? others : { ...others, [profile]: rule },
  });
}
