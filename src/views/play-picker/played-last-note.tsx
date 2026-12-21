import { History } from "lucide-react";
import { useT } from "@/lib/i18n";

/** Says in words which source this title was last played from. */
export function PlayedLastNote() {
  const t = useT();
  return (
    <span className="inline-flex w-fit shrink-0 items-center gap-1.5 text-[12px] font-semibold leading-[18px] text-accent">
      <History aria-hidden size={13} strokeWidth={2.2} />
      {t("Played last")}
    </span>
  );
}
