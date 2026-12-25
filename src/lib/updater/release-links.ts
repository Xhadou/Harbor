import { isWindowsDesktop } from "@/lib/platform";

export const REPO_URL = "https://github.com/Xhadou/Harbor";

/**
 * Where to get Harbor by hand. The repository's list also holds the Mac's and the TV's releases,
 * so on Windows it is narrowed to those that say "Windows" in their title.
 */
export function releasesUrl(windows: boolean): string {
  return `${REPO_URL}/releases${windows ? "?q=windows&expanded=true" : ""}`;
}

/** The page of one version, under the tag this computer's releases carry. */
export function releasePageUrl(version: string, windows: boolean): string {
  return `${REPO_URL}/releases/tag/${windows ? "win-v" : "v"}${version}`;
}

export const RELEASES_URL = releasesUrl(isWindowsDesktop());
export const TERMS_URL = `${REPO_URL}/blob/HEAD/TERMS.md`;
export const PRIVACY_URL = `${REPO_URL}/blob/HEAD/PRIVACY.md`;
export const ISSUES_URL = "https://github.com/Xhadou/Harbor/issues/new";
