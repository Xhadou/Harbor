import type { NavItem } from "./nav-items";

export function ContextNavigationIcon({ item, active }: { item: NavItem; active: boolean }) {
  return (
    <span aria-hidden className="relative inline-flex size-[18px] shrink-0">
      {/* Scale the complete sidebar composition, preserving nested padding and badges. */}
      <span
        className="absolute left-0 top-0 inline-flex size-[26px] origin-top-left"
        style={{ transform: `scale(${18 / 26})` }}
      >
        {item.render(active)}
      </span>
    </span>
  );
}
