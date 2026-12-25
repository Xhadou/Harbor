import { useEffect, useRef, type ReactNode, type Ref } from "react";
import { useT } from "@/lib/i18n";
import { useWindowFullscreen } from "@/lib/use-window-fullscreen";
import {
  closeWindow,
  minimizeWindow,
  shareMaximizeButton,
  toggleMaximize,
  useMaximizePointer,
  type ButtonPointer,
} from "./window-actions";

/**
 * Minimise, maximise and close, in the window's top right corner over everything else.
 * Full screen has none, and the player lets them fade with its own controls.
 */
export function WindowButtons({ maximized }: { maximized: boolean }) {
  const t = useT();
  const hidden = useWindowFullscreen();
  const middle = useRef<HTMLButtonElement>(null);
  const pointer = useMaximizePointer();

  useEffect(() => {
    const root = document.documentElement;
    const share = () => {
      // The player fades the buttons; what can't be seen can't be pressed either.
      const gone = hidden || root.dataset.playerQuiet !== undefined;
      const box = gone ? null : middle.current?.getBoundingClientRect();
      shareMaximizeButton(
        box ? { x: box.x, y: box.y, width: box.width, height: box.height } : null,
      );
    };
    share();
    window.addEventListener("resize", share);
    const quiet = new MutationObserver(share);
    quiet.observe(root, { attributes: true, attributeFilter: ["data-player-quiet"] });
    return () => {
      window.removeEventListener("resize", share);
      quiet.disconnect();
    };
  }, [hidden]);

  return (
    <div
      className="window-buttons"
      data-hidden={hidden || undefined}
      inert={hidden}
      data-tauri-drag-region="false"
      data-tv-skip
    >
      <Caption label={t("chrome.minimize")} onClick={minimizeWindow}>
        <path d="M0 5.5h10" />
      </Caption>
      <Caption
        ref={middle}
        label={maximized ? t("Restore") : t("Maximize")}
        onClick={toggleMaximize}
        pointer={pointer}
      >
        {maximized ? (
          <path d="M2.5 2.5V1.5a1 1 0 0 1 1-1h5a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1h-1M1.5 2.5h5a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1h-5a1 1 0 0 1-1-1v-5a1 1 0 0 1 1-1z" />
        ) : (
          <rect x="0.5" y="0.5" width="9" height="9" rx="1" />
        )}
      </Caption>
      <Caption label={t("common.close")} onClick={closeWindow} close>
        <path d="M0.5 0.5l9 9M9.5 0.5l-9 9" />
      </Caption>
    </div>
  );
}

function Caption({
  label,
  onClick,
  close,
  pointer,
  ref,
  children,
}: {
  label: string;
  onClick: () => void;
  close?: boolean;
  pointer?: ButtonPointer;
  ref?: Ref<HTMLButtonElement>;
  children: ReactNode;
}) {
  return (
    <button
      ref={ref}
      type="button"
      // The keyboard has Alt+F4 and Win+arrows for these; Tab and the arrows stay in the page.
      tabIndex={-1}
      data-tv-skip="true"
      className="window-button no-press"
      data-close={close || undefined}
      data-hovered={pointer?.hovered || undefined}
      data-pressed={pointer?.pressed || undefined}
      aria-label={label}
      onClick={onClick}
    >
      <svg width="10" height="10" viewBox="0 0 10 10" fill="none" stroke="currentColor" aria-hidden>
        {children}
      </svg>
    </button>
  );
}
