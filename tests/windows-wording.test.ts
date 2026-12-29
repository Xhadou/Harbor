import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import test from "node:test";
import { MENU_KEYS } from "../src/chrome/windows/menu-keys.ts";
import { LANGUAGES } from "../src/lib/i18n/languages.ts";
import { registerWording, t } from "../src/lib/i18n/translate.ts";
import { absentSettings } from "../src/lib/mac-chrome.ts";
import { DEFAULT } from "../src/lib/settings/defaults.ts";
import { WINDOWS_WORDING } from "../src/lib/windows-wording.ts";

const MAC = /\bMac\b|macOS|Finder|\bDock\b|Keychain|menu bar|⌘|Command\b|Control-click/;
const LANGS = LANGUAGES.map(({ code }) => code).filter((code) => code !== "en");

/** Texts that name the Mac and are right to, or never reach a Windows screen. */
const ALLOWED: Record<string, string[]> = {
  // Another computer that really is a Mac, in the list of devices.
  "src/components/play-on-lan.ts": ["Mac"],
  "src/lib/profile-sync/sessions.ts": ["Mac", "macOS"],
  "src/views/account/vault-unlock-card.tsx": ["Mac"],
  "src/views/account/active-sessions.tsx": ["macOS"],
  // What system the report or the About page is written on.
  "src/lib/bug-report.ts": ["macOS"],
  "src/views/settings/advanced-panel/about-tab.tsx": ["macOS (Tauri 2 / WebKit)"],
  // Shown on a Mac alone.
  "src/components/update/edition-card.tsx": ["Harbor has a new Mac app", "Made for the Mac:"],
  "src/views/settings/edition-section.tsx": [
    "Harbor for the Mac comes in two",
    "Made for the Mac:",
  ],
  "src/chrome/context-page-navigation.tsx": ["⌘R"],
  "src/lib/hotkeys.ts": ["⌘"],
  "src/views/settings/hotkeys-panel.tsx": ["Ctrl / ⌘ + Scroll"],
  "src/views/settings/licenses-panel.tsx": ["Mac app notices"],
  "src/views/settings/shaders-panel/shader-card.tsx": [
    "Not verified on macOS yet. It needs the gpu-next renderer, which is reliable on Windows.",
  ],
  "src/views/settings/tray-row.tsx": ["Stop playback when you minimize Harbor to the Dock."],
  // HDR settings, which Windows does not have (`lib/player/hdr.ts`).
  "src/lib/player/shader-catalog.ts": ["High quality HDR to SDR tone and gamut mapping"],
  "src/views/settings/player-panel/engine-section.tsx": ["Sends HDR to the display through macOS"],
  // What Settings search listens for.
  "src/views/settings/nav.tsx": ["keep menu bar"],
};

function sources(dir: URL, out: URL[] = []): URL[] {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (entry.name !== "i18n") sources(new URL(`${entry.name}/`, dir), out);
    } else if (/\.tsx?$/.test(entry.name)) out.push(new URL(entry.name, dir));
  }
  return out;
}

test("every text that names something of the Mac has its Windows words", () => {
  const root = new URL("../", import.meta.url);
  const left: string[] = [];
  let found = 0;
  for (const file of sources(new URL("src/", root))) {
    const path = file.pathname.slice(root.pathname.length);
    const code = readFileSync(file, "utf8")
      .replace(/\/\*[\s\S]*?\*\//g, "")
      .replace(/^\s*\/\/.*$/gm, "");
    if (path === "src/lib/windows-wording.ts") continue;
    for (const match of code.matchAll(/(["'`])((?:\\.|(?!\1)[^\\\n])+)\1/g)) {
      const text = match[2].replace(/\\(["'])/g, "$1");
      if (!MAC.test(text) || text.startsWith("@/")) continue;
      found++;
      if (Object.hasOwn(WINDOWS_WORDING, text)) continue;
      if (ALLOWED[path]?.some((allowed) => text.startsWith(allowed))) continue;
      left.push(`${path}: ${text}`);
    }
  }
  assert.ok(found > 15, `only found ${found} such texts, the scanner is broken`);
  assert.deepEqual(left, []);
});

test("no Windows text names something of the Mac, in any language", async () => {
  const texts = [
    ...Object.values(WINDOWS_WORDING),
    ...MENU_KEYS.map(({ label }) => label),
    "Show sidebar",
    "Hide sidebar",
    "Sidebar",
    "Maximize",
    "Restore",
    "This one can't be changed.",
    "Close to the system tray",
    "Harbor links",
    "Open harbor:// links in this app",
    "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.",
  ];
  for (const text of texts) assert.doesNotMatch(text, MAC);
  for (const lang of LANGS) {
    const catalog = (await import(`../src/lib/i18n/locales/${lang}.ts`)).default;
    for (const text of texts) {
      assert.ok(catalog[text]?.trim(), `${lang} has no "${text}"`);
      assert.doesNotMatch(catalog[text], MAC, `${lang}: ${text}`);
      assert.equal(catalog[text].includes("{username}"), text.includes("{username}"), lang);
    }
  }
});

test("the Windows words are what the app shows once they are in use", () => {
  const text = "Re-apply to the Dock now";
  assert.equal(t(text), text);
  registerWording(WINDOWS_WORDING);
  assert.equal(t(text), "Re-apply to the taskbar now");
  assert.equal(t("Always on top"), "Always on top");
});

test("closing to the tray is offered on Windows, and off", () => {
  assert.equal(absentSettings("windows").has("Close to the system tray"), false);
  assert.equal(absentSettings("macos").has("Close to the system tray"), true);
  assert.equal(DEFAULT.closeToTray, false);
});
