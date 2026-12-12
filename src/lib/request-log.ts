import { percentile } from "./fetch-bridge-stats";

/** bridge: Rust harbor_fetch. plugin: the Tauri HTTP plugin. webview: a fetch the app made
 * itself. page: anything the page loaded on its own (images, fonts, scripts). */
export type RequestVia = "bridge" | "plugin" | "webview" | "page";

export type RequestEntry = {
  /** Start, epoch ms. */
  at: number;
  ms: number;
  via: RequestVia;
  /** Method for app requests, initiator type for page loads. */
  kind: string;
  host: string;
  path: string;
  /** HTTP status, an error kind (error, timeout, abort) or "" when unknown. */
  status: string;
  /** Response size in bytes, -1 when unknown. */
  bytes: number;
};

// Hosts whose leading labels name an account, a device or a tunnel rather than a service.
// Only the shared suffix is kept.
const ACCOUNT_HOST_SUFFIXES = [
  "elfhosted.com",
  "workers.dev",
  "fly.dev",
  "onrender.com",
  "vercel.app",
  "netlify.app",
  "railway.app",
  "deno.dev",
  "code.run",
  "trycloudflare.com",
  "cfargotunnel.com",
  "ngrok.io",
  "ngrok.app",
  "ngrok.dev",
  "ngrok-free.app",
  "ngrok-free.dev",
  "loca.lt",
  "localtunnel.me",
  "serveo.net",
  "ts.net",
  "duckdns.org",
  "ddns.net",
  "no-ip.org",
  "dynu.net",
  "github.io",
  "pages.dev",
  "herokuapp.com",
  "glitch.me",
  "replit.app",
  "repl.co",
];
const PRIVATE_HOST_SUFFIXES = [
  ".local",
  ".lan",
  ".home.arpa",
  ".internal",
  ".localdomain",
  ".home",
];

// Path parts the app's own services use for structure. Anything else could be an account
// name, an IPTV login or an add-on key, so it is masked.
const STRUCTURAL_SEGMENTS = new Set(
  [
    "api",
    "apis",
    "rest",
    "graphql",
    "sparql",
    "v1",
    "v2",
    "v3",
    "v4",
    "catalog",
    "catalogs",
    "addon_catalog",
    "meta",
    "stream",
    "streams",
    "subtitles",
    "subtitle",
    "manifest.json",
    "configure",
    "search",
    "find",
    "discover",
    "trending",
    "popular",
    "images",
    "image",
    "img",
    "t",
    "p",
    "w",
    "original",
    "w45",
    "w92",
    "w154",
    "w185",
    "w300",
    "w342",
    "w500",
    "w780",
    "w1280",
    "h632",
    "movie",
    "movies",
    "tv",
    "series",
    "show",
    "shows",
    "anime",
    "episode",
    "episodes",
    "season",
    "seasons",
    "person",
    "people",
    "title",
    "titles",
    "film",
    "collection",
    "collections",
    "genre",
    "genres",
    "keyword",
    "keywords",
    "list",
    "lists",
    "users",
    "user",
    "sync",
    "scrobble",
    "history",
    "ratings",
    "calendars",
    "calendar",
    "oauth",
    "auth",
    "token",
    "login",
    "account",
    "logo",
    "logos",
    "poster",
    "posters",
    "background",
    "backdrop",
    "fanart",
    "banner",
    "thumb",
    "thumbnail",
    "assets",
    "static",
    "cdn",
    "public",
    "favicon.ico",
    "download",
    "d",
    "dl",
    "file",
    "files",
    "torrents",
    "torrent",
    "magnet",
    "magnets",
    "unrestrict",
    "links",
    "link",
    "wiki",
    "wikipedia",
    "commons",
    "vi",
    "embed",
    "oembed",
    "watch",
    "video",
    "videos",
    "live",
    "player_api.php",
    "get.php",
    "xmltv.php",
    "epg.xml",
    "items",
    "system",
    "sessions",
    "stats.json",
    "status",
    "health",
    "info",
    "events",
    "event",
    "schedule",
    "news",
    "sports",
    "data",
    "json",
    "hls",
    "proxy",
    "api-proxy",
    "src",
    "node_modules",
    "@vite",
    "@fs",
    "@react-refresh",
  ].map((word) => word.toLowerCase()),
);

function looksSecret(label: string): boolean {
  if (label.length > 20) return true;
  if (/[=|,;:@%~+]/.test(label)) return true;
  if (/^[0-9a-f]{16,}$/i.test(label)) return true;
  if (label.length >= 16 && /\d/.test(label) && /[A-Za-z]/.test(label)) return true;
  return false;
}

function maskSegment(segment: string): string {
  if (/^\d{1,4}$/.test(segment)) return segment;
  return STRUCTURAL_SEGMENTS.has(segment.toLowerCase()) ? segment : ":id";
}

