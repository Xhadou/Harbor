import { useEffect, useState } from "react";
import stremioDefaultAvatar from "@/assets/stremio-default-avatar.png";

const read = new Map<string, Promise<string | null>>();

function dataUrl(blob: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(reader.result as string);
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}

/**
 * The picture's own bytes as a data URL, which Swift decodes itself. The release build
 * serves its files from a scheme Swift cannot fetch, so the page hands over the file
 * rather than a path. It is not redrawn on a canvas: in the app that gave a blank picture.
 * A remote picture whose server refuses to share it is handed over as its address.
 */
export async function avatarData(src: string): Promise<string | null> {
  // Already what Swift reads, and the content policy does not let the page fetch it.
  if (/^data:[^,]*;base64,/.test(src)) return src;
  const url = new URL(src, window.location.href);
  try {
    const response = await fetch(url.href);
    if (!response.ok) throw new Error("avatar did not load");
    return await dataUrl(await response.blob());
  } catch {
    if (url.origin !== window.location.origin && /^https?:$/.test(url.protocol)) return url.href;
    // The account menu shows the default picture when an avatar fails to load.
    return src === stremioDefaultAvatar ? null : avatarData(stremioDefaultAvatar);
  }
}

/** The account picture for the native sidebar; null for the default picture or while it is read. */
export function useSidebarAvatarImage(src: string | null): string | null {
  const wanted = src ?? stremioDefaultAvatar;
  const [result, setResult] = useState<{ src: string; image: string | null } | null>(null);
  useEffect(() => {
    let live = true;
    let pending = read.get(wanted);
    if (!pending) {
      pending = avatarData(wanted);
      read.set(wanted, pending);
    }
    void pending.then((image) => {
      if (live) setResult({ src: wanted, image });
    });
    return () => {
      live = false;
    };
  }, [wanted]);
  return result?.src === wanted ? result.image : null;
}
