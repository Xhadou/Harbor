import { useEffect } from "react";
import { createPortal } from "react-dom";
import { useWindowFullscreen } from "@/lib/use-window-fullscreen";
import { ShellBack } from "./shell-back";
import { startShellPane } from "./shell-pane";
import { ShellSidebar } from "./shell-sidebar";
import { useMaximized } from "./window-actions";
import { WindowButtons } from "./window-buttons";
import { useWindowDrag } from "./window-drag";
import { useWindowEdges } from "./window-edges";
import "./shell.css";

/**
 * What the HarborNative Swift package draws on a Mac, drawn by the page on Windows: the
 * floating sidebar, Back, and the window's own buttons and edges. It is told what to show by
 * the bridges in `chrome/mac` through `shellBus`, and stands outside the app, so the window
 * can be moved and closed on the sign-in page and when the app itself has failed.
 */
export function WindowsShell() {
  useEffect(startShellPane, []);
  const maximized = useMaximized();
  const fullscreen = useWindowFullscreen();
  useWindowDrag(!fullscreen);
  useWindowEdges(!fullscreen && !maximized);
  return createPortal(
    <div className="windows-shell">
      <ShellSidebar />
      <ShellBack />
      <WindowButtons maximized={maximized} />
    </div>,
    document.body,
  );
}
