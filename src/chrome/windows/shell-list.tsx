import { Lock } from "lucide-react";
import { Fragment, useEffect, useRef, useState } from "react";
import { useT } from "@/lib/i18n";
import { ShellIcon } from "./nav-icons";
import { shellBus } from "./shell-bus";
import { isAnotherList, type ShellGroup } from "./shell-groups";
import { useRowMotion } from "./shell-list-motion";
import type { ShellRow } from "./shell-types";

/** How long the old list takes to fade before another one takes its place (`.shell-list`). */
const LIST_OUT_MS = 140;

/**
 * The list on screen. When every row is another one (the app's pages give way to those of
 * Settings) the old list fades out first; whatever is newest by then takes its place.
 */
function useListSwap(groups: ShellGroup[]): {
  shown: ShellGroup[];
  leaving: boolean;
  whole: number;
} {
  const [at, setAt] = useState({ groups, whole: 0 });
  const leaving = isAnotherList(at.groups, groups);
  const newest = useRef(groups);
  useEffect(() => {
    newest.current = groups;
    // Kept up with while the list is the same one, to be what fades out later.
    if (!leaving) setAt((now) => (now.groups === groups ? now : { ...now, groups }));
  }, [groups, leaving]);
  useEffect(() => {
    if (!leaving) return;
    const timer = window.setTimeout(
      () => setAt((now) => ({ groups: newest.current, whole: now.whole + 1 })),
      LIST_OUT_MS,
    );
    return () => window.clearTimeout(timer);
  }, [leaving]);
  return { shown: leaving ? at.groups : groups, leaving, whole: at.whole };
}

export function ShellList({ groups }: { groups: ShellGroup[] }) {
  const { shown, leaving, whole } = useListSwap(groups);
  const list = useRef<HTMLDivElement>(null);
  useRowMotion(
    list,
    shown.map((g) => `${g.section.title}:${g.rows.map((row) => row.id).join()}`).join("|"),
    whole,
  );
  return (
    <div className="shell-list-scroll" key={whole}>
      <div ref={list} className="shell-list" data-leaving={leaving || undefined}>
        {shown.map(({ section, rows }) => (
          <Fragment key={section.id}>
            {section.title ? (
              <h2 className="shell-heading" data-shell-item={`heading:${section.id}`}>
                {section.title}
              </h2>
            ) : (
              <div className="shell-gap" aria-hidden />
            )}
            {rows.map((row) => (
              <Row key={row.id} row={row} />
            ))}
          </Fragment>
        ))}
      </div>
    </div>
  );
}

function Row({ row }: { row: ShellRow }) {
  const t = useT();
  return (
    <div data-shell-item={row.id} className="shell-item">
      <button
        type="button"
        className="shell-row no-press"
        data-harbor-nav={row.id}
        aria-current={row.active ? "page" : undefined}
        // Pressed again it still says so: that is the way back to the top of a section. The
        // highlight waits for the page's answer, so a refused PIN leaves it where it was.
        onClick={() => shellBus.report("sidebar-select", { id: row.id })}
      >
        <ShellIcon symbol={row.symbol} />
        <span className="shell-row-title">{row.title}</span>
        {!!row.badge && <span className="shell-row-badge">{row.badge}</span>}
        {row.gated && (
          <Lock role="img" aria-label={t("chrome.locked")} size={12} strokeWidth={2.4} />
        )}
      </button>
    </div>
  );
}
