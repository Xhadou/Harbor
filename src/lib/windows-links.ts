import { useCallback, useEffect, useState } from "react";
import { isWindowsDesktop } from "@/lib/platform";

/** Links Windows starts an app for, and that another app may want too. */
export type LinkScheme = "harbor" | "stremio";

type Invoke = <T>(command: string, args?: Record<string, unknown>) => Promise<T>;

const call: Invoke = async (command, args) => {
  const { invoke } = await import("@tauri-apps/api/core");
  return invoke(command, args);
};

/** Whether this app opens them now. Windows says, since another app may have taken them. */
export function opensLinks(scheme: LinkScheme, invoke: Invoke = call): Promise<boolean> {
  return invoke<boolean>(`deeplink_is_${scheme}_registered`);
}

/** Takes the links over or gives them back, and answers who has them after that. */
export async function setOpensLinks(
  scheme: LinkScheme,
  enabled: boolean,
  invoke: Invoke = call,
): Promise<boolean> {
  try {
    await invoke(`deeplink_set_${scheme}`, { enabled });
  } catch (e) {
    console.warn(`[harbor] ${scheme}:// links were left as they were`, e);
  }
  return opensLinks(scheme, invoke);
}

/**
 * The switch for a kind of link on Windows. It belongs to this PC and not to the settings, which
 * follow the account to other computers. Off and idle elsewhere.
 */
export function useOpensLinks(scheme: LinkScheme): [boolean, (enabled: boolean) => void] {
  const [on, setOn] = useState(false);
  useEffect(() => {
    if (!isWindowsDesktop()) return;
    let current = true;
    const read = () =>
      void opensLinks(scheme).then(
        (value) => current && setOn(value),
        () => {},
      );
    read();
    // The other app may have been started or removed meanwhile.
    window.addEventListener("focus", read);
    return () => {
      current = false;
      window.removeEventListener("focus", read);
    };
  }, [scheme]);
  const change = useCallback(
    (enabled: boolean) => {
      setOn(enabled);
      void setOpensLinks(scheme, enabled).then(setOn, () => setOn(!enabled));
    },
    [scheme],
  );
  return [on, change];
}
