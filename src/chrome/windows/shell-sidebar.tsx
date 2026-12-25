import { PanelLeft } from "lucide-react";
import { useLayoutEffect, useMemo, useRef, useSyncExternalStore, type RefObject } from "react";
import { useT } from "@/lib/i18n";
import { shellBus } from "./shell-bus";
import { ShellFoot } from "./shell-foot";
import { shellGroups } from "./shell-groups";
import { ShellList } from "./shell-list";
import { PANE, shellPaneStore, type PaneState } from "./shell-pane";
import { ShellSearch } from "./shell-search";
import type { SidebarState, ToolbarState } from "./shell-types";
import { useShellState } from "./use-shell-state";

/** Moves the pane in or out from where it is on screen, so a slide overtaken turns round. */
function usePaneSlide(ref: RefObject<HTMLElement | null>, pane: PaneState | null): void {
  const slide = useRef<Animation | null>(null);
  const shown = pane?.shown ?? false;
  const slides = pane?.slides ?? false;
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const away = (PANE.width + PANE.margin) * (document.documentElement.dir === "rtl" ? 1 : -1);
    const place = (at: number) => `translateX(${at}px)`;
    const from = slide.current
      ? new DOMMatrixReadOnly(getComputedStyle(el).transform).m41
      : shown
        ? away
        : 0;
    slide.current?.cancel();
    slide.current = null;
    el.toggleAttribute("data-on-screen", shown || slides);
    if (!slides) return;
    const moving = el.animate(
      [{ transform: place(from) }, { transform: place(shown ? 0 : away) }],
      {
        duration: PANE.slideMs,
        easing: PANE.ease,
        fill: "forwards",
      },
    );
    slide.current = moving;
    moving.onfinish = () => {
      if (slide.current !== moving) return;
      slide.current = null;
      el.toggleAttribute("data-on-screen", shown);
      moving.cancel();
    };
  }, [ref, shown, slides]);
}

/** The floating sidebar: search, the pages, and the profile and Settings at its foot. */
export function ShellSidebar() {
  const t = useT();
  const pane = useSyncExternalStore(...shellPaneStore);
  const sidebar = useShellState<SidebarState>("mac_native_sidebar_set");
  const toolbar = useShellState<ToolbarState>("mac_native_toolbar_set");
  const ref = useRef<HTMLElement>(null);
  usePaneSlide(ref, pane);
  const groups = useMemo(
    () => (sidebar ? shellGroups(sidebar.items, sidebar.sections) : []),
    [sidebar],
  );
  return (
    <nav
      ref={ref}
      className="shell-pane"
      data-harbor-sidebar
      aria-label={t("Sidebar")}
      inert={!pane?.shown}
      onContextMenu={(e) => e.preventDefault()}
    >
      <div className="shell-head">
        <button
          type="button"
          className="shell-head-button no-press"
          title={t("Hide sidebar")}
          aria-label={t("Hide sidebar")}
          onClick={() => shellBus.report("toolbar-toggle-sidebar", {})}
        >
          <PanelLeft aria-hidden size={17} strokeWidth={1.8} className="dir-icon" />
        </button>
      </div>
      <ShellSearch shown={!!toolbar?.searchVisible} />
      <ShellList groups={groups} />
      <ShellFoot account={sidebar?.account} settings={sidebar?.settings ?? null} />
    </nav>
  );
}
