import { ChevronLeft, ChevronRight } from "lucide-react";
import { HoverTooltip } from "@/components/hover-tooltip";
import { useT } from "@/lib/i18n";

/** Specials and extras are only reached through the menu. */
export function seasonStepKeys(items: { key: string; extra?: boolean }[]): string[] {
  return items.filter((i) => !i.extra && i.key !== "0").map((i) => i.key);
}

export function SeasonStepper({
  keys,
  activeKey,
  onSelect,
  compact = false,
  children,
}: {
  keys: string[];
  activeKey: string;
  onSelect: (key: string) => void;
  compact?: boolean;
  children: React.ReactNode;
}) {
  const t = useT();
  if (keys.length < 2) return <>{children}</>;
  const at = keys.indexOf(activeKey);
  const prev = at > 0 ? keys[at - 1] : null;
  const next = at < 0 ? keys[0] : (keys[at + 1] ?? null);
  const button = (label: string, target: string | null, icon: React.ReactNode) => (
    <HoverTooltip label={label} align="center" className="shrink-0">
      <button
        type="button"
        aria-label={label}
        disabled={target == null}
        onMouseDown={(e) => e.stopPropagation()}
        onClick={() => target != null && onSelect(target)}
        className={`flex items-center justify-center rounded-full text-ink-muted transition-[color,background-color,opacity] duration-200 hover:text-ink disabled:cursor-default disabled:opacity-35 disabled:hover:text-ink-muted ${
          compact
            ? "h-9 w-9 bg-white/10 enabled:hover:bg-white/[0.15]"
            : "h-10 w-10 bg-white/[0.06] enabled:hover:bg-white/[0.10]"
        }`}
      >
        {icon}
      </button>
    </HoverTooltip>
  );
  return (
    <div className="flex items-center gap-1.5">
      {button(
        t("Previous season"),
        prev,
        <ChevronLeft size={17} strokeWidth={2.2} className="dir-icon" />,
      )}
      {children}
      {button(
        t("Next season"),
        next,
        <ChevronRight size={17} strokeWidth={2.2} className="dir-icon" />,
      )}
    </div>
  );
}
