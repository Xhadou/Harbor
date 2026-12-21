import { PANEL_CARD, PANEL_CARD_HOVER } from "@/components/panel-kit";
import { useT } from "@/lib/i18n";
import { DEFAULT_KID, type KidConfig } from "@/lib/profiles";
import { PanelSwitch } from "./panel-switch";

export function KidToggle({
  value,
  onChange,
}: {
  value: KidConfig | null;
  onChange: (next: KidConfig | null) => void;
}) {
  const t = useT();
  const on = value != null;
  return (
    <button
      type="button"
      role="switch"
      aria-checked={on}
      aria-label={t("Kids profile")}
      onClick={() => onChange(on ? null : DEFAULT_KID)}
      className={`flex w-full items-center justify-between gap-4 px-3.5 py-3 text-start ${PANEL_CARD} ${PANEL_CARD_HOVER}`}
    >
      <span className="flex min-w-0 flex-col gap-0.5">
        <span className="text-[14px] font-semibold text-ink">{t("Kids profile")}</span>
        <span className="text-[12.5px] leading-[18px] text-ink-subtle">
          {t(
            "A safe, simple space: kid-friendly titles, big art, one-tap play, and a watch-time limit.",
          )}
        </span>
      </span>
      <PanelSwitch on={on} />
    </button>
  );
}
