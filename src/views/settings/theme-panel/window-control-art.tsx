import type { ReactNode } from "react";
import { WindowControlButton, WindowControlGlyph } from "@/chrome/window-control-button";
import { HarborMark } from "@/components/icons/harbor-mark";
import { UiIcon } from "@/components/ui-icon";
import { useT } from "@/lib/i18n";
import { osClass } from "@/lib/platform";

type Style = "transparent" | "glass" | "filled";

export function WindowControlArt({ style }: { style: Style }) {
  const t = useT();
  return (
    <div
      aria-hidden
      inert
      data-window-preview="controls"
      data-cleannav={style === "transparent" ? "on" : undefined}
      className="pointer-events-none flex w-fit max-w-full items-center gap-2 py-2"
    >
      <span className="contents [&>button]:w-11 [&>div]:w-11">
        <WindowControlButton label={t("chrome.watchTogether")} appearance={style}>
          <UiIcon name="watch-together" className="h-[17px] w-[17px]" />
        </WindowControlButton>
      </span>
      <WindowControlButton label={t("chrome.minimize")} appearance={style}>
        <WindowControlGlyph kind="minimize" />
      </WindowControlButton>
      <WindowControlButton label={t("chrome.maximize")} appearance={style}>
        <WindowControlGlyph kind="maximize" />
      </WindowControlButton>
      <WindowControlButton label={t("common.close")} appearance={style} danger>
        <WindowControlGlyph kind="close" />
      </WindowControlButton>
    </div>
  );
}

export function TitleBarArt() {
  const mac = osClass() === "macos";
  return (
    <div
      aria-hidden
      inert
      data-window-preview="native"
      className="pointer-events-none flex h-8 w-full items-center overflow-hidden rounded-t-lg border border-edge-soft bg-elevated"
    >
      {mac && <MacDots />}
      <span
        className={`flex min-w-0 flex-1 items-center gap-2 px-2 text-[12px] text-ink ${mac ? "justify-center pe-16" : ""}`}
      >
        {!mac && <HarborMark className="h-4 w-4 shrink-0" />}
        Harbor
      </span>
      {!mac && <WinControls />}
    </div>
  );
}

// Drawings of the window's own buttons for the preview above: nothing here is clickable.
function WinControls() {
  const t = useT();
  const win = osClass() === "windows";
  return (
    <div className="flex h-full items-stretch">
      <WinBtn label={t("chrome.minimize")} win={win} glyph={"\uE921"}>
        <path d="M3 6.5h7" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" />
      </WinBtn>
      <WinBtn label={t("chrome.maximize")} win={win} glyph={"\uE922"}>
        <rect x="3" y="3" width="7" height="7" stroke="currentColor" strokeWidth="1.4" rx="1.2" />
      </WinBtn>
      <WinBtn label={t("common.close")} win={win} glyph={"\uE8BB"}>
        <path
          d="M3.5 3.5l6 6M9.5 3.5l-6 6"
          stroke="currentColor"
          strokeWidth="1.4"
          strokeLinecap="round"
        />
      </WinBtn>
    </div>
  );
}

function WinBtn({
  label,
  children,
  win,
  glyph,
}: {
  label: string;
  children: ReactNode;
  win: boolean;
  glyph: string;
}) {
  return (
    <span
      aria-label={label}
      className="flex h-full w-[46px] items-center justify-center text-ink-muted"
    >
      {win ? (
        <span
          aria-hidden
          className="leading-none"
          style={{ fontFamily: '"Segoe Fluent Icons", "Segoe MDL2 Assets"', fontSize: "10px" }}
        >
          {glyph}
        </span>
      ) : (
        <svg width="13" height="13" viewBox="0 0 13 13" fill="none">
          {children}
        </svg>
      )}
    </span>
  );
}

function MacDots() {
  return (
    <div className="flex h-full items-center gap-2 pl-3.5 pr-2">
      <MacDot color="#ff5f57" />
      <MacDot color="#febc2e" />
      <MacDot color="#28c840" />
    </div>
  );
}

function MacDot({ color }: { color: string }) {
  return (
    <span
      className="flex h-[13px] w-[13px] items-center justify-center rounded-full ring-1 ring-black/15"
      style={{ backgroundColor: color }}
    />
  );
}
