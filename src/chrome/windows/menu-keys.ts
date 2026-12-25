import { defaultBindingFallbacks, effectiveBinding, eventToBinding, HOTKEYS } from "@/lib/hotkeys";

// The Mac's menu bar has these commands with their keys (src-tauri/src/mac_native/menu.rs).
// Windows has no menu bar, so the page takes the keys. The other commands of that menu have
// a shortcut in Settings (Ctrl+,), the sections' own keys (Ctrl+1 to 9, Ctrl+Tab), F11, or a
// button on the page (Watch together).

export type MenuKey = { action: string; label: string; bindings: readonly string[] };

export const MENU_KEYS: readonly MenuKey[] = [
  { action: "find", label: "Search", bindings: ["ctrl+f"] },
  { action: "reload", label: "Refresh", bindings: ["ctrl+r", "F5"] },
  { action: "back", label: "Back", bindings: ["alt+ArrowLeft", "ctrl+["] },
  { action: "toggle-sidebar", label: "Show or hide the sidebar", bindings: ["ctrl+b"] },
];

/**
 * The menu command a key press asks for. A key the person gave to something else is theirs.
 * Where the layout has no Latin letters, the letter's place on the keyboard counts.
 */
export function menuKeyAction(e: KeyboardEvent, overrides: Record<string, string>): string | null {
  if (e.isComposing) return null;
  const isTaken = (binding: string) =>
    HOTKEYS.some(({ id }) => effectiveBinding(id, overrides) === binding);
  for (const binding of [eventToBinding(e), ...defaultBindingFallbacks(e)]) {
    if (isTaken(binding)) return null;
    const command = MENU_KEYS.find(({ bindings }) => bindings.includes(binding));
    if (command) return command.action;
  }
  return null;
}
