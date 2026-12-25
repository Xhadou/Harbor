import { ChevronLeft, PanelLeft } from "lucide-react";
import { useSyncExternalStore, type ReactNode } from "react";
import { useT } from "@/lib/i18n";
import { shellBus } from "./shell-bus";
import { shellPaneStore } from "./shell-pane";
import type { ToolbarState } from "./shell-types";
import { useShellState } from "./use-shell-state";

/** The round buttons beside the sidebar: Back, and the way to bring a hidden sidebar in. */
export function ShellBack() {
  const t = useT();
  const toolbar = useShellState<ToolbarState>("mac_native_toolbar_set");
  const pane = useSyncExternalStore(...shellPaneStore);
  const visible = !!toolbar?.visible;
  const paneShown = !!pane?.shown;
  const toggles = visible && !!pane?.wanted && !paneShown;
  return (
    <div
      className="shell-buttons"
      data-beside={paneShown ? "sidebar" : toggles ? "toggle" : "edge"}
      data-slides={pane?.slides || undefined}
    >
      <Round
        place="toggle"
        shown={toggles}
        label={t("Show sidebar")}
        onClick={() => shellBus.report("toolbar-toggle-sidebar", {})}
      >
        <PanelLeft aria-hidden size={17} strokeWidth={1.9} className="dir-icon" />
      </Round>
      <Round
        place="back"
        shown={visible && !!toolbar?.canGoBack}
        label={t("common.back")}
        onClick={() => shellBus.report("toolbar-back", {})}
      >
        <ChevronLeft aria-hidden size={20} strokeWidth={2.2} className="dir-icon" />
      </Round>
    </div>
  );
}

function Round({
  place,
  shown,
  label,
  onClick,
  children,
}: {
  place: "toggle" | "back";
  shown: boolean;
  label: string;
  onClick: () => void;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      className="shell-round no-press"
      data-place={place}
      data-shown={shown || undefined}
      inert={!shown}
      title={label}
      aria-label={label}
      onClick={onClick}
    >
      {children}
    </button>
  );
}
