import { HARBOR_COLORS } from "./mac-chrome";
import { isHarborDesktop, isWindowsDesktop } from "./platform";

// Harbor has one look. This file applies it at startup: the palette and the typeface as
// custom properties on the root element, and the fixed layout / card / button markers the
// stylesheet keys off. Nothing here is chosen by the user.

export type ThemeTokens = Record<string, string>;

/** The palette where Harbor's own look is not shown. The same values are the stylesheet's own defaults. */
export const DEFAULT_TOKENS: ThemeTokens = {
  "--color-canvas": "oklch(0.18 0.004 260)",
  "--color-surface": "oklch(0.22 0.004 260)",
  "--color-elevated": "oklch(0.27 0.004 260)",
  "--color-raised": "oklch(0.32 0.004 260)",
  "--color-ink": "oklch(0.97 0.003 260)",
  "--color-ink-muted": "oklch(0.72 0.003 260)",
  "--color-ink-subtle": "oklch(0.50 0.003 260)",
  "--color-edge": "oklch(0.36 0.004 260 / 0.55)",
  "--color-edge-soft": "oklch(0.36 0.004 260 / 0.25)",
  "--color-accent": "oklch(0.78 0.13 60)",
  "--color-accent-soft": "oklch(0.78 0.13 60 / 0.18)",
  "--color-danger": "oklch(0.55 0.18 25)",
};

type FontFamilies = { display: string; sans: string };

const DEFAULT_FONTS: FontFamilies = {
  display: '"Sentient", "Iowan Old Style", "Georgia", serif',
  sans: '"Switzer", "Inter", system-ui, sans-serif',
};

/**
 * Named, not `system-ui`: that follows Windows' display language and is not Segoe UI in all of them.
 * The first of each is declared in index.css; Windows 10 has only the plain Segoe UI.
 */
const WINDOWS_FONTS: FontFamilies = {
  display: '"Harbor Segoe Display", "Segoe UI Variable Display", "Segoe UI", system-ui, sans-serif',
  sans: '"Harbor Segoe Text", "Segoe UI Variable Text", "Segoe UI", system-ui, sans-serif',
};

const SYSTEM_FONTS: FontFamilies = {
  display: 'system-ui, -apple-system, "Segoe UI", sans-serif',
  sans: 'system-ui, -apple-system, "Segoe UI", sans-serif',
};

function harborTokens(): ThemeTokens {
  const c = HARBOR_COLORS;
  return {
    "--color-canvas": c.canvas,
    "--color-surface": c.surface,
    "--color-elevated": c.elevated,
    "--color-raised": c.raised,
    "--color-ink": c.ink,
    "--color-ink-muted": c.inkMuted,
    "--color-ink-subtle": c.inkSubtle,
    "--color-edge": `${c.edge}8c`,
    "--color-edge-soft": `${c.edge}40`,
    "--color-accent": c.accent,
    "--color-accent-soft": `${c.accent}2e`,
    "--color-danger": c.danger,
  };
}

/** The palette this platform shows. */
export function activeTokens(): ThemeTokens {
  return isHarborDesktop() ? harborTokens() : DEFAULT_TOKENS;
}

function activeFonts(): FontFamilies {
  if (isWindowsDesktop()) return WINDOWS_FONTS;
  return isHarborDesktop() ? SYSTEM_FONTS : DEFAULT_FONTS;
}

export function isLightColor(value: string | undefined): boolean {
  const s = (value ?? "").trim();
  const oklch = /^oklch\(\s*([\d.]+)(%?)/i.exec(s);
  if (oklch) return (oklch[2] ? Number(oklch[1]) / 100 : Number(oklch[1])) > 0.55;
  const rgb = /^rgba?\(\s*([\d.]+)[,\s]+([\d.]+)[,\s]+([\d.]+)/i.exec(s);
  const hex = /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.exec(s);
  let r: number;
  let g: number;
  let b: number;
  if (rgb) {
    r = Number(rgb[1]);
    g = Number(rgb[2]);
    b = Number(rgb[3]);
  } else if (hex) {
    const h = hex[1].length === 3 ? hex[1].replace(/./g, (c) => c + c) : hex[1];
    r = parseInt(h.slice(0, 2), 16);
    g = parseInt(h.slice(2, 4), 16);
    b = parseInt(h.slice(4, 6), 16);
  } else {
    return false;
  }
  return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255 > 0.55;
}

export function applyTheme(): void {
  const root = document.documentElement;
  const tokens = activeTokens();
  for (const [k, v] of Object.entries(tokens)) {
    root.style.setProperty(k, v);
  }
  root.dataset.themeMode = isLightColor(tokens["--color-canvas"]) ? "light" : "dark";
  // light-dark() is how album-art colours pick a readable lightness. Without a real
  // color-scheme it always resolves dark, so light themes got an invisible tint.
  root.style.colorScheme = root.dataset.themeMode;
  const fonts = activeFonts();
  root.style.setProperty("--font-display", fonts.display);
  root.style.setProperty("--font-sans", fonts.sans);
  root.dataset.themeLayout = "sidebar";
  root.dataset.themeCard = "flat";
  root.dataset.themeButton = "flat";
  root.dataset.themeBokeh = "off";
}

export function resolveChromeTheme(
  override: "auto" | "default" | "stremio",
): "default" | "stremio" {
  return override === "stremio" ? "stremio" : "default";
}