function isLoopback(hostname: string): boolean {
  return (
    hostname === "localhost" ||
    hostname.endsWith(".localhost") ||
    /^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(hostname) ||
    hostname === "[::1]"
  );
}

function maskHost(hostname: string, port: string): string {
  // Only the local streaming server's port is worth showing; elsewhere it can single out a
  // home server.
  if (isLoopback(hostname)) return port ? `localhost:${port}` : "localhost";
  if (/^\d{1,3}(?:\.\d{1,3}){3}$/.test(hostname)) {
    const lan =
      /^(?:10\.|192\.168\.|172\.(?:1[6-9]|2\d|3[01])\.|169\.254\.|100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.)/.test(
        hostname,
      );
    return lan ? "<lan-ip>" : "<ip>";
  }
  if (hostname.startsWith("[")) {
    return /^\[(?:f[cd]|fe[89ab])/i.test(hostname) ? "<lan-ip>" : "<ip>";
  }
  if (!hostname.includes(".") || PRIVATE_HOST_SUFFIXES.some((suffix) => hostname.endsWith(suffix)))
    return "<lan-host>";
  for (const suffix of ACCOUNT_HOST_SUFFIXES) {
    if (hostname === suffix) return suffix;
    if (hostname.endsWith(`.${suffix}`)) return `<account>.${suffix}`;
  }
  return hostname
    .split(".")
    .map((label) => (looksSecret(label) ? ":id" : label))
    .join(".");
}

/** Reduces an address to its host and first path part. Query strings, fragments, user
 * names, passwords and ports never leave this function; a path part that is not a known
 * structural word becomes `:id`. */
export function shortenRequestUrl(raw: string): { host: string; path: string } {
  let url: URL;
  try {
    // Page-relative requests resolve against the app's own address.
    url = new URL(raw, typeof location === "undefined" ? undefined : location.href);
  } catch {
    return { host: "(unreadable address)", path: "" };
  }
  if (url.protocol === "data:" || url.protocol === "blob:") return { host: url.protocol, path: "" };
  const scheme = url.protocol === "https:" ? "" : `${url.protocol}//`;
  const host = scheme + maskHost(url.hostname, url.port);
  const segments = url.pathname.split("/").filter(Boolean);
  if (segments.length === 0) return { host, path: "/" };
  const more = segments.length > 1 ? "/…" : "";
  return { host, path: `/${maskSegment(segments[0])}${more}` };
}

export class RequestRing {
  readonly capacity: number;
  private readonly slots: Array<RequestEntry | undefined>;
  private next = 0;
  size = 0;
  dropped = 0;

  constructor(capacity: number) {
    this.capacity = capacity;
    this.slots = Array.from<RequestEntry | undefined>({ length: capacity });
  }

  push(entry: RequestEntry): void {
    if (this.size === this.capacity) this.dropped += 1;
    else this.size += 1;
    this.slots[this.next] = entry;
    this.next = (this.next + 1) % this.capacity;
  }

  newestFirst(): RequestEntry[] {
    const out: RequestEntry[] = [];
    for (let i = 1; i <= this.size; i += 1) {
      const entry = this.slots[(this.next - i + this.capacity) % this.capacity];
      if (entry) out.push(entry);
    }
    return out;
  }
}

/** URLs the app is fetching from the web view itself. The page's own timing entry for such a
 * fetch would repeat the app's entry, so the observer skips one match per expected URL. */
export class PendingFetches {
  private readonly counts = new Map<string, number>();
  private readonly order: string[] = [];
  private readonly limit: number;

  constructor(limit: number) {
    this.limit = limit;
  }

  expect(url: string): void {
    this.counts.set(url, (this.counts.get(url) ?? 0) + 1);
    this.order.push(url);
    if (this.order.length > this.limit) this.release(this.order.shift()!);
  }

  take(url: string): boolean {
    if (!this.counts.has(url)) return false;
    this.release(url);
    const index = this.order.indexOf(url);
    if (index >= 0) this.order.splice(index, 1);
    return true;
  }

  private release(url: string): void {
    const count = this.counts.get(url) ?? 0;
    if (count <= 1) this.counts.delete(url);
    else this.counts.set(url, count - 1);
  }
}

export type LongTaskRow = { minute: number; count: number; ms: number };

export class LongTaskTally {
  private readonly minutes = new Map<number, LongTaskRow>();
  totalCount = 0;
  totalMs = 0;
  private readonly keepMinutes: number;

  constructor(keepMinutes: number) {
    this.keepMinutes = keepMinutes;
  }

  record(atMs: number, durationMs: number): void {
    const minute = Math.floor(atMs / 60_000);
    let row = this.minutes.get(minute);
    if (!row) {
      row = { minute, count: 0, ms: 0 };
      this.minutes.set(minute, row);
      for (const key of this.minutes.keys()) {
        if (key <= minute - this.keepMinutes) this.minutes.delete(key);
      }
    }
    row.count += 1;
    row.ms += Math.round(durationMs);
    this.totalCount += 1;
    this.totalMs += Math.round(durationMs);
  }

  rows(): LongTaskRow[] {
    return [...this.minutes.values()].sort((a, b) => a.minute - b.minute);
  }
}

export type RequestLogInput = {
  /** App requests (safeFetch), newest first. */
  app: RequestEntry[];
  /** What the page loaded itself, newest first. */
  page: RequestEntry[];
  dropped: { app: number; page: number };
  capacity: { app: number; page: number };
  appVersion: string;
  os: string;
  now: number;
  memory: string;
  longTasks: { supported: boolean; rows: LongTaskRow[]; totalCount: number; totalMs: number };
  ipc: { count: number; ms: number };
};

const SLOWEST = 40;

function isFailure(status: string): boolean {
  if (status === "error" || status === "timeout" || status === "abort") return true;
  const code = Number(status);
  return Number.isFinite(code) && code >= 400;
}

function clock(at: number): string {
  return new Date(at).toISOString().slice(11, 23);
}

function size(bytes: number): string {
  if (bytes < 0) return "-";
  if (bytes < 1024) return `${bytes}B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)}KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)}MB`;
}

function line(e: RequestEntry): string {
  return [
    clock(e.at),
    `${Math.round(e.ms)}ms`.padStart(8, " "),
    (e.status || "-").padEnd(7, " "),
    e.via.padEnd(7, " "),
    e.kind.padEnd(14, " "),
    size(e.bytes).padStart(8, " "),
    `${e.host}${e.path}`,
  ].join("  ");
}

/** The plain-text export. */
export function formatRequestLog(input: RequestLogInput): string {
  const entries = input.app.concat(input.page).sort((a, b) => b.at - a.at);
  const out: string[] = [];
  out.push("Harbor request log");
  out.push(`App: ${input.appVersion}`);
  out.push(`OS: ${input.os}`);
  out.push(`Time: ${new Date(input.now).toISOString()}`);
  out.push(`Memory: ${input.memory}`);
  if (input.longTasks.supported) {
    const lt = input.longTasks;
    out.push(`Long tasks: ${lt.totalCount} since launch, ${lt.totalMs}ms in total`);
    for (const row of lt.rows.slice(-15)) {
      out.push(`  ${clock(row.minute * 60_000).slice(0, 5)}  ${row.count} tasks  ${row.ms}ms`);
    }
  } else {
    out.push("Long tasks: not measured by this web view");
  }
  if (input.ipc.count > 0) {
    out.push(`Native calls seen by the page: ${input.ipc.count}, ${input.ipc.ms}ms in total`);
  }
  out.push(
    `App requests kept: ${input.app.length} (the last ${input.capacity.app}; ${input.dropped.app} older ones dropped)`,
  );
  out.push(
    `Page loads kept: ${input.page.length} (the last ${input.capacity.page}; ${input.dropped.page} older ones dropped)`,
  );
  out.push(
    "Addresses are shortened to the host and the first path part; query strings are removed and unknown parts show as :id.",
  );
  out.push("Columns: time (UTC), duration, status, route, method or type, size, address.");
  out.push("");

  if (entries.length === 0) {
    out.push("(no requests recorded yet)");
    return out.join("\n");
  }

  out.push(`SLOWEST ${SLOWEST}`);
  const slowest = entries
    .slice()
    .sort((a, b) => b.ms - a.ms)
    .slice(0, SLOWEST);
  for (const e of slowest) out.push(`  ${line(e)}`);
  out.push("");

  out.push("PER HOST (slowest p95 first)");
  out.push("  count  median     p95  failures  host");
  const byHost = new Map<string, { times: number[]; failures: number }>();
  for (const e of entries) {
    let bucket = byHost.get(e.host);
    if (!bucket) {
      bucket = { times: [], failures: 0 };
      byHost.set(e.host, bucket);
    }
    bucket.times.push(e.ms);
    if (isFailure(e.status)) bucket.failures += 1;
  }
  const hostRows = [...byHost].map(([host, bucket]) => {
    const sorted = bucket.times.sort((a, b) => a - b);
    return {
      host,
      count: sorted.length,
      median: percentile(sorted, 0.5),
      p95: percentile(sorted, 0.95),
      failures: bucket.failures,
    };
  });
  hostRows.sort((a, b) => b.p95 - a.p95 || b.count - a.count);
  for (const row of hostRows) {
    out.push(
      `  ${String(row.count).padStart(5, " ")}  ${`${row.median}ms`.padStart(6, " ")}  ${`${row.p95}ms`.padStart(6, " ")}  ${String(row.failures).padStart(8, " ")}  ${row.host}`,
    );
  }
  out.push("");

  out.push("ALL REQUESTS (newest first)");
  for (const e of entries) out.push(`  ${line(e)}`);
  return out.join("\n");
}

// Separate rings, so a screen full of posters cannot push the app's own requests out.
const appRing = new RequestRing(300);
const pageRing = new RequestRing(300);
const pendingFetches = new PendingFetches(200);
const longTasks = new LongTaskTally(60);
const ipc = { count: 0, ms: 0 };
let longTasksSupported = false;
let started = false;

export function recordRequest(
  via: RequestVia,
  kind: string,
  url: string,
  startedAt: number,
  status: string,
  bytes = -1,
): void {
  const { host, path } = shortenRequestUrl(url);
  appRing.push({ at: startedAt, ms: Date.now() - startedAt, via, kind, host, path, status, bytes });
}

/** Call before the web view fetches `url` for the app, so the page entry is not counted twice. */
export function expectPageFetch(url: string): void {
  if (!started) return;
  try {
    pendingFetches.expect(new URL(url, location.href).href);
  } catch {}
}

type ResourceEntry = PerformanceResourceTiming & { responseStatus?: number };

function onResources(list: PerformanceObserverEntryList): void {
  const origin = performance.timeOrigin;
  for (const raw of list.getEntries()) {
    const entry = raw as ResourceEntry;
    const name = entry.name;
    // Native calls travel as page requests; harbor_fetch is already logged with its target.
    if (name.startsWith("ipc:") || name.startsWith("http://ipc.localhost")) {
      ipc.count += 1;
      ipc.ms += Math.round(entry.duration);
      continue;
    }
    const initiator = entry.initiatorType;
    if ((initiator === "fetch" || initiator === "xmlhttprequest") && pendingFetches.take(name))
      continue;
    const { host, path } = shortenRequestUrl(name);
    pageRing.push({
      at: Math.round(origin + entry.startTime),
      ms: entry.duration,
      via: "page",
      kind: entry.initiatorType || "other",
      host,
      path,
      status: entry.responseStatus ? String(entry.responseStatus) : "",
      bytes: entry.transferSize > 0 ? entry.transferSize : -1,
    });
  }
}

function onLongTasks(list: PerformanceObserverEntryList): void {
  const origin = performance.timeOrigin;
  for (const entry of list.getEntries()) longTasks.record(origin + entry.startTime, entry.duration);
}

/** Starts watching what the page loads and how long the main thread blocks. Kept in memory
 * only; nothing is written anywhere until the user exports it. */
export function startRequestLog(): void {
  if (started || typeof PerformanceObserver === "undefined") return;
  started = true;
  const types = (PerformanceObserver.supportedEntryTypes ?? []) as readonly string[];
  try {
    if (types.includes("resource"))
      new PerformanceObserver(onResources).observe({ type: "resource", buffered: true });
  } catch {}
  try {
    if (types.includes("longtask")) {
      new PerformanceObserver(onLongTasks).observe({ type: "longtask", buffered: true });
      longTasksSupported = true;
    }
  } catch {}
}

async function memoryLine(): Promise<string> {
  const { ensureNativeMemory, getNativeMem } = await import("./native-memory");
  await ensureNativeMemory().catch(() => {});
  const m = getNativeMem();
  if (m.total <= 0) return "not available";
  const phys = m.totalPhys > 0 ? ` of ${(m.totalPhys / 1024 ** 3).toFixed(1)} GB` : "";
  return `harbor ${Math.round(m.harborRss)} MB, web view ${Math.round(m.webviewRss)} MB, total ${Math.round(m.total)} MB${phys}`;
}

export async function buildRequestLogText(): Promise<string> {
  const [{ APP_VERSION, BUILD_ID }, { readOsInfo }, memory] = await Promise.all([
    import("./build-info"),
    import("./bug-report"),
    memoryLine().catch(() => "not available"),
  ]);
  const os = await readOsInfo().catch(() => ({ os: "unknown", osVersion: "" }));
  return formatRequestLog({
    app: appRing.newestFirst(),
    page: pageRing.newestFirst(),
    dropped: { app: appRing.dropped, page: pageRing.dropped },
    capacity: { app: appRing.capacity, page: pageRing.capacity },
    appVersion: `${APP_VERSION} (${BUILD_ID})`,
    os: os.osVersion ? `${os.os} ${os.osVersion}` : os.os,
    now: Date.now(),
    memory,
    longTasks: {
      supported: longTasksSupported,
      rows: longTasks.rows(),
      totalCount: longTasks.totalCount,
      totalMs: longTasks.totalMs,
    },
    ipc: { ...ipc },
  });
}
