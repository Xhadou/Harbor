import { useEffect, useRef } from "react";
import { setWindowsFullscreen } from "@/lib/fullscreen-state";
import { isWindowsDesktop } from "@/lib/platform";
import { readWindowFullscreen, setWindowFullscreen as setPlainFullscreen } from "@/lib/window";

const FLAG = "harbor.bigpicture.forcedFullscreen";

const setWindowFullscreen = (on: boolean) =>
  isWindowsDesktop() ? setWindowsFullscreen(on) : setPlainFullscreen(on);

function markForced(on: boolean): void {
  try {
    if (on) localStorage.setItem(FLAG, "1");
    else localStorage.removeItem(FLAG);
  } catch {}
}

function wasForced(): boolean {
  try {
    return localStorage.getItem(FLAG) === "1";
  } catch {
    return false;
  }
}

export async function releaseBigPictureFullscreen(): Promise<void> {
  if (!wasForced()) return;
  markForced(false);
  await setWindowFullscreen(false).catch(() => {});
}

export function useBpFullscreen(active: boolean): void {
  const forced = useRef(false);

  useEffect(() => {
    if (!active) return;
    let alive = true;

    const release = () => {
      if (!forced.current) return;
      forced.current = false;
      markForced(false);
      void setWindowFullscreen(false).catch(() => {});
    };

    void (async () => {
      const already = await readWindowFullscreen().catch(() => false);
      if (!alive) return;
      if (already) return;
      forced.current = true;
      markForced(true);
      await setWindowFullscreen(true).catch(() => {});
      for (let attempt = 0; attempt < 3; attempt++) {
        await new Promise((r) => window.setTimeout(r, 120));
        if (!alive) return;
        const on = await readWindowFullscreen().catch(() => true);
        if (on) return;
        await setWindowFullscreen(true).catch(() => {});
      }
    })();

    window.addEventListener("beforeunload", release);
    window.addEventListener("pagehide", release);

    return () => {
      alive = false;
      window.removeEventListener("beforeunload", release);
      window.removeEventListener("pagehide", release);
      release();
    };
  }, [active]);
}
