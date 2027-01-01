import { safeFetch } from "@/lib/safe-fetch";
import {
  normalizeReleaseTag,
  WINDOWS_INSTALLER,
  type GithubRelease,
  type ReleaseLine,
} from "./github-release-format";
import type { UpdateChannel } from "./channel";

const API = "https://api.github.com/repos/Xhadou/Loaf/releases";
const RELEASES = "https://github.com/Xhadou/Loaf/releases";
// The project was called Harbor until 2027. GitHub gives the name it has now in every answer, so a
// filter for one name alone finds nothing after a rename.
const DOWNLOADS = /^https:\/\/github\.com\/Xhadou\/(?:Harbor|Loaf)\/releases\/download\//;

export function compareReleaseVersions(a: string, b: string): number {
  const left = a
    .replace(/^v/i, "")
    .split(/[.\-+]/)
    .slice(0, 3)
    .map(Number);
  const right = b
    .replace(/^v/i, "")
    .split(/[.\-+]/)
    .slice(0, 3)
    .map(Number);
  if (
    left.length !== 3 ||
    right.length !== 3 ||
    [...left, ...right].some((n) => !Number.isSafeInteger(n))
  )
    return 0;
  for (let i = 0; i < 3; i++) if (left[i] !== right[i]) return left[i] - right[i];
  return 0;
}

export function selectGithubUpdate(
  releases: GithubRelease[],
  installed: string,
  preference: UpdateChannel = "stable",
  line: ReleaseLine = "mac",
) {
  return (
    releases
      .flatMap((raw) => {
        if (!raw || raw.draft || typeof raw.tag_name !== "string") return [];
        const parsed = normalizeReleaseTag(raw.tag_name, line);
        if (!parsed || compareReleaseVersions(parsed.version, installed) <= 0) return [];
        const channel = raw.prerelease ? ("beta" as const) : parsed.channel;
        if (preference === "stable" && channel === "beta") return [];
        return [{ ...parsed, channel, raw }];
      })
      .sort((a, b) => compareReleaseVersions(b.version, a.version))[0] ?? null
  );
}

type Asset = NonNullable<GithubRelease["assets"]>[number];

function usableAssets(raw: GithubRelease): Asset[] {
  return (Array.isArray(raw.assets) ? raw.assets : []).filter(
    (asset) =>
      typeof asset.name === "string" &&
      typeof asset.browser_download_url === "string" &&
      DOWNLOADS.test(asset.browser_download_url) &&
      /^(?:harbor|loaf)[-_]/i.test(asset.name) &&
      !/legacy|uninstall/i.test(asset.name),
  );
}

const BINARY = /\.(?:exe|dmg|msi|app\.tar\.gz|deb|rpm|appimage)$/i;

export function releaseIsComplete(raw: GithubRelease): boolean {
  return usableAssets(raw).some(
    (asset) => BINARY.test(asset.name!) && !/\.sig$/i.test(asset.name!),
  );
}

function windowsInstaller(raw: GithubRelease): Asset | null {
  return usableAssets(raw).find((asset) => WINDOWS_INSTALLER.test(asset.name!)) ?? null;
}

const MAC_ARCHITECTURES: Record<string, RegExp> = {
  "darwin-aarch64": /(?:^|[-_])(?:aarch64|arm64)(?=[-_.]|$)/i,
  "darwin-x86_64": /(?:^|[-_])(?:x64|x86_64|amd64|intel)(?=[-_.]|$)/i,
};

export function githubDownloadAsset(raw: GithubRelease, platformKey: string | null | undefined) {
  if (platformKey === "windows-x86_64") return windowsInstaller(raw);
  const architecture = platformKey ? MAC_ARCHITECTURES[platformKey] : undefined;
  if (!architecture) return null;
  const candidates = usableAssets(raw).filter((asset) => /\.dmg$/i.test(asset.name!));
  return (
    candidates.find((asset) => architecture.test(asset.name!)) ??
    candidates.find((asset) => /(?:^|[-_])universal(?=[-_.]|$)/i.test(asset.name!)) ??
    null
  );
}

async function fetchRelease(url: string) {
  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 15_000);
  try {
    return await safeFetch(url, {
      headers: { Accept: "application/vnd.github+json" },
      cache: "no-store",
      signal: controller.signal,
    });
  } finally {
    clearTimeout(timeout);
  }
}

/** `platformKey` names this machine the way release assets do, as in "darwin-aarch64". */
export async function discoverGithubUpdate(
  installed: string,
  platformKey: string | null,
  preference: UpdateChannel = "stable",
) {
  const releases: GithubRelease[] = [];
  for (let page = 1; ; page++) {
    const response = await fetchRelease(`${API}?per_page=100&page=${page}`);
    if (!response.ok)
      throw new Error(`GitHub update check failed (HTTP ${response.status}). Try again later.`);
    const batch: unknown = await response.json();
    if (!Array.isArray(batch)) throw new Error("GitHub returned an invalid releases list.");
    releases.push(...batch);
    if (batch.length < 100) break;
  }
  const line: ReleaseLine = platformKey?.startsWith("windows-") ? "windows" : "mac";
  const complete = releases.filter((raw) =>
    line === "windows" ? windowsInstaller(raw) !== null : releaseIsComplete(raw),
  );
  const selected = selectGithubUpdate(complete, installed, preference, line);
  if (!selected) return null;
  const { raw, version, channel } = selected;
  const asset = githubDownloadAsset(raw, platformKey);
  const url = asset?.browser_download_url ?? `${RELEASES}/tag/${encodeURIComponent(raw.tag_name!)}`;
  const notes = typeof raw.body === "string" ? raw.body : null;
  // What the in-app update fetches, so the card can say how large it is: the app's archive on
  // the Mac, the installer itself on Windows.
  const archive = platformKey?.startsWith("darwin-")
    ? usableAssets(raw).find((entry) => /\.app\.tar\.gz$/i.test(entry.name!))
    : line === "windows"
      ? asset
      : undefined;
  const size = archive?.size ?? null;
  return { version, channel, notes, url, size };
}
