import type { Settings } from "@/lib/settings";
import { osClass, type OsClass } from "@/lib/platform";
import { SHADER_CATALOG, type ShaderCatalogEntry } from "./shader-catalog";

/**
 * The Windows app always maps HDR to SDR: its embedded mpv draws through OpenGL,
 * which has no HDR output there. So it offers no HDR choices either.
 */
export function offersHdrChoices(os: OsClass = osClass()): boolean {
  return os !== "windows";
}

/**
 * Whether HDR is mapped to SDR here. The stored setting is shared between a
 * person's devices, so Windows leaves it as it is and answers for itself.
 */
export function mapsHdrToSdr(
  settings: Pick<Settings, "playerHdrToSdr">,
  os: OsClass = osClass(),
): boolean {
  return !offersHdrChoices(os) || settings.playerHdrToSdr;
}

/** The shaders to show: one that replaces the built-in HDR mapping only where that can be off. */
export function offeredShaders(os: OsClass = osClass()): readonly ShaderCatalogEntry[] {
  if (offersHdrChoices(os)) return SHADER_CATALOG;
  return SHADER_CATALOG.filter((entry) => !entry.conflictsWith?.includes("hdrToSdr"));
}
