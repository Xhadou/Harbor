import type { SettingsSidebarItem } from "@/chrome/mac/settings-sidebar";
import type { NativeSidebarItem } from "@/chrome/mac/sidebar-items";
import type { SidebarRequest } from "./shell-pane";

// What the bridges in `chrome/mac` push, as `Payloads.swift` reads it on a Mac.

export type ShellRow = (NativeSidebarItem | SettingsSidebarItem) & { badge?: number };
export type ShellSection = { id: string; title: string | null };

export type ShellAccount = {
  name: string;
  initials: string;
  /** Behind the initials, or a ring around the picture. */
  color?: string;
  image?: string;
};

export type SidebarState = SidebarRequest & {
  items: ShellRow[];
  sections: ShellSection[];
  account?: ShellAccount;
  settings: ShellRow | null;
};

export type ToolbarState = { visible: boolean; canGoBack: boolean; searchVisible: boolean };
