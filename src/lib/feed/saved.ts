import { tasteKey } from "@/lib/discover/taste-scope";

/** Saved titles are each profile's own; the device-wide key held everyone's before that. */
const KEY_PREFIX = "harbor.feed.saved.";
const DEVICE_KEY = "harbor.feed.saved";

const key = () => tasteKey(KEY_PREFIX, [DEVICE_KEY]);

type Entry = { id: string; savedAt: number };

function read(): Entry[] {
  try {
    const raw = localStorage.getItem(key());
    if (!raw) return [];
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

function write(list: Entry[]) {
  try {
    localStorage.setItem(key(), JSON.stringify(list));
  } catch {
    /* ignore */
  }
}

export function isSaved(id: string): boolean {
  return read().some((e) => e.id === id);
}

export function toggleSaved(id: string): boolean {
  const list = read();
  const i = list.findIndex((e) => e.id === id);
  if (i >= 0) {
    list.splice(i, 1);
    write(list);
    return false;
  }
  list.unshift({ id, savedAt: Date.now() });
  write(list.slice(0, 200));
  return true;
}
