import type { VersionEntry } from "./versions";

export type InstallerMode = "download" | "browser";

export type InstallerPlatform = { tauri: boolean; mac: boolean; windows?: boolean };

export function installerMode(entry: VersionEntry, platform: InstallerPlatform): InstallerMode {
  if (!platform.tauri) return "browser";
  if (platform.mac && entry.mac) return "download";
  if (platform.windows && entry.windows) return "download";
  return "browser";
}

export function resumedInstallerPhase(mode: InstallerMode, saved: boolean): "saved" | "idle" {
  if (mode !== "browser" && saved) return "saved";
  return "idle";
}

export function installerFileName(url: string): string {
  try {
    const name = decodeURIComponent(new URL(url).pathname.split("/").pop() ?? "");
    const safe = name.replace(/[^\w.\-() ]+/g, "_").replace(/^\.+/, "");
    return safe || "harbor-installer";
  } catch {
    return "harbor-installer";
  }
}
