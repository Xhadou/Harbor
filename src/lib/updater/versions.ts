import { isMacDesktop, isWindowsDesktop } from "@/lib/platform";
import { githubVersionHistory } from "./github-releases";

export type VersionEntry = {
  version: string;
  date?: string;
  notes?: string;
  mac?: string;
  windows?: string;
  channel?: "beta" | "stable";
};

export const currentVersion = __APP_VERSION__;

export async function fetchVersionHistory(): Promise<VersionEntry[]> {
  return githubVersionHistory();
}

export function installerUrl(entry: VersionEntry): string | null {
  if (isMacDesktop()) return entry.mac ?? null;
  if (isWindowsDesktop()) return entry.windows ?? null;
  return null;
}
