import { hasHarborLook, type OsClass } from "./platform";

// The Mac and Windows apps have a single navigation layout and one artwork-led
// dark look, so these choices are decided here instead of by settings.

/** The fixed palette: near-black, so artwork carries the colour. */
export const HARBOR_COLORS = {
  canvas: "#0b0b0d",
  surface: "#141416",
  elevated: "#1d1d20",
  raised: "#28282c",
  ink: "#f5f5f7",
  inkMuted: "#a1a1a6",
  inkSubtle: "#6e6e73",
  edge: "#48484a",
  accent: "#0a84ff",
  danger: "#ff453a",
} as const;

type DesktopCoercible = {
  heroFull?: boolean;
  resumeDetailScroll?: boolean;
  _macDetailTopV1?: boolean;
  uiScale?: number;
};

export function coerceDesktopSettings<T extends DesktopCoercible>(settings: T, os: OsClass): T {
  if (!hasHarborLook(os)) return settings;
  const wantsFullHero = "heroFull" in settings && settings.heroFull !== true;
  // A title page opens at its top. Off once; the switch in Settings turns
  // "reopen where I left it" back on and the flag keeps it on.
  const opensAtTop = !settings._macDetailTopV1 && "resumeDetailScroll" in settings;
  // The app has no interface zoom: rows size themselves to the window instead
  // (`macRowFit`), so a scale saved by an earlier build is put back to 100%.
  const zoomed = "uiScale" in settings && settings.uiScale !== 1;
  if (!wantsFullHero && !opensAtTop && !zoomed) {
    return settings;
  }
  return {
    ...settings,
    ...(wantsFullHero ? { heroFull: true } : null),
    ...(opensAtTop ? { resumeDetailScroll: false, _macDetailTopV1: true } : null),
    ...(zoomed ? { uiScale: 1 } : null),
  };
}

export function desktopLayout<L extends string>(layout: L, os: OsClass): L | "sidebar" {
  return hasHarborLook(os) ? "sidebar" : layout;
}

// Harbor's "borderless" fullscreen works by removing window decorations. On a Mac that
// would throw away the system frame, and the Windows window has none to remove: both have
// real full screen instead.
export function desktopFullscreenMode<M extends string>(mode: M, os: OsClass): M | "fullscreen" {
  return hasHarborLook(os) && mode === "borderless" ? "fullscreen" : mode;
}

// Harbor's shortcuts were written for Ctrl. The ones a Mac user reaches for
// with Command get a Command default here; a shortcut the user rebound keeps
// their choice. Player shortcuts on Ctrl+digit stay: Command+digit belongs to
// the Go menu, and Command+H hides the app.
export const MAC_DEFAULT_BINDINGS: Readonly<Record<string, string>> = {
  globalSettingsOpen: "meta+,",
  playerScreenLock: "meta+l",
};

const WINDOWS_DEFAULT_BINDINGS: Readonly<Record<string, string>> = {
  globalSettingsOpen: "ctrl+,",
};

/** Shortcuts that do nothing in Harbor's look and are not listed: it has no interface zoom. */
export const ABSENT_HOTKEYS: ReadonlySet<string> = new Set([
  "globalUiScaleUp",
  "globalUiScaleDown",
  "globalUiScaleReset",
]);

/** Settings that Harbor's look has no use for: no interface zoom, and still sidebar icons. */
const ABSENT_SETTINGS = [
  "Interface scale",
  "Interface scale (accessibility)",
  "Animated sidebar icons",
];
const ABSENT_ON_MAC: ReadonlySet<string> = new Set([
  ...ABSENT_SETTINGS,
  // Closing the window always leaves the Mac app running (`mac_native::window_close`).
  "Close to the system tray",
  "System tray",
  // On a Mac the system itself lets the person pick between two apps.
  "Open harbor:// links in this app",
]);
const ONLY_ON_MAC = ["Edition"];
const ABSENT_ON_WINDOWS: ReadonlySet<string> = new Set([
  ...ONLY_ON_MAC,
  ...ABSENT_SETTINGS,
  // HDR is always mapped to SDR there (`lib/player/hdr.ts`).
  "True HDR, embedded",
  "HDR-to-SDR tonemapping",
  "Display panel",
  "HDR tone-mapping (hdr-toys)",
  "Color & HDR",
  "Color & HDR tone-mapping",
  "Tone-mapping curve",
  "Boost SDR video toward HDR",
]);
/** What only the Mac app has. */
const ABSENT_ELSEWHERE: ReadonlySet<string> = new Set(ONLY_ON_MAC);

/** Settings, by the label Settings search knows them by, that the app does not offer on `os`. */
export function absentSettings(os: OsClass): ReadonlySet<string> {
  if (os === "macos") return ABSENT_ON_MAC;
  return os === "windows" ? ABSENT_ON_WINDOWS : ABSENT_ELSEWHERE;
}

export function desktopDefaultBinding(id: string, binding: string, os: OsClass): string {
  const own =
    os === "macos" ? MAC_DEFAULT_BINDINGS : os === "windows" ? WINDOWS_DEFAULT_BINDINGS : {};
  return Object.hasOwn(own, id) ? own[id] : binding;
}

const MAC_KEY_SYMBOLS: Readonly<Record<string, string>> = {
  ctrl: "\u2303",
  alt: "\u2325",
  shift: "\u21E7",
  meta: "\u2318",
  Escape: "esc",
  Enter: "\u21A9",
  Backspace: "\u232B",
  Tab: "\u21E5",
};

/** A binding the way a Mac writes it: modifier symbols first, no plus signs. */
export function macBindingLabel(parts: readonly string[]): string {
  const order = ["ctrl", "alt", "shift", "meta"];
  const mods = order.filter((mod) => parts.slice(0, -1).includes(mod));
  const key = parts[parts.length - 1] ?? "";
  return mods.map((mod) => MAC_KEY_SYMBOLS[mod]).join("") + (MAC_KEY_SYMBOLS[key] ?? key);
}
