import type { UsageKind } from "./book";

export type WindowUse = { kind: UsageKind; received: number; sent: number };

/** False for this device, a file on it, and an address of the home network. The native side has
 * the same rule (`counts` in src-tauri/src/usage.rs). */
export function counts(address: string): boolean {
  let url: URL;
  try {
    url = new URL(address);
  } catch {
    return false;
  }
  // "C:\film.mkv" reads as an address with the scheme "c:". Pictures made here have no host.
  if (!/^(https?|wss?|rtmps?|rtsps?|rtp|udp|mms|srt|ftp):$/.test(url.protocol)) return false;
  let host = url.hostname.toLowerCase();
  // Only the web's own schemes have their host tidied: "rtmp://192.168.1.4" comes as it is.
  host = host.replace(/^\[|\]$/g, "").replace(/\.$/, "");
  if (!host || host === "localhost" || /\.(localhost|local)$/.test(host)) return false;
  return host.includes(":") ? !homeSix(host) : !homeFour(host);
}

function homeFour(host: string): boolean {
  const parts = /^(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$/.exec(host);
  if (!parts) return false;
  const [a, b] = [Number(parts[1]), Number(parts[2])];
  return (
    a === 127 ||
    a === 10 ||
    a === 0 ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) ||
    (a === 169 && b === 254)
  );
}

function homeSix(host: string): boolean {
  if (host === "::1" || host === "::") return true;
  const mapped = /^::ffff:(?:([\d.]+)|([\da-f]{1,4}):([\da-f]{1,4}))$/.exec(host);
  if (mapped) {
    const high = parseInt(mapped[2] ?? "0", 16);
    return homeFour(mapped[1] ?? `${high >> 8}.${high & 255}.0.0`);
  }
  const first = parseInt(host.split(":")[0] || "0", 16);
  return (first & 0xfe00) === 0xfc00 || (first & 0xffc0) === 0xfe80;
}

const pending = new Map<UsageKind, WindowUse>();

/** Something the window fetched itself. */
export function noteUse(kind: UsageKind, url: string, received: number, sent = 0): void {
  if (!(received > 0 || sent > 0) || !counts(url)) return;
  const held = pending.get(kind) ?? { kind, received: 0, sent: 0 };
  pending.set(kind, { kind, received: held.received + received, sent: held.sent + sent });
}

export function takeWindowUses(): WindowUse[] {
  const uses = [...pending.values()];
  pending.clear();
  return uses;
}

// Counted where they were read; the browser's own entry for them would count them again.
const claimed = new Set<string>();

export function claimUse(kind: UsageKind, url: string, received: number): void {
  noteUse(kind, url, received);
  claimed.add(url);
  if (claimed.size > 200) claimed.delete(claimed.values().next().value!);
}

/** What the page loaded on its own: pictures, scripts, its own requests. An address that doesn't
 * allow it gives no size, and none is guessed. */
export function noteLoads(entries: readonly PerformanceEntry[], playing: boolean): void {
  for (const raw of entries) {
    const entry = raw as PerformanceResourceTiming;
    if (!(entry.transferSize > 0) || claimed.delete(entry.name)) continue;
    const film = entry.initiatorType === "video" || entry.initiatorType === "audio";
    noteUse(film ? (playing ? "film" : "trailer") : "other", entry.name, entry.transferSize);
  }
}
