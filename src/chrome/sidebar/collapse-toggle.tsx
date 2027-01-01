import { NavGlyph } from "@/components/icons/nav-glyph";
import { useT } from "@/lib/i18n";
import { useSettings } from "@/lib/settings";

export function CollapseToggle({ collapsed }: { collapsed: boolean }) {
  const { update } = useSettings();
  const t = useT();
  const label = collapsed ? t("Expand sidebar") : t("Collapse sidebar");
  return (
    <button
      type="button"
      data-harbor-sidebar-toggle
      onClick={() => update({ sidebarCollapsed: !collapsed })}
      aria-label={label}
      aria-pressed={collapsed}
      title={label}
      className={`flex h-9 items-center justify-center gap-2.5 rounded-lg text-ink-subtle transition-colors hover:bg-elevated/60 hover:text-ink-muted ${
        collapsed ? "w-9" : "w-full lg:justify-start lg:px-3"
      }`}
    >
      <span data-harbor-sidebar-icon className="inline-flex shrink-0">
        <span className="dir-icon relative inline-flex">
          <NavGlyph name="sidebar" className="size-[18px]" />
          <svg
            aria-hidden
            className="absolute inset-0 size-[18px]"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth={1.7}
            strokeLinecap="round"
            strokeLinejoin="round"
          >
            <path d={collapsed ? "M14 9.5L16.5 12L14 14.5" : "M16.5 9.5L14 12L16.5 14.5"} />
          </svg>
        </span>
      </span>
      {!collapsed && (
        <span
          data-harbor-sidebar-label
          aria-hidden={collapsed || undefined}
          className="hidden text-[13px] font-medium lg:inline"
        >
          {t("Collapse")}
        </span>
      )}
    </button>
  );
}
